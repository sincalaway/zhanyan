/// 文章阅读页。
///
/// - 舒适排版：限制行宽、1.7 倍行高、字号可调（14~28）；
/// - 双语切换：仅英文 / 英中对照；
/// - 点词查义：点击任意单词弹出释义卡，可发音、加入生词本、查看详情；
/// - 边读边听：TTS 逐段朗读，当前段落高亮，可暂停；
/// - 句子跟读：每段右侧麦克风按钮，选句后进入影子跟读；
/// - 读到文末标记「已读」，计入统计与成就。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/article.dart';
import '../../core/models/word.dart';
import '../../core/providers.dart';
import '../../core/services/audio_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../speaking/shadow_panel.dart';

class ArticlePage extends ConsumerStatefulWidget {
  const ArticlePage({super.key, required this.articleId});
  final String articleId;

  @override
  ConsumerState<ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends ConsumerState<ArticlePage> {
  bool _bilingual = true;
  int _playing = -1;
  bool _isPlaying = false;
  final _recognizers = <TapGestureRecognizer>[];
  late final AudioService _audio;
  final _startedAt = DateTime.now();
  late final RecordsNotifier _records;

  @override
  void initState() {
    super.initState();
    _audio = ref.read(audioServiceProvider);
    _records = ref.read(recordsProvider.notifier);
  }

  @override
  void dispose() {
    _audio.stop();
    for (final r in _recognizers) {
      r.dispose();
    }
    final secs = DateTime.now().difference(_startedAt).inSeconds;
    if (secs > 5) _records.addSeconds(secs);
    super.dispose();
  }

  Future<void> _togglePlay(Article a) async {
    if (_isPlaying) {
      await _audio.stop();
      setState(() => _isPlaying = false);
      return;
    }
    setState(() => _isPlaying = true);
    final s = ref.read(settingsProvider);
    await _audio.speakSequence(
      a.paragraphs.map((p) => p.en).toList(),
      s.accent,
      rate: s.speechRate,
      startIndex: _playing < 0 ? 0 : _playing,
      onIndex: (i) {
        if (mounted) setState(() => _playing = i);
      },
    );
    if (mounted) setState(() => _isPlaying = false);
  }

  void _showWord(String token) {
    final word = ref.read(wordLookupProvider)(token);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => _WordSheet(token: token, word: word),
    );
  }

  void _showSentences(Paragraph p) {
    final sentences = p.sentences;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _SentenceSheet(sentences: sentences),
    );
  }

  /// 把英文段落拆成可点击的单词 span。
  TextSpan _tappable(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    final re = RegExp(r"[A-Za-z][A-Za-z'\-]*");
    var last = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      final token = m.group(0)!;
      final r = TapGestureRecognizer()..onTap = () => _showWord(token);
      _recognizers.add(r);
      spans.add(TextSpan(text: token, recognizer: r));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(contentRepositoryProvider).articleById(widget.articleId);
    if (a == null) return Scaffold(appBar: AppBar(), body: const EmptyState(emoji: '📭', title: '文章不存在'));
    final settings = ref.watch(settingsProvider);
    final fontSize = settings.readingFontSize;
    final theme = Theme.of(context);
    final isRead = ref.watch(recordsProvider).values.any((r) => r.articlesRead.contains(a.id));

    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final enStyle = TextStyle(fontSize: fontSize, height: 1.7, color: theme.colorScheme.onSurface);
    final cnStyle = TextStyle(fontSize: fontSize - 3, height: 1.7, color: theme.colorScheme.outline);

    return Scaffold(
      appBar: AppBar(
        title: Text(a.category.label),
        actions: [
          IconButton(
            tooltip: _bilingual ? '仅英文' : '双语对照',
            icon: Icon(_bilingual ? Icons.translate_rounded : Icons.g_translate_outlined),
            onPressed: () => setState(() => _bilingual = !_bilingual),
          ),
          PopupMenuButton<double>(
            tooltip: '字体大小',
            icon: const Icon(Icons.format_size_rounded),
            itemBuilder: (_) => [
              PopupMenuItem(
                enabled: false,
                child: StatefulBuilder(
                  builder: (ctx, setLocal) => Consumer(builder: (ctx, ref, _) {
                    final size = ref.watch(settingsProvider.select((s) => s.readingFontSize));
                    return Row(
                      children: [
                        const Text('A', style: TextStyle(fontSize: 14)),
                        Expanded(
                          child: Slider(
                            min: 14,
                            max: 28,
                            divisions: 7,
                            value: size,
                            onChanged: (v) => ref
                                .read(settingsProvider.notifier)
                                .update((s) => s.copyWith(readingFontSize: v)),
                          ),
                        ),
                        const Text('A', style: TextStyle(fontSize: 24)),
                      ],
                    );
                  }),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _togglePlay(a),
        icon: Icon(_isPlaying ? Icons.pause_rounded : Icons.headphones_rounded),
        label: Text(_isPlaying ? '暂停' : '边读边听'),
      ),
      body: ContentConstraint(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 120),
          children: [
            Text(a.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(a.titleCn, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.outline)),
            const SizedBox(height: 8),
            Text('${a.source} · ${a.level.label} · ${a.wordCount} 词',
                style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Text('提示：点击任意单词查释义，点段落旁的 🎙 跟读', style: theme.textTheme.labelSmall),
            const SizedBox(height: 20),
            for (var i = 0; i < a.paragraphs.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.only(bottom: 18),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: i == _playing ? AppColors.primary.withValues(alpha: 0.08) : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(_tappable(a.paragraphs[i].en, enStyle)),
                          if (_bilingual) ...[
                            const SizedBox(height: 6),
                            Text(a.paragraphs[i].cn, style: cnStyle),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '跟读本段',
                      icon: const Icon(Icons.mic_none_rounded, size: 20),
                      onPressed: () => _showSentences(a.paragraphs[i]),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Center(
              child: isRead
                  ? const Chip(
                      avatar: Icon(Icons.check_circle_rounded, color: AppColors.success),
                      label: Text('已读完'),
                    )
                  : FilledButton.icon(
                      onPressed: () => ref.read(recordsProvider.notifier).markArticleRead(a.id),
                      icon: const Icon(Icons.done_all_rounded),
                      label: const Text('读完了，打卡'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WordSheet extends ConsumerWidget {
  const _WordSheet({required this.token, required this.word});
  final String token;
  final Word? word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    ref.watch(booksProvider);
    final w = word;
    final display = w ?? Word(word: token.toLowerCase(), meaning: '（内置词库暂未收录，可先加入生词本）');
    final isFav = ref.read(booksProvider.notifier).isFavorite(display.id);
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (w != null) SizedBox(width: 64, height: 64, child: WordImage(word: w, size: 64, radius: 16)),
                if (w != null) const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(display.word,
                                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                          ),
                        ),
                        SpeakButton(text: display.word),
                      ]),
                      if (display.phonetic(accent).isNotEmpty)
                        Text(display.phonetic(accent), style: TextStyle(color: theme.colorScheme.outline)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(display.meaning, style: theme.textTheme.titleMedium),
            if (w != null && w.example.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(w.example, style: theme.textTheme.bodyMedium),
              Text(w.exampleCn, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      final added = ref.read(booksProvider.notifier).toggleFavorite(display);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(added ? '已加入生词本' : '已移出生词本')),
                      );
                    },
                    icon: Icon(isFav ? Icons.star_rounded : Icons.star_outline_rounded),
                    label: Text(isFav ? '已在生词本' : '加入生词本'),
                  ),
                ),
                if (w != null) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(context);
                        context.push('/word/${Uri.encodeComponent(w.id)}');
                      },
                      child: const Text('详情 & 跟读'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SentenceSheet extends StatefulWidget {
  const _SentenceSheet({required this.sentences});
  final List<String> sentences;

  @override
  State<_SentenceSheet> createState() => _SentenceSheetState();
}

class _SentenceSheetState extends State<_SentenceSheet> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.sentences.length > 1)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < widget.sentences.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('第 ${i + 1} 句'),
                          selected: _index == i,
                          onSelected: (_) => setState(() => _index = i),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            ShadowPanel(key: ValueKey(_index), reference: widget.sentences[_index]),
          ],
        ),
      ),
    );
  }
}
