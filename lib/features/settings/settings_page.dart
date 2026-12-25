/// 设置：发音偏好、语速、自动发音、每日目标、学习提醒、主题、数据管理。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../word_audio/word_audio_providers.dart';
import '../ai_assist/ai_assist.dart';
import '../../core/config/app_config.dart';
import '../../core/models/accent.dart';
import '../../core/services/cloud_config_service.dart';
import '../../core/providers.dart';
import '../../core/services/illustration_service.dart' show kCozyLingoAttribution;
import '../../core/services/reminder_service.dart';
import '../../core/widgets/common.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_providers.dart';
import '../speech_evaluation/speech_providers.dart';
import 'backup_actions.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(cloudConfigVersionProvider); // 云服务配置变更后刷新副标题
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);

    Widget header(String t) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(t, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ContentConstraint(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 40),
          children: [
            header('发音'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('发音偏好'),
                    trailing: SegmentedButton<Accent>(
                      showSelectedIcon: false,
                      segments: [for (final a in Accent.values) ButtonSegment(value: a, label: Text(a.label))],
                      selected: {s.accent},
                      onSelectionChanged: (v) => n.setAccent(v.first),
                    ),
                  ),
                  ListTile(
                    title: Text('目标记忆保持率 ${(s.desiredRetention * 100).round()}%'),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Slider(
                          min: 0.70,
                          max: 0.97,
                          divisions: 27,
                          value: s.desiredRetention,
                          label: '${(s.desiredRetention * 100).round()}%',
                          onChanged: (v) => n.update((x) => x.copyWith(desiredRetention: v)),
                        ),
                        const Text('FSRS 复习排期：越高记得越牢，但每天复习更多；默认 90%'),
                      ],
                    ),
                  ),
                  ListTile(
                    title: const Text('朗读语速'),
                    subtitle: Slider(
                      min: 0.2,
                      max: 0.8,
                      divisions: 6,
                      value: s.speechRate,
                      label: s.speechRate.toStringAsFixed(1),
                      onChanged: (v) => n.update((x) => x.copyWith(speechRate: v)),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('自动发音'),
                    subtitle: const Text('揭晓单词与作答后自动播放发音'),
                    value: s.autoPlay,
                    onChanged: (v) => n.update((x) => x.copyWith(autoPlay: v)),
                  ),
                  if (wordAudioPackSupported)
                    ListTile(
                      title: const Text('单词发音离线包'),
                      subtitle: const Text('美音 / 英音各约 130 MB，断网也有真人般的发音'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/word-audio'),
                    ),
                ],
              ),
            ),
            header('学习'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('每日新词目标'),
                    subtitle: Text('每天学 ${s.dailyGoal} 个新词'),
                    trailing: DropdownButton<int>(
                      value: s.dailyGoal,
                      underline: const SizedBox(),
                      items: [5, 10, 15, 20, 30, 50, 80, 100]
                          .map((g) => DropdownMenuItem(value: g, child: Text('$g 个')))
                          .toList(),
                      onChanged: (g) => n.setDailyGoal(g!),
                    ),
                  ),
                  SwitchListTile(
                    title: const Text('每日学习提醒'),
                    subtitle: Text(s.reminderEnabled
                        ? '每天 ${s.reminderHour.toString().padLeft(2, '0')}:${s.reminderMinute.toString().padLeft(2, '0')} 提醒'
                        : '关闭'),
                    value: s.reminderEnabled,
                    onChanged: (v) {
                      n.update((x) => x.copyWith(reminderEnabled: v));
                      ref.read(reminderServiceProvider).apply(ref.read(settingsProvider));
                    },
                  ),
                  if (s.reminderEnabled)
                    ListTile(
                      title: const Text('提醒时间'),
                      trailing: const Icon(Icons.schedule_rounded),
                      onTap: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute),
                        );
                        if (t != null) {
                          n.update((x) => x.copyWith(reminderHour: t.hour, reminderMinute: t.minute));
                          ref.read(reminderServiceProvider).apply(ref.read(settingsProvider));
                        }
                      },
                    ),
                ],
              ),
            ),
            header('账号与 AI'),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.account_circle_outlined),
                  title: const Text('账号'),
                  subtitle: Text(ref.watch(currentUserProvider)?.email ?? '未登录'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push(ref.read(currentUserProvider) == null ? '/login' : '/account'),
                ),
                ListTile(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: const Text('语音识别与离线朗读'),
                  subtitle: Text(asrEngineSelectable ? ref.watch(asrEngineProvider).label : '系统识别'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/asr-settings'),
                ),
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('云服务配置'),
                  subtitle: Text(AppConfig.hasOverride
                      ? 'App 内配置'
                      : (AppConfig.cloudEnabled ? '安装包内置' : '未配置 · 本地模式')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/cloud-config'),
                ),
                ListTile(
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('云同步'),
                  subtitle: const Text('自动同步 · 仅 Wi-Fi · 手动同步'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/sync'),
                ),
                ListTile(
                  leading: const Icon(Icons.smart_toy_outlined),
                  title: const Text('AI 模型配置'),
                  subtitle: const Text('云端 API / Ollama / llama.cpp'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/ai-settings'),
                ),
                ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: const Text('AI 助手'),
                  subtitle: Text(ref.watch(aiAssistProvider) == null
                      ? '未启用 · 解析长难句 / 造例句 / 点评发音'
                      : '已启用 · ${ref.watch(aiAssistProvider)!.name}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/ai-assist'),
                ),
              ]),
            ),
            header('外观'),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('跟随系统'), icon: Icon(Icons.brightness_auto_rounded)),
                    ButtonSegment(value: ThemeMode.light, label: Text('浅色'), icon: Icon(Icons.light_mode_rounded)),
                    ButtonSegment(value: ThemeMode.dark, label: Text('深色'), icon: Icon(Icons.dark_mode_rounded)),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) => n.setThemeMode(v.first),
                ),
              ),
            ),
            header('数据'),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.upload_file_rounded),
                    title: const Text('导出数据'),
                    subtitle: const Text('学习进度、生词本、打卡、测评与对话记录导出为 JSON 文件'),
                    onTap: () => exportBackup(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_rounded),
                    title: const Text('导入数据'),
                    subtitle: const Text('从 JSON 备份合并（同一条数据保留较新的版本）'),
                    onTap: () => importBackup(context, ref),
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_forever_rounded, color: Colors.red),
                    title: const Text('清空学习记录'),
                    subtitle: const Text('删除所有单词进度、打卡与测试记录（保留设置与自建词书）'),
                    onTap: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('确定清空？'),
                          content: const Text('此操作不可恢复。'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空')),
                          ],
                        ),
                      );
                      if (ok == true) {
                        await ref.read(localStoreProvider).resetLearningData();
                        ref.read(progressProvider.notifier).clearAll();
                        ref.read(recordsProvider.notifier).clearAll();
                        ref.read(vocabTestResultProvider.notifier).clear();
                        ref.invalidate(speechRecordsProvider);
                      }
                    },
                  ),
                ],
              ),
            ),
            header('关于'),
            const Card(
              child: ListTile(
                leading: AppLogo(size: 44),
                title: Text('斩言 1.0.0'),
                subtitle: Text('图背单词 · 自然拼读 · 无限口语测评 · 分级阅读\n完全免费，无广告，无内购，核心功能离线可用'),
                isThreeLine: true,
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: const Text('词库与插画致谢'),
                subtitle: const Text(kCozyLingoAttribution),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showLicensePage(context: context, applicationName: '斩言'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
