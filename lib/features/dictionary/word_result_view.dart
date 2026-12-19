/// 查词结果视图（阅读页点词弹窗、查词页共用）。
///
/// 展示：单词（+ 配图，若在词书中）、英 / 美双发音与音标、词形还原提示、释义、例句，
/// 以及「加入生词本」「详情 & 跟读」操作。数据来源优先级：词书 → 离线词典 → 仅拼写。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../ai_assist/ai_assist.dart';
import '../ai_assist/ai_assist_sheet.dart';
import '../../core/models/word.dart';
import '../../core/providers.dart';
import '../../core/services/dictionary_service.dart';
import '../../core/widgets/common.dart';
import '../speech_evaluation/presentation/widgets/shadow_panel.dart';
import 'tappable_text.dart';

class WordResultView extends ConsumerWidget {
  const WordResultView({
    super.key,
    required this.query,
    required this.word,
    required this.entry,
    this.inSheet = false,
  });

  /// 用户点击 / 输入的原始词形。
  final String query;

  /// 词书中的单词（富信息）或由词典条目转换而来；为 null 表示词典也未收录。
  final Word? word;
  final DictEntry? entry;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(booksProvider);
    final theme = Theme.of(context);
    final w = word;
    final display = w ?? Word(word: DictionaryService.normalize(query), meaning: '');
    final inBook = w != null && entry == null;
    final isFav = ref.read(booksProvider.notifier).isFavorite(display.id);
    final meanings = entry?.meanings ?? (w != null ? [w.meaning] : const <String>[]);
    final lemmaNote = entry != null && entry!.isInflection ? '${entry!.query} 是 ${entry!.word} 的变形' : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (inBook) ...[
              SizedBox(width: 64, height: 64, child: WordImage(word: w, size: 64, radius: 16)),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(display.word,
                    style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        DualPronunciation(word: display),
        if (lemmaNote != null) ...[
          const SizedBox(height: 10),
          Text('↳ $lemmaNote', style: TextStyle(color: theme.colorScheme.outline)),
        ],
        const SizedBox(height: 14),
        if (meanings.isEmpty)
          Text('离线词典暂未收录这个词，发音仍可播放，也可以先加入生词本。',
              style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.outline))
        else
          for (final m in meanings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(m, style: theme.textTheme.titleMedium?.copyWith(height: 1.45)),
            ),
        if (inBook && w.example.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TappableText(w.example, style: theme.textTheme.bodyMedium, highlight: w.word),
                    Text(w.exampleCn, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              SpeakButton(text: w.example, isSentence: true, size: 20),
            ],
          ),
        ],
        AiAssistButton(
          label: 'AI 造例句',
          title: 'AI 例句 · ${display.word}',
          messages: () => AssistPrompts.makeExamples(display.word, meanings.join('；')),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  final toSave = w ?? Word(word: display.word, meaning: '（待补充释义）');
                  final added = ref.read(booksProvider.notifier).toggleFavorite(toSave);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(added ? '已加入生词本' : '已移出生词本'), duration: const Duration(seconds: 1)),
                  );
                },
                icon: Icon(isFav ? Icons.star_rounded : Icons.star_outline_rounded),
                label: Text(isFav ? '已在生词本' : '加入生词本'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.mic_rounded, size: 18),
                onPressed: () {
                  if (inBook) {
                    if (inSheet) Navigator.pop(context);
                    context.push('/word/${Uri.encodeComponent(w.id)}');
                  } else {
                    showModalBottomSheet(
                      context: context,
                      showDragHandle: true,
                      isScrollControlled: true,
                      builder: (_) => SafeArea(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                          child: ShadowPanel(reference: display.word, translation: entry?.shortMeaning),
                        ),
                      ),
                    );
                  }
                },
                label: Text(inBook ? '详情 & 跟读' : '跟读'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 点词：弹出底部释义卡（音标 + 中文释义 + 发音按钮；先显示加载，再显示结果）。
/// [speak] 为 true 时查到后自动朗读一次该词（句子里点词时使用）。
Future<void> showWordLookupSheet(BuildContext context, WidgetRef ref, String token, {bool speak = false}) {
  final future = ref.read(resolveWordProvider)(token);
  if (speak) {
    final audio = ref.read(audioServiceProvider);
    final accent = ref.read(settingsProvider).accent;
    future.then((r) => audio.speakWord(r.word?.word ?? token, accent)).catchError((_) {});
  }
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: FutureBuilder(
            future: future,
            builder: (ctx, snap) {
              if (!snap.hasData) {
                return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
              }
              final r = snap.data!;
              return WordResultView(query: token, word: r.word, entry: r.entry, inSheet: true);
            },
          ),
        ),
      ),
    ),
  );
}
