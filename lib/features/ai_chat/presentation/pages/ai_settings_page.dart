/// AI 模型配置页：后端模式选择、参数表单、测试连接、连接状态。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/common.dart';
import '../../ai_providers.dart';
import '../../data/models/ai_config.dart';
import '../../data/providers/ai_provider.dart';
import '../../data/providers/api_ai_provider.dart';

enum _ConnState { unknown, testing, ok, failed }

class AiSettingsPage extends ConsumerStatefulWidget {
  const AiSettingsPage({super.key});

  @override
  ConsumerState<AiSettingsPage> createState() => _AiSettingsPageState();
}

class _AiSettingsPageState extends ConsumerState<AiSettingsPage> {
  late AIConfig _cfg = ref.read(aiConfigProvider);
  late final _baseUrl = TextEditingController(text: _cfg.api.baseUrl);
  late final _model = TextEditingController(text: _cfg.api.model);
  final _key = TextEditingController();
  late double _temperature = _cfg.api.temperature;
  bool _keyEdited = false;
  bool _obscure = true;
  _ConnState _conn = _ConnState.unknown;
  String? _connMsg;

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  ApiConfig get _formApi => _cfg.api.copyWith(
        baseUrl: _baseUrl.text.trim(),
        model: _model.text.trim(),
        temperature: _temperature,
      );

  Future<void> _save({bool silent = false}) async {
    await ref.read(aiConfigProvider.notifier).save(
          backend: _cfg.backend,
          api: _formApi,
          apiKey: _key.text,
          updateKey: _keyEdited,
        );
    _keyEdited = false;
    _key.clear();
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
    }
  }

  Future<void> _test() async {
    setState(() {
      _conn = _ConnState.testing;
      _connMsg = null;
    });
    final key = _keyEdited ? _key.text.trim() : ref.read(aiConfigProvider.notifier).apiKey;
    final provider = ApiAIProvider(config: _formApi, apiKey: key);
    try {
      await provider.checkConnection();
      await _save(silent: true);
      if (!mounted) return;
      setState(() {
        _conn = _ConnState.ok;
        _connMsg = '连接成功：${provider.name}';
      });
    } on AIException catch (e) {
      if (!mounted) return;
      setState(() {
        _conn = _ConnState.failed;
        _connMsg = e.message;
      });
    }
  }

  void _applyPreset(ApiPreset p) {
    setState(() {
      _baseUrl.text = p.baseUrl;
      _model.text = p.model;
      _conn = _ConnState.unknown;
    });
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(aiConfigProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 模型配置'),
        actions: [TextButton(onPressed: _save, child: const Text('保存'))],
      ),
      body: ContentConstraint(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Text('推理后端', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Card(
              child: RadioGroup<AIBackend>(
                groupValue: _cfg.backend,
                onChanged: (v) {
                  if (v != null && v.available) setState(() => _cfg = _cfg.copyWith(backend: v));
                },
                child: Column(children: [
                  for (final b in AIBackend.values)
                    RadioListTile<AIBackend>(
                      value: b,
                      enabled: b.available,
                      title: Text(b.label),
                      subtitle: Text(b.available ? b.description : '${b.description}（第三阶段接入）'),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            Text('云端 API（OpenAI 兼容）', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in ApiPreset.all)
                ActionChip(
                  label: Text(p.name),
                  tooltip: p.note,
                  onPressed: () => _applyPreset(p),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _baseUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Base URL', hintText: 'https://api.deepseek.com/v1'),
              onChanged: (_) => setState(() => _conn = _ConnState.unknown),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'API Key',
                hintText: saved.hasApiKey ? '已保存（留空则不修改）' : 'sk-...',
                helperText: '保存在系统安全存储中，不会上传或写入代码',
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              onChanged: (_) => setState(() {
                _keyEdited = true;
                _conn = _ConnState.unknown;
              }),
            ),
            if (saved.hasApiKey)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    await ref.read(aiConfigProvider.notifier).save(apiKey: null, updateKey: true);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已删除 API Key')));
                    }
                  },
                  child: const Text('删除已保存的 Key'),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: const InputDecoration(labelText: '模型名称', hintText: 'deepseek-chat'),
              onChanged: (_) => setState(() => _conn = _ConnState.unknown),
            ),
            const SizedBox(height: 16),
            Row(children: [
              const Text('Temperature'),
              Expanded(
                child: Slider(
                  value: _temperature,
                  min: 0,
                  max: 1.5,
                  divisions: 15,
                  label: _temperature.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _temperature = v),
                ),
              ),
              SizedBox(width: 32, child: Text(_temperature.toStringAsFixed(1))),
            ]),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _conn == _ConnState.testing ? null : _test,
              icon: _conn == _ConnState.testing
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_tethering_rounded),
              label: const Text('测试连接'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
            const SizedBox(height: 12),
            _StatusRow(state: _conn, message: _connMsg),
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.state, this.message});
  final _ConnState state;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color, text) = switch (state) {
      _ConnState.unknown => (Icons.help_outline_rounded, cs.outline, '未测试'),
      _ConnState.testing => (Icons.hourglass_top_rounded, cs.primary, '正在连接…'),
      _ConnState.ok => (Icons.check_circle_rounded, Colors.green.shade600, message ?? '连接成功'),
      _ConnState.failed => (Icons.error_rounded, cs.error, message ?? '连接失败'),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text('连接状态：$text', style: TextStyle(color: color))),
      ]),
    );
  }
}
