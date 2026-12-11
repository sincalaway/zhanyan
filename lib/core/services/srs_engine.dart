/// 科学记忆引擎：FSRS（Free Spaced Repetition Scheduler）。
///
/// 每个单词对应一张 FSRS 卡片（[fsrs.Card]，存在 [UserProgress.card]），记录
/// stability（记忆稳定性，天）/ difficulty（难度 1~10）/ due（到期时间）等。每次作答按
/// [RecallResult] → FSRS Rating 更新卡片，下次复习时间由「目标记忆保持率」决定：
/// 保持率越高，间隔越短、复习越多。
///
/// ## 作答映射
/// | 作答                         | Rating |
/// |------------------------------|--------|
/// | 答错 / 不认识                | Again  |
/// | 答对，但本轮出过错（模糊）     | Hard   |
/// | 一次答对                     | Good   |
/// | 一次答对且很快（< 3 秒）       | Easy   |
///
/// ## 约定
/// - fsrs 包只接受 UTC 时间：传入前一律 `toUtc()`，展示时 `toLocal()`；
/// - 一天及以上的间隔对齐到到期日当地凌晨 4 点（与旧版一致，避免「差几分钟没到期」）；
/// - [UserProgress.stage] 由 stability 推出（对应旧版九档间隔），仅用于状态展示与兼容旧版本；
/// - 「斩」：标记掌握、不再安排复习。
///
/// 旧版九档艾宾浩斯进度由 [legacyCard] 一次性、确定性地换算成 FSRS 卡片（见 UserProgress.fromJson）。
library;

import 'dart:math' as math;

import 'package:fsrs/fsrs.dart' as fsrs;

import '../models/user_progress.dart';

/// 一次作答的结果。
enum RecallResult {
  /// 答错 / 不认识 → Again。
  forgot(fsrs.Rating.again),

  /// 答对，但本轮学习中出错过（模糊）→ Hard。
  hard(fsrs.Rating.hard),

  /// 一次答对 → Good。
  good(fsrs.Rating.good),

  /// 一次答对且很快 → Easy。
  easy(fsrs.Rating.easy);

  const RecallResult(this.rating);
  final fsrs.Rating rating;
}

/// 旧版九档间隔（用于 stage 展示与迁移）。
const legacyIntervals = <Duration>[
  Duration(minutes: 5),
  Duration(days: 1),
  Duration(days: 2),
  Duration(days: 4),
  Duration(days: 7),
  Duration(days: 15),
  Duration(days: 30),
  Duration(days: 60),
  Duration(days: 120),
];

const kMaxStage = 8;

/// 被斩的词：稳定性 10 年，到期时间设到 10 年后。
const _slashDays = 3650;

/// 由 stability（天）推出展示用的阶段 0~8。
int stageForStability(double? stability) {
  if (stability == null) return 0;
  var stage = 0;
  for (var i = 1; i < legacyIntervals.length; i++) {
    if (stability >= legacyIntervals[i].inDays) stage = i;
  }
  return stage;
}

/// 旧版进度 → FSRS 卡片（纯函数、确定性，可重复调用，结果相同）。
///
/// - 不改变到期时间：due 保持旧的 nextReviewAt，不会让一批词突然同时到期；
/// - stability 取旧版实际排定的间隔（next − last，至少为该阶段的间隔）：保持率 0.9 时
///   FSRS 的间隔约等于 stability，所以迁移后的节奏与旧版衔接；
/// - difficulty 从 5 起，遗忘越多、错题比例越高越难，阶段越高越容易。
fsrs.Card legacyCard({
  required int stage,
  required bool slashed,
  required DateTime firstLearnedAt,
  required DateTime lastReviewedAt,
  required DateTime nextReviewAt,
  int correctCount = 0,
  int wrongCount = 0,
  int lapses = 0,
}) {
  final last = lastReviewedAt.toUtc();
  final due = nextReviewAt.toUtc();
  final id = firstLearnedAt.millisecondsSinceEpoch;
  if (slashed) {
    return fsrs.Card(
      cardId: id,
      state: fsrs.State.review,
      stability: _slashDays.toDouble(),
      difficulty: 1,
      due: due,
      lastReview: last,
    );
  }
  final s = stage.clamp(0, kMaxStage);
  final answers = correctCount + wrongCount;
  final wrongRatio = answers == 0 ? 0.0 : wrongCount / answers;
  final difficulty = (5.0 + 1.0 * lapses + 2.0 * wrongRatio - 0.3 * s).clamp(1.0, 10.0);
  if (s == 0) {
    // 刚接触 / 刚遗忘：进入重学阶段，到期后按 FSRS 重学步骤继续
    return fsrs.Card(
      cardId: id,
      state: fsrs.State.relearning,
      step: 0,
      stability: 0.5,
      difficulty: difficulty,
      due: due,
      lastReview: last,
    );
  }
  final scheduledDays = due.difference(last).inMinutes / (60 * 24);
  final stability = math.max(scheduledDays, legacyIntervals[s].inDays.toDouble());
  return fsrs.Card(
    cardId: id,
    state: fsrs.State.review,
    stability: stability,
    difficulty: difficulty,
    due: due,
    lastReview: last,
  );
}

/// 卡片序列化（Hive / JSON / 云同步往返后数字可能变成 int，这里统一成 double）。
Map<String, dynamic> cardToJson(fsrs.Card c) => c.toMap();

fsrs.Card cardFromJson(Map<dynamic, dynamic> m) {
  double? d(Object? v) => (v as num?)?.toDouble();
  return fsrs.Card(
    cardId: (m['cardId'] as num).toInt(),
    state: fsrs.State.fromValue((m['state'] as num).toInt()),
    step: (m['step'] as num?)?.toInt(),
    stability: d(m['stability']),
    difficulty: d(m['difficulty']),
    due: DateTime.parse(m['due'] as String).toUtc(),
    lastReview: m['lastReview'] == null ? null : DateTime.parse(m['lastReview'] as String).toUtc(),
  );
}

class SrsEngine {
  SrsEngine({double desiredRetention = 0.9, bool enableFuzzing = true})
      : desiredRetention = desiredRetention.clamp(0.7, 0.97),
        _scheduler = fsrs.Scheduler(
          desiredRetention: desiredRetention.clamp(0.7, 0.97),
          // 学习 / 重学步骤：10 分钟后再见一次（会话内已反复检验过）
          learningSteps: const [Duration(minutes: 10)],
          relearningSteps: const [Duration(minutes: 10)],
          enableFuzzing: enableFuzzing, // 轻微随机化间隔，避免同一天扎堆到期
        );

  final double desiredRetention;
  final fsrs.Scheduler _scheduler;

  /// 新词首次学习完成后生成进度。
  UserProgress learnNew(String wordId, RecallResult result, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final fresh = fsrs.Card(cardId: t.millisecondsSinceEpoch, due: t.toUtc());
    final card = _review(fresh, result, t);
    return UserProgress(
      wordId: wordId,
      stage: stageForStability(card.stability),
      firstLearnedAt: t,
      lastReviewedAt: t,
      nextReviewAt: card.due.toLocal(),
      correctCount: result == RecallResult.forgot ? 0 : 1,
      wrongCount: result == RecallResult.forgot || result == RecallResult.hard ? 1 : 0,
      card: card,
    );
  }

  /// 复习一次后更新进度。
  UserProgress review(UserProgress p, RecallResult result, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final card = _review(p.card, result, t);
    final forgot = result == RecallResult.forgot;
    return p.copyWith(
      stage: stageForStability(card.stability),
      lastReviewedAt: t,
      nextReviewAt: card.due.toLocal(),
      correctCount: forgot ? p.correctCount : p.correctCount + 1,
      wrongCount: forgot || result == RecallResult.hard ? p.wrongCount + 1 : p.wrongCount,
      lapses: forgot && p.card.state == fsrs.State.review ? p.lapses + 1 : p.lapses,
      card: card,
    );
  }

  /// 「斩」：标记为已掌握。
  UserProgress slash(String wordId, UserProgress? p, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final due = t.add(const Duration(days: _slashDays));
    final base = p ?? UserProgress(wordId: wordId, firstLearnedAt: t, lastReviewedAt: t, nextReviewAt: due);
    return base.copyWith(
      stage: kMaxStage,
      slashed: true,
      lastReviewedAt: t,
      nextReviewAt: due,
      card: base.card.copyWith(
        state: fsrs.State.review,
        stability: _slashDays.toDouble(),
        difficulty: 1,
        due: due.toUtc(),
        lastReview: t.toUtc(),
      ),
    );
  }

  /// 当前记忆概率（0~1）。
  double retrievability(UserProgress p, {DateTime? now}) =>
      _scheduler.getCardRetrievability(p.card, currentDateTime: (now ?? DateTime.now()).toUtc());

  fsrs.Card _review(fsrs.Card card, RecallResult result, DateTime now) {
    final r = _scheduler.reviewCard(card, result.rating, reviewDateTime: now.toUtc()).card;
    return r.copyWith(due: alignDue(r.due, from: now).toUtc());
  }

  /// 间隔 ≥ 1 天时对齐到到期日当地 04:00；短间隔（学习步骤）原样返回。
  static DateTime alignDue(DateTime dueUtc, {required DateTime from}) {
    final local = dueUtc.toLocal();
    if (local.difference(from) < const Duration(hours: 20)) return dueUtc;
    return DateTime(local.year, local.month, local.day, 4);
  }
}

/// 未来 [days] 天每天到期的单词数（第 0 天含已逾期）。按本地日期计算。
List<int> reviewForecast(Iterable<UserProgress> progress, {DateTime? now, int days = 7}) {
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final out = List<int>.filled(days, 0);
  for (final p in progress) {
    if (p.slashed) continue;
    final due = p.nextReviewAt.toLocal();
    final d = DateTime(due.year, due.month, due.day).difference(today).inDays;
    final i = d < 0 ? 0 : d;
    if (i < days) out[i]++;
  }
  return out;
}
