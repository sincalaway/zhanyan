/// 口语测评服务（影子跟读）。
///
/// 架构分两层，方便将来替换为真实的发音评测引擎：
///
/// 1. [SpeechCaptureService]：采集用户语音并转写为文本。
///    当前使用系统语音识别（speech_to_text）；设备不支持或无权限时返回 null，
///    此时进入「模拟评分」模式，依然可以无限次练习。
///
/// 2. [PronunciationAssessor]：根据参考文本 + 识别文本 + 录音时长给出评分。
///    - [LocalPronunciationAssessor]：本地算法（默认）。有识别文本时按「词级对齐 +
///      字符相似度」打分；无识别文本时根据时长与文本长度给出模拟分。
///    - 预留接口：可实现一个 `CloudPronunciationAssessor` 对接讯飞 ISE、
///      微软 Azure Pronunciation Assessment、腾讯 SOE 等，返回音素级得分。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'phonics_service.dart';

/// 单个评分单元（句子跟读为单词，单词跟读为音节）。
class ScoredToken {
  const ScoredToken(this.text, this.score);
  final String text;

  /// 0~100
  final int score;

  bool get isWeak => score < 70;
  bool get isFair => score >= 70 && score < 85;
}

class AssessmentResult {
  const AssessmentResult({
    required this.overall,
    required this.accuracy,
    required this.fluency,
    required this.completeness,
    required this.tokens,
    this.recognizedText,
    this.simulated = false,
  });

  final int overall;
  final int accuracy;
  final int fluency;
  final int completeness;
  final List<ScoredToken> tokens;
  final String? recognizedText;

  /// 是否为模拟评分（设备无语音识别能力时）。
  final bool simulated;

  String get comment {
    if (overall >= 90) return '太棒了！发音地道 🎉';
    if (overall >= 80) return '很好！个别地方再打磨一下';
    if (overall >= 65) return '不错，注意标红的部分';
    return '多听几遍原音，再试一次 💪';
  }
}

/// 发音评测接口 —— 替换为云端引擎时实现此接口即可。
abstract class PronunciationAssessor {
  Future<AssessmentResult> assess({
    required String reference,
    String? recognized,
    required Duration duration,
  });
}

class LocalPronunciationAssessor implements PronunciationAssessor {
  LocalPronunciationAssessor({PhonicsService phonics = const PhonicsService(), Random? random})
      : _phonics = phonics,
        _random = random ?? Random();

  final PhonicsService _phonics;
  final Random _random;

  static List<String> _tokenize(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z'\s-]"), ' ')
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  @override
  Future<AssessmentResult> assess({
    required String reference,
    String? recognized,
    required Duration duration,
  }) async {
    final refWords = reference.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final isSingleWord = refWords.length == 1;
    final hasRecognition = recognized != null && recognized.trim().isNotEmpty;

    List<ScoredToken> tokens;
    if (isSingleWord) {
      tokens = _scoreSyllables(refWords.first, hasRecognition ? recognized : null);
    } else {
      tokens = _scoreWords(refWords, hasRecognition ? recognized : null);
    }

    final accuracy = tokens.isEmpty
        ? 0
        : (tokens.map((t) => t.score).reduce((a, b) => a + b) / tokens.length).round();
    final completeness = tokens.isEmpty
        ? 0
        : (tokens.where((t) => t.score >= 60).length * 100 / tokens.length).round();

    // 流利度：根据实际时长与期望时长（约 0.45 秒/词，单词至少 0.6 秒）的偏差估算。
    final expectedMs = max(600, refWords.length * 450);
    final ratio = duration.inMilliseconds / expectedMs;
    final fluency = ratio <= 0.25
        ? 40
        : (100 - ((ratio - 1).abs() * 35)).clamp(55, 98).round();

    final overall = (accuracy * 0.6 + fluency * 0.2 + completeness * 0.2).round().clamp(0, 100);
    return AssessmentResult(
      overall: overall,
      accuracy: accuracy,
      fluency: fluency,
      completeness: completeness,
      tokens: tokens,
      recognizedText: recognized,
      simulated: !hasRecognition,
    );
  }

  /// 句子：用最长公共子序列把参考词与识别词对齐，对上的词按字符相似度高分，没对上的低分。
  List<ScoredToken> _scoreWords(List<String> refDisplay, String? recognized) {
    final ref = refDisplay.map((w) => _tokenize(w).join()).toList();
    if (recognized == null) {
      // 模拟：大部分词得高分，随机 0~2 个词偏弱，帮助用户感知「高亮薄弱处」。
      final weakCount = _random.nextInt(min(3, refDisplay.length) + 1);
      final weak = <int>{};
      while (weak.length < weakCount) {
        weak.add(_random.nextInt(refDisplay.length));
      }
      return [
        for (var i = 0; i < refDisplay.length; i++)
          ScoredToken(refDisplay[i],
              weak.contains(i) ? 50 + _random.nextInt(20) : 80 + _random.nextInt(20)),
      ];
    }
    final hyp = _tokenize(recognized);
    final matched = _lcsMatch(ref, hyp);
    return [
      for (var i = 0; i < refDisplay.length; i++)
        ScoredToken(
          refDisplay[i],
          matched.containsKey(i)
              ? (85 + _random.nextInt(15))
              : _bestPartial(ref[i], hyp),
        ),
    ];
  }

  /// 单词：按音节评分。识别结果与目标词逐音节比较字符相似度。
  List<ScoredToken> _scoreSyllables(String word, String? recognized) {
    final syl = _phonics.syllables(word);
    if (recognized == null) {
      final weak = syl.length > 1 && _random.nextBool() ? _random.nextInt(syl.length) : -1;
      return [
        for (var i = 0; i < syl.length; i++)
          ScoredToken(syl[i], i == weak ? 55 + _random.nextInt(15) : 82 + _random.nextInt(18)),
      ];
    }
    final hyp = _tokenize(recognized);
    final target = word.toLowerCase();
    final best = hyp.isEmpty
        ? ''
        : hyp.reduce((a, b) => _similarity(a, target) >= _similarity(b, target) ? a : b);
    if (best == target) {
      return [for (final s in syl) ScoredToken(s, 88 + _random.nextInt(12))];
    }
    // 逐音节检查：音节文本出现在识别结果中则较高分
    return [
      for (final s in syl)
        ScoredToken(s, best.contains(s) ? 78 + _random.nextInt(12) : 45 + _random.nextInt(20)),
    ];
  }

  int _bestPartial(String ref, List<String> hyp) {
    if (hyp.isEmpty) return 35;
    final sim = hyp.map((h) => _similarity(ref, h)).reduce(max);
    return (30 + sim * 55).round().clamp(30, 84);
  }

  /// 返回 ref 下标 -> hyp 下标 的对齐结果。
  Map<int, int> _lcsMatch(List<String> a, List<String> b) {
    final n = a.length, m = b.length;
    final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
    final res = <int, int>{};
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        res[i] = j;
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return res;
  }

  /// 基于编辑距离的相似度 0~1。
  double _similarity(String a, String b) {
    if (a.isEmpty && b.isEmpty) return 1;
    final d = _levenshtein(a, b);
    return 1 - d / max(a.length, b.length);
  }

  int _levenshtein(String a, String b) {
    final prev = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      var diag = prev[0];
      prev[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final tmp = prev[j];
        prev[j] = min(min(prev[j] + 1, prev[j - 1] + 1), diag + (a[i - 1] == b[j - 1] ? 0 : 1));
        diag = tmp;
      }
    }
    return prev[b.length];
  }
}

/// 语音采集：封装 speech_to_text。
class SpeechCaptureService {
  final SpeechToText _stt = SpeechToText();
  bool? _available;
  String _lastWords = '';
  Completer<String?>? _completer;

  /// 设备是否支持语音识别（首次调用时初始化并申请权限）。
  Future<bool> ensureAvailable() async {
    if (_available != null) return _available!;
    try {
      _available = await _stt.initialize(
        onError: (e) => _finish(),
        onStatus: (s) {
          if (s == 'done' || s == 'notListening') _finish();
        },
      );
    } catch (e) {
      debugPrint('speech init failed: $e');
      _available = false;
    }
    return _available!;
  }

  /// 开始监听；返回的 Future 在识别结束（或 [stop]）时完成，结果为识别文本。
  /// 不支持识别时立即返回 null（调用方进入模拟模式，自行计时）。
  Future<String?> listen({String localeId = 'en_US'}) async {
    if (!await ensureAvailable()) return null;
    _lastWords = '';
    _completer = Completer<String?>();
    try {
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
        ),
        onResult: (r) {
          _lastWords = r.recognizedWords;
          if (r.finalResult) _finish();
        },
      );
    } catch (e) {
      debugPrint('speech listen failed: $e');
      _finish();
    }
    return _completer!.future;
  }

  void _finish() {
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete(_lastWords);
  }

  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {}
    // 给识别引擎一点时间回传最终结果
    Future.delayed(const Duration(milliseconds: 600), _finish);
  }
}
