/// 云端同步的领域模型。
library;

/// 参与同步的实体（与 Hive box 一一对应）。
///
/// 说明：ReviewPlan（复习计划 / 今日计划）由单词进度实时推导，同步了 [wordProgress]
/// 就同步了复习计划，无需单独存储。
enum SyncEntity {
  /// 单词掌握状态与进度（UserProgress / WordStatus）。
  wordProgress('word_progress', '单词进度'),

  /// 打卡记录与学习时长（DailyRecord / CheckInRecord）。
  dailyRecord('daily_record', '打卡记录'),

  /// 生词本 / 自定义词书（Notebook）。
  notebook('notebook', '生词本与词书'),

  /// 口语测评历史（SpeechEvaluationRecord）。
  speechRecord('speech_record', '测评记录');

  const SyncEntity(this.remoteName, this.label);

  /// 云端 `sync_records.entity` 的取值。
  final String remoteName;
  final String label;

  static SyncEntity? fromRemote(String name) {
    for (final e in values) {
      if (e.remoteName == name) return e;
    }
    return null;
  }
}

/// 云端的一条记录（表 `sync_records`）。
class RemoteRecord {
  const RemoteRecord({
    required this.entity,
    required this.key,
    required this.data,
    required this.updatedAt,
    required this.isDeleted,
    this.serverUpdatedAt,
  });

  final SyncEntity entity;
  final String key;
  final Map<String, dynamic> data;

  /// 客户端修改时间（冲突时以它为准）。
  final DateTime updatedAt;
  final bool isDeleted;

  /// 服务端写入时间（拉取游标，避免设备时钟不准导致漏拉）。
  final DateTime? serverUpdatedAt;
}

/// 同步冲突：两端都在上次同步后改过同一条记录。默认「updated_at 最新者为准」，
/// 同时保留被覆盖的那一版（[discarded]），用户可在同步页改用它或合并。
class SyncConflict {
  const SyncConflict({
    required this.entity,
    required this.key,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.keptLocal,
    required this.at,
    this.discarded,
    this.discardedDeleted = false,
  });

  final SyncEntity entity;
  final String key;
  final DateTime localUpdatedAt;
  final DateTime remoteUpdatedAt;
  final bool keptLocal;
  final DateTime at;

  /// 被覆盖的那一版业务数据（不含同步字段）。
  final Map<String, dynamic>? discarded;
  final bool discardedDeleted;

  /// 只有生词本 / 词书支持「合并」（单词取并集）。
  bool get canMerge => entity == SyncEntity.notebook && discarded != null && !discardedDeleted;

  Map<String, dynamic> toJson() => {
        'entity': entity.remoteName,
        'key': key,
        'local': localUpdatedAt.toIso8601String(),
        'remote': remoteUpdatedAt.toIso8601String(),
        'keptLocal': keptLocal,
        'at': at.toIso8601String(),
        'discarded': discarded,
        'discardedDeleted': discardedDeleted,
      };

  static SyncConflict? fromJson(Map<dynamic, dynamic> j) {
    final e = SyncEntity.fromRemote('${j['entity']}');
    if (e == null) return null;
    return SyncConflict(
      entity: e,
      key: '${j['key']}',
      localUpdatedAt: DateTime.parse('${j['local']}'),
      remoteUpdatedAt: DateTime.parse('${j['remote']}'),
      keptLocal: j['keptLocal'] == true,
      at: DateTime.parse('${j['at']}'),
      discarded: j['discarded'] is Map ? Map<String, dynamic>.from(j['discarded'] as Map) : null,
      discardedDeleted: j['discardedDeleted'] == true,
    );
  }
}

/// 一次同步的结果。
class SyncReport {
  const SyncReport({this.pushed = 0, this.pulled = 0, this.conflicts = const []});
  final int pushed;
  final int pulled;
  final List<SyncConflict> conflicts;

  bool get changedLocal => pulled > 0;
}

/// 用户的同步偏好。
class SyncSettings {
  const SyncSettings({this.autoSync = true, this.wifiOnly = false});
  final bool autoSync;
  final bool wifiOnly;

  SyncSettings copyWith({bool? autoSync, bool? wifiOnly}) =>
      SyncSettings(autoSync: autoSync ?? this.autoSync, wifiOnly: wifiOnly ?? this.wifiOnly);

  Map<String, dynamic> toJson() => {'autoSync': autoSync, 'wifiOnly': wifiOnly};
  factory SyncSettings.fromJson(Map<dynamic, dynamic> j) =>
      SyncSettings(autoSync: j['autoSync'] != false, wifiOnly: j['wifiOnly'] == true);
}

enum SyncPhase {
  /// 未配置云端服务。
  unavailable,

  /// 未登录。
  signedOut,

  /// 空闲（可能有待同步的本地变更）。
  idle,

  /// 同步中。
  syncing,

  /// 上次同步成功。
  success,

  /// 上次同步失败。
  error,

  /// 离线：变更已排队，恢复网络后自动同步。
  offline,

  /// 开启了「仅 Wi-Fi 同步」但当前为移动网络。
  waitingWifi,
}

class SyncState {
  const SyncState({
    required this.phase,
    this.pending = 0,
    this.lastSyncAt,
    this.error,
    this.lastReport,
    this.conflicts = const [],
    this.settings = const SyncSettings(),
  });

  final SyncPhase phase;

  /// 待上传的本地变更数（离线队列长度）。
  final int pending;
  final DateTime? lastSyncAt;
  final String? error;
  final SyncReport? lastReport;

  /// 最近的冲突记录（新的在前）。
  final List<SyncConflict> conflicts;
  final SyncSettings settings;

  bool get canSync =>
      phase != SyncPhase.unavailable && phase != SyncPhase.signedOut && phase != SyncPhase.syncing;

  SyncState copyWith({
    SyncPhase? phase,
    int? pending,
    DateTime? lastSyncAt,
    String? error,
    bool clearError = false,
    SyncReport? lastReport,
    List<SyncConflict>? conflicts,
    SyncSettings? settings,
  }) =>
      SyncState(
        phase: phase ?? this.phase,
        pending: pending ?? this.pending,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        error: clearError ? null : (error ?? this.error),
        lastReport: lastReport ?? this.lastReport,
        conflicts: conflicts ?? this.conflicts,
        settings: settings ?? this.settings,
      );
}
