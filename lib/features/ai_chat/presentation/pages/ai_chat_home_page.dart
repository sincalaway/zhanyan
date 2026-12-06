/// AI 对话陪练首页：选择场景、查看历史对话。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/common.dart';
import '../../ai_providers.dart';
import '../../domain/scenarios.dart';

class AiChatHomePage extends ConsumerWidget {
  const AiChatHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(aiConfigProvider);
    final provider = ref.watch(aiProviderProvider);
    final history = ref.watch(chatHistoryProvider);
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final cols = width > 900 ? 4 : (width > 560 ? 3 : 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 对话陪练'),
        actions: [
          IconButton(
            tooltip: '历史对话',
            icon: Badge(
              isLabelVisible: history.isNotEmpty,
              label: Text('${history.length}'),
              child: const Icon(Icons.history_rounded),
            ),
            onPressed: () => context.push('/ai-chat/history'),
          ),
          IconButton(
            tooltip: 'AI 模型配置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/ai-settings'),
          ),
        ],
      ),
      body: ContentConstraint(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Card(
              child: ListTile(
                leading: Icon(config.ready ? Icons.smart_toy_rounded : Icons.warning_amber_rounded,
                    color: config.ready ? theme.colorScheme.primary : Colors.orange),
                title: Text(config.ready ? provider.name : '还没有配置 AI 模型'),
                subtitle: Text(config.ready ? '点右上角可切换云端 / Ollama / llama.cpp' : '填好接口地址和 Key（或本地模型地址）就能开始'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.push('/ai-settings'),
              ),
            ),
            const SizedBox(height: 16),
            Text('选择一个场景', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            GridView.count(
              crossAxisCount: cols,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.25,
              children: [
                for (final s in ChatScenario.all)
                  Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        ref.read(aiChatControllerProvider.notifier).start(s);
                        context.push('/ai-chat/session');
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.emoji, style: const TextStyle(fontSize: 28)),
                          const Spacer(),
                          Text(s.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                          const SizedBox(height: 2),
                          Text(s.description,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                        ]),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
