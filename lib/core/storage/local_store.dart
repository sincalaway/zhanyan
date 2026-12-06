/// 本地存储（Hive）。
///
/// 选型说明：Hive 纯 Dart 实现、零原生依赖、无需代码生成，读写性能足够支撑
/// 数万级单词进度，非常适合离线优先的学习类 App。所有数据以 JSON Map 存储，
/// 模型层负责 fromJson / toJson，将来迁移到 Isar / SQLite 只需替换本类。
///
/// | Box            | Key           | Value                         |
/// |----------------|---------------|-------------------------------|
/// | settings       | 'settings'    | AppSettings JSON              |
/// | progress       | wordId        | UserProgress JSON             |
/// | records        | yyyy-MM-dd    | DailyRecord JSON              |
/// | custom_books   | bookId        | WordBook JSON（含单词）        |
/// | meta           | 任意           | 词汇量测试结果、成就解锁时间等  |
/// | speech_records | 记录 id        | SpeechEvaluationRecord JSON   |
/// | ai_chats       | 会话 id        | AI 对话会话 JSON（仅本机）     |
library;

import 'package:hive_flutter/hive_flutter.dart';

class LocalStore {
  LocalStore._(this.settings, this.progress, this.records, this.customBooks, this.meta, this.speechRecords, this.aiChats);

  final Box settings;
  final Box progress;
  final Box records;
  final Box customBooks;
  final Box meta;
  final Box speechRecords;
  final Box aiChats;

  static Future<LocalStore> open() async {
    await Hive.initFlutter('zhanyan');
    return _openBoxes();
  }

  /// 测试用：在指定目录打开（不依赖 path_provider）。
  static Future<LocalStore> openAt(String path) async {
    Hive.init(path);
    return _openBoxes();
  }

  static Future<LocalStore> _openBoxes() async {
    return LocalStore._(
      await Hive.openBox('settings'),
      await Hive.openBox('progress'),
      await Hive.openBox('records'),
      await Hive.openBox('custom_books'),
      await Hive.openBox('meta'),
      await Hive.openBox('speech_records'),
      await Hive.openBox('ai_chats'),
    );
  }

  /// 清空学习数据（保留设置）。
  ///
  /// 可同步的数据改为写入软删除标记（is_deleted），这样登录状态下清空也会同步到云端，
  /// 而不会在下次同步时被云端数据「复活」。词汇量测试等本机数据直接删除。
  Future<void> resetLearningData() async {
    for (final box in [progress, records, speechRecords]) {
      await tombstoneAll(box);
    }
    final keep = {for (final k in syncMetaKeys) k: meta.get(k)};
    await meta.clear();
    for (final e in keep.entries) {
      if (e.value != null) await meta.put(e.key, e.value);
    }
  }

  /// meta 中属于同步引擎的键（清空学习数据时保留）。
  static const syncMetaKeys = ['sync_cursor', 'sync_settings', 'sync_last', 'sync_conflicts', 'cloud_config'];

  static Future<void> tombstoneAll(Box box) async {
    final now = DateTime.now().toUtc();
    for (final key in box.keys.toList()) {
      final v = box.get(key);
      if (v is! Map || v['is_deleted'] == true) continue;
      final old = DateTime.tryParse('${v['updated_at']}');
      final t = old != null && !now.isAfter(old) ? old.add(const Duration(milliseconds: 1)) : now;
      await box.put(key, {...v, 'is_deleted': true, 'updated_at': t.toIso8601String()});
    }
  }
}
