/// 科学记忆引擎：基于艾宾浩斯遗忘曲线的间隔复习算法。
///
/// ## 核心思想
/// 艾宾浩斯发现：新学的内容在 1 天内遗忘最快，之后逐渐放缓；每复习一次，
/// 遗忘曲线就会变得更平缓。因此复习间隔应当「先密后疏」。
///
/// ## 阶段与间隔
/// 斩言把每个单词的记忆强度量化为 stage（0~[maxStage]），每个 stage 对应
/// 一个复习间隔（[intervals]）：
///
/// ```
/// stage:   0     1     2     3     4      5      6      7      8
/// 间隔:   5分钟  1天   2天   4天   7天   15天   30天   60天   120天
/// ```
///
/// ## 规则
/// - 初次学习并通过检验 → stage = 1（明天复习）；学习时答错过 → stage = 0（当天稍后再复习）。
/// - 复习答对 → stage + 1，按新 stage 的间隔安排下次复习；
/// - 复习答错 → stage 回退 2 级（不低于 0），记一次遗忘（lapse），5 分钟后即可再次复习；
/// - 用户「斩」掉的词 → 直接标记掌握，不再安排复习。
///
/// 该类为纯函数实现，不依赖 Flutter，便于单元测试与将来替换为 SM-2 / FSRS 等算法。
library;

import '../models/user_progress.dart';

/// 一次作答的结果。
enum RecallResult {
  /// 答错 / 不认识。
  forgot,

  /// 答对，但本轮学习中出错过（模糊）。
  hard,

  /// 一次答对。
  good,
}

class SrsEngine {
  const SrsEngine();

  static const intervals = <Duration>[
    Duration(minutes: 5),
    Duration(days: 1),
    Duration(days: 2),
    Duration(days: 4),
    Duration(days: 7),
    Duration(days: 15),
    Duration(days: 30),
    Duration(days: 60),
    Duration(days: 120),
  ];

  static int get maxStage => intervals.length - 1;

  /// 新词首次学习完成后生成进度。
  UserProgress learnNew(String wordId, RecallResult result, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final stage = result == RecallResult.good ? 1 : 0;
    return UserProgress(
      wordId: wordId,
      stage: stage,
      firstLearnedAt: t,
      lastReviewedAt: t,
      nextReviewAt: _schedule(t, stage),
      correctCount: result == RecallResult.forgot ? 0 : 1,
      wrongCount: result == RecallResult.good ? 0 : 1,
    );
  }

  /// 复习一次后更新进度。
  UserProgress review(UserProgress p, RecallResult result, {DateTime? now}) {
    final t = now ?? DateTime.now();
    switch (result) {
      case RecallResult.good:
        final stage = (p.stage + 1).clamp(0, maxStage);
        return p.copyWith(
          stage: stage,
          lastReviewedAt: t,
          nextReviewAt: _schedule(t, stage),
          correctCount: p.correctCount + 1,
        );
      case RecallResult.hard:
        // 模糊：保持当前阶段，但至少为 1，按该间隔再复习一次。
        final stage = p.stage.clamp(1, maxStage);
        return p.copyWith(
          stage: stage,
          lastReviewedAt: t,
          nextReviewAt: _schedule(t, stage),
          correctCount: p.correctCount + 1,
          wrongCount: p.wrongCount + 1,
        );
      case RecallResult.forgot:
        final stage = (p.stage - 2).clamp(0, maxStage);
        return p.copyWith(
          stage: stage,
          lastReviewedAt: t,
          nextReviewAt: t.add(intervals[0]),
          wrongCount: p.wrongCount + 1,
          lapses: p.lapses + 1,
        );
    }
  }

  /// 「斩」：标记为已掌握。
  UserProgress slash(String wordId, UserProgress? p, {DateTime? now}) {
    final t = now ?? DateTime.now();
    return (p ?? UserProgress(wordId: wordId, firstLearnedAt: t)).copyWith(
      stage: maxStage,
      slashed: true,
      lastReviewedAt: t,
      nextReviewAt: t.add(const Duration(days: 3650)),
    );
  }

  /// 天级别的间隔统一安排到目标日的凌晨 4 点，避免「差几分钟没到期」的困扰。
  DateTime _schedule(DateTime from, int stage) {
    final d = intervals[stage];
    if (d.inDays == 0) return from.add(d);
    final day = DateTime(from.year, from.month, from.day).add(Duration(days: d.inDays));
    return day.add(const Duration(hours: 4));
  }
}
