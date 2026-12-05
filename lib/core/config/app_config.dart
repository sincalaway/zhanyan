/// 编译期配置（通过 `--dart-define` 或 `--dart-define-from-file` 注入，绝不硬编码密钥）。
///
/// ```bash
/// flutter run --dart-define-from-file=env/dev.json
/// # env/dev.json（已加入 .gitignore）：
/// # { "SUPABASE_URL": "https://xxxx.supabase.co", "SUPABASE_ANON_KEY": "eyJ..." }
/// ```
///
/// 未配置 Supabase 时，App 以「本地模式」运行：所有学习功能照常可用，
/// 账号与云同步入口会提示「云端服务未配置」。
library;

class AppConfig {
  const AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase 的 anon / publishable key（公开密钥，配合 RLS 使用，可放在客户端）。
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// 注册确认邮件、重置密码邮件里的回跳地址（Web 版填线上地址，移动端可留空）。
  static const authRedirectUrl = String.fromEnvironment('AUTH_REDIRECT_URL');

  static bool get cloudEnabled => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
