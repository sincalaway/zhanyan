/// 语音识别引擎设置：自动 / 谷歌 / 离线，以及离线模型的下载与管理。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/accent.dart';
import '../../../../core/providers.dart';
import '../../data/asr_model_manager.dart';
import '../../data/auto_speech_recognizer.dart';
import '../../speech_providers.dart';

class AsrSettingsPage extends ConsumerStatefulWidget {
  const AsrSettingsPage({super.key});

  @override
  ConsumerState<AsrSettingsPage> createState() => _AsrSettingsPageState();
}

class _AsrSettingsPageState extends ConsumerState<AsrSettingsPage> {
  @override
  void initState() {
    super.initState();
    if (asrEngineSelectable) {
      ref.read(asrModelManagerProvider).checkInstalled();
      ref.read(offlineVoiceProvider)?.models.checkInstalled();
    }
  }

  String _mb(int bytes) => (bytes / 1024 / 1024).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(asrEngineProvider);
    final detected = ref.watch(systemAsrAvailableProvider);
    final models = ref.watch(asrModelManagerProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('语音识别与离线朗读')),
      body: !asrEngineSelectable
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('当前平台使用系统自带的语音识别，无需设置。离线识别引擎仅在 Android 上提供。'),
            )
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                RadioGroup<AsrEngine>(
                  groupValue: engine,
                  onChanged: (v) => v == null ? null : ref.read(asrEngineProvider.notifier).set(v),
                  child: Column(children: [
                    for (final e in AsrEngine.values)
                      RadioListTile<AsrEngine>(value: e, title: Text(e.label), subtitle: Text(e.description)),
                  ]),
                ),
                if (engine == AsrEngine.auto)
                  ValueListenableBuilder<AsrModelState>(
                    valueListenable: models.state,
                    builder: (context, s, _) {
                      final installed = s.status == AsrModelStatus.installed;
                      final text = installed
                          ? '当前：离线模型已下载，跟读使用离线识别'
                          : switch (detected) {
                              true => '当前：使用系统识别；下载下面的离线模型后会自动改用离线识别（更准）',
                              false => '当前：系统识别听不懂英语，已改用离线识别——请先下载下面的模型',
                              null => '当前：尚未检测；下载离线模型后直接使用离线识别',
                            };
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                        child: Row(children: [
                          Expanded(
                            child: Text(text,
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: !installed && detected == false
                                        ? theme.colorScheme.error
                                        : theme.colorScheme.primary)),
                          ),
                          if (!installed && detected == false)
                            TextButton(
                              onPressed: () {
                                ref.read(systemAsrAvailableProvider.notifier).reset();
                                ref.invalidate(speechRecognizerProvider);
                              },
                              child: const Text('重新检测'),
                            ),
                        ]),
                      );
                    },
                  ),
                const Divider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Text('离线识别模型', style: theme.textTheme.titleSmall),
                ),
                ValueListenableBuilder<AsrModelState>(
                  valueListenable: models.state,
                  builder: (context, s, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('${models.spec.title} · 约 ${_mb(models.spec.totalBytes)} MB',
                            style: theme.textTheme.bodyMedium),
                        const SizedBox(height: 4),
                        Text(
                          switch (s.status) {
                            AsrModelStatus.installed => '已下载，可离线使用',
                            AsrModelStatus.downloading => '下载中 ${_mb(s.received)} / ${_mb(s.total)} MB',
                            AsrModelStatus.failed => '下载失败：${s.error ?? ''}',
                            AsrModelStatus.notInstalled => '未下载（从 hf-mirror.com 国内镜像下载，建议连 Wi-Fi）',
                          },
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: s.status == AsrModelStatus.failed ? theme.colorScheme.error : null,
                          ),
                        ),
                        if (s.status == AsrModelStatus.downloading) ...[
                          const SizedBox(height: 8),
                          LinearProgressIndicator(value: s.progress),
                        ],
                        const SizedBox(height: 12),
                        switch (s.status) {
                          AsrModelStatus.installed => OutlinedButton.icon(
                              onPressed: models.delete,
                              icon: const Icon(Icons.delete_outline_rounded),
                              label: const Text('删除模型'),
                            ),
                          AsrModelStatus.downloading => OutlinedButton(
                              onPressed: models.cancel,
                              child: const Text('取消下载'),
                            ),
                          _ => FilledButton.icon(
                              onPressed: _download,
                              icon: const Icon(Icons.download_rounded),
                              label: Text(s.status == AsrModelStatus.failed ? '重试下载' : '下载模型'),
                            ),
                        },
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Divider(),
                _OfflineVoiceSection(mb: _mb),
              ],
            ),
    );
  }

  Future<void> _download() async {
    final ok = await ref.read(asrModelManagerProvider).download();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok ? '离线识别模型已就绪' : '模型下载失败，可稍后重试')));
  }
}

/// 离线朗读音色：下载 / 删除 / 开关 / 试听。
class _OfflineVoiceSection extends ConsumerWidget {
  const _OfflineVoiceSection({required this.mb});
  final String Function(int) mb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.watch(offlineVoiceProvider);
    if (voice == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final spec = voice.models.spec;
    return ValueListenableBuilder<AsrModelState>(
      valueListenable: voice.models.state,
      builder: (context, s, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('离线朗读音色', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('${spec.title} · 约 ${mb(spec.totalBytes)} MB', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text(
              switch (s.status) {
                AsrModelStatus.installed => '已下载：例句、跟读原句、文章段落朗读不再需要网络',
                AsrModelStatus.downloading => '下载中 ${mb(s.received)} / ${mb(s.total)} MB',
                AsrModelStatus.failed => '下载失败：${s.error ?? ''}',
                AsrModelStatus.notInstalled => '未下载时句子朗读用在线语音，断网时用系统朗读。建议连 Wi-Fi 下载',
              },
              style: theme.textTheme.bodySmall?.copyWith(
                color: s.status == AsrModelStatus.failed ? theme.colorScheme.error : null,
              ),
            ),
            if (s.status == AsrModelStatus.downloading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(value: s.progress),
            ],
            if (s.status == AsrModelStatus.installed)
              ValueListenableBuilder<bool>(
                valueListenable: voice.enabled,
                builder: (context, on, _) => SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('句子朗读优先用离线音色'),
                  subtitle: const Text('关闭后改用在线语音（英音 / 美音随设置）'),
                  value: on,
                  onChanged: voice.setEnabled,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              switch (s.status) {
                AsrModelStatus.installed => OutlinedButton.icon(
                    onPressed: voice.delete,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('删除音色'),
                  ),
                AsrModelStatus.downloading => OutlinedButton(
                    onPressed: voice.models.cancel,
                    child: const Text('取消下载'),
                  ),
                _ => FilledButton.icon(
                    onPressed: () async {
                      final ok = await voice.models.download();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(ok ? '离线朗读已就绪' : '下载失败，可稍后重试')));
                      }
                    },
                    icon: const Icon(Icons.download_rounded),
                    label: Text(s.status == AsrModelStatus.failed ? '重试下载' : '下载音色'),
                  ),
              },
              if (s.status == AsrModelStatus.installed)
                OutlinedButton.icon(
                  onPressed: () => ref
                      .read(audioServiceProvider)
                      .speakText('Hello! This sentence is read aloud offline on your phone.', Accent.us),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('试听'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}
