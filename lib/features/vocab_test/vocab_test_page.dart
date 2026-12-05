/// 词汇量测试（约 3 分钟）。
///
/// ## 算法
/// 把词汇按难度分为 7 个层级（对应内置词书的 level 1~7），每层随机抽 3 词，
/// 共 21 题，每题 4 选 1 释义（另有「不认识」选项，避免瞎猜）。
///
/// 每层对应一段词汇量区间（累计上限）：
/// ```
/// L1 小学 800 | L2 初中/新概念 1600 | L3 高中 3500 | L4 四级 4500
/// L5 六级/考研 6000 | L6 雅思 7000 | L7 托福 9000
/// ```
/// 估算词汇量 = Σ(第 i 层正确率 × 第 i 层区间宽度)。
/// 推荐词书 = 第一个正确率低于 2/3 的层级所对应的词书（该层是用户的「最近发展区」）。
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/word.dart';
import '../../core/models/word_book.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

const _bandUpper = [800, 1600, 3500, 4500, 6000, 7000, 9000];
const _perLevel = 3;

class _Question {
  _Question(this.level, this.word, this.options);
  final int level;
  final Word word;
  final List<Word> options;
}

class VocabTestPage extends ConsumerStatefulWidget {
  const VocabTestPage({super.key});

  @override
  ConsumerState<VocabTestPage> createState() => _VocabTestPageState();
}

class _VocabTestPageState extends ConsumerState<VocabTestPage> {
  List<_Question>? _questions;
  int _index = 0;
  final _correctByLevel = <int, int>{};
  bool _started = false;
  VocabTestResult? _result;

  List<_Question> _build() {
    final rnd = Random();
    final books = ref.read(contentRepositoryProvider).builtinBooks;
    final all = [for (final b in books) ...b.words];
    final qs = <_Question>[];
    for (var level = 1; level <= 7; level++) {
      final pool = [for (final b in books.where((b) => b.level == level)) ...b.words]..shuffle(rnd);
      final used = <String>{};
      for (final w in pool) {
        if (!used.add(w.id)) continue;
        final distractors = (all.where((o) => o.id != w.id && o.shortMeaning != w.shortMeaning).toList()..shuffle(rnd))
            .take(3)
            .toList();
        qs.add(_Question(level, w, [...distractors, w]..shuffle(rnd)));
        if (used.length >= _perLevel) break;
      }
    }
    return qs;
  }

  void _answer(bool correct) {
    final q = _questions![_index];
    if (correct) _correctByLevel[q.level] = (_correctByLevel[q.level] ?? 0) + 1;
    if (_index < _questions!.length - 1) {
      setState(() => _index++);
    } else {
      _finish();
    }
  }

  void _finish() {
    final perLevel = <int, int>{};
    for (final q in _questions!) {
      perLevel[q.level] = (perLevel[q.level] ?? 0) + 1;
    }
    var estimate = 0.0;
    String? recommend;
    final books = ref.read(contentRepositoryProvider).builtinBooks;
    for (var level = 1; level <= 7; level++) {
      final total = perLevel[level] ?? 0;
      if (total == 0) continue;
      final acc = (_correctByLevel[level] ?? 0) / total;
      final width = _bandUpper[level - 1] - (level == 1 ? 0 : _bandUpper[level - 2]);
      estimate += acc * width;
      if (recommend == null && acc < 2 / 3) {
        recommend = books.firstWhere((b) => b.level == level, orElse: () => books.last).id;
      }
    }
    final result = VocabTestResult(
      (estimate / 50).round() * 50,
      DateTime.now(),
      recommend ?? books.firstWhere((b) => b.level == 7, orElse: () => books.last).id,
    );
    ref.read(vocabTestResultProvider.notifier).save(result);
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('词汇量测试')),
      body: ContentConstraint(
        maxWidth: 620,
        child: _result != null
            ? _ResultView(result: _result!, onRetry: _restart)
            : (!_started ? _intro() : _questionView()),
      ),
    );
  }

  void _restart() => setState(() {
        _questions = _build();
        _index = 0;
        _correctByLevel.clear();
        _result = null;
        _started = true;
      });

  Widget _intro() {
    final last = ref.watch(vocabTestResultProvider);
    return EmptyState(
      emoji: '🧭',
      title: '3 分钟测出你的词汇量',
      subtitle: '共 21 题，由易到难。不认识就选「不认识」，结果更准确。'
          '${last == null ? '' : '\n上次结果：约 ${last.estimate} 词'}',
      action: FilledButton(onPressed: _restart, child: const Text('开始测试')),
    );
  }

  Widget _questionView() {
    final q = _questions![_index];
    final theme = Theme.of(context);
    return ListView(
      key: ValueKey(_index),
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: (_index + 1) / _questions!.length, minHeight: 8),
              ),
            ),
            const SizedBox(width: 12),
            Text('${_index + 1}/${_questions!.length}'),
          ],
        ),
        const SizedBox(height: 40),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(q.word.word, style: theme.textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        Center(child: SpeakButton(text: q.word.word)),
        const SizedBox(height: 32),
        for (final o in q.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 20)),
              onPressed: () => _answer(o.id == q.word.id),
              child: Text(o.shortMeaning, style: theme.textTheme.titleMedium),
            ),
          ),
        TextButton(onPressed: () => _answer(false), child: const Text('不认识')),
      ],
    );
  }
}

class _ResultView extends ConsumerWidget {
  const _ResultView({required this.result, required this.onRetry});
  final VocabTestResult result;
  final VoidCallback onRetry;

  String _level(int n) {
    if (n < 1200) return '小学 / 初中入门';
    if (n < 2500) return '初中水平';
    if (n < 4000) return '高中水平';
    if (n < 5000) return '大学四级水平';
    if (n < 6500) return '六级 / 考研水平';
    if (n < 8000) return '雅思 6.5+ 水平';
    return '托福高分水平';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final WordBook book = books.firstWhere((b) => b.id == result.recommendBookId, orElse: () => books.first);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 24),
        const Center(child: Text('🎯', style: TextStyle(fontSize: 64))),
        const SizedBox(height: 12),
        const Center(child: Text('你的词汇量约为')),
        Center(
          child: Text('${result.estimate}',
              style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w900, color: AppColors.primary)),
        ),
        Center(child: Text(_level(result.estimate), style: Theme.of(context).textTheme.titleMedium)),
        const SizedBox(height: 28),
        SectionCard(
          title: '推荐词书',
          child: Row(
            children: [
              Expanded(child: Text('「${book.name}」\n${book.description}')),
              FilledButton(
                onPressed: () {
                  ref.read(settingsProvider.notifier).setCurrentBook(book.id);
                  context.go('/');
                },
                child: const Text('去学习'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton(onPressed: onRetry, child: const Text('再测一次')),
      ],
    );
  }
}
