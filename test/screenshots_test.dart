// 生成 README 截图（默认跳过）。
//
// 用法：
//   ZHANYAN_FONTS=/path/to/fonts flutter test test/screenshots_test.dart --update-goldens
// fonts 目录需包含 NotoSansSC.ttf 与 NotoColorEmoji.ttf；截图输出到 docs/screenshots/。
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/app.dart';
import 'package:zhanyan/core/providers.dart';
import 'package:zhanyan/core/repositories/content_repository.dart';
import 'package:zhanyan/core/router/app_router.dart';
import 'package:zhanyan/core/services/srs_engine.dart';
import 'package:zhanyan/core/storage/local_store.dart';
import 'package:zhanyan/core/theme/app_theme.dart';
import 'package:zhanyan/core/utils/date_utils.dart';

final _fontDir = Platform.environment['ZHANYAN_FONTS'];

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

void main() {
  late LocalStore store;
  late ContentRepository content;

  setUpAll(() async {
    if (_fontDir == null) return;
    for (final ch in ['flutter_tts', 'com.ryanheise.just_audio.methods', 'plugin.csdcorp.com/speech_to_text']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (call) async => null);
    }
    final flutterRoot = Platform.environment['FLUTTER_ROOT']!;
    final roboto = '$flutterRoot/bin/cache/artifacts/material_fonts';
    await _loadFont('Roboto', [for (final w in ['Regular', 'Medium', 'Bold', 'Black']) '$roboto/Roboto-$w.ttf']);
    await _loadFont('NotoSansSC', ['$_fontDir/NotoSansSC.ttf']);
    await _loadFont('NotoSans', ['$_fontDir/NotoSans.ttf']);
    await _loadFont('NotoColorEmoji', ['$_fontDir/NotoColorEmoji.ttf']);
    await _loadFont('MaterialIcons', ['$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    AppTheme.fontFallback = ['NotoSans', 'NotoSansSC', 'NotoColorEmoji'];
    AppTheme.fontFamily = 'Roboto';
    final dir = await Directory.systemTemp.createTemp('zhanyan_shot');
    store = await LocalStore.openAt(dir.path);
    content = await ContentRepository.load();
  });

  Future<ProviderContainer> boot(WidgetTester tester, Size logical) async {
    tester.view.physicalSize = logical * 2;
    tester.view.devicePixelRatio = 2;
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

  /// 造一些学习数据，让首页 / 统计页更真实。
  void seed(ProviderContainer c) {
    final progress = c.read(progressProvider.notifier);
    final words = c.read(contentRepositoryProvider).builtinBooks.expand((b) => b.words).take(60).toList();
    for (var i = 0; i < words.length; i++) {
      progress.learnNew(words[i].id, RecallResult.good);
      for (var k = 0; k < i % 6; k++) {
        progress.review(words[i].id, RecallResult.good);
      }
    }
    final box = store.records;
    final today = DateTime.now();
    for (var d = 1; d <= 12; d++) {
      if (d == 5) continue;
      final day = today.subtract(Duration(days: d));
      box.put(dateKey(day), {
        'date': dateKey(day),
        'newLearned': 8 + d % 5,
        'reviewed': 10 + (d * 3) % 9,
        'correct': 30,
        'wrong': 4,
        'seconds': 900,
        'speaking': 3,
        'articlesRead': d < 4 ? ['g$d'] : <String>[],
      });
    }
    c.invalidate(recordsProvider);
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    await expectLater(find.byType(ZhanyanApp), matchesGoldenFile('../docs/screenshots/$name.png'));
  }

  testWidgets('phone screenshots', (tester) async {
    final c = await boot(tester, const Size(390, 844));
    seed(c);
    await tester.pumpAndSettle();
    await shot(tester, 'home');

    appRouter.go('/learn');
    await tester.pumpAndSettle();
    await shot(tester, 'learn_image_first');
    await tester.tap(find.text('揭晓单词'));
    await shot(tester, 'learn_revealed');
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('认识'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('揭晓单词'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('开始检验'));
    await shot(tester, 'learn_quiz');

    for (final r in ['stats', 'article/g4', 'phonics', 'reading', 'books']) {
      appRouter.go('/$r');
      await shot(tester, r.replaceAll('/', '_'));
    }
    appRouter.go('/word/umbrella');
    await shot(tester, 'word_detail');
    appRouter.go('/');
    await tester.pumpAndSettle();
  }, skip: _fontDir == null);

  testWidgets('tablet screenshots', (tester) async {
    await boot(tester, const Size(1194, 834));
    await shot(tester, 'tablet_home');
    appRouter.go('/learn');
    await tester.pumpAndSettle();
    await tester.tap(find.text('揭晓单词'));
    await shot(tester, 'tablet_learn');
    appRouter.go('/stats');
    await shot(tester, 'tablet_stats');
    appRouter.go('/');
    await tester.pumpAndSettle();
  }, skip: _fontDir == null);
}
