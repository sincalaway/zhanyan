/// 全局 AI 助手：一个可选的 AI 接口，配置后查词、阅读、跟读评测等功能都能调用它
/// （AI 造例句、解析长难句、点评发音）；不配置时这些按钮不出现，其他功能完全不受影响。
///
/// 三种模式：关闭 / 沿用「AI 陪练」的配置 / 单独配置一个 OpenAI 兼容接口
/// （单独配置的 Key 存在系统安全存储，与陪练的 Key 互不影响）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

import '../../core/providers.dart';
import '../ai_chat/ai_providers.dart';
import '../ai_chat/data/models/ai_config.dart';
import '../ai_chat/data/models/chat_message.dart';
import '../ai_chat/data/providers/ai_provider.dart';
import '../ai_chat/data/providers/api_ai_provider.dart';
import '../ai_chat/data/repositories/ai_config_repository.dart';

enum AssistMode {
  off('关闭', '不使用 AI 助手，相关按钮不显示'),
  followChat('沿用 AI 陪练的接口', '与「AI 模型配置」共用同一个模型'),
  custom('单独配置', '为助手功能单独指定一个 OpenAI 兼容接口');

  const AssistMode(this.label, this.description);
  final String label;
  final String description;
}

class AssistConfig {
  const AssistConfig({this.mode = AssistMode.off, this.api = const ApiConfig(), this.hasKey = false});

  final AssistMode mode;

  /// 单独配置时使用的接口（[AssistMode.custom]）。
  final ApiConfig api;
  final bool hasKey;

  /// 单独配置是否填完整（地址、模型，以及非本地服务的 Key）。
  bool get customReady =>
      api.normalizedBaseUrl.isNotEmpty && api.model.trim().isNotEmpty && (hasKey || api.keyOptional);

  AssistConfig copyWith({AssistMode? mode, ApiConfig? api, bool? hasKey}) =>
      AssistConfig(mode: mode ?? this.mode, api: api ?? this.api, hasKey: hasKey ?? this.hasKey);

  Map<String, dynamic> toJson() => {'mode': mode.name, 'api': api.toJson()};

  factory AssistConfig.fromJson(Map<dynamic, dynamic> j, {bool hasKey = false}) => AssistConfig(
        mode: AssistMode.values.firstWhere((m) => m.name == j['mode'], orElse: () => AssistMode.off),
        api: j['api'] is Map ? ApiConfig.fromJson(j['api'] as Map) : const ApiConfig(),
        hasKey: hasKey,
      );
}

class AssistConfigRepository {
  AssistConfigRepository(this._box, this._secrets);
  final Box _box;
  final SecretStore _secrets;

  static const _configKey = 'ai_assist_config';
  static const keyName = 'zhanyan_ai_assist_key';

  AssistConfig loadSync() {
    final raw = _box.get(_configKey);
    return raw is Map ? AssistConfig.fromJson(raw) : const AssistConfig();
  }

  Future<void> save(AssistConfig c) => _box.put(_configKey, c.toJson());
  Future<String?> readKey() => _secrets.read(keyName);
  Future<void> saveKey(String? key) async {
    final k = key?.trim() ?? '';
    if (k.isEmpty) {
      await _secrets.delete(keyName);
    } else {
      await _secrets.write(keyName, k);
    }
  }
}

final assistConfigRepositoryProvider = Provider<AssistConfigRepository>(
    (ref) => AssistConfigRepository(ref.watch(localStoreProvider).settings, ref.watch(secretStoreProvider)));

class AssistConfigNotifier extends Notifier<AssistConfig> {
  String? _key;
  String? get apiKey => _key;
  AssistConfigRepository get _repo => ref.read(assistConfigRepositoryProvider);

  @override
  AssistConfig build() {
    unawaited(_repo.readKey().then((k) {
      _key = (k?.isEmpty ?? true) ? null : k;
      if (ref.mounted) state = state.copyWith(hasKey: _key != null);
    }));
    return _repo.loadSync();
  }

  Future<void> save({AssistMode? mode, ApiConfig? api, String? apiKey, bool updateKey = false}) async {
    if (updateKey) {
      await _repo.saveKey(apiKey);
      _key = (apiKey?.trim().isEmpty ?? true) ? null : apiKey!.trim();
    }
    final next = state.copyWith(mode: mode, api: api, hasKey: _key != null);
    await _repo.save(next);
    state = next;
  }
}

final assistConfigProvider = NotifierProvider<AssistConfigNotifier, AssistConfig>(AssistConfigNotifier.new);

/// 当前可用的 AI 助手；没有配置（或配置不完整）时为 null，界面据此隐藏 AI 按钮。
final aiAssistProvider = Provider<AIProvider?>((ref) {
  final c = ref.watch(assistConfigProvider);
  switch (c.mode) {
    case AssistMode.off:
      return null;
    case AssistMode.followChat:
      final chat = ref.watch(aiConfigProvider);
      return chat.ready ? ref.watch(aiProviderProvider) : null;
    case AssistMode.custom:
      if (!c.customReady) return null;
      return ApiAIProvider(config: c.api, apiKey: ref.read(assistConfigProvider.notifier).apiKey);
  }
});

/// 各功能的提示词（输出简体中文、纯文本，适合手机上直接阅读）。
abstract final class AssistPrompts {
  static const _style = '用简体中文回答，面向中国英语学习者；只输出纯文本，不要用 Markdown 符号（如 #、**、表格），用编号和短行分点。';

  /// 阅读：解析长难句。
  static List<ChatMessage> explainSentences(String passage) => [
        const ChatMessage.system('你是经验丰富的英语老师。$_style'),
        ChatMessage.user('请解析下面这段英文里的长难句：\n'
            '1. 挑出最难的 1~3 个句子；\n'
            '2. 每句先给出主干（主语、谓语、宾语/表语），再说明从句、非谓语、插入语等修饰成分分别修饰什么；\n'
            '3. 解释关键语法点和难词（附音标）；\n'
            '4. 最后给出通顺的中文译文。\n\n'
            '段落：\n$passage'),
      ];

  /// 查词：造例句。
  static List<ChatMessage> makeExamples(String word, String meaning) => [
        const ChatMessage.system('你是英语词汇老师。$_style'),
        ChatMessage.user('请为单词「$word」${meaning.trim().isEmpty ? '' : '（释义：${meaning.trim()}）'}造 3 个地道例句，'
            '难度从易到难，尽量覆盖不同词义或常见搭配。\n'
            '格式：\n1. 英文例句\n   中文翻译\n   搭配：……\n'
            '最后用一行写出最值得记住的一个搭配或易混词提醒。'),
      ];

  /// 跟读评测：点评发音。
  static List<ChatMessage> reviewPronunciation({
    required String reference,
    required String recognized,
    required int overall,
    required int accuracy,
    required int fluency,
    required int completeness,
    required List<String> weakWords,
  }) =>
      [
        const ChatMessage.system('你是耐心的英语口语老师。$_style'),
        ChatMessage.user('学生刚跟读了一句英文，请根据语音识别结果点评他的发音。\n'
            '原文：$reference\n'
            '识别结果：${recognized.isEmpty ? '（几乎没识别到）' : recognized}\n'
            '评分：总分 $overall，准确度 $accuracy，流利度 $fluency，完整度 $completeness\n'
            '${weakWords.isEmpty ? '' : '得分低或漏读的词：${weakWords.join('、')}\n'}'
            '请给出：1. 一句总体评价；2. 2~3 个最需要改进的词，说明正确读法（音标、重音、连读或失爆等）；'
            '3. 一个具体的练习建议。识别结果可能有误差，不要过度苛责。总字数不超过 200 字。'),
      ];

  /// 去掉模型仍可能输出的 Markdown 标记。
  static String clean(String s) => s
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll(RegExp(r'^#{1,6}\s*', multiLine: true), '')
      .replaceAll(RegExp(r'^\s*[-*]\s+', multiLine: true), '• ');
}
