/// 语音识别引擎设置：自动 / 谷歌 / 离线，以及离线模型的下载与管理。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    if (asrEngineSelectable) ref.read(asrModelManagerProvider).checkInstalled();
  }

  String _mb(int bytes) => (bytes / 1024 / 1024).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final engine = ref.watch(asrEngineProvider);
    final detected = ref.watch(systemAsrAvailableProvider);
    final models = ref.watch(asrModelManagerProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('语音识别引擎')),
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
                if (engine == AsrEngine.auto && detected != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text(
                      detected ? '检测结果：本机谷歌语音服务可用，正在使用系统识别' : '检测结果：本机没有谷歌语音服务，已切换到离线识别',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary),
                    ),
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
