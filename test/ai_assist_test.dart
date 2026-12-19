// AI 助手：配置、提示词、按钮显隐与面板流式输出。
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/features/ai_assist/ai_assist.dart';
import 'package:zhanyan/features/ai_assist/ai_assist_sheet.dart';
import 'package:zhanyan/features/ai_chat/data/models/ai_config.dart';
import 'package:zhanyan/features/ai_chat/data/models/chat_message.dart';
import 'package:zhanyan/features/ai_chat/data/providers/ai_provider.dart';

class _FakeAI implements AIProvider {
  List<ChatMessage>? last;
  @override
  Stream<String> streamChat(List<ChatMessage> messages) {
    last = messages;
    return Stream.fromIterable(['**主干**：', 'The cat sat.']);
  }

  @override
  Future<String> chat(List<ChatMessage> messages) async => 'OK';
  @override
  Future<bool> checkConnection() async => true;
  @override
  String get name => 'Fake · m';
  @override
  int get historyLimit => 20;
}

Widget _host(AIProvider? ai) => ProviderScope(
      overrides: [aiAssistProvider.overrideWithValue(ai)],
      child: MaterialApp(
        home: Scaffold(
          body: AiAssistButton(
            label: 'AI 解析长难句',
            title: '解析',
            messages: () => AssistPrompts.explainSentences('The cat sat on the mat.'),
          ),
        ),
      ),
    );

void main() {
  test('配置序列化与完整性', () {
    const c = AssistConfig(mode: AssistMode.custom, api: ApiConfig(baseUrl: 'https://openrouter.ai/api/v1', model: 'x'));
    expect(c.customReady, isFalse); // 缺 Key
    expect(c.copyWith(hasKey: true).customReady, isTrue);
    const local = AssistConfig(mode: AssistMode.custom, api: ApiConfig(baseUrl: 'http://localhost:13305/api/v1', model: 'q'));
    expect(local.customReady, isTrue); // 本地免 Key
    final back = AssistConfig.fromJson(c.toJson());
    expect(back.mode, AssistMode.custom);
    expect(back.api.baseUrl, 'https://openrouter.ai/api/v1');
    expect(AssistConfig.fromJson(const {}).mode, AssistMode.off);
  });

  test('提示词与清理 Markdown', () {
    final m = AssistPrompts.makeExamples('abandon', 'v. 放弃');
    expect(m.first.role, ChatRole.system);
    expect(m.last.content, contains('abandon'));
    final r = AssistPrompts.reviewPronunciation(
        reference: 'I like it', recognized: 'I lie it', overall: 70, accuracy: 60, fluency: 80, completeness: 90,
        weakWords: ['like']);
    expect(r.last.content, contains('like'));
    expect(AssistPrompts.clean('## 标题\n**粗体**\n- 一点'), '标题\n粗体\n• 一点');
  });

  testWidgets('未配置时按钮不显示', (t) async {
    await t.pumpWidget(_host(null));
    expect(find.text('AI 解析长难句'), findsNothing);
  });

  testWidgets('配置后点击按钮流式显示结果', (t) async {
    final ai = _FakeAI();
    await t.pumpWidget(_host(ai));
    await t.tap(find.text('AI 解析长难句'));
    await t.pumpAndSettle();
    expect(find.textContaining('主干：The cat sat.'), findsOneWidget);
    expect(find.text('Fake · m'), findsOneWidget);
    expect(ai.last!.last.content, contains('The cat sat on the mat.'));
  });
}
