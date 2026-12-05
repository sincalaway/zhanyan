/// 词书列表：内置词书（按分类）+ 我的词书（生词本 / 自建 / 导入）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/word_book.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import 'wordbook_dialogs.dart';

class WordBookListPage extends ConsumerWidget {
  const WordBookListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final currentId = ref.watch(settingsProvider.select((s) => s.currentBookId));
    final progress = ref.watch(progressProvider);
    final builtin = books.where((b) => !b.isCustom).toList();
    final custom = books.where((b) => b.isCustom).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('词书'),
        actions: [
          IconButton(
            tooltip: '查单词',
            icon: const Icon(Icons.search_rounded),
            onPressed: () => context.push('/search'),
          ),
          IconButton(
            tooltip: '新建词书',
            icon: const Icon(Icons.add_rounded),
            onPressed: () async {
              final id = await showCreateBookDialog(context, ref);
              if (id != null && context.mounted) context.push('/book/$id');
            },
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 360).floor().clamp(1, 3);
        Widget grid(List<WordBook> list) => GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 112,
              ),
              itemCount: list.length,
              itemBuilder: (_, i) {
                final b = list[i];
                final learned = b.words.where((w) => progress.containsKey(w.id)).length;
                return _BookTile(
                  book: b,
                  learned: learned,
                  isCurrent: b.id == currentId,
                  onTap: () => context.push('/book/${b.id}'),
                );
              },
            );
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            _sectionTitle(context, '我的词书'),
            grid(custom),
            const SizedBox(height: 24),
            _sectionTitle(context, '内置词书'),
            grid(builtin),
          ],
        );
      }),
    );
  }

  Widget _sectionTitle(BuildContext context, String t) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(t, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      );
}

class _BookTile extends StatelessWidget {
  const _BookTile({required this.book, required this.learned, required this.isCurrent, required this.onTap});
  final WordBook book;
  final int learned;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ratio = book.wordCount == 0 ? 0.0 : learned / book.wordCount;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: isCurrent ? const BorderSide(color: AppColors.primary, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 76,
                decoration: BoxDecoration(
                  color: book.color,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  book.name.characters.first,
                  style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(book.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(width: 6),
                          const Text('在学', style: TextStyle(color: AppColors.primary, fontSize: 12)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.description.isEmpty ? book.category : book.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: ratio, minHeight: 5, color: book.color),
                    ),
                    const SizedBox(height: 4),
                    Text('$learned / ${book.wordCount} 词', style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
