/// 背单词 / 复习会话控制器 —— 斩言「图背单词」闭环的核心业务逻辑。
///
/// ## 新词学习（SessionType.learn）
/// ```
///  ┌───────────── 每组 5 个词 ─────────────┐
///  │ ① 浏览：图片优先 → 点击揭晓单词释义     │  左右滑动切换；可「斩」掉太简单的词
///  │ ② 检验：对本组每个词出一道题（模式轮换）│  看图选义 / 听音选义 / 拼写 / 例句填空 / 看义选图
///  │ ③ 答错：立即回看单词卡 → 题目排到队尾   │  直到答对为止
///  └───────────────────────────────────────┘
///  全部答对 → 写入 FSRS 进度：一次答对 = Good / Easy（快）/ Hard（慢）；出过错 = Again（稍后再复习）
/// ```
///
/// ## 复习（SessionType.review）
/// 对所有到期单词直接出题：答对 → FSRS Good/Easy/Hard；首次答错 → Again（记遗忘），
/// 回看单词卡并在本轮内重新练习直到答对（重练不再重复扣分）。
///
/// 所有作答同时写入当日记录（正确率、学习量），驱动首页进度与统计页。
library;

import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/word.dart';
import '../../core/providers.dart';
import '../../core/services/srs_engine.dart';

enum SessionType { learn, review }

enum QuizMode {
  imageToMeaning('看图选义'),
  audioToMeaning('听音选义'),
  spelling('拼写'),
  cloze('例句填空'),
  meaningToImage('看义选图');

  const QuizMode(this.label);
  final String label;
}

enum SessionPhase { browse, quiz, done }

/// 队列中的一步：一道题，或一张「答错后回看」的单词卡。
class SessionStep {
  const SessionStep.quiz(this.word, this.mode, this.options) : isCard = false;
  const SessionStep.card(this.word)
      : isCard = true,
        mode = null,
        options = const [];

  final Word word;
  final bool isCard;
  final QuizMode? mode;

  /// 选择题选项（含正确答案，已打乱）。拼写题为空。
  final List<Word> options;
}

class LearnSessionState {
  const LearnSessionState({
    required this.type,
    required this.phase,
    required this.totalWords,
    this.browseGroup = const [],
    this.queue = const [],
    this.pending = const [],
    this.mistaken = const {},
    this.completed = const {},
    this.slashed = const {},
    this.correct = 0,
    this.wrong = 0,
  });

  final SessionType type;
  final SessionPhase phase;
  final int totalWords;

  /// 当前浏览组（仅 learn）。
  final List<Word> browseGroup;
  final List<SessionStep> queue;

  /// 尚未进入浏览的新词（仅 learn）。
  final List<Word> pending;
  final Set<String> mistaken;
  final Set<String> completed;
  final Set<String> slashed;
  final int correct;
  final int wrong;

  SessionStep? get current => queue.isEmpty ? null : queue.first;
  int get doneCount => completed.length + slashed.length;
  double get progress => totalWords == 0 ? 1 : doneCount / totalWords;
  double get accuracy => correct + wrong == 0 ? 0 : correct / (correct + wrong);

  LearnSessionState copyWith({
    SessionPhase? phase,
    List<Word>? browseGroup,
    List<SessionStep>? queue,
    List<Word>? pending,
    Set<String>? mistaken,
    Set<String>? completed,
    Set<String>? slashed,
    int? correct,
    int? wrong,
  }) =>
      LearnSessionState(
        type: type,
        totalWords: totalWords,
        phase: phase ?? this.phase,
        browseGroup: browseGroup ?? this.browseGroup,
        queue: queue ?? this.queue,
        pending: pending ?? this.pending,
        mistaken: mistaken ?? this.mistaken,
        completed: completed ?? this.completed,
        slashed: slashed ?? this.slashed,
        correct: correct ?? this.correct,
        wrong: wrong ?? this.wrong,
      );
}

class LearnSession extends Notifier<LearnSessionState> {
  LearnSession(this.type);

  final SessionType type;
  static const groupSize = 5;
  final _random = Random();
  int _modeCursor = 0;

  /// 干扰项候选池。
  late List<Word> _pool;

  @override
  LearnSessionState build() {
    // 用 read 而不是 watch：会话开始时对今日计划做快照，学习过程中计划变化不会打断会话。
    final plan = ref.read(todayPlanProvider);
    final book = ref.read(currentBookProvider);
    final content = ref.read(contentRepositoryProvider);
    _pool = {...book.words, ...content.allWords}.toList();

    if (type == SessionType.learn) {
      final words = plan.newWords;
      if (words.isEmpty) {
        return LearnSessionState(type: type, phase: SessionPhase.done, totalWords: 0);
      }
      final first = words.take(groupSize).toList();
      return LearnSessionState(
        type: type,
        phase: SessionPhase.browse,
        totalWords: words.length,
        browseGroup: first,
        pending: words.skip(groupSize).toList(),
      );
    }

    final words = [...plan.reviewWords]..shuffle(_random);
    if (words.isEmpty) {
      return LearnSessionState(type: type, phase: SessionPhase.done, totalWords: 0);
    }
    return LearnSessionState(
      type: type,
      phase: SessionPhase.quiz,
      totalWords: words.length,
      queue: words.map(_makeQuiz).toList(),
    );
  }

  // ───────────── 浏览阶段 ─────────────

  /// 浏览时点「不认识」：记为本轮出错（检验通过后也只会进入 stage 0）。
  void markUnknown(Word w) => state = state.copyWith(mistaken: {...state.mistaken, w.id});

  /// 斩！太简单，直接标记掌握，不进入检验。
  void slash(Word w) {
    ref.read(progressProvider.notifier).slash(w.id);
    final records = ref.read(recordsProvider.notifier);
    records.addSlashed();
    if (type == SessionType.learn) {
      records.addNewLearned();
    } else {
      records.addReviewed();
    }
    state = state.copyWith(
      slashed: {...state.slashed, w.id},
      queue: state.queue.where((s) => s.word.id != w.id).toList(),
    );
    if (state.phase == SessionPhase.quiz && state.queue.isEmpty) _advanceGroup();
  }

  /// 浏览完本组，开始检验。
  /// 当前题目出现的时间（用于判断「很快答对」→ Easy）。
  DateTime _stepStartedAt = DateTime.now();

  void startQuiz() {
    _stepStartedAt = DateTime.now();
    final group = state.browseGroup.where((w) => !state.slashed.contains(w.id)).toList()
      ..shuffle(_random);
    state = state.copyWith(phase: SessionPhase.quiz, queue: group.map(_makeQuiz).toList());
    if (state.queue.isEmpty) _advanceGroup();
  }

  // ───────────── 检验阶段 ─────────────

  /// 自动判分 → FSRS 评分：答错 / 新词本轮出过错 → Again（10 分钟后再见）；
  /// 一次答对但犹豫很久（≥ 10 秒）→ Hard；一次答对 → Good；3 秒内答对 → Easy。
  /// （复习词首次答错时已记 Again，之后重练答对不再重复记分。）
  @visibleForTesting
  static RecallResult recallFor({required bool wasMistaken, required Duration elapsed, required bool learning}) {
    if (wasMistaken) return learning ? RecallResult.forgot : RecallResult.hard;
    if (elapsed < const Duration(seconds: 3)) return RecallResult.easy;
    if (elapsed >= const Duration(seconds: 10)) return RecallResult.hard;
    return RecallResult.good;
  }

  /// 提交当前题目的作答结果。
  void answer(bool isCorrect) {
    final step = state.current;
    if (step == null || step.isCard) return;
    final w = step.word;
    final records = ref.read(recordsProvider.notifier);
    final progress = ref.read(progressProvider.notifier);
    records.addAnswer(correct: isCorrect);

    final rest = state.queue.sublist(1);
    final elapsed = DateTime.now().difference(_stepStartedAt);
    _stepStartedAt = DateTime.now();
    if (isCorrect) {
      final wasMistaken = state.mistaken.contains(w.id);
      final rating = recallFor(wasMistaken: wasMistaken, elapsed: elapsed, learning: type == SessionType.learn);
      if (type == SessionType.learn) {
        progress.learnNew(w.id, rating);
        records.addNewLearned();
      } else if (!wasMistaken) {
        progress.review(w.id, rating);
        records.addReviewed();
      }
      state = state.copyWith(
        queue: rest,
        completed: {...state.completed, w.id},
        correct: state.correct + 1,
      );
    } else {
      final firstMistake = !state.mistaken.contains(w.id);
      if (type == SessionType.review && firstMistake) {
        progress.review(w.id, RecallResult.forgot);
        records.addReviewed();
      }
      // 答错：立即回看单词卡，再把题目（换一种模式）排到队尾。
      state = state.copyWith(
        queue: [SessionStep.card(w), ...rest, _makeQuiz(w)],
        mistaken: {...state.mistaken, w.id},
        wrong: state.wrong + 1,
      );
    }
    if (state.queue.isEmpty) _advanceGroup();
  }

  /// 看完回看卡片，继续。
  void dismissCard() {
    if (state.current?.isCard != true) return;
    state = state.copyWith(queue: state.queue.sublist(1));
    if (state.queue.isEmpty) _advanceGroup();
  }

  void _advanceGroup() {
    if (type == SessionType.learn && state.pending.isNotEmpty) {
      state = state.copyWith(
        phase: SessionPhase.browse,
        browseGroup: state.pending.take(groupSize).toList(),
        pending: state.pending.skip(groupSize).toList(),
      );
    } else {
      state = state.copyWith(phase: SessionPhase.done);
    }
  }

  // ───────────── 出题 ─────────────

  SessionStep _makeQuiz(Word w) {
    final modes = <QuizMode>[
      if (w.emoji.isNotEmpty) QuizMode.imageToMeaning,
      QuizMode.audioToMeaning,
      if (w.exampleWithBlank != null) QuizMode.cloze,
      if (w.emoji.isNotEmpty) QuizMode.meaningToImage,
      QuizMode.spelling,
    ];
    final mode = modes[_modeCursor++ % modes.length];
    if (mode == QuizMode.spelling) return SessionStep.quiz(w, mode, const []);
    return SessionStep.quiz(w, mode, _options(w, mode));
  }

  /// 生成 3 个干扰项 + 正确答案。看义选图要求干扰项有不同配图；其余要求释义不同。
  List<Word> _options(Word w, QuizMode mode) {
    final candidates = _pool.where((o) {
      if (o.id == w.id) return false;
      if (mode == QuizMode.meaningToImage) return o.emoji.isNotEmpty && o.emoji != w.emoji;
      return o.shortMeaning != w.shortMeaning;
    }).toList()
      ..shuffle(_random);
    final seen = <String>{};
    final picked = <Word>[];
    for (final c in candidates) {
      final key = mode == QuizMode.meaningToImage ? c.emoji : c.shortMeaning;
      if (seen.add(key)) picked.add(c);
      if (picked.length == 3) break;
    }
    return [...picked, w]..shuffle(_random);
  }
}

final learnSessionProvider =
    NotifierProvider.autoDispose.family<LearnSession, LearnSessionState, SessionType>(
  LearnSession.new,
);
