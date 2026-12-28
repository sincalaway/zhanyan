/// AI 对话相关 Provider：配置、当前后端（热切换）、对话会话。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'data/models/ai_config.dart';
import 'data/models/chat_message.dart';
import 'data/providers/ai_provider.dart';
import 'data/providers/api_ai_provider.dart';
import 'data/providers/llama_cpp_ai_provider.dart';
import 'data/providers/ollama_ai_provider.dart';
import 'data/repositories/chat_history_repository.dart';
import 'domain/chat_summary.dart';
import 'domain/scenarios.dart';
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

  Future<void> save({
    AIBackend? backend,
    ApiConfig? api,
    OllamaConfig? ollama,
    LlamaCppConfig? llamaCpp,
    String? apiKey,
    bool updateKey = false,
  }) async {
    if (updateKey) {
      await _repo.saveApiKey(apiKey);
      _apiKey = (apiKey?.trim().isEmpty ?? true) ? null : apiKey!.trim();
    }
    final next = state.copyWith(
        backend: backend, api: api, ollama: ollama, llamaCpp: llamaCpp, hasApiKey: _apiKey != null);
    await _repo.save(next);
    state = next;
  }
}

final aiConfigProvider = NotifierProvider<AiConfigNotifier, AIConfig>(AiConfigNotifier.new);

/// 根据配置构造后端（设置页「测试连接」也用它，测试的是表单里尚未保存的配置）。
AIProvider buildAIProvider(AIConfig config, String? apiKey) => switch (config.backend) {
      AIBackend.api => ApiAIProvider(config: config.api, apiKey: apiKey),
      AIBackend.ollama => OllamaAIProvider(config: config.ollama),
      AIBackend.llamaCpp => LlamaCppAIProvider(config: config.llamaCpp),
    };

/// 当前使用的 AI 后端。配置变化时自动重建 —— 即热切换，进行中的对话下一句就会用新后端。
final aiProviderProvider = Provider<AIProvider>((ref) {
  final config = ref.watch(aiConfigProvider);
  return buildAIProvider(config, ref.read(aiConfigProvider.notifier).apiKey);
});

final chatHistoryRepositoryProvider =
    Provider<ChatHistoryRepository>((ref) => ChatHistoryRepository(ref.watch(localStoreProvider).aiChats));

/// 历史会话列表。
class ChatHistoryNotifier extends Notifier<List<ChatSession>> {
  @override
  List<ChatSession> build() => ref.read(chatHistoryRepositoryProvider).all();

  void refresh() => state = ref.read(chatHistoryRepositoryProvider).all();

  Future<void> delete(String id) async {
    await ref.read(chatHistoryRepositoryProvider).delete(id);
    refresh();
  }

  Future<void> clear() async {
    await ref.read(chatHistoryRepositoryProvider).clear();
    refresh();
  }
}

final chatHistoryProvider = NotifierProvider<ChatHistoryNotifier, List<ChatSession>>(ChatHistoryNotifier.new);

// ───────────────────────── 对话会话 ─────────────────────────

enum SummaryState { none, loading, done, failed }

class ChatState {
  const ChatState({
    required this.sessionId,
    this.scenario = ChatScenario.free,
    this.messages = const [],
    this.streaming = false,
    this.error,
    this.summary,
    this.summaryState = SummaryState.none,
    this.summaryError,
  });

  final String sessionId;
  final ChatScenario scenario;

  /// 不含 system 消息。
  final List<ChatMessage> messages;
  final bool streaming;
  final AIException? error;
  final ChatSummary? summary;
  final SummaryState summaryState;
  final String? summaryError;

  int get userTurns => messages.where((m) => m.role == ChatRole.user).length;

  ChatState copyWith({
    List<ChatMessage>? messages,
    bool? streaming,
    AIException? error,
    bool clearError = false,
    ChatSummary? summary,
    SummaryState? summaryState,
    String? summaryError,
  }) =>
      ChatState(
        sessionId: sessionId,
        scenario: scenario,
        messages: messages ?? this.messages,
        streaming: streaming ?? this.streaming,
        error: clearError ? null : (error ?? this.error),
        summary: summary ?? this.summary,
        summaryState: summaryState ?? this.summaryState,
        summaryError: summaryError,
      );
}

class AiChatController extends Notifier<ChatState> {
  StreamSubscription<String>? _sub;
  DateTime _createdAt = DateTime.now();

  @override
  ChatState build() {
    ref.onDispose(() => _sub?.cancel());
    return _fresh(ChatScenario.free);
  }

  ChatState _fresh(ChatScenario sc) {
    _createdAt = DateTime.now();
    return ChatState(
      sessionId: 'chat_${DateTime.now().microsecondsSinceEpoch}',
      scenario: sc,
      messages: [ChatMessage(role: ChatRole.assistant, content: sc.opener, createdAt: DateTime.now())],
    );
  }

  /// 开始一个新场景的对话。
  void start(ChatScenario scenario) {
    _sub?.cancel();
    _sub = null;
    state = _fresh(scenario);
  }

  /// 打开历史会话继续聊 / 查看总结。
  void open(ChatSession s) {
    _sub?.cancel();
    _sub = null;
    _createdAt = s.createdAt;
    state = ChatState(
      sessionId: s.id,
      scenario: ChatScenario.byId(s.scenarioId),
      messages: s.messages,
      summary: s.summary,
      summaryState: s.summary == null ? SummaryState.none : SummaryState.done,
    );
  }

  List<ChatMessage> _context(AIProvider ai) {
    final vocab = ref.read(vocabTestResultProvider)?.estimate;
    final history = state.messages.where((m) => m.content.isNotEmpty).toList();
    final limit = ai.historyLimit;
    final recent = history.length > limit ? history.sublist(history.length - limit) : history;
    return [
      ChatMessage.system(TutorPrompt.system(vocabEstimate: vocab, scenario: state.scenario.roleplay)),
      ...recent,
    ];
  }

  Future<void> _persist() async {
    if (state.userTurns == 0) return; // 只有开场白的会话不保存
    await ref.read(chatHistoryRepositoryProvider).save(ChatSession(
          id: state.sessionId,
          scenarioId: state.scenario.id,
          messages: state.messages.where((m) => m.content.isNotEmpty).toList(),
          createdAt: _createdAt,
          updatedAt: DateTime.now(),
          summary: state.summary,
        ));
    if (!ref.mounted) return; // 保存期间页面已关闭（Provider 已释放）
    ref.read(chatHistoryProvider.notifier).refresh();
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
    if (msgs.isNotEmpty && msgs.last.role == ChatRole.assistant && msgs.length > 1) msgs.removeLast();
    state = state.copyWith(messages: msgs, clearError: true);
    _ask();
  }

  void _ask() {
    final ai = ref.read(aiProviderProvider);
    final context = _context(ai);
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
        onError: (Object e) =>
            _finish(buffer, error: e is AIException ? e : const AIException(AIErrorType.network, '请求失败，请重试')),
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
    if (buffer.isEmpty && msgs.isNotEmpty && msgs.last.role == ChatRole.assistant && msgs.last.content.isEmpty) {
      msgs = msgs.sublist(0, msgs.length - 1);
    }
    state = state.copyWith(messages: msgs, streaming: false, error: error, clearError: error == null);
    if (error == null && state.userTurns == 1) {
      ref.read(recordsProvider.notifier).addSpeaking(); // 每个会话计一次今日口语练习
    }
    unawaited(_persist());
  }

  /// 停止生成，保留已输出的部分。
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    state = state.copyWith(streaming: false);
    unawaited(_persist());
  }

  /// 结束对话并生成学习总结。
  Future<void> summarize() async {
    if (state.streaming || state.userTurns == 0) return;
    state = state.copyWith(summaryState: SummaryState.loading);
    try {
      final raw = await ref.read(aiProviderProvider).chat(ChatSummary.request(state.messages));
      final summary = ChatSummary.tryParse(raw);
      if (summary == null) {
        state = state.copyWith(summaryState: SummaryState.failed, summaryError: '模型没有按格式返回总结，可以再试一次');
        return;
      }
      state = state.copyWith(summary: summary, summaryState: SummaryState.done);
      await _persist();
    } on AIException catch (e) {
      state = state.copyWith(summaryState: SummaryState.failed, summaryError: e.message);
    }
  }

  void reset() => start(state.scenario);
}

final aiChatControllerProvider = NotifierProvider<AiChatController, ChatState>(AiChatController.new);
