/// AI 助手的结果面板（流式显示）与按钮。没有配置 AI 助手时按钮不显示。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ai_chat/data/models/chat_message.dart';
import '../ai_chat/data/providers/ai_provider.dart';
import 'ai_assist.dart';

/// 打开 AI 助手面板；未配置时返回 false。
Future<bool> showAiAssistSheet(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required List<ChatMessage> messages,
}) async {
  final ai = ref.read(aiAssistProvider);
  if (ai == null) return false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AssistSheet(title: title, messages: messages, ai: ai),
  );
  return true;
}

/// 小按钮：AI 助手可用时显示，点击打开面板。
class AiAssistButton extends ConsumerWidget {
  const AiAssistButton({
    super.key,
    required this.label,
    required this.title,
    required this.messages,
    this.icon = Icons.auto_awesome_rounded,
    this.compact = false,
  });

  final String label;
  final String title;
  final List<ChatMessage> Function() messages;
  final IconData icon;

  /// 只显示图标（用在段落旁）。
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(aiAssistProvider) == null) return const SizedBox.shrink();
    void open() => showAiAssistSheet(context, ref, title: title, messages: messages());
    if (compact) {
      return IconButton(tooltip: label, icon: Icon(icon, size: 20), onPressed: open);
    }
    return TextButton.icon(onPressed: open, icon: Icon(icon, size: 18), label: Text(label));
  }
}

class _AssistSheet extends StatefulWidget {
  const _AssistSheet({required this.title, required this.messages, required this.ai});
  final String title;
  final List<ChatMessage> messages;
  final AIProvider ai;

  @override
  State<_AssistSheet> createState() => _AssistSheetState();
}

class _AssistSheetState extends State<_AssistSheet> {
  final _buf = StringBuffer();
  StreamSubscription<String>? _sub;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  void _run() {
    _sub?.cancel();
    _buf.clear();
    _loading = true;
    _error = null;
    if (mounted) setState(() {});
    try {
      _sub = widget.ai.streamChat(widget.messages).listen(
        (d) => setState(() => _buf.write(d)),
        onError: (Object e) => setState(() {
          _loading = false;
          _error = e is AIException ? e.message : '请求失败，请重试';
        }),
        onDone: () => setState(() => _loading = false),
        cancelOnError: true,
      );
    } catch (e) {
      _loading = false;
      _error = e is AIException ? e.message : '请求失败，请重试';
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = AssistPrompts.clean(_buf.toString());
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.auto_awesome_rounded, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(widget.title, style: theme.textTheme.titleMedium)),
                if (_loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ]),
              Text(widget.ai.name, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectableText(
                    text.isEmpty && _loading ? '思考中…' : text,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.6),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (!_loading)
                  TextButton.icon(onPressed: _run, icon: const Icon(Icons.refresh_rounded), label: const Text('重新生成')),
                if (text.isNotEmpty)
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: text));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已复制')));
                    },
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('复制'),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
