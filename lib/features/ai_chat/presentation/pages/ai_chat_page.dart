/// AI 对话页（第二阶段基础版）：自由对话 + 流式打字效果 + 实时纠错卡片。
///
/// 场景选择、语音输入、对话总结、历史回顾在第三阶段补充。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../ai_providers.dart';
import '../../data/models/chat_message.dart';
import '../../data/providers/ai_provider.dart';
import '../../domain/tutor_prompt.dart';

class AiChatPage extends ConsumerStatefulWidget {
  const AiChatPage({super.key});

  @override
  ConsumerState<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends ConsumerState<AiChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send() {
    final t = _input.text;
    if (t.trim().isEmpty) return;
    _input.clear();
    ref.read(aiChatControllerProvider.notifier).send(t);
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final chat = ref.watch(aiChatControllerProvider);
    final config = ref.watch(aiConfigProvider);
    final providerName = ref.watch(aiProviderProvider).name;
    ref.listen(aiChatControllerProvider, (_, __) => _scrollToEnd());
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('AI 对话陪练'),
          Text(providerName, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
        ]),
        actions: [
          IconButton(
            tooltip: '新对话',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: chat.messages.length <= 1 ? null : ref.read(aiChatControllerProvider.notifier).reset,
          ),
          IconButton(
            tooltip: 'AI 模型配置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/ai-settings'),
          ),
        ],
      ),
      body: Column(children: [
        if (!config.hasApiKey)
          MaterialBanner(
            content: const Text('还没有配置 AI 模型。填好接口地址和 API Key 后就能开始对话（DeepSeek、通义千问、智谱等都可以）。'),
            leading: const Icon(Icons.info_outline),
            actions: [TextButton(onPressed: () => context.push('/ai-settings'), child: const Text('去配置'))],
          ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            itemCount: chat.messages.length + (chat.error != null ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == chat.messages.length) {
                return _ErrorTile(
                  error: chat.error!,
                  onRetry: ref.read(aiChatControllerProvider.notifier).retry,
                  onConfigure: () => context.push('/ai-settings'),
                );
              }
              final m = chat.messages[i];
              final isLast = i == chat.messages.length - 1;
              return _Bubble(message: m, streaming: chat.streaming && isLast && m.role == ChatRole.assistant);
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: '用英语说点什么…（中文也可以）',
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              chat.streaming
                  ? IconButton.filledTonal(
                      tooltip: '停止生成',
                      onPressed: ref.read(aiChatControllerProvider.notifier).stop,
                      icon: const Icon(Icons.stop_rounded),
                    )
                  : IconButton.filled(tooltip: '发送', onPressed: _send, icon: const Icon(Icons.send_rounded)),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends ConsumerWidget {
  const _Bubble({required this.message, required this.streaming});
  final ChatMessage message;
  final bool streaming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isUser = message.role == ChatRole.user;
    final parsed = isUser ? null : TutorReply.parse(message.content, streaming: streaming);
    final text = isUser ? message.content : parsed!.reply;
    final bubble = Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isUser ? AppColors.primary : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(isUser ? 18 : 4),
          bottomRight: Radius.circular(isUser ? 4 : 18),
        ),
      ),
      child: text.isEmpty && streaming
          ? const _TypingDots()
          : SelectableText(
              streaming ? '$text▍' : text,
              style: TextStyle(color: isUser ? Colors.white : theme.colorScheme.onSurface, height: 1.45, fontSize: 15),
            ),
    );

    return Column(
      crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(child: bubble),
            if (!isUser && !streaming && text.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '朗读',
                icon: Icon(Icons.volume_up_rounded, size: 18, color: theme.colorScheme.outline),
                onPressed: () {
                  final s = ref.read(settingsProvider);
                  ref.read(audioServiceProvider).speakText(text, s.accent, rate: s.speechRate);
                },
              ),
          ],
        ),
        if (parsed != null && parsed.hasFeedback && !streaming) _FeedbackCard(reply: parsed),
      ],
    );
  }
}

class _FeedbackCard extends StatelessWidget {
  const _FeedbackCard({required this.reply});
  final TutorReply reply;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String icon, String label, String text, Color color) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$icon $label  ', style: TextStyle(color: color, fontWeight: FontWeight.w700)),
            TextSpan(text: text),
          ])),
        );
    return Container(
      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.85),
      margin: const EdgeInsets.only(bottom: 8, top: 2),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.warm.withValues(alpha: 0.08),
        border: Border.all(color: AppColors.warm.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: DefaultTextStyle(
        style: theme.textTheme.bodySmall!.copyWith(height: 1.5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final c in reply.corrections) row('✏️', '纠错', c, AppColors.danger),
          if (reply.better != null) row('🌟', '更地道', reply.better!, AppColors.success),
          if (reply.keywords.isNotEmpty) row('📌', '重点词汇', reply.keywords.join('，'), AppColors.primary),
        ]),
      ),
    );
  }
}

class _ErrorTile extends StatelessWidget {
  const _ErrorTile({required this.error, required this.onRetry, required this.onConfigure});
  final AIException error;
  final VoidCallback onRetry;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final configIssue = error.type == AIErrorType.notConfigured ||
        error.type == AIErrorType.unauthorized ||
        error.type == AIErrorType.notFound;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cs.errorContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.error_outline, color: cs.error),
        const SizedBox(width: 8),
        Expanded(child: Text(error.message)),
        configIssue
            ? TextButton(onPressed: onConfigure, child: const Text('去配置'))
            : TextButton(onPressed: onRetry, child: const Text('重试')),
      ]),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Opacity(
                opacity: ((_c.value * 3 - i) % 3) < 1 ? 1 : 0.3,
                child: const CircleAvatar(radius: 3.5, backgroundColor: Colors.grey),
              ),
            ),
        ]),
      );
}
