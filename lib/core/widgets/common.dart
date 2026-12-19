/// 通用 UI 组件：响应式容器、配图、发音按钮、状态标签、统计小卡片等。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/accent.dart';
import '../models/user_progress.dart';
import '../services/audio_service.dart';
import '../services/illustration_service.dart';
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
    if (IllustrationService.isCozyLingo(word.imageUrl)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: _CozyIllustration(
          imageKey: IllustrationService.keyOf(word.imageUrl!),
          size: size > 120 ? IllustrationSize.full : IllustrationSize.thumb,
          fallback: fallback,
        ),
      );
    }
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

/// CozyLingo 插画：异步取字节（本机缓存优先），加载中 / 失败时显示 emoji 回退图。
class _CozyIllustration extends ConsumerStatefulWidget {
  const _CozyIllustration({required this.imageKey, required this.size, required this.fallback});
  final String imageKey;
  final IllustrationSize size;
  final Widget fallback;

  @override
  ConsumerState<_CozyIllustration> createState() => _CozyIllustrationState();
}

class _CozyIllustrationState extends ConsumerState<_CozyIllustration> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = ref.read(illustrationServiceProvider).load(widget.imageKey, widget.size);
  }

  @override
  void didUpdateWidget(covariant _CozyIllustration old) {
    super.didUpdateWidget(old);
    if (old.imageKey != widget.imageKey || old.size != widget.size) {
      _bytes = ref.read(illustrationServiceProvider).load(widget.imageKey, widget.size);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snap) {
          final data = snap.data;
          if (data == null) return widget.fallback;
          return Image.memory(
            data,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => widget.fallback,
          );
        },
      );
}

/// 发音按钮：单词走真人发音（离线回退 TTS），句子走 TTS。
class SpeakButton extends ConsumerWidget {
  const SpeakButton({
    super.key,
    required this.text,
    this.isSentence = false,
    this.size = 24,
    this.color,
    this.accent,
  });
  final String text;
  final bool isSentence;
  final double size;
  final Color? color;

  /// 指定口音；为 null 时使用设置中的发音偏好。
  final Accent? accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(audioServiceProvider);
    final c = color ?? AppColors.primary;
    return ValueListenableBuilder<SpeakState>(
      valueListenable: audio.state,
      builder: (context, st, _) {
        final loading = !isSentence && st.isFor(text, accent, SpeakPhase.loading);
        final playing = !isSentence && st.isFor(text, accent, SpeakPhase.playing);
        return IconButton(
          tooltip: '发音',
          iconSize: size,
          color: c,
          icon: loading
              ? SizedBox(
                  width: size * 0.8,
                  height: size * 0.8,
                  child: CircularProgressIndicator(strokeWidth: 2.2, color: c),
                )
              : AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  child: Icon(playing ? Icons.graphic_eq_rounded : Icons.volume_up_rounded,
                      key: ValueKey(playing)),
                ),
          onPressed: () {
            final s = ref.read(settingsProvider);
            if (isSentence) {
              audio.speakText(text, accent ?? s.accent, rate: s.speechRate);
            } else {
              audio.speakWord(text, accent ?? s.accent, rate: s.speechRate);
            }
          },
        );
      },
    );
  }
}

/// 英音 / 美音双发音：并排两个「英 /音标/ 🔊」「美 /音标/ 🔊」按钮。
///
/// 创建时自动预加载两种口音的真人发音，点击即播；加载中显示转圈，播放中显示声波图标。
class DualPronunciation extends ConsumerStatefulWidget {
  const DualPronunciation({super.key, required this.word, this.dense = false});
  final Word word;
  final bool dense;

  @override
  ConsumerState<DualPronunciation> createState() => _DualPronunciationState();
}

class _DualPronunciationState extends ConsumerState<DualPronunciation> {
  @override
  void initState() {
    super.initState();
    _preload();
  }

  @override
  void didUpdateWidget(covariant DualPronunciation old) {
    super.didUpdateWidget(old);
    if (old.word.word != widget.word.word) _preload();
  }

  void _preload() {
    final w = widget.word.word;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(audioServiceProvider).preloadWord(w);
    });
  }

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(audioServiceProvider);
    final w = widget.word;
    return ValueListenableBuilder<SpeakState>(
      valueListenable: audio.state,
      builder: (context, st, _) => Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final a in const [Accent.uk, Accent.us])
            _AccentChip(
              label: a == Accent.uk ? '英' : '美',
              phonetic: a == Accent.uk
                  ? (w.phoneticUk.isNotEmpty ? w.phoneticUk : w.phoneticUs)
                  : (w.phoneticUs.isNotEmpty ? w.phoneticUs : w.phoneticUk),
              loading: st.isFor(w.word, a, SpeakPhase.loading),
              playing: st.isFor(w.word, a, SpeakPhase.playing),
              dense: widget.dense,
              onTap: () {
                final s = ref.read(settingsProvider);
                audio.speakWord(w.word, a, rate: s.speechRate);
              },
            ),
        ],
      ),
    );
  }
}

class _AccentChip extends StatelessWidget {
  const _AccentChip({
    required this.label,
    required this.phonetic,
    required this.loading,
    required this.playing,
    required this.onTap,
    this.dense = false,
  });
  final String label;
  final String phonetic;
  final bool loading;
  final bool playing;
  final bool dense;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = loading || playing;
    final fg = active ? Colors.white : AppColors.primary;
    return Material(
      color: active ? AppColors.primary : AppColors.primary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 12, vertical: dense ? 5 : 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: dense ? 13 : 14)),
              if (phonetic.isNotEmpty) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Text(phonetic,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: active ? Colors.white : theme.colorScheme.onSurface, fontSize: dense ? 13 : 15)),
                ),
              ],
              const SizedBox(width: 6),
              SizedBox(
                width: 18,
                height: 18,
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(2),
                        child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                      )
                    : Icon(playing ? Icons.graphic_eq_rounded : Icons.volume_up_rounded, size: 18, color: fg),
              ),
            ],
          ),
        ),
      ),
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
