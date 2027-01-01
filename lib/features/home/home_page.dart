/// 首页：今日计划卡片 + 快速入口 + 本周打卡。
///
/// 今日计划由 `todayPlanProvider` 实时计算（新词 + 到期复习词），
/// 学习完成后返回首页数字会自动刷新。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/widgets/common.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 6) return '夜深了，早点休息';
    if (h < 11) return '早上好';
    if (h < 14) return '中午好';
    if (h < 18) return '下午好';
    return '晚上好';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(todayPlanProvider);
    final book = ref.watch(currentBookProvider);
    final stats = ref.watch(statsProvider);
    final progress = ref.watch(progressProvider);
    final learnedInBook = book.words.where((w) => progress.containsKey(w.id)).length;
    final wide = isWide(context);

    final planCard = _PlanCard(
      newCount: plan.newWords.length,
      reviewCount: plan.reviewWords.length,
      learnedToday: plan.learnedToday,
      reviewedToday: plan.reviewedToday,
      goal: plan.dailyGoal,
      progress: plan.progress,
      bookName: book.name,
      bookProgress: book.wordCount == 0 ? 0 : learnedInBook / book.wordCount,
      bookText: '$learnedInBook / ${book.wordCount}',
    );

    final quick = _QuickEntries(reviewCount: plan.reviewWords.length);
    final week = _WeekStrip(checkedDays: stats.checkedDays, streak: stats.streak);

    return Scaffold(
      body: SafeArea(
        child: ContentConstraint(
          maxWidth: 1100,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Row(
                children: [
                  if (!wide) ...[const AppLogo(size: 48), const SizedBox(width: 14)],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_greeting(),
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text('每天进步一点点，坚持就是胜利',
                            style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                      ],
                    ),
                  ),
                  _StreakBadge(streak: stats.streak),
                ],
              ),
              const SizedBox(height: 16),
              const _SearchBar(),
              const SizedBox(height: 20),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: planCard),
                    const SizedBox(width: 20),
                    Expanded(flex: 2, child: Column(children: [quick, const SizedBox(height: 20), week])),
                  ],
                )
              else ...[
                planCard,
                const SizedBox(height: 20),
                quick,
                const SizedBox(height: 20),
                week,
              ],
              const SizedBox(height: 20),
              _MoreEntries(),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreakBadge extends StatelessWidget {
  const _StreakBadge({required this.streak});
  final int streak;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.warm.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Text('🔥', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 4),
          Text('$streak 天',
              style: const TextStyle(color: AppColors.warm, fontWeight: FontWeight.w800, fontSize: 16)),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.newCount,
    required this.reviewCount,
    required this.learnedToday,
    required this.reviewedToday,
    required this.goal,
    required this.progress,
    required this.bookName,
    required this.bookProgress,
    required this.bookText,
  });

  final int newCount, reviewCount, learnedToday, reviewedToday, goal;
  final double progress, bookProgress;
  final String bookName, bookText;

  @override
  Widget build(BuildContext context) {
    final allDone = newCount == 0 && reviewCount == 0;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3A7BFD), Color(0xFF5C9DFF)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.3),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('今日计划',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              const Spacer(),
              InkWell(
                onTap: () => context.go('/books'),
                child: Row(
                  children: [
                    Text(bookName, style: const TextStyle(color: Colors.white70)),
                    const Icon(Icons.chevron_right_rounded, color: Colors.white70),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _bigNumber('$newCount', '待学新词', '今日已学 $learnedToday / $goal'),
              Container(width: 1, height: 56, color: Colors.white24),
              _bigNumber('$reviewCount', '待复习', '今日已复习 $reviewedToday'),
            ],
          ),
          const SizedBox(height: 18),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation(AppColors.warm),
            ),
          ),
          const SizedBox(height: 6),
          Text('今日完成 ${(progress * 100).round()}% · 词书进度 $bookText',
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.primary,
                  ),
                  onPressed: newCount == 0 ? null : () => context.push('/learn'),
                  child: Text(allDone ? '今日已完成 🎉' : '开始背单词'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.warm,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: reviewCount == 0 ? null : () => context.push('/review'),
                  child: Text(reviewCount == 0 ? '暂无复习' : '复习 $reviewCount'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bigNumber(String n, String label, String sub) => Expanded(
        child: Column(
          children: [
            Text(n, style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900)),
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
      );
}

class _QuickEntries extends StatelessWidget {
  const _QuickEntries({required this.reviewCount});
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    final items = [
      ('🖼️', '背单词', '/learn', const Color(0xFF3A7BFD), false),
      ('🔁', '复习', '/review', AppColors.warm, false),
      ('📖', '阅读', '/reading', AppColors.success, true),
      ('🎙️', '口语', '/speaking', const Color(0xFF8E44AD), false),
    ];
    return GridView.count(
      crossAxisCount: 4,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      children: [
        for (final it in items)
          Material(
            color: it.$4.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => it.$5 ? context.go(it.$3) : context.push(it.$3),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Badge(
                    isLabelVisible: it.$3 == '/review' && reviewCount > 0,
                    label: Text('$reviewCount'),
                    child: Text(it.$1, style: const TextStyle(fontSize: 28)),
                  ),
                  const SizedBox(height: 6),
                  Text(it.$2, style: TextStyle(fontWeight: FontWeight.w600, color: it.$4)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.checkedDays, required this.streak});
  final Set<String> checkedDays;
  final int streak;

  @override
  Widget build(BuildContext context) {
    final today = startOfDay(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    const names = ['一', '二', '三', '四', '五', '六', '日'];
    return SectionCard(
      title: '本周打卡',
      trailing: TextButton(onPressed: () => context.push('/stats'), child: const Text('学习数据')),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 7; i++)
            Builder(builder: (context) {
              final d = monday.add(Duration(days: i));
              final checked = checkedDays.contains(dateKey(d));
              final isToday = d == today;
              return Column(
                children: [
                  Text(names[i], style: TextStyle(color: Theme.of(context).colorScheme.outline, fontSize: 12)),
                  const SizedBox(height: 6),
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: checked ? AppColors.warm : Colors.transparent,
                      border: Border.all(
                        color: isToday ? AppColors.primary : Theme.of(context).dividerColor,
                        width: isToday ? 2 : 1,
                      ),
                    ),
                    child: checked
                        ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                        : Text('${d.day}', style: const TextStyle(fontSize: 12)),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }
}

class _MoreEntries extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final items = [
      (Icons.document_scanner_rounded, '拍照识别', '拍照或上传图片，点读·翻译·跟读', '/photo-read', const Color(0xFF00A3A3)),
      (Icons.record_voice_over_rounded, '音标 & 自然拼读', '核心音标卡片 + 拼读规则', '/phonics', AppColors.primary),
      (Icons.speed_rounded, '词汇量测试', '3 分钟测出你的词汇量', '/vocab-test', AppColors.success),
      (Icons.emoji_events_rounded, '学习数据 & 成就', '日历、掌握率、勋章墙', '/stats', AppColors.warm),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 720 ? 3 : 1;
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: cols == 1 ? 4.6 : 2.6,
        children: [
          for (final it in items)
            Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => context.push(it.$4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: it.$5.withValues(alpha: 0.12),
                        child: Icon(it.$1, color: it.$5),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(it.$3,
                                style: Theme.of(context).textTheme.bodySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// 首页查词入口：点击进入查词页。
class _SearchBar extends StatelessWidget {
  const _SearchBar();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.push('/search'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.search_rounded, color: theme.colorScheme.outline),
              const SizedBox(width: 10),
              Expanded(
                child: Text('查单词：音标、释义、英美发音',
                    style: TextStyle(color: theme.colorScheme.outline, fontSize: 15)),
              ),
              Icon(Icons.volume_up_rounded, size: 20, color: theme.colorScheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
