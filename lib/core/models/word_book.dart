/// 词书模型。
///
/// 词书分两类：
/// - 内置词书（[isCustom] = false）：来自 `assets/data/books/*.json`，只读、离线可用；
/// - 自建词书（[isCustom] = true）：用户创建或导入，存储在本地 Hive。
///   其中 id 为 [WordBook.favoritesId] 的「生词本 / 收藏本」始终存在。
library;

import 'package:flutter/material.dart';

import 'sync_meta.dart';
import 'word.dart';

class WordBook {
  WordBook({
    required this.id,
    required this.name,
    required this.category,
    this.description = '',
    this.colorHex = '#3A7BFD',
    this.estimatedTotal = 0,
    this.level = 1,
    this.isCustom = false,
    List<Word>? words,
    SyncMeta? meta,
  })  : words = words ?? [],
        meta = meta ?? SyncMeta.now();

  /// 生词本 / 收藏本固定 id。
  static const favoritesId = 'favorites';

  final String id;
  final String name;

  /// 分类，例如「基础」「大学」「出国」「自建」。
  final String category;
  final String description;
  final String colorHex;

  /// 该考试/阶段的真实词汇规模（用于词汇量测试换算与展示），示例词书只收录精选词。
  final int estimatedTotal;

  /// 难度等级 1~7，用于词汇量测试分层抽题。
  final int level;
  final bool isCustom;
  final List<Word> words;

  // ---- 同步字段（user_id / updated_at / synced_at / is_deleted），见 SyncMeta ----
  final SyncMeta meta;
  String? get userId => meta.userId;
  DateTime get updatedAt => meta.updatedAt;
  DateTime? get syncedAt => meta.syncedAt;
  bool get isDeleted => meta.isDeleted;

  int get wordCount => words.length;

  Color get color {
    final hex = colorHex.replaceFirst('#', '');
    return Color(int.parse('FF$hex', radix: 16));
  }

  WordBook copyWith({String? name, String? description, List<Word>? words}) => WordBook(
        id: id,
        name: name ?? this.name,
        category: category,
        description: description ?? this.description,
        colorHex: colorHex,
        estimatedTotal: estimatedTotal,
        level: level,
        isCustom: isCustom,
        words: words ?? this.words,
        meta: meta,
      );

  WordBook touched({bool deleted = false, String? userId}) =>
      withMeta(meta.touch(deleted: deleted).copyWith(userId: userId));

  WordBook withMeta(SyncMeta m) => WordBook(
        id: id,
        name: name,
        category: category,
        description: description,
        colorHex: colorHex,
        estimatedTotal: estimatedTotal,
        level: level,
        isCustom: isCustom,
        words: words,
        meta: m,
      );

  factory WordBook.fromJson(Map<dynamic, dynamic> json, {List<Word>? words}) => WordBook(
        id: json['id'] as String,
        name: json['name'] as String,
        category: (json['category'] ?? '自建') as String,
        description: (json['description'] ?? '') as String,
        colorHex: (json['color'] ?? '#3A7BFD') as String,
        estimatedTotal: (json['estimatedTotal'] ?? 0) as int,
        level: (json['level'] ?? 1) as int,
        isCustom: (json['isCustom'] ?? false) as bool,
        words: words ??
            ((json['words'] as List?)?.map((e) => Word.fromJson(e as Map)).toList() ?? []),
        meta: SyncMeta.fromJson(json),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'description': description,
        'color': colorHex,
        'estimatedTotal': estimatedTotal,
        'level': level,
        'isCustom': isCustom,
        'words': words.map((w) => w.toJson()).toList(),
        ...meta.toJson(),
      };
}
