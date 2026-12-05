/// 口语跟读页：单词 / 例句 / 文章句子三类素材，无限次跟读测评。
///
/// 手机：点击条目弹出跟读面板；平板：左侧列表 + 右侧常驻跟读面板。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/widgets/common.dart';
import '../speech_evaluation/presentation/widgets/shadow_panel.dart';

class _Item {
  const _Item(this.text, [this.translation]);
  final String text;
  final String? translation;
}

class SpeakingPage extends ConsumerStatefulWidget {
  const SpeakingPage({super.key});

  @override
  ConsumerState<SpeakingPage> createState() => _SpeakingPageState();
}

class _SpeakingPageState extends ConsumerState<SpeakingPage> {
  _Item? _selected;

  void _open(_Item item) {
    if (isWide(context)) {
      setState(() => _selected = item);
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ShadowPanel(reference: item.text, translation: item.translation),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = ref.watch(currentBookProvider);
    final content = ref.watch(contentRepositoryProvider);
    final words = book.words.map((w) => _Item(w.word, w.meaning)).toList();
    final sentences = book.words
        .where((w) => w.example.isNotEmpty)
        .map((w) => _Item(w.example, w.exampleCn))
        .toList();
    final articleSentences = <_Item>[
      for (final a in content.articles)
        for (final p in a.paragraphs)
          for (final s in p.sentences)
            if (s.split(' ').length <= 25) _Item(s, a.titleCn),
    ];

    Widget list(List<_Item> items) => ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: items.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 20, endIndent: 20),
          itemBuilder: (_, i) => ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
            title: Text(items[i].text, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: items[i].translation == null
                ? null
                : Text(items[i].translation!, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.mic_none_rounded),
            selected: _selected?.text == items[i].text,
            onTap: () => _open(items[i]),
          ),
        );

    final tabs = DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: '单词'), Tab(text: '例句'), Tab(text: '文章句子')]),
          Expanded(
            child: TabBarView(children: [list(words), list(sentences), list(articleSentences)]),
          ),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('口语跟读'),
        actions: [
          IconButton(
            tooltip: '测评记录',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => context.push('/speech-history'),
          ),
        ],
      ),
      body: isWide(context)
          ? Row(
              children: [
                Expanded(child: tabs),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _selected == null
                      ? const EmptyState(emoji: '🎙️', title: '选择左侧素材开始跟读', subtitle: '不限次数，练到满意为止')
                      : Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(32),
                            child: ShadowPanel(
                              key: ValueKey(_selected!.text),
                              reference: _selected!.text,
                              translation: _selected!.translation,
                            ),
                          ),
                        ),
                ),
              ],
            )
          : tabs,
    );
  }
}
