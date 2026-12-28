import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/core/models/sync_meta.dart';
import 'package:zhanyan/core/models/user_progress.dart';
import 'package:zhanyan/core/network/http_policy.dart';
import 'package:zhanyan/core/providers.dart';
import 'package:zhanyan/core/services/backup_service.dart';
import 'package:zhanyan/core/storage/local_store.dart';
import 'package:zhanyan/features/ai_chat/ai_providers.dart';
import 'package:zhanyan/features/ai_chat/data/models/ai_config.dart';
import 'package:zhanyan/features/ai_chat/data/models/chat_message.dart';
import 'package:zhanyan/features/ai_chat/data/providers/ai_provider.dart';
import 'package:zhanyan/features/ai_chat/data/providers/llama_cpp_ai_provider.dart';
import 'package:zhanyan/features/ai_chat/data/providers/ollama_ai_provider.dart';
import 'package:zhanyan/features/ai_chat/domain/chat_summary.dart';
import 'package:zhanyan/features/ai_chat/domain/scenarios.dart';
import 'package:zhanyan/features/sync/data/sync_engine.dart';
import 'package:zhanyan/features/sync/data/sync_remote.dart';
import 'package:zhanyan/features/sync/domain/sync_models.dart';

const fast = HttpPolicy(baseDelay: Duration(milliseconds: 1), connectTimeout: Duration(seconds: 2));

String sse(List<String> deltas) => [
      for (final d in deltas) 'data: ${jsonEncode({'choices': [{'delta': {'content': d}}]})}\n\n',
      'data: [DONE]\n\n',
    ].join();

/// 假后端：流式吐出固定回复，非流式返回总结 JSON。
class FakeAI implements AIProvider {
  FakeAI({this.reply = 'Sounds great! What else?', this.summaryJson});
  final String reply;
  final String? summaryJson;
  final calls = <List<ChatMessage>>[];

  @override
  String get name => 'Fake';
  @override
  int get historyLimit => 4;
  @override
  Stream<String> streamChat(List<ChatMessage> messages) async* {
    calls.add(messages);
    for (final w in reply.split(' ')) {
      yield '$w ';
    }
  }

  @override
  Future<String> chat(List<ChatMessage> messages) async => summaryJson ?? 'not json';
  @override
  Future<bool> checkConnection() async => true;
}

class NoopRemote implements SyncRemote {
  @override
  Future<List<RemoteRecord>> pull(String userId, {DateTime? since, int limit = 500}) async => const [];
  @override
  Future<void> push(String userId, List<RemoteRecord> records) async {}
}

void main() {
  group('Ollama', () {
    test('流式对话走 /v1/chat/completions，不带鉴权头', () async {
      http.BaseRequest? seen;
      final p = OllamaAIProvider(
        config: const OllamaConfig(baseUrl: 'http://192.168.1.5:11434/', model: 'qwen2.5:7b'),
        policy: fast,
        clientFactory: () => MockClient.streaming((req, _) async {
          seen = req;
          return http.StreamedResponse(Stream.value(utf8.encode(sse(['Hi', '!']))), 200);
        }),
      );
      expect((await p.streamChat(const [ChatMessage.user('hey')]).toList()).join(), 'Hi!');
      expect(seen!.url.toString(), 'http://192.168.1.5:11434/v1/chat/completions');
      expect(seen!.headers.containsKey('Authorization'), isFalse);
      expect(p.name, 'Ollama · qwen2.5:7b');
    });

    test('测试连接：读取 /api/tags，缺模型时提示 pull', () async {
      OllamaAIProvider make(String model) => OllamaAIProvider(
            config: OllamaConfig(model: model),
            clientFactory: () => MockClient((req) async {
              expect(req.url.path, '/api/tags');
              return http.Response(jsonEncode({'models': [{'name': 'qwen2.5:7b'}, {'name': 'llama3.2:latest'}]}), 200);
            }),
          );
      expect(await make('qwen2.5:7b').checkConnection(), isTrue);
      expect(await make('llama3.2').checkConnection(), isTrue); // 省略 :latest
      await expectLater(make('gemma2').checkConnection(),
          throwsA(isA<AIException>().having((e) => e.message, 'm', contains('ollama pull gemma2'))));
      expect(await make('x').listModels(), ['qwen2.5:7b', 'llama3.2:latest']);
    });

    test('连不上时给出排查提示', () async {
      final p = OllamaAIProvider(
        config: const OllamaConfig(),
        clientFactory: () => MockClient((req) async => throw const SocketException('refused')),
      );
      await expectLater(p.checkConnection(),
          throwsA(isA<AIException>().having((e) => e.message, 'm', contains('ollama serve'))));
    });
  });

  group('llama.cpp', () {
    test('健康检查：200 ok / 503 加载中', () async {
      LlamaCppAIProvider make(int code, String body) => LlamaCppAIProvider(
            config: const LlamaCppConfig(),
            clientFactory: () => MockClient((req) async {
              expect(req.url.path, '/health');
              return http.Response(body, code);
            }),
          );
      expect(await make(200, '{"status":"ok"}').checkConnection(), isTrue);
      await expectLater(make(503, '{"status":"loading model"}').checkConnection(),
          throwsA(isA<AIException>().having((e) => e.message, 'm', contains('加载'))));
    });

    test('请求带 cache_prompt 与 max_tokens，历史条数随上下文变化', () async {
      Map? body;
      final p = LlamaCppAIProvider(
        config: const LlamaCppConfig(baseUrl: 'http://localhost:8080/v1', maxTokens: 256, modelPath: '/m/qwen.gguf'),
        policy: fast,
        clientFactory: () => MockClient.streaming((req, _) async {
          body = jsonDecode((req as http.Request).body) as Map;
          expect(req.url.toString(), 'http://localhost:8080/v1/chat/completions');
          return http.StreamedResponse(Stream.value(utf8.encode(sse(['ok']))), 200);
        }),
      );
      await p.streamChat(const [ChatMessage.user('hi')]).toList();
      expect(body!['cache_prompt'], isTrue);
      expect(body!['max_tokens'], 256);
      expect(p.name, 'llama.cpp · qwen.gguf');
      expect(const LlamaCppConfig(contextLength: 2048).launchCommand, contains('-c 2048'));
      expect(LlamaCppAIProvider(config: const LlamaCppConfig(contextLength: 2048)).historyLimit,
          lessThan(LlamaCppAIProvider(config: const LlamaCppConfig(contextLength: 8192)).historyLimit));
    });

    test('配置 JSON 往返 & buildAIProvider 热切换', () {
      const c = AIConfig(backend: AIBackend.llamaCpp, llamaCpp: LlamaCppConfig(contextLength: 8192));
      final back = AIConfig.fromJson(c.toJson());
      expect(back.backend, AIBackend.llamaCpp);
      expect(back.llamaCpp.contextLength, 8192);
      expect(back.ready, isTrue); // 本地后端不需要 Key
      expect(buildAIProvider(back, null), isA<LlamaCppAIProvider>());
      expect(buildAIProvider(back.copyWith(backend: AIBackend.ollama), null), isA<OllamaAIProvider>());
      expect(const AIConfig().ready, isFalse);
    });
  });

  group('对话总结与会话', () {
    test('总结 JSON 容错解析（```json 包裹、过滤非英文词）', () {
      const raw = '好的：\n```json\n{"overall":"表达流畅","score":86.4,"strengths":["敢说"],'
          '"mistakes":[{"wrong":"I go","right":"I went","why":"过去时"}],'
          '"words":[{"word":"reservation","meaning":"预订"},{"word":"预订","meaning":"x"}]}\n```';
      final s = ChatSummary.tryParse(raw)!;
      expect(s.score, 86);
      expect(s.mistakes.single.right, 'I went');
      expect(s.words.map((w) => w.word), ['reservation']);
      expect(ChatSummary.tryParse('sorry, no json'), isNull);
      final req = ChatSummary.request(const [ChatMessage.assistant('Hi\n[[feedback]]\nx'), ChatMessage.user('I go park')]);
      expect(req.last.content, 'Tutor: Hi\nLearner: I go park');
    });

    test('会话 JSON 往返；场景查找', () {
      final s = ChatSession(
        id: 'c1',
        scenarioId: 'restaurant',
        messages: const [ChatMessage.assistant('Welcome'), ChatMessage.user('A table for two')],
        createdAt: DateTime(2026, 12, 6),
        updatedAt: DateTime(2026, 12, 6, 1),
        summary: const ChatSummary(overall: 'ok', score: 80),
      );
      final back = ChatSession.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map);
      expect(back.userTurns, 1);
      expect(back.preview, 'A table for two');
      expect(back.summary!.score, 80);
      expect(ChatScenario.byId('restaurant').title, '餐厅点餐');
      expect(ChatScenario.byId('nope'), ChatScenario.free);
      expect(ChatScenario.all.length, greaterThanOrEqualTo(8));
    });
  });

  group('需要本地存储', () {
    late Directory dir;
    late LocalStore store;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('zhanyan_p3');
      store = await LocalStore.openAt(dir.path);
    });
    tearDown(() async {
      // 等待控制器里异步的历史写入落盘后再关闭，避免 CI 上 "Box has already been closed"
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test('场景对话：带场景 Prompt、限制历史条数、保存历史、生成总结', () async {
      final fake = FakeAI(
        summaryJson: '{"overall":"不错","score":90,"words":[{"word":"menu","meaning":"菜单"}]}',
      );
      final c = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        aiProviderProvider.overrideWithValue(fake),
      ]);
      addTearDown(c.dispose);
      final ctrl = c.read(aiChatControllerProvider.notifier);
      ctrl.start(ChatScenario.byId('restaurant'));
      expect(c.read(aiChatControllerProvider).messages.single.content, contains("Luigi's"));

      for (var i = 0; i < 4; i++) {
        await ctrl.send('message $i');
        await pumpEventQueue();
      }
      final st = c.read(aiChatControllerProvider);
      expect(st.streaming, isFalse);
      expect(st.userTurns, 4);
      expect(st.messages.last.content.trim(), 'Sounds great! What else?');
      final last = fake.calls.last;
      expect(last.first.role, ChatRole.system);
      expect(last.first.content, contains('waiter'));
      expect(last.length, 1 + 4); // system + historyLimit
      // 历史写入是异步的（CI 上磁盘较慢），等到写完再断言
      await _waitFor(() => c.read(chatHistoryProvider).singleOrNull?.userTurns == 4);
      expect(c.read(chatHistoryProvider).single.userTurns, 4);
      expect(c.read(recordsProvider.notifier).today.speaking, 1);

      await ctrl.summarize();
      expect(c.read(aiChatControllerProvider).summaryState, SummaryState.done);
      expect(c.read(chatHistoryProvider).single.summary!.score, 90);

      // 打开历史会话
      ctrl.start(ChatScenario.free);
      ctrl.open(c.read(chatHistoryProvider).single);
      expect(c.read(aiChatControllerProvider).scenario.id, 'restaurant');
      expect(c.read(aiChatControllerProvider).summary!.words.single.word, 'menu');
    });

    test('总结格式不对时进入失败状态', () async {
      final c = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        aiProviderProvider.overrideWithValue(FakeAI()),
      ]);
      addTearDown(c.dispose);
      final sub = c.listen(aiChatControllerProvider, (_, __) {}); // 保持存活，避免 autoDispose 竞态
      addTearDown(sub.close);
      final ctrl = c.read(aiChatControllerProvider.notifier);
      await ctrl.send('hello');
      await pumpEventQueue();
      await ctrl.summarize();
      expect(c.read(aiChatControllerProvider).summaryState, SummaryState.failed);
    });

    test('JSON 导出导入：合并时保留较新版本，导入记录待同步，排除同步游标', () async {
      final old = UserProgress(wordId: 'apple', stage: 1).withMeta(SyncMeta(updatedAt: DateTime.utc(2026)));
      final newer = UserProgress(wordId: 'pear', stage: 5).withMeta(SyncMeta(updatedAt: DateTime.utc(2027)));
      await store.progress.put('apple', old.toJson());
      await store.progress.put('pear', newer.toJson());
      await store.meta.put('sync_cursor:u1', '2030-01-01');
      await store.meta.put('vocab_test', {'estimate': 4000});
      final backup = BackupService(store);
      final json = backup.exportJson();
      expect(json, isNot(contains('sync_cursor')));

      // 模拟另一台设备：apple 更新、pear 更旧、多一个 kiwi
      final data = jsonDecode(json) as Map;
      final boxes = data['boxes'] as Map;
      (boxes['progress'] as Map)['apple'] =
          UserProgress(wordId: 'apple', stage: 3).withMeta(SyncMeta(updatedAt: DateTime.utc(2028))).toJson();
      (boxes['progress'] as Map)['pear'] =
          UserProgress(wordId: 'pear', stage: 0).withMeta(SyncMeta(updatedAt: DateTime.utc(2025))).toJson();
      (boxes['progress'] as Map)['kiwi'] = UserProgress(wordId: 'kiwi').toJson();
      final r = await backup.importJson(jsonEncode(data));
      expect(r.added, 1);
      expect(r.updated, 1);
      expect(UserProgress.fromJson(store.progress.get('apple') as Map).stage, 3);
      expect(UserProgress.fromJson(store.progress.get('pear') as Map).stage, 5);
      expect(SyncMeta.fromJson(store.progress.get('apple') as Map).needsSync, isTrue);

      await expectLater(backup.importJson('{"app":"other"}'), throwsA(isA<BackupException>()));
      await expectLater(backup.importJson('not json'), throwsA(isA<BackupException>()));
    });

    test('手动处理冲突：改用另一版本 / 合并生词本', () async {
      final engine = SyncEngine(remote: NoopRemote(), meta: store.meta, boxes: {
        SyncEntity.wordProgress: store.progress,
        SyncEntity.notebook: store.customBooks,
      });
      await store.progress.put('cat', UserProgress(wordId: 'cat', stage: 6).toJson());
      await engine.resolveConflict(SyncConflict(
        entity: SyncEntity.wordProgress,
        key: 'cat',
        localUpdatedAt: DateTime.utc(2027),
        remoteUpdatedAt: DateTime.utc(2026),
        keptLocal: true,
        at: DateTime.now(),
        discarded: UserProgress(wordId: 'cat', stage: 2).toJson()..removeWhere((k, _) => SyncMeta.keys.contains(k)),
      ));
      final cat = UserProgress.fromJson(store.progress.get('cat') as Map);
      expect(cat.stage, 2);
      expect(cat.meta.needsSync, isTrue);

      await store.customBooks.put('favorites', {
        'id': 'favorites', 'name': '生词本', 'isCustom': true,
        'words': [{'word': 'apple', 'meaning': '苹果'}],
        ...SyncMeta.now().toJson(),
      });
      final conflict = SyncConflict(
        entity: SyncEntity.notebook,
        key: 'favorites',
        localUpdatedAt: DateTime.utc(2027),
        remoteUpdatedAt: DateTime.utc(2026),
        keptLocal: true,
        at: DateTime.now(),
        discarded: {
          'id': 'favorites', 'name': '生词本', 'isCustom': true,
          'words': [{'word': 'Apple', 'meaning': '苹果'}, {'word': 'menu', 'meaning': '菜单'}],
        },
      );
      expect(conflict.canMerge, isTrue);
      await engine.resolveConflict(conflict, merge: true);
      final words = ((store.customBooks.get('favorites') as Map)['words'] as List).map((w) => (w as Map)['word']);
      expect(words, ['apple', 'menu']);
    });
  });
}

/// 轮询直到条件成立（最多 3 秒），用于等待异步落盘。
Future<void> _waitFor(bool Function() ok) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
