/// 阅读首页：分级阅读（初级/中级/高级）、经典名著、每日时文。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/article.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

class ReadingPage extends ConsumerStatefulWidget {
  const ReadingPage({super.key});

  @override
  ConsumerState<ReadingPage> createState() => _ReadingPageState();
}

class _ReadingPageState extends ConsumerState<ReadingPage> {
  ArticleLevel? _level;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(contentRepositoryProvider).articles;
    final records = ref.watch(recordsProvider);
    final read = <String>{for (final r in records.values) ...r.articlesRead};

    List<Article> of(ArticleCategory c) =>
        all.where((a) => a.category == c && (_level == null || a.level == _level)).toList();

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('阅读'),
          bottom: TabBar(tabs: [for (final c in ArticleCategory.values) Tab(text: c.label)]),
        ),
        body: Column(
          children: [
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: const Text('全部难度'),
                      selected: _level == null,
                      onSelected: (_) => setState(() => _level = null),
                    ),
                  ),
                  for (final l in ArticleLevel.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(l.label),
                        selected: _level == l,
                        onSelected: (_) => setState(() => _level = l),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  for (final c in ArticleCategory.values) _ArticleGrid(articles: of(c), read: read),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArticleGrid extends StatelessWidget {
  const _ArticleGrid({required this.articles, required this.read});
  final List<Article> articles;
  final Set<String> read;

  static Color levelColor(ArticleLevel l) => switch (l) {
        ArticleLevel.beginner => AppColors.success,
        ArticleLevel.intermediate => AppColors.primary,
        ArticleLevel.advanced => AppColors.danger,
      };

  @override
  Widget build(BuildContext context) {
    if (articles.isEmpty) return const EmptyState(emoji: '📭', title: '该难度暂无文章');
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / 420).floor().clamp(1, 3);
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: 128,
        ),
        itemCount: articles.length,
        itemBuilder: (_, i) {
          final a = articles[i];
          final done = read.contains(a.id);
          return Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => context.push('/article/${a.id}'),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 88,
                      height: 100,
                      decoration: BoxDecoration(
                        color: levelColor(a.level).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: Text(a.emoji, style: const TextStyle(fontSize: 40)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(a.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(a.titleCn, maxLines: 1, style: Theme.of(context).textTheme.bodySmall),
                          const Spacer(),
                          Row(
                            children: [
                              Text(a.level.label,
                                  style: TextStyle(color: levelColor(a.level), fontWeight: FontWeight.w600, fontSize: 12)),
                              Text('  ·  ${a.wordCount} 词 · ${a.minutes} 分钟',
                                  style: Theme.of(context).textTheme.labelSmall),
                              const Spacer(),
                              if (done) const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.success),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    });
  }
}
