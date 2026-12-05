/// 今日学习计划（ReviewPlan）。
///
/// 每次打开首页时由 `todayPlanProvider` 根据「当前词书 + 每日目标 + 所有进度」实时计算：
/// - [newWords]：当前词书中尚未学习的词，取前 (每日目标 - 今日已学) 个；
/// - [reviewWords]：所有到期需要复习的词（跨词书），按到期时间排序；
/// - [learnedToday] / [reviewedToday]：今日已完成数量，用于进度条。
library;

import 'word.dart';

class ReviewPlan {
  const ReviewPlan({
    required this.newWords,
    required this.reviewWords,
    required this.dailyGoal,
    required this.learnedToday,
    required this.reviewedToday,
  });

  final List<Word> newWords;
  final List<Word> reviewWords;
  final int dailyGoal;
  final int learnedToday;
  final int reviewedToday;

  /// 今日总任务量 = 新词目标 + (已复习 + 待复习)。
  int get totalTasks => dailyGoal + reviewedToday + reviewWords.length;
  int get doneTasks => learnedToday.clamp(0, dailyGoal) + reviewedToday;
  double get progress => totalTasks == 0 ? 1 : (doneTasks / totalTasks).clamp(0, 1);
  bool get allDone => newWords.isEmpty && reviewWords.isEmpty;
}
