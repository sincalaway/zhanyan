/// AI 对话相关 Provider：配置、当前后端（热切换）、对话会话。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'data/models/ai_config.dart';
import 'data/models/chat_message.dart';
import 'data/providers/ai_provider.dart';
import 'data/providers/api_ai_provider.dart';
import 'data/repositories/ai_config_repository.dart';
import 'domain/tutor_prompt.dart';

final secretStoreProvider = Provider<SecretStore>((ref) => SecureSecretStore());

final aiConfigRepositoryProvider = Provider<AiConfigRepository>(
    (ref) => AiConfigRepository(ref.watch(localStoreProvider).settings, ref.watch(secretStoreProvider)));

class AiConfigNotifier extends Notifier<AIConfig> {
  String? _apiKey;

  /// 当前 API Key（只在内存中，供构造 Provider 使用，不进入 UI 状态）。
  String? get apiKey => _apiKey;

  AiConfigRepository get _repo => ref.read(aiConfigRepositoryProvider);

  @override
  AIConfig build() {
    // 异步读取安全存储里的 Key，读到后更新状态
    unawaited(_repo.readApiKey().then((k) {
      _apiKey = k;
      if (ref.mounted) state = state.copyWith(hasApiKey: k != null && k.isNotEmpty);
    }));
    return _repo.loadSync();
  }

  Future<void> save({AIBackend? backend, ApiConfig? api, String? apiKey, bool updateKey = false}) async {
    if (updateKey) {
      await _repo.saveApiKey(apiKey);
      _apiKey = (apiKey?.trim().isEmpty ?? true) ? null : apiKey!.trim();
    }
    final next = state.copyWith(backend: backend, api: api, hasApiKey: _apiKey != null);
    await _repo.save(next);
    state = next;
  }
}

final aiConfigProvider = NotifierProvider<AiConfigNotifier, AIConfig>(AiConfigNotifier.new);

/// 当前使用的 AI 后端。配置变化时自动重建 —— 即热切换。
final aiProviderProvider = Provider<AIProvider>((ref) {
  final config = ref.watch(aiConfigProvider);
  final key = ref.read(aiConfigProvider.notifier).apiKey;
  switch (config.backend) {
    case AIBackend.api:
    case AIBackend.ollama: // 第三阶段替换为 OllamaAIProvider
    case AIBackend.llamaCpp: // 第三阶段替换为 LlamaCppAIProvider
      return ApiAIProvider(config: config.api, apiKey: key);
  }
});

// ───────────────────────── 对话会话 ─────────────────────────

class ChatState {
  const ChatState({this.messages = const [], this.streaming = false, this.error});

  /// 不含 system 消息。
  final List<ChatMessage> messages;
  final bool streaming;
  final AIException? error;

  ChatState copyWith({List<ChatMessage>? messages, bool? streaming, AIException? error, bool clearError = false}) =>
      ChatState(
        messages: messages ?? this.messages,
        streaming: streaming ?? this.streaming,
        error: clearError ? null : (error ?? this.error),
      );
}

class AiChatController extends Notifier<ChatState> {
  /// 发送给模型的最大历史条数（控制上下文长度与费用）。
  static const maxHistory = 20;

  StreamSubscription<String>? _sub;

  @override
  ChatState build() {
    ref.onDispose(() => _sub?.cancel());
    return _initial;
  }

  static const _initial = ChatState(messages: [
    ChatMessage.assistant("Hi! I'm your English tutor. What would you like to talk about today?"),
  ]);

  List<ChatMessage> _context() {
    final vocab = ref.read(vocabTestResultProvider)?.estimate;
    final history = state.messages.where((m) => m.content.isNotEmpty).toList();
    final recent = history.length > maxHistory ? history.sublist(history.length - maxHistory) : history;
    return [ChatMessage.system(TutorPrompt.system(vocabEstimate: vocab)), ...recent];
  }

  Future<void> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || state.streaming) return;
    state = state.copyWith(
      messages: [...state.messages, ChatMessage(role: ChatRole.user, content: t, createdAt: DateTime.now())],
      clearError: true,
    );
    _ask();
  }

  /// 重新生成最后一条回复（出错后重试）。
  void retry() {
    if (state.streaming) return;
    final msgs = [...state.messages];
    if (msgs.isNotEmpty && msgs.last.role == ChatRole.assistant) msgs.removeLast();
    state = state.copyWith(messages: msgs, clearError: true);
    _ask();
  }

  void _ask() {
    final ai = ref.read(aiProviderProvider);
    final context = _context();
    final buffer = StringBuffer();
    state = state.copyWith(
      streaming: true,
      messages: [...state.messages, ChatMessage(role: ChatRole.assistant, content: '', createdAt: DateTime.now())],
    );
    void updateLast(String content) {
      final msgs = [...state.messages];
      msgs[msgs.length - 1] = msgs.last.copyWith(content: content);
      state = state.copyWith(messages: msgs);
    }

    try {
      _sub = ai.streamChat(context).listen(
        (delta) {
          buffer.write(delta);
          updateLast(buffer.toString());
        },
        onError: (Object e) {
          _finish(buffer, error: e is AIException ? e : const AIException(AIErrorType.network, '请求失败，请重试'));
        },
        onDone: () => _finish(buffer),
        cancelOnError: true,
      );
    } catch (e) {
      _finish(buffer, error: e is AIException ? e : const AIException(AIErrorType.network, '请求失败，请重试'));
    }
  }

  void _finish(StringBuffer buffer, {AIException? error}) {
    _sub = null;
    var msgs = [...state.messages];
    // 出错且一个字都没收到时，去掉空的占位消息
    if (buffer.isEmpty && msgs.isNotEmpty && msgs.last.role == ChatRole.assistant && msgs.last.content.isEmpty) {
      msgs = msgs.sublist(0, msgs.length - 1);
    }
    state = state.copyWith(messages: msgs, streaming: false, error: error, clearError: error == null);
  }

  /// 停止生成，保留已输出的部分。
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    state = state.copyWith(streaming: false);
  }

  void reset() {
    _sub?.cancel();
    _sub = null;
    state = _initial;
  }
}

final aiChatControllerProvider = NotifierProvider<AiChatController, ChatState>(AiChatController.new);
