/// 云端 API 后端：任意 OpenAI 兼容接口（DeepSeek、通义千问、智谱、硅基流动、OpenAI 等）。
library;

import 'package:http/http.dart' as http;

import '../../../../core/network/http_policy.dart';
import '../models/ai_config.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';
import 'openai_compatible_client.dart';

class ApiAIProvider implements AIProvider {
  ApiAIProvider({
    required this.config,
    required String? apiKey,
    HttpPolicy policy = HttpPolicy.standard,
    http.Client Function()? clientFactory,
  })  : _apiKey = apiKey,
        _client = OpenAICompatibleClient(
          baseUrl: config.normalizedBaseUrl,
          model: config.model,
          apiKey: apiKey,
          temperature: config.temperature,
          maxTokens: config.maxTokens,
          policy: policy,
          extraHeaders: Uri.tryParse(config.normalizedBaseUrl)?.host == 'openrouter.ai'
              ? const {'HTTP-Referer': 'https://sincalaway.github.io/zhanyan/', 'X-Title': 'Zhanyan'}
              : const {},
          clientFactory: clientFactory,
        );

  final ApiConfig config;
  final String? _apiKey;
  final OpenAICompatibleClient _client;

  @override
  int get historyLimit => 20;

  @override
  String get name {
    final host = Uri.tryParse(config.normalizedBaseUrl)?.host ?? '';
    final preset = ApiPreset.forUrl(config.normalizedBaseUrl);
    return '${preset?.name ?? host} · ${config.model}';
  }

  void _ensureConfigured() {
    if (config.normalizedBaseUrl.isEmpty || Uri.tryParse(config.normalizedBaseUrl)?.hasScheme != true) {
      throw const AIException(AIErrorType.notConfigured, '请先在「AI 模型配置」里填写接口地址');
    }
    if ((_apiKey == null || _apiKey.isEmpty) && !config.keyOptional) {
      throw const AIException(AIErrorType.notConfigured, '请先在「AI 模型配置」里填写 API Key');
    }
    if (config.model.trim().isEmpty) {
      throw const AIException(AIErrorType.notConfigured, '请先填写模型名称');
    }
  }

  @override
  Stream<String> streamChat(List<ChatMessage> messages) async* {
    _ensureConfigured();
    yield* _client.stream(messages);
  }

  @override
  Future<String> chat(List<ChatMessage> messages) async {
    _ensureConfigured();
    return _client.complete(messages);
  }

  /// 列出当前 Key 可用的模型（免费模型排前面）；服务不支持时返回空列表。
  Future<List<String>> listModels() async {
    if (config.normalizedBaseUrl.isEmpty) return const [];
    final models = await _client.listModels() ?? const [];
    final sorted = [...models]..sort((a, b) {
        final fa = a.endsWith(':free') ? 0 : 1, fb = b.endsWith(':free') ? 0 : 1;
        return fa != fb ? fa - fb : a.compareTo(b);
      });
    return sorted;
  }

  @override
  Future<bool> checkConnection() async {
    _ensureConfigured();
    // 先查模型列表（不消耗额度）；服务不提供 /models 时发一个极短的对话请求
    final models = await _client.listModels();
    if (models != null && models.isNotEmpty && !models.contains(config.model)) {
      throw AIException(AIErrorType.notFound, '连接成功，但没有找到模型「${config.model}」。可用：${models.take(5).join('、')}');
    }
    if (models == null) {
      await _client.complete(const [ChatMessage.user('ping')], maxTokens: 1);
    }
    return true;
  }
}
