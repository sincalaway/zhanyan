/// 账号相关 Provider。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../core/config/app_config.dart';
import '../../core/services/cloud_config_service.dart';
import 'data/auth_repository.dart';
import 'domain/app_user.dart';

/// 已配置 Supabase 时用 Supabase，否则本地模式（main.dart 中负责 Supabase.initialize）。
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  ref.watch(cloudConfigVersionProvider);
  if (AppConfig.cloudEnabled && CloudConfigService.ready) return SupabaseAuthRepository(Supabase.instance.client);
  return const UnconfiguredAuthRepository();
});

/// 登录状态流。
final authStateProvider = StreamProvider<AppUser?>((ref) => ref.watch(authRepositoryProvider).authStateChanges());

/// 当前用户（未登录 / 本地模式为 null）。
final currentUserProvider = Provider<AppUser?>((ref) {
  return ref.watch(authStateProvider).value ?? ref.watch(authRepositoryProvider).currentUser;
});
