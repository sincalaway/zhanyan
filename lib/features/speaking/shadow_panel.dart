/// 影子跟读面板（可复用于单词、例句、文章句子）。
///
/// 流程：听原音 → 点击录音 → 说完自动结束（或再点一次结束）→ 评分。
/// - 有语音识别：按识别结果对齐打分；
/// - 无语音识别（模拟器 / 无权限 / 离线引擎缺失）：模拟评分，同样可无限次练习。
/// 评分结果中，得分 < 70 的单词/音节标红，70~85 标黄，≥ 85 标绿。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/services/speech_service.dart';
import '../../core/theme/app_theme.dart';

class ShadowPanel extends ConsumerStatefulWidget {
  const ShadowPanel({super.key, required this.reference, this.translation});

  /// 跟读的参考文本（单词或句子）。
  final String reference;
  final String? translation;

  @override
  ConsumerState<ShadowPanel> createState() => _ShadowPanelState();
}

class _ShadowPanelState extends ConsumerState<ShadowPanel> {
  bool _recording = false;
  bool _assessing = false;
  DateTime? _startAt;
  Future<String?>? _listen;
  Timer? _autoStop;
  AssessmentResult? _result;
  int _attempts = 0;

  late final SpeechCaptureService _speech;

  bool get _isWord => !widget.reference.trim().contains(' ');

  @override
  void initState() {
    super.initState();
    _speech = ref.read(speechCaptureProvider);
  }

  @override
  void dispose() {
    _autoStop?.cancel();
    if (_recording) _speech.stop();
    super.dispose();
  }

  void _playOriginal() {
    final s = ref.read(settingsProvider);
    final audio = ref.read(audioServiceProvider);
    if (_isWord) {
      audio.speakWord(widget.reference, s.accent, rate: s.speechRate);
    } else {
      audio.speakText(widget.reference, s.accent, rate: s.speechRate);
    }
  }

  Future<void> _start() async {
    await ref.read(audioServiceProvider).stop();
    setState(() {
      _recording = true;
      _result = null;
    });
    _startAt = DateTime.now();
    final accent = ref.read(settingsProvider).accent;
    _listen = _speech.listen(localeId: accent.locale.replaceAll('-', '_'));
    final words = widget.reference.split(' ').length;
    _autoStop = Timer(Duration(seconds: max(5, (words * 1.2).ceil() + 3)), _stop);
    // 识别引擎检测到停顿自动结束时，直接出分。
    _listen!.then((text) {
      if (_recording && text != null) _finish(text);
    });
  }

  Future<void> _stop() async {
    if (!_recording) return;
    await _speech.stop();
    final text = await (_listen ?? Future.value(null))
        .timeout(const Duration(milliseconds: 1500), onTimeout: () => null);
    await _finish(text);
  }

  Future<void> _finish(String? recognized) async {
    if (!_recording) return;
    _autoStop?.cancel();
    final duration = DateTime.now().difference(_startAt ?? DateTime.now());
    setState(() {
      _recording = false;
      _assessing = true;
    });
    final result = await ref.read(assessorProvider).assess(
          reference: widget.reference,
          recognized: recognized,
          duration: duration,
        );
    ref.read(recordsProvider.notifier).addSpeaking();
    if (!mounted) return;
    setState(() {
      _assessing = false;
      _result = result;
      _attempts++;
    });
  }

  Color _tokenColor(ScoredToken t) =>
      t.isWeak ? AppColors.danger : (t.isFair ? AppColors.fair : AppColors.success);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _result;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 参考文本（有结果时按得分着色）
        Center(
          child: r == null
              ? (_isWord
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(widget.reference,
                          style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                    )
                  : Text(widget.reference,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.5)))
              : Wrap(
                  alignment: WrapAlignment.center,
                  spacing: _isWord ? 2 : 6,
                  runSpacing: 4,
                  children: [
                    for (final t in r.tokens)
                      Tooltip(
                        message: '${t.score} 分',
                        child: Text(
                          t.text,
                          style: (_isWord ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge)
                              ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: _tokenColor(t),
                            decoration: t.isWeak ? TextDecoration.underline : null,
                            decorationColor: AppColors.danger,
                          ),
                        ),
                      ),
                  ],
                ),
        ),
        if (widget.translation != null && widget.translation!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(widget.translation!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: 20),
        if (r != null) _ScoreBoard(result: r),
        if (_assessing) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _RoundButton(icon: Icons.volume_up_rounded, label: '听原音', onTap: _recording ? null : _playOriginal),
            GestureDetector(
              onTap: _assessing ? null : (_recording ? _stop : _start),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: _recording ? 92 : 80,
                height: _recording ? 92 : 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _recording ? AppColors.danger : AppColors.primary,
                  boxShadow: [
                    BoxShadow(
                      color: (_recording ? AppColors.danger : AppColors.primary).withValues(alpha: 0.35),
                      blurRadius: _recording ? 24 : 12,
                    ),
                  ],
                ),
                child: Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 40),
              ),
            ),
            _RoundButton(
              icon: Icons.refresh_rounded,
              label: '再来一次',
              onTap: r == null || _recording ? null : _start,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          _recording ? '正在录音… 说完会自动结束，也可点击停止' : (_attempts == 0 ? '点击麦克风开始跟读（不限次数）' : '已练习 $_attempts 次'),
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.colorScheme.outline),
        ),
      ],
    );
  }
}

class _ScoreBoard extends StatelessWidget {
  const _ScoreBoard({required this.result});
  final AssessmentResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final color = r.overall >= 85 ? AppColors.success : (r.overall >= 70 ? AppColors.fair : AppColors.danger);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: r.overall / 100,
                      strokeWidth: 7,
                      color: color,
                      backgroundColor: color.withValues(alpha: 0.15),
                    ),
                    Text('${r.overall}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: color)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.comment, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text('准确度 ${r.accuracy}  ·  流利度 ${r.fluency}  ·  完整度 ${r.completeness}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          if (r.recognizedText != null && r.recognizedText!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('识别结果：${r.recognizedText}', style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
          if (r.simulated) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('当前设备未启用语音识别，以上为模拟评分（可接入云端评测引擎）',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.outline)),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        IconButton.filledTonal(onPressed: onTap, icon: Icon(icon), iconSize: 26),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
