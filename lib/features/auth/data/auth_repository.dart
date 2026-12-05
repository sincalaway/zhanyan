/// 账号仓库：统一接口 + Supabase 实现 + 未配置时的占位实现。
///
/// 换成 Firebase / 自建后端时，实现 [AuthRepository] 并在 `authRepositoryProvider` 中替换即可。
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/config/app_config.dart';
import '../domain/app_user.dart';

abstract class AuthRepository {
  /// 云端账号服务是否可用（已配置后端）。
  bool get isConfigured;

  AppUser? get currentUser;

  /// 登录状态变化（首个事件为当前状态）。
  Stream<AppUser?> authStateChanges();

  Future<AppUser> signInWithEmail(String email, String password);

  Future<SignUpOutcome> signUpWithEmail(String email, String password);

  Future<void> sendPasswordReset(String email);

  Future<void> signOut();

  /// 第三方登录（微信 / Apple）—— 预留扩展位，当前实现会抛出「即将支持」。
  Future<AppUser> signInWithSocial(SocialProvider provider);
}

/// 本地校验规则（各实现共用）。
class AuthValidators {
  const AuthValidators._();

  static final _email = RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$');

  static String? email(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return '请输入邮箱';
    if (!_email.hasMatch(s)) return '邮箱格式不正确';
    return null;
  }

  static String? password(String? v) {
    final s = v ?? '';
    if (s.isEmpty) return '请输入密码';
    if (s.length < 8) return '密码至少 8 位';
    if (!RegExp(r'[A-Za-z]').hasMatch(s) || !RegExp(r'\d').hasMatch(s)) return '密码需同时包含字母和数字';
    return null;
  }
}

// ───────────────────────── Supabase ─────────────────────────

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client);

  final sb.SupabaseClient _client;

  sb.GoTrueClient get _auth => _client.auth;

  @override
  bool get isConfigured => true;

  @override
  AppUser? get currentUser => _map(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield currentUser;
    yield* _auth.onAuthStateChange.map((s) => _map(s.session?.user));
  }

  @override
  Future<AppUser> signInWithEmail(String email, String password) => _guard(() async {
        final res = await _auth.signInWithPassword(email: email.trim(), password: password);
        final u = _map(res.user);
        if (u == null) throw const AuthFailure('登录失败，请稍后再试');
        return u;
      });

  @override
  Future<SignUpOutcome> signUpWithEmail(String email, String password) => _guard(() async {
        final res = await _auth.signUp(
          email: email.trim(),
          password: password,
          emailRedirectTo: AppConfig.authRedirectUrl.isEmpty ? null : AppConfig.authRedirectUrl,
        );
        // 开启邮箱确认时不会返回 session
        return res.session == null ? SignUpOutcome.needsEmailConfirmation : SignUpOutcome.signedIn;
      });

  @override
  Future<void> sendPasswordReset(String email) => _guard(() => _auth.resetPasswordForEmail(
        email.trim(),
        redirectTo: AppConfig.authRedirectUrl.isEmpty ? null : AppConfig.authRedirectUrl,
      ));

  @override
  Future<void> signOut() => _guard(() => _auth.signOut());

  @override
  Future<AppUser> signInWithSocial(SocialProvider provider) async =>
      throw AuthFailure('${provider.label}登录即将支持，敬请期待');

  AppUser? _map(sb.User? u) => u == null
      ? null
      : AppUser(
          id: u.id,
          email: u.email ?? '',
          emailConfirmed: u.emailConfirmedAt != null,
          createdAt: DateTime.tryParse(u.createdAt),
        );

  Future<T> _guard<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(const Duration(seconds: 20));
    } on AuthFailure {
      rethrow;
    } on TimeoutException {
      throw const AuthFailure('连接超时，请检查网络后重试', code: 'timeout');
    } on sb.AuthRetryableFetchException {
      throw const AuthFailure('网络连接失败，请检查网络后重试', code: 'network');
    } on sb.AuthException catch (e) {
      throw AuthFailure(_message(e), code: e.code);
    } catch (e) {
      debugPrint('auth error: $e');
      final s = '$e';
      if (s.contains('SocketException') || s.contains('ClientException') || s.contains('Failed host lookup')) {
        throw const AuthFailure('网络连接失败，请检查网络后重试', code: 'network');
      }
      throw const AuthFailure('操作失败，请稍后再试');
    }
  }

  static String _message(sb.AuthException e) {
    switch (e.code) {
      case 'invalid_credentials':
        return '邮箱或密码不正确';
      case 'email_not_confirmed':
        return '邮箱还没有确认，请先点击确认邮件里的链接';
      case 'user_already_exists':
      case 'email_exists':
        return '这个邮箱已经注册过了，直接登录吧';
      case 'weak_password':
        return '密码强度太弱，请换一个更复杂的密码';
      case 'email_address_invalid':
        return '邮箱地址无效';
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return '操作太频繁，请稍后再试';
      case 'signup_disabled':
        return '暂未开放注册';
      case 'user_not_found':
        return '账号不存在';
    }
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return '邮箱或密码不正确';
    if (m.contains('already registered')) return '这个邮箱已经注册过了，直接登录吧';
    if (m.contains('not confirmed')) return '邮箱还没有确认，请先点击确认邮件里的链接';
    return '操作失败：${e.message}';
  }
}

// ───────────────────────── 未配置 ─────────────────────────

/// 未配置云端服务时的占位实现：App 以本地模式运行。
class UnconfiguredAuthRepository implements AuthRepository {
  const UnconfiguredAuthRepository();

  static const _failure = AuthFailure('云端账号服务尚未配置，当前为本地模式（学习数据保存在本机）', code: 'not_configured');

  @override
  bool get isConfigured => false;

  @override
  AppUser? get currentUser => null;

  @override
  Stream<AppUser?> authStateChanges() => Stream.value(null);

  @override
  Future<AppUser> signInWithEmail(String email, String password) async => throw _failure;

  @override
  Future<SignUpOutcome> signUpWithEmail(String email, String password) async => throw _failure;

  @override
  Future<void> sendPasswordReset(String email) async => throw _failure;

  @override
  Future<void> signOut() async {}

  @override
  Future<AppUser> signInWithSocial(SocialProvider provider) async => throw _failure;
}
