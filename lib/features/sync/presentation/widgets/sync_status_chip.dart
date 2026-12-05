/// 同步状态的图标 / 文案（我的页、账号页、同步页共用）。
library;

import 'package:flutter/material.dart';

import '../../domain/sync_models.dart';

({IconData icon, String text, Color color}) describeSync(SyncState s, ColorScheme cs) {
  String ago(DateTime? t) {
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inHours < 1) return '${d.inMinutes} 分钟前';
    if (d.inDays < 1) return '${d.inHours} 小时前';
    return '${d.inDays} 天前';
  }

  final pending = s.pending > 0 ? '，${s.pending} 项待同步' : '';
  return switch (s.phase) {
    SyncPhase.unavailable => (icon: Icons.cloud_off_outlined, text: '云同步未配置（本地模式）', color: cs.outline),
    SyncPhase.signedOut => (icon: Icons.cloud_off_outlined, text: '登录后开启云同步', color: cs.outline),
    SyncPhase.syncing => (icon: Icons.sync_rounded, text: '同步中…', color: cs.primary),
    SyncPhase.success => (
        icon: s.pending > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined,
        text: s.pending > 0 ? '有 ${s.pending} 项待同步' : '已同步 · ${ago(s.lastSyncAt)}',
        color: s.pending > 0 ? cs.primary : Colors.green.shade600,
      ),
    SyncPhase.error => (icon: Icons.sync_problem_rounded, text: '同步失败$pending', color: cs.error),
    SyncPhase.offline => (icon: Icons.cloud_off_outlined, text: '离线$pending，联网后自动同步', color: Colors.orange.shade700),
    SyncPhase.waitingWifi => (icon: Icons.wifi_rounded, text: '等待 Wi-Fi$pending', color: Colors.orange.shade700),
    SyncPhase.idle => (
        icon: s.pending > 0 ? Icons.cloud_upload_outlined : Icons.cloud_outlined,
        text: s.pending > 0
            ? '${s.pending} 项待同步'
            : (s.lastSyncAt == null ? '尚未同步' : '上次同步 ${ago(s.lastSyncAt)}'),
        color: cs.primary,
      ),
  };
}

class SyncStatusChip extends StatelessWidget {
  const SyncStatusChip({super.key, required this.state, this.onDark = false});
  final SyncState state;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final d = describeSync(state, Theme.of(context).colorScheme);
    final color = onDark ? Colors.white : d.color;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withValues(alpha: 0.18) : d.color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        state.phase == SyncPhase.syncing
            ? SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: color))
            : Icon(d.icon, size: 14, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(d.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}
