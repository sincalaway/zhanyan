/// 通用 UI 组件：响应式容器、配图、发音按钮、状态标签、统计小卡片等。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_progress.dart';
import '../models/word.dart';
import '../providers.dart';
import '../theme/app_theme.dart';

/// 平板/横屏判断：宽度 ≥ 720 视为宽屏布局。
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 720;

/// 限制内容最大宽度并居中，平板上阅读更舒适。
class ContentConstraint extends StatelessWidget {
  const ContentConstraint({super.key, required this.child, this.maxWidth = 760});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );
}

/// 单词配图（一词一图）。
///
/// 优先使用网络图片 [Word.imageUrl]；没有或加载失败时显示 emoji 插画 +
/// 按单词取色的柔和渐变背景，保证离线时依然「图文并茂」。
class WordImage extends StatelessWidget {
  const WordImage({super.key, required this.word, this.size = 220, this.radius = 28});
  final Word word;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palettes = dark ? AppColors.imagePalettesDark : AppColors.imagePalettes;
    final colors = palettes[word.id.hashCode.abs() % palettes.length];
    final fallback = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: word.emoji.isNotEmpty
          ? Text(word.emoji, style: TextStyle(fontSize: size * 0.45))
          : Text(
              word.word.isEmpty ? '?' : word.word[0].toUpperCase(),
              style: TextStyle(
                fontSize: size * 0.4,
                fontWeight: FontWeight.w800,
                color: AppColors.primary.withValues(alpha: 0.6),
              ),
            ),
    );
    if (word.imageUrl == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        word.imageUrl!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
        loadingBuilder: (c, child, p) => p == null ? child : fallback,
      ),
    );
  }
}

/// 发音按钮：单词走真人发音（离线回退 TTS），句子走 TTS。
class SpeakButton extends ConsumerWidget {
  const SpeakButton({
    super.key,
    required this.text,
    this.isSentence = false,
    this.size = 24,
    this.color,
  });
  final String text;
  final bool isSentence;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      tooltip: '发音',
      iconSize: size,
      color: color ?? AppColors.primary,
      icon: const Icon(Icons.volume_up_rounded),
      onPressed: () {
        final s = ref.read(settingsProvider);
        final audio = ref.read(audioServiceProvider);
        if (isSentence) {
          audio.speakText(text, s.accent, rate: s.speechRate);
        } else {
          audio.speakWord(text, s.accent, rate: s.speechRate);
        }
      },
    );
  }
}

/// 单词状态标签。
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final WordStatus status;

  static Color colorOf(WordStatus s) => switch (s) {
        WordStatus.newWord => Colors.grey,
        WordStatus.learning => AppColors.warm,
        WordStatus.familiar => AppColors.primary,
        WordStatus.mastered => AppColors.success,
      };

  @override
  Widget build(BuildContext context) {
    final c = colorOf(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(status.label, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// 带标题的圆角卡片区块。
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.trailing, required this.child, this.padding});
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding ?? const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(title!,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    if (trailing != null) trailing!,
                  ],
                ),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

/// 数值小卡片（统计用）。
class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.label, required this.value, this.color, this.icon});
  final String label;
  final String value;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) Icon(icon, color: c, size: 20),
            if (icon != null) const SizedBox(height: 6),
            Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c)),
            const SizedBox(height: 2),
            Text(label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// 空状态。
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.emoji, required this.title, this.subtitle, this.action});
  final String emoji;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emoji, style: const TextStyle(fontSize: 64)),
            const SizedBox(height: 16),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(subtitle!, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}

/// 斩言 Logo（白底圆角方块）。
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40, this.radius});
  final double size;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius ?? size * 0.24),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 2)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset('assets/images/logo.png', fit: BoxFit.cover),
    );
  }
}
