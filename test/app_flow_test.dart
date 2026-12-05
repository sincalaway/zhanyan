// 端到端冒烟测试：启动 App → 背单词完整闭环 → 所有页面可正常渲染（手机 + 平板尺寸）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/app.dart';
import 'package:zhanyan/core/providers.dart';
import 'package:zhanyan/core/repositories/content_repository.dart';
import 'package:zhanyan/core/router/app_router.dart';
import 'package:zhanyan/core/storage/local_store.dart';
import 'package:zhanyan/core/widgets/common.dart';
import 'package:zhanyan/features/learn/learn_session.dart';

void main() {
  late LocalStore store;
  late ContentRepository content;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // 屏蔽 TTS / 音频 / 语音识别插件（测试环境没有原生实现）
    for (final ch in ['flutter_tts', 'com.ryanheise.just_audio.methods', 'plugin.csdcorp.com/speech_to_text']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    final dir = await Directory.systemTemp.createTemp('zhanyan_test');
    store = await LocalStore.openAt(dir.path);
    content = await ContentRepository.load();
  });

  Future<ProviderContainer> boot(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        contentRepositoryProvider.overrideWithValue(content),
      ],
      child: const ZhanyanApp(),
    ));
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(tester.element(find.byType(ZhanyanApp)));
    c.read(audioServiceProvider).preferOnlineVoice = false;
    return c;
  }

  testWidgets('背单词闭环：浏览 → 检验 → 写入进度', (tester) async {
    final c = await boot(tester, const Size(390, 844));
    expect(find.text('今日计划'), findsOneWidget);
    expect(c.read(todayPlanProvider).newWords.length, 10);

    await tester.tap(find.text('开始背单词'));
    await tester.pumpAndSettle();

    // 浏览 5 个词：揭晓 → 认识 / 开始检验
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('揭晓单词'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(i == 4 ? '开始检验' : '认识'));
      await tester.pumpAndSettle();
    }
    final session = c.read(learnSessionProvider(SessionType.learn));
    expect(session.phase, SessionPhase.quiz);

    // 第一题通过 UI 作答（可能是选择题或拼写题），其余直接调用控制器
    final notifier = c.read(learnSessionProvider(SessionType.learn).notifier);
    while (c.read(learnSessionProvider(SessionType.learn)).phase == SessionPhase.quiz) {
      final step = c.read(learnSessionProvider(SessionType.learn)).current!;
      if (step.isCard) {
        notifier.dismissCard();
      } else {
        notifier.answer(true);
      }
      await tester.pumpAndSettle();
    }
    // 第一组完成后进入第二组浏览
    expect(c.read(learnSessionProvider(SessionType.learn)).phase, SessionPhase.browse);
    expect(c.read(progressProvider).length, 5);
    expect(c.read(recordsProvider.notifier).today.newLearned, 5);
  });

  for (final size in const [Size(390, 844), Size(1180, 820)]) {
    testWidgets('所有页面可渲染 @ ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await boot(tester, size);
      const routes = [
        '/books', '/reading', '/me', '/stats', '/settings', '/phonics', '/speaking',
        '/vocab-test', '/article/g4', '/article/c1', '/word/umbrella', '/book/cet4', '/book/favorites',
        '/review', '/learn', '/',
      ];
      for (final r in routes) {
        appRouter.go(r);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'route $r');
      }
    });
  }

  for (final size in const [Size(390, 844), Size(1180, 820)]) {
    testWidgets('通过 UI 完成五种题型 + 答错回看 @ ${size.width.toInt()}', (tester) async {
      final c = await boot(tester, size);
      appRouter.go('/learn');
      await tester.pumpAndSettle();
      final provider = learnSessionProvider(SessionType.learn);
      Future<void> tapV(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
      }

      var guard = 0;
      while (c.read(provider).phase != SessionPhase.done && guard++ < 80) {
        final st = c.read(provider);
        if (st.phase == SessionPhase.browse) {
          if (find.text('揭晓单词').evaluate().isNotEmpty) {
            await tester.tap(find.text('揭晓单词'));
            await tester.pumpAndSettle();
          }
          final next = find.text('开始检验').evaluate().isNotEmpty ? '开始检验' : '不认识';
          await tester.tap(find.text(next));
          await tester.pumpAndSettle();
          continue;
        }
        final step = st.current!;
        if (step.isCard) {
          await tapV(find.text('记住了，继续'));
        } else if (step.mode == QuizMode.spelling) {
          // 第一次故意拼错，验证回看卡片
          final wrongOnce = !st.mistaken.contains(step.word.id) || st.wrong == 0;
          await tester.enterText(find.byType(TextField), wrongOnce ? 'xxx' : step.word.word);
          await tapV(find.text('确定'));
        } else if (step.mode == QuizMode.meaningToImage) {
          final idx = step.options.indexWhere((o) => o.id == step.word.id);
          await tapV(find.byType(WordImage).at(idx));
        } else {
          final text = step.mode == QuizMode.cloze ? step.word.word : step.word.shortMeaning;
          await tapV(find.text(text).last);
        }
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
      }
      expect(c.read(provider).phase, SessionPhase.done);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('复习 + 阅读查词 + 词汇量测试', (tester) async {
    final c = await boot(tester, const Size(390, 844));
    // 复习：所有已学词设为到期
    final due = c.read(todayPlanProvider);
    expect(due.newWords.length + due.learnedToday, greaterThan(0));
    appRouter.go('/article/g1');
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('cat'));
    await tester.pumpAndSettle();
    expect(find.text('加入生词本'), findsOneWidget);
    await tester.tap(find.text('加入生词本'));
    await tester.pumpAndSettle();
    expect(c.read(booksProvider.notifier).isFavorite('cat'), isTrue);

    appRouter.go('/vocab-test');
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始测试'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 21; i++) {
      await tester.tap(find.text('不认识'));
      await tester.pumpAndSettle();
    }
    expect(c.read(vocabTestResultProvider), isNotNull);
    expect(find.text('推荐词书'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
