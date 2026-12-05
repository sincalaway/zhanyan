/// AI 后端配置。API Key 不在这里，单独存放在系统安全存储（见 AiConfigRepository）。
library;

enum AIBackend {
  api('云端 API', 'OpenAI 兼容接口'),
  ollama('Ollama', '本地，默认 http://localhost:11434'),
  llamaCpp('llama.cpp', '本地 llama-server，默认端口 8080');

  const AIBackend(this.label, this.description);
  final String label;
  final String description;

  /// 第二阶段只实现了云端 API；本地后端在第三阶段接入。
  bool get available => this == api;
}

/// 云端 API 常用服务商预设（均为 OpenAI 兼容接口）。
class ApiPreset {
  const ApiPreset(this.name, this.baseUrl, this.model, this.note);
  final String name;
  final String baseUrl;
  final String model;
  final String note;

  static const all = [
    ApiPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat', '中文好、价格低'),
    ApiPreset('通义千问', 'https://dashscope.aliyuncs.com/compatible-mode/v1', 'qwen-plus', '阿里云百炼，有免费额度'),
    ApiPreset('智谱 GLM', 'https://open.bigmodel.cn/api/paas/v4', 'glm-4-flash', 'glm-4-flash 免费'),
    ApiPreset('硅基流动', 'https://api.siliconflow.cn/v1', 'Qwen/Qwen2.5-7B-Instruct', '部分模型免费'),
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
  const AIConfig({this.backend = AIBackend.api, this.api = const ApiConfig(), this.hasApiKey = false});

  final AIBackend backend;
  final ApiConfig api;

  /// 安全存储中是否已保存 API Key（Key 本身不放进内存状态）。
  final bool hasApiKey;

  AIConfig copyWith({AIBackend? backend, ApiConfig? api, bool? hasApiKey}) => AIConfig(
        backend: backend ?? this.backend,
        api: api ?? this.api,
        hasApiKey: hasApiKey ?? this.hasApiKey,
      );

  Map<String, dynamic> toJson() => {'backend': backend.name, 'api': api.toJson()};

  factory AIConfig.fromJson(Map<dynamic, dynamic> j, {bool hasApiKey = false}) => AIConfig(
        backend: AIBackend.values.firstWhere((b) => b.name == j['backend'], orElse: () => AIBackend.api),
        api: j['api'] is Map ? ApiConfig.fromJson(j['api'] as Map) : const ApiConfig(),
        hasApiKey: hasApiKey,
      );
}
