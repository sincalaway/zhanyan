/// 离线词典服务：任意单词查音标、释义（约 2.7 万词 + 2.5 万词形映射）。
///
/// 数据来自 ECDICT（MIT 协议），由 `tool/build_dict.py` 裁剪为 `assets/data/dict.tsv`：
/// - 词条行：`word \t 英音 \t 美音 \t 释义（\n 分隔）`
///   英 / 美音标来自 ipa-dict（MIT），已规范为国内词典常见写法（go：英 ɡəʊ / 美 ɡoʊ）
/// - 词形行：`@inflected \t lemma`（built → build、towels → towel）
///
/// 首次查询时才加载（约 2 MB），之后常驻内存；查询为 O(1)，前缀联想为二分查找。
library;

import 'package:flutter/services.dart';

import '../models/word.dart';

/// 词典条目。
class DictEntry {
  const DictEntry({
    required this.word,
    required this.phoneticUk,
    required this.phoneticUs,
    required this.meanings,
    this.query,
  });

  final String word;

  /// 英式 / 美式 IPA 音标（不含斜杠），可能为空。
  final String phoneticUk;
  final String phoneticUs;

  /// 列表里显示的音标：英美相同显示一个，不同显示「英 /…/ 美 /…/」。
  String get phoneticLabel {
    if (phoneticUk.isEmpty && phoneticUs.isEmpty) return '';
    if (phoneticUk == phoneticUs || phoneticUs.isEmpty) return '/$phoneticUk/';
    if (phoneticUk.isEmpty) return '/$phoneticUs/';
    return '英 /$phoneticUk/  美 /$phoneticUs/';
  }

  /// 释义行，如 ["vt. 有, 怀有", "aux. 已经"]。
  final List<String> meanings;

  /// 用户实际查询的词形（如 built）；与 [word] 不同时表示做了词形还原。
  final String? query;

  bool get isInflection => query != null && query!.toLowerCase() != word.toLowerCase();

  String get shortMeaning => meanings.isEmpty ? '' : meanings.first;

  /// 转为 [Word]，便于加入生词本 / 复用单词卡组件。
  Word toWord() => Word(
        word: word,
        meaning: meanings.join('；'),
        phoneticUs: phoneticUs.isEmpty ? '' : '/$phoneticUs/',
        phoneticUk: phoneticUk.isEmpty ? '' : '/$phoneticUk/',
      );
}

class DictionaryService {
  DictionaryService({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  Future<void>? _loading;
  final Map<String, (String, String, String, String)> _entries = {}; // key -> (word, 英音, 美音, 释义)
  final Map<String, String> _lemma = {};
  List<String> _sortedKeys = const [];

  bool get isLoaded => _sortedKeys.isNotEmpty;

  /// 预加载（App 启动后空闲时调用，或首次查询时自动调用）。
  Future<void> ensureLoaded() => _loading ??= _load();

  Future<void> _load() async {
    final raw = await _bundle.loadString('assets/data/dict.tsv');
    for (final line in raw.split('\n')) {
      if (line.isEmpty) continue;
      final parts = line.split('\t');
      if (line.startsWith('@')) {
        if (parts.length >= 2) _lemma[parts[0].substring(1)] = parts[1];
      } else if (parts.length >= 4) {
        _entries[parts[0].toLowerCase()] = (parts[0], parts[1], parts[2], parts[3]);
      }
    }
    _sortedKeys = _entries.keys.toList()..sort();
  }

  static String normalize(String raw) => raw.toLowerCase().trim().replaceAll(RegExp(r"[^a-z'\-]"), '');

  DictEntry? _entry(String key, String query) {
    final e = _entries[key];
    if (e == null) return null;
    return DictEntry(
      word: e.$1,
      phoneticUk: e.$2,
      phoneticUs: e.$3,
      meanings: e.$4.split(r'\n').where((s) => s.isNotEmpty).toList(),
      query: query,
    );
  }

  /// 查词：原形 → 词形表 → 常见规则（复数 / 过去式 / 进行时 / 比较级 / 副词）。
  Future<DictEntry?> lookup(String raw) async {
    await ensureLoaded();
    return lookupSync(raw);
  }

  /// 同步查词（需已 [ensureLoaded]）。
  DictEntry? lookupSync(String raw) {
    final w = normalize(raw);
    if (w.isEmpty) return null;
    final direct = _entry(w, w);
    // 词形为过去式说明（如 "build的过去式"）时优先跳到原形，信息更完整
    final lemma = _lemma[w];
    if (lemma != null && (direct == null || direct.meanings.every((m) => m.contains('的过去') || m.contains('的复数') || m.contains('的现在分词') || m.contains('第三人称')))) {
      final hit = _entry(lemma, w);
      if (hit != null) return hit;
    }
    if (direct != null) return direct;
    final candidates = <String>[
      if (w.endsWith('ies')) '${w.substring(0, w.length - 3)}y',
      if (w.endsWith('es')) w.substring(0, w.length - 2),
      if (w.endsWith('s')) w.substring(0, w.length - 1),
      if (w.endsWith('ied')) '${w.substring(0, w.length - 3)}y',
      if (w.endsWith('ed')) w.substring(0, w.length - 2),
      if (w.endsWith('ed')) w.substring(0, w.length - 1),
      if (w.endsWith('ing')) w.substring(0, w.length - 3),
      if (w.endsWith('ing')) '${w.substring(0, w.length - 3)}e',
      if (w.endsWith('ly')) w.substring(0, w.length - 2),
      if (w.endsWith("'s")) w.substring(0, w.length - 2),
    ];
    for (final c in candidates) {
      final hit = _entry(c, w);
      if (hit != null) return hit;
    }
    return null;
  }

  /// 前缀联想（最多 [limit] 条），用于查词页输入提示。
  Future<List<DictEntry>> suggest(String prefix, {int limit = 20}) async {
    await ensureLoaded();
    final p = normalize(prefix);
    if (p.isEmpty) return const [];
    var lo = 0, hi = _sortedKeys.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_sortedKeys[mid].compareTo(p) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final out = <DictEntry>[];
    for (var i = lo; i < _sortedKeys.length && out.length < limit; i++) {
      final k = _sortedKeys[i];
      if (!k.startsWith(p)) break;
      out.add(_entry(k, k)!);
    }
    // 输入的是变形词（如 went）时，把原形放在最前
    final lemma = _lemma[p];
    if (lemma != null && !out.any((e) => e.word.toLowerCase() == lemma)) {
      final hit = _entry(lemma, p);
      if (hit != null) out.insert(0, hit);
    }
    return out;
  }
}
