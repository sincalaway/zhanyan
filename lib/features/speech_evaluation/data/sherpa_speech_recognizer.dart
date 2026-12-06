/// 基于 sherpa-onnx 的离线英文流式识别（不依赖谷歌服务，适用于无 GMS 的国产手机）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'asr_model_manager.dart';
import 'speech_recognizer.dart';

class SherpaSpeechRecognizer implements SpeechRecognizer {
  SherpaSpeechRecognizer(this.models);

  final AsrModelManager models;

  static bool _bindingsReady = false;
  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  Completer<String>? _completer;
  Timer? _timer;
  String _text = '';

  @override
  String get name => '离线识别（sherpa-onnx）';

  @override
  Future<void> ensureReady() async {
    final status = await Permission.microphone.request();
    if (status.isPermanentlyDenied || status.isRestricted) {
      throw const RecognitionException(RecognitionErrorType.permissionPermanentlyDenied);
    }
    if (!status.isGranted) throw const RecognitionException(RecognitionErrorType.permissionDenied);
    if (!await models.checkInstalled()) throw const RecognitionException(RecognitionErrorType.modelMissing);
    if (_recognizer != null) return;
    try {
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
          numThreads: 2,
          debug: false,
        ),
        rule1MinTrailingSilence: 2.4,
        rule2MinTrailingSilence: 1.0,
      ));
    } catch (e) {
      debugPrint('sherpa init failed: $e');
      throw RecognitionException(RecognitionErrorType.notAvailable, '$e');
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
    final recorder = _recorder = AudioRecorder();
    final completer = _completer = Completer<String>();
    _text = '';
    try {
      final audio = await recorder.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ));
      _sub = audio.listen((bytes) {
        final samples = pcm16ToFloat32(bytes);
        onLevel?.call(rmsLevel(samples));
        stream.acceptWaveform(samples: samples, sampleRate: 16000);
        while (recognizer.isReady(stream)) {
          recognizer.decode(stream);
        }
        final text = recognizer.getResult(stream).text.trim();
        if (text.isNotEmpty && text != _text) {
          _text = text;
          onPartial?.call(normalizeTranscript(text));
        }
        // 说完一句（检测到尾部静音）即结束
        if (recognizer.isEndpoint(stream) && _text.isNotEmpty) _finish();
      }, onError: (Object e) => _fail(RecognitionException(RecognitionErrorType.unknown, '$e')));
    } catch (e) {
      await _teardown();
      throw RecognitionException(RecognitionErrorType.unknown, '$e');
    }
    _timer = Timer(listenFor, _finish);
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
    if (text.isEmpty) {
      c.completeError(const RecognitionException(RecognitionErrorType.noMatch));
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
    final r = _recorder;
    _recorder = null;
    if (r != null) {
      try {
        await r.stop();
      } catch (_) {}
      await r.dispose();
    }
    _stream?.free();
    _stream = null;
  }

  @override
  Future<void> stop() async {
    // 给解码器一点时间吐出最后一个词
    await Future<void>.delayed(const Duration(milliseconds: 300));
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

/// 模型输出为大写无标点，转成小写便于与参考文本比较（TextScorer 本身也会规范化）。
String normalizeTranscript(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
