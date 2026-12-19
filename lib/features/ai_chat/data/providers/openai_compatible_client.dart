/// OpenAI Chat Completions 兼容协议的 HTTP 客户端（SSE 流式 + 非流式）。
///
/// 云端 API、Ollama（`/v1/chat/completions`）、llama-server 都兼容这套协议，
/// 三个 Provider 共用这一份实现，只是地址、鉴权和默认参数不同。
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../core/network/http_policy.dart';
import '../models/chat_message.dart';
import 'ai_provider.dart';

class OpenAICompatibleClient {
  OpenAICompatibleClient({
    required this.baseUrl,
    required this.model,
    this.apiKey,
    this.temperature = 0.7,
    this.maxTokens = 800,
    this.policy = HttpPolicy.standard,
    this.extraBody = const {},
    this.extraHeaders = const {},
    http.Client Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final String baseUrl;
  final String model;
  final String? apiKey;
  final double temperature;
  final int maxTokens;
  final HttpPolicy policy;

  /// 后端特有参数（例如 llama-server 的 n_ctx 相关参数）。
  final Map<String, dynamic> extraBody;

  /// 服务商要求的额外请求头（如 OpenRouter 的 HTTP-Referer / X-Title）。
  final Map<String, String> extraHeaders;

  /// 推理类模型（gpt-5、o 系列等）不接受 temperature / max_tokens：
  /// 第一次被 400 拒绝后改用 max_completion_tokens 且不传 temperature，之后保持。
  bool _reasoningCompat = false;

  static bool isParamRejection(AIException e) {
    if (e.statusCode != 400 && e.statusCode != 422) return false;
    final m = e.message.toLowerCase();
    return m.contains('max_tokens') || m.contains('temperature') || m.contains('max_completion_tokens');
  }
  final http.Client Function() _clientFactory;

  Uri get _chatUri => Uri.parse('$baseUrl/chat/completions');
  Uri get _modelsUri => Uri.parse('$baseUrl/models');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json, text/event-stream',
        if (apiKey != null && apiKey!.isNotEmpty) 'Authorization': 'Bearer $apiKey',
        ...extraHeaders,
      };

  String _body(List<ChatMessage> messages, {required bool stream, int? maxTokens}) => jsonEncode({
        'model': model,
        'messages': messages.map((m) => m.toOpenAI()).toList(),
        if (!_reasoningCompat) 'temperature': temperature,
        if (!_reasoningCompat) 'max_tokens': maxTokens ?? this.maxTokens,
        // 推理模型的思考也计入上限，给足余量
        if (_reasoningCompat) 'max_completion_tokens': (maxTokens ?? this.maxTokens) * 4,
        'stream': stream,
        ...extraBody,
      });

  /// 流式输出。只在收到第一个字节之前按策略重试；取消订阅会中断请求。
  Stream<String> stream(List<ChatMessage> messages) {
    late StreamController<String> controller;
    http.Client? client;
    StreamSubscription<String>? sub;

    Future<void> start() async {
      try {
        final response = await policy.retry<http.StreamedResponse>((_) async {
          client?.close();
          client = _clientFactory();
          final req = http.Request('POST', _chatUri)
            ..headers.addAll(_headers)
            ..body = _body(messages, stream: true);
          final res = await client!.send(req).timeout(policy.connectTimeout);
          if (res.statusCode != 200) {
            final text = await res.stream.bytesToString().timeout(policy.connectTimeout, onTimeout: () => '');
            throw errorFromStatus(res.statusCode, text);
          }
          return res;
        }, shouldRetry: _retryable);

        var done = false;
        sub = response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(policy.idleTimeout)
            .listen(
          (line) {
            if (done) return;
            final String? delta;
            try {
              delta = parseSseLine(line);
            } catch (e) {
              done = true;
              controller.addError(_wrap(e));
              controller.close();
              client?.close();
              sub?.cancel();
              return;
            }
            if (delta == null) return;
            if (delta == _doneMarker) {
              done = true;
              controller.close();
              client?.close();
              return;
            }
            if (delta.isNotEmpty) controller.add(delta);
          },
          onError: (Object e) {
            controller.addError(_wrap(e));
            controller.close();
            client?.close();
          },
          onDone: () {
            if (!controller.isClosed) controller.close();
            client?.close();
          },
          cancelOnError: true,
        );
      } catch (e) {
        if (e is AIException && !_reasoningCompat && isParamRejection(e)) {
          _reasoningCompat = true;
          return start();
        }
        controller.addError(_wrap(e));
        await controller.close();
        client?.close();
      }
    }

    controller = StreamController<String>(
      onListen: start,
      onCancel: () async {
        await sub?.cancel();
        client?.close();
      },
    );
    return controller.stream;
  }

  /// 非流式。
  Future<String> complete(List<ChatMessage> messages, {int? maxTokens}) async {
    try {
      return await policy.retry((_) async {
        final client = _clientFactory();
        try {
          final res = await client
              .post(_chatUri, headers: _headers, body: _body(messages, stream: false, maxTokens: maxTokens))
              .timeout(policy.connectTimeout + policy.idleTimeout);
          final text = utf8.decode(res.bodyBytes);
          if (res.statusCode != 200) throw errorFromStatus(res.statusCode, text);
          final json = jsonDecode(text) as Map<String, dynamic>;
          final content = (json['choices'] as List?)?.firstOrNull?['message']?['content'];
          if (content is! String) {
            throw const AIException(AIErrorType.badResponse, '模型返回内容无法解析');
          }
          return content;
        } finally {
          client.close();
        }
      }, shouldRetry: _retryable);
    } catch (e) {
      if (e is AIException && !_reasoningCompat && isParamRejection(e)) {
        _reasoningCompat = true;
        return complete(messages, maxTokens: maxTokens);
      }
      throw _wrap(e);
    }
  }

  /// 列出模型（用于测试连接）；接口不存在时返回 null。
  Future<List<String>?> listModels() async {
    final client = _clientFactory();
    try {
      final res = await client.get(_modelsUri, headers: _headers).timeout(policy.connectTimeout);
      if (res.statusCode == 404 || res.statusCode == 405) return null;
      if (res.statusCode != 200) throw errorFromStatus(res.statusCode, utf8.decode(res.bodyBytes));
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final data = (json is Map ? json['data'] : null) as List?;
      return data?.map((e) => '${(e as Map)['id']}').toList() ?? const [];
    } catch (e) {
      throw _wrap(e);
    } finally {
      client.close();
    }
  }

  static const _doneMarker = '\u0000[DONE]';

  /// 解析一行 SSE：返回文本增量；`[DONE]` 返回内部结束标记；非数据行返回 null。
  static String? parseSseLine(String line) {
    final l = line.trim();
    if (!l.startsWith('data:')) return null;
    final payload = l.substring(5).trim();
    if (payload.isEmpty) return null;
    if (payload == '[DONE]') return _doneMarker;
    try {
      final j = jsonDecode(payload) as Map<String, dynamic>;
      if (j['error'] != null) {
        final err = j['error'];
        throw AIException(AIErrorType.server, '模型服务出错：${err is Map ? err['message'] : err}');
      }
      final choice = (j['choices'] as List?)?.firstOrNull as Map?;
      final delta = choice?['delta'] as Map?;
      // 部分推理模型会先输出 reasoning_content，这里只取正式回复
      final content = delta?['content'] ?? choice?['text'];
      return content is String ? content : '';
    } on AIException {
      rethrow;
    } catch (_) {
      return null; // 心跳或无法识别的行
    }
  }

  static AIException errorFromStatus(int code, String body) {
    String detail = '';
    try {
      final j = jsonDecode(body);
      final e = j is Map ? j['error'] : null;
      detail = (e is Map ? e['message'] : e)?.toString() ?? '';
    } catch (_) {}
    final suffix = detail.isEmpty ? '' : '（$detail）';
    return switch (code) {
      401 || 403 => AIException(AIErrorType.unauthorized, 'API Key 无效或没有权限$suffix', statusCode: code),
      404 => AIException(AIErrorType.notFound, '接口地址或模型名称不正确$suffix', statusCode: code),
      402 => AIException(AIErrorType.rateLimited, '账户余额不足$suffix', statusCode: code),
      429 => AIException(AIErrorType.rateLimited, '请求太频繁或额度已用完，请稍后再试$suffix', statusCode: code),
      >= 500 => AIException(AIErrorType.server, '模型服务暂时不可用（$code）$suffix', statusCode: code),
      _ => AIException(AIErrorType.badResponse, '请求失败（$code）$suffix', statusCode: code),
    };
  }

  static bool _retryable(Object e) {
    if (e is AIException) return e.retryable && e.statusCode != 402;
    return true; // 网络异常、超时
  }

  static AIException _wrap(Object e) {
    if (e is AIException) return e;
    if (e is TimeoutException) return const AIException(AIErrorType.network, '连接超时，请检查网络或服务地址');
    final s = '$e';
    if (s.contains('XMLHttpRequest') || s.contains('Failed to fetch')) {
      return const AIException(AIErrorType.network, '请求被浏览器拦截（跨域）或网络不通。网页版请使用支持跨域的服务，或使用 App');
    }
    return const AIException(AIErrorType.network, '网络连接失败，请检查网络或服务地址');
  }
}
