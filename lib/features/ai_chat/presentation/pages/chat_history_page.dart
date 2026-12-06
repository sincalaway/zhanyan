/// 历史对话：按时间倒序，点开继续聊或查看总结，左滑删除。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/common.dart';
import '../../ai_providers.dart';
import '../../domain/scenarios.dart';

class ChatHistoryPage extends ConsumerWidget {
  const ChatHistoryPage({super.key});

  String _time(DateTime t) {
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final hm = '${two(t.hour)}:${two(t.minute)}';
    if (t.year == now.year && t.month == now.month && t.day == now.day) return '今天 $hm';
    return '${t.month}月${t.day}日 $hm';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(chatHistoryProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('历史对话'),
        actions: [
          if (list.isNotEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空全部历史对话？'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空')),
                    ],
                  ),
                );
                if (ok == true) await ref.read(chatHistoryProvider.notifier).clear();
              },
              child: const Text('清空'),
            ),
        ],
      ),
      body: list.isEmpty
          ? const EmptyState(emoji: '💬', title: '还没有对话', subtitle: '选一个场景和 AI 外教聊几句吧')
          : ContentConstraint(
              maxWidth: 720,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                itemBuilder: (context, i) {
                  final s = list[i];
                  final sc = ChatScenario.byId(s.scenarioId);
                  return Dismissible(
                    key: ValueKey(s.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      color: Colors.red,
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 20),
                      child: const Icon(Icons.delete_outline, color: Colors.white),
                    ),
                    onDismissed: (_) => ref.read(chatHistoryProvider.notifier).delete(s.id),
                    child: ListTile(
                      leading: CircleAvatar(child: Text(sc.emoji)),
                      title: Text('${sc.title} · ${s.userTurns} 轮'),
                      subtitle: Text(s.preview, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_time(s.updatedAt), style: Theme.of(context).textTheme.bodySmall),
                          if (s.summary?.score != null)
                            Text('${s.summary!.score} 分',
                                style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700)),
                        ],
                      ),
                      onTap: () {
                        ref.read(aiChatControllerProvider.notifier).open(s);
                        context.push('/ai-chat/session');
                      },
                    ),
                  );
                },
              ),
            ),
    );
  }
}
