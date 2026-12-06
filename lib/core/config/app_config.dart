/// 编译期配置（通过 `--dart-define` 或 `--dart-define-from-file` 注入，绝不硬编码密钥）。
///
/// ```bash
/// flutter run --dart-define-from-file=env/dev.json
/// # env/dev.json（已加入 .gitignore）：
/// # { "SUPABASE_URL": "https://xxxx.supabase.co", "SUPABASE_ANON_KEY": "eyJ..." }
/// ```
///
/// 也可在 App 内「设置 → 云服务配置」填写（保存在本机，优先于编译期值），无需重新打包。
///
/// 未配置 Supabase 时，App 以「本地模式」运行：所有学习功能照常可用，
/// 账号与云同步入口会提示「云端服务未配置」。
library;

class AppConfig {
  const AppConfig._();

  /// 编译期值（--dart-define）。
  static const buildSupabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase 的 anon / publishable key（公开密钥，配合 RLS 使用，可放在客户端）。
  static const buildSupabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// 注册确认邮件、重置密码邮件里的回跳地址（Web 版填线上地址，移动端可留空）。
  static const buildAuthRedirectUrl = String.fromEnvironment('AUTH_REDIRECT_URL');

  // App 内填写的运行时覆盖值（空串表示沿用编译期值）。
  static String _url = '';
  static String _key = '';
  static String _redirect = '';

  static String get supabaseUrl => _url.isNotEmpty ? _url : buildSupabaseUrl;
  static String get supabaseAnonKey => _key.isNotEmpty ? _key : buildSupabaseAnonKey;
  static String get authRedirectUrl => _redirect.isNotEmpty ? _redirect : buildAuthRedirectUrl;

  static bool get cloudEnabled => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// 是否正在使用 App 内填写的配置。
  static bool get hasOverride => _url.isNotEmpty || _key.isNotEmpty || _redirect.isNotEmpty;

  /// 应用运行时覆盖（来自本地存储的 Map：url / anon_key / redirect）。
  static void applyOverride(Map? m) {
    _url = '${m?['url'] ?? ''}'.trim();
    _key = '${m?['anon_key'] ?? ''}'.trim();
    _redirect = '${m?['redirect'] ?? ''}'.trim();
  }
}
