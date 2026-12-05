/// 单词学习进度（每个单词一条）。
///
/// 记忆阶段 [stage] 与艾宾浩斯复习间隔一一对应（见 `SrsEngine.intervals`）：
/// stage 越高，下次复习间隔越长。单词状态 [status] 由 stage 推导：
///
/// | 状态     | 条件                          |
/// |----------|-------------------------------|
/// | 新词     | 没有进度记录                  |
/// | 学习中   | stage 1~2                     |
/// | 熟悉     | stage 3~4                     |
/// | 掌握     | stage ≥ 5，或被用户「斩」掉    |
library;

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
    SyncMeta? meta,
  })  : meta = meta ?? SyncMeta.now(),
        firstLearnedAt = firstLearnedAt ?? DateTime.now(),
        lastReviewedAt = lastReviewedAt ?? DateTime.now(),
        nextReviewAt = nextReviewAt ?? DateTime.now();

  final String wordId;

  /// 记忆阶段，0 表示刚接触，最高为 `SrsEngine.maxStage`。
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
        ...meta.toJson(),
      };
}
