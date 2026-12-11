// FSRS 排期：旧进度迁移、评分映射、时区处理、复习预测。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:zhanyan/core/models/app_settings.dart';
import 'package:zhanyan/core/models/user_progress.dart';
import 'package:zhanyan/core/providers.dart';
import 'package:zhanyan/core/services/srs_engine.dart';
import 'package:zhanyan/features/learn/learn_session.dart';

Map<String, dynamic> legacyJson(String id, int stage, DateTime last, DateTime next,
        {bool slashed = false, int lapses = 0}) =>
    {
      'wordId': id,
      'stage': stage,
      'slashed': slashed,
      'first': last.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
      'last': last.millisecondsSinceEpoch,
      'next': next.millisecondsSinceEpoch,
      'correct': stage,
      'wrong': lapses,
      'lapses': lapses,
      'user_id': 'u1',
      'updated_at': '2026-11-01T00:00:00.000Z',
      'synced_at': '2026-11-01T00:00:00.000Z',
      'is_deleted': false,
    };

void main() {
  final now = DateTime(2026, 12, 11, 12);

  group('旧进度迁移', () {
    test('保留到期时间，按阶段推算 stability / difficulty', () {
      final last = now.subtract(const Duration(days: 3));
      final next = now.add(const Duration(days: 4));
      final p = UserProgress.fromJson(legacyJson('apple', 4, last, next));
      expect(p.nextReviewAt, next);
      expect(p.card.due, next.toUtc());
      expect(p.card.state.name, 'review');
      expect(p.card.stability, closeTo(7, 0.01)); // 实际排定间隔 7 天
      expect(p.card.difficulty, inInclusiveRange(1, 10));
      expect(p.stage, 4);
    });

    test('确定性 & 可重入：多次换算结果一致，写回后不再变化', () {
      final j = legacyJson('cat', 2, now, now.add(const Duration(days: 2)), lapses: 2);
      final a = UserProgress.fromJson(j).toJson();
      final b = UserProgress.fromJson(j).toJson();
      expect(a['fsrs'], b['fsrs']);
      final again = UserProgress.fromJson(a).toJson();
      expect(again['fsrs'], a['fsrs']);
      // 遗忘多的词更难
      final easy = UserProgress.fromJson(legacyJson('dog', 2, now, now.add(const Duration(days: 2))));
      expect(UserProgress.fromJson(j).card.difficulty! > easy.card.difficulty!, isTrue);
    });

    test('同步字段原样保留，不刷新 updated_at', () {
      final p = UserProgress.fromJson(legacyJson('apple', 3, now, now.add(const Duration(days: 4))));
      final j = p.toJson();
      expect(j['user_id'], 'u1');
      expect(j['updated_at'], '2026-11-01T00:00:00.000Z');
      expect(j['synced_at'], '2026-11-01T00:00:00.000Z');
      expect(j['is_deleted'], false);
    });

    test('stage 0 进入重学，被斩的词保持不到期', () {
      final p0 = UserProgress.fromJson(legacyJson('a', 0, now, now.add(const Duration(minutes: 5))));
      expect(p0.card.state.name, 'relearning');
      final s = UserProgress.fromJson(
          legacyJson('b', 8, now, now.add(const Duration(days: 3650)), slashed: true));
      expect(s.isDue(now.add(const Duration(days: 1000))), isFalse);
    });

    test('Hive 批量迁移：不丢词、不新增到期、可重入', () async {
      final dir = Directory.systemTemp.createTempSync('fsrs');
      Hive.init(dir.path);
      final progress = await Hive.openBox('p_${now.microsecond}');
      final meta = await Hive.openBox('m_${now.microsecond}');
      for (var i = 0; i < 200; i++) {
        final stage = i % 9;
        final last = now.subtract(Duration(days: i % 5));
        final next = now.add(Duration(days: (i % 30) - 3, hours: i % 7));
        await progress.put('w$i', legacyJson('w$i', stage, last, next));
      }
      final dueBefore = progress.values.where((v) => !DateTime.fromMillisecondsSinceEpoch(v['next'] as int).isAfter(now)).length;
      expect(migrateProgressToFsrs(progress, meta), 200);
      expect(progress.length, 200);
      expect(progress.values.every((v) => v['fsrs'] is Map), isTrue);
      final migrated = progress.values.map((v) => UserProgress.fromJson(v as Map)).toList();
      expect(migrated.where((p) => p.isDue(now)).length, dueBefore);
      // 再跑一次什么都不做
      expect(migrateProgressToFsrs(progress, meta), 0);
      await meta.delete(kFsrsMigratedKey);
      expect(migrateProgressToFsrs(progress, meta), 0);
      await Hive.close();
      dir.deleteSync(recursive: true);
    });

    test('Hive / JSON 往返后数字类型变化也能读', () {
      final p = SrsEngine(enableFuzzing: false).learnNew('x', RecallResult.good, now: now);
      final j = p.toJson();
      final f = Map<String, dynamic>.from(j['fsrs'] as Map);
      f['stability'] = (f['stability'] as double).round(); // int
      final back = UserProgress.fromJson({...j, 'fsrs': f});
      expect(back.card.stability, isA<double>());
    });
  });

  group('评分映射', () {
    test('作答 → Rating', () {
      expect(RecallResult.forgot.rating.name, 'again');
      expect(RecallResult.hard.rating.name, 'hard');
      expect(RecallResult.good.rating.name, 'good');
      expect(RecallResult.easy.rating.name, 'easy');
    });

    test('会话自动判分 → 四档', () {
      expect(LearnSession.recallFor(wasMistaken: true, elapsed: Duration.zero, learning: true),
          RecallResult.forgot);
      expect(LearnSession.recallFor(wasMistaken: false, elapsed: const Duration(seconds: 1), learning: false),
          RecallResult.easy);
      expect(LearnSession.recallFor(wasMistaken: false, elapsed: const Duration(seconds: 5), learning: false),
          RecallResult.good);
      expect(LearnSession.recallFor(wasMistaken: false, elapsed: const Duration(seconds: 12), learning: false),
          RecallResult.hard);
    });

    test('Easy > Good > Hard 的间隔', () {
      final srs = SrsEngine(enableFuzzing: false);
      var p = srs.learnNew('w', RecallResult.good, now: now);
      final t = p.nextReviewAt;
      DateTime next(RecallResult r) => srs.review(p, r, now: t).nextReviewAt;
      expect(next(RecallResult.easy).isAfter(next(RecallResult.good)), isTrue);
      expect(next(RecallResult.good).isAfter(next(RecallResult.hard)), isTrue);
    });

    test('目标保持率越高，间隔越短；设置默认 0.9 且有上下限', () {
      final lo = SrsEngine(desiredRetention: 0.8, enableFuzzing: false);
      final hi = SrsEngine(desiredRetention: 0.95, enableFuzzing: false);
      final a = lo.review(lo.learnNew('w', RecallResult.good, now: now), RecallResult.good, now: now.add(const Duration(days: 3)));
      final b = hi.review(hi.learnNew('w', RecallResult.good, now: now), RecallResult.good, now: now.add(const Duration(days: 3)));
      expect(a.nextReviewAt.isAfter(b.nextReviewAt), isTrue);
      expect(const AppSettings().desiredRetention, 0.9);
      expect(AppSettings.fromJson({'desiredRetention': 0.5}).desiredRetention, 0.7);
      expect(SrsEngine(desiredRetention: 1.2).desiredRetention, 0.97);
    });
  });

  group('时区', () {
    test('本地时间与同一时刻的 UTC 输入结果一致，卡片内部一律 UTC', () {
      final srs = SrsEngine(enableFuzzing: false);
      final a = srs.learnNew('w', RecallResult.good, now: now);
      final b = srs.learnNew('w', RecallResult.good, now: now.toUtc());
      expect(a.card.due, b.card.due);
      expect(a.card.due.isUtc, isTrue);
      expect(a.card.lastReview!.isUtc, isTrue);
      expect((a.toJson()['fsrs'] as Map)['due'], endsWith('Z'));
    });

    test('天级间隔对齐到到期日当地 04:00，短间隔不对齐', () {
      final d = SrsEngine.alignDue(now.add(const Duration(days: 3, hours: 5)).toUtc(), from: now);
      expect(d.toLocal().hour, 4);
      final short = now.add(const Duration(minutes: 10)).toUtc();
      expect(SrsEngine.alignDue(short, from: now), short);
    });

    test('复习预测按本地日期分桶，逾期计入今天', () {
      final srs = SrsEngine(enableFuzzing: false);
      final overdue = srs.learnNew('a', RecallResult.forgot, now: now.subtract(const Duration(days: 2)));
      final tomorrow = UserProgress.fromJson(legacyJson('b', 1, now, DateTime(now.year, now.month, now.day + 1, 4)));
      final slashed = srs.slash('c', null, now: now);
      final f = reviewForecast([overdue, tomorrow, slashed], now: now);
      expect(f.length, 7);
      expect(f[0], 1);
      expect(f[1], 1);
      expect(f.fold<int>(0, (s, v) => s + v), 2);
    });
  });
}
