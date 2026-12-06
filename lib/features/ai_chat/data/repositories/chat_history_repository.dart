/// AI 对话历史（本机 Hive，按更新时间倒序）。
library;

import 'package:hive/hive.dart';

import '../../domain/chat_summary.dart';

class ChatHistoryRepository {
  ChatHistoryRepository(this._box);
  final Box _box;

  /// 最多保留的会话数，超出时删除最旧的。
  static const maxSessions = 100;

  List<ChatSession> all() {
    final list = _box.values.whereType<Map>().map(ChatSession.fromJson).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  ChatSession? get(String id) {
    final v = _box.get(id);
    return v is Map ? ChatSession.fromJson(v) : null;
  }

  Future<void> save(ChatSession s) async {
    await _box.put(s.id, s.toJson());
    if (_box.length > maxSessions) {
      final old = all().skip(maxSessions).map((e) => e.id).toList();
      await _box.deleteAll(old);
    }
  }

  Future<void> delete(String id) => _box.delete(id);
  Future<void> clear() => _box.clear();
}
