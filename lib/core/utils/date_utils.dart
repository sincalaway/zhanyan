/// 日期工具。
library;

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String todayKey() => dateKey(DateTime.now());

DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);

/// 计算截至今天的连续打卡天数（今天未打卡时从昨天开始往前数）。
int calcStreak(Set<String> checkedDays, {DateTime? now}) {
  var day = startOfDay(now ?? DateTime.now());
  if (!checkedDays.contains(dateKey(day))) {
    day = day.subtract(const Duration(days: 1));
  }
  var streak = 0;
  while (checkedDays.contains(dateKey(day))) {
    streak++;
    day = day.subtract(const Duration(days: 1));
  }
  return streak;
}

/// 历史最长连续天数。
int calcLongestStreak(Set<String> checkedDays) {
  if (checkedDays.isEmpty) return 0;
  final days = checkedDays.map(DateTime.parse).toList()..sort();
  var best = 1, cur = 1;
  for (var i = 1; i < days.length; i++) {
    if (days[i].difference(days[i - 1]).inDays == 1) {
      cur++;
      if (cur > best) best = cur;
    } else {
      cur = 1;
    }
  }
  return best;
}
