/// 文本对齐评分算法（纯函数、结果确定，便于单元测试）。
///
/// 输入：参考文本 + 语音识别文本 + 录音时长；输出：总分与准确度 / 流利度 / 完整度，
/// 以及逐词（句子）或逐音节（单词）的得分，用于红黄绿高亮。
///
/// 算法要点：
/// - **词级对齐**：对参考词序列与识别词序列做加权编辑距离对齐（替换代价 = 1 - 字符相似度），
///   能正确处理漏读、多读、读错；
/// - **同音容错**：识别引擎常把 there 写成 their、four 写成 for，用简化的读音键（类 Metaphone）
///   判定同音，给接近满分；
/// - **关键词加权**：the / a / to 等虚词权重 0.5，实词权重 1.0，漏读实词扣分更多；
/// - **流利度**：按语速（词 / 秒）与多读、重复的数量估算；
/// - **单词跟读**：按音节拆分，字符级对齐后计算每个音节被读出的比例。
library;

import 'dart:math';

import '../../../core/services/phonics_service.dart';
import 'speech_evaluation_models.dart';

class TextScorer {
  const TextScorer({this.phonics = const PhonicsService()});

  final PhonicsService phonics;

  static const _functionWords = {
    'a', 'an', 'the', 'to', 'of', 'in', 'on', 'at', 'for', 'and', 'or', 'but', 'is', 'am', 'are',
    'was', 'were', 'be', 'it', 'its', 'as', 'by', 'with', 'from', 'that', 'this', 'do', 'does',
    'i', 'you', 'he', 'she', 'we', 'they', 'my', 'your', 'his', 'her', 'our', 'their', 'so', 'if',
  };

  static const _numbers = {
    '0': 'zero', '1': 'one', '2': 'two', '3': 'three', '4': 'four', '5': 'five', '6': 'six',
    '7': 'seven', '8': 'eight', '9': 'nine', '10': 'ten', '11': 'eleven', '12': 'twelve',
    '13': 'thirteen', '14': 'fourteen', '15': 'fifteen', '16': 'sixteen', '17': 'seventeen',
    '18': 'eighteen', '19': 'nineteen', '20': 'twenty', '30': 'thirty', '40': 'forty',
    '50': 'fifty', '60': 'sixty', '70': 'seventy', '80': 'eighty', '90': 'ninety', '100': 'hundred',
  };

  /// 填充词：识别结果中出现时只影响流利度。
  static const _fillers = {'um', 'uh', 'er', 'ah', 'hmm', 'mm', 'erm'};

  /// 规范化：小写、去标点与撇号、数字转单词。
  static String normalizeWord(String w) {
    final s = w.toLowerCase().replaceAll(RegExp(r"[’'`]"), '').replaceAll(RegExp(r'[^a-z0-9-]'), '');
    final noHyphen = s.replaceAll('-', '');
    return _numbers[noHyphen] ?? noHyphen;
  }

  static List<String> tokenize(String s) => s
      .split(RegExp(r'[\s—–]+'))
      .map(normalizeWord)
      .where((t) => t.isNotEmpty)
      .toList();

  /// 简化读音键：相同即视为同音（their/there、write/right、for/four）。
  static String soundKey(String w) {
    var s = w.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    if (s.isEmpty) return s;
    s = s
        .replaceAll('tch', 'ch')
        .replaceAll('dge', 'j')
        .replaceAll('ph', 'f')
        .replaceAll('ck', 'k')
        .replaceAll('gh', '')
        .replaceAll(RegExp('^kn'), 'n')
        .replaceAll(RegExp('^wr'), 'r')
        .replaceAll(RegExp('^wh'), 'w')
        .replaceAll(RegExp('c(?=[eiy])'), 's')
        .replaceAll('c', 'k')
        .replaceAll('q', 'k')
        .replaceAll('x', 'ks')
        .replaceAll('z', 's');
    s = s.replaceAll(RegExp(r'(.)\1+'), r'$1');
    // 去掉后面的元音（保留首字母），w/y 视为元音
    final head = s[0];
    final tail = s.substring(1).replaceAll(RegExp('[aeiouwy]'), '');
    return (RegExp('[aeiouwy]').hasMatch(head) ? 'a' : head) + tail;
  }

  /// 编辑距离相似度 0~1。
  static double similarity(String a, String b) {
    if (a == b) return 1;
    if (a.isEmpty || b.isEmpty) return 0;
    return 1 - levenshtein(a, b) / max(a.length, b.length);
  }

  static int levenshtein(String a, String b) {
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

  /// 单个词的匹配得分：完全一致 100，同音 94，其余按字符相似度 30~88。
  static int wordScore(String ref, String heard) {
    if (ref == heard) return 100;
    if (soundKey(ref) == soundKey(heard) && soundKey(ref).isNotEmpty) return 94;
    final s = similarity(ref, heard);
    return (30 + s * 58).round().clamp(30, 88);
  }

  double _weight(String w) => _functionWords.contains(w) ? 0.5 : 1.0;

  SpeechEvaluationResult score({
    required String reference,
    required String recognized,
    required Duration duration,
    required EvaluationMode mode,
    String engine = 'local-text',
  }) {
    final display = reference.trim().split(RegExp(r'\s+')).where((w) => normalizeWord(w).isNotEmpty).toList();
    if (display.length <= 1) {
      return _scoreSingleWord(display.isEmpty ? reference.trim() : display.first, recognized, duration, mode, engine);
    }
    return _scoreSentence(display, recognized, duration, mode, engine);
  }

  // ───────────────────────── 句子 ─────────────────────────

  SpeechEvaluationResult _scoreSentence(
      List<String> display, String recognized, Duration duration, EvaluationMode mode, String engine) {
    final ref = display.map(normalizeWord).toList();
    final allHyp = tokenize(recognized);
    final fillers = allHyp.where(_fillers.contains).length;
    final hyp = allHyp.where((w) => !_fillers.contains(w)).toList();

    final align = _align(ref, hyp);
    final tokens = <TokenScore>[];
    var wSum = 0.0, wSpoken = 0.0, accSum = 0.0, compSum = 0.0;
    for (var i = 0; i < ref.length; i++) {
      final j = align.refToHyp[i];
      final w = _weight(ref[i]);
      wSum += w;
      if (j == null) {
        tokens.add(TokenScore(display[i], 0));
        continue;
      }
      final sc = wordScore(ref[i], hyp[j]);
      tokens.add(TokenScore(display[i], sc, heard: hyp[j]));
      wSpoken += w;
      accSum += sc * w;
      // 读得太不像（< 50 分）也算没完成
      compSum += w * (sc >= 50 ? 1 : 0.5);
    }

    final accuracy = wSpoken == 0 ? 0 : (accSum / wSpoken).round();
    final completeness = wSum == 0 ? 0 : (compSum / wSum * 100).round();
    final fluency = _fluency(
      spokenWords: hyp.length,
      refWords: ref.length,
      duration: duration,
      extras: align.insertions + fillers,
      completeness: completeness,
    );
    return SpeechEvaluationResult(
      overall: _overall(accuracy, fluency, completeness),
      accuracy: accuracy,
      fluency: fluency,
      completeness: completeness,
      tokens: tokens,
      recognizedText: recognized.trim(),
      mode: mode,
      engine: engine,
      duration: duration,
    );
  }

  /// 加权编辑距离对齐。
  _Alignment _align(List<String> ref, List<String> hyp) {
    final n = ref.length, m = hyp.length;
    final cost = List.generate(n + 1, (_) => List<double>.filled(m + 1, 0));
    for (var i = 1; i <= n; i++) {
      cost[i][0] = i.toDouble();
    }
    for (var j = 1; j <= m; j++) {
      cost[0][j] = j.toDouble();
    }
    double sub(int i, int j) {
      final sc = wordScore(ref[i], hyp[j]);
      return sc >= 94 ? 0 : 1.0 - (sc - 30) / 70; // 30 分≈代价 1，88 分≈0.17
    }

    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        cost[i][j] = min(
          cost[i - 1][j - 1] + sub(i - 1, j - 1),
          min(cost[i - 1][j] + 1, cost[i][j - 1] + 1),
        );
      }
    }
    final refToHyp = <int, int>{};
    var insertions = 0;
    var i = n, j = m;
    while (i > 0 || j > 0) {
      if (i > 0 && j > 0 && (cost[i][j] - (cost[i - 1][j - 1] + sub(i - 1, j - 1))).abs() < 1e-9) {
        // 替换代价接近 1 时视为「漏读 + 多读」，不强行配对
        if (sub(i - 1, j - 1) < 0.95) refToHyp[i - 1] = j - 1;
        i--;
        j--;
      } else if (i > 0 && (cost[i][j] - (cost[i - 1][j] + 1)).abs() < 1e-9) {
        i--;
      } else {
        insertions++;
        j--;
      }
    }
    return _Alignment(refToHyp, insertions);
  }

  int _fluency({
    required int spokenWords,
    required int refWords,
    required Duration duration,
    required int extras,
    required int completeness,
  }) {
    if (spokenWords == 0) return 0;
    var score = 95.0;
    final secs = duration.inMilliseconds / 1000;
    if (secs > 0) {
      // 识别时长包含开头的反应时间，约 0.8 秒
      final wps = spokenWords / max(0.5, secs - 0.8);
      if (wps < 1.2) score -= (1.2 - wps) * 40; // 太慢 / 停顿多
      if (wps > 4.0) score -= (wps - 4.0) * 15; // 过快、吞音
    }
    score -= min(25, extras * 6); // 重复、多读、填充词
    if (completeness < 60) score -= (60 - completeness) * 0.5;
    return score.round().clamp(20, 100);
  }

  int _overall(int accuracy, int fluency, int completeness) {
    final raw = accuracy * 0.5 + completeness * 0.3 + fluency * 0.2;
    // 完整度很低时总分不应虚高
    final cap = completeness < 50 ? 40 + completeness : 100;
    return min(raw, cap.toDouble()).round().clamp(0, 100);
  }

  // ───────────────────────── 单词 ─────────────────────────

  SpeechEvaluationResult _scoreSingleWord(
      String word, String recognized, Duration duration, EvaluationMode mode, String engine) {
    final target = normalizeWord(word);
    final syl = phonics.syllables(word.replaceAll(RegExp(r'[^A-Za-z-]'), ''));
    final hyp = tokenize(recognized).where((w) => !_fillers.contains(w)).toList();
    // 候选：每个识别词，以及整体拼接（识别引擎可能把 forget 拆成 for get）
    final candidates = {...hyp, if (hyp.length > 1) hyp.join()};
    var best = '';
    var bestScore = 0;
    for (final c in candidates) {
      final s = wordScore(target, c);
      if (s > bestScore) {
        bestScore = s;
        best = c;
      }
    }

    List<TokenScore> tokens;
    if (best.isEmpty) {
      tokens = [for (final s in syl) TokenScore(s, 0)];
    } else if (bestScore >= 94) {
      tokens = [for (final s in syl) TokenScore(s, bestScore, heard: best)];
    } else {
      final covered = _charCoverage(target, best);
      tokens = [];
      var offset = 0;
      for (final s in syl) {
        final len = normalizeWord(s).length;
        final end = min(offset + len, covered.length);
        final hit = end > offset ? covered.sublist(offset, end).where((c) => c).length / (end - offset) : 0.0;
        tokens.add(TokenScore(s, (35 + hit * 55).round().clamp(35, 90), heard: best));
        offset += len;
      }
    }

    final accuracy = best.isEmpty
        ? 0
        : (tokens.map((t) => t.score).reduce((a, b) => a + b) / max(1, tokens.length)).round();
    final completeness = best.isEmpty ? 0 : (bestScore >= 60 ? 100 : (bestScore * 1.2).round().clamp(0, 100));
    var fluency = best.isEmpty ? 0 : 95;
    if (best.isNotEmpty) {
      if (duration.inMilliseconds > 4000) fluency -= min(25, (duration.inMilliseconds - 4000) ~/ 200);
      fluency -= min(20, max(0, hyp.length - 1) * 8); // 读了多个词
    }
    return SpeechEvaluationResult(
      overall: _overall(accuracy, fluency, completeness),
      accuracy: accuracy,
      fluency: fluency.clamp(0, 100),
      completeness: completeness,
      tokens: tokens,
      recognizedText: recognized.trim(),
      mode: mode,
      engine: engine,
      duration: duration,
    );
  }

  /// 字符级 LCS：返回 target 每个字符是否在识别结果中被对上。
  List<bool> _charCoverage(String target, String heard) {
    final n = target.length, m = heard.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = target[i] == heard[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1]);
      }
    }
    final res = List<bool>.filled(n, false);
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (target[i] == heard[j]) {
        res[i] = true;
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
}

class _Alignment {
  _Alignment(this.refToHyp, this.insertions);
  final Map<int, int> refToHyp;
  final int insertions;
}
