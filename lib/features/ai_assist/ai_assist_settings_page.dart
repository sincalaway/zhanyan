/// AI 助手设置页（/ai-assist）：关闭 / 沿用 AI 陪练 / 单独配置一个 OpenAI 兼容接口。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../ai_chat/ai_providers.dart';
import '../ai_chat/data/models/ai_config.dart';
import '../ai_chat/data/models/chat_message.dart';
import '../ai_chat/data/providers/ai_provider.dart';
import '../ai_chat/data/providers/api_ai_provider.dart';
import 'ai_assist.dart';

class AiAssistSettingsPage extends ConsumerStatefulWidget {
  const AiAssistSettingsPage({super.key});

  @override
  ConsumerState<AiAssistSettingsPage> createState() => _AiAssistSettingsPageState();
}

class _AiAssistSettingsPageState extends ConsumerState<AiAssistSettingsPage> {
  late AssistConfig _cfg = ref.read(assistConfigProvider);
  late final _baseUrl = TextEditingController(text: _cfg.api.baseUrl);
  late final _model = TextEditingController(text: _cfg.api.model);
  final _key = TextEditingController();
  bool _keyEdited = false;
  bool _obscure = true;
  bool _busy = false;
  String? _status;
  bool _ok = false;
  List<String> _models = const [];
  String _filter = '';

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  ApiConfig get _formApi => _cfg.api.copyWith(baseUrl: _baseUrl.text.trim(), model: _model.text.trim(), maxTokens: 1200);
  String? get _formKey => _keyEdited ? _key.text.trim() : ref.read(assistConfigProvider.notifier).apiKey;

  Future<void> _save({bool silent = false}) async {
    await ref.read(assistConfigProvider.notifier).save(
          mode: _cfg.mode,
          api: _formApi,
          apiKey: _keyEdited ? _key.text : null,
          updateKey: _keyEdited,
        );
    _keyEdited = false;
    _key.clear();
    if (!silent && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
  }

  Future<void> _setMode(AssistMode m) async {
    setState(() => _cfg = _cfg.copyWith(mode: m));
    await ref.read(assistConfigProvider.notifier).save(mode: m);
  }

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final AIProvider ai = _cfg.mode == AssistMode.custom
          ? ApiAIProvider(config: _formApi, apiKey: _formKey)
          : buildAIProvider(ref.read(aiConfigProvider), ref.read(aiConfigProvider.notifier).apiKey);
      final reply = await ai.chat(const [ChatMessage.user('Reply with exactly: OK')]);
      if (_cfg.mode == AssistMode.custom) await _save(silent: true);
      setState(() {
        _ok = true;
        _status = '连接成功：${ai.name}（回复：${reply.trim().split('\n').first}）';
      });
    } on AIException catch (e) {
      setState(() {
        _ok = false;
        _status = e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _fetchModels() async {
    setState(() => _busy = true);
    try {
      final models = await ApiAIProvider(config: _formApi, apiKey: _formKey).listModels();
      setState(() {
        _models = models;
        _filter = '';
      });
      if (models.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('该服务没有返回模型列表，请手动填写')));
      }
    } on AIException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saved = ref.watch(assistConfigProvider);
    final active = ref.watch(aiAssistProvider);
    final chatReady = ref.watch(aiConfigProvider).ready;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 助手'),
        actions: [if (_cfg.mode == AssistMode.custom) TextButton(onPressed: _save, child: const Text('保存'))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('配置后，查词页可「AI 造例句」，阅读页每段可「AI 解析长难句」，跟读评分后可「AI 点评发音」。不配置不影响任何其他功能。',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Card(
            child: Column(children: [
              for (final m in AssistMode.values)
                RadioListTile<AssistMode>(
                  value: m,
                  groupValue: _cfg.mode,
                  onChanged: (v) => _setMode(v!),
                  title: Text(m.label),
                  subtitle: Text(m == AssistMode.followChat && !chatReady ? '${m.description}（AI 陪练还没配置）' : m.description),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(active != null ? Icons.check_circle_rounded : Icons.info_outline_rounded,
                color: active != null ? Colors.green.shade600 : theme.colorScheme.outline),
            title: Text(active != null ? '已启用：${active.name}' : '未启用'),
            trailing: _cfg.mode == AssistMode.followChat
                ? TextButton(onPressed: () => context.push('/ai-settings'), child: const Text('去配置陪练'))
                : null,
          ),
          if (_cfg.mode == AssistMode.custom) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in ApiPreset.all)
                ActionChip(
                  label: Text(p.name),
                  tooltip: p.note,
                  onPressed: () => setState(() {
                    _baseUrl.text = p.baseUrl;
                    _model.text = p.model;
                    _models = const [];
                    _status = null;
                  }),
                ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _baseUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Base URL', hintText: 'https://openrouter.ai/api/v1'),
              onChanged: (_) => setState(() => _status = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'API Key',
                hintText: saved.hasKey ? '已保存（留空则不修改）' : (_formApi.keyOptional ? '本地服务可留空' : 'sk-...'),
                helperText: '只给 AI 助手用，保存在系统安全存储中',
                suffixIcon: IconButton(
                  icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              onChanged: (_) => setState(() => _keyEdited = true),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _model,
                  decoration: const InputDecoration(labelText: '模型名称', hintText: 'deepseek-chat'),
                  onChanged: (_) => setState(() => _status = null),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _busy ? null : _fetchModels, child: const Text('获取模型')),
            ]),
            if (_models.isNotEmpty) ...[
              if (_models.length > 12) ...[
                const SizedBox(height: 8),
                TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    hintText: '筛选 ${_models.length} 个模型',
                  ),
                  onChanged: (v) => setState(() => _filter = v.trim().toLowerCase()),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in _models.where((m) => m.toLowerCase().contains(_filter)).take(40))
                  ChoiceChip(
                    label: Text(m),
                    selected: _model.text == m,
                    onSelected: (_) => setState(() => _model.text = m),
                  ),
              ]),
            ],
          ],
          if (_cfg.mode != AssistMode.off) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _test,
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.wifi_tethering_rounded),
              label: const Text('测试连接'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Text(_status!, style: TextStyle(color: _ok ? Colors.green.shade700 : theme.colorScheme.error)),
            ],
          ],
        ],
      ),
    );
  }
}
