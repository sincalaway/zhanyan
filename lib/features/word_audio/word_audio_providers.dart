/// 单词发音离线包的 Provider：创建美音 / 英音两个包，并挂到 AudioService 上。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/models/accent.dart';
import '../../core/providers.dart';
import '../../core/services/word_audio_pack.dart';
import '../speech_evaluation/speech_providers.dart';

/// Web 端不提供（浏览器无法存放上百 MB 的离线包）。
bool get wordAudioPackSupported => !kIsWeb;

final wordAudioPacksProvider = Provider<Map<Accent, WordAudioPack>>((ref) {
  if (!wordAudioPackSupported) return const {};
  final packs = {
    for (final e in kWordAudioPacks.entries) e.key: WordAudioPack(e.value, baseDir: getApplicationSupportDirectory),
  };
  for (final p in packs.values) {
    p.checkInstalled().catchError((_) => false);
  }
  final audio = ref.read(audioServiceProvider);
  final conn = ref.read(connectivityProvider);
  audio.isOnline = conn.isOnline;
  // 选中的口音没有下载时，用另一个口音的离线包（总比机器 TTS 好）
  audio.offlineWordFile = (word, accent) async {
    for (final a in [accent, ...Accent.values.where((x) => x != accent)]) {
      final path = await packs[a]?.fileFor(word);
      if (path != null) return path;
    }
    return null;
  };
  ref.onDispose(() {
    audio.offlineWordFile = null;
    audio.isOnline = null;
    for (final p in packs.values) {
      p.dispose();
    }
  });
  return packs;
});
