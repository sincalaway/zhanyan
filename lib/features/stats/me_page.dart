/// 「我的」页：学习概览 + 功能入口（数据统计、词汇量测试、音标、口语、设置）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_providers.dart';
import '../sync/presentation/widgets/sync_status_chip.dart';
import '../sync/sync_controller.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statsProvider);
    final vocab = ref.watch(vocabTestResultProvider);
    final achievements = ref.watch(achievementsProvider);
    final unlocked = achievements.where((a) => a.unlocked).length;
    final user = ref.watch(currentUserProvider);
    final sync = ref.watch(syncControllerProvider);

    final entries = [
      (Icons.insights_rounded, '学习数据', '日历 · 掌握率 · 趋势', '/stats', AppColors.primary),
      (Icons.speed_rounded, '词汇量测试', vocab == null ? '还没测过' : '上次约 ${vocab.estimate} 词', '/vocab-test', AppColors.success),
      (Icons.record_voice_over_rounded, '音标 & 自然拼读', '音标卡片 · 拼读拆解', '/phonics', const Color(0xFF8E44AD)),
      (Icons.mic_rounded, '口语跟读', '无限次测评', '/speaking', AppColors.warm),
      (Icons.history_rounded, '测评记录', '历次口语得分与薄弱词', '/speech-history', const Color(0xFFE67E22)),
      (Icons.forum_rounded, 'AI 对话陪练', '和 AI 外教聊天，实时纠错', '/ai-chat', const Color(0xFF16A085)),
      (Icons.cloud_sync_rounded, '云同步', '多设备同步学习数据', '/sync', const Color(0xFF2980B9)),
      (Icons.settings_rounded, '设置', '发音 · 目标 · 提醒 · 主题', '/settings', Colors.blueGrey),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: ContentConstraint(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFF3A7BFD), Color(0xFF7FB0FF)]),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => context.push(user == null ? '/login' : '/account'),
                    child: Row(
                      children: [
                        const AppLogo(size: 56),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(user?.displayName ?? '斩言学习者',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                              Text(user?.email ?? '登录 / 注册，多设备同步学习进度',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded, color: Colors.white70),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () => context.push('/sync'),
                    child: SyncStatusChip(state: sync, onDark: true),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _stat('${s.learned}', '已学单词'),
                      _stat('${s.mastered}', '已掌握'),
                      _stat('${s.streak}', '连续打卡'),
                      _stat('$unlocked/${achievements.length}', '成就'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            Card(
              child: Column(
                children: [
                  for (final e in entries)
                    ListTile(
                      leading: CircleAvatar(backgroundColor: e.$5.withValues(alpha: 0.12), child: Icon(e.$1, color: e.$5)),
                      title: Text(e.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(e.$3),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push(e.$4),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String v, String l) => Expanded(
        child: Column(
          children: [
            Text(v, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
            Text(l, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ],
        ),
      );
}
