/// 离线句子朗读：sherpa-onnx + Piper VITS 英文音色 en_US amy (low)。
///
/// - 模型（约 63 MB）不打进安装包，首次使用时从 hf-mirror.com / huggingface.co 下载
///   （复用离线识别的下载器：断点 `.part`、大小校验、可取消）；
/// - sherpa-onnx 2.x 不再内置 espeak-ng，改用发音词典 lexicon-en-us.txt（16.8 万词，CMUdict 等，
///   约 6 MB，打在 assets/tts/，安装包里压缩后约 1.3 MB），首次使用时复制到模型目录；
///   数字先转成英文单词，词典里没有的词（如人名拼音）会被跳过；
/// - 合成在后台 Isolate 里进行，不卡界面；结果按「文本 + 语速」缓存成 WAV 文件。
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../../core/services/audio_service.dart';
import 'asr_model_manager.dart';
import 'speech_recognizer.dart' show asrThreads;

/// Piper en_US-amy-low（csukuangfj/vits-piper-en_US-amy-low）。
const kOfflineVoiceModel = AsrModelSpec(
  id: 'vits-piper-en_US-amy-low',
  title: '离线朗读音色 Amy（美式女声，Piper VITS）',
  repo: 'csukuangfj/vits-piper-en_US-amy-low',
  encoder: '',
  decoder: '',
  joiner: '',
  tokens: 'tokens.txt',
  folder: 'tts',
  fileList: ['en_US-amy-low.onnx', 'tokens.txt'],
  sizes: {'en_US-amy-low.onnx': 63104657, 'tokens.txt': 763},
);

// 句子朗读里 a / an 用弱读（ɐ / ɐn），原词典是字母读法 /eɪ/（v1.7.3）。
const kLexiconAsset = 'assets/tts/lexicon-en-us.txt';

/// 系统 TTS 语速刻度（0.5 ≈ 正常）→ VITS 的 lengthScale（越大越慢）。
double lengthScaleForRate(double rate) => (0.5 / rate.clamp(0.25, 1.0)).clamp(0.7, 1.6).toDouble();

/// 把文本里的数字换成英文单词（发音词典不含数字）。
@visibleForTesting
String spellNumbers(String text) => text.replaceAllMapped(RegExp(r'\d[\d,]*(?:\.\d+)?'), (m) {
      final raw = m.group(0)!.replaceAll(',', '');
      final parts = raw.split('.');
      final whole = int.tryParse(parts[0]);
      if (whole == null || whole > 999999999) return m.group(0)!;
      var out = numberToWords(whole);
      if (parts.length > 1) out += ' point ${parts[1].split('').map((d) => _ones[int.parse(d)]).join(' ')}';
      return out;
    });

const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', //
  'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];

@visibleForTesting
String numberToWords(int n) {
  if (n < 20) return _ones[n];
  if (n < 100) return _tens[n ~/ 10] + (n % 10 == 0 ? '' : ' ${_ones[n % 10]}');
  if (n < 1000) return '${_ones[n ~/ 100]} hundred${n % 100 == 0 ? '' : ' ${numberToWords(n % 100)}'}';
  for (final (size, name) in const [(1000000, 'million'), (1000, 'thousand')]) {
    if (n >= size) {
      final rest = n % size;
      return '${numberToWords(n ~/ size)} $name${rest == 0 ? '' : ' ${numberToWords(rest)}'}';
    }
  }
  return '$n';
}

/// FNV-1a 64 位哈希（跨运行稳定，用作缓存文件名）。
@visibleForTesting
String stableHash(String s) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in s.codeUnits) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16);
}

class OfflineVoice implements OfflineSentenceVoice {
  OfflineVoice(this.models, this._meta, {required Future<Directory> Function() cacheDir}) : _cacheDir = cacheDir {
    enabled.value = _meta.get(enabledKey, defaultValue: true) == true;
    unawaited(models.checkInstalled().catchError((_) => false));
  }

  final AsrModelManager models;
  final Box _meta;
  final Future<Directory> Function() _cacheDir;

  static const enabledKey = 'offline_voice_enabled';
  static const _maxCache = 80;

  /// 用户开关：下载后是否优先用离线朗读。
  final enabled = ValueNotifier(true);

  _Worker? _worker;
  Future<_Worker>? _starting;

  @override
  bool get active => enabled.value && models.state.value.status == AsrModelStatus.installed;

  Future<void> setEnabled(bool v) async {
    enabled.value = v;
    await _meta.put(enabledKey, v);
  }

  /// 把内置发音词典复制到模型目录（原生库只能读文件路径）。
  Future<String> _ensureLexicon() async {
    final dir = await models.modelDir();
    final f = File('${dir.path}/lexicon-en-us.txt');
    final bytes = await rootBundle.load(kLexiconAsset);
    if (!await f.exists() || await f.length() != bytes.lengthInBytes) {
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
      await tmp.rename(f.path);
    }
    return f.path;
  }

  Future<_Worker> _ensureWorker() => _starting ??= () async {
        final lexicon = await _ensureLexicon();
        final w = await _Worker.spawn(
          model: await models.pathOf('en_US-amy-low.onnx'),
          tokens: await models.pathOf('tokens.txt'),
          lexicon: lexicon,
        );
        _worker = w;
        return w;
      }()
        ..catchError((Object e) {
          _starting = null;
          throw e;
        });

  @override
  Future<String?> synthesize(String text, double rate) async {
    if (!active) return null;
    try {
      final scale = lengthScaleForRate(rate);
      final dir = Directory('${(await _cacheDir()).path}/tts_cache');
      await dir.create(recursive: true);
      final file = File('${dir.path}/${stableHash('${scale.toStringAsFixed(2)}|${text.trim()}')}.wav');
      if (await file.exists() && await file.length() > 44) {
        unawaited(file.setLastModified(DateTime.now()).catchError((_) {}));
        return file.path;
      }
      final w = await _ensureWorker();
      final tmp = '${file.path}.tmp';
      final ok = await w.generate(spellNumbers(text.trim()), scale, tmp).timeout(const Duration(seconds: 40));
      if (!ok) return null;
      await File(tmp).rename(file.path);
      unawaited(_trimCache(dir));
      return file.path;
    } catch (e) {
      debugPrint('offline voice failed: $e');
      return null;
    }
  }

  Future<void> _trimCache(Directory dir) async {
    final files = await dir.list().where((e) => e is File && e.path.endsWith('.wav')).cast<File>().toList();
    if (files.length <= _maxCache) return;
    files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    for (final f in files.take(files.length - _maxCache)) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }

  /// 删除模型时一并释放合成器。
  Future<void> delete() async {
    _worker?.dispose();
    _worker = null;
    _starting = null;
    await models.delete();
  }

  void dispose() {
    _worker?.dispose();
    enabled.dispose();
  }
}

/// 后台合成线程：模型只加载一次，请求排队处理。
class _Worker {
  _Worker._(this._iso, this._send);
  final Isolate _iso;
  final SendPort _send;

  static Future<_Worker> spawn({required String model, required String tokens, required String lexicon}) async {
    final ready = ReceivePort();
    final iso = await Isolate.spawn(_main, [ready.sendPort, model, tokens, lexicon]);
    final first = await ready.first;
    if (first is! SendPort) {
      iso.kill();
      throw Exception('离线朗读初始化失败：$first');
    }
    return _Worker._(iso, first);
  }

  Future<bool> generate(String text, double lengthScale, String out) async {
    final reply = ReceivePort();
    _send.send([text, lengthScale, out, reply.sendPort]);
    final r = await reply.first;
    return r == true;
  }

  void dispose() => _iso.kill(priority: Isolate.immediate);

  static void _main(List<Object> args) {
    final ready = args[0] as SendPort;
    final String model = args[1] as String, tokens = args[2] as String, lexicon = args[3] as String;
    late final sherpa.OfflineTts tts;
    try {
      sherpa.initBindings();
      tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(model: model, tokens: tokens, lexicon: lexicon),
          numThreads: asrThreads,
        ),
      ));
    } catch (e) {
      ready.send('$e');
      return;
    }
    final port = ReceivePort();
    ready.send(port.sendPort);
    port.listen((msg) {
      final m = msg as List;
      final text = m[0] as String, scale = m[1] as double, out = m[2] as String, reply = m[3] as SendPort;
      try {
        // 语速通过 speed = 1 / lengthScale 传给模型
        final audio = tts.generate(text: text, sid: 0, speed: 1 / scale);
        final ok = audio.samples.isNotEmpty &&
            sherpa.writeWave(filename: out, samples: audio.samples, sampleRate: audio.sampleRate);
        reply.send(ok);
      } catch (e) {
        reply.send(false);
      }
    });
  }
}
