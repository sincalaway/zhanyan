/// 全局状态（Riverpod）。
///
/// 数据流：
/// ```
///  Hive(LocalStore) ──► Notifier(内存状态) ──► 派生 Provider(今日计划/统计/成就) ──► UI
///        ▲                    │
///        └──── 写回持久化 ◄────┘
/// ```
/// 所有 Notifier 在修改状态的同时同步写入 Hive，保证离线与重启后数据一致。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import 'models/accent.dart';
import 'models/app_settings.dart';
import 'models/daily_record.dart';
import 'models/review_plan.dart';
import 'models/sync_meta.dart';
import 'models/user_progress.dart';
import 'models/word.dart';
import 'models/word_book.dart';
import 'repositories/content_repository.dart';
import 'services/audio_service.dart';
import 'services/dictionary_service.dart';
import 'services/phonics_service.dart';
import 'services/illustration_service.dart';
import 'services/srs_engine.dart';
import 'storage/local_store.dart';
import 'utils/date_utils.dart';

// ───────────────────────── 基础依赖（在 main 中 override） ─────────────────────────

final localStoreProvider = Provider<LocalStore>((ref) => throw UnimplementedError());
final contentRepositoryProvider = Provider<ContentRepository>((ref) => throw UnimplementedError());

/// 单词插画（CozyLingo，按需下载 + 本机缓存）。
final illustrationServiceProvider = Provider<IllustrationService>((ref) => IllustrationService());

final audioServiceProvider = Provider<AudioService>((ref) {
  final s = AudioService();
  ref.onDispose(s.dispose);
  return s;
});
/// 离线词典（任意单词查音标 / 释义）。
final dictionaryProvider = Provider<DictionaryService>((ref) => DictionaryService());

/// 查词：词书内（带配图 / 例句）优先，其次离线词典；都没有时返回 null。
final resolveWordProvider = Provider<Future<({Word? word, DictEntry? entry})> Function(String)>((ref) {
  final lookup = ref.watch(wordLookupProvider);
  final dict = ref.watch(dictionaryProvider);
  return (raw) async {
    final w = lookup(raw);
    if (w != null) return (word: w, entry: null);
    final e = await dict.lookup(raw);
    return (word: e?.toWord(), entry: e);
  };
});

final srsEngineProvider = Provider<SrsEngine>(
    (ref) => SrsEngine(desiredRetention: ref.watch(settingsProvider.select((s) => s.desiredRetention))));
final phonicsProvider = Provider<PhonicsService>((ref) => const PhonicsService());

// ───────────────────────── 设置 ─────────────────────────

class SettingsNotifier extends Notifier<AppSettings> {
  static const _key = 'settings';

  @override
  AppSettings build() {
    final raw = ref.read(localStoreProvider).settings.get(_key);
    return raw is Map ? AppSettings.fromJson(raw) : const AppSettings();
  }

  void update(AppSettings Function(AppSettings s) fn) {
    state = fn(state);
    ref.read(localStoreProvider).settings.put(_key, state.toJson());
  }

  void setAccent(Accent a) => update((s) => s.copyWith(accent: a));
  void setDailyGoal(int g) => update((s) => s.copyWith(dailyGoal: g));
  void setCurrentBook(String id) => update((s) => s.copyWith(currentBookId: id));
  void setThemeMode(ThemeMode m) => update((s) => s.copyWith(themeMode: m));
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

// ───────────────────────── 词书（内置 + 自建） ─────────────────────────

class BooksNotifier extends Notifier<List<WordBook>> {
  static const _palette = ['#3A7BFD', '#FF9F43', '#10AC84', '#EE5253', '#5F27CD', '#0ABDE3'];

  @override
  List<WordBook> build() {
    final content = ref.read(contentRepositoryProvider);
    final box = ref.read(localStoreProvider).customBooks;
    final custom = box.values.whereType<Map>().map((m) => WordBook.fromJson(m)).where((b) => !b.isDeleted).toList();
    if (!custom.any((b) => b.id == WordBook.favoritesId)) {
      final fav = WordBook(
        id: WordBook.favoritesId,
        name: '生词本',
        category: '自建',
        description: '阅读与学习中收藏的单词',
        colorHex: '#FF9F43',
        isCustom: true,
        // 自动创建的空生词本用「最早」的时间戳，换新设备登录时云端已有的生词本总会胜出
        meta: SyncMeta(updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)),
      );
      custom.insert(0, fav);
      box.put(fav.id, fav.toJson());
    } else {
      custom.sort((a, b) => a.id == WordBook.favoritesId ? -1 : (b.id == WordBook.favoritesId ? 1 : 0));
    }
    return [...content.builtinBooks, ...custom];
  }

  WordBook? byId(String id) {
    for (final b in state) {
      if (b.id == id) return b;
    }
    return null;
  }

  void _save(WordBook changed) {
    final book = changed.touched();
    ref.read(localStoreProvider).customBooks.put(book.id, book.toJson());
    state = [for (final b in state) b.id == book.id ? book : b];
  }

  /// 新建自建词书，返回 id。
  String createBook(String name, {String description = ''}) {
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final count = state.where((b) => b.isCustom).length;
    final book = WordBook(
      id: id,
      name: name,
      category: '自建',
      description: description,
      colorHex: _palette[count % _palette.length],
      isCustom: true,
    );
    ref.read(localStoreProvider).customBooks.put(id, book.toJson());
    state = [...state, book];
    return id;
  }

  void deleteBook(String id) {
    if (id == WordBook.favoritesId) return;
    final book = byId(id);
    // 软删除：保留墓碑记录，同步时把删除传播到其它设备
    if (book != null) ref.read(localStoreProvider).customBooks.put(id, book.touched(deleted: true).toJson());
    state = state.where((b) => b.id != id).toList();
  }

  void addWords(String bookId, List<Word> words) {
    final book = byId(bookId);
    if (book == null || !book.isCustom) return;
    final existing = book.words.map((w) => w.id).toSet();
    final merged = [...book.words, ...words.where((w) => existing.add(w.id))];
    _save(book.copyWith(words: merged));
  }

  void removeWord(String bookId, String wordId) {
    final book = byId(bookId);
    if (book == null || !book.isCustom) return;
    _save(book.copyWith(words: book.words.where((w) => w.id != wordId).toList()));
  }

  bool isFavorite(String wordId) =>
      byId(WordBook.favoritesId)?.words.any((w) => w.id == wordId) ?? false;

  /// 加入/移出生词本，返回操作后是否在生词本中。
  bool toggleFavorite(Word word) {
    if (isFavorite(word.id)) {
      removeWord(WordBook.favoritesId, word.id);
      return false;
    }
    addWords(WordBook.favoritesId, [word]);
    return true;
  }

  /// 导入词表文本，每行一个词，支持以下格式：
  /// `apple`、`apple 苹果`、`apple,苹果`、`apple|n. 苹果`、`apple\t苹果`。
  /// 内置词库已有的单词会自动补全音标、例句和配图。返回成功导入数量。
  int importText(String bookId, String text) {
    final content = ref.read(contentRepositoryProvider);
    final words = <Word>[];
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final m = RegExp(r"^([A-Za-z][A-Za-z'\- ]*?[A-Za-z]|[A-Za-z])\s*(?:[,，|\t:：]\s*|\s+|$)(.*)$")
          .firstMatch(line);
      if (m == null) continue;
      final spelling = m.group(1)!.trim();
      final meaning = (m.group(2) ?? '').trim();
      final known = content.lookup(spelling);
      if (known != null && known.id == spelling.toLowerCase()) {
        words.add(meaning.isEmpty ? known : known.copyWith(meaning: meaning));
      } else {
        words.add(Word(word: spelling, meaning: meaning.isEmpty ? '（待补充释义）' : meaning));
      }
    }
    addWords(bookId, words);
    return words.length;
  }
}

final booksProvider = NotifierProvider<BooksNotifier, List<WordBook>>(BooksNotifier.new);

final currentBookProvider = Provider<WordBook>((ref) {
  final id = ref.watch(settingsProvider.select((s) => s.currentBookId));
  final books = ref.watch(booksProvider);
  return books.firstWhere((b) => b.id == id, orElse: () => books.first);
});

/// 按 id 查找任意单词（内置词典 + 自建词书）。
final wordLookupProvider = Provider<Word? Function(String id)>((ref) {
  final content = ref.watch(contentRepositoryProvider);
  final books = ref.watch(booksProvider);
  final custom = <String, Word>{
    for (final b in books.where((b) => b.isCustom))
      for (final w in b.words) w.id: w,
  };
  return (id) => content.lookup(id) ?? custom[id.toLowerCase()];
});

// ───────────────────────── 学习进度 ─────────────────────────

class ProgressNotifier extends Notifier<Map<String, UserProgress>> {
  @override
  Map<String, UserProgress> build() {
    final store = ref.read(localStoreProvider);
    migrateProgressToFsrs(store.progress, store.meta);
    return {
      for (final v in store.progress.values.whereType<Map>())
        if (v['is_deleted'] != true) (v['wordId'] as String): UserProgress.fromJson(v),
    };
  }

  SrsEngine get _srs => ref.read(srsEngineProvider);

  void _put(UserProgress changed) {
    final p = changed.touched();
    ref.read(localStoreProvider).progress.put(p.wordId, p.toJson());
    state = {...state, p.wordId: p};
  }

  /// 新词学习完成（通过检验）。
  void learnNew(String wordId, RecallResult r) {
    final existing = state[wordId];
    _put(existing == null ? _srs.learnNew(wordId, r) : _srs.review(existing, r));
  }

  /// 复习作答。
  void review(String wordId, RecallResult r) {
    final p = state[wordId];
    _put(p == null ? _srs.learnNew(wordId, r) : _srs.review(p, r));
  }

  /// 斩！标记为已掌握。
  void slash(String wordId) => _put(_srs.slash(wordId, state[wordId]));

  /// 取消斩 / 重新学习。
  void reset(String wordId) {
    final p = state[wordId];
    if (p != null) ref.read(localStoreProvider).progress.put(wordId, p.touched(deleted: true).toJson());
    state = {...state}..remove(wordId);
  }

  void clearAll() => state = {};
}

/// 把旧版（九档艾宾浩斯）进度一次性写成带 FSRS 卡片的格式。
///
/// 换算是确定性的（见 `legacyCard`），不刷新 updated_at：本机与其它设备各自迁移得到同样的结果，
/// 不会因此产生同步冲突。可重入：已有 `fsrs` 字段的记录跳过，中途中断下次继续。
/// 返回本次迁移的条数。
int migrateProgressToFsrs(Box progress, Box meta) {
  if (meta.get(kFsrsMigratedKey) == true) return 0;
  var n = 0;
  for (final key in progress.keys.toList()) {
    final v = progress.get(key);
    if (v is! Map || v['fsrs'] is Map) continue;
    progress.put(key, UserProgress.fromJson(v).toJson());
    n++;
  }
  meta.put(kFsrsMigratedKey, true);
  return n;
}

const kFsrsMigratedKey = 'fsrs_migrated_v1';

/// 复习预测：今天（含逾期）起 7 天每天到期的单词数。
final reviewForecastProvider = Provider<List<int>>((ref) => reviewForecast(ref.watch(progressProvider).values));

final progressProvider =
    NotifierProvider<ProgressNotifier, Map<String, UserProgress>>(ProgressNotifier.new);

WordStatus statusOf(Map<String, UserProgress> progress, String wordId) =>
    progress[wordId]?.status ?? WordStatus.newWord;

// ───────────────────────── 每日记录 ─────────────────────────

class RecordsNotifier extends Notifier<Map<String, DailyRecord>> {
  @override
  Map<String, DailyRecord> build() {
    final box = ref.read(localStoreProvider).records;
    return {
      for (final v in box.values.whereType<Map>())
        if (v['is_deleted'] != true) (v['date'] as String): DailyRecord.fromJson(v),
    };
  }

  DailyRecord get today => state[todayKey()] ?? DailyRecord(date: todayKey());

  void updateToday(DailyRecord Function(DailyRecord r) fn) {
    final r = fn(today).touched();
    ref.read(localStoreProvider).records.put(r.date, r.toJson());
    state = {...state, r.date: r};
  }

  void addAnswer({required bool correct}) => updateToday(
      (r) => correct ? r.copyWith(correct: r.correct + 1) : r.copyWith(wrong: r.wrong + 1));
  void addNewLearned([int n = 1]) => updateToday((r) => r.copyWith(newLearned: r.newLearned + n));
  void addReviewed([int n = 1]) => updateToday((r) => r.copyWith(reviewed: r.reviewed + n));
  void addSlashed() => updateToday((r) => r.copyWith(slashed: r.slashed + 1));
  void addSeconds(int s) => updateToday((r) => r.copyWith(seconds: r.seconds + s));
  void addSpeaking() => updateToday((r) => r.copyWith(speaking: r.speaking + 1));
  void markArticleRead(String id) => updateToday((r) =>
      r.articlesRead.contains(id) ? r : r.copyWith(articlesRead: [...r.articlesRead, id]));

  void clearAll() => state = {};
}

final recordsProvider =
    NotifierProvider<RecordsNotifier, Map<String, DailyRecord>>(RecordsNotifier.new);

// ───────────────────────── 今日计划 ─────────────────────────

/// 今日计划：新词来自当前词书中未学的词；复习词来自所有已到期的词。
final todayPlanProvider = Provider<ReviewPlan>((ref) {
  final settings = ref.watch(settingsProvider);
  final book = ref.watch(currentBookProvider);
  final progress = ref.watch(progressProvider);
  final records = ref.watch(recordsProvider);
  final lookup = ref.watch(wordLookupProvider);
  final today = records[todayKey()] ?? DailyRecord(date: todayKey());
  final now = DateTime.now();

  final remainingNew = (settings.dailyGoal - today.newLearned).clamp(0, settings.dailyGoal);
  final newWords = book.words.where((w) => !progress.containsKey(w.id)).take(remainingNew).toList();

  final due = progress.values.where((p) => p.isDue(now)).toList()
    ..sort((a, b) => a.nextReviewAt.compareTo(b.nextReviewAt));
  final reviewWords = due.map((p) => lookup(p.wordId)).whereType<Word>().toList();

  return ReviewPlan(
    newWords: newWords,
    reviewWords: reviewWords,
    dailyGoal: settings.dailyGoal,
    learnedToday: today.newLearned,
    reviewedToday: today.reviewed,
  );
});

// ───────────────────────── 统计 & 成就 ─────────────────────────

class StudyStats {
  const StudyStats({
    required this.statusCount,
    required this.streak,
    required this.longestStreak,
    required this.checkedDays,
    required this.totalSeconds,
    required this.totalSpeaking,
    required this.totalArticles,
    required this.totalSlashed,
    required this.totalCorrect,
    required this.totalWrong,
  });

  final Map<WordStatus, int> statusCount;
  final int streak;
  final int longestStreak;
  final Set<String> checkedDays;
  final int totalSeconds;
  final int totalSpeaking;
  final int totalArticles;
  final int totalSlashed;
  final int totalCorrect;
  final int totalWrong;

  int get learned =>
      statusCount.entries.where((e) => e.key != WordStatus.newWord).fold(0, (s, e) => s + e.value);
  int get mastered => statusCount[WordStatus.mastered] ?? 0;
  double get masteryRate => learned == 0 ? 0 : mastered / learned;
  double get accuracy =>
      totalCorrect + totalWrong == 0 ? 0 : totalCorrect / (totalCorrect + totalWrong);
}

final statsProvider = Provider<StudyStats>((ref) {
  final progress = ref.watch(progressProvider);
  final records = ref.watch(recordsProvider);
  final count = {for (final s in WordStatus.values) s: 0};
  for (final p in progress.values) {
    count[p.status] = count[p.status]! + 1;
  }
  final days = records.values.where((r) => r.checkedIn).map((r) => r.date).toSet();
  final articles = <String>{for (final r in records.values) ...r.articlesRead};
  return StudyStats(
    statusCount: count,
    streak: calcStreak(days),
    longestStreak: calcLongestStreak(days),
    checkedDays: days,
    totalSeconds: records.values.fold(0, (s, r) => s + r.seconds),
    totalSpeaking: records.values.fold(0, (s, r) => s + r.speaking),
    totalArticles: articles.length,
    totalSlashed: progress.values.where((p) => p.slashed).length,
    totalCorrect: records.values.fold(0, (s, r) => s + r.correct),
    totalWrong: records.values.fold(0, (s, r) => s + r.wrong),
  );
});

class Achievement {
  const Achievement(this.emoji, this.title, this.description, this.current, this.target);
  final String emoji;
  final String title;
  final String description;
  final int current;
  final int target;
  bool get unlocked => current >= target;
  double get progress => (current / target).clamp(0, 1);
}

final achievementsProvider = Provider<List<Achievement>>((ref) {
  final s = ref.watch(statsProvider);
  final vocab = ref.watch(vocabTestResultProvider);
  return [
    Achievement('🌱', '初出茅庐', '学会第 1 个单词', s.learned, 1),
    Achievement('📗', '小有积累', '累计学习 50 个单词', s.learned, 50),
    Achievement('📚', '词汇达人', '累计学习 200 个单词', s.learned, 200),
    Achievement('⚔️', '斩词如麻', '斩掉 20 个单词', s.totalSlashed, 20),
    Achievement('🏆', '融会贯通', '掌握 50 个单词', s.mastered, 50),
    Achievement('🔥', '三天打鱼？不！', '连续打卡 3 天', s.longestStreak, 3),
    Achievement('🌟', '一周坚持', '连续打卡 7 天', s.longestStreak, 7),
    Achievement('👑', '月度学霸', '连续打卡 30 天', s.longestStreak, 30),
    Achievement('🎙️', '开口说', '完成 1 次口语跟读', s.totalSpeaking, 1),
    Achievement('🗣️', '口语达人', '完成 50 次口语跟读', s.totalSpeaking, 50),
    Achievement('📖', '书虫', '读完 5 篇文章', s.totalArticles, 5),
    Achievement('🧭', '知己知彼', '完成一次词汇量测试', vocab == null ? 0 : 1, 1),
  ];
});

// ───────────────────────── 词汇量测试结果 ─────────────────────────

class VocabTestResult {
  const VocabTestResult(this.estimate, this.date, this.recommendBookId);
  final int estimate;
  final DateTime date;
  final String recommendBookId;
}

class VocabTestNotifier extends Notifier<VocabTestResult?> {
  @override
  VocabTestResult? build() {
    final raw = ref.read(localStoreProvider).meta.get('vocab_test');
    if (raw is! Map) return null;
    return VocabTestResult(
      raw['estimate'] as int,
      DateTime.fromMillisecondsSinceEpoch(raw['date'] as int),
      raw['book'] as String,
    );
  }

  void save(VocabTestResult r) {
    ref.read(localStoreProvider).meta.put('vocab_test', {
      'estimate': r.estimate,
      'date': r.date.millisecondsSinceEpoch,
      'book': r.recommendBookId,
    });
    state = r;
  }

  void clear() => state = null;
}

final vocabTestResultProvider =
    NotifierProvider<VocabTestNotifier, VocabTestResult?>(VocabTestNotifier.new);
