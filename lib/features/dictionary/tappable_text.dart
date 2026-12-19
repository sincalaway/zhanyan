/// 可点词的英文文本：句子里每个英文单词都能点，点后朗读该词并弹出
/// 音标 + 中文释义卡（与阅读页点词同一套 [showWordLookupSheet]）。
///
/// 用于单词卡例句、查词例句、跟读参考句、AI 对话回复等所有展示英文句子的地方。
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import 'word_result_view.dart';

/// 英文单词（含撇号 / 连字符，如 don't、well-known）。
final kEnglishWordPattern = RegExp(r"[A-Za-z][A-Za-z'’\-]*");

class TappableText extends ConsumerStatefulWidget {
  const TappableText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.highlight,
    this.highlightStyle,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  /// 需要高亮的目标词（含常见变形，如 -s / -ed / -ing），例如单词卡例句里的当前单词。
  final String? highlight;
  final TextStyle? highlightStyle;

  @override
  ConsumerState<TappableText> createState() => _TappableTextState();
}

class _TappableTextState extends ConsumerState<TappableText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _clear() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  RegExp? get _highlightRe {
    final w = widget.highlight?.trim();
    if (w == null || w.isEmpty) return null;
    final stem = w.length > 4 && w.endsWith('e') ? w.substring(0, w.length - 1) : w;
    return RegExp('^${RegExp.escape(stem)}[a-z]*\$', caseSensitive: false);
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final text = widget.text;
    final hl = _highlightRe;
    final hlStyle = widget.highlightStyle ?? const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final m in kEnglishWordPattern.allMatches(text)) {
      if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
      final token = m.group(0)!.replaceAll('’', "'");
      final clean = token.replaceAll(RegExp(r"['\-]+$"), '');
      final r = TapGestureRecognizer()..onTap = () => showWordLookupSheet(context, ref, clean, speak: true);
      _recognizers.add(r);
      spans.add(TextSpan(
        text: m.group(0),
        recognizer: r,
        mouseCursor: SystemMouseCursors.click,
        style: hl != null && hl.hasMatch(clean) ? hlStyle : null,
      ));
      last = m.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(style: widget.style, children: spans), textAlign: widget.textAlign);
  }
}
