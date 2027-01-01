/// 发音服务：真人发音（在线）+ TTS（离线兜底），英音 / 美音双发音。
///
/// - 单词：有网时播放有道词典真人发音（type=1 英音 / type=2 美音），
///   加载失败或离线时自动回退系统 TTS，保证「完全离线可用」；
/// - 播放器池：每个「单词 + 口音」一个预加载好的播放器（LRU，最多 [_poolSize] 个），
///   打开单词卡时调用 [preloadWord] 预取，点击即播；切换单词时只暂停上一个，不必重新加载，
///   因此连续点不同单词也很顺滑；
/// - [state]：当前正在加载 / 播放的单词与口音，供发音按钮显示加载圈和播放动效；
/// - 句子 / 段落：有网时用百度翻译在线朗读（英音 / 美音，支持语速），失败或离线时回退系统 TTS
///   （很多国产手机没有英文 TTS 引擎，只靠 TTS 会「点了没声音」）；[speakSequence] 用于「边读边听」。
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';

import '../models/accent.dart';

/// 发音按钮的状态。
enum SpeakPhase { idle, loading, playing }

/// 当前发音状态：哪个单词、哪种口音、处于什么阶段。
@immutable
class SpeakState {
  const SpeakState(this.text, this.accent, this.phase);
  const SpeakState.idle() : text = '', accent = null, phase = SpeakPhase.idle;
  final String text;
  final Accent? accent;
  final SpeakPhase phase;

  /// 该按钮（文本 + 口音）是否处于 [p] 阶段；[accent] 为 null 表示不区分口音。
  bool isFor(String t, Accent? a, SpeakPhase p) =>
      phase == p && text == t.toLowerCase() && (a == null || accent == null || accent == a);
}

/// 本机离线句子合成（例如 sherpa-onnx VITS 音色）。合成成功返回 WAV 文件路径。
abstract class OfflineSentenceVoice {
  /// 已下载且用户开启了离线朗读。
  bool get active;

  /// [rate] 与系统 TTS 语速同一刻度（0.5 ≈ 正常语速）。
  Future<String?> synthesize(String text, double rate);
}

class AudioService {
  AudioService();

  /// 离线朗读音色；开启后句子 / 段落朗读优先用它（无需联网），失败再走在线与系统 TTS。
  OfflineSentenceVoice? offlineVoice;

  /// 单词发音离线包：返回本机 mp3 路径（没有该词 / 未下载返回 null）。
  Future<String?> Function(String word, Accent accent)? offlineWordFile;

  /// 网络检测；判定离线时直接用离线包，不再等在线发音超时。
  Future<bool> Function()? isOnline;

  AudioPlayer? _packPlayer;

  static const _poolSize = 6;

  final FlutterTts _tts = FlutterTts();
  bool _ttsReady = false;
  bool _stopRequested = false;

  /// key = "word|uk"，value = 已（或正在）加载的播放器。
  final LinkedHashMap<String, _PooledPlayer> _pool = LinkedHashMap();

  /// 每次发起播放自增，用于丢弃过期的异步结果（快速连点时只播放最后一个）。
  int _ticket = 0;

  /// 当前发音状态（发音按钮监听它显示加载 / 播放动效）。
  final ValueNotifier<SpeakState> state = ValueNotifier(const SpeakState.idle());

  /// 是否尝试在线真人发音（设置项可关闭，节省流量）。
  bool preferOnlineVoice = true;

  static String voiceUrl(String word, Accent accent) =>
      'https://dict.youdao.com/dictvoice?audio=${Uri.encodeComponent(word.trim())}&type=${accent == Accent.us ? 2 : 1}';

  /// 句子在线朗读地址（百度翻译 TTS：lan=uk 英音 / en 美音，spd 1~9）。
  /// 注意：该接口拒绝带外站 Referer 的请求，Web 版在 index.html 设置了 no-referrer。
  static String sentenceUrl(String text, Accent accent, double rate) {
    final spd = (rate * 9).round().clamp(2, 7);
    return 'https://fanyi.baidu.com/gettts?lan=${accent == Accent.us ? 'en' : 'uk'}'
        '&text=${Uri.encodeComponent(text.trim())}&spd=$spd&source=web';
  }

  AudioPlayer? _sentencePlayer;

  /// 用离线音色朗读：按句切块，播放当前块时提前合成下一块。全部播完返回 true；
  /// 第一块就合成失败返回 false（交给在线 / 系统 TTS）。
  Future<bool> _playOffline(String text, double rate, int ticket) async {
    final v = offlineVoice;
    if (v == null || !v.active || text.trim().isEmpty) return false;
    final chunks = splitForOnlineVoice(text);
    final p = _sentencePlayer ??= AudioPlayer();
    Future<String?> next = v.synthesize(chunks.first, rate);
    for (var i = 0; i < chunks.length; i++) {
      final path = await next;
      if (ticket != _ticket || _stopRequested) return true;
      if (path == null) return i > 0;
      if (i + 1 < chunks.length) next = v.synthesize(chunks[i + 1], rate);
      try {
        await p.setFilePath(path);
        if (ticket != _ticket || _stopRequested) return true;
        await p.play();
      } catch (e) {
        debugPrint('offline voice playback failed: $e');
        return i > 0;
      }
    }
    return true;
  }

  /// 在线朗读一段文本，播放完返回 true；加载失败（离线 / 超时）返回 false。
  /// 长段落按句子切成不超过 [maxOnlineChunk] 字符的几段依次播放（接口不接受太长的文本）。
  Future<bool> _playOnline(String text, Accent accent, double rate, int ticket) async {
    if (!preferOnlineVoice || text.trim().isEmpty) return false;
    final p = _sentencePlayer ??= AudioPlayer();
    var first = true;
    for (final chunk in splitForOnlineVoice(text)) {
      if (ticket != _ticket || _stopRequested) return true;
      try {
        final d = await p.setUrl(sentenceUrl(chunk, accent, rate)).timeout(const Duration(seconds: 6));
        if (ticket != _ticket) return true; // 已被新的点击取代，不再回退 TTS
        if (d != null && d == Duration.zero) return !first;
        await p.play();
      } catch (e) {
        debugPrint('online sentence voice failed: $e');
        if (first) return false; // 第一段就失败：回退 TTS
        return true;
      }
      first = false;
    }
    return true;
  }

  static const maxOnlineChunk = 300;

  /// 按句子把长文本切块（每块 ≤ [maxOnlineChunk] 字符；单句过长时按逗号 / 空格再切）。
  @visibleForTesting
  static List<String> splitForOnlineVoice(String text) {
    final sentences = RegExp(r'[^.!?;:]+[.!?;:]+["\u201d\u2019)]*\s*|[^.!?;:]+$')
        .allMatches(text.trim())
        .map((m) => m.group(0)!.trim())
        .where((e) => e.isNotEmpty);
    final out = <String>[];
    var buf = '';
    void push(String piece) {
      if (buf.isEmpty) {
        buf = piece;
      } else if (buf.length + 1 + piece.length <= maxOnlineChunk) {
        buf = '$buf $piece';
      } else {
        out.add(buf);
        buf = piece;
      }
    }

    for (var sent in sentences) {
      while (sent.length > maxOnlineChunk) {
        var cut = sent.lastIndexOf(',', maxOnlineChunk);
        if (cut < maxOnlineChunk ~/ 3) cut = sent.lastIndexOf(' ', maxOnlineChunk);
        if (cut <= 0) cut = maxOnlineChunk;
        push(sent.substring(0, cut + 1).trim());
        sent = sent.substring(cut + 1).trim();
      }
      if (sent.isNotEmpty) push(sent);
    }
    if (buf.isNotEmpty) out.add(buf);
    return out;
  }

  String _key(String word, Accent accent) => '${word.trim().toLowerCase()}|${accent.name}';

  /// 取出（或创建并开始加载）播放器，并更新 LRU 顺序。
  _PooledPlayer _obtain(String word, Accent accent) {
    final key = _key(word, accent);
    var p = _pool.remove(key);
    if (p == null) {
      p = _PooledPlayer(voiceUrl(word, accent));
      while (_pool.length >= _poolSize) {
        final oldest = _pool.keys.first;
        _pool.remove(oldest)?.dispose();
      }
    }
    _pool[key] = p;
    return p;
  }

  /// 预加载单词的英音 + 美音（打开单词卡 / 下一张卡片时调用），点击时即可秒播。
  void preloadWord(String word, {List<Accent> accents = Accent.values}) {
    if (!preferOnlineVoice || word.trim().isEmpty) return;
    for (final a in accents) {
      _obtain(word, a).load();
    }
  }

  /// 播放单词发音（[accent] 为英音或美音）。
  Future<void> speakWord(String word, Accent accent, {double rate = 0.45}) async {
    final ticket = ++_ticket;
    final text = word.trim().toLowerCase();
    await _pauseAll();
    _stopRequested = false;
    final online = preferOnlineVoice && (isOnline == null || await isOnline!().catchError((_) => true));
    if (ticket != _ticket) return;
    if (online) {
      final p = _obtain(word, accent);
      if (!p.isReady) state.value = SpeakState(text, accent, SpeakPhase.loading);
      final ok = await p.load().timeout(const Duration(seconds: 4), onTimeout: () => false);
      if (ticket != _ticket) return; // 已被更新的点击取代
      if (ok) {
        state.value = SpeakState(text, accent, SpeakPhase.playing);
        try {
          await p.player.seek(Duration.zero);
          await p.player.play(); // just_audio 的 play() 在播放结束时返回
        } catch (_) {}
        if (ticket == _ticket) state.value = const SpeakState.idle();
        return;
      }
      // 加载失败（离线 / 超时）：丢弃这个播放器，回退离线包 / TTS
      _pool.remove(_key(word, accent))?.dispose();
    }
    if (ticket != _ticket) return;
    if (await _playPack(word, accent, ticket)) return;
    if (ticket != _ticket) return;
    state.value = SpeakState(text, accent, SpeakPhase.playing);
    await speakText(word, accent, rate: rate, track: false);
    if (ticket == _ticket) state.value = const SpeakState.idle();
  }

  /// 用单词发音离线包播放；成功（或已被新点击取代）返回 true。
  Future<bool> _playPack(String word, Accent accent, int ticket) async {
    final lookup = offlineWordFile;
    if (lookup == null) return false;
    String? path;
    try {
      path = await lookup(word, accent);
    } catch (e) {
      debugPrint('word pack lookup failed: $e');
    }
    if (ticket != _ticket) return true;
    if (path == null) return false;
    final p = _packPlayer ??= AudioPlayer();
    try {
      await p.setFilePath(path);
      if (ticket != _ticket) return true;
      state.value = SpeakState(word.trim().toLowerCase(), accent, SpeakPhase.playing);
      await p.play();
    } catch (e) {
      debugPrint('word pack playback failed: $e');
      return false;
    }
    if (ticket == _ticket) state.value = const SpeakState.idle();
    return true;
  }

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

  /// 使用 TTS 朗读任意文本，完成后返回。
  Future<void> speakText(String text, Accent accent, {double rate = 0.45, bool track = true}) async {
    if (track) {
      final ticket = ++_ticket;
      await _pauseAll();
      _stopRequested = false;
      if (await _playOffline(text, rate, ticket)) return;
      if (ticket != _ticket) return;
      if (await _playOnline(text, accent, rate, ticket)) return;
      if (ticket != _ticket) return;
    }
    await _ensureTts(accent, rate);
    try {
      await _tts.speak(text);
    } catch (e) {
      debugPrint('TTS speak failed: $e');
    }
  }

  /// 用系统 TTS 朗读中文（拍照识别的中文段落）。
  Future<void> speakChinese(String text, {double rate = 0.5}) async {
    ++_ticket;
    await _pauseAll();
    _stopRequested = false;
    try {
      if (!_ttsReady) {
        await _tts.awaitSpeakCompletion(true);
        _ttsReady = true;
      }
      await _tts.setLanguage('zh-CN');
      await _tts.setSpeechRate(rate);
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
    final ticket = _ticket;
    await _ensureTts(accent, rate);
    for (var i = startIndex; i < texts.length; i++) {
      if (_stopRequested) break;
      onIndex(i);
      if (await _playOffline(texts[i], rate, ticket)) continue;
      if (_stopRequested) break;
      if (await _playOnline(texts[i], accent, rate, ticket)) continue;
      if (_stopRequested) break;
      try {
        await _tts.speak(texts[i]);
      } catch (_) {
        break;
      }
    }
    onIndex(-1);
  }

  /// 暂停所有播放器（保留已加载的音频，再次点击无需重新下载）。
  Future<void> _pauseAll() async {
    for (final p in _pool.values) {
      if (p.player.playing) {
        try {
          await p.player.pause();
        } catch (_) {}
      }
    }
    final pp = _packPlayer;
    if (pp != null && pp.playing) {
      try {
        await pp.stop();
      } catch (_) {}
    }
    final sp = _sentencePlayer;
    if (sp != null && sp.playing) {
      try {
        await sp.stop();
      } catch (_) {}
    }
    try {
      await _tts.stop();
    } catch (_) {}
  }

  Future<void> stop() async {
    _stopRequested = true;
    _ticket++;
    await _pauseAll();
    state.value = const SpeakState.idle();
  }

  Future<void> dispose() async {
    await stop();
    for (final p in _pool.values) {
      p.dispose();
    }
    _pool.clear();
    await _sentencePlayer?.dispose();
    _sentencePlayer = null;
    await _packPlayer?.dispose();
    _packPlayer = null;
  }
}

/// 池中的一个播放器：懒加载、只加载一次。
class _PooledPlayer {
  _PooledPlayer(this.url);
  final String url;
  final AudioPlayer player = AudioPlayer();
  Future<bool>? _loading;
  bool isReady = false;

  Future<bool> load() => _loading ??= () async {
        try {
          await player.setUrl(url);
          isReady = true;
          return true;
        } catch (_) {
          _loading = null; // 允许下次重试
          return false;
        }
      }();

  void dispose() {
    player.dispose();
  }
}
