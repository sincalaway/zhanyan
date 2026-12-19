/// AI 模型配置页：后端模式选择、参数表单、测试连接、连接状态。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/common.dart';
import '../../ai_providers.dart';
import '../../data/models/ai_config.dart';
import '../../data/providers/api_ai_provider.dart';
import '../../data/providers/ai_provider.dart';
import '../../data/providers/ollama_ai_provider.dart';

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
  // Ollama
  late final _ollamaUrl = TextEditingController(text: _cfg.ollama.baseUrl);
  late final _ollamaModel = TextEditingController(text: _cfg.ollama.model);
  List<String> _ollamaModels = const [];
  List<String> _apiModels = const [];
  String _modelFilter = '';
  bool _loadingModels = false;
  // llama.cpp
  late final _llamaUrl = TextEditingController(text: _cfg.llamaCpp.baseUrl);
  late final _llamaPath = TextEditingController(text: _cfg.llamaCpp.modelPath);
  late int _llamaCtx = _cfg.llamaCpp.contextLength;
  late int _llamaMaxTokens = _cfg.llamaCpp.maxTokens;
  bool _keyEdited = false;
  bool _obscure = true;
  _ConnState _conn = _ConnState.unknown;
  String? _connMsg;

  @override
  void dispose() {
    _baseUrl.dispose();
    _model.dispose();
    _key.dispose();
    _ollamaUrl.dispose();
    _ollamaModel.dispose();
    _llamaUrl.dispose();
    _llamaPath.dispose();
    super.dispose();
  }

  ApiConfig get _formApi => _cfg.api.copyWith(
        baseUrl: _baseUrl.text.trim(),
        model: _model.text.trim(),
        temperature: _temperature,
      );

  OllamaConfig get _formOllama =>
      _cfg.ollama.copyWith(baseUrl: _ollamaUrl.text.trim(), model: _ollamaModel.text.trim(), temperature: _temperature);

  LlamaCppConfig get _formLlama => _cfg.llamaCpp.copyWith(
        baseUrl: _llamaUrl.text.trim(),
        modelPath: _llamaPath.text.trim(),
        contextLength: _llamaCtx,
        maxTokens: _llamaMaxTokens,
        temperature: _temperature,
      );

  AIConfig get _formConfig =>
      _cfg.copyWith(api: _formApi, ollama: _formOllama, llamaCpp: _formLlama);

  Future<void> _fetchOllamaModels() async {
    setState(() => _loadingModels = true);
    try {
      final models = await OllamaAIProvider(config: _formOllama).listModels();
      if (!mounted) return;
      setState(() => _ollamaModels = models);
      if (models.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('还没有模型，先运行 ollama pull qwen2.5:7b')));
      }
    } on AIException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  Future<void> _fetchApiModels() async {
    setState(() => _loadingModels = true);
    try {
      final key = _keyEdited ? _key.text.trim() : ref.read(aiConfigProvider.notifier).apiKey;
      final models = await ApiAIProvider(config: _formApi, apiKey: key).listModels();
      if (!mounted) return;
      setState(() {
        _apiModels = models;
        _modelFilter = '';
      });
      if (models.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('该服务没有返回模型列表，请手动填写模型名称')));
      }
    } on AIException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  Future<void> _save({bool silent = false}) async {
    await ref.read(aiConfigProvider.notifier).save(
          backend: _cfg.backend,
          api: _formApi,
          ollama: _formOllama,
          llamaCpp: _formLlama,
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
    final provider = buildAIProvider(_formConfig, key);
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
      _apiModels = const [];
      _conn = _ConnState.unknown;
    });
  }

  List<Widget> _ollamaForm(ThemeData theme) => [
        Text('本地 Ollama', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text('电脑上安装 Ollama 后运行 `ollama pull qwen2.5:7b`。手机连电脑时，地址填电脑的局域网 IP，并以 OLLAMA_HOST=0.0.0.0 启动；网页版还需 OLLAMA_ORIGINS=*。',
            style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(
          controller: _ollamaUrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: '服务地址', hintText: 'http://localhost:11434'),
          onChanged: (_) => setState(() => _conn = _ConnState.unknown),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _ollamaModel,
              decoration: const InputDecoration(labelText: '模型', hintText: 'qwen2.5:7b'),
              onChanged: (_) => setState(() => _conn = _ConnState.unknown),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _loadingModels ? null : _fetchOllamaModels,
            child: _loadingModels
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('获取模型'),
          ),
        ]),
        if (_ollamaModels.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in _ollamaModels)
              ChoiceChip(
                label: Text(m),
                selected: _ollamaModel.text == m,
                onSelected: (_) => setState(() {
                  _ollamaModel.text = m;
                  _conn = _ConnState.unknown;
                }),
              ),
          ]),
        ],
      ];

  List<Widget> _llamaForm(ThemeData theme) => [
        Text('本地 llama.cpp', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text('先在电脑上启动 llama-server（命令见下方），模型文件与上下文长度在启动时指定。', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        TextField(
          controller: _llamaUrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(labelText: '服务地址', hintText: 'http://localhost:8080'),
          onChanged: (_) => setState(() => _conn = _ConnState.unknown),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _llamaPath,
          decoration: const InputDecoration(labelText: '模型文件路径（GGUF）', hintText: '~/models/qwen2.5-3b-instruct-q4_k_m.gguf'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Row(children: [
          const SizedBox(width: 96, child: Text('上下文长度')),
          Expanded(
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 2048, label: Text('2K')),
                ButtonSegment(value: 4096, label: Text('4K')),
                ButtonSegment(value: 8192, label: Text('8K')),
              ],
              selected: {_llamaCtx},
              onSelectionChanged: (v) => setState(() => _llamaCtx = v.first),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const SizedBox(width: 96, child: Text('单次回复上限')),
          Expanded(
            child: Slider(
              value: _llamaMaxTokens.toDouble(),
              min: 128,
              max: 1024,
              divisions: 7,
              label: '$_llamaMaxTokens',
              onChanged: (v) => setState(() => _llamaMaxTokens = v.round()),
            ),
          ),
          SizedBox(width: 40, child: Text('$_llamaMaxTokens')),
        ]),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(_formLlama.launchCommand,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ),
      ];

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
                  if (v != null) {
                    setState(() {
                      _cfg = _cfg.copyWith(backend: v);
                      _conn = _ConnState.unknown;
                    });
                  }
                },
                child: Column(children: [
                  for (final b in AIBackend.values)
                    RadioListTile<AIBackend>(
                      value: b,
                      enabled: b.available,
                      title: Text(b.label),
                      subtitle: Text(b.description),
                    ),
                ]),
              ),
            ),
            const SizedBox(height: 16),
            if (_cfg.backend == AIBackend.ollama) ..._ollamaForm(theme),
            if (_cfg.backend == AIBackend.llamaCpp) ..._llamaForm(theme),
            if (_cfg.backend == AIBackend.api) ...[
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
            Builder(builder: (_) {
              final p = ApiPreset.forUrl(_baseUrl.text);
              if (p == null) {
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('其他兼容 OpenAI 接口的服务（vLLM、LM Studio、one-api 等）直接填 Base URL 即可',
                      style: theme.textTheme.bodySmall),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(p.keyUrl == null ? '${p.name}：${p.note}' : '${p.name}：${p.note}。Key 申请：${p.keyUrl}',
                    style: theme.textTheme.bodySmall),
              );
            }),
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
                hintText: saved.hasApiKey
                    ? '已保存（留空则不修改）'
                    : (_formApi.keyOptional ? '本地服务可留空' : 'sk-...'),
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
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _model,
                  decoration: const InputDecoration(labelText: '模型名称', hintText: 'deepseek-chat'),
                  onChanged: (_) => setState(() => _conn = _ConnState.unknown),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _loadingModels ? null : _fetchApiModels,
                child: _loadingModels
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('获取模型'),
              ),
            ]),
            if (_apiModels.isNotEmpty) ...[
              if (_apiModels.length > 12) ...[
                const SizedBox(height: 8),
                TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    hintText: '筛选 ${_apiModels.length} 个模型（如 free、qwen、deepseek）',
                  ),
                  onChanged: (v) => setState(() => _modelFilter = v.trim().toLowerCase()),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final m in _apiModels.where((m) => m.toLowerCase().contains(_modelFilter)).take(40))
                  ChoiceChip(
                    label: Text(m),
                    selected: _model.text == m,
                    onSelected: (_) => setState(() {
                      _model.text = m;
                      _conn = _ConnState.unknown;
                    }),
                  ),
              ]),
            ],
            ],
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
