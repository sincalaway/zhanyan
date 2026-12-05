// 核心业务逻辑单元测试：记忆引擎、自然拼读、口语评分、单词模型、打卡计算。
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/models/user_progress.dart';
import 'package:zhanyan/core/models/word.dart';
import 'package:zhanyan/core/services/phonics_service.dart';
import 'package:zhanyan/core/services/speech_service.dart';
import 'package:zhanyan/core/services/srs_engine.dart';
import 'package:zhanyan/core/utils/date_utils.dart';

void main() {
  group('SrsEngine', () {
    const srs = SrsEngine();
    final t0 = DateTime(2026, 1, 1, 10);

    test('一次答对的新词进入 stage 1，明天复习', () {
      final p = srs.learnNew('apple', RecallResult.good, now: t0);
      expect(p.stage, 1);
      expect(p.status, WordStatus.learning);
      expect(p.nextReviewAt, DateTime(2026, 1, 2, 4));
      expect(p.isDue(t0), isFalse);
    });

    test('出错的新词进入 stage 0，5 分钟后复习', () {
      final p = srs.learnNew('apple', RecallResult.forgot, now: t0);
      expect(p.stage, 0);
      expect(p.nextReviewAt, t0.add(const Duration(minutes: 5)));
    });

    test('连续答对逐级升阶，最终掌握', () {
      var p = srs.learnNew('apple', RecallResult.good, now: t0);
      for (var i = 0; i < 4; i++) {
        p = srs.review(p, RecallResult.good, now: t0);
      }
      expect(p.stage, 5);
      expect(p.status, WordStatus.mastered);
    });

    test('答错回退两级并记遗忘', () {
      var p = srs.learnNew('apple', RecallResult.good, now: t0);
      p = srs.review(p, RecallResult.good, now: t0);
      p = srs.review(p, RecallResult.good, now: t0); // stage 3
      p = srs.review(p, RecallResult.forgot, now: t0);
      expect(p.stage, 1);
      expect(p.lapses, 1);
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

  group('LocalPronunciationAssessor', () {
    final a = LocalPronunciationAssessor();
    test('识别完全一致时高分', () async {
      final r = await a.assess(
        reference: 'Time is precious.',
        recognized: 'time is precious',
        duration: const Duration(milliseconds: 1400),
      );
      expect(r.simulated, isFalse);
      expect(r.tokens.every((t) => !t.isWeak), isTrue);
      expect(r.overall, greaterThanOrEqualTo(80));
    });

    test('漏读的单词被标记为薄弱', () async {
      final r = await a.assess(
        reference: 'Time is precious.',
        recognized: 'time is',
        duration: const Duration(milliseconds: 1400),
      );
      expect(r.tokens.last.isWeak, isTrue);
    });

    test('无识别结果时为模拟评分', () async {
      final r = await a.assess(reference: 'apple', duration: const Duration(seconds: 1));
      expect(r.simulated, isTrue);
      expect(r.tokens, isNotEmpty);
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
