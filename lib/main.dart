/// 斩言 App 入口。
///
/// 启动流程：
/// 1. 打开本地存储（Hive）；
/// 2. 从 assets 加载内置词书 / 文章 / 音标数据（离线）；
/// 3. 通过 ProviderScope override 注入给全局 Provider。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/providers.dart';
import 'core/repositories/content_repository.dart';
import 'core/storage/local_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await LocalStore.open();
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
