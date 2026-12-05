import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:zhanyan/core/models/daily_record.dart';
import 'package:zhanyan/core/models/sync_meta.dart';
import 'package:zhanyan/core/models/user_progress.dart';
import 'package:zhanyan/features/sync/data/sync_engine.dart';
import 'package:zhanyan/features/sync/data/sync_remote.dart';
import 'package:zhanyan/features/sync/domain/sync_models.dart';

/// 内存版云端：模拟 server_updated_at 与「旧数据不能覆盖新数据」的触发器。
class FakeRemote implements SyncRemote {
  final rows = <String, RemoteRecord>{};
  int _clock = 0;
  bool fail = false;
  int pushCalls = 0;

  String _k(SyncEntity e, String key) => '${e.remoteName}/$key';

  void seed(RemoteRecord r) => _write(r);

  void _write(RemoteRecord r) {
    final old = rows[_k(r.entity, r.key)];
    if (old != null && old.updatedAt.isAfter(r.updatedAt)) return;
    _clock++;
    rows[_k(r.entity, r.key)] = RemoteRecord(
      entity: r.entity,
      key: r.key,
      data: r.data,
      updatedAt: r.updatedAt,
      isDeleted: r.isDeleted,
      serverUpdatedAt: DateTime.utc(2030).add(Duration(seconds: _clock)),
    );
  }

  @override
  Future<void> push(String userId, List<RemoteRecord> records) async {
    pushCalls++;
    if (fail) throw const SyncRemoteException('offline');
    records.forEach(_write);
  }

  @override
  Future<List<RemoteRecord>> pull(String userId, {DateTime? since, int limit = 500}) async {
    if (fail) throw const SyncRemoteException('offline');
    final list = rows.values.where((r) => since == null || r.serverUpdatedAt!.isAfter(since)).toList()
      ..sort((a, b) => a.serverUpdatedAt!.compareTo(b.serverUpdatedAt!));
    return list.take(limit).toList();
  }
}

void main() {
  late Directory dir;
  late Box progress, records, books, speech, meta;
  late FakeRemote remote;
  late SyncEngine engine;
  var n = 0;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('zhanyan_sync');
    Hive.init(dir.path);
    n++;
    progress = await Hive.openBox('p$n');
    records = await Hive.openBox('r$n');
    books = await Hive.openBox('b$n');
    speech = await Hive.openBox('s$n');
    meta = await Hive.openBox('m$n');
    remote = FakeRemote();
    engine = SyncEngine(remote: remote, meta: meta, boxes: {
      SyncEntity.wordProgress: progress,
      SyncEntity.dailyRecord: records,
      SyncEntity.notebook: books,
      SyncEntity.speechRecord: speech,
    });
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('SyncMeta：touch 后待同步，updated_at 严格递增', () {
    final m = SyncMeta.now();
    expect(m.needsSync, isTrue);
    final synced = m.copyWith(syncedAt: m.updatedAt);
    expect(synced.needsSync, isFalse);
    final t = synced.touch();
    expect(t.needsSync, isTrue);
    expect(t.updatedAt.isAfter(m.updatedAt), isTrue);
  });

  test('模型 JSON 携带同步字段，兼容没有同步字段的旧数据', () {
    final p = UserProgress(wordId: 'apple', stage: 2).touched(deleted: true);
    final back = UserProgress.fromJson(p.toJson());
    expect(back.isDeleted, isTrue);
    expect(back.updatedAt, p.updatedAt);
    final legacy = DailyRecord.fromJson({'date': '2026-01-01', 'newLearned': 3});
    expect(legacy.updatedAt.millisecondsSinceEpoch, 0);
    expect(legacy.syncedAt, isNull);
  });

  test('推送离线队列，成功后清空待同步并写入 user_id', () async {
    await progress.put('apple', UserProgress(wordId: 'apple', stage: 1).toJson());
    await records.put('2026-12-05', DailyRecord(date: '2026-12-05', newLearned: 5).toJson());
    expect(engine.pendingCount('u1'), 2);
    final r = await engine.sync('u1');
    expect(r.pushed, 2);
    expect(engine.pendingCount('u1'), 0);
    expect(remote.rows.length, 2);
    expect((progress.get('apple') as Map)['user_id'], 'u1');
    expect(remote.rows['word_progress/apple']!.data.containsKey('updated_at'), isFalse); // 只上传业务数据
  });

  test('拉取云端新数据写入本地，第二次只增量拉取', () async {
    remote.seed(RemoteRecord(
      entity: SyncEntity.wordProgress,
      key: 'banana',
      data: UserProgress(wordId: 'banana', stage: 4).toJson()..removeWhere((k, _) => SyncMeta.keys.contains(k)),
      updatedAt: DateTime.utc(2026, 12, 1),
      isDeleted: false,
    ));
    final r1 = await engine.sync('u1');
    expect(r1.pulled, 1);
    final local = UserProgress.fromJson(progress.get('banana') as Map);
    expect(local.stage, 4);
    expect(local.meta.needsSync, isFalse);
    final r2 = await engine.sync('u1');
    expect(r2.pulled, 0);
    expect(r2.pushed, 0);
  });

  test('冲突：本地更新则保留本地并覆盖云端', () async {
    remote.seed(RemoteRecord(
      entity: SyncEntity.wordProgress,
      key: 'cat',
      data: {'wordId': 'cat', 'stage': 1, 'first': 0, 'last': 0, 'next': 0},
      updatedAt: DateTime.utc(2026, 1, 1),
      isDeleted: false,
    ));
    await progress.put('cat', UserProgress(wordId: 'cat', stage: 6).toJson()); // updated_at = now
    final r = await engine.sync('u1');
    expect(r.conflicts, hasLength(1));
    expect(r.conflicts.single.keptLocal, isTrue);
    expect(UserProgress.fromJson(progress.get('cat') as Map).stage, 6);
    expect(remote.rows['word_progress/cat']!.data['stage'], 6);
  });

  test('冲突：云端更新则采用云端', () async {
    final local = UserProgress(wordId: 'dog', stage: 1)
        .withMeta(SyncMeta(updatedAt: DateTime.utc(2026, 1, 1)));
    await progress.put('dog', local.toJson());
    remote.seed(RemoteRecord(
      entity: SyncEntity.wordProgress,
      key: 'dog',
      data: {'wordId': 'dog', 'stage': 5, 'first': 0, 'last': 0, 'next': 0},
      updatedAt: DateTime.utc(2027, 1, 1),
      isDeleted: false,
    ));
    final r = await engine.sync('u1');
    expect(r.conflicts.single.keptLocal, isFalse);
    expect(UserProgress.fromJson(progress.get('dog') as Map).stage, 5);
    expect(engine.pendingCount('u1'), 0);
  });

  test('软删除同步到云端，云端的删除也会同步到本地', () async {
    await progress.put('egg', UserProgress(wordId: 'egg').touched(deleted: true).toJson());
    await engine.sync('u1');
    expect(remote.rows['word_progress/egg']!.isDeleted, isTrue);

    remote.seed(RemoteRecord(
      entity: SyncEntity.notebook,
      key: 'custom_1',
      data: {'id': 'custom_1', 'name': '旧词书', 'isCustom': true},
      updatedAt: DateTime.utc(2031),
      isDeleted: true,
    ));
    await engine.sync('u1');
    expect((books.get('custom_1') as Map)['is_deleted'], isTrue);
  });

  test('网络失败时数据留在队列，恢复后补传', () async {
    await progress.put('fig', UserProgress(wordId: 'fig').toJson());
    remote.fail = true;
    await expectLater(engine.sync('u1'), throwsA(isA<SyncRemoteException>()));
    expect(engine.pendingCount('u1'), 1);
    remote.fail = false;
    final r = await engine.sync('u1');
    expect(r.pushed, 1);
    expect(engine.pendingCount('u1'), 0);
  });

  test('不会上传其他账号的数据', () async {
    final other = UserProgress(wordId: 'grape').withMeta(SyncMeta(userId: 'u2', updatedAt: DateTime.now().toUtc()));
    await progress.put('grape', other.toJson());
    final r = await engine.sync('u1');
    expect(r.pushed, 0);
  });
}
