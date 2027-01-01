/// 离线识别用的麦克风音频流（16 kHz 单声道 float32），带自检：
/// - 先用「语音识别」音源 + 自动增益；开头 1.5 秒若几乎全是静音（部分华为等机型这个音源拿不到声音），
///   自动换成普通麦克风音源并记住；
/// - 统计收到多少音频、最大音量，识别失败时显示出来便于排查。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';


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

/// 绝对值达到这个幅度算削波（声音太大被截顶）。
const kClipLevel = 0.99;

class MicStats {
  int samples = 0;
  double peak = -120;
  double sumSq = 0;
  int clipped = 0;
  String source = '';

  /// 设备实际给的是交错双声道（已拆成单声道）。
  bool stereo = false;

  /// 识别器那边的附加信息（如推送失败次数），一起显示在「详情」里。
  String extra = '';

  void add(Float32List s) {
    samples += s.length;
    final p = peakDb(s);
    if (p > peak) peak = p;
    for (final v in s) {
      sumSq += v * v;
      if (v.abs() >= kClipLevel) clipped++;
    }
  }

  double get seconds => samples / 16000;
  bool get silent => samples == 0 || peak < kSilentDb;

  /// 平均音量（dBFS，RMS）。正常说话约 -35 ~ -15。
  double get rmsDb => samples == 0 ? -120 : 10 * math.log(sumSq / samples + 1e-12) / math.ln10;

  /// 削波比例（0~1）。
  double get clipRatio => samples == 0 ? 0 : clipped / samples;

  /// 冻结一份统计（停止时取用）：此后麦克风还在录音，继续累积会虚报时长。
  MicStats snapshot() => MicStats()
    ..samples = samples
    ..peak = peak
    ..sumSq = sumSq
    ..clipped = clipped
    ..source = source
    ..stereo = stereo
    ..extra = extra;

  String describe(String engine) => '$engine · 录到 ${seconds.toStringAsFixed(1)} 秒 · 最大 ${peak.round()} dB'
      ' · 平均 ${rmsDb.round()} dB · 削波 ${(clipRatio * 100).toStringAsFixed(1)}% · $source音源${stereo ? '（双声道已拆分）' : ''}$extra';
}

/// PCM16 字节流转 float32：跨块保留落单的字节。
/// 个别机型一次回调的字节数是奇数，直接按块转换会让之后所有样本错位一个字节（变成满幅噪音）。
class Pcm16Decoder {
  int? _carry;

  Float32List convert(Uint8List bytes) {
    final carry = _carry;
    final total = bytes.length + (carry == null ? 0 : 1);
    final n = total ~/ 2;
    final out = Float32List(n);
    var i = 0, o = 0;
    if (carry != null && n > 0) {
      out[o++] = _s16(carry, bytes[0]);
      i = 1;
    }
    for (; o < n; o++, i += 2) {
      out[o] = _s16(bytes[i], bytes[i + 1]);
    }
    _carry = total.isOdd ? bytes[bytes.length - 1] : null;
    if (carry != null && n == 0) _carry = carry; // 空块
    return out;
  }

  static double _s16(int lo, int hi) {
    var v = lo | (hi << 8);
    if (v >= 0x8000) v -= 0x10000;
    return v / 32768.0;
  }
}

/// 识别「要单声道却给了双声道交错数据」的机型（华为 VYG-AL00 的语音识别音源实测如此：
/// 左右声道样本交替出现，当单声道送给识别器就成了听不懂的噪音，识别结果为空）。
///
/// 判断依据：单声道语音相邻样本高度相关（lag1 > lag2）；交错双声道则隔一个样本才相关（lag2 ≫ lag1）。
/// 开头的音频先缓存，按 0.25 秒一帧投票，确定后整体转换再放行；1.5 秒仍判断不了按单声道处理。
/// 双声道时取相邻样本相关性更高（更干净）的那一路。
class ChannelFixer {
  ChannelFixer({int? mode}) : _mode = mode;

  /// null = 尚未判断；0 = 单声道；1 / 2 = 交错双声道，取第 1 / 第 2 路。
  int? get mode => _mode;
  int? _mode;

  static const _frame = 4000;
  static const _maxPending = 24000;

  final _pending = <double>[];
  int _idx = 0; // 已接收的样本总数（用来确定双声道的奇偶相位）
  int _pendingStart = 0;
  int _stereoVotes = 0, _monoVotes = 0;
  double _r1Even = 0, _r1Odd = 0;

  /// 输入一块解码后的样本，返回可以放行的（已转换的）样本；还在判断时返回空。
  Float32List add(Float32List s) {
    final start = _idx;
    _idx += s.length;
    if (_mode != null) return _convert(s, start);
    if (_pending.isEmpty) _pendingStart = start;
    _pending.addAll(s);
    while (_mode == null && _pending.length >= _analyzed + _frame) {
      _vote(_analyzed, _analyzed + _frame);
      _analyzed += _frame;
      if (_stereoVotes - _monoVotes >= 2) {
        _mode = _r1Odd > _r1Even ? 2 : 1;
      } else if (_monoVotes - _stereoVotes >= 2) {
        _mode = 0;
      }
    }
    if (_mode == null && _pending.length >= _maxPending) _mode = 0;
    if (_mode == null) return Float32List(0);
    final out = _convert(Float32List.fromList(_pending), _pendingStart);
    _pending.clear();
    _analyzed = 0;
    return out;
  }

  int _analyzed = 0;

  void _vote(int a, int b) {
    var e = 0.0, r1 = 0.0, r2 = 0.0;
    var eEven = 0.0, r1e = 0.0, eOdd = 0.0, r1o = 0.0;
    for (var i = a; i < b; i++) {
      final v = _pending[i];
      e += v * v;
      if (i + 1 < b) r1 += v * _pending[i + 1];
      if (i + 2 < b) {
        r2 += v * _pending[i + 2];
        final even = (_pendingStart + i).isEven;
        if (even) {
          eEven += v * v;
          r1e += v * _pending[i + 2];
        } else {
          eOdd += v * v;
          r1o += v * _pending[i + 2];
        }
      }
    }
    // 太安静的帧（底噪）不投票
    if (e / (b - a) < 1e-6) return;
    final c1 = r1 / e, c2 = r2 / e;
    if (c2 - c1 > 0.15) {
      _stereoVotes++;
      if (eEven > 0) _r1Even += r1e / eEven;
      if (eOdd > 0) _r1Odd += r1o / eOdd;
    } else if (c1 - c2 > 0.15) {
      _monoVotes++;
    }
  }

  Float32List _convert(Float32List s, int start) {
    if (_mode == 0) return s;
    final phase = _mode == 1 ? 0 : 1; // 全局下标的奇偶
    final first = ((start.isEven ? 0 : 1) == phase) ? 0 : 1;
    final n = first >= s.length ? 0 : (s.length - first + 1) ~/ 2;
    final out = Float32List(n);
    for (var i = 0; i < n; i++) {
      out[i] = s[first + i * 2];
    }
    return out;
  }
}

/// 最近一次跟读的录音（最多 30 秒），失败时可回放 / 分享，用来判断是麦克风还是识别的问题。
class LastTake {
  static const maxSamples = 16000 * 30;
  static final _buf = <Float32List>[];
  static int _len = 0;

  static bool get isEmpty => _len == 0;

  static void reset() {
    _buf.clear();
    _len = 0;
  }

  static void add(Float32List s) {
    if (_len >= maxSamples) return;
    _buf.add(s);
    _len += s.length;
  }

  /// 写成 16 kHz 单声道 WAV，返回路径。
  static Future<String?> save() async {
    if (_len == 0) return null;
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/zhanyan-last-take.wav');
    final pcm = BytesBuilder(copy: false);
    final b = ByteData(_len * 2);
    var o = 0;
    for (final chunk in _buf) {
      for (final v in chunk) {
        b.setInt16(o, (v.clamp(-1.0, 1.0) * 32767).round(), Endian.little);
        o += 2;
      }
    }
    final h = ByteData(44);
    void str(int at, String t) {
      for (var i = 0; i < t.length; i++) {
        h.setUint8(at + i, t.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + o, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little);
    h.setUint16(22, 1, Endian.little);
    h.setUint32(24, 16000, Endian.little);
    h.setUint32(28, 32000, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, o, Endian.little);
    pcm
      ..add(h.buffer.asUint8List())
      ..add(b.buffer.asUint8List(0, o));
    await f.writeAsBytes(pcm.takeBytes(), flush: true);
    return f.path;
  }
}

class MicStream {
  /// 语音识别音源拿不到声音时改用普通麦克风（本次运行内记住）。
  static bool preferPlainMic = false;

  /// 各音源判断出的声道模式（见 [ChannelFixer]），本次运行内记住，下次不用再缓存判断。
  static final channelModes = <String, int>{};

  final stats = MicStats();
  final _out = StreamController<Float32List>();
  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _sub;
  bool _closed = false;

  Stream<Float32List> get stream => _out.stream;

  Future<void> start() {
    LastTake.reset();
    return _open(preferPlainMic);
  }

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
    var got = 0, clipped = 0;
    var peak = -120.0;
    var switched = false;
    final decoder = Pcm16Decoder();
    final key = stats.source;
    final fixer = ChannelFixer(mode: channelModes[key]);
    _sub = audio.listen((bytes) {
      if (_closed) return;
      final wasUndecided = fixer.mode == null;
      final s = fixer.add(decoder.convert(bytes));
      if (wasUndecided && fixer.mode != null) channelModes[key] = fixer.mode!;
      if (fixer.mode != null && fixer.mode != 0) stats.stereo = true;
      if (s.isEmpty) return;
      stats.add(s);
      LastTake.add(s);
      got += s.length;
      final p = peakDb(s);
      if (p > peak) peak = p;
      for (final v in s) {
        if (v.abs() >= kClipLevel) clipped++;
      }
      _out.add(s);
      // 开头 1.5 秒：全静音（拿不到声音）或大量削波（自动增益把声音放爆）→ 换普通麦克风、关自动增益
      if (!plain && !switched && got >= 24000 && (peak < kSilentDb || clipped > got * 0.01)) {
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
