/// AI 推理后端统一抽象。
///
/// 三种实现：
/// - `ApiAIProvider`：云端 OpenAI 兼容接口；
/// - `OllamaAIProvider`：本地 Ollama；
/// - `LlamaCppAIProvider`：本地 llama.cpp / llama-server。
///
/// 通过 Riverpod 的 `aiProviderProvider` 管理当前后端，修改配置即可热切换。
library;

import '../models/chat_message.dart';

abstract class AIProvider {
  /// 流式对话：逐段返回模型输出的文本增量。
  Stream<String> streamChat(List<ChatMessage> messages);

  /// 非流式对话：返回完整回复。
  Future<String> chat(List<ChatMessage> messages);

  /// 测试连接：服务可达、鉴权通过、模型可用时返回 true；失败时抛出 [AIException] 说明原因。
  Future<bool> checkConnection();

  /// 用于界面显示的后端名称（例如「DeepSeek · deepseek-chat」）。
  String get name;

  /// 每次请求最多携带的历史消息条数（本地小模型上下文短，需要更少）。
  int get historyLimit => 20;
}

enum AIErrorType {
  /// 没有配置 API Key / 地址。
  notConfigured,

  /// 401 / 403：Key 无效或无权限。
  unauthorized,

  /// 404：地址或模型名错误。
  notFound,

  /// 429：请求太频繁或额度用完。
  rateLimited,

  /// 5xx：服务端错误。
  server,

  /// 网络不通 / 超时 / 跨域被拦截。
  network,

  /// 返回内容无法解析。
  badResponse,

  /// 用户取消。
  cancelled,
}

class AIException implements Exception {
  const AIException(this.type, this.message, {this.statusCode});
  final AIErrorType type;

  /// 可直接展示给用户的中文说明。
  final String message;
  final int? statusCode;

  bool get retryable => type == AIErrorType.network || type == AIErrorType.server || type == AIErrorType.rateLimited;

  @override
  String toString() => message;
}
