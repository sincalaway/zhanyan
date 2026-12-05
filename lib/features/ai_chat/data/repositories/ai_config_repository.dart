/// AI 配置的存储：普通配置放 Hive，API Key 放系统安全存储（iOS Keychain / Android Keystore /
/// Web 加密 localStorage），绝不写进代码或普通存储。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';

import '../models/ai_config.dart';

/// 密钥存储接口（测试中用内存实现）。
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureSecretStore implements SecretStore {
  SecureSecretStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } catch (e) {
      debugPrint('secure storage read failed: $e');
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

class MemorySecretStore implements SecretStore {
  final _m = <String, String>{};
  @override
  Future<String?> read(String key) async => _m[key];
  @override
  Future<void> write(String key, String value) async => _m[key] = value;
  @override
  Future<void> delete(String key) async => _m.remove(key);
}

class AiConfigRepository {
  AiConfigRepository(this._box, this._secrets);

  final Box _box;
  final SecretStore _secrets;

  static const _configKey = 'ai_config';
  static const apiKeyName = 'zhanyan_ai_api_key';

  AIConfig loadSync() {
    final raw = _box.get(_configKey);
    return raw is Map ? AIConfig.fromJson(raw) : const AIConfig();
  }

  Future<void> save(AIConfig c) => _box.put(_configKey, c.toJson());

  Future<String?> readApiKey() => _secrets.read(apiKeyName);

  Future<void> saveApiKey(String? key) async {
    final k = key?.trim() ?? '';
    if (k.isEmpty) {
      await _secrets.delete(apiKeyName);
    } else {
      await _secrets.write(apiKeyName, k);
    }
  }
}
