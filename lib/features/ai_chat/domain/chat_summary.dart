/// 对话结束后的学习总结（由 AI 生成 JSON，前端容错解析）。
library;

import 'dart:convert';

import '../data/models/chat_message.dart';

class SummaryMistake {
  const SummaryMistake({required this.wrong, required this.right, this.why = ''});
  final String wrong;
  final String right;
  final String why;

  Map<String, dynamic> toJson() => {'wrong': wrong, 'right': right, 'why': why};
  factory SummaryMistake.fromJson(Map<dynamic, dynamic> j) =>
      SummaryMistake(wrong: '${j['wrong'] ?? ''}', right: '${j['right'] ?? ''}', why: '${j['why'] ?? ''}');
}

class SummaryWord {
  const SummaryWord({required this.word, required this.meaning});
  final String word;
  final String meaning;

  Map<String, dynamic> toJson() => {'word': word, 'meaning': meaning};
  factory SummaryWord.fromJson(Map<dynamic, dynamic> j) =>
      SummaryWord(word: '${j['word'] ?? ''}'.trim(), meaning: '${j['meaning'] ?? ''}'.trim());
}

class ChatSummary {
  const ChatSummary({
    required this.overall,
    this.score,
    this.strengths = const [],
    this.mistakes = const [],
    this.words = const [],
  });

  /// 总体评价（中文）。
  final String overall;

  /// 0~100 的表达得分，模型没给时为 null。
  final int? score;
  final List<String> strengths;
  final List<SummaryMistake> mistakes;
  final List<SummaryWord> words;

  Map<String, dynamic> toJson() => {
        'overall': overall,
        'score': score,
        'strengths': strengths,
        'mistakes': mistakes.map((m) => m.toJson()).toList(),
        'words': words.map((w) => w.toJson()).toList(),
      };

  factory ChatSummary.fromJson(Map<dynamic, dynamic> j) => ChatSummary(
        overall: '${j['overall'] ?? ''}',
        score: j['score'] is num ? (j['score'] as num).round().clamp(0, 100) : int.tryParse('${j['score']}'),
        strengths: ((j['strengths'] as List?) ?? const []).map((e) => '$e').toList(),
        mistakes: ((j['mistakes'] as List?) ?? const []).whereType<Map>().map(SummaryMistake.fromJson).toList(),
        words: ((j['words'] as List?) ?? const [])
            .whereType<Map>()
            .map(SummaryWord.fromJson)
            .where((w) => RegExp(r"^[A-Za-z][A-Za-z' \-]*$").hasMatch(w.word))
            .toList(),
      );

  /// 生成总结的请求消息。
  static List<ChatMessage> request(List<ChatMessage> conversation) {
    final transcript = conversation
        .where((m) => m.role != ChatRole.system && m.content.trim().isNotEmpty)
        .map((m) => '${m.role == ChatRole.user ? 'Learner' : 'Tutor'}: ${m.content.split('[[feedback]]').first.trim()}')
        .join('\n');
    return [
      const ChatMessage.system(
        'You are an English teacher reviewing a practice conversation with a Chinese learner. '
        'Respond with ONLY a JSON object, no markdown, in this exact shape:\n'
        '{"overall":"2-3 句中文总体评价与鼓励","score":0-100,"strengths":["中文，做得好的地方"],'
        '"mistakes":[{"wrong":"learner\'s original phrase","right":"corrected phrase","why":"中文原因"}],'
        '"words":[{"word":"useful English word or phrase from this topic","meaning":"中文释义"}]}\n'
        'Include at most 5 mistakes (only real ones from the Learner lines) and 3-8 words worth learning.',
      ),
      ChatMessage.user(transcript),
    ];
  }

  /// 从模型输出中提取 JSON（容忍 ```json 包裹或前后多余文字）。
  static ChatSummary? tryParse(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final j = jsonDecode(raw.substring(start, end + 1));
      if (j is! Map) return null;
      final s = ChatSummary.fromJson(j);
      return s.overall.isEmpty && s.mistakes.isEmpty && s.words.isEmpty ? null : s;
    } catch (_) {
      return null;
    }
  }
}

/// 一次对话会话（保存在本机 Hive box `ai_chats`）。
class ChatSession {
  const ChatSession({
    required this.id,
    required this.scenarioId,
    required this.messages,
    required this.createdAt,
    required this.updatedAt,
    this.summary,
  });

  final String id;
  final String scenarioId;

  /// 不含 system 消息。
  final List<ChatMessage> messages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ChatSummary? summary;

  int get userTurns => messages.where((m) => m.role == ChatRole.user).length;

  /// 列表预览：最后一句学习者的话。
  String get preview =>
      messages.lastWhere((m) => m.role == ChatRole.user, orElse: () => messages.first).content;

  ChatSession copyWith({List<ChatMessage>? messages, ChatSummary? summary}) => ChatSession(
        id: id,
        scenarioId: scenarioId,
        messages: messages ?? this.messages,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        summary: summary ?? this.summary,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'scenarioId': scenarioId,
        'messages': messages.map((m) => m.toJson()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'summary': summary?.toJson(),
      };

  factory ChatSession.fromJson(Map<dynamic, dynamic> j) => ChatSession(
        id: '${j['id']}',
        scenarioId: '${j['scenarioId'] ?? 'free'}',
        messages: ((j['messages'] as List?) ?? const []).whereType<Map>().map(ChatMessage.fromJson).toList(),
        createdAt: DateTime.tryParse('${j['createdAt']}') ?? DateTime.now(),
        updatedAt: DateTime.tryParse('${j['updatedAt']}') ?? DateTime.now(),
        summary: j['summary'] is Map ? ChatSummary.fromJson(j['summary'] as Map) : null,
      );
}
