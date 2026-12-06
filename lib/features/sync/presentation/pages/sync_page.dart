/// 云同步页：状态、立即同步、自动同步 / 仅 Wi-Fi 开关、同步范围、冲突记录。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/common.dart';
import '../../domain/sync_models.dart';
import '../../sync_controller.dart';
import '../widgets/sync_status_chip.dart';

class SyncPage extends ConsumerWidget {
  const SyncPage({super.key});

  Future<void> _sync(BuildContext context, WidgetRef ref) async {
    final err = await ref.read(syncControllerProvider.notifier).syncNow();
    if (!context.mounted) return;
    final r = ref.read(syncControllerProvider).lastReport;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(err ?? '同步完成：上传 ${r?.pushed ?? 0} 项，下载 ${r?.pulled ?? 0} 项'),
    ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncControllerProvider);
    final ctrl = ref.read(syncControllerProvider.notifier);
    final theme = Theme.of(context);
    final d = describeSync(s, theme.colorScheme);

    return Scaffold(
      appBar: AppBar(title: const Text('云同步')),
      body: ContentConstraint(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(children: [
                  s.phase == SyncPhase.syncing
                      ? const SizedBox(width: 48, height: 48, child: CircularProgressIndicator())
                      : Icon(d.icon, size: 48, color: d.color),
                  const SizedBox(height: 12),
                  Text(d.text, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  if (s.error != null && s.phase == SyncPhase.error) ...[
                    const SizedBox(height: 6),
                    Text(s.error!, textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                  if (s.lastReport != null && s.phase == SyncPhase.success) ...[
                    const SizedBox(height: 6),
                    Text('上次：上传 ${s.lastReport!.pushed} 项 · 下载 ${s.lastReport!.pulled} 项',
                        style: theme.textTheme.bodySmall),
                  ],
                  const SizedBox(height: 16),
                  if (s.phase == SyncPhase.unavailable)
                    Text('需要在构建时配置 Supabase（见 README「云端账号配置」），当前所有数据仅保存在本机。',
                        textAlign: TextAlign.center, style: theme.textTheme.bodySmall)
                  else if (s.phase == SyncPhase.signedOut)
                    FilledButton(onPressed: () => context.push('/login'), child: const Text('登录 / 注册'))
                  else
                    FilledButton.icon(
                      onPressed: s.canSync ? () => _sync(context, ref) : null,
                      icon: const Icon(Icons.sync_rounded),
                      label: const Text('立即同步'),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(children: [
                SwitchListTile(
                  title: const Text('自动同步'),
                  subtitle: const Text('数据变更、联网、打开 App 时自动同步'),
                  value: s.settings.autoSync,
                  onChanged: (v) => ctrl.updateSettings(s.settings.copyWith(autoSync: v)),
                ),
                SwitchListTile(
                  title: const Text('仅 Wi-Fi 下自动同步'),
                  subtitle: const Text('移动网络下只在手动点击时同步'),
                  value: s.settings.wifiOnly,
                  onChanged: (v) => ctrl.updateSettings(s.settings.copyWith(wifiOnly: v)),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('同步内容', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final e in SyncEntity.values) Chip(label: Text(e.label), visualDensity: VisualDensity.compact),
                    const Chip(label: Text('复习计划（随进度同步）'), visualDensity: VisualDensity.compact),
                  ]),
                  const SizedBox(height: 8),
                  Text('本地优先：离线时照常学习，变更排队，联网后增量上传。两台设备改了同一条数据时，以最后修改的为准。',
                      style: theme.textTheme.bodySmall),
                ]),
              ),
            ),
            if (s.conflicts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ListTile(
                    title: Text('冲突记录（${s.conflicts.length}）', style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('已按「最后修改为准」自动处理，可改用另一版本'),
                    trailing: TextButton(onPressed: ctrl.clearConflicts, child: const Text('清空')),
                  ),
                  for (final c in s.conflicts.take(20))
                    ListTile(
                      dense: true,
                      leading: Icon(c.keptLocal ? Icons.phone_android_rounded : Icons.cloud_download_outlined, size: 20),
                      title: Text('${c.entity.label} · ${c.key}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(c.keptLocal ? '保留了本机版本' : '采用了云端版本'),
                      trailing: c.discarded == null
                          ? null
                          : PopupMenuButton<bool>(
                              tooltip: '处理',
                              onSelected: (merge) => ctrl.resolveConflict(c, merge: merge),
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: false,
                                  child: Text(c.keptLocal ? '改用云端版本' : '改用本机版本'),
                                ),
                                if (c.canMerge) const PopupMenuItem(value: true, child: Text('合并两版单词')),
                              ],
                            ),
                    ),
                ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
