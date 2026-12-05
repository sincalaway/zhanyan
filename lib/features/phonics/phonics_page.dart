/// 音标 & 自然拼读教学页。
///
/// - 「音标卡片」：按单元音 / 双元音 / 辅音分组的关键音标，含发音要领、常见字母组合与示例词（可点读）；
/// - 「拼读拆解」：输入任意单词，实时显示音节拆分与命中的拼读规则。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/accent.dart';
import '../../core/providers.dart';
import '../../core/repositories/content_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/phonics_view.dart';

class PhonicsPage extends ConsumerWidget {
  const PhonicsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(contentRepositoryProvider).phonetics;
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('音标拼读'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SegmentedButton<Accent>(
                showSelectedIcon: false,
                segments: [for (final a in Accent.values) ButtonSegment(value: a, label: Text(a.label))],
                selected: {accent},
                onSelectionChanged: (v) => ref.read(settingsProvider.notifier).setAccent(v.first),
              ),
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: '音标卡片'), Tab(text: '拼读拆解')]),
        ),
        body: TabBarView(
          children: [
            _CardsTab(groups: groups),
            const _SplitTab(),
          ],
        ),
      ),
    );
  }
}

class _CardsTab extends StatelessWidget {
  const _CardsTab({required this.groups});
  final List<PhoneticGroup> groups;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / 340).floor().clamp(1, 4);
      return CustomScrollView(
        slivers: [
          for (final g in groups) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
              sliver: SliverToBoxAdapter(
                child: Text(g.title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 168,
                ),
                itemCount: g.items.length,
                itemBuilder: (_, i) => _PhoneticCardView(card: g.items[i]),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      );
    });
  }
}

class _PhoneticCardView extends ConsumerWidget {
  const _PhoneticCardView({required this.card});
  final PhoneticCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    void speak(String w) {
      final s = ref.read(settingsProvider);
      ref.read(audioServiceProvider).speakWord(w, s.accent, rate: s.speechRate);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('/${card.symbol}/',
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(card.name, style: const TextStyle(fontWeight: FontWeight.w700))),
                Text(card.spelling, style: theme.textTheme.labelSmall?.copyWith(color: AppColors.warm)),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Text(card.tip, style: theme.textTheme.bodySmall, maxLines: 3, overflow: TextOverflow.ellipsis),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final e in card.examples)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.volume_up_rounded, size: 16),
                    label: Text(e),
                    onPressed: () => speak(e),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitTab extends ConsumerStatefulWidget {
  const _SplitTab();

  @override
  ConsumerState<_SplitTab> createState() => _SplitTabState();
}

class _SplitTabState extends ConsumerState<_SplitTab> {
  final _ctrl = TextEditingController(text: 'photosynthesis');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = _ctrl.text.trim();
    final known = ref.read(contentRepositoryProvider).lookup(word);
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    const samples = ['umbrella', 'teacher', 'cake', 'rainbow', 'information', 'comfortable', 'table', 'nature'];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        TextField(
          controller: _ctrl,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: '输入任意英文单词'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final s in samples)
              ActionChip(label: Text(s), onPressed: () => setState(() => _ctrl.text = s)),
          ],
        ),
        const SizedBox(height: 24),
        if (word.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(word, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      IconButton(
                        icon: const Icon(Icons.volume_up_rounded, color: AppColors.primary),
                        onPressed: () {
                          final s = ref.read(settingsProvider);
                          ref.read(audioServiceProvider).speakWord(word, s.accent, rate: s.speechRate);
                        },
                      ),
                    ],
                  ),
                  if (known != null) Text('${known.phonetic(accent)}  ${known.meaning}'),
                  const SizedBox(height: 16),
                  Text('点击音节可单独听读', style: Theme.of(context).textTheme.labelMedium),
                  const SizedBox(height: 8),
                  PhonicsView(key: ValueKey(word), word: word),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
