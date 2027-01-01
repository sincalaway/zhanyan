/// 离线识别用的麦克风音频流（16 kHz 单声道 float32），带自检：
/// - 先用「语音识别」音源 + 自动增益；开头 1.5 秒若几乎全是静音（部分华为等机型这个音源拿不到声音），
///   自动换成普通麦克风音源并记住；
/// - 统计收到多少音频、最大音量，识别失败时显示出来便于排查。
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

import 'sherpa_speech_recognizer.dart' show pcm16ToFloat32;

/// 低于这个音量（dBFS）视为麦克风没有声音。
const kSilentDb = -70.0;

double peakDb(Float32List s) {
  var m = 0.0;
  for (final v in s) {
    final a = v.abs();
    if (a > m) m = a;
  }
  return m <= 0 ? -120 : 20 * math.log(m) / math.ln10;
}

class MicStats {
  int samples = 0;
  double peak = -120;
  String source = '';

  void add(Float32List s) {
    samples += s.length;
    final p = peakDb(s);
    if (p > peak) peak = p;
  }

  double get seconds => samples / 16000;
  bool get silent => samples == 0 || peak < kSilentDb;

  /// 冻结一份统计（停止时取用）：此后麦克风还在录音，继续累积会虚报时长。
  MicStats snapshot() => MicStats()
    ..samples = samples
    ..peak = peak
    ..source = source;

  String describe(String engine) =>
      '$engine · 录到 ${seconds.toStringAsFixed(1)} 秒 · 最大音量 ${peak.round()} dB · $source音源';
}

class MicStream {
  /// 语音识别音源拿不到声音时改用普通麦克风（本次运行内记住）。
  static bool preferPlainMic = false;

  final stats = MicStats();
  final _out = StreamController<Float32List>();
  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _sub;
  bool _closed = false;

  Stream<Float32List> get stream => _out.stream;

  Future<void> start() => _open(preferPlainMic);

  Future<void> _open(bool plain) async {
    final rec = _rec = AudioRecorder();
    stats.source = plain ? '普通麦克风' : '语音识别';
    final audio = await rec.startStream(RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      autoGain: !plain,
      androidConfig: AndroidRecordConfig(
          audioSource: plain ? AndroidAudioSource.mic : AndroidAudioSource.voiceRecognition),
    ));
    var got = 0;
    var peak = -120.0;
    var switched = false;
    _sub = audio.listen((bytes) {
      if (_closed) return;
      final s = pcm16ToFloat32(bytes);
      stats.add(s);
      got += s.length;
      final p = peakDb(s);
      if (p > peak) peak = p;
      _out.add(s);
      if (!plain && !switched && got >= 24000 && peak < kSilentDb) {
        switched = true;
        preferPlainMic = true;
        unawaited(_switchToPlain());
      }
    }, onError: (Object e) {
      if (!_closed) _out.addError(e);
    });
  }

  Future<void> _switchToPlain() async {
    await _closeRecorder();
    if (!_closed) await _open(true);
  }

  Future<void> _closeRecorder() async {
    await _sub?.cancel();
    _sub = null;
    final r = _rec;
    _rec = null;
    if (r != null) {
      try {
        await r.stop();
      } catch (_) {}
      await r.dispose();
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _closeRecorder();
    await _out.close();
  }
}
