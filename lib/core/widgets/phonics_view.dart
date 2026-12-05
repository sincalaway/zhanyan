/// 自然拼读拆解视图：把单词按音节着色展示，并列出命中的拼读规则。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart';
import '../theme/app_theme.dart';

class PhonicsView extends ConsumerWidget {
  const PhonicsView({super.key, required this.word, this.showRules = true});
  final String word;
  final bool showRules;

  static const _colors = [AppColors.primary, AppColors.warm, AppColors.success, Color(0xFF8E44AD)];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chunks = ref.read(phonicsProvider).analyze(word);
    final rules = <String>{for (final c in chunks) ...c.rules};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < chunks.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  final s = ref.read(settingsProvider);
                  ref.read(audioServiceProvider).speakText(chunks[i].text, s.accent, rate: 0.35);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: _colors[i % _colors.length].withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    chunks[i].text,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: _colors[i % _colors.length],
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (showRules && rules.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final r in rules)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('• ', style: TextStyle(color: AppColors.primary)),
                  Expanded(child: Text(r, style: Theme.of(context).textTheme.bodySmall)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
