import 'features/word_audio/word_audio_providers.dart';
import 'features/speech_evaluation/speech_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/sync/sync_controller.dart';

class ZhanyanApp extends ConsumerWidget {
  const ZhanyanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    // 让同步控制器常驻（自动同步的监听在它里面），状态变化不重建整个 App
    ref.listen(syncControllerProvider, (_, __) {});
    // 离线朗读音色常驻（已下载时句子朗读不再依赖网络）
    ref.listen(offlineVoiceProvider, (_, __) {});
    // 单词发音离线包（断网时单词发音不再只靠系统 TTS）
    ref.listen(wordAudioPacksProvider, (_, __) {});
    return MaterialApp.router(
      title: '斩言',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: appRouter,
    );
  }
}
