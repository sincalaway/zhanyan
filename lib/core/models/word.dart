/// 单词模型 —— 斩言最核心的数据单元。
///
/// 一个 [Word] 对应「一词一图」的一张卡片：
/// - [emoji] / [imageUrl]：配图（离线时用 emoji 插画，有网络图片时优先展示图片）
/// - [phoneticUs] / [phoneticUk]：美音 / 英音音标
/// - [example] / [exampleCn]：趣味例句及译文
/// - [mnemonic]：联想记忆（百词斩式的助记，可为空）
///
/// 单词以小写拼写作为全局唯一 id（[id]），因此同一单词出现在多本词书中时，
/// 学习进度是共享的 —— 这符合「一个词只需要背一次」的直觉。
library;

import 'package:flutter/foundation.dart';

import 'accent.dart';

@immutable
class Word {
  const Word({
    required this.word,
    required this.meaning,
    this.phoneticUs = '',
    this.phoneticUk = '',
    this.example = '',
    this.exampleCn = '',
    this.emoji = '',
    this.mnemonic = '',
    this.imageUrl,
  });

  final String word;
  final String phoneticUs;
  final String phoneticUk;

  /// 释义，形如 "n. 苹果" 或 "v. 放弃；抛弃"。
  final String meaning;
  final String example;
  final String exampleCn;
  final String emoji;
  final String mnemonic;
  final String? imageUrl;

  /// 全局唯一 id：小写拼写。
  String get id => word.trim().toLowerCase();

  /// 根据发音偏好返回音标。
  String phonetic(Accent accent) {
    final p = accent == Accent.us ? phoneticUs : phoneticUk;
    return p.isNotEmpty ? p : (phoneticUs.isNotEmpty ? phoneticUs : phoneticUk);
  }

  /// 去掉词性前缀后的简短释义，用于选择题选项，例如 "苹果"。
  String get shortMeaning {
    final m = meaning.replaceAll(RegExp(r'^([a-z]+\.\s*/?)+\s*', caseSensitive: false), '');
    return m.isEmpty ? meaning : m;
  }

  /// 例句挖空：把例句里的目标词（包括常见变形，如 -s / -ed / -ing）替换为下划线。
  /// 若例句中找不到目标词则返回 null（该词不适合「例句填空」模式）。
  String? get exampleWithBlank {
    if (example.isEmpty) return null;
    final stem = word.length > 4 && word.endsWith('e') ? word.substring(0, word.length - 1) : word;
    final re = RegExp('\\b${RegExp.escape(stem)}[a-z]*\\b', caseSensitive: false);
    if (!re.hasMatch(example)) return null;
    return example.replaceAll(re, '_____');
  }

  Word copyWith({String? meaning, String? emoji, String? example, String? exampleCn}) => Word(
        word: word,
        meaning: meaning ?? this.meaning,
        phoneticUs: phoneticUs,
        phoneticUk: phoneticUk,
        example: example ?? this.example,
        exampleCn: exampleCn ?? this.exampleCn,
        emoji: emoji ?? this.emoji,
        mnemonic: mnemonic,
        imageUrl: imageUrl,
      );

  factory Word.fromJson(Map<dynamic, dynamic> json) => Word(
        word: (json['word'] ?? '') as String,
        meaning: (json['meaning'] ?? '') as String,
        phoneticUs: (json['phoneticUs'] ?? '') as String,
        phoneticUk: (json['phoneticUk'] ?? '') as String,
        example: (json['example'] ?? '') as String,
        exampleCn: (json['exampleCn'] ?? '') as String,
        emoji: (json['emoji'] ?? '') as String,
        mnemonic: (json['mnemonic'] ?? '') as String,
        imageUrl: json['imageUrl'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'word': word,
        'meaning': meaning,
        'phoneticUs': phoneticUs,
        'phoneticUk': phoneticUk,
        'example': example,
        'exampleCn': exampleCn,
        'emoji': emoji,
        'mnemonic': mnemonic,
        if (imageUrl != null) 'imageUrl': imageUrl,
      };

  @override
  bool operator ==(Object other) => other is Word && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
