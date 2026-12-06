/// 同步引擎：本地优先 + 基于 updated_at 的增量同步（纯逻辑，不依赖 UI，可单测）。
///
/// 一次同步 = 先拉后推：
/// 1. **拉取**：按服务端游标增量拉取云端变更；
///    - 本地没有改过（不在待同步队列）→ 直接采用云端版本；
///    - 本地也改过 → 冲突，按 updated_at「最新者为准」，并记录冲突；
/// 2. **推送**：把本地 `updated_at > synced_at` 的记录（离线队列）批量 upsert；
///    成功后把 synced_at 写成该记录的 updated_at（推送期间又被修改的记录不标记，下次再推）。
///
/// 本地数据直接以 Map 形式读写 Hive，引擎不需要了解各个模型的业务字段。
library;

import 'package:hive/hive.dart';

import '../../../core/models/sync_meta.dart';
import '../domain/sync_models.dart';
import 'sync_remote.dart';

class SyncEngine {
  SyncEngine({required this.boxes, required this.remote, required this.meta, this.batchSize = 200});

  /// 各实体对应的本地 box。
  final Map<SyncEntity, Box> boxes;
  final SyncRemote remote;

  /// 存放游标等同步状态的 box（LocalStore.meta）。
  final Box meta;
  final int batchSize;

  static const cursorKey = 'sync_cursor';

  /// 待上传的本地变更数（[userId] 为空时统计未归属的记录）。
  int pendingCount(String? userId) {
    var n = 0;
    for (final box in boxes.values) {
      for (final v in box.values) {
        if (v is Map && _isMine(v, userId) && SyncMeta.fromJson(v).needsSync) n++;
      }
    }
    return n;
  }

  bool _isMine(Map v, String? userId) => v['user_id'] == null || v['user_id'] == userId;

  String _cursorKey(String userId) => '$cursorKey:$userId';

  Future<SyncReport> sync(String userId) async {
    final pull = await _pull(userId);
    final pushed = await _push(userId);
    return SyncReport(pushed: pushed, pulled: pull.$1, conflicts: pull.$2);
  }

  Future<(int, List<SyncConflict>)> _pull(String userId) async {
    var cursor = SyncMeta.parseTime(meta.get(_cursorKey(userId)));
    var pulled = 0;
    final conflicts = <SyncConflict>[];
    while (true) {
      final page = await remote.pull(userId, since: cursor, limit: 500);
      if (page.isEmpty) break;
      for (final r in page) {
        final box = boxes[r.entity];
        if (box == null) continue;
        final local = box.get(r.key);
        if (local is Map) {
          final lm = SyncMeta.fromJson(local);
          if (lm.needsSync) {
            // 两端都改过：最新者为准
            final keepLocal = !r.updatedAt.isAfter(lm.updatedAt);
            if (lm.updatedAt != r.updatedAt && lm.updatedAt.millisecondsSinceEpoch > 0) {
              conflicts.add(SyncConflict(
                entity: r.entity,
                key: r.key,
                localUpdatedAt: lm.updatedAt,
                remoteUpdatedAt: r.updatedAt,
                keptLocal: keepLocal,
                at: DateTime.now().toUtc(),
                discarded: keepLocal ? r.data : SyncMeta.stripped(local),
                discardedDeleted: keepLocal ? r.isDeleted : lm.isDeleted,
              ));
            }
            if (keepLocal) continue; // 保留本地，稍后推送覆盖云端
          } else if (!r.updatedAt.isAfter(lm.updatedAt)) {
            continue; // 云端不比本地新（例如自己刚推上去的）
          }
        }
        await box.put(r.key, {
          ...r.data,
          ...SyncMeta(userId: userId, updatedAt: r.updatedAt, syncedAt: r.updatedAt, isDeleted: r.isDeleted).toJson(),
        });
        pulled++;
      }
      final last = page.last.serverUpdatedAt;
      if (last == null || (cursor != null && !last.isAfter(cursor))) break;
      cursor = last;
      await meta.put(_cursorKey(userId), cursor.toIso8601String());
      if (page.length < 500) break;
    }
    return (pulled, conflicts);
  }

  Future<int> _push(String userId) async {
    final dirty = <(SyncEntity, String, Map)>[];
    for (final e in boxes.entries) {
      for (final key in e.value.keys) {
        final v = e.value.get(key);
        if (v is Map && _isMine(v, userId) && SyncMeta.fromJson(v).needsSync) dirty.add((e.key, '$key', v));
      }
    }
    var pushed = 0;
    for (var i = 0; i < dirty.length; i += batchSize) {
      final batch = dirty.sublist(i, i + batchSize > dirty.length ? dirty.length : i + batchSize);
      await remote.push(userId, [
        for (final (entity, key, v) in batch)
          RemoteRecord(
            entity: entity,
            key: key,
            data: SyncMeta.stripped(v),
            updatedAt: SyncMeta.fromJson(v).updatedAt,
            isDeleted: v['is_deleted'] == true,
          ),
      ]);
      // 标记已同步：只在推送期间没有被再次修改时才写 synced_at
      for (final (entity, key, v) in batch) {
        final box = boxes[entity]!;
        final now = box.get(key);
        if (now is! Map || now['updated_at'] != v['updated_at']) continue;
        final m = SyncMeta.fromJson(now);
        await box.put(key, {...now, ...m.copyWith(userId: userId, syncedAt: m.updatedAt).toJson()});
      }
      pushed += batch.length;
    }
    return pushed;
  }

  /// 手动处理冲突：[merge] 为 true 时合并（生词本单词取并集），否则改用被覆盖的那一版。
  /// 结果作为一次新的本地修改写入，下次同步时推送到云端。
  Future<void> resolveConflict(SyncConflict c, {bool merge = false}) async {
    final box = boxes[c.entity];
    final discarded = c.discarded;
    if (box == null || discarded == null) return;
    final current = box.get(c.key);
    final currentMap = current is Map ? current : const {};
    Map<String, dynamic> data;
    var deleted = c.discardedDeleted;
    if (merge && c.canMerge) {
      final seen = <String>{};
      final words = <dynamic>[];
      for (final w in [...((currentMap['words'] as List?) ?? const []), ...((discarded['words'] as List?) ?? const [])]) {
        final id = w is Map ? '${w['word']}'.toLowerCase() : '$w';
        if (seen.add(id)) words.add(w);
      }
      data = {...SyncMeta.stripped(currentMap), ...{if (currentMap.isEmpty) ...discarded}, 'words': words};
      deleted = false;
    } else {
      data = Map<String, dynamic>.from(discarded);
    }
    final meta = SyncMeta.fromJson(currentMap).touch(deleted: deleted);
    await box.put(c.key, {...data, ...meta.toJson()});
  }

  /// 切换账号 / 退出登录时可调用：清除该账号的拉取游标，下次登录全量拉取。
  Future<void> resetCursor(String userId) => meta.delete(_cursorKey(userId));
}
