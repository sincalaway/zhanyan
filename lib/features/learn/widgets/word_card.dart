/// 单词卡（图背单词的核心视图）。
///
/// 「图片优先」：初始只展示大图与例句译文提示，用户先根据图片联想含义；
/// 点击图片后才揭晓单词、音标、释义、例句、联想记忆与自然拼读拆解。
/// 平板 / 横屏下图片在左、详情在右。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/word.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/phonics_view.dart';

class WordCard extends ConsumerWidget {
  const WordCard({
    super.key,
    required this.word,
    required this.revealed,
    this.onReveal,
    this.scrollable = true,
  });

  final Word word;
  final bool revealed;
  final VoidCallback? onReveal;

  /// 为 false 时不包裹滚动容器（嵌入到外层 ListView 中使用）。
  final bool scrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(builder: (context, c) {
      final wide = scrollable && (c.maxWidth >= 720 || (c.maxWidth > c.maxHeight && c.maxWidth > 560));
      final imageSize = wide ? (c.maxHeight * 0.7).clamp(220.0, 420.0) : (c.maxWidth * 0.78).clamp(200.0, 360.0);
      final image = GestureDetector(
        onTap: revealed ? null : onReveal,
        child: SizedBox(
          width: imageSize,
          height: imageSize,
          child: WordImage(word: word, size: imageSize),
        ),
      );
      final details = AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: revealed
            ? _Details(key: const ValueKey('d'), word: word)
            : _Hint(key: const ValueKey('h'), word: word, onTap: onReveal),
      );

      if (wide) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Expanded(child: Center(child: image)),
              const SizedBox(width: 24),
              Expanded(child: SingleChildScrollView(child: details)),
            ],
          ),
        );
      }
      final column = Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(children: [image, const SizedBox(height: 20), details]),
      );
      return scrollable ? SingleChildScrollView(child: column) : column;
    });
  }
}

class _Hint extends StatelessWidget {
  const _Hint({super.key, required this.word, this.onTap});
  final Word word;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (word.exampleCn.isNotEmpty)
              Text('“${word.exampleCn}”',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.6)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.touch_app_rounded, color: AppColors.primary),
                const SizedBox(width: 6),
                Text('先看图联想，点击揭晓单词',
                    style: TextStyle(color: Theme.of(context).colorScheme.outline)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({super.key, required this.word});
  final Word word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    final theme = Theme.of(context);
    ref.watch(booksProvider);
    final isFav = ref.read(booksProvider.notifier).isFavorite(word.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(word.word,
                    style: theme.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w800)),
              ),
            ),
            SpeakButton(text: word.word, size: 30),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                word.phonetic(accent).isEmpty ? '' : '${accent.label} ${word.phonetic(accent)}',
                style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.outline),
              ),
            ),
            IconButton(
              tooltip: isFav ? '移出生词本' : '加入生词本',
              icon: Icon(isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: AppColors.warm),
              onPressed: () => ref.read(booksProvider.notifier).toggleFavorite(word),
            ),
            IconButton(
              tooltip: '单词详情 / 跟读',
              icon: const Icon(Icons.mic_none_rounded),
              onPressed: () => context.push('/word/${Uri.encodeComponent(word.id)}'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(word.meaning, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
        if (word.example.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _HighlightedExample(example: word.example, word: word.word),
                      const SizedBox(height: 6),
                      Text(word.exampleCn, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
                SpeakButton(text: word.example, isSentence: true, size: 22),
              ],
            ),
          ),
        ],
        if (word.mnemonic.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warm.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text('💡 联想记忆：${word.mnemonic}', style: theme.textTheme.bodyMedium),
          ),
        ],
        const SizedBox(height: 16),
        Text('自然拼读', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.outline)),
        const SizedBox(height: 8),
        PhonicsView(word: word.word),
      ],
    );
  }
}

/// 例句中高亮目标词。
class _HighlightedExample extends StatelessWidget {
  const _HighlightedExample({required this.example, required this.word});
  final String example;
  final String word;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5);
    final stem = word.length > 4 && word.endsWith('e') ? word.substring(0, word.length - 1) : word;
    final re = RegExp('\\b${RegExp.escape(stem)}[a-z]*\\b', caseSensitive: false);
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in re.allMatches(example)) {
      spans.add(TextSpan(text: example.substring(last, m.start)));
      spans.add(TextSpan(
        text: m.group(0),
        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
      ));
      last = m.end;
    }
    spans.add(TextSpan(text: example.substring(last)));
    return Text.rich(TextSpan(style: base, children: spans));
  }
}
