// 句中点词：每个英文词可点，弹出音标 + 中文释义，并高亮目标词。
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/providers.dart';
import 'package:zhanyan/core/repositories/content_repository.dart';
import 'package:zhanyan/core/storage/local_store.dart';
import 'package:zhanyan/features/dictionary/tappable_text.dart';

void main() {
  late LocalStore store;
  late ContentRepository content;
  final spoken = <String>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final ch in ['com.ryanheise.just_audio.methods', 'plugin.csdcorp.com/speech_to_text']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), (call) async {
      if (call.method == 'speak') spoken.add(call.arguments as String);
      return 1;
    });
    final dir = await Directory.systemTemp.createTemp('zhanyan_tap');
    store = await LocalStore.openAt(dir.path);
    content = await ContentRepository.load();
  });

  TextSpan spanOf(WidgetTester tester, String word) {
    final rich = tester.widget<RichText>(find.byType(RichText).first);
    TextSpan? hit;
    rich.text.visitChildren((s) {
      if (s is TextSpan && s.text == word) hit = s;
      return hit == null;
    });
    return hit!;
  }

  testWidgets('点句中单词 → 朗读 + 音标 + 中文释义', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        contentRepositoryProvider.overrideWithValue(content),
      ],
      child: const MaterialApp(
        home: Scaffold(body: TappableText('The wolves began to howl at night.', highlight: 'howl')),
      ),
    ));
    final c = ProviderScope.containerOf(tester.element(find.byType(TappableText)));
    c.read(audioServiceProvider).preferOnlineVoice = false;

    // 目标词高亮、普通词不高亮；标点不可点
    expect(spanOf(tester, 'howl').style?.fontWeight, FontWeight.w700);
    expect(spanOf(tester, 'night').style, isNull);
    expect(spanOf(tester, 'night').recognizer, isA<TapGestureRecognizer>());

    (spanOf(tester, 'howl').recognizer! as TapGestureRecognizer).onTap!();
    await tester.pumpAndSettle();
    expect(find.textContaining('咆哮'), findsWidgets);
    expect(find.textContaining('/haʊl/'), findsWidgets);
    expect(spoken, contains('howl'));

    // 句中其他词同样可查
    Navigator.of(tester.element(find.textContaining('咆哮').first)).pop();
    await tester.pumpAndSettle();
    (spanOf(tester, 'night').recognizer! as TapGestureRecognizer).onTap!();
    await tester.pumpAndSettle();
    expect(find.textContaining('夜'), findsWidgets);
    expect(spoken, contains('night'));
  });
}
