/// 云服务配置页：在 App 内填写 Supabase 项目 URL 与 anon key（保存在本机，立即生效）。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/services/cloud_config_service.dart';

class CloudConfigPage extends ConsumerStatefulWidget {
  const CloudConfigPage({super.key});

  @override
  ConsumerState<CloudConfigPage> createState() => _CloudConfigPageState();
}

class _CloudConfigPageState extends ConsumerState<CloudConfigPage> {
  final _form = GlobalKey<FormState>();
  late final _url = TextEditingController(text: AppConfig.hasOverride ? AppConfig.supabaseUrl : '');
  late final _key = TextEditingController(text: AppConfig.hasOverride ? AppConfig.supabaseAnonKey : '');
  late final _redirect = TextEditingController(text: AppConfig.hasOverride ? AppConfig.authRedirectUrl : '');
  bool _hideKey = true;
  bool _busy = false;
  String? _status;
  bool _ok = false;

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _redirect.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() job, String okText) async {
    setState(() => _busy = true);
    final err = await job();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = err == null;
      _status = err == null ? okText : '失败：$err';
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ctl = ref.read(cloudConfigVersionProvider.notifier);
    await _run(() async {
      final err = await ctl.save({
        'url': _url.text.trim(),
        'anon_key': _key.text.trim(),
        'redirect': _redirect.text.trim(),
      });
      return err ?? await ctl.test();
    }, '已保存并连接成功，可以去登录了');
  }

  Future<void> _reset() async {
    _url.clear();
    _key.clear();
    _redirect.clear();
    await _run(() => ref.read(cloudConfigVersionProvider.notifier).save(null),
        AppConfig.cloudEnabled ? '已恢复安装包内置配置' : '已清除，当前为本地模式');
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(cloudConfigVersionProvider);
    final theme = Theme.of(context);
    final source = AppConfig.hasOverride
        ? '当前使用：App 内配置'
        : (AppConfig.cloudEnabled ? '当前使用：安装包内置配置' : '当前：本地模式（未配置云服务）');
    return Scaffold(
      appBar: AppBar(title: const Text('云服务配置')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(source, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('在 Supabase 控制台 Project Settings → API 中复制 Project URL 与 anon（publishable）key。'
                '仅保存在本机，不随备份导出。',
                style: theme.textTheme.bodySmall),
            const SizedBox(height: 16),
            TextFormField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Project URL', hintText: 'https://xxxx.supabase.co'),
              validator: (v) => (v ?? '').trim().isEmpty ? '请填写 URL' : CloudConfigService.validateUrl(v!),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _key,
              obscureText: _hideKey,
              decoration: InputDecoration(
                labelText: 'anon key',
                suffixIcon: IconButton(
                  icon: Icon(_hideKey ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _hideKey = !_hideKey),
                ),
              ),
              validator: (v) => (v ?? '').trim().isEmpty ? '请填写 anon key' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _redirect,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: '邮件回跳地址（可选）', hintText: 'https://sincalaway.github.io/zhanyan/'),
              validator: (v) => CloudConfigService.validateUrl(v ?? ''),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _busy ? null : _save,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.cloud_done_outlined),
              label: const Text('保存并连接'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy || !AppConfig.hasOverride ? null : _reset,
              child: const Text('清除 App 内配置'),
            ),
            if (_status != null) ...[
              const SizedBox(height: 16),
              Text(_status!, style: TextStyle(color: _ok ? Colors.green.shade700 : theme.colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }
}
