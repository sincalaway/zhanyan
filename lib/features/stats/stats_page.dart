/// 学习数据统计 & 成就系统。
///
/// - 概览：已学 / 掌握率 / 连续打卡 / 最长连续 / 学习时长 / 正确率；
/// - 单词状态分布（新词外的 学习中 / 熟悉 / 掌握 堆叠条）；
/// - 近 14 天学习量柱状图（新学 + 复习）；
/// - 打卡日历（月视图，可翻月）；
/// - 成就墙（轻量游戏化，进度条显示距离解锁还差多少）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/daily_record.dart';
import '../../core/models/user_progress.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/widgets/common.dart';

class StatsPage extends ConsumerWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statsProvider);
    final records = ref.watch(recordsProvider);
    final achievements = ref.watch(achievementsProvider);
    final minutes = (s.totalSeconds / 60).round();

    final overview = SectionCard(
      title: '学习概览',
      child: GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.25,
        children: [
          MetricTile(label: '已学单词', value: '${s.learned}', icon: Icons.menu_book_rounded),
          MetricTile(label: '掌握率', value: '${(s.masteryRate * 100).round()}%', color: AppColors.success, icon: Icons.verified_rounded),
          MetricTile(label: '连续打卡', value: '${s.streak}天', color: AppColors.warm, icon: Icons.local_fire_department_rounded),
          MetricTile(label: '最长连续', value: '${s.longestStreak}天', color: AppColors.danger, icon: Icons.emoji_events_rounded),
          MetricTile(label: '学习时长', value: '$minutes分', color: const Color(0xFF8E44AD), icon: Icons.timer_rounded),
          MetricTile(label: '正确率', value: '${(s.accuracy * 100).round()}%', color: const Color(0xFF0ABDE3), icon: Icons.check_circle_rounded),
        ],
      ),
    );

    final distribution = SectionCard(title: '单词状态分布', child: _StatusBar(count: s.statusCount));
    final forecast = ref.watch(reviewForecastProvider);
    final forecastCard = SectionCard(
      title: '复习预测',
      trailing: Text('今天到期 ${forecast.first}'),
      child: _ForecastChart(counts: forecast),
    );
    final chart = SectionCard(title: '近 14 天学习量', child: _BarChart(records: records));
    final calendar = SectionCard(title: '打卡日历', child: _MonthCalendar(checked: s.checkedDays));
    final wall = SectionCard(
      title: '成就墙',
      trailing: Text('${achievements.where((a) => a.unlocked).length}/${achievements.length}'),
      child: LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 110).floor().clamp(3, 6);
        return GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.78,
          children: [
            for (final a in achievements)
              Tooltip(
                message: '${a.description}（${a.current.clamp(0, a.target)}/${a.target}）',
                triggerMode: TooltipTriggerMode.tap,
                child: Opacity(
                  opacity: a.unlocked ? 1 : 0.45,
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: a.unlocked ? AppColors.warm.withValues(alpha: 0.18) : Colors.grey.withValues(alpha: 0.15),
                        ),
                        child: Text(a.emoji, style: const TextStyle(fontSize: 28)),
                      ),
                      const SizedBox(height: 6),
                      Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(value: a.progress, minHeight: 4, color: AppColors.warm),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      }),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('学习数据')),
      body: LayoutBuilder(builder: (context, c) {
        const gap = SizedBox(height: 16, width: 16);
        if (c.maxWidth >= 900) {
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(children: [overview, gap, distribution, gap, chart])),
                gap,
                Expanded(child: Column(children: [forecastCard, gap, calendar, gap, wall])),
              ]),
            ],
          );
        }
        return ContentConstraint(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [overview, gap, forecastCard, gap, distribution, gap, chart, gap, calendar, gap, wall],
          ),
        );
      }),
    );
  }
}

/// 未来 7 天每天到期的单词数（FSRS 排期）。
class _ForecastChart extends StatelessWidget {
  const _ForecastChart({required this.counts});
  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxV = counts.fold<int>(1, (m, v) => v > m ? v : m);
    const labels = ['今天', '明天', '后天'];
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 110,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < counts.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text('${counts[i]}', style: theme.textTheme.labelSmall),
                        const SizedBox(height: 2),
                        Container(
                          height: 70 * counts[i] / maxV + 2,
                          decoration: BoxDecoration(
                            color: i == 0 ? AppColors.warm : theme.colorScheme.primary.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          i < labels.length ? labels[i] : '${now.add(Duration(days: i)).month}/${now.add(Duration(days: i)).day}',
                          style: theme.textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text('按 FSRS 记忆模型排期，目标保持率可在设置中调整', style: theme.textTheme.bodySmall),
      ],
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.count});
  final Map<WordStatus, int> count;

  @override
  Widget build(BuildContext context) {
    final shown = [WordStatus.learning, WordStatus.familiar, WordStatus.mastered];
    final total = shown.fold<int>(0, (s, k) => s + (count[k] ?? 0));
    if (total == 0) return const Text('开始背单词后，这里会显示记忆进度');
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 16,
            child: Row(
              children: [
                for (final k in shown)
                  if ((count[k] ?? 0) > 0)
                    Expanded(flex: count[k]!, child: Container(color: StatusChip.colorOf(k))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (final k in shown)
              Row(children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: StatusChip.colorOf(k), shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text('${k.label} ${count[k] ?? 0}'),
              ]),
          ],
        ),
      ],
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.records});
  final Map<String, DailyRecord> records;

  @override
  Widget build(BuildContext context) {
    final today = startOfDay(DateTime.now());
    final days = [for (var i = 13; i >= 0; i--) today.subtract(Duration(days: i))];
    final values = [
      for (final d in days)
        (records[dateKey(d)]?.newLearned ?? 0, records[dateKey(d)]?.reviewed ?? 0),
    ];
    final maxV = values.map((v) => v.$1 + v.$2).fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      children: [
        SizedBox(
          height: 140,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Tooltip(
                    message: '${days[i].month}/${days[i].day} 新学 ${values[i].$1} · 复习 ${values[i].$2}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: 120 * values[i].$2 / maxV,
                            decoration: const BoxDecoration(
                              color: AppColors.warm,
                              borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
                            ),
                          ),
                          Container(height: 120 * values[i].$1 / maxV, color: AppColors.primary),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < days.length; i++)
              Expanded(
                child: Text(i.isEven ? '${days[i].day}' : '',
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _legend(AppColors.primary, '新学'),
          const SizedBox(width: 16),
          _legend(AppColors.warm, '复习'),
        ]),
      ],
    );
  }

  Widget _legend(Color c, String t) => Row(children: [
        Container(width: 10, height: 10, color: c),
        const SizedBox(width: 4),
        Text(t, style: const TextStyle(fontSize: 12)),
      ]);
}

class _MonthCalendar extends StatefulWidget {
  const _MonthCalendar({required this.checked});
  final Set<String> checked;

  @override
  State<_MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<_MonthCalendar> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final first = _month;
    final daysInMonth = DateTime(first.year, first.month + 1, 0).day;
    final offset = first.weekday - 1;
    final today = startOfDay(DateTime.now());
    final checkedThisMonth = [
      for (var d = 1; d <= daysInMonth; d++)
        if (widget.checked.contains(dateKey(DateTime(first.year, first.month, d)))) d,
    ].length;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            ),
            Expanded(
              child: Text('${first.year} 年 ${first.month} 月 · 打卡 $checkedThisMonth 天',
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final n in ['一', '二', '三', '四', '五', '六', '日'])
              Center(child: Text(n, style: Theme.of(context).textTheme.labelSmall)),
            for (var i = 0; i < offset; i++) const SizedBox(),
            for (var d = 1; d <= daysInMonth; d++)
              Builder(builder: (context) {
                final day = DateTime(first.year, first.month, d);
                final checked = widget.checked.contains(dateKey(day));
                final isToday = day == today;
                return Container(
                  margin: const EdgeInsets.all(3),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: checked ? AppColors.warm : null,
                    border: isToday ? Border.all(color: AppColors.primary, width: 2) : null,
                  ),
                  child: Text('$d',
                      style: TextStyle(
                        color: checked ? Colors.white : null,
                        fontWeight: checked || isToday ? FontWeight.w700 : null,
                      )),
                );
              }),
          ],
        ),
      ],
    );
  }
}
