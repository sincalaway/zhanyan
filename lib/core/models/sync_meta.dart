/// 同步元数据：所有需要云端同步的实体都带这四个字段。
///
/// | 字段        | 含义                                                         |
/// |-------------|--------------------------------------------------------------|
/// | user_id     | 归属账号（未登录时为空，登录后自动认领）                         |
/// | updated_at  | 最后一次本地修改时间（UTC），冲突时「最新者为准」的依据             |
/// | synced_at   | 最后一次与云端一致时对应的 updated_at；`updated_at > synced_at` 即待同步 |
/// | is_deleted  | 软删除标记：删除也要同步到其它设备，所以不直接删本地数据            |
///
/// JSON 中与模型的业务字段平铺存放（key 见 [keys]），同步引擎可以不反序列化模型直接处理。
library;

class SyncMeta {
  const SyncMeta({required this.updatedAt, this.userId, this.syncedAt, this.isDeleted = false});

  SyncMeta.now({this.userId}) : updatedAt = DateTime.now().toUtc(), syncedAt = null, isDeleted = false;

  final String? userId;
  final DateTime updatedAt;
  final DateTime? syncedAt;
  final bool isDeleted;

  static const keys = {'user_id', 'updated_at', 'synced_at', 'is_deleted'};

  bool get needsSync => syncedAt == null || updatedAt.isAfter(syncedAt!);

  /// 本地修改：刷新 updated_at（保留 user_id / synced_at）。
  SyncMeta touch({bool? deleted}) => SyncMeta(
        userId: userId,
        updatedAt: _later(DateTime.now().toUtc(), updatedAt),
        syncedAt: syncedAt,
        isDeleted: deleted ?? isDeleted,
      );

  /// 保证新的 updated_at 严格晚于旧值（同一毫秒内连续修改也能被识别）。
  static DateTime _later(DateTime now, DateTime old) =>
      now.isAfter(old) ? now : old.add(const Duration(milliseconds: 1));

  SyncMeta copyWith({String? userId, DateTime? syncedAt, bool? isDeleted}) => SyncMeta(
        userId: userId ?? this.userId,
        updatedAt: updatedAt,
        syncedAt: syncedAt ?? this.syncedAt,
        isDeleted: isDeleted ?? this.isDeleted,
      );

  Map<String, dynamic> toJson() => {
        'user_id': userId,
        'updated_at': updatedAt.toIso8601String(),
        'synced_at': syncedAt?.toIso8601String(),
        'is_deleted': isDeleted,
      };

  /// 兼容旧数据：没有 updated_at 时视为很早以前修改、从未同步。
  factory SyncMeta.fromJson(Map<dynamic, dynamic> j) => SyncMeta(
        userId: j['user_id'] as String?,
        updatedAt: parseTime(j['updated_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        syncedAt: parseTime(j['synced_at']),
        isDeleted: (j['is_deleted'] ?? false) as bool,
      );

  static DateTime? parseTime(Object? v) {
    if (v == null) return null;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v, isUtc: true);
    if (v is String) return DateTime.tryParse(v)?.toUtc();
    return null;
  }

  /// 去掉同步字段，得到纯业务数据（上传到云端的 data）。
  static Map<String, dynamic> stripped(Map<dynamic, dynamic> j) =>
      {for (final e in j.entries) if (!keys.contains(e.key)) e.key.toString(): e.value};
}
