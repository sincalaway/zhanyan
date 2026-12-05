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
    final books = <WordBook>[];
    for (final meta in index) {
      final m = meta as Map;
      final words = (jsonDecode(await b.loadString('assets/data/books/${m['id']}.json')) as List)
          .map((e) => Word.fromJson(e as Map))
          .toList();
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

  /// 查词：精确匹配 → 常见词形还原（复数 / 过去式 / 进行时 / 比较级）。
  Word? lookup(String raw) {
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
