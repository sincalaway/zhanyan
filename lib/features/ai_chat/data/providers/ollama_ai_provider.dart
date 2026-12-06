/// 本地 Ollama 后端。
///
/// 对话走 Ollama 的 OpenAI 兼容接口 `/v1/chat/completions`（流式 SSE），
/// 测试连接与模型列表走原生接口 `/api/tags`。
/// 网页版需要启动 Ollama 时允许跨域：`OLLAMA_ORIGINS=* ollama serve`。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../core/network/http_policy.dart';
import '../models/ai_config.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';
import 'openai_compatible_client.dart';

class OllamaAIProvider implements AIProvider {
  OllamaAIProvider({
    required this.config,
    HttpPolicy policy = const HttpPolicy(connectTimeout: Duration(seconds: 120)), // 首次加载模型较慢
    http.Client Function()? clientFactory,
  })  : _factory = clientFactory ?? http.Client.new,
        _client = OpenAICompatibleClient(
          baseUrl: '${config.normalizedBaseUrl}/v1',
          model: config.model,
          temperature: config.temperature,
          policy: policy,
          clientFactory: clientFactory,
        );

  final OllamaConfig config;
  final OpenAICompatibleClient _client;
  final http.Client Function() _factory;

  @override
  String get name => 'Ollama · ${config.model}';

  @override
  int get historyLimit => 12;

  @override
  Stream<String> streamChat(List<ChatMessage> messages) => _client.stream(messages);

  @override
  Future<String> chat(List<ChatMessage> messages) => _client.complete(messages);

  /// 本机已下载的模型列表。
  Future<List<String>> listModels() async {
    final client = _factory();
    try {
      final res = await client
          .get(Uri.parse('${config.normalizedBaseUrl}/api/tags'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) throw OpenAICompatibleClient.errorFromStatus(res.statusCode, res.body);
      final models = (jsonDecode(utf8.decode(res.bodyBytes))['models'] as List?) ?? const [];
      return [for (final m in models) '${(m as Map)['name']}'];
    } on AIException {
      rethrow;
    } catch (_) {
      throw const AIException(
        AIErrorType.network,
        '连不上 Ollama。请确认已运行 `ollama serve`，地址正确；网页版需设置 OLLAMA_ORIGINS=*；手机访问电脑需用电脑的局域网 IP 并设置 OLLAMA_HOST=0.0.0.0',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<bool> checkConnection() async {
    final models = await listModels();
    if (models.isEmpty) {
      throw const AIException(AIErrorType.notFound, 'Ollama 已连接，但还没有模型。先运行：ollama pull qwen2.5:7b');
    }
    final want = config.model.contains(':') ? config.model : '${config.model}:latest';
    if (!models.contains(config.model) && !models.contains(want)) {
      throw AIException(AIErrorType.notFound,
          '没有找到模型「${config.model}」，请先 ollama pull ${config.model}。本机已有：${models.take(6).join('、')}');
    }
    return true;
  }
}
