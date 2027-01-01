/// 影子跟读面板（单词、例句、文章句子通用）。
///
/// 流程：听标准发音 → 点麦克风录音（实时波形）→ 说完自动结束 / 再点停止 → 出分。
/// - 评分：总分 + 准确度 / 流利度 / 完整度；得分 < 70 标红，70~85 标黄，≥ 85 标绿，漏读加删除线；
/// - 美音 / 英音切换：同时影响标准发音与识别语言；
/// - 无网络：自动进入「离线评测模式」并在面板顶部提示；
/// - 权限被拒 / 设备不支持 / 没听清：给出对应的说明与操作按钮。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../ai_assist/ai_assist.dart';
import '../../../ai_assist/ai_assist_sheet.dart';
import '../../../../core/models/accent.dart';
import '../../../../core/providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/mic_stream.dart';
import '../../data/speech_recognizer.dart';
import '../../domain/speech_evaluation_models.dart';
import '../../speech_providers.dart';
import '../evaluation_session.dart';
import 'score_card.dart';
import '../../../dictionary/tappable_text.dart';
import 'waveform.dart';

class ShadowPanel extends ConsumerStatefulWidget {
  const ShadowPanel({super.key, required this.reference, this.translation});

  /// 跟读的参考文本（单词或句子）。
  final String reference;
  final String? translation;

  @override
  ConsumerState<ShadowPanel> createState() => _ShadowPanelState();
}

class _ShadowPanelState extends ConsumerState<ShadowPanel> {
  late final EvaluationSession _session = createEvaluationSession(ref);
  late Accent _accent = ref.read(settingsProvider).accent;

  bool get _isWord => !widget.reference.trim().contains(' ');

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    // 页面画出来后再加载模型，不拖慢进页动画
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_session.preload());
    });
  }

  void _onSession() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant ShadowPanel old) {
    super.didUpdateWidget(old);
    if (old.reference != widget.reference) _session.cancel();
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _session.dispose();
    super.dispose();
  }

  void _playOriginal() {
    final s = ref.read(settingsProvider);
    final audio = ref.read(audioServiceProvider);
    if (_isWord) {
      audio.speakWord(widget.reference, _accent, rate: s.speechRate);
    } else {
      audio.speakText(widget.reference, _accent, rate: s.speechRate);
    }
  }

  Future<void> _start() async {
    await ref.read(audioServiceProvider).stop();
    await _session.start(widget.reference, _accent);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _session;
    final r = s.phase == SessionPhase.result ? s.result : null;
    final offline = ref.watch(onlineProvider).value == false;
    final listening = s.phase == SessionPhase.listening;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (offline)
              const _Chip(icon: Icons.cloud_off_outlined, text: '离线评测模式', color: AppColors.warm)
            else
              const SizedBox.shrink(),
            const Spacer(),
            SegmentedButton<Accent>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: Accent.us, label: Text('美音')),
                ButtonSegment(value: Accent.uk, label: Text('英音')),
              ],
              selected: {_accent},
              onSelectionChanged: s.busy ? null : (v) => setState(() => _accent = v.first),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _ReferenceText(reference: widget.reference, isWord: _isWord, result: r),
        if (widget.translation != null && widget.translation!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(widget.translation!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        ],
        const SizedBox(height: 16),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: switch (s.phase) {
            SessionPhase.listening => Column(
                children: [
                  LiveWaveform(level: s.level, color: AppColors.danger),
                  const SizedBox(height: 6),
                  Text(
                    s.partial.isEmpty ? '请开始朗读…' : s.partial,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.outline),
                  ),
                ],
              ),
            SessionPhase.preparing || SessionPhase.evaluating => Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
                    const SizedBox(height: 8),
                    Text(s.phase == SessionPhase.preparing ? '正在准备麦克风…' : '正在评分…',
                        style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            SessionPhase.result => Column(mainAxisSize: MainAxisSize.min, children: [
                ScoreCard(result: s.result!),
                AiAssistButton(
                  label: 'AI 点评发音',
                  title: 'AI 发音点评',
                  messages: () => AssistPrompts.reviewPronunciation(
                    reference: widget.reference,
                    recognized: s.result!.recognizedText,
                    overall: s.result!.overall,
                    accuracy: s.result!.accuracy,
                    fluency: s.result!.fluency,
                    completeness: s.result!.completeness,
                    weakWords: s.result!.tokens.where((t) => t.score < 70).map((t) => t.text).take(6).toList(),
                  ),
                ),
              ]),
            SessionPhase.error => _ErrorView(type: s.error!, detail: s.errorDetail, onRetry: _start),
            SessionPhase.idle => const SizedBox(width: double.infinity),
          },
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _RoundButton(
                icon: Icons.volume_up_rounded, label: '标准发音', onTap: listening ? null : _playOriginal),
            _MicButton(
              listening: listening,
              enabled: s.phase != SessionPhase.evaluating,
              // 准备中再点一次 = 取消（卡住时不用退出页面）
              onTap: listening ? _session.stop : (s.phase == SessionPhase.preparing ? _session.cancel : _start),
            ),
            _RoundButton(
              icon: Icons.refresh_rounded,
              label: '再读一次',
              onTap: (s.phase == SessionPhase.result || s.phase == SessionPhase.error) ? _start : null,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          listening
              ? '正在录音… 说完会自动结束，也可点击停止'
              : s.phase == SessionPhase.preparing
                  ? '首次使用请在弹窗中允许麦克风；再点麦克风可取消'
              : (s.attempts == 0 ? '点击麦克风开始跟读（不限次数）' : '已练习 ${s.attempts} 次'),
          textAlign: TextAlign.center,
          style: TextStyle(color: theme.colorScheme.outline),
        ),
      ],
    );
  }
}

/// 参考文本：出分后按得分着色，漏读加删除线，点按显示分数。
class _ReferenceText extends StatelessWidget {
  const _ReferenceText({required this.reference, required this.isWord, required this.result});
  final String reference;
  final bool isWord;
  final SpeechEvaluationResult? result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final base = (isWord ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge)
        ?.copyWith(fontWeight: FontWeight.w700, height: 1.5);
    final r = result;
    if (r == null) {
      return isWord
          ? Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(reference, style: base)))
          : TappableText(reference, textAlign: TextAlign.center, style: base);
    }
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: isWord ? 2 : 6,
      runSpacing: 4,
      children: [
        for (final t in r.tokens)
          Tooltip(
            triggerMode: TooltipTriggerMode.tap,
            message: t.isMissing ? '漏读' : '${t.score} 分 · 听到「${t.heard}」',
            child: Text(
              t.text,
              style: base?.copyWith(
                color: scoreColor(t.score),
                decoration: t.isMissing ? TextDecoration.lineThrough : (t.isWeak ? TextDecoration.underline : null),
                decorationColor: AppColors.danger,
              ),
            ),
          ),
      ],
    );
  }
}

/// 回放 / 分享最近一次跟读录音（排查麦克风问题）。
class _TakeActions extends StatefulWidget {
  const _TakeActions();

  @override
  State<_TakeActions> createState() => _TakeActionsState();
}

class _TakeActionsState extends State<_TakeActions> {
  AudioPlayer? _player;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  Future<void> _play() async {
    final path = await LastTake.save();
    if (path == null) return;
    final p = _player ??= AudioPlayer();
    await p.stop();
    await p.setFilePath(path);
    await p.play();
  }

  Future<void> _share() async {
    final path = await LastTake.save();
    if (path == null) return;
    await SharePlus.instance.share(ShareParams(files: [XFile(path, mimeType: 'audio/wav')], text: '斩言跟读录音'));
  }

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 4,
        children: [
          TextButton.icon(onPressed: _play, icon: const Icon(Icons.play_arrow_rounded), label: const Text('听我的录音')),
          TextButton.icon(onPressed: _share, icon: const Icon(Icons.ios_share_rounded), label: const Text('分享录音')),
        ],
      );
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.type, required this.onRetry, this.detail});
  final RecognitionErrorType type;
  final String? detail;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    var (icon, title, detail) = switch (type) {
      RecognitionErrorType.permissionDenied => (
          Icons.mic_off_rounded,
          '需要麦克风权限',
          kIsWeb ? '请在浏览器地址栏左侧允许使用麦克风，然后再试一次' : '跟读评测需要录音，请允许使用麦克风和语音识别',
        ),
      RecognitionErrorType.permissionPermanentlyDenied => (
          Icons.mic_off_rounded,
          '麦克风权限已关闭',
          '请到系统设置 › 斩言 中开启「麦克风」和「语音识别」',
        ),
      RecognitionErrorType.notAvailable => (
          Icons.hearing_disabled_rounded,
          '当前设备不支持语音识别',
          kIsWeb ? '请使用 Chrome 或 Edge 浏览器打开；Safari / Firefox 暂不支持' : '请确认系统已安装语音识别服务（如 Google 语音服务）',
        ),
      RecognitionErrorType.offlineUnavailable => (
          Icons.cloud_off_rounded,
          '离线识别不可用',
          kIsWeb ? '网页版语音识别需要联网，请连接网络后再试' : '当前没有网络，且设备未安装英语离线语音包。可在系统设置中下载英语离线识别，或连网后再试',
        ),
      RecognitionErrorType.modelMissing => (
          Icons.download_rounded,
          '需要下载离线识别模型',
          '本机没有谷歌语音服务，可下载离线英文识别模型（约 34 MB）（设置 › 语音识别引擎）',
        ),
      RecognitionErrorType.network => (Icons.wifi_off_rounded, '网络不稳定', '语音识别请求失败，请检查网络后再试'),
      RecognitionErrorType.noMatch => (
          Icons.hearing_rounded,
          '没有听清',
          kIsWeb ? '请靠近麦克风、在安静的环境中大声朗读' : '请靠近麦克风大声朗读；一直这样的话，多半是手机自带识别不支持英语，可改用离线识别',
        ),
      RecognitionErrorType.unknown => (Icons.error_outline_rounded, '识别出错了', '请再试一次；反复出现可到「设置 › 语音识别引擎」改用离线识别'),
      RecognitionErrorType.microphone => (
          Icons.mic_external_off_rounded,
          '麦克风不可用',
          kIsWeb ? '没有检测到麦克风，请确认电脑已接入麦克风且未被其他程序占用' : '麦克风可能被其他应用占用，请关闭录音/通话类应用后再试',
        ),
    };
    // 离线识别（TinyASR / Kroko）没认出：不是「系统识别不支持英语」，引导先听自己的录音
    final offlineEngine = this.detail != null && (this.detail!.startsWith('TinyASR') || this.detail!.startsWith('Kroko'));
    if (type == RecognitionErrorType.noMatch && offlineEngine) {
      detail = '离线识别没认出内容。先点「听我的录音」：没声音、全是杂音或破音，是麦克风录音的问题；声音正常的话，请点「分享录音」发给开发者';
    }
    final showTake = !kIsWeb &&
        (type == RecognitionErrorType.noMatch || type == RecognitionErrorType.microphone) &&
        !LastTake.isEmpty;
    final timedOut = this.detail == 'prepare_timeout';
    if (timedOut) {
      title = '麦克风准备超时';
      detail = kIsWeb
          ? '浏览器没有回应麦克风请求：请允许地址栏左侧的麦克风权限，或换用 Chrome / Edge 后再试'
          : '系统语音服务没有回应。可以再试一次，或到「设置 › 语音识别与离线朗读」改用离线识别';
    }
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.error, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(detail, style: theme.textTheme.bodySmall),
                if (this.detail != null && this.detail!.isNotEmpty)
                  Text('详情：${this.detail}',
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.outline)),
                if (showTake) const _TakeActions(),
                if (type == RecognitionErrorType.noMatch && !kIsWeb && !offlineEngine)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: () => context.push('/asr-settings'), child: const Text('改用离线识别')),
                  ),
                if (type == RecognitionErrorType.modelMissing)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: () => context.push('/asr-settings'), child: const Text('去下载')),
                  ),
                if (type == RecognitionErrorType.permissionDenied ||
                    type == RecognitionErrorType.permissionPermanentlyDenied)
                  Wrap(
                    spacing: 4,
                    children: [
                      // 部分系统拒绝后不再弹窗，所以两个入口都给：先试重新申请，不行就去系统设置
                      TextButton(onPressed: onRetry, child: Text(kIsWeb ? '重试' : '重新授权')),
                      if (!kIsWeb) TextButton(onPressed: openAppSettings, child: const Text('去系统设置开启')),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MicButton extends StatelessWidget {
  const _MicButton({required this.listening, required this.enabled, required this.onTap});
  final bool listening;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = listening ? AppColors.danger : AppColors.primary;
    return Semantics(
      button: true,
      label: listening ? '停止录音' : '开始跟读',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: listening ? 92 : 80,
          height: listening ? 92 : 80,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: enabled ? color : color.withValues(alpha: 0.4),
            boxShadow: [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: listening ? 24 : 12)],
          ),
          child: Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 40),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      );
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

/// 多句跟读面板：顶部选第几句，下面是 [ShadowPanel]（阅读、拍照识别共用）。
class SentenceShadowSheet extends StatefulWidget {
  const SentenceShadowSheet({super.key, required this.sentences});
  final List<String> sentences;

  @override
  State<SentenceShadowSheet> createState() => _SentenceShadowSheetState();
}

class _SentenceShadowSheetState extends State<SentenceShadowSheet> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.sentences.length > 1)
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < widget.sentences.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('第 ${i + 1} 句'),
                          selected: _index == i,
                          onSelected: (_) => setState(() => _index = i),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            ShadowPanel(key: ValueKey(_index), reference: widget.sentences[_index]),
          ],
        ),
      ),
    );
  }
}
