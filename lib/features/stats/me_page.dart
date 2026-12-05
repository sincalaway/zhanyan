/// 「我的」页：学习概览 + 功能入口（数据统计、词汇量测试、音标、口语、设置）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(statsProvider);
    final vocab = ref.watch(vocabTestResultProvider);
    final achievements = ref.watch(achievementsProvider);
    final unlocked = achievements.where((a) => a.unlocked).length;

    final entries = [
      (Icons.insights_rounded, '学习数据', '日历 · 掌握率 · 趋势', '/stats', AppColors.primary),
      (Icons.speed_rounded, '词汇量测试', vocab == null ? '还没测过' : '上次约 ${vocab.estimate} 词', '/vocab-test', AppColors.success),
      (Icons.record_voice_over_rounded, '音标 & 自然拼读', '音标卡片 · 拼读拆解', '/phonics', const Color(0xFF8E44AD)),
      (Icons.mic_rounded, '口语跟读', '无限次测评', '/speaking', AppColors.warm),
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
                  const Row(
                    children: [
                      CircleAvatar(radius: 26, backgroundColor: Colors.white, child: Text('斩', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.primary))),
                      SizedBox(width: 14),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('斩言学习者', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                          Text('完全免费 · 无广告 · 离线可用', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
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
