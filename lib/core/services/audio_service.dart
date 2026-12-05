/// 发音服务：真人发音（在线）+ TTS（离线兜底）。
///
/// - 单词：有网时优先播放有道词典的真人发音（type=1 英音 / type=2 美音），
///   3 秒内加载失败或离线时自动回退到系统 TTS，保证「完全离线可用」；
/// - 句子 / 段落：使用系统 TTS（en-US / en-GB），支持语速调节；
/// - [speakSequence]：顺序朗读多段文本并回调当前段落，用于阅读页「边读边听」。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../models/accent.dart';

class AudioService {
  AudioService();

  final FlutterTts _tts = FlutterTts();
  AudioPlayer? _player;
  bool _ttsReady = false;
  bool _stopRequested = false;

  /// 是否尝试在线真人发音（设置项可关闭，节省流量）。
  bool preferOnlineVoice = true;

  Future<void> _ensureTts(Accent accent, double rate) async {
    try {
      if (!_ttsReady) {
        await _tts.awaitSpeakCompletion(true);
        _ttsReady = true;
      }
      await _tts.setLanguage(accent.locale);
      await _tts.setSpeechRate(rate);
      await _tts.setPitch(1.0);
    } catch (e) {
      debugPrint('TTS init failed: $e');
    }
  }

  /// 播放单词发音。
  Future<void> speakWord(String word, Accent accent, {double rate = 0.45}) async {
    await stop();
    _stopRequested = false;
    if (preferOnlineVoice) {
      try {
        final player = _player ??= AudioPlayer();
        final type = accent == Accent.us ? 2 : 1;
        final url = 'https://dict.youdao.com/dictvoice?audio=${Uri.encodeComponent(word)}&type=$type';
        await player.setUrl(url).timeout(const Duration(seconds: 3));
        await player.play();
        return;
      } catch (_) {
        // 离线或超时：回退到 TTS
      }
    }
    await speakText(word, accent, rate: rate);
  }

  /// 使用 TTS 朗读任意文本，完成后返回。
  Future<void> speakText(String text, Accent accent, {double rate = 0.45}) async {
    await _ensureTts(accent, rate);
    try {
      await _tts.speak(text);
    } catch (e) {
      debugPrint('TTS speak failed: $e');
    }
  }

  /// 顺序朗读多段文本，[onIndex] 回调正在朗读的段落下标（结束时回调 -1）。
  Future<void> speakSequence(
    List<String> texts,
    Accent accent, {
    double rate = 0.45,
    int startIndex = 0,
    required void Function(int index) onIndex,
  }) async {
    await stop();
    _stopRequested = false;
    await _ensureTts(accent, rate);
    for (var i = startIndex; i < texts.length; i++) {
      if (_stopRequested) break;
      onIndex(i);
      try {
        await _tts.speak(texts[i]);
      } catch (_) {
        break;
      }
    }
    onIndex(-1);
  }

  Future<void> stop() async {
    _stopRequested = true;
    try {
      await _player?.stop();
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _player?.dispose();
  }
}
