/// 单词学习进度（每个单词一条）。
///
/// 复习排期由 FSRS 卡片 [card] 决定（见 `SrsEngine`）。[stage] 由卡片的 stability 推出
/// （对应旧版九档间隔），用于展示状态并兼容旧版本数据。单词状态 [status] 由 stage 推导：
///
/// | 状态     | 条件                          |
/// |----------|-------------------------------|
/// | 新词     | 没有进度记录                  |
/// | 学习中   | stage 1~2                     |
/// | 熟悉     | stage 3~4                     |
/// | 掌握     | stage ≥ 5，或被用户「斩」掉    |
library;

import 'package:fsrs/fsrs.dart' as fsrs;

import '../services/srs_engine.dart' show legacyCard, cardFromJson, cardToJson;
import 'sync_meta.dart';

enum WordStatus {
  newWord('新词'),
  learning('学习中'),
  familiar('熟悉'),
  mastered('掌握');

  const WordStatus(this.label);
  final String label;
}

class UserProgress {
  UserProgress({
    required this.wordId,
    this.stage = 0,
    this.slashed = false,
    DateTime? firstLearnedAt,
    DateTime? lastReviewedAt,
    DateTime? nextReviewAt,
    this.correctCount = 0,
    this.wrongCount = 0,
    this.lapses = 0,
    fsrs.Card? card,
    SyncMeta? meta,
  })  : meta = meta ?? SyncMeta.now(),
        firstLearnedAt = firstLearnedAt ?? DateTime.now(),
        lastReviewedAt = lastReviewedAt ?? DateTime.now(),
        nextReviewAt = nextReviewAt ?? DateTime.now() {
    // 没有卡片（旧版数据）时按旧阶段确定性地换算一张
    this.card = card ??
        legacyCard(
          stage: stage,
          slashed: slashed,
          firstLearnedAt: this.firstLearnedAt,
          lastReviewedAt: this.lastReviewedAt,
          nextReviewAt: this.nextReviewAt,
          correctCount: correctCount,
          wrongCount: wrongCount,
          lapses: lapses,
        );
  }

  /// FSRS 卡片状态（stability / difficulty / due / state …），随进度一起存储与同步。
  late final fsrs.Card card;

  final String wordId;

  /// 记忆阶段 0~8（由 FSRS stability 推出），0 表示刚接触。
  final int stage;

  /// 是否被「斩」（用户认为太简单，直接标记为掌握，不再安排复习）。
  final bool slashed;
  final DateTime firstLearnedAt;
  final DateTime lastReviewedAt;
  final DateTime nextReviewAt;
  final int correctCount;
  final int wrongCount;

  /// 遗忘次数（复习答错的次数）。
  final int lapses;

  // ---- 同步字段（user_id / updated_at / synced_at / is_deleted），见 SyncMeta ----
  final SyncMeta meta;
  String? get userId => meta.userId;
  DateTime get updatedAt => meta.updatedAt;
  DateTime? get syncedAt => meta.syncedAt;
  bool get isDeleted => meta.isDeleted;

  WordStatus get status {
    if (slashed || stage >= 5) return WordStatus.mastered;
    if (stage >= 3) return WordStatus.familiar;
    return WordStatus.learning;
  }

  /// 是否到期需要复习（被斩的词永不到期）。
  bool isDue(DateTime now) => !slashed && !nextReviewAt.isAfter(now);

  UserProgress copyWith({
    int? stage,
    bool? slashed,
    DateTime? lastReviewedAt,
    DateTime? nextReviewAt,
    int? correctCount,
    int? wrongCount,
    int? lapses,
    fsrs.Card? card,
  }) =>
      UserProgress(
        wordId: wordId,
        stage: stage ?? this.stage,
        slashed: slashed ?? this.slashed,
        firstLearnedAt: firstLearnedAt,
        lastReviewedAt: lastReviewedAt ?? this.lastReviewedAt,
        nextReviewAt: nextReviewAt ?? this.nextReviewAt,
        correctCount: correctCount ?? this.correctCount,
        wrongCount: wrongCount ?? this.wrongCount,
        lapses: lapses ?? this.lapses,
        card: card ?? this.card,
        meta: meta,
      );

  /// 标记为本地已修改（刷新 updated_at），[deleted] 为软删除。
  UserProgress touched({bool deleted = false, String? userId}) =>
      _withMeta(meta.touch(deleted: deleted).copyWith(userId: userId));

  UserProgress withMeta(SyncMeta m) => _withMeta(m);

  UserProgress _withMeta(SyncMeta m) => UserProgress(
        wordId: wordId,
        stage: stage,
        slashed: slashed,
        firstLearnedAt: firstLearnedAt,
        lastReviewedAt: lastReviewedAt,
        nextReviewAt: nextReviewAt,
        correctCount: correctCount,
        wrongCount: wrongCount,
        lapses: lapses,
        card: card,
        meta: m,
      );

  factory UserProgress.fromJson(Map<dynamic, dynamic> j) => UserProgress(
        wordId: j['wordId'] as String,
        stage: (j['stage'] ?? 0) as int,
        slashed: (j['slashed'] ?? false) as bool,
        firstLearnedAt: DateTime.fromMillisecondsSinceEpoch(j['first'] as int),
        lastReviewedAt: DateTime.fromMillisecondsSinceEpoch(j['last'] as int),
        nextReviewAt: DateTime.fromMillisecondsSinceEpoch(j['next'] as int),
        correctCount: (j['correct'] ?? 0) as int,
        wrongCount: (j['wrong'] ?? 0) as int,
        lapses: (j['lapses'] ?? 0) as int,
        card: j['fsrs'] is Map ? cardFromJson(j['fsrs'] as Map) : null,
        meta: SyncMeta.fromJson(j),
      );

  Map<String, dynamic> toJson() => {
        'wordId': wordId,
        'stage': stage,
        'slashed': slashed,
        'first': firstLearnedAt.millisecondsSinceEpoch,
        'last': lastReviewedAt.millisecondsSinceEpoch,
        'next': nextReviewAt.millisecondsSinceEpoch,
        'correct': correctCount,
        'wrong': wrongCount,
        'lapses': lapses,
        'fsrs': cardToJson(card),
        ...meta.toJson(),
      };
}
