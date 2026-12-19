/// 斩言 App 入口。
///
/// 启动流程：
/// 1. 打开本地存储（Hive）；
/// 2. 从 assets 加载内置词书 / 文章 / 音标数据（离线）；
/// 3. （可选）初始化 Supabase 云端账号服务；
/// 4. 通过 ProviderScope override 注入给全局 Provider。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/providers.dart';
import 'core/services/cloud_config_service.dart';
import 'core/services/illustration_service.dart';
import 'core/repositories/content_repository.dart';
import 'core/storage/local_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerContentLicenses();
  final store = await LocalStore.open();
  // 云端服务（可选）：App 内配置优先，其次 --dart-define；都未配置时以本地模式运行
  AppConfig.applyOverride(store.meta.get(CloudConfigService.storeKey) as Map?);
  await CloudConfigService.initSupabase();
  final content = await ContentRepository.load();
  runApp(
    ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        contentRepositoryProvider.overrideWithValue(content),
      ],
      child: const ZhanyanApp(),
    ),
  );
}
