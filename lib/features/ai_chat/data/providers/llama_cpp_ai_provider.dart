/// 本地 llama.cpp 后端（llama-server）。
///
/// 启动：`llama-server -m model.gguf -c 4096 --port 8080`，对话走 `/v1/chat/completions`，
/// 健康检查走 `/health`（模型加载中返回 503）。
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../core/network/http_policy.dart';
import '../models/ai_config.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';
import 'openai_compatible_client.dart';

class LlamaCppAIProvider implements AIProvider {
  LlamaCppAIProvider({
    required this.config,
    HttpPolicy policy = const HttpPolicy(connectTimeout: Duration(seconds: 120)),
    http.Client Function()? clientFactory,
  })  : _factory = clientFactory ?? http.Client.new,
        _client = OpenAICompatibleClient(
          baseUrl: '${config.normalizedBaseUrl}/v1',
          model: 'local', // llama-server 忽略 model 字段，使用启动时加载的模型
          temperature: config.temperature,
          maxTokens: config.maxTokens,
          policy: policy,
          extraBody: const {'cache_prompt': true}, // 复用 KV 缓存，多轮对话更快
          clientFactory: clientFactory,
        );

  final LlamaCppConfig config;
  final OpenAICompatibleClient _client;
  final http.Client Function() _factory;

  @override
  String get name {
    final file = config.modelPath.split(RegExp(r'[/\\]')).last;
    return 'llama.cpp · ${file.isEmpty ? '本地模型' : file}';
  }

  /// 按上下文长度估算可携带的历史条数（每条约 120 token，预留 System Prompt 与回复）。
  @override
  int get historyLimit => ((config.contextLength - config.maxTokens - 600) ~/ 120).clamp(4, 20);

  @override
  Stream<String> streamChat(List<ChatMessage> messages) => _client.stream(messages);

  @override
  Future<String> chat(List<ChatMessage> messages) => _client.complete(messages);

  @override
  Future<bool> checkConnection() async {
    final client = _factory();
    try {
      final res = await client
          .get(Uri.parse('${config.normalizedBaseUrl}/health'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 503) {
        throw const AIException(AIErrorType.server, 'llama-server 正在加载模型，请稍候再试');
      }
      if (res.statusCode != 200) throw OpenAICompatibleClient.errorFromStatus(res.statusCode, res.body);
      final status = (jsonDecode(res.body) as Map?)?['status'];
      if (status != null && status != 'ok') {
        throw AIException(AIErrorType.server, 'llama-server 状态：$status');
      }
      return true;
    } on AIException {
      rethrow;
    } catch (_) {
      throw AIException(AIErrorType.network, '连不上 llama-server。请先启动：${config.launchCommand}');
    } finally {
      client.close();
    }
  }
}
