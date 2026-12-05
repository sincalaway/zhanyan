/// 背单词 / 复习页面（沉浸式全屏）。
///
/// 根据会话阶段渲染：
/// - 浏览：PageView 左右滑动切词，点击图片揭晓；底部「不认识 / 认识 / 斩」；
/// - 检验：[QuizView]；答错后插入回看卡片；
/// - 完成：本次学习总结。
///
/// 页面停留时长在退出时计入当日学习时长。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/word.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'learn_session.dart';
import 'widgets/quiz_view.dart';
import 'widgets/word_card.dart';

class LearnPage extends ConsumerStatefulWidget {
  const LearnPage({super.key, required this.type});
  final SessionType type;

  @override
  ConsumerState<LearnPage> createState() => _LearnPageState();
}

class _LearnPageState extends ConsumerState<LearnPage> {
  final _startedAt = DateTime.now();
  late final RecordsNotifier _records;

  @override
  void initState() {
    super.initState();
    _records = ref.read(recordsProvider.notifier);
  }

  @override
  void dispose() {
    final secs = DateTime.now().difference(_startedAt).inSeconds;
    if (secs > 3) _records.addSeconds(secs);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = learnSessionProvider(widget.type);
    final s = ref.watch(provider);
    final ctrl = ref.read(provider.notifier);
    final title = widget.type == SessionType.learn ? '学新词' : '复习';

    Widget body;
    switch (s.phase) {
      case SessionPhase.browse:
        body = _BrowseView(
          key: ValueKey('browse_${s.browseGroup.first.id}'),
          words: s.browseGroup,
          slashed: s.slashed,
          onUnknown: ctrl.markUnknown,
          onSlash: ctrl.slash,
          onFinish: ctrl.startQuiz,
        );
      case SessionPhase.quiz:
        final step = s.current!;
        body = step.isCard
            ? _ReviewCard(
                key: ValueKey('card_${step.word.id}_${s.wrong}'),
                word: step.word,
                onContinue: ctrl.dismissCard,
                onSlash: () => ctrl.slash(step.word),
              )
            : QuizView(
                key: ValueKey('quiz_${step.word.id}_${s.correct}_${s.wrong}'),
                step: step,
                onAnswer: ctrl.answer,
              );
      case SessionPhase.done:
        body = _Summary(state: s);
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => context.pop()),
        bottom: s.phase == SessionPhase.done
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(28),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(value: s.progress, minHeight: 8),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text('${s.doneCount}/${s.totalWords}'),
                    ],
                  ),
                ),
              ),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: body),
      ),
    );
  }
}

// ───────────────────────── 浏览阶段 ─────────────────────────

class _BrowseView extends ConsumerStatefulWidget {
  const _BrowseView({
    super.key,
    required this.words,
    required this.slashed,
    required this.onUnknown,
    required this.onSlash,
    required this.onFinish,
  });
  final List<Word> words;
  final Set<String> slashed;
  final ValueChanged<Word> onUnknown;
  final ValueChanged<Word> onSlash;
  final VoidCallback onFinish;

  @override
  ConsumerState<_BrowseView> createState() => _BrowseViewState();
}

class _BrowseViewState extends ConsumerState<_BrowseView> {
  final _pager = PageController();
  final _revealed = <String>{};
  int _index = 0;

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  void _reveal(Word w) {
    setState(() => _revealed.add(w.id));
    final s = ref.read(settingsProvider);
    if (s.autoPlay) ref.read(audioServiceProvider).speakWord(w.word, s.accent, rate: s.speechRate);
  }

  void _next() {
    if (_index >= widget.words.length - 1) {
      widget.onFinish();
    } else {
      _pager.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.words[_index];
    final revealed = _revealed.contains(w.id);
    final isSlashed = widget.slashed.contains(w.id);
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _pager,
            itemCount: widget.words.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (_, i) {
              final word = widget.words[i];
              return Stack(
                children: [
                  WordCard(
                    word: word,
                    revealed: _revealed.contains(word.id),
                    onReveal: () => _reveal(word),
                  ),
                  if (widget.slashed.contains(word.id))
                    Positioned(
                      top: 12,
                      right: 20,
                      child: Transform.rotate(
                        angle: -0.3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          decoration: BoxDecoration(
                            border: Border.all(color: AppColors.danger, width: 3),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text('已斩',
                              style: TextStyle(
                                  color: AppColors.danger, fontSize: 20, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.words.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _index ? 20 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == _index ? AppColors.primary : AppColors.primary.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ),
        ContentConstraint(
          maxWidth: 640,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: !revealed && !isSlashed
                ? SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => _reveal(w),
                      icon: const Icon(Icons.visibility_rounded),
                      label: const Text('揭晓单词'),
                    ),
                  )
                : Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: isSlashed
                              ? null
                              : () {
                                  widget.onUnknown(w);
                                  _next();
                                },
                          child: const Text('不认识'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _next,
                          child: Text(_index == widget.words.length - 1 ? '开始检验' : '认识'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Tooltip(
                        message: '太简单，斩掉！不再安排复习',
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
                          onPressed: isSlashed
                              ? null
                              : () {
                                  widget.onSlash(w);
                                  _next();
                                },
                          child: const Text('斩'),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 答错回看 ─────────────────────────

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({super.key, required this.word, required this.onContinue, required this.onSlash});
  final Word word;
  final VoidCallback onContinue;
  final VoidCallback onSlash;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.danger.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text('答错了，再记一遍，稍后还会考到它 💪',
              style: TextStyle(color: AppColors.danger)),
        ),
        Expanded(child: WordCard(word: word, revealed: true)),
        ContentConstraint(
          maxWidth: 640,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Row(
              children: [
                Expanded(child: FilledButton(onPressed: onContinue, child: const Text('记住了，继续'))),
                const SizedBox(width: 10),
                OutlinedButton(onPressed: onSlash, child: const Text('斩')),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── 完成总结 ─────────────────────────

class _Summary extends ConsumerWidget {
  const _Summary({required this.state});
  final LearnSessionState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = ref.watch(todayPlanProvider);
    final stats = ref.watch(statsProvider);
    final isLearn = state.type == SessionType.learn;
    if (state.totalWords == 0) {
      return EmptyState(
        emoji: isLearn ? '🎉' : '✅',
        title: isLearn ? '今日新词已全部完成' : '暂时没有需要复习的单词',
        subtitle: isLearn ? '可以在设置里调高每日目标，或去复习、阅读' : '遗忘曲线会在合适的时间提醒你复习',
        action: FilledButton(onPressed: () => context.pop(), child: const Text('返回')),
      );
    }
    return ContentConstraint(
      maxWidth: 560,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 12),
          const Center(child: Text('🎉', style: TextStyle(fontSize: 72))),
          const SizedBox(height: 12),
          Center(
            child: Text(isLearn ? '本组新词学完啦！' : '复习完成！',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 6),
          Center(child: Text('已连续打卡 ${stats.streak} 天，继续保持')),
          const SizedBox(height: 24),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.1,
            children: [
              MetricTile(label: isLearn ? '学会' : '复习', value: '${state.completed.length}'),
              MetricTile(label: '斩掉', value: '${state.slashed.length}', color: AppColors.danger),
              MetricTile(
                label: '正确率',
                value: '${(state.accuracy * 100).round()}%',
                color: AppColors.success,
              ),
            ],
          ),
          const SizedBox(height: 28),
          if (plan.reviewWords.isNotEmpty)
            FilledButton.icon(
              onPressed: () => context.pushReplacement('/review'),
              icon: const Icon(Icons.replay_rounded),
              label: Text('去复习（${plan.reviewWords.length}）'),
            )
          else if (plan.newWords.isNotEmpty)
            FilledButton.icon(
              onPressed: () => context.pushReplacement('/learn'),
              icon: const Icon(Icons.add_rounded),
              label: Text('继续学新词（${plan.newWords.length}）'),
            ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: () => context.pop(), child: const Text('返回首页')),
        ],
      ),
    );
  }
}
