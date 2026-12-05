/// 口语评测记录仓库（Hive box `speech_records`，key = 记录 id）。
///
/// 删除为软删除（is_deleted = true），以便云端同步时把删除也传播到其它设备。
library;

import 'package:hive/hive.dart';

import '../domain/speech_evaluation_models.dart';

class SpeechRecordRepository {
  SpeechRecordRepository(this._box);

  final Box _box;

  /// 最多保留的本地记录数（超出后清理最早且已同步 / 已删除的记录）。
  static const maxRecords = 2000;

  List<SpeechEvaluationRecord> all({bool includeDeleted = false}) {
    final list = <SpeechEvaluationRecord>[];
    for (final v in _box.values) {
      try {
        final r = SpeechEvaluationRecord.fromJson(Map<dynamic, dynamic>.from(v as Map));
        if (includeDeleted || !r.isDeleted) list.add(r);
      } catch (_) {
        // 跳过损坏的数据
      }
    }
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<void> save(SpeechEvaluationRecord r) async {
    await _box.put(r.id, r.toJson());
    if (_box.length > maxRecords) await _trim();
  }

  Future<void> softDelete(String id) async {
    final raw = _box.get(id);
    if (raw == null) return;
    final r = SpeechEvaluationRecord.fromJson(Map<dynamic, dynamic>.from(raw as Map));
    await _box.put(id, r.copyWith(isDeleted: true, updatedAt: DateTime.now().toUtc()).toJson());
  }

  /// 待同步的记录（第二阶段云端同步使用）。
  List<SpeechEvaluationRecord> pendingSync() => all(includeDeleted: true).where((r) => r.needsSync).toList();

  /// 登录后把未归属的本地记录挂到当前用户名下。
  Future<void> claimForUser(String userId) async {
    final now = DateTime.now().toUtc();
    for (final r in all(includeDeleted: true)) {
      if (r.userId == null) await _box.put(r.id, r.copyWith(userId: userId, updatedAt: now).toJson());
    }
  }

  Future<void> _trim() async {
    final list = all(includeDeleted: true).reversed.toList(); // 最早的在前
    var excess = _box.length - maxRecords;
    for (final r in list) {
      if (excess <= 0) break;
      if (r.isDeleted || !r.needsSync) {
        await _box.delete(r.id);
        excess--;
      }
    }
  }
}
