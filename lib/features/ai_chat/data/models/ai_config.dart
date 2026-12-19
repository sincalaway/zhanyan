/// AI 后端配置。API Key 不在这里，单独存放在系统安全存储（见 AiConfigRepository）。
library;

enum AIBackend {
  api('云端 API', 'OpenAI 兼容接口'),
  ollama('Ollama', '本地，默认 http://localhost:11434'),
  llamaCpp('llama.cpp', '本地 llama-server，默认端口 8080');

  const AIBackend(this.label, this.description);
  final String label;
  final String description;

  bool get available => true;
}

/// 本地 Ollama 配置。
class OllamaConfig {
  const OllamaConfig({this.baseUrl = 'http://localhost:11434', this.model = 'qwen2.5:7b', this.temperature = 0.7});
  final String baseUrl;
  final String model;
  final double temperature;

  String get normalizedBaseUrl => _trimSlash(baseUrl);

  OllamaConfig copyWith({String? baseUrl, String? model, double? temperature}) => OllamaConfig(
      baseUrl: baseUrl ?? this.baseUrl, model: model ?? this.model, temperature: temperature ?? this.temperature);
  Map<String, dynamic> toJson() => {'baseUrl': baseUrl, 'model': model, 'temperature': temperature};
  factory OllamaConfig.fromJson(Map<dynamic, dynamic> j) => OllamaConfig(
        baseUrl: (j['baseUrl'] ?? 'http://localhost:11434') as String,
        model: (j['model'] ?? 'qwen2.5:7b') as String,
        temperature: ((j['temperature'] ?? 0.7) as num).toDouble(),
      );
}

/// 本地 llama.cpp（llama-server）配置。
///
/// 模型文件与上下文长度在启动 llama-server 时指定（`-m model.gguf -c 4096`），
/// 这里记录的 [contextLength] 用于限制发送的历史长度，[maxTokens] 控制单次回复长度。
class LlamaCppConfig {
  const LlamaCppConfig({
    this.baseUrl = 'http://localhost:8080',
    this.modelPath = '',
    this.contextLength = 4096,
    this.maxTokens = 512,
    this.temperature = 0.7,
  });
  final String baseUrl;

  /// GGUF 模型文件路径（仅用于展示与启动命令提示）。
  final String modelPath;
  final int contextLength;
  final int maxTokens;
  final double temperature;

  String get normalizedBaseUrl => _trimSlash(baseUrl);

  /// 推荐的启动命令。
  String get launchCommand =>
      'llama-server -m ${modelPath.isEmpty ? 'model.gguf' : modelPath} -c $contextLength --host 0.0.0.0 --port ${Uri.tryParse(normalizedBaseUrl)?.port ?? 8080}';

  LlamaCppConfig copyWith({String? baseUrl, String? modelPath, int? contextLength, int? maxTokens, double? temperature}) =>
      LlamaCppConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        modelPath: modelPath ?? this.modelPath,
        contextLength: contextLength ?? this.contextLength,
        maxTokens: maxTokens ?? this.maxTokens,
        temperature: temperature ?? this.temperature,
      );
  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'modelPath': modelPath,
        'contextLength': contextLength,
        'maxTokens': maxTokens,
        'temperature': temperature,
      };
  factory LlamaCppConfig.fromJson(Map<dynamic, dynamic> j) => LlamaCppConfig(
        baseUrl: (j['baseUrl'] ?? 'http://localhost:8080') as String,
        modelPath: (j['modelPath'] ?? '') as String,
        contextLength: ((j['contextLength'] ?? 4096) as num).toInt(),
        maxTokens: ((j['maxTokens'] ?? 512) as num).toInt(),
        temperature: ((j['temperature'] ?? 0.7) as num).toDouble(),
      );
}

String _trimSlash(String url) {
  var u = url.trim();
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  if (u.endsWith('/v1')) u = u.substring(0, u.length - 3);
  return u;
}

/// 地址是否指向本机 / 局域网（本地推理服务通常不需要 API Key）。
bool isLocalBaseUrl(String url) {
  final host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  if (host.isEmpty) return false;
  if (host == 'localhost' || host.endsWith('.local') || host == '::1' || host == '[::1]') return true;
  final p = host.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.any((e) => e == null)) return false;
  final a = p[0]!, b = p[1]!;
  return a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31) || (a == 169 && b == 254);
}

/// 云端 API 常用服务商预设（均为 OpenAI 兼容接口）。
class ApiPreset {
  const ApiPreset(this.name, this.baseUrl, this.model, this.note, {this.keyUrl, this.keyOptional = false});
  final String name;
  final String baseUrl;
  final String model;
  final String note;

  /// 申请 API Key 的页面。
  final String? keyUrl;

  /// 不需要 API Key（本地服务）。
  final bool keyOptional;

  static ApiPreset? forUrl(String url) {
    final u = url.trim().replaceAll(RegExp(r'/+$'), '');
    final host = Uri.tryParse(u)?.host;
    return all.where((p) => p.baseUrl == u).firstOrNull ??
        all.where((p) => !p.keyOptional && Uri.tryParse(p.baseUrl)?.host == host).firstOrNull;
  }

  static const all = [
    ApiPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat', '中文好、价格低'),
    ApiPreset('通义千问', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus', '阿里云百炼，有免费额度'),
    ApiPreset('智谱 GLM', 'https://open.bigmodel.cn/api/paas/v4', 'glm-4-flash', 'glm-4-flash 免费'),
    ApiPreset('硅基流动', 'https://api.siliconflow.cn/v1', 'Qwen/Qwen2.5-7B-Instruct', '部分模型免费'),
    ApiPreset('OpenRouter', 'https://openrouter.ai/api/v1', 'openrouter/auto',
        '一个 Key 用几百个模型，含免费模型（名称带 :free），可点「获取模型」挑选', keyUrl: 'https://openrouter.ai/keys'),
    ApiPreset('英伟达 NVIDIA', 'https://integrate.api.nvidia.com/v1', 'google/gemma-3-12b-it',
        'NVIDIA NIM，在 build.nvidia.com 申请 Key（nvapi- 开头），有免费额度；接口不支持跨域，网页版无法使用，请用 App', keyUrl: 'https://build.nvidia.com'),
    ApiPreset('B.AI', 'https://api.b.ai/v1', 'gpt-5-mini', '多模型聚合，可点「获取模型」查看当前 Key 可用的模型',
        keyUrl: 'https://chat.b.ai/key'),
    ApiPreset('AMD Lemonade', 'http://localhost:13305/api/v1', '',
        'AMD Ryzen AI / Radeon 电脑上的本地 Lemonade Server，无需 Key；手机使用时把 localhost 换成电脑的局域网 IP',
        keyOptional: true),
    ApiPreset('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini', '需海外网络'),
  ];
}

class ApiConfig {
  const ApiConfig({
    this.baseUrl = 'https://api.deepseek.com/v1',
    this.model = 'deepseek-chat',
    this.temperature = 0.7,
    this.maxTokens = 800,
  });

  final String baseUrl;
  final String model;
  final double temperature;
  final int maxTokens;

  /// 本地服务（localhost / 局域网）或预设标明无需 Key。
  bool get keyOptional => isLocalBaseUrl(baseUrl) || (ApiPreset.forUrl(baseUrl)?.keyOptional ?? false);

  /// 规范化：去掉末尾的 `/` 和误填的 `/chat/completions`。
  String get normalizedBaseUrl {
    var u = baseUrl.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.endsWith('/chat/completions')) u = u.substring(0, u.length - '/chat/completions'.length);
    return u;
  }

  ApiConfig copyWith({String? baseUrl, String? model, double? temperature, int? maxTokens}) => ApiConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        temperature: temperature ?? this.temperature,
        maxTokens: maxTokens ?? this.maxTokens,
      );

  Map<String, dynamic> toJson() =>
      {'baseUrl': baseUrl, 'model': model, 'temperature': temperature, 'maxTokens': maxTokens};

  factory ApiConfig.fromJson(Map<dynamic, dynamic> j) => ApiConfig(
        baseUrl: (j['baseUrl'] ?? const ApiConfig().baseUrl) as String,
        model: (j['model'] ?? const ApiConfig().model) as String,
        temperature: ((j['temperature'] ?? 0.7) as num).toDouble(),
        maxTokens: ((j['maxTokens'] ?? 800) as num).toInt(),
      );
}

class AIConfig {
  const AIConfig({
    this.backend = AIBackend.api,
    this.api = const ApiConfig(),
    this.ollama = const OllamaConfig(),
    this.llamaCpp = const LlamaCppConfig(),
    this.hasApiKey = false,
  });

  final AIBackend backend;
  final ApiConfig api;
  final OllamaConfig ollama;
  final LlamaCppConfig llamaCpp;

  /// 安全存储中是否已保存 API Key（Key 本身不放进内存状态）。
  final bool hasApiKey;

  AIConfig copyWith({
    AIBackend? backend,
    ApiConfig? api,
    OllamaConfig? ollama,
    LlamaCppConfig? llamaCpp,
    bool? hasApiKey,
  }) =>
      AIConfig(
        backend: backend ?? this.backend,
        api: api ?? this.api,
        ollama: ollama ?? this.ollama,
        llamaCpp: llamaCpp ?? this.llamaCpp,
        hasApiKey: hasApiKey ?? this.hasApiKey,
      );

  /// 当前后端是否已具备对话所需配置（云端需要 Key，本地只需地址）。
  bool get ready => backend != AIBackend.api || hasApiKey || api.keyOptional;

  Map<String, dynamic> toJson() =>
      {'backend': backend.name, 'api': api.toJson(), 'ollama': ollama.toJson(), 'llamaCpp': llamaCpp.toJson()};

  factory AIConfig.fromJson(Map<dynamic, dynamic> j, {bool hasApiKey = false}) => AIConfig(
        backend: AIBackend.values.firstWhere((b) => b.name == j['backend'], orElse: () => AIBackend.api),
        api: j['api'] is Map ? ApiConfig.fromJson(j['api'] as Map) : const ApiConfig(),
        ollama: j['ollama'] is Map ? OllamaConfig.fromJson(j['ollama'] as Map) : const OllamaConfig(),
        llamaCpp: j['llamaCpp'] is Map ? LlamaCppConfig.fromJson(j['llamaCpp'] as Map) : const LlamaCppConfig(),
        hasApiKey: hasApiKey,
      );
}
