/// 每日学习记录 —— 打卡日历、连续天数、统计图表的数据来源。
library;

import 'sync_meta.dart';

class DailyRecord {
  DailyRecord({
    required this.date,
    this.newLearned = 0,
    this.reviewed = 0,
    this.correct = 0,
    this.wrong = 0,
    this.slashed = 0,
    this.seconds = 0,
    this.speaking = 0,
    List<String>? articlesRead,
    SyncMeta? meta,
  })  : articlesRead = articlesRead ?? [],
        meta = meta ?? SyncMeta.now();

  /// yyyy-MM-dd
  final String date;
  final int newLearned;
  final int reviewed;
  final int correct;
  final int wrong;
  final int slashed;

  /// 学习时长（秒）。
  final int seconds;

  /// 口语跟读次数。
  final int speaking;
  final List<String> articlesRead;

  // ---- 同步字段（user_id / updated_at / synced_at / is_deleted），见 SyncMeta ----
  final SyncMeta meta;
  String? get userId => meta.userId;
  DateTime get updatedAt => meta.updatedAt;
  DateTime? get syncedAt => meta.syncedAt;
  bool get isDeleted => meta.isDeleted;

  /// 当天是否算「打卡」：完成任意一次学习/复习/跟读/阅读。
  bool get checkedIn => newLearned + reviewed + speaking + articlesRead.length > 0;

  int get answered => correct + wrong;
  double get accuracy => answered == 0 ? 0 : correct / answered;

  DailyRecord copyWith({
    int? newLearned,
    int? reviewed,
    int? correct,
    int? wrong,
    int? slashed,
    int? seconds,
    int? speaking,
    List<String>? articlesRead,
  }) =>
      DailyRecord(
        date: date,
        newLearned: newLearned ?? this.newLearned,
        reviewed: reviewed ?? this.reviewed,
        correct: correct ?? this.correct,
        wrong: wrong ?? this.wrong,
        slashed: slashed ?? this.slashed,
        seconds: seconds ?? this.seconds,
        speaking: speaking ?? this.speaking,
        articlesRead: articlesRead ?? this.articlesRead,
        meta: meta,
      );

  DailyRecord touched({String? userId}) => withMeta(meta.touch().copyWith(userId: userId));

  DailyRecord withMeta(SyncMeta m) => DailyRecord(
        date: date,
        newLearned: newLearned,
        reviewed: reviewed,
        correct: correct,
        wrong: wrong,
        slashed: slashed,
        seconds: seconds,
        speaking: speaking,
        articlesRead: articlesRead,
        meta: m,
      );

  factory DailyRecord.fromJson(Map<dynamic, dynamic> j) => DailyRecord(
        date: j['date'] as String,
        newLearned: (j['newLearned'] ?? 0) as int,
        reviewed: (j['reviewed'] ?? 0) as int,
        correct: (j['correct'] ?? 0) as int,
        wrong: (j['wrong'] ?? 0) as int,
        slashed: (j['slashed'] ?? 0) as int,
        seconds: (j['seconds'] ?? 0) as int,
        speaking: (j['speaking'] ?? 0) as int,
        articlesRead: ((j['articlesRead'] as List?) ?? []).cast<String>(),
        meta: SyncMeta.fromJson(j),
      );

  Map<String, dynamic> toJson() => {
        'date': date,
        'newLearned': newLearned,
        'reviewed': reviewed,
        'correct': correct,
        'wrong': wrong,
        'slashed': slashed,
        'seconds': seconds,
        'speaking': speaking,
        'articlesRead': articlesRead,
        ...meta.toJson(),
      };
}
