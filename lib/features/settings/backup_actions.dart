/// 设置页「导出 / 导入数据」的交互：生成 JSON 文件分享（网页版直接下载），从文件导入合并。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../core/services/backup_service.dart';
import '../ai_chat/ai_providers.dart';
import '../speech_evaluation/speech_providers.dart';

final backupServiceProvider = Provider<BackupService>((ref) => BackupService(ref.watch(localStoreProvider)));

Future<void> exportBackup(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final json = ref.read(backupServiceProvider).exportJson();
    final name = BackupService.fileName();
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(Uint8List.fromList(utf8.encode(json)), mimeType: 'application/json', name: name)],
      fileNameOverrides: [name],
      subject: '斩言学习数据备份',
    ));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('导出失败：$e')));
  }
}

Future<void> importBackup(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['json']);
    if (files.isEmpty) return;
    final text = utf8.decode(await files.first.readAsBytes());
    final r = await ref.read(backupServiceProvider).importJson(text);
    // 让各业务状态重新从本地存储读取
    ref.invalidate(settingsProvider);
    ref.invalidate(progressProvider);
    ref.invalidate(recordsProvider);
    ref.invalidate(booksProvider);
    ref.invalidate(speechRecordsProvider);
    ref.invalidate(vocabTestResultProvider);
    ref.invalidate(chatHistoryProvider);
    ref.invalidate(aiConfigProvider);
    messenger.showSnackBar(SnackBar(
      content: Text('导入完成：新增 ${r.added} 条，更新 ${r.updated} 条，跳过 ${r.skipped} 条（本机版本更新）'),
    ));
  } on BackupException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('导入失败：$e')));
  }
}
