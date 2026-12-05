/// 口语评测的领域模型：评分结果、评测模式、评测记录（可同步）。
library;

import '../../../core/models/accent.dart';

/// 评测模式。
enum EvaluationMode {
  /// 在线识别（系统 / 云端语音识别）+ 本地文本评分。
  online,

  /// 离线降级：设备端识别（onDevice）+ 本地简单评分（编辑距离 + 关键词匹配）。
  offline;

  String get label => this == online ? '在线评测' : '离线评测';
}

/// 单个评分单元：句子跟读时是单词，单词跟读时是音节。
class TokenScore {
  const TokenScore(this.text, this.score, {this.heard});

  /// 参考文本中的原文（保留大小写与标点，用于展示）。
  final String text;

  /// 0~100。
  final int score;

  /// 与之对齐的识别结果（漏读时为 null）。
  final String? heard;

  bool get isMissing => heard == null;
  bool get isWeak => score < 70;
  bool get isFair => score >= 70 && score < 85;

  Map<String, dynamic> toJson() => {'t': text, 's': score, if (heard != null) 'h': heard};
  factory TokenScore.fromJson(Map<String, dynamic> j) =>
      TokenScore(j['t'] as String, (j['s'] as num).toInt(), heard: j['h'] as String?);
}

/// 一次评测的结果。
class SpeechEvaluationResult {
  const SpeechEvaluationResult({
    required this.overall,
    required this.accuracy,
    required this.fluency,
    required this.completeness,
    required this.tokens,
    required this.recognizedText,
    required this.mode,
    required this.engine,
    required this.duration,
  });

  /// 总分 0~100。
  final int overall;
  final int accuracy;
  final int fluency;
  final int completeness;
  final List<TokenScore> tokens;
  final String recognizedText;
  final EvaluationMode mode;

  /// 评分引擎名称（便于切换服务商后在记录里区分）。
  final String engine;
  final Duration duration;

  /// 需要重点练习的单元（标红）。
  List<TokenScore> get weakTokens => tokens.where((t) => t.isWeak).toList();

  String get comment {
    if (overall >= 90) return '太棒了！发音清晰地道 🎉';
    if (overall >= 80) return '很好！个别地方再打磨一下';
    if (overall >= 65) return '不错，注意标红的部分';
    if (overall >= 40) return '多听几遍原音，放慢一点再试 💪';
    return '没太听清，靠近麦克风再读一次';
  }
}

/// 口语评测记录（本地保存，后续云端同步）。
///
/// 同步字段约定：[userId] / [updatedAt] / [syncedAt] / [isDeleted]（软删除）。
class SpeechEvaluationRecord {
  const SpeechEvaluationRecord({
    required this.id,
    required this.reference,
    required this.accent,
    required this.overall,
    required this.accuracy,
    required this.fluency,
    required this.completeness,
    required this.recognizedText,
    required this.mode,
    required this.engine,
    required this.weakTokens,
    required this.durationMs,
    required this.createdAt,
    required this.updatedAt,
    this.userId,
    this.syncedAt,
    this.isDeleted = false,
  });

  final String id;
  final String reference;
  final Accent accent;
  final int overall;
  final int accuracy;
  final int fluency;
  final int completeness;
  final String recognizedText;
  final EvaluationMode mode;
  final String engine;

  /// 得分偏低的单词 / 音节（只存文本，节省空间）。
  final List<String> weakTokens;
  final int durationMs;
  final DateTime createdAt;

  // ---- 同步字段 ----
  final String? userId;
  final DateTime updatedAt;
  final DateTime? syncedAt;
  final bool isDeleted;

  bool get needsSync => syncedAt == null || updatedAt.isAfter(syncedAt!);

  factory SpeechEvaluationRecord.fromResult({
    required String id,
    required String reference,
    required Accent accent,
    required SpeechEvaluationResult result,
    String? userId,
    DateTime? now,
  }) {
    final t = (now ?? DateTime.now()).toUtc();
    return SpeechEvaluationRecord(
      id: id,
      reference: reference,
      accent: accent,
      overall: result.overall,
      accuracy: result.accuracy,
      fluency: result.fluency,
      completeness: result.completeness,
      recognizedText: result.recognizedText,
      mode: result.mode,
      engine: result.engine,
      weakTokens: result.weakTokens.map((e) => e.text).toList(),
      durationMs: result.duration.inMilliseconds,
      createdAt: t,
      updatedAt: t,
      userId: userId,
    );
  }

  SpeechEvaluationRecord copyWith({String? userId, DateTime? updatedAt, DateTime? syncedAt, bool? isDeleted}) =>
      SpeechEvaluationRecord(
        id: id,
        reference: reference,
        accent: accent,
        overall: overall,
        accuracy: accuracy,
        fluency: fluency,
        completeness: completeness,
        recognizedText: recognizedText,
        mode: mode,
        engine: engine,
        weakTokens: weakTokens,
        durationMs: durationMs,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        userId: userId ?? this.userId,
        syncedAt: syncedAt ?? this.syncedAt,
        isDeleted: isDeleted ?? this.isDeleted,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'reference': reference,
        'accent': accent.name,
        'overall': overall,
        'accuracy': accuracy,
        'fluency': fluency,
        'completeness': completeness,
        'recognized_text': recognizedText,
        'mode': mode.name,
        'engine': engine,
        'weak_tokens': weakTokens,
        'duration_ms': durationMs,
        'created_at': createdAt.toIso8601String(),
        'user_id': userId,
        'updated_at': updatedAt.toIso8601String(),
        'synced_at': syncedAt?.toIso8601String(),
        'is_deleted': isDeleted,
      };

  factory SpeechEvaluationRecord.fromJson(Map<dynamic, dynamic> j) => SpeechEvaluationRecord(
        id: j['id'] as String,
        reference: j['reference'] as String,
        accent: Accent.values.firstWhere((a) => a.name == j['accent'], orElse: () => Accent.us),
        overall: (j['overall'] as num).toInt(),
        accuracy: (j['accuracy'] as num).toInt(),
        fluency: (j['fluency'] as num).toInt(),
        completeness: (j['completeness'] as num).toInt(),
        recognizedText: (j['recognized_text'] ?? '') as String,
        mode: EvaluationMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => EvaluationMode.online),
        engine: (j['engine'] ?? 'local') as String,
        weakTokens: ((j['weak_tokens'] ?? const []) as List).map((e) => e.toString()).toList(),
        durationMs: ((j['duration_ms'] ?? 0) as num).toInt(),
        createdAt: DateTime.parse(j['created_at'] as String),
        userId: j['user_id'] as String?,
        updatedAt: DateTime.parse((j['updated_at'] ?? j['created_at']) as String),
        syncedAt: j['synced_at'] == null ? null : DateTime.parse(j['synced_at'] as String),
        isDeleted: (j['is_deleted'] ?? false) as bool,
      );
}
