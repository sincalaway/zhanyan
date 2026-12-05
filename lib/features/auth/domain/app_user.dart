/// 账号领域模型（与具体后端无关）。
library;

class AppUser {
  const AppUser({required this.id, required this.email, this.emailConfirmed = true, this.createdAt});

  final String id;
  final String email;
  final bool emailConfirmed;
  final DateTime? createdAt;

  /// 昵称：邮箱 @ 前面的部分。
  String get displayName => email.contains('@') ? email.split('@').first : email;
}

/// 账号操作失败（message 为可直接展示给用户的中文）。
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// 注册结果：部分后端开启了邮箱确认，注册后需要先去邮箱点链接。
enum SignUpOutcome { signedIn, needsEmailConfirmation }

/// 第三方登录方式（预留扩展位）。
enum SocialProvider {
  wechat('微信'),
  apple('Apple');

  const SocialProvider(this.label);
  final String label;
}
