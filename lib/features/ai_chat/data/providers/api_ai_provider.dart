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
    final preset = ApiPreset.all.where((p) => Uri.tryParse(p.baseUrl)?.host == host).firstOrNull;
    return '${preset?.name ?? host} · ${config.model}';
  }

  void _ensureConfigured() {
    if (config.normalizedBaseUrl.isEmpty || Uri.tryParse(config.normalizedBaseUrl)?.hasScheme != true) {
      throw const AIException(AIErrorType.notConfigured, '请先在「AI 模型配置」里填写接口地址');
    }
    if (_apiKey == null || _apiKey.isEmpty) {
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
