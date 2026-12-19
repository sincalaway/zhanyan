/// AI 场景对话页：流式打字效果、实时纠错卡片、语音输入、结束后生成学习总结（可一键加入生词本）。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers.dart';
import '../../../../core/models/word.dart';
import '../../../../core/models/word_book.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../dictionary/tappable_text.dart';
import '../../../speech_evaluation/data/speech_recognizer.dart';
import '../../../speech_evaluation/speech_providers.dart';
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
  bool _listening = false;

  @override
  void dispose() {
    if (_listening) ref.read(speechRecognizerProvider).cancel();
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

  /// 语音输入：识别结果实时填入输入框，说完自动停止，用户确认后再发送。
  Future<void> _toggleMic() async {
    final rec = ref.read(speechRecognizerProvider);
    if (_listening) {
      await rec.stop();
      return;
    }
    setState(() => _listening = true);
    try {
      await rec.ensureReady();
      final text = await rec.recognize(
        localeId: 'en_US',
        onDevice: false,
        listenFor: const Duration(seconds: 30),
        onPartial: (p) => _input.text = p,
      );
      if (text.isNotEmpty) _input.text = text;
    } on RecognitionException catch (e) {
      final msg = switch (e.type) {
        RecognitionErrorType.permissionDenied || RecognitionErrorType.permissionPermanentlyDenied => '需要麦克风权限才能语音输入',
        RecognitionErrorType.notAvailable => '当前设备或浏览器不支持语音识别',
        RecognitionErrorType.noMatch => '没有听清，请再说一次',
        RecognitionErrorType.microphone => '麦克风不可用，请检查是否被其他应用占用',
        RecognitionErrorType.network => '语音识别需要网络',
        _ => '语音识别出错了，请用键盘输入',
      };
      final needSettings = !kIsWeb &&
          (e.type == RecognitionErrorType.permissionDenied || e.type == RecognitionErrorType.permissionPermanentlyDenied);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(msg),
          action: needSettings ? const SnackBarAction(label: '去设置', onPressed: openAppSettings) : null,
        ));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('语音识别不可用，请用键盘输入')));
      }
    } finally {
      if (mounted) setState(() => _listening = false);
    }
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
          Text('${chat.scenario.emoji} ${chat.scenario.title}'),
          Text(providerName, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: chat.userTurns == 0 || chat.streaming || chat.summaryState == SummaryState.loading
                ? null
                : ref.read(aiChatControllerProvider.notifier).summarize,
            icon: const Icon(Icons.flag_outlined, size: 18),
            label: Text(chat.summary == null ? '结束并总结' : '重新总结'),
          ),
          IconButton(
            tooltip: 'AI 模型配置',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => context.push('/ai-settings'),
          ),
        ],
      ),
      body: Column(children: [
        if (!config.ready)
          MaterialBanner(
            content: const Text('还没有配置 AI 模型。填好接口地址和 API Key 后就能开始对话（DeepSeek、通义千问、智谱等都可以）。'),
            leading: const Icon(Icons.info_outline),
            actions: [TextButton(onPressed: () => context.push('/ai-settings'), child: const Text('去配置'))],
          ),
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            itemCount: chat.messages.length + 2,
            itemBuilder: (context, i) {
              if (i == chat.messages.length + 1) return _SummarySection(state: chat);
              if (i == chat.messages.length) {
                if (chat.error == null) {
                  return chat.userTurns == 0 && chat.scenario.tips.isNotEmpty
                      ? _Tips(tips: chat.scenario.tips, onTap: (t) => _input.text = t)
                      : const SizedBox.shrink();
                }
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
                    hintText: _listening ? '正在听…说完点 ■ 结束' : '用英语说点什么…（中文也可以）',
                    filled: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: _listening ? '停止' : '语音输入',
                onPressed: chat.streaming ? null : _toggleMic,
                icon: Icon(_listening ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
                    color: _listening ? Colors.red : null),
              ),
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
          : (isUser || streaming)
              ? SelectableText(
                  streaming ? '$text▍' : text,
                  style: TextStyle(color: isUser ? Colors.white : theme.colorScheme.onSurface, height: 1.45, fontSize: 15),
                )
              // AI 回复：句中单词可点查
              : TappableText(
                  text,
                  style: TextStyle(color: theme.colorScheme.onSurface, height: 1.45, fontSize: 15),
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

class _Tips extends StatelessWidget {
  const _Tips({required this.tips, required this.onTap});
  final List<String> tips;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('可以试着用：', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in tips) ActionChip(label: Text(t), onPressed: () => onTap(t)),
          ]),
        ]),
      );
}

/// 对话总结：总体评价、得分、做得好的地方、错误回顾、推荐词汇（可加入生词本）。
class _SummarySection extends ConsumerWidget {
  const _SummarySection({required this.state});
  final ChatState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    switch (state.summaryState) {
      case SummaryState.none:
        return const SizedBox.shrink();
      case SummaryState.loading:
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 10),
            Text('正在生成学习总结…'),
          ]),
        );
      case SummaryState.failed:
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            const SizedBox(width: 8),
            Expanded(child: Text(state.summaryError ?? '总结生成失败')),
            TextButton(onPressed: ref.read(aiChatControllerProvider.notifier).summarize, child: const Text('重试')),
          ]),
        );
      case SummaryState.done:
        break;
    }
    final s = state.summary!;
    final books = ref.read(booksProvider.notifier);
    return Card(
      margin: const EdgeInsets.only(top: 16, bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('📝 学习总结', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const Spacer(),
            if (s.score != null)
              Text('${s.score}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.primary)),
            if (s.score != null) const Text(' 分'),
          ]),
          const SizedBox(height: 8),
          Text(s.overall, style: const TextStyle(height: 1.5)),
          if (s.strengths.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('👍 做得好', style: TextStyle(fontWeight: FontWeight.w700)),
            for (final t in s.strengths) Text('· $t', style: const TextStyle(height: 1.5)),
          ],
          if (s.mistakes.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('✏️ 错误回顾', style: TextStyle(fontWeight: FontWeight.w700)),
            for (final m in s.mistakes)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: m.wrong,
                      style: const TextStyle(decoration: TextDecoration.lineThrough, color: AppColors.danger)),
                  const TextSpan(text: '  →  '),
                  TextSpan(text: m.right, style: const TextStyle(color: AppColors.success, fontWeight: FontWeight.w600)),
                  if (m.why.isNotEmpty) TextSpan(text: '\n${m.why}', style: theme.textTheme.bodySmall),
                ])),
              ),
          ],
          if (s.words.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              const Text('📌 推荐词汇', style: TextStyle(fontWeight: FontWeight.w700)),
              const Spacer(),
              TextButton.icon(
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('全部加入生词本'),
                onPressed: () {
                  final lookup = ref.read(wordLookupProvider);
                  books.addWords(WordBook.favoritesId, [
                    for (final w in s.words) lookup(w.word) ?? Word(word: w.word, meaning: w.meaning),
                  ]);
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('已加入生词本：${s.words.length} 个')));
                },
              ),
            ]),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in s.words)
                Chip(label: Text('${w.word}  ${w.meaning}'), visualDensity: VisualDensity.compact),
            ]),
          ],
        ]),
      ),
    );
  }
}
