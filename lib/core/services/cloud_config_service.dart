/// 云服务（Supabase）运行时配置：在 App 内填写 URL 与 anon key，保存后立即重连。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import '../providers.dart';

class CloudConfigService {
  const CloudConfigService._();

  /// 存在 meta 盒子里（不随备份导出，重置数据时保留）。
  static const storeKey = 'cloud_config';

  static bool _ready = false;
  static String _initUrl = '';
  static String _initKey = '';

  /// Supabase 是否已按当前配置初始化成功。
  static bool get ready => _ready;

  /// 按 [AppConfig] 当前值初始化（或重新初始化）Supabase。返回错误信息，成功为 null。
  static Future<String?> initSupabase() async {
    final url = AppConfig.supabaseUrl, key = AppConfig.supabaseAnonKey;
    if (_ready && url == _initUrl && key == _initKey) return null;
    if (_ready) {
      try {
        await Supabase.instance.dispose();
      } catch (e) {
        debugPrint('Supabase dispose failed: $e');
      }
      _ready = false;
    }
    if (!AppConfig.cloudEnabled) return null;
    try {
      await Supabase.initialize(url: url, publishableKey: key);
      _ready = true;
      _initUrl = url;
      _initKey = key;
      return null;
    } catch (e) {
      debugPrint('Supabase init failed: $e');
      return '$e';
    }
  }

  /// 校验 URL 格式。返回错误提示，合法为 null。
  static String? validateUrl(String v) {
    final u = Uri.tryParse(v.trim());
    if (v.trim().isEmpty) return null;
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http') || u.host.isEmpty) {
      return '请填写完整地址，如 https://xxxx.supabase.co';
    }
    return null;
  }
}

/// 配置版本号：每次保存 +1，账号与同步 Provider 监听它以热切换。
class CloudConfigVersion extends Notifier<int> {
  @override
  int build() => 0;

  /// 保存（传 null 表示清除，恢复编译期配置），并重连 Supabase。返回错误信息。
  Future<String?> save(Map<String, String>? config) async {
    final meta = ref.read(localStoreProvider).meta;
    final oldUrl = AppConfig.supabaseUrl;
    if (config == null) {
      await meta.delete(CloudConfigService.storeKey);
    } else {
      await meta.put(CloudConfigService.storeKey, config);
    }
    AppConfig.applyOverride(config);
    // 换了项目：旧项目的同步游标与冲突记录作废
    if (AppConfig.supabaseUrl != oldUrl) {
      for (final k in ['sync_cursor', 'sync_last', 'sync_conflicts']) {
        await meta.delete(k);
      }
    }
    final err = await CloudConfigService.initSupabase();
    state++;
    return err;
  }

  /// 测试连接：查询 sync_records 表（RLS 下未登录返回空列表即为成功）。
  Future<String?> test() async {
    if (!CloudConfigService.ready) return '尚未连接';
    try {
      await Supabase.instance.client.from('sync_records').select('id').limit(1);
      return null;
    } catch (e) {
      return '$e';
    }
  }
}

final cloudConfigVersionProvider = NotifierProvider<CloudConfigVersion, int>(CloudConfigVersion.new);
