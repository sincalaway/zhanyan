/// 单词发音离线包（/word-audio）：美音 / 英音分别下载、暂停续传、删除、试听。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/accent.dart';
import '../../core/providers.dart';
import '../../core/services/word_audio_pack.dart';
import 'word_audio_providers.dart';

class WordAudioPage extends ConsumerStatefulWidget {
  const WordAudioPage({super.key});

  @override
  ConsumerState<WordAudioPage> createState() => _WordAudioPageState();
}

class _WordAudioPageState extends ConsumerState<WordAudioPage> {
  @override
  void initState() {
    super.initState();
    for (final p in ref.read(wordAudioPacksProvider).values) {
      p.checkInstalled().catchError((_) => false);
    }
  }

  static String _mb(int b) => (b / 1024 / 1024).toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final packs = ref.watch(wordAudioPacksProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('单词发音离线包')),
      body: packs.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('网页版不提供离线包，请在手机 App 中下载。'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '断网或在线发音加载失败时，单词发音改用离线包，不再是机器朗读。'
                  '每个口音约 130 MB、12,594 词，下载后不解压，只占这一份空间。建议连 Wi-Fi，中断后可从断点继续。',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                for (final a in Accent.values)
                  if (packs[a] != null) _PackCard(pack: packs[a]!, accent: a, mb: _mb),
                const SizedBox(height: 12),
                Text(
                  '音频来自 CozyLingo Open v0.2.0（Edge TTS 预生成，${kWordAudioPacks[Accent.us]!.voice} / '
                  '${kWordAudioPacks[Accent.uk]!.voice}），CC BY 4.0。',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
    );
  }
}

class _PackCard extends ConsumerWidget {
  const _PackCard({required this.pack, required this.accent, required this.mb});
  final WordAudioPack pack;
  final Accent accent;
  final String Function(int) mb;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ValueListenableBuilder<PackState>(
          valueListenable: pack.state,
          builder: (context, s, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${accent.label}离线包 · 约 ${mb(pack.spec.bytes)} MB', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                switch (s.status) {
                  PackStatus.installed => '已下载，可离线发音',
                  PackStatus.downloading => '下载中 ${mb(s.received)} / ${mb(s.total)} MB',
                  PackStatus.failed => s.error ?? '下载失败',
                  PackStatus.notInstalled => s.received > 0 ? '已下载 ${mb(s.received)} MB，可继续' : '未下载',
                },
                style: theme.textTheme.bodySmall?.copyWith(
                  color: s.status == PackStatus.failed ? theme.colorScheme.error : null,
                ),
              ),
              if (s.status == PackStatus.downloading || (s.received > 0 && s.status != PackStatus.installed)) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(value: s.progress),
              ],
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                switch (s.status) {
                  PackStatus.installed => OutlinedButton.icon(
                      onPressed: pack.delete,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('删除'),
                    ),
                  PackStatus.downloading => OutlinedButton(onPressed: pack.cancel, child: const Text('暂停')),
                  _ => FilledButton.icon(
                      onPressed: () async {
                        final ok = await pack.download();
                        if (context.mounted && ok) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text('${accent.label}离线包已就绪')));
                        }
                      },
                      icon: const Icon(Icons.download_rounded),
                      label: Text(s.received > 0 ? '继续下载' : '下载'),
                    ),
                },
                if (s.status == PackStatus.installed)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final path = await pack.fileFor('hello');
                      if (path == null) return;
                      final audio = ref.read(audioServiceProvider);
                      final save = audio.preferOnlineVoice;
                      audio.preferOnlineVoice = false; // 试听时强制走离线包
                      await audio.speakWord('hello', accent);
                      audio.preferOnlineVoice = save;
                    },
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('试听'),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}
