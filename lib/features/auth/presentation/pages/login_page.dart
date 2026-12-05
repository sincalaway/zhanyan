/// 登录 / 注册页：邮箱 + 密码，忘记密码，微信 / Apple 登录预留。
///
/// 未配置云端服务时，页面顶部提示「本地模式」，表单禁用。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/common.dart';
import '../../auth_providers.dart';
import '../../data/auth_repository.dart';
import '../../domain/app_user.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.register = false});
  final bool register;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late bool _register = widget.register;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  AuthRepository get _repo => ref.read(authRepositoryProvider);

  Future<void> _submit() async {
    setState(() {
      _error = null;
      _info = null;
    });
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (_register) {
        final outcome = await _repo.signUpWithEmail(_email.text, _password.text);
        if (!mounted) return;
        if (outcome == SignUpOutcome.needsEmailConfirmation) {
          setState(() {
            _register = false;
            _info = '注册成功！确认邮件已发送到 ${_email.text.trim()}，点击邮件里的链接后回来登录';
          });
        } else {
          _done('注册成功，欢迎加入斩言');
        }
      } else {
        await _repo.signInWithEmail(_email.text, _password.text);
        if (mounted) _done('登录成功');
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _done(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/me');
    }
  }

  Future<void> _forgot() async {
    final err = AuthValidators.email(_email.text);
    if (err != null) {
      setState(() => _error = '请先在上面填写注册邮箱，再点「忘记密码」');
      return;
    }
    setState(() => _busy = true);
    try {
      await _repo.sendPasswordReset(_email.text);
      if (mounted) setState(() => _info = '重置密码邮件已发送到 ${_email.text.trim()}，请查收');
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _social(SocialProvider p) async {
    try {
      await _repo.signInWithSocial(p);
    } on AuthFailure catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final configured = ref.watch(authRepositoryProvider).isConfigured;
    final enabled = configured && !_busy;

    return Scaffold(
      appBar: AppBar(title: Text(_register ? '注册' : '登录')),
      body: ContentConstraint(
        maxWidth: 440,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          children: [
            const Center(child: AppLogo(size: 72)),
            const SizedBox(height: 12),
            Text(_register ? '创建斩言账号' : '欢迎回来',
                textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('登录后学习进度可在多台设备间同步',
                textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.outline)),
            const SizedBox(height: 20),
            if (!configured)
              const _Banner(
                icon: Icons.info_outline,
                text: '云端账号服务尚未配置，当前为本地模式：所有学习功能都能正常使用，数据保存在本机。',
              ),
            if (_info != null) _Banner(icon: Icons.mark_email_read_outlined, text: _info!, positive: true),
            if (_error != null) _Banner(icon: Icons.error_outline, text: _error!, error: true),
            Form(
              key: _form,
              child: AutofillGroup(
                child: Column(
                  children: [
                    TextFormField(
                      controller: _email,
                      enabled: enabled,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(labelText: '邮箱', prefixIcon: Icon(Icons.mail_outline)),
                      validator: AuthValidators.email,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      enabled: enabled,
                      obscureText: _obscure,
                      autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
                      textInputAction: _register ? TextInputAction.next : TextInputAction.done,
                      onFieldSubmitted: (_) => _register ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: '密码',
                        helperText: _register ? '至少 8 位，包含字母和数字' : null,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: _register ? AuthValidators.password : (v) => (v ?? '').isEmpty ? '请输入密码' : null,
                    ),
                    if (_register) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirm,
                        enabled: enabled,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(labelText: '确认密码', prefixIcon: Icon(Icons.lock_outline)),
                        validator: (v) => v != _password.text ? '两次输入的密码不一致' : null,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (!_register)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: enabled ? _forgot : null, child: const Text('忘记密码？')),
              )
            else
              const SizedBox(height: 16),
            FilledButton(
              onPressed: enabled ? _submit : null,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: _busy
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Text(_register ? '注册' : '登录'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _register = !_register;
                        _error = null;
                        _info = null;
                      }),
              child: Text(_register ? '已有账号？去登录' : '还没有账号？立即注册'),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('其他登录方式', style: theme.textTheme.bodySmall),
              ),
              const Expanded(child: Divider()),
            ]),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _SocialButton(icon: Icons.wechat, label: '微信', color: const Color(0xFF07C160), onTap: () => _social(SocialProvider.wechat)),
                const SizedBox(width: 32),
                _SocialButton(icon: Icons.apple, label: 'Apple', color: theme.colorScheme.onSurface, onTap: () => _social(SocialProvider.apple)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text, this.error = false, this.positive = false});
  final IconData icon;
  final String text;
  final bool error;
  final bool positive;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = error ? cs.error : (positive ? Colors.green.shade700 : cs.primary);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: color, height: 1.4))),
      ]),
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({required this.icon, required this.label, required this.color, required this.onTap});
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(children: [
        IconButton.outlined(onPressed: onTap, icon: Icon(icon, color: color), iconSize: 28),
        Text('$label（即将支持）', style: Theme.of(context).textTheme.labelSmall),
      ]);
}
