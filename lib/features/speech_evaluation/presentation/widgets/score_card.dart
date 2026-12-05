/// 评分结果卡片：大分数 + 准确度 / 流利度 / 完整度 + 识别结果 + 评测模式。
library;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/speech_evaluation_models.dart';

Color scoreColor(int s) => s >= 85 ? AppColors.success : (s >= 70 ? AppColors.fair : AppColors.danger);

class ScoreCard extends StatelessWidget {
  const ScoreCard({super.key, required this.result});
  final SpeechEvaluationResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final theme = Theme.of(context);
    final color = scoreColor(r.overall);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: r.overall.toDouble()),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => SizedBox(
                  width: 84,
                  height: 84,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: v / 100,
                          strokeWidth: 8,
                          color: color,
                          backgroundColor: color.withValues(alpha: 0.15),
                        ),
                      ),
                      Text('${v.round()}',
                          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: color, height: 1)),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.comment, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 10),
                    _Dim('准确度', r.accuracy),
                    _Dim('流利度', r.fluency),
                    _Dim('完整度', r.completeness),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (r.recognizedText.isNotEmpty)
            Text.rich(
              TextSpan(children: [
                TextSpan(text: '识别结果  ', style: TextStyle(color: theme.colorScheme.outline)),
                TextSpan(text: r.recognizedText),
              ]),
              style: theme.textTheme.bodySmall,
            ),
          if (r.weakTokens.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: '重点练习  ', style: TextStyle(color: theme.colorScheme.outline)),
                TextSpan(
                  text: r.weakTokens.map((t) => t.isMissing ? '${t.text}（漏读）' : t.text).join('、'),
                  style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600),
                ),
              ]),
              style: theme.textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(r.mode == EvaluationMode.online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                  size: 14, color: theme.colorScheme.outline),
              const SizedBox(width: 4),
              Text(
                r.mode == EvaluationMode.online ? '在线识别 · 本地评分' : '离线评测模式（设备端识别 + 本地简单评分）',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Dim extends StatelessWidget {
  const _Dim(this.label, this.value);
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    final c = scoreColor(value);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 44, child: Text(label, style: Theme.of(context).textTheme.labelSmall)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: value / 100,
                minHeight: 6,
                color: c,
                backgroundColor: c.withValues(alpha: 0.15),
              ),
            ),
          ),
          SizedBox(
            width: 30,
            child: Text('$value',
                textAlign: TextAlign.right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
          ),
        ],
      ),
    );
  }
}
