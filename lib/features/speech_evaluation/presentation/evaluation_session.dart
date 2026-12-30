/// 一次跟读评测的状态机（与 UI 解耦，可单测）。
///
/// idle ──start──► preparing ──► listening ──(说完 / stop)──► evaluating ──► result
///                     │              │
///                     └──── error ◄──┘   （权限被拒 / 不支持 / 没听清 / 网络错误）
///
/// 降级策略：
/// - 开始前检测网络：无网络 → 直接用设备端离线识别（[EvaluationMode.offline]）；
/// - 在线识别报网络错误 → 自动改用离线识别重试一次；
/// - 两者都不可用 → 给出明确的错误状态与解决办法。
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/models/accent.dart';
import '../../../core/network/connectivity_service.dart';
import '../data/speech_evaluation_service.dart';
import '../data/speech_recognizer.dart';
import '../domain/speech_evaluation_models.dart';

enum SessionPhase { idle, preparing, listening, evaluating, result, error }

class EvaluationSession extends ChangeNotifier {
  EvaluationSession({
    required this.recognizer,
    required this.evaluator,
    required this.connectivity,
    this.onResult,
  });

  final SpeechRecognizer recognizer;
  final SpeechEvaluationService evaluator;
  final ConnectivityService connectivity;

  /// 出分后的回调（保存记录、计入今日口语练习）。
  final void Function(String reference, Accent accent, SpeechEvaluationResult result)? onResult;

  /// 准备阶段（权限 + 识别引擎初始化）的最长等待。
  static Duration prepareTimeout = const Duration(seconds: 75);

  SessionPhase phase = SessionPhase.idle;
  EvaluationMode mode = EvaluationMode.online;
  SpeechEvaluationResult? result;
  RecognitionErrorType? error;

  /// 原始错误码（如 error_client / audio-capture），显示在错误提示里方便排查。
  String? errorDetail;
  String partial = '';
  int attempts = 0;

  /// 实时音量 0~1（波形动画）。单独用 ValueNotifier，避免整页频繁重建。
  final level = ValueNotifier<double>(0);

  DateTime? _startAt;
  Timer? _autoStop;
  bool _disposed = false;
  int _token = 0; // 防止旧的识别回调覆盖新一轮

  bool get busy => phase == SessionPhase.preparing || phase == SessionPhase.listening || phase == SessionPhase.evaluating;

  /// 进跟读页时在后台预加载离线模型（不申请权限，失败不提示）。
  Future<void> preload() async {
    final r = recognizer;
    if (r is PreloadableRecognizer) await (r as PreloadableRecognizer).preload();
  }

  Future<void> start(String reference, Accent accent) async {
    if (busy) return;
    final token = ++_token;
    phase = SessionPhase.preparing;
    result = null;
    error = null;
    errorDetail = null;
    partial = '';
    _notify();

    final online = await connectivity.isOnline().timeout(const Duration(seconds: 3), onTimeout: () => true);
    if (token != _token) return;
    mode = online ? EvaluationMode.online : EvaluationMode.offline;
    try {
      // 兜底：任何一步卡住都不会永远停在「正在准备麦克风」
      await recognizer.ensureReady().timeout(prepareTimeout);
    } on TimeoutException {
      return _fail(token, RecognitionErrorType.notAvailable, 'prepare_timeout');
    } on RecognitionException catch (e) {
      return _fail(token, e.type, e.detail);
    } catch (e) {
      return _fail(token, RecognitionErrorType.unknown, '$e');
    }
    if (token != _token) return;

    final text = await _recognize(token, reference, accent, onDevice: !online);
    if (text == null || token != _token) return;
    await _evaluate(token, reference, accent, text);
  }

  Future<String?> _recognize(int token, String reference, Accent accent, {required bool onDevice}) async {
    phase = SessionPhase.listening;
    _startAt = DateTime.now();
    _notify();
    final words = reference.trim().split(RegExp(r'\s+')).length;
    _autoStop?.cancel();
    _autoStop = Timer(Duration(seconds: max(6, (words * 1.0).ceil() + 5)), stop);
    try {
      return await recognizer.recognize(
        localeId: accent.locale,
        onDevice: onDevice,
        hints: reference.split(RegExp(r'\s+')).take(50).toList(),
        listenFor: Duration(seconds: max(8, words + 8)),
        onLevel: (v) => level.value = v,
        onPartial: (p) {
          if (token != _token) return;
          partial = p;
          _notify();
        },
      );
    } on RecognitionException catch (e) {
      if (token != _token) return null;
      // 在线识别网络失败 → 自动降级为离线识别重试一次
      if (!onDevice && e.type == RecognitionErrorType.network) {
        mode = EvaluationMode.offline;
        return _recognize(token, reference, accent, onDevice: true);
      }
      _fail(token, onDevice && e.type == RecognitionErrorType.network ? RecognitionErrorType.offlineUnavailable : e.type,
          e.detail);
      return null;
    } catch (e) {
      // 插件抛出的其他异常（PlatformException 等）
      if (token != _token) return null;
      _fail(token, RecognitionErrorType.unknown, '$e');
      return null;
    } finally {
      _autoStop?.cancel();
      level.value = 0;
    }
  }

  Future<void> _evaluate(int token, String reference, Accent accent, String text) async {
    if (text.trim().isEmpty) return _fail(token, RecognitionErrorType.noMatch);
    phase = SessionPhase.evaluating;
    _notify();
    final duration = DateTime.now().difference(_startAt ?? DateTime.now());
    final r = await evaluator.evaluate(
      SpeechEvaluationRequest(reference: reference, recognized: text, duration: duration, mode: mode),
    );
    if (token != _token) return;
    result = r;
    attempts++;
    phase = SessionPhase.result;
    _notify();
    onResult?.call(reference, accent, r);
  }

  void _fail(int token, RecognitionErrorType type, [String? detail]) {
    if (token != _token) return;
    error = type;
    errorDetail = detail;
    phase = SessionPhase.error;
    _notify();
  }

  /// 用户点击停止：结束录音，按已识别内容出分。
  Future<void> stop() async {
    if (phase != SessionPhase.listening) return;
    await recognizer.stop();
  }

  /// 放弃本轮（关闭面板时）。
  Future<void> cancel() async {
    _token++;
    _autoStop?.cancel();
    if (phase == SessionPhase.listening || phase == SessionPhase.preparing) await recognizer.cancel();
    phase = SessionPhase.idle;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _autoStop?.cancel();
    if (phase == SessionPhase.listening) recognizer.cancel();
    level.dispose();
    super.dispose();
  }
}
