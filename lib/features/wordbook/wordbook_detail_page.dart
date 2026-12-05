/// 词书详情：设为在学词书、按状态筛选单词、导入词表、删除自建词书。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/user_progress.dart';
import '../../core/models/word_book.dart';
import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import 'wordbook_dialogs.dart';

class WordBookDetailPage extends ConsumerStatefulWidget {
  const WordBookDetailPage({super.key, required this.bookId});
  final String bookId;

  @override
  ConsumerState<WordBookDetailPage> createState() => _WordBookDetailPageState();
}

class _WordBookDetailPageState extends ConsumerState<WordBookDetailPage> {
  WordStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final books = ref.watch(booksProvider);
    final book = books.where((b) => b.id == widget.bookId).firstOrNull;
    if (book == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(emoji: '📭', title: '词书不存在'));
    }
    final progress = ref.watch(progressProvider);
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    final isCurrent = ref.watch(settingsProvider.select((s) => s.currentBookId)) == book.id;
    final counts = {for (final s in WordStatus.values) s: 0};
    for (final w in book.words) {
      final s = statusOf(progress, w.id);
      counts[s] = counts[s]! + 1;
    }
    final words = _filter == null
        ? book.words
        : book.words.where((w) => statusOf(progress, w.id) == _filter).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(book.name),
        actions: [
          if (book.isCustom)
            IconButton(
              tooltip: '导入词表',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () async {
                final n = await showImportDialog(context, ref, book.id);
                if (n > 0 && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('已导入 $n 个单词')));
                }
              },
            ),
          if (book.isCustom && book.id != WordBook.favoritesId)
            IconButton(
              tooltip: '删除词书',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('删除词书？'),
                    content: const Text('单词的学习进度会保留。'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
                    ],
                  ),
                );
                if (ok == true) {
                  if (isCurrent) ref.read(settingsProvider.notifier).setCurrentBook('cet4');
                  ref.read(booksProvider.notifier).deleteBook(book.id);
                  if (context.mounted) context.pop();
                }
              },
            ),
        ],
      ),
      body: ContentConstraint(
        maxWidth: 900,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              sliver: SliverToBoxAdapter(
                child: SectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(book.description.isEmpty ? book.category : book.description),
                      if (book.estimatedTotal > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('考纲词汇约 ${book.estimatedTotal} 词 · 本书精选 ${book.wordCount} 词',
                              style: Theme.of(context).textTheme.bodySmall),
                        ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text('全部 ${book.wordCount}'),
                            selected: _filter == null,
                            onSelected: (_) => setState(() => _filter = null),
                          ),
                          for (final s in WordStatus.values)
                            ChoiceChip(
                              label: Text('${s.label} ${counts[s]}'),
                              selected: _filter == s,
                              onSelected: (_) => setState(() => _filter = s),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: isCurrent || book.wordCount == 0
                              ? null
                              : () {
                                  ref.read(settingsProvider.notifier).setCurrentBook(book.id);
                                  ScaffoldMessenger.of(context)
                                      .showSnackBar(SnackBar(content: Text('已切换到「${book.name}」')));
                                },
                          child: Text(isCurrent ? '正在学习这本' : (book.wordCount == 0 ? '先导入单词吧' : '设为在学词书')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (words.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  emoji: '📝',
                  title: book.isCustom ? '还没有单词' : '没有符合条件的单词',
                  subtitle: book.isCustom ? '点击右上角导入词表，或在阅读时把生词加入生词本' : null,
                ),
              )
            else
              SliverList.separated(
                itemCount: words.length,
                separatorBuilder: (_, __) => const Divider(height: 1, indent: 84),
                itemBuilder: (_, i) {
                  final w = words[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    leading: SizedBox(width: 48, height: 48, child: WordImage(word: w, size: 48, radius: 12)),
                    title: Text(w.word, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text('${w.phonetic(accent)}  ${w.meaning}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusChip(statusOf(progress, w.id)),
                        SpeakButton(text: w.word, size: 20),
                      ],
                    ),
                    onTap: () => context.push('/word/${Uri.encodeComponent(w.id)}'),
                    onLongPress: book.isCustom
                        ? () => ref.read(booksProvider.notifier).removeWord(book.id, w.id)
                        : null,
                  );
                },
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }
}
