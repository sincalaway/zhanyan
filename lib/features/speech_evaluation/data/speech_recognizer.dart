/// 语音识别层：把麦克风语音转写为文本。
///
/// [SpeechRecognizer] 是可替换接口；默认实现 [SttSpeechRecognizer] 基于 speech_to_text：
/// - Android：系统 SpeechRecognizer（在线 Google 识别，`onDevice` 时走离线语言包）；
/// - iOS：SFSpeechRecognizer（`onDevice` 需 iOS 13+ 且已下载英语模型）；
/// - Web：浏览器 Web Speech API（Chrome / Edge，需联网）。
///
/// Android 无谷歌服务时用 [SherpaSpeechRecognizer]（sherpa-onnx 离线识别），见 auto_speech_recognizer.dart。
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'mic_permission.dart';

enum RecognitionErrorType {
  /// 没有可用的麦克风（未插麦克风 / 被其他应用占用 / 录音失败）。
  microphone,

  /// 用户拒绝了麦克风 / 语音识别权限（可再次申请）。
  permissionDenied,

  /// 权限被永久拒绝，只能去系统设置里开启。
  permissionPermanentlyDenied,

  /// 设备或浏览器不支持语音识别。
  notAvailable,

  /// 离线识别不可用（没有离线语言包 / 平台不支持）。
  offlineUnavailable,

  /// 离线识别模型尚未下载（sherpa-onnx）。
  modelMissing,

  /// 网络错误（在线识别失败）。
  network,

  /// 没有听到语音 / 无法识别。
  noMatch,

  /// 其他错误。
  unknown,
}

class RecognitionException implements Exception {
  const RecognitionException(this.type, [this.detail]);
  final RecognitionErrorType type;
  final String? detail;

  @override
  String toString() => 'RecognitionException($type, $detail)';
}

abstract class SpeechRecognizer {
  String get name;

  /// 申请权限并初始化；不可用时抛出 [RecognitionException]。
  Future<void> ensureReady();

  /// 开始识别，返回最终文本（说完自动结束或调用 [stop] 后返回）。
  ///
  /// - [onDevice]：要求设备端离线识别；
  /// - [hints]：参考文本中的词，提高识别命中率（平台支持时生效）；
  /// - [onLevel]：0~1 的实时音量，用于波形动画；
  /// - [onPartial]：实时识别中间结果。
  Future<String> recognize({
    required String localeId,
    required bool onDevice,
    List<String> hints = const [],
    Duration listenFor = const Duration(seconds: 30),
    void Function(double level)? onLevel,
    void Function(String partial)? onPartial,
  });

  Future<void> stop();
  Future<void> cancel();
}

/// 能提前加载模型的识别器（进跟读页就在后台加载，第一次点麦克风不用等）。
/// 预加载不申请权限、不报错：失败了等真正点麦克风时由 [SpeechRecognizer.ensureReady] 再报。
abstract interface class PreloadableRecognizer {
  Future<void> preload();
}

/// 本地识别 / 合成用的线程数：本机核数，最多 4。
/// 手机多是 4 大核 + 4 小核，开到 8 线程会让大核等小核，反而更慢更耗电。
int get asrThreads {
  if (kIsWeb) return 2;
  try {
    return Platform.numberOfProcessors.clamp(1, 4);
  } catch (_) {
    return 2;
  }
}

/// 系统识别初始化的最长等待。
const sttInitTimeout = Duration(seconds: 8);

class SttSpeechRecognizer implements SpeechRecognizer {
  SttSpeechRecognizer({SpeechToText? stt}) : _stt = stt ?? SpeechToText();

  final SpeechToText _stt;
  bool _initialized = false;
  Completer<String>? _completer;
  String _last = '';
  void Function(double)? _onLevel;

  @override
  String get name => kIsWeb ? 'Web Speech' : '系统语音识别';

  @override
  Future<void> ensureReady() async {
    await _ensurePermission();
    if (_initialized) return;
    bool ok;
    try {
      // 部分手机（无谷歌服务 / 识别服务卡死）initialize 永远不返回：限时，超时按「不支持」处理，
      // 「自动」模式随后改用离线识别。
      ok = await _stt
          .initialize(onError: _onError, onStatus: _onStatus)
          .timeout(sttInitTimeout, onTimeout: () => throw const RecognitionException(RecognitionErrorType.notAvailable, 'init_timeout'));
    } on RecognitionException {
      rethrow;
    } catch (e) {
      debugPrint('stt init failed: $e');
      throw RecognitionException(RecognitionErrorType.notAvailable, '$e');
    }
    if (!ok) {
      // 初始化失败最常见的原因仍是权限（Web 上用户点了「阻止」）。
      if (kIsWeb) throw const RecognitionException(RecognitionErrorType.notAvailable);
      final status = await Permission.microphone.status;
      if (status.isPermanentlyDenied) {
        throw const RecognitionException(RecognitionErrorType.permissionPermanentlyDenied);
      }
      if (status.isDenied) throw const RecognitionException(RecognitionErrorType.permissionDenied);
      throw const RecognitionException(RecognitionErrorType.notAvailable);
    }
    // 华为等无谷歌服务的手机：系统识别服务能初始化，但不支持英语，只会一直「没听清」。
    // 列不出任何英语语言时视为不可用，让「自动」模式改用离线识别。
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final locales = await _stt.locales().timeout(const Duration(seconds: 4));
        if (locales.isNotEmpty && !hasEnglishLocale(locales.map((l) => l.localeId))) {
          throw const RecognitionException(RecognitionErrorType.notAvailable, 'no English locale');
        }
      } on RecognitionException {
        rethrow;
      } catch (e) {
        debugPrint('stt locales failed: $e');
      }
    }
    _initialized = true;
  }

  /// 移动端先用 permission_handler 明确申请，才能区分「拒绝」与「永久拒绝」。
  /// Web 由浏览器在开始识别时弹窗，桌面端无需申请。
  Future<void> _ensurePermission() async {
    if (kIsWeb || !(defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
      return;
    }
    await requestMicPermission(speech: defaultTargetPlatform == TargetPlatform.iOS);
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
    if (_stt.isListening) await _stt.cancel();
    _last = '';
    _onLevel = onLevel;
    final completer = _completer = Completer<String>();
    try {
      await _stt.listen(
        listenOptions: SpeechListenOptions(
          localeId: _resolveLocale(localeId),
          onDevice: onDevice,
          listenFor: listenFor,
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
          contextualPhrases: hints.isEmpty ? null : hints,
        ),
        onResult: (r) {
          _last = r.recognizedWords;
          onPartial?.call(_last);
          if (r.finalResult) _complete();
        },
        onSoundLevelChange: (level) {
          // Android 约 -2~10 dB，iOS 约 0~-160 → 统一到 0~1
          final v = level < -10 ? ((level + 60) / 60) : ((level + 2) / 12);
          _onLevel?.call(v.clamp(0.0, 1.0));
        },
      );
    } catch (e) {
      debugPrint('stt listen failed: $e');
      if (onDevice) throw RecognitionException(RecognitionErrorType.offlineUnavailable, '$e');
      throw RecognitionException(RecognitionErrorType.unknown, '$e');
    }
    return completer.future;
  }

  String _resolveLocale(String localeId) => localeId.replaceAll('-', '_');

  void _onStatus(String status) {
    if (status == SpeechToText.doneStatus || status == SpeechToText.notListeningStatus) {
      // 给引擎一点时间回传最终结果：Android 常在「结束」状态之后才送来识别文本（在线识别更慢），
      // 还没拿到任何文字时多等一会儿，避免把说对了的一句判成「没有听清」。
      Future.delayed(Duration(milliseconds: _last.trim().isEmpty ? 1800 : 400), _complete);
    }
  }

  void _onError(SpeechRecognitionError e) {
    final c = _completer;
    if (c == null || c.isCompleted) return;
    final msg = e.errorMsg;
    // 已经识别到部分文本时，以已有结果为准（常见于说完后的 no_match / speech_timeout）
    if (_last.trim().isNotEmpty) {
      _complete();
      return;
    }
    c.completeError(RecognitionException(mapSttError(msg), msg));
  }

  void _complete() {
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete(_last);
  }

  @override
  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {}
    Future.delayed(const Duration(milliseconds: 800), _complete);
  }

  @override
  Future<void> cancel() async {
    try {
      await _stt.cancel();
    } catch (_) {}
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete('');
  }
}

/// speech_to_text 错误码（Android SpeechRecognizer / iOS / Web Speech API）→ 错误类型。
RecognitionErrorType mapSttError(String msg) => switch (msg) {
      'error_permission' || 'error_insufficient_permissions' || 'not-allowed' => RecognitionErrorType.permissionDenied,
      'error_network' || 'error_network_timeout' || 'error_server' || 'network' => RecognitionErrorType.network,
      'error_no_match' || 'error_speech_timeout' || 'no-speech' || 'aborted' => RecognitionErrorType.noMatch,
      'error_language_unavailable' || 'error_language_not_supported' => RecognitionErrorType.offlineUnavailable,
      'error_audio_error' || 'audio-capture' => RecognitionErrorType.microphone,
      // 系统识别服务本身不可用（国产手机没有谷歌服务、服务断开 / 忙 / 限流、浏览器禁用语音服务）
      'error_client' ||
      'error_recognizer_busy' ||
      'error_server_disconnected' ||
      'error_too_many_requests' ||
      'error_cannot_check_support' ||
      'error_cannot_listen_to_recognition_events' ||
      'service-not-allowed' ||
      'language-not-supported' =>
        RecognitionErrorType.notAvailable,
      _ => RecognitionErrorType.unknown,
    };

/// 系统识别支持的语言里是否有英语（en_US / en-GB / eng …）。
bool hasEnglishLocale(Iterable<String> ids) => ids.any((id) => id.toLowerCase().startsWith('en'));
