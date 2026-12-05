/// 口语评测历史：平均分、练习次数、每条记录的分数与薄弱词，点开可再次跟读。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/common.dart';
import '../../domain/speech_evaluation_models.dart';
import '../../speech_providers.dart';
import '../widgets/score_card.dart';
import '../widgets/shadow_panel.dart';

class SpeechHistoryPage extends ConsumerWidget {
  const SpeechHistoryPage({super.key});

  void _practice(BuildContext context, String reference) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: ShadowPanel(reference: reference),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(speechRecordsProvider);
    final theme = Theme.of(context);
    final avg = records.isEmpty ? 0 : (records.map((r) => r.overall).reduce((a, b) => a + b) / records.length).round();
    final best = records.isEmpty ? 0 : records.map((r) => r.overall).reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(title: const Text('测评记录')),
      body: records.isEmpty
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.mic_none_rounded, size: 56, color: theme.colorScheme.outline),
                const SizedBox(height: 12),
                Text('还没有测评记录\n去口语跟读练一句吧',
                    textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.outline)),
              ]),
            )
          : ContentConstraint(
              maxWidth: 820,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                itemCount: records.length + 1,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Row(
                          children: [
                            _Stat('${records.length}', '练习次数'),
                            _Stat('$avg', '平均分'),
                            _Stat('$best', '最高分'),
                          ],
                        ),
                      ),
                    );
                  }
                  final r = records[i - 1];
                  return Dismissible(
                    key: ValueKey(r.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(16)),
                      child: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                    ),
                    onDismissed: (_) => ref.read(speechRecordsProvider.notifier).delete(r.id),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        onTap: () => _practice(context, r.reference),
                        leading: CircleAvatar(
                          backgroundColor: scoreColor(r.overall).withValues(alpha: 0.15),
                          child: Text('${r.overall}',
                              style: TextStyle(color: scoreColor(r.overall), fontWeight: FontWeight.w800)),
                        ),
                        title: Text(r.reference, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          [
                            _fmt(r.createdAt.toLocal()),
                            r.accent.label,
                            if (r.mode == EvaluationMode.offline) '离线',
                            if (r.weakTokens.isNotEmpty) '待练：${r.weakTokens.take(3).join('、')}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.replay_rounded),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }

  static String _fmt(DateTime t) =>
      '${t.month}/${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(children: [
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ]),
      );
}
