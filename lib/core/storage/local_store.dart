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
library;

import 'package:hive_flutter/hive_flutter.dart';

class LocalStore {
  LocalStore._(this.settings, this.progress, this.records, this.customBooks, this.meta, this.speechRecords);

  final Box settings;
  final Box progress;
  final Box records;
  final Box customBooks;
  final Box meta;
  final Box speechRecords;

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
    );
  }

  /// 清空学习数据（保留设置）。
  Future<void> resetLearningData() async {
    await progress.clear();
    await records.clear();
    await meta.clear();
    await speechRecords.clear();
  }
}
