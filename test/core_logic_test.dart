// 核心业务逻辑单元测试：记忆引擎、自然拼读、口语评分、单词模型、打卡计算。
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/models/user_progress.dart';
import 'package:zhanyan/core/models/word.dart';
import 'package:zhanyan/core/services/phonics_service.dart';
import 'package:zhanyan/core/services/srs_engine.dart';
import 'package:zhanyan/core/utils/date_utils.dart';

void main() {
  group('SrsEngine（FSRS）', () {
    final srs = SrsEngine(enableFuzzing: false);
    final t0 = DateTime(2026, 1, 1, 10);

    test('一次答对的新词进入复习，几天后到期（对齐当地 4 点）', () {
      final p = srs.learnNew('apple', RecallResult.good, now: t0);
      expect(p.card.state.name, 'review');
      expect(p.nextReviewAt.hour, 4);
      expect(p.nextReviewAt.isAfter(t0.add(const Duration(hours: 12))), isTrue);
      expect(p.isDue(t0), isFalse);
      expect(p.status, WordStatus.learning);
    });

    test('出错的新词 10 分钟后再复习', () {
      final p = srs.learnNew('apple', RecallResult.forgot, now: t0);
      expect(p.stage, 0);
      expect(p.nextReviewAt, t0.add(const Duration(minutes: 10)));
    });

    test('按时复习答对，间隔越来越长，最终掌握', () {
      var p = srs.learnNew('apple', RecallResult.good, now: t0);
      var lastGap = Duration.zero;
      for (var i = 0; i < 4; i++) {
        final t = p.nextReviewAt;
        p = srs.review(p, RecallResult.good, now: t);
        final gap = p.nextReviewAt.difference(t);
        expect(gap > lastGap, isTrue);
        lastGap = gap;
      }
      expect(p.status, WordStatus.mastered);
    });

    test('复习答错记遗忘、稳定性下降', () {
      var p = srs.learnNew('apple', RecallResult.good, now: t0);
      p = srs.review(p, RecallResult.good, now: p.nextReviewAt);
      final before = p.card.stability!;
      p = srs.review(p, RecallResult.forgot, now: p.nextReviewAt);
      expect(p.lapses, 1);
      expect(p.card.stability! < before, isTrue);
    });

    test('斩：直接掌握且永不到期', () {
      final p = srs.slash('apple', null, now: t0);
      expect(p.slashed, isTrue);
      expect(p.status, WordStatus.mastered);
      expect(p.isDue(t0.add(const Duration(days: 365))), isFalse);
    });
  });

  group('PhonicsService', () {
    const ph = PhonicsService();
    test('音节拆分', () {
      expect(ph.syllables('umbrella'), ['um', 'brel', 'la']);
      expect(ph.syllables('teacher').length, 2);
      expect(ph.syllables('cake'), ['cake']);
      expect(ph.syllables('table'), ['ta', 'ble']);
      expect(ph.syllables('information').last, 'tion');
    });

    test('拼读规则标注', () {
      final rules = ph.analyze('cake').expand((c) => c.rules).join();
      expect(rules, contains('魔术 e'));
      final r2 = ph.analyze('teacher').expand((c) => c.rules).join();
      expect(r2, contains('ea'));
    });
  });

  group('Word', () {
    const w = Word(word: 'abandon', meaning: 'v. 放弃；抛弃', example: 'They had to abandon the car.');
    test('例句挖空', () => expect(w.exampleWithBlank, 'They had to _____ the car.'));
    test('简短释义', () => expect(w.shortMeaning, '放弃；抛弃'));
  });

  test('连续打卡计算', () {
    final now = DateTime(2026, 3, 10);
    final days = {'2026-03-10', '2026-03-09', '2026-03-08', '2026-03-05'};
    expect(calcStreak(days, now: now), 3);
    expect(calcStreak({'2026-03-09'}, now: now), 1);
    expect(calcLongestStreak(days), 3);
  });
}
