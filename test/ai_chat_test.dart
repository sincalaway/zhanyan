import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/core/network/http_policy.dart';
import 'package:zhanyan/features/ai_chat/data/models/ai_config.dart';
import 'package:zhanyan/features/ai_chat/data/models/chat_message.dart';
import 'package:zhanyan/features/ai_chat/data/providers/ai_provider.dart';
import 'package:zhanyan/features/ai_chat/data/providers/api_ai_provider.dart';
import 'package:zhanyan/features/ai_chat/data/providers/openai_compatible_client.dart';
import 'package:zhanyan/features/ai_chat/data/repositories/ai_config_repository.dart';
import 'package:zhanyan/features/ai_chat/domain/tutor_prompt.dart';

const fastPolicy = HttpPolicy(baseDelay: Duration(milliseconds: 1), connectTimeout: Duration(seconds: 2));

String sse(List<String> deltas) => [
      for (final d in deltas) 'data: ${jsonEncode({'choices': [{'delta': {'content': d}}]})}\n\n',
      'data: [DONE]\n\n',
    ].join();

http.Client Function() streamingClient(String body, {int status = 200, void Function(http.BaseRequest)? onRequest}) =>
    () => MockClient.streaming((req, _) async {
          onRequest?.call(req);
          return http.StreamedResponse(Stream.value(utf8.encode(body)), status);
        });

void main() {
  const cfg = ApiConfig(baseUrl: 'https://api.example.com/v1/', model: 'm1');

  group('OpenAI 兼容协议', () {
    test('SSE 行解析', () {
      expect(OpenAICompatibleClient.parseSseLine('data: {"choices":[{"delta":{"content":"Hi"}}]}'), 'Hi');
      expect(OpenAICompatibleClient.parseSseLine(': keep-alive'), isNull);
      expect(OpenAICompatibleClient.parseSseLine('data: {"choices":[{"delta":{"role":"assistant"}}]}'), '');
      expect(OpenAICompatibleClient.parseSseLine('data: [DONE]'), isNot(contains('Hi')));
    });

    test('HTTP 状态码转中文错误', () {
      expect(OpenAICompatibleClient.errorFromStatus(401, '{"error":{"message":"bad key"}}').type, AIErrorType.unauthorized);
      expect(OpenAICompatibleClient.errorFromStatus(401, '').message, contains('API Key'));
      expect(OpenAICompatibleClient.errorFromStatus(404, '').type, AIErrorType.notFound);
      expect(OpenAICompatibleClient.errorFromStatus(429, '').retryable, isTrue);
      expect(OpenAICompatibleClient.errorFromStatus(503, '').type, AIErrorType.server);
    });

    test('Base URL 规范化', () {
      expect(cfg.normalizedBaseUrl, 'https://api.example.com/v1');
      expect(const ApiConfig(baseUrl: 'https://x.com/v1/chat/completions').normalizedBaseUrl, 'https://x.com/v1');
    });
  });

  group('ApiAIProvider', () {
    test('预设：OpenRouter / NVIDIA / B.AI / AMD Lemonade', () {
      expect(ApiPreset.forUrl('https://openrouter.ai/api/v1')?.name, 'OpenRouter');
      expect(ApiPreset.forUrl('https://integrate.api.nvidia.com/v1/')?.name, '英伟达 NVIDIA');
      expect(ApiPreset.forUrl('https://api.b.ai/v1')?.name, 'B.AI');
      expect(ApiPreset.forUrl('http://localhost:13305/api/v1')?.keyOptional, isTrue);
      expect(isLocalBaseUrl('http://192.168.1.8:13305/api/v1'), isTrue);
      expect(isLocalBaseUrl('http://172.20.0.2:8000/v1'), isTrue);
      expect(isLocalBaseUrl('https://api.b.ai/v1'), isFalse);
      expect(const ApiConfig(baseUrl: 'http://192.168.1.8:13305/api/v1').keyOptional, isTrue);
      expect(const AIConfig(api: ApiConfig(baseUrl: 'http://localhost:13305/api/v1')).ready, isTrue);
      expect(const AIConfig(api: ApiConfig(baseUrl: 'https://openrouter.ai/api/v1')).ready, isFalse);
    });

    test('本地服务无需 Key；OpenRouter 带上来源请求头', () async {
      http.BaseRequest? seen;
      final local = ApiAIProvider(
        config: const ApiConfig(baseUrl: 'http://localhost:13305/api/v1', model: 'Qwen3-4B'),
        apiKey: null,
        policy: fastPolicy,
        clientFactory: streamingClient(sse(['ok']), onRequest: (r) => seen = r),
      );
      expect((await local.streamChat(const [ChatMessage.user('hi')]).toList()).join(), 'ok');
      expect(seen!.url.toString(), 'http://localhost:13305/api/v1/chat/completions');
      expect(seen!.headers.containsKey('Authorization'), isFalse);

      final or = ApiAIProvider(
        config: const ApiConfig(baseUrl: 'https://openrouter.ai/api/v1', model: 'openrouter/auto'),
        apiKey: 'sk-or',
        policy: fastPolicy,
        clientFactory: streamingClient(sse(['ok']), onRequest: (r) => seen = r),
      );
      await or.streamChat(const [ChatMessage.user('hi')]).toList();
      expect(seen!.headers['X-Title'], 'Zhanyan');
    });

    test('推理模型拒绝 max_tokens/temperature 时自动改参数重试', () async {
      final bodies = <Map>[];
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'k',
        policy: fastPolicy,
        clientFactory: () => MockClient.streaming((req, _) async {
          final b = jsonDecode((req as http.Request).body) as Map;
          bodies.add(b);
          if (b.containsKey('max_tokens')) {
            return http.StreamedResponse(
                Stream.value(utf8.encode('{"error":{"message":"Unsupported parameter: max_tokens"}}')), 400);
          }
          return http.StreamedResponse(Stream.value(utf8.encode(sse(['ok']))), 200);
        }),
      );
      expect((await p.streamChat(const [ChatMessage.user('hi')]).toList()).join(), 'ok');
      expect(bodies.length, 2);
      expect(bodies.last.containsKey('temperature'), isFalse);
      expect(bodies.last['max_completion_tokens'], isNotNull);
    });

    test('流式输出逐段返回，并带上鉴权与 stream 参数', () async {
      http.BaseRequest? seen;
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'sk-test',
        policy: fastPolicy,
        clientFactory: streamingClient(sse(['Hel', 'lo', '!']), onRequest: (r) => seen = r),
      );
      final parts = await p.streamChat(const [ChatMessage.user('hi')]).toList();
      expect(parts.join(), 'Hello!');
      expect(seen!.url.toString(), 'https://api.example.com/v1/chat/completions');
      expect(seen!.headers['Authorization'], 'Bearer sk-test');
      final body = jsonDecode((seen as http.Request).body) as Map;
      expect(body['stream'], isTrue);
      expect(body['model'], 'm1');
    });

    test('服务端 5xx 自动重试后成功', () async {
      var calls = 0;
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'k',
        policy: fastPolicy,
        clientFactory: () => MockClient.streaming((req, _) async {
          calls++;
          if (calls < 2) return http.StreamedResponse(Stream.value(utf8.encode('busy')), 503);
          return http.StreamedResponse(Stream.value(utf8.encode(sse(['ok']))), 200);
        }),
      );
      expect((await p.streamChat(const [ChatMessage.user('hi')]).toList()).join(), 'ok');
      expect(calls, 2);
    });

    test('401 不重试，直接给出 Key 无效', () async {
      var calls = 0;
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'k',
        policy: fastPolicy,
        clientFactory: () => MockClient.streaming((req, _) async {
          calls++;
          return http.StreamedResponse(Stream.value(utf8.encode('{"error":{"message":"invalid"}}')), 401);
        }),
      );
      await expectLater(p.streamChat(const [ChatMessage.user('hi')]).toList(),
          throwsA(isA<AIException>().having((e) => e.type, 'type', AIErrorType.unauthorized)));
      expect(calls, 1);
    });

    test('没有 Key 时提示去配置', () async {
      final p = ApiAIProvider(config: cfg, apiKey: null);
      await expectLater(p.streamChat(const [ChatMessage.user('hi')]).toList(),
          throwsA(isA<AIException>().having((e) => e.type, 'type', AIErrorType.notConfigured)));
    });

    test('非流式 chat', () async {
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'k',
        policy: fastPolicy,
        clientFactory: () => MockClient((req) async =>
            http.Response(jsonEncode({'choices': [{'message': {'content': 'Hi there'}}]}), 200)),
      );
      expect(await p.chat(const [ChatMessage.user('hi')]), 'Hi there');
    });

    test('测试连接：模型列表里没有该模型时给出可用模型', () async {
      final p = ApiAIProvider(
        config: cfg,
        apiKey: 'k',
        policy: fastPolicy,
        clientFactory: () => MockClient((req) async => http.Response(
            jsonEncode({'data': [{'id': 'deepseek-chat'}, {'id': 'deepseek-reasoner'}]}), 200)),
      );
      await expectLater(p.checkConnection(),
          throwsA(isA<AIException>().having((e) => e.message, 'message', contains('deepseek-chat'))));
    });

    test('名称显示服务商与模型', () {
      final p = ApiAIProvider(config: const ApiConfig(baseUrl: 'https://api.deepseek.com/v1', model: 'deepseek-chat'), apiKey: 'k');
      expect(p.name, 'DeepSeek · deepseek-chat');
    });
  });

  group('外教回复解析', () {
    test('解析纠错 / 更地道 / 重点词汇', () {
      const raw = 'That sounds fun! What did you eat?\n[[feedback]]\n'
          '✏️ 纠错：I go to park yesterday → I went to the park yesterday（过去时）\n'
          '🌟 更地道：I went to the park yesterday.\n'
          '📌 重点词汇：went（去，go 的过去式）, park（公园）';
      final r = TutorReply.parse(raw);
      expect(r.reply, 'That sounds fun! What did you eat?');
      expect(r.corrections.single, contains('I went to the park'));
      expect(r.better, 'I went to the park yesterday.');
      expect(r.keywords, hasLength(2));
    });

    test('流式时隐藏未完成的反馈与半个标记', () {
      expect(TutorReply.parse('Nice!\n[[feedback]]\n✏️ 纠', streaming: true).reply, 'Nice!');
      expect(TutorReply.parse('Nice! [[feed', streaming: true).reply, 'Nice!');
      expect(TutorReply.parse('Nice!').hasFeedback, isFalse);
    });

    test('System Prompt 随词汇量调整难度', () {
      expect(TutorPrompt.system(vocabEstimate: 1000), contains('A1-A2'));
      expect(TutorPrompt.system(vocabEstimate: 10000), contains('C1-C2'));
      expect(TutorPrompt.system(), contains(TutorPrompt.feedbackMarker));
    });
  });

  test('密钥存储（内存实现）', () async {
    final s = MemorySecretStore();
    await s.write('k', 'v');
    expect(await s.read('k'), 'v');
    await s.delete('k');
    expect(await s.read('k'), isNull);
  });

  test('重试策略：指数退避', () {
    const p = HttpPolicy(baseDelay: Duration(seconds: 1));
    expect(p.delayFor(0), const Duration(seconds: 1));
    expect(p.delayFor(2), const Duration(seconds: 4));
    expect(HttpPolicy.isRetryableStatus(429), isTrue);
    expect(HttpPolicy.isRetryableStatus(400), isFalse);
  });
}
