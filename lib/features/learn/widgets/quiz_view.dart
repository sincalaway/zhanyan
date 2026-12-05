/// 检验题视图：五种学习模式。
///
/// | 模式     | 题干                     | 作答方式           |
/// |----------|--------------------------|--------------------|
/// | 看图选义 | 大图 + 单词               | 4 选 1 中文释义     |
/// | 听音选义 | 自动播放发音（可重播）     | 4 选 1 中文释义     |
/// | 例句填空 | 挖空例句 + 译文            | 4 选 1 英文单词     |
/// | 看义选图 | 中文释义 + 单词            | 4 选 1 图片（2×2）  |
/// | 拼写     | 图 + 释义 + 发音           | 键盘输入，可提示字母 |
///
/// 作答后即时反馈（绿对红错 + 正确答案高亮），0.8 秒后回调 [onAnswer]。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/word.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../learn_session.dart';

class QuizView extends ConsumerStatefulWidget {
  const QuizView({super.key, required this.step, required this.onAnswer});
  final SessionStep step;
  final ValueChanged<bool> onAnswer;

  @override
  ConsumerState<QuizView> createState() => _QuizViewState();
}

class _QuizViewState extends ConsumerState<QuizView> {
  String? _selectedId;
  bool _locked = false;
  final _spellCtrl = TextEditingController();
  int _hintLetters = 0;
  bool? _spellCorrect;

  Word get word => widget.step.word;
  QuizMode get mode => widget.step.mode!;

  @override
  void initState() {
    super.initState();
    if (mode == QuizMode.audioToMeaning || mode == QuizMode.spelling) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _speak());
    }
  }

  @override
  void dispose() {
    _spellCtrl.dispose();
    super.dispose();
  }

  void _speak() {
    final s = ref.read(settingsProvider);
    ref.read(audioServiceProvider).speakWord(word.word, s.accent, rate: s.speechRate);
  }

  void _choose(Word option) {
    if (_locked) return;
    final correct = option.id == word.id;
    setState(() {
      _selectedId = option.id;
      _locked = true;
    });
    if (ref.read(settingsProvider).autoPlay) _speak();
    Timer(Duration(milliseconds: correct ? 700 : 1200), () => widget.onAnswer(correct));
  }

  void _submitSpelling() {
    if (_locked) return;
    final correct = _spellCtrl.text.trim().toLowerCase() == word.word.toLowerCase();
    setState(() {
      _spellCorrect = correct;
      _locked = true;
    });
    _speak();
    Timer(Duration(milliseconds: correct ? 800 : 1600), () => widget.onAnswer(correct));
  }

  Color? _optionColor(Word o) {
    if (!_locked) return null;
    if (o.id == word.id) return AppColors.success;
    if (o.id == _selectedId) return AppColors.danger;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = ref.watch(settingsProvider.select((s) => s.accent));
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720;
      final prompt = _buildPrompt(theme, accent.label, word.phonetic(accent), c);
      final answers = _buildAnswers(theme, c);
      final header = Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Chip(
          avatar: const Icon(Icons.quiz_outlined, size: 18),
          label: Text(mode.label),
          visualDensity: VisualDensity.compact,
        ),
      );
      if (wide) {
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Expanded(child: Center(child: SingleChildScrollView(child: Column(children: [header, prompt])))),
              const SizedBox(width: 32),
              Expanded(child: Center(child: SingleChildScrollView(child: answers))),
            ],
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(children: [header, prompt, const SizedBox(height: 24), answers]),
      );
    });
  }

  Widget _buildPrompt(ThemeData theme, String accentLabel, String phonetic, BoxConstraints c) {
    // 手机上限制图片高度，保证选项尽量在首屏内
    final imgSize = (c.maxWidth >= 720 ? c.maxWidth * 0.32 : min(c.maxWidth * 0.6, c.maxHeight * 0.3)).clamp(140.0, 300.0);
    final wordLine = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(word.word, style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        SpeakButton(text: word.word),
      ],
    );
    switch (mode) {
      case QuizMode.imageToMeaning:
        return Column(children: [
          SizedBox(width: imgSize, height: imgSize, child: WordImage(word: word, size: imgSize)),
          const SizedBox(height: 16),
          wordLine,
          if (phonetic.isNotEmpty) Text(phonetic, style: TextStyle(color: theme.colorScheme.outline)),
        ]);
      case QuizMode.audioToMeaning:
        return Column(children: [
          const SizedBox(height: 24),
          InkWell(
            onTap: _speak,
            customBorder: const CircleBorder(),
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.primary.withValues(alpha: 0.1),
              ),
              child: const Icon(Icons.volume_up_rounded, size: 64, color: AppColors.primary),
            ),
          ),
          const SizedBox(height: 16),
          Text(_locked ? word.word : '听发音，选出正确的意思', style: theme.textTheme.titleMedium),
        ]);
      case QuizMode.cloze:
        return Column(children: [
          const SizedBox(height: 16),
          Text(word.exampleWithBlank ?? '',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(height: 1.6)),
          const SizedBox(height: 12),
          Text(word.exampleCn, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        ]);
      case QuizMode.meaningToImage:
        return Column(children: [
          const SizedBox(height: 16),
          wordLine,
          const SizedBox(height: 8),
          Text(word.meaning, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('选出对应的图片', style: TextStyle(color: theme.colorScheme.outline)),
        ]);
      case QuizMode.spelling:
        return Column(children: [
          SizedBox(width: imgSize * 0.8, height: imgSize * 0.8, child: WordImage(word: word, size: imgSize * 0.8)),
          const SizedBox(height: 16),
          Text(word.meaning, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          if (phonetic.isNotEmpty)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(phonetic, style: TextStyle(color: theme.colorScheme.outline)),
              IconButton(onPressed: _speak, icon: const Icon(Icons.volume_up_rounded, color: AppColors.primary)),
            ]),
        ]);
    }
  }

  Widget _buildAnswers(ThemeData theme, BoxConstraints c) {
    switch (mode) {
      case QuizMode.spelling:
        return _buildSpelling(theme);
      case QuizMode.meaningToImage:
        final size = ((c.maxWidth >= 720 ? c.maxWidth / 2 : c.maxWidth) - 72) / 2;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          alignment: WrapAlignment.center,
          children: [
            for (final o in widget.step.options)
              GestureDetector(
                onTap: () => _choose(o),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: _optionColor(o) ?? Colors.transparent, width: 4),
                  ),
                  child: SizedBox(
                    width: size.clamp(100.0, 200.0),
                    height: size.clamp(100.0, 200.0),
                    child: WordImage(word: o, size: size.clamp(100.0, 200.0), radius: 20),
                  ),
                ),
              ),
          ],
        );
      default:
        final showWord = mode == QuizMode.cloze;
        return Column(
          children: [
            for (final o in widget.step.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _OptionTile(
                  text: showWord ? o.word : o.shortMeaning,
                  sub: _locked && !showWord ? o.word : null,
                  color: _optionColor(o),
                  onTap: () => _choose(o),
                ),
              ),
          ],
        );
    }
  }

  Widget _buildSpelling(ThemeData theme) {
    final hint = word.word.substring(0, _hintLetters.clamp(0, word.word.length));
    final mask = hint + List.filled(word.word.length - hint.length, '_').join();
    return Column(
      children: [
        Text(mask.split('').join(' '),
            style: theme.textTheme.titleLarge?.copyWith(letterSpacing: 2, color: theme.colorScheme.outline)),
        const SizedBox(height: 16),
        TextField(
          controller: _spellCtrl,
          autofocus: true,
          enabled: !_locked,
          textAlign: TextAlign.center,
          autocorrect: false,
          enableSuggestions: false,
          style: theme.textTheme.headlineSmall,
          decoration: InputDecoration(
            hintText: '输入单词拼写',
            suffixIcon: _spellCorrect == null
                ? null
                : Icon(_spellCorrect! ? Icons.check_circle : Icons.cancel,
                    color: _spellCorrect! ? AppColors.success : AppColors.danger),
          ),
          onSubmitted: (_) => _submitSpelling(),
        ),
        if (_spellCorrect == false) ...[
          const SizedBox(height: 12),
          Text('正确拼写：${word.word}',
              style: theme.textTheme.titleMedium?.copyWith(color: AppColors.success)),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _locked || _hintLetters >= word.word.length - 1
                    ? null
                    : () => setState(() => _hintLetters++),
                icon: const Icon(Icons.lightbulb_outline),
                label: const Text('提示字母'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _locked ? null : _submitSpelling,
                child: const Text('确定'),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: _locked
              ? null
              : () {
                  _spellCtrl.text = '';
                  _submitSpelling();
                },
          child: const Text('我不会'),
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.text, required this.onTap, this.color, this.sub});
  final String text;
  final String? sub;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: color?.withValues(alpha: 0.12) ?? theme.cardTheme.color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color ?? theme.dividerColor.withValues(alpha: 0.4), width: color == null ? 1 : 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text, style: theme.textTheme.titleMedium?.copyWith(color: color)),
                    if (sub != null)
                      Text(sub!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline)),
                  ],
                ),
              ),
              if (color == AppColors.success) const Icon(Icons.check_circle, color: AppColors.success),
              if (color == AppColors.danger) const Icon(Icons.cancel, color: AppColors.danger),
            ],
          ),
        ),
      ),
    );
  }
}
