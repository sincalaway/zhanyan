/// 内置内容仓库：词书、文章、音标卡片（全部来自 assets，离线可用）。
///
/// App 启动时一次性加载到内存（示例数据很小；真实词库上万词时可改为
/// 按需加载 + 内存索引），之后所有读取都是同步的，UI 代码更简洁。
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/article.dart';
import '../models/word.dart';
import '../models/word_book.dart';
import '../services/illustration_service.dart' show kCozyLingoScheme;

class PhoneticCard {
  const PhoneticCard({
    required this.symbol,
    required this.name,
    required this.tip,
    required this.spelling,
    required this.examples,
  });
  final String symbol;
  final String name;
  final String tip;
  final String spelling;
  final List<String> examples;
}

class PhoneticGroup {
  const PhoneticGroup(this.title, this.items);
  final String title;
  final List<PhoneticCard> items;
}

class ContentRepository {
  ContentRepository._(this.builtinBooks, this.articles, this.phonetics) {
    for (final b in builtinBooks) {
      for (final w in b.words) {
        _dictionary.putIfAbsent(w.id, () => w);
      }
    }
  }

  final List<WordBook> builtinBooks;
  final List<Article> articles;
  final List<PhoneticGroup> phonetics;
  final Map<String, Word> _dictionary = {};

  /// 所有内置单词（去重）。
  Iterable<Word> get allWords => _dictionary.values;

  static Future<ContentRepository> load({AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    final index = jsonDecode(await b.loadString('assets/data/books/index.json')) as List;
    final cozy = await _loadCozyLingo(b);
    final extra = await _loadPack(b, 'assets/data/extra', images: false);
    // 先读全部精选词条，与 CozyLingo 合并成统一词池（同一个词在各词书里是同一份数据）
    final curatedIds = <String, List<String>>{};
    // 补充词条（小学 / 新概念）只在 CozyLingo 没有时使用（CozyLingo 带插画）
    final pool = <String, Word>{...extra.words, ...cozy.words};
    for (final meta in index) {
      final id = (meta as Map)['id'] as String;
      final list = (jsonDecode(await b.loadString('assets/data/books/$id.json')) as List)
          .map((e) => Word.fromJson(e as Map))
          .toList();
      curatedIds[id] = [for (final w in list) w.id];
      for (final w in list) {
        final c = cozy.words[w.id] ?? extra.words[w.id];
        pool[w.id] = c == null ? w : mergeCurated(w, c);
      }
    }
    final books = <WordBook>[];
    for (final meta in index) {
      final m = meta as Map;
      final ids = <String>{...curatedIds[m['id']]!};
      if (m['source'] == 'cozylingo') ids.addAll(cozy.books[m['id']] ?? const <String>[]);
      if (m['source'] == 'extra') ids.addAll(extra.books[m['id']] ?? const <String>[]);
      final words = [for (final id in ids) if (pool[id] != null) pool[id]!];
      books.add(WordBook.fromJson(m, words: words));
    }
    final articles = (jsonDecode(await b.loadString('assets/data/articles.json')) as List)
        .map((e) => Article.fromJson(e as Map))
        .toList();
    final phonetics = (jsonDecode(await b.loadString('assets/data/phonetics.json')) as List).map((g) {
      final gm = g as Map;
      return PhoneticGroup(
        gm['group'] as String,
        (gm['items'] as List).map((i) {
          final im = i as Map;
          return PhoneticCard(
            symbol: im['symbol'] as String,
            name: im['name'] as String,
            tip: im['tip'] as String,
            spelling: im['spelling'] as String,
            examples: (im['examples'] as List).cast<String>(),
          );
        }).toList(),
      );
    }).toList();
    return ContentRepository._(books, articles, phonetics);
  }

  /// CozyLingo Open 词库（CC BY 4.0）：紧凑数组 → [Word]，插画以 `cozylingo:<id>` 引用。
  static Future<({Map<String, Word> words, Map<String, List<String>> books})> _loadCozyLingo(AssetBundle b) =>
      _loadPack(b, 'assets/data/cozylingo', images: true);

  /// 读一个紧凑词条包（words.json + books.json）；[images] 为 false 时不带插画引用。
  static Future<({Map<String, Word> words, Map<String, List<String>> books})> _loadPack(AssetBundle b, String dir,
      {required bool images}) async {
    try {
      final raw = jsonDecode(await b.loadString('$dir/words.json')) as Map;
      final words = <String, Word>{};
      for (final r in raw['words'] as List) {
        final w = cozyWordFromRow(r as List, withImage: images);
        words[w.id] = w;
      }
      final books = (jsonDecode(await b.loadString('$dir/books.json')) as Map)
          .map((k, v) => MapEntry(k as String, (v as List).cast<String>()));
      return (words: words, books: books);
    } catch (_) {
      return (words: <String, Word>{}, books: <String, List<String>>{});
    }
  }

  /// [word, 英音, 美音, 释义, 例句, 例句译文, 记忆法, (插画 id)]
  static Word cozyWordFromRow(List r, {bool withImage = true}) {
    String at(int i) => i < r.length ? (r[i] as String? ?? '') : '';
    final word = at(0);
    final key = r.length > 7 ? at(7) : word.toLowerCase();
    return Word(
      word: word,
      phoneticUk: at(1),
      phoneticUs: at(2),
      meaning: at(3),
      example: at(4),
      exampleCn: at(5),
      mnemonic: at(6),
      imageUrl: withImage ? '$kCozyLingoScheme$key' : null,
    );
  }

  /// 精选词条与 CozyLingo 合并：精选内容优先，补上插画和缺失字段。
  static Word mergeCurated(Word curated, Word cozy) => Word(
        word: curated.word,
        meaning: curated.meaning.isNotEmpty ? curated.meaning : cozy.meaning,
        phoneticUs: curated.phoneticUs.isNotEmpty ? curated.phoneticUs : cozy.phoneticUs,
        phoneticUk: curated.phoneticUk.isNotEmpty ? curated.phoneticUk : cozy.phoneticUk,
        example: curated.example.isNotEmpty ? curated.example : cozy.example,
        exampleCn: curated.example.isNotEmpty ? curated.exampleCn : cozy.exampleCn,
        emoji: curated.emoji,
        mnemonic: curated.mnemonic.isNotEmpty ? curated.mnemonic : cozy.mnemonic,
        imageUrl: curated.imageUrl ?? cozy.imageUrl,
      );

  /// 查词：精确匹配 → 常见词形还原（复数 / 过去式 / 进行时 / 比较级）。
  Word? lookup(String raw) {
    // 短语（thank you、put on）按原样精确匹配
    final exact = _dictionary[raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')];
    if (exact != null) return exact;
    final w = raw.toLowerCase().replaceAll(RegExp(r"[^a-z'-]"), '');
    if (w.isEmpty) return null;
    final candidates = <String>[
      w,
      if (w.endsWith('ies')) '${w.substring(0, w.length - 3)}y',
      if (w.endsWith('es')) w.substring(0, w.length - 2),
      if (w.endsWith('s')) w.substring(0, w.length - 1),
      if (w.endsWith('ied')) '${w.substring(0, w.length - 3)}y',
      if (w.endsWith('ed')) w.substring(0, w.length - 2),
      if (w.endsWith('ed')) w.substring(0, w.length - 1),
      if (w.endsWith('ing')) w.substring(0, w.length - 3),
      if (w.endsWith('ing')) '${w.substring(0, w.length - 3)}e',
      if (w.endsWith('er')) w.substring(0, w.length - 2),
      if (w.endsWith('est')) w.substring(0, w.length - 3),
      if (w.endsWith('ly')) w.substring(0, w.length - 2),
    ];
    for (final c in candidates) {
      final hit = _dictionary[c];
      if (hit != null) return hit;
    }
    // 双写辅音（stopped -> stop, running -> run）
    final m = RegExp(r'^(.*?)([b-df-hj-np-tv-z])\2(ed|ing)$').firstMatch(w);
    if (m != null) return _dictionary['${m.group(1)}${m.group(2)}'];
    return null;
  }

  Article? articleById(String id) {
    for (final a in articles) {
      if (a.id == id) return a;
    }
    return null;
  }
}
