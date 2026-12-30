/// 识别引擎选择：自动 / 谷歌（系统识别）/ 离线（TinyASR，不可用时 sherpa-onnx）。
library;

import 'package:flutter/foundation.dart';

import 'speech_recognizer.dart';

enum AsrEngine {
  auto('自动', '已下载离线模型时用离线识别（更准）；否则先用系统识别，听不懂英语时自动改用离线'),
  google('谷歌 / 系统识别', '识别准确，需要谷歌语音服务（多数国产手机没有）'),
  offline('离线识别', 'TinyASR / sherpa-onnx，本机运行，无需网络和谷歌服务');

  const AsrEngine(this.label, this.description);
  final String label;
  final String description;

  static AsrEngine parse(Object? v) => AsrEngine.values.firstWhere((e) => e.name == v, orElse: () => AsrEngine.auto);
}

/// 「自动」模式：
/// - 离线模型已下载：直接用离线识别（v1.8.0 起离线识别比多数国产手机自带的系统识别准得多）；
///   离线识别本身用不了（原生库加载失败等）时才回到系统识别；
/// - 没下载离线模型：先试系统识别；没有识别服务、连续两次没听清、或识别出的全是中文（系统识别不支持英语），
///   就改用离线识别并**持久记住**（[onDetected]），下次启动不再重试系统识别；此时若模型未下载，提示去下载。
class AutoSpeechRecognizer implements SpeechRecognizer, PreloadableRecognizer {
  AutoSpeechRecognizer({
    required this.system,
    required this.offline,
    this.onDetected,
    this.offlineInstalled,
    bool? systemAvailable,
  }) : _systemAvailable = systemAvailable;

  final SpeechRecognizer system;
  final SpeechRecognizer offline;

  /// 检测结果回调（true = 系统识别可用），用于设置页展示并持久保存。
  final void Function(bool systemAvailable)? onDetected;

  /// 离线模型是否已下载。
  final Future<bool> Function()? offlineInstalled;

  bool? _systemAvailable;
  bool _offlineBroken = false;
  SpeechRecognizer? _active;

  /// 系统识别连续「没听清」的次数：连续 2 次就认为系统识别不支持英语，改用离线识别。
  int _systemNoMatch = 0;
  static const noMatchSwitchThreshold = 2;

  @visibleForTesting
  bool? get systemAvailable => _systemAvailable;

  @override
  String get name => _active?.name ?? '自动';

  /// 会用离线识别时（模型已下载，或已知系统识别不可用）提前加载离线模型。
  @override
  Future<void> preload() async {
    final o = offline;
    if (_offlineBroken || o is! PreloadableRecognizer) return;
    if (_systemAvailable == false || (await offlineInstalled?.call() ?? false)) {
      await (o as PreloadableRecognizer).preload();
    }
  }

  @override
  Future<void> ensureReady() async {
    if (!_offlineBroken && (_systemAvailable == false || (await offlineInstalled?.call() ?? false))) {
      try {
        await offline.ensureReady();
        _active = offline;
        return;
      } on RecognitionException catch (e) {
        // 模型没下载且系统识别已知不可用：提示下载；离线引擎坏了：回到系统识别
        if (_systemAvailable == false && e.type == RecognitionErrorType.modelMissing) rethrow;
        if (e.type == RecognitionErrorType.notAvailable) _offlineBroken = true;
        if (_systemAvailable == false && !_offlineBroken) rethrow;
      }
    }
    try {
      await system.ensureReady();
      _systemAvailable = true;
      _active = system;
    } on RecognitionException catch (e) {
      if (e.type != RecognitionErrorType.notAvailable) rethrow; // 权限问题照常提示
      _systemAvailable = false;
      _active = offline;
      onDetected?.call(false);
      await offline.ensureReady();
      return;
    }
    onDetected?.call(true);
  }

  @override
  Future<String> recognize({
    required String localeId,
    required bool onDevice,
    List<String> hints = const [],
    Duration listenFor = const Duration(seconds: 30),
    void Function(double level)? onLevel,
    void Function(String partial)? onPartial,
  }) async {
    await ensureReady();
    Future<String> run(SpeechRecognizer r) => r.recognize(
          localeId: localeId,
          onDevice: onDevice,
          hints: hints,
          listenFor: listenFor,
          onLevel: onLevel,
          onPartial: onPartial,
        );
    try {
      final text = await run(_active!);
      if (identical(_active, system)) {
        if (!looksEnglish(text)) {
          _noteSystemNoMatch();
        } else {
          _systemNoMatch = 0;
        }
      }
      return text;
    } on RecognitionException catch (e) {
      if (identical(_active, system) && e.type == RecognitionErrorType.noMatch) _noteSystemNoMatch();
      // 系统识别出了说不清的错（unknown）也试一次离线识别，而不是直接报「识别出错了」
      final fallback = identical(_active, system) &&
          (e.type == RecognitionErrorType.offlineUnavailable ||
              e.type == RecognitionErrorType.notAvailable ||
              e.type == RecognitionErrorType.unknown ||
              (onDevice && e.type == RecognitionErrorType.network));
      if (!fallback) rethrow;
      try {
        await offline.ensureReady();
      } on RecognitionException catch (o) {
        // 离线模型也没有：给出原错误，或提示去下载模型
        if (o.type == RecognitionErrorType.modelMissing) throw const RecognitionException(RecognitionErrorType.modelMissing);
        rethrow;
      }
      if (e.type == RecognitionErrorType.notAvailable) {
        _systemAvailable = false;
        _active = offline;
      }
      return run(offline);
    }
  }

  /// 识别结果里是否有英文字母（系统识别不支持英语时常返回中文或空）。
  static bool looksEnglish(String text) => RegExp('[A-Za-z]').hasMatch(text);

  /// 系统识别「没听清」计数；达到阈值且离线模型可用时，之后改用离线识别（记住）。
  void _noteSystemNoMatch() {
    if (++_systemNoMatch < noMatchSwitchThreshold) return;
    _systemNoMatch = 0;
    _systemAvailable = false;
    _active = offline;
    onDetected?.call(false);
  }

  @override
  Future<void> stop() async {
    await system.stop();
    await offline.stop();
  }

  @override
  Future<void> cancel() async {
    await system.cancel();
    await offline.cancel();
  }
}
