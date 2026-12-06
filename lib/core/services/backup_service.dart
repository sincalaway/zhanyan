/// 本地数据 JSON 导出 / 导入（备份、换机、离线迁移）。
///
/// 文件结构：
/// ```json
/// {
///   "app": "zhanyan", "format": 1, "exportedAt": "...",
///   "boxes": { "progress": {key: value}, "records": {...}, "custom_books": {...},
///              "speech_records": {...}, "ai_chats": {...}, "settings": {...}, "meta": {...} }
/// }
/// ```
///
/// 导入为「合并」：可同步的数据逐条比较 updated_at，较新的胜出，导入的记录标记为待同步；
/// 设置、对话历史等本机数据按键覆盖。meta 中的同步游标不导出也不导入。
library;

import 'dart:convert';

import 'package:hive/hive.dart';

import '../models/sync_meta.dart';
import '../storage/local_store.dart';

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ImportResult {
  const ImportResult({this.added = 0, this.updated = 0, this.skipped = 0});
  final int added;
  final int updated;

  /// 本机已有更新版本而跳过的条数。
  final int skipped;
}

class BackupService {
  BackupService(this.store);
  final LocalStore store;

  static const format = 1;

  /// 参与 updated_at 比较的 box。
  Map<String, Box> get _syncable => {
        'progress': store.progress,
        'records': store.records,
        'custom_books': store.customBooks,
        'speech_records': store.speechRecords,
      };

  /// 按键覆盖的 box。
  Map<String, Box> get _plain => {
        'ai_chats': store.aiChats,
        'settings': store.settings,
        'meta': store.meta,
      };

  static bool _excludedMeta(String key) =>
      LocalStore.syncMetaKeys.any((k) => key == k || key.startsWith('$k:'));

  static dynamic _plainJson(dynamic v) => jsonDecode(jsonEncode(v));

  Map<String, dynamic> exportData() {
    final boxes = <String, dynamic>{};
    for (final e in {..._syncable, ..._plain}.entries) {
      boxes[e.key] = {
        for (final k in e.value.keys)
          if (!(e.key == 'meta' && _excludedMeta('$k'))) '$k': _plainJson(e.value.get(k)),
      };
    }
    return {
      'app': 'zhanyan',
      'format': format,
      'exportedAt': DateTime.now().toIso8601String(),
      'boxes': boxes,
    };
  }

  String exportJson() => const JsonEncoder.withIndent(' ').convert(exportData());

  /// 导出文件名，例如 zhanyan-backup-20261206-1015.json。
  static String fileName([DateTime? t]) {
    final d = t ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'zhanyan-backup-${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}.json';
  }

  Future<ImportResult> importJson(String text) async {
    final dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {
      throw const BackupException('文件不是有效的 JSON');
    }
    if (data is! Map || data['app'] != 'zhanyan' || data['boxes'] is! Map) {
      throw const BackupException('这不是斩言的备份文件');
    }
    if ((data['format'] as num? ?? 0) > format) {
      throw const BackupException('备份文件来自更新版本的斩言，请先升级 App');
    }
    final boxes = data['boxes'] as Map;
    var added = 0, updated = 0, skipped = 0;

    for (final e in _syncable.entries) {
      final incoming = boxes[e.key];
      if (incoming is! Map) continue;
      for (final entry in incoming.entries) {
        final v = entry.value;
        if (v is! Map) continue;
        final key = '${entry.key}';
        final local = e.value.get(key);
        final im = SyncMeta.fromJson(v);
        if (local is Map) {
          if (!im.updatedAt.isAfter(SyncMeta.fromJson(local).updatedAt)) {
            skipped++;
            continue;
          }
          updated++;
        } else {
          added++;
        }
        // 导入的数据视为本机修改：清空 synced_at，下次同步时上传
        await e.value.put(key, {
          ...v,
          'user_id': local is Map ? local['user_id'] : null,
          'synced_at': null,
        });
      }
    }

    for (final e in _plain.entries) {
      final incoming = boxes[e.key];
      if (incoming is! Map) continue;
      for (final entry in incoming.entries) {
        final key = '${entry.key}';
        if (e.key == 'meta' && _excludedMeta(key)) continue;
        if (e.key != 'settings' && e.value.containsKey(key)) {
          skipped++;
          continue;
        }
        await e.value.put(key, entry.value);
        if (e.key == 'ai_chats') added++;
      }
    }
    return ImportResult(added: added, updated: updated, skipped: skipped);
  }
}
