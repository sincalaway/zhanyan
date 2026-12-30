/// 基于 sherpa-onnx 的离线英文流式识别（不依赖谷歌服务，适用于无 GMS 的国产手机）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'asr_model_manager.dart';
import 'mic_permission.dart';
import 'mic_stream.dart';
import 'speech_recognizer.dart';

class SherpaSpeechRecognizer implements SpeechRecognizer, PreloadableRecognizer {
  SherpaSpeechRecognizer(this.models);

  final AsrModelManager models;

  static bool _bindingsReady = false;
  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  MicStream? _mic;
  StreamSubscription<Float32List>? _sub;
  Completer<String>? _completer;
  Timer? _timer;
  String _text = '';
  SegmentTracker? _tracker;
  Future<void>? _creating;

  @override
  String get name => '离线识别（sherpa-onnx）';

  @override
  Future<void> ensureReady() async {
    await requestMicPermission();
    if (!await models.checkInstalled()) throw const RecognitionException(RecognitionErrorType.modelMissing);
    if (_recognizer != null) return;
    try {
      await (_creating ??= _createRecognizer());
    } catch (e) {
      _creating = null;
      debugPrint('sherpa init failed: $e');
      throw RecognitionException(RecognitionErrorType.notAvailable, '$e');
    }
  }

  Future<void> _createRecognizer() async {
    if (!_bindingsReady) {
      sherpa.initBindings();
      _bindingsReady = true;
    }
    final spec = models.spec;
    _recognizer = sherpa.OnlineRecognizer(sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: await models.pathOf(spec.encoder),
          decoder: await models.pathOf(spec.decoder),
          joiner: await models.pathOf(spec.joiner),
        ),
        tokens: await models.pathOf(spec.tokens),
        modelType: spec.modelType,
        numThreads: asrThreads,
        debug: false,
      ),
      rule1MinTrailingSilence: 2.4,
      // 说过话后停顿 1.2 秒算一段；一段结束并不立即收尾（见 recognize），句中停顿不会被截断
      rule2MinTrailingSilence: 1.2,
    ));
  }

  /// 预加载（sherpa 在主线程建识别器，只在模型已下载时做）。
  @override
  Future<void> preload() async {
    try {
      if (_recognizer == null && await models.checkInstalled()) await (_creating ??= _createRecognizer());
    } catch (e) {
      _creating = null;
      debugPrint('sherpa preload failed: $e');
    }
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
    await _teardown();
    final recognizer = _recognizer!;
    final stream = _stream = recognizer.createStream();
    final mic = _mic = MicStream();
    final completer = _completer = Completer<String>();
    final tracker = _tracker = SegmentTracker(referenceWords: hints.length);
    _text = '';
    try {
      await mic.start();
      _sub = mic.stream.listen((samples) {
        onLevel?.call(rmsLevel(samples));
        stream.acceptWaveform(samples: samples, sampleRate: 16000);
        while (recognizer.isReady(stream)) {
          recognizer.decode(stream);
        }
        final current = recognizer.getResult(stream).text.trim();
        final text = tracker.textWith(current);
        if (text.isNotEmpty && text != _text) {
          _text = text;
          onPartial?.call(normalizeTranscript(text));
        }
        if (recognizer.isEndpoint(stream)) {
          // 一段说完：记下这段、重置流继续听；读够参考句（或停了很久）才结束
          if (tracker.endSegment(current)) {
            _finish();
          } else if (current.isNotEmpty) {
            recognizer.reset(stream);
          }
        }
      }, onError: (Object e) => _fail(RecognitionException(RecognitionErrorType.unknown, '$e')));
    } catch (e) {
      await _teardown();
      throw RecognitionException(RecognitionErrorType.unknown, '$e');
    }
    _timer = Timer(listenFor, () => unawaited(stop()));
    // 8 秒还没听到任何内容就提示「没有听清」
    Timer(const Duration(seconds: 8), () {
      if (identical(_completer, completer) && _text.isEmpty) _finish();
    });
    return completer.future;
  }

  void _finish() {
    final c = _completer;
    if (c == null || c.isCompleted) return;
    final text = normalizeTranscript(_text);
    final stats = _mic?.stats;
    if (text.isEmpty) {
      c.completeError(stats != null && stats.silent
          ? RecognitionException(RecognitionErrorType.microphone, stats.describe('Kroko'))
          : RecognitionException(RecognitionErrorType.noMatch, stats?.describe('Kroko')));
    } else {
      c.complete(text);
    }
    unawaited(_teardown());
  }

  void _fail(RecognitionException e) {
    final c = _completer;
    if (c != null && !c.isCompleted) c.completeError(e);
    unawaited(_teardown());
  }

  Future<void> _teardown() async {
    _timer?.cancel();
    _timer = null;
    await _sub?.cancel();
    _sub = null;
    await _mic?.close();
    _stream?.free();
    _stream = null;
  }

  @override
  Future<void> stop() async {
    // 补一段静音并结束输入，让解码器吐出最后一个词（流式模型有延迟，直接收尾常丢尾词）
    final r = _recognizer, s = _stream, t = _tracker;
    if (r != null && s != null && t != null && !(_completer?.isCompleted ?? true)) {
      try {
        await _sub?.cancel();
        _sub = null;
        s.acceptWaveform(samples: Float32List(8000), sampleRate: 16000);
        s.inputFinished();
        while (r.isReady(s)) {
          r.decode(s);
        }
        _text = t.textWith(r.getResult(s).text.trim());
      } catch (e) {
        debugPrint('sherpa flush failed: $e');
      }
    }
    _finish();
  }

  @override
  Future<void> cancel() async {
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete('');
    await _teardown();
  }
}

/// 16 位小端 PCM → [-1, 1] 浮点。
Float32List pcm16ToFloat32(Uint8List bytes) {
  final n = bytes.length ~/ 2;
  final data = ByteData.sublistView(bytes);
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = data.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return out;
}

/// 音量（0~1），用于波形动画。
double rmsLevel(Float32List s) {
  if (s.isEmpty) return 0;
  var sum = 0.0;
  for (final v in s) {
    sum += v * v;
  }
  final rms = math.sqrt(sum / s.length);
  // 约 -50 dB ~ 0 dB 映射到 0~1
  final db = 20 * math.log(rms + 1e-9) / math.ln10;
  return ((db + 50) / 50).clamp(0.0, 1.0);
}

/// 转成小写、去掉标点（Kroko 输出带大小写和标点），便于与参考文本比较。
String normalizeTranscript(String s) =>
    s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9'\s-]"), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// 分段累积：流式识别每遇到一次停顿（endpoint）就是一段。
///
/// 学习者读长句常在中间停顿，旧逻辑在第一次停顿就结束，后半句全丢。
/// 现在把每段文字累积起来，只有读到参考句约七成的词、或者说过话后又安静了一整段（rule1）才结束。
class SegmentTracker {
  SegmentTracker({required this.referenceWords});

  /// 参考句的词数（0 表示未知：第一段结束即收尾）。
  final int referenceWords;
  final _segments = <String>[];

  String textWith(String current) => [..._segments, if (current.isNotEmpty) current].join(' ');

  int get _words => normalizeTranscript(_segments.join(' ')).split(' ').where((w) => w.isNotEmpty).length;

  /// 一段结束；返回是否应该结束识别。
  bool endSegment(String current) {
    if (current.isEmpty) return _segments.isNotEmpty; // 说过话后又停了很久
    _segments.add(current);
    return referenceWords <= 0 || _words >= (referenceWords * 0.7).ceil();
  }
}
