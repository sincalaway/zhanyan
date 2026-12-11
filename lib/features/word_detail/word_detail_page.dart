/// 单词详情：完整单词卡 + 学习状态 + 单词/例句跟读 + 斩 / 重新学习 / 收藏。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/user_progress.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../learn/widgets/word_card.dart';
import '../speech_evaluation/presentation/widgets/shadow_panel.dart';

class WordDetailPage extends ConsumerWidget {
  const WordDetailPage({super.key, required this.wordId});
  final String wordId;

  String _fmt(DateTime d) => '${d.month}月${d.day}日 ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final word = ref.watch(wordLookupProvider)(Uri.decodeComponent(wordId));
    if (word == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyState(emoji: '🔍', title: '没有找到这个单词'));
    }
    final p = ref.watch(progressProvider)[word.id];
    final status = p?.status ?? WordStatus.newWord;

    final statusCard = SectionCard(
      title: '学习状态',
      trailing: StatusChip(status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (p == null)
            const Text('还没有学过这个词')
          else ...[
            Text(p.slashed ? '已斩 ✂️ 不再安排复习' : '下次复习 ${_fmt(p.nextReviewAt)}'),
            if (!p.slashed && p.card.stability != null) ...[
              const SizedBox(height: 4),
              Text(
                '记忆稳定性 ${p.card.stability!.toStringAsFixed(1)} 天 · 难度 ${(p.card.difficulty ?? 5).toStringAsFixed(1)} · '
                '当前记忆概率 ${(ref.watch(srsEngineProvider).retrievability(p) * 100).round()}%',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 4),
            Text('答对 ${p.correctCount} 次 · 答错 ${p.wrongCount} 次 · 遗忘 ${p.lapses} 次',
                style: Theme.of(context).textTheme.bodySmall),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              if (p?.slashed != true)
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: () => ref.read(progressProvider.notifier).slash(word.id),
                    child: const Text('斩！已掌握'),
                  ),
                ),
              if (p != null) ...[
                if (p.slashed != true) const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => ref.read(progressProvider.notifier).reset(word.id),
                    child: const Text('重新学习'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    final speaking = SectionCard(
      title: '影子跟读',
      child: Column(
        children: [
          ShadowPanel(reference: word.word),
          if (word.example.isNotEmpty) ...[
            const Divider(height: 40),
            ShadowPanel(reference: word.example, translation: word.exampleCn),
          ],
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(word.word)),
      body: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth >= 900) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: WordCard(word: word, revealed: true)),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [statusCard, const SizedBox(height: 16), speaking],
                ),
              ),
            ],
          );
        }
        return ContentConstraint(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              WordCard(word: word, revealed: true, scrollable: false),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: statusCard),
              const SizedBox(height: 16),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: speaking),
            ],
          ),
        );
      }),
    );
  }
}
