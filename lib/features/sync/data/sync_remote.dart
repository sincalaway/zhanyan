/// 云端存储接口与 Supabase 实现。
///
/// 所有实体共用一张表 `sync_records`（见 supabase/schema.sql）：
/// `(user_id, entity, record_key)` 为主键，`data` 为业务 JSON，`updated_at` 为客户端修改时间，
/// `server_updated_at` 由数据库触发器写入，作为增量拉取的游标。
/// 触发器还会拒绝「更旧的 updated_at 覆盖更新的数据」，在服务端兜底「最新者为准」。
library;

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../domain/sync_models.dart';

class SyncRemoteException implements Exception {
  const SyncRemoteException(this.message, {this.retryable = true});
  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

abstract class SyncRemote {
  /// 批量上传（upsert）。
  Future<void> push(String userId, List<RemoteRecord> records);

  /// 拉取 server_updated_at 晚于 [since] 的记录（按 server_updated_at 升序，最多 [limit] 条）。
  Future<List<RemoteRecord>> pull(String userId, {DateTime? since, int limit = 500});
}

class SupabaseSyncRemote implements SyncRemote {
  SupabaseSyncRemote(this._client);
  final sb.SupabaseClient _client;

  static const table = 'sync_records';

  @override
  Future<void> push(String userId, List<RemoteRecord> records) async {
    if (records.isEmpty) return;
    final rows = [
      for (final r in records)
        {
          'user_id': userId,
          'entity': r.entity.remoteName,
          'record_key': r.key,
          'data': r.data,
          'updated_at': r.updatedAt.toUtc().toIso8601String(),
          'is_deleted': r.isDeleted,
        },
    ];
    await _guard(() => _client.from(table).upsert(rows, onConflict: 'user_id,entity,record_key'));
  }

  @override
  Future<List<RemoteRecord>> pull(String userId, {DateTime? since, int limit = 500}) async {
    final rows = await _guard(() {
      var q = _client
          .from(table)
          .select('entity, record_key, data, updated_at, is_deleted, server_updated_at')
          .eq('user_id', userId);
      if (since != null) q = q.gt('server_updated_at', since.toUtc().toIso8601String());
      return q.order('server_updated_at', ascending: true).limit(limit);
    });
    final out = <RemoteRecord>[];
    for (final row in rows) {
      final entity = SyncEntity.fromRemote('${row['entity']}');
      if (entity == null) continue; // 新版本客户端写入的未知实体，忽略
      out.add(RemoteRecord(
        entity: entity,
        key: '${row['record_key']}',
        data: Map<String, dynamic>.from((row['data'] ?? const {}) as Map),
        updatedAt: DateTime.parse('${row['updated_at']}').toUtc(),
        isDeleted: row['is_deleted'] == true,
        serverUpdatedAt: DateTime.tryParse('${row['server_updated_at']}')?.toUtc(),
      ));
    }
    return out;
  }

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(const Duration(seconds: 30));
    } on sb.PostgrestException catch (e) {
      if (e.code == '42P01') {
        throw const SyncRemoteException('云端数据表不存在，请先在 Supabase 执行 supabase/schema.sql', retryable: false);
      }
      if (e.code == '42501' || e.code == 'PGRST301') {
        throw const SyncRemoteException('没有访问权限，请重新登录', retryable: false);
      }
      throw SyncRemoteException('云端错误：${e.message}');
    } catch (e) {
      if (e is SyncRemoteException) rethrow;
      throw const SyncRemoteException('网络连接失败，变更已保存在本机，稍后自动重试');
    }
  }
}
