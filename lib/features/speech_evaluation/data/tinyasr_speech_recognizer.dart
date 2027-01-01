/// 基于 TinyASR（Telegram 开源，Apache-2.0）的离线英文识别。
///
/// - 原生库 libtinyasr.so 由 CI 从 https://github.com/dkaraush/tinyasr 编译（见 tool/build_tinyasr_android.sh），
///   通过 dart:ffi 调用其 C 接口（include/tinyasr.h，库版本 10）；
/// - 识别在后台 isolate 里跑（停顿处的整句精校可能要几百毫秒，不能卡界面）；
/// - 模型自带 Silero VAD 和说完检测（end-of-turn）：一句说完、停顿片刻即可收尾；
/// - 参考句作为上下文偏置（tinyasr_session_set_context），让识别更贴近要跟读的句子。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'asr_model_manager.dart';
import 'mic_permission.dart';
import 'mic_stream.dart';
import 'sherpa_speech_recognizer.dart' show rmsLevel, normalizeTranscript;
import 'speech_recognizer.dart';

const _libName = 'libtinyasr.so';
const kTinyAsrApiVersion = 10;

/// 本机能否使用 TinyASR（Android 且 App 自带的原生库能加载、版本一致）。
bool get tinyAsrAvailable => _available ??= _probe();
bool? _available;

bool _probe() {
  if (kIsWeb || !Platform.isAndroid) return false;
  try {
    final lib = DynamicLibrary.open(_libName);
    final v = lib.lookupFunction<Uint32 Function(), int Function()>('tinyasr_version')();
    if (v != kTinyAsrApiVersion) debugPrint('tinyasr version $v != $kTinyAsrApiVersion');
    return v == kTinyAsrApiVersion;
  } catch (e) {
    debugPrint('tinyasr unavailable: $e');
    return false;
  }
}

/// 一次识别里累积的文字：已定稿的词 + 尚未定稿的词。
class TinyAsrTranscript {
  final committed = <String>[];
  var partial = <String>[];

  /// 最近一次说完检测（eou）判断「这句说完了」。
  bool sentenceEnded = false;

  String get text => [...committed, ...partial].join(' ').trim();
  int get committedWords => normalizeTranscript(committed.join(' ')).split(' ').where((w) => w.isNotEmpty).length;

  /// 应用 push / finish 返回的事件 JSON。返回文字是否变化。
  bool apply(String? json) {
    if (json == null || json.isEmpty || json == '[]') return false;
    final before = text;
    final events = jsonDecode(json) as List;
    for (final e in events.cast<Map>()) {
      List<String> words(String k) => [for (final w in (e[k] as List? ?? const [])) '${(w as Map)['text']}'];
      switch (e['type']) {
        case 'commit':
          committed.addAll(words('words'));
          partial = [];
        case 'replace':
          committed
            ..clear()
            ..addAll(words('words'));
          partial = [];
        case 'partial':
          partial = [...words('open'), ...words('tail')];
          if (partial.isNotEmpty) sentenceEnded = false;
        case 'eou':
          sentenceEnded = ((e['p'] as num?) ?? 0) > 0.5;
      }
    }
    return text != before;
  }
}

class TinyAsrSpeechRecognizer implements SpeechRecognizer, PreloadableRecognizer {
  TinyAsrSpeechRecognizer(this.models);

  final AsrModelManager models;

  _Worker? _worker;
  Future<_Worker>? _loading;
  MicStream? _mic;
  StreamSubscription<Float32List>? _sub;
  Completer<String>? _completer;
  Timer? _timer, _quietTimer;
  TinyAsrTranscript _t = TinyAsrTranscript();
  DateTime _lastChange = DateTime.now();
  int _referenceWords = 0;
  bool _stopping = false;

  /// 推送队列：音频按顺序推给后台 isolate。必须存为字段，[stop] 要等它排空后
  /// 再结束会话，否则已排队未推的音频会被丢掉（见 [stop]）。
  Future<void> _pushChain = Future<void>.value();

  /// 停止时冻结的音量统计（识别器结束时用，避免 finish 期间继续累积虚报）。
  MicStats? _stopStats;
  int _pushErrors = 0;
  String? _firstPushError;

  /// 句子说完后，再安静这么久就收尾（没读够参考句时给学习者接着读的机会）。
  static const quietAfterSentence = Duration(milliseconds: 1800);

  @override
  String get name => '离线识别（TinyASR）';

  @override
  Future<void> ensureReady() async {
    await requestMicPermission();
    if (!await models.checkInstalled()) throw const RecognitionException(RecognitionErrorType.modelMissing);
    try {
      await _load();
    } catch (e) {
      debugPrint('tinyasr init failed: $e');
      throw RecognitionException(RecognitionErrorType.notAvailable, '$e');
    }
  }

  /// 加载模型（只加载一次；预加载和点麦克风同时发生时共用同一次加载）。
  Future<_Worker> _load() async {
    final w = _worker;
    if (w != null) return w;
    final loading = _loading ??= _spawn();
    try {
      return _worker = await loading;
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }

  Future<_Worker> _spawn() async => _Worker.spawn(
        asr: await models.pathOf(models.spec.files[0]),
        vad: await models.pathOf(models.spec.files[1]),
        threads: asrThreads,
      );

  @override
  Future<void> preload() async {
    try {
      if (await models.checkInstalled()) await _load();
    } catch (e) {
      debugPrint('tinyasr preload failed: $e');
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
    final worker = _worker!;
    final completer = _completer = Completer<String>();
    final t = _t = TinyAsrTranscript();
    _referenceWords = hints.length;
    _stopping = false;
    _lastChange = DateTime.now();
    _pushChain = Future<void>.value();
    _stopStats = null;
    _pushErrors = 0;
    _firstPushError = null;
    try {
      await worker.request(['start', hints.join(' ')]);
      final mic = _mic = MicStream();
      await mic.start();
      final audio = mic.stream;
      // 推送按顺序排队，避免并发调用同一个会话
      _sub = audio.listen((samples) {
        onLevel?.call(rmsLevel(samples));
        _pushChain = _pushChain.then((_) async {
          // 本轮已被新一轮取代时不再推送；停止时也要把已排队的音频推完（见 stop），
          // 所以这里不能用 _stopping 跳过。
          if (!identical(_completer, completer)) return;
          try {
            final json = await worker.request(['push', TransferableTypedData.fromList([samples])]);
            if (!identical(_completer, completer)) return;
            if (t.apply(json as String?)) {
              _lastChange = DateTime.now();
              onPartial?.call(normalizeTranscript(t.text));
            }
            // 一句说完且读够参考句（或没有参考句）：直接收尾
            if (!_stopping &&
                t.sentenceEnded &&
                t.text.isNotEmpty &&
                (_referenceWords <= 0 || t.committedWords >= (_referenceWords * 0.7).ceil())) {
              unawaited(stop());
            }
          } catch (e) {
            // 单次推送失败不能让整条队列停摆：记下来，继续推后面的音频，
            // 否则麦克风还在录、识别器却再也收不到音频，只会报「没有听清」。
            debugPrint('tinyasr push failed: $e');
            _pushErrors++;
            _firstPushError ??= '$e';
          }
        });
      }, onError: (Object e) => _fail(RecognitionException(RecognitionErrorType.unknown, '$e')));
    } catch (e) {
      await _teardown();
      if (e is RecognitionException) rethrow;
      throw RecognitionException(RecognitionErrorType.unknown, '$e');
    }
    _timer = Timer(listenFor, () => unawaited(stop()));
    // 说完一句后安静一会儿也收尾；8 秒没听到任何内容提示「没有听清」
    final started = DateTime.now();
    _quietTimer = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (!identical(_completer, completer)) return;
      final now = DateTime.now();
      if (t.text.isEmpty) {
        if (now.difference(started) > const Duration(seconds: 8)) unawaited(stop());
      } else if (t.sentenceEnded && now.difference(_lastChange) > quietAfterSentence) {
        unawaited(stop());
      }
    });
    return completer.future;
  }

  void _finish() {
    final c = _completer;
    if (c == null || c.isCompleted) return;
    final text = normalizeTranscript(_t.text);
    final stats = _stopStats ?? _mic?.stats;
    if (stats != null && _pushErrors > 0) {
      final err = _firstPushError!;
      stats.extra = ' · 推送失败 $_pushErrors 次：${err.length > 60 ? err.substring(0, 60) : err}';
    }
    if (text.isEmpty) {
      c.completeError(stats != null && stats.silent
          ? RecognitionException(RecognitionErrorType.microphone, stats.describe('TinyASR'))
          : RecognitionException(RecognitionErrorType.noMatch, stats?.describe('TinyASR')));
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
    _quietTimer?.cancel();
    _quietTimer = null;
    await _sub?.cancel();
    _sub = null;
    await _mic?.close();
  }

  @override
  Future<void> stop() async {
    if (_stopping || (_completer?.isCompleted ?? true)) return;
    _stopping = true;
    await _sub?.cancel();
    _sub = null;
    // 冻结音量统计：此后麦克风还在录，finish 期间继续累积会虚报时长。
    _stopStats = _mic?.stats.snapshot();
    // 先把已排队、还没推给识别器的音频推完，再结束会话。直接 finish 会丢掉尾部
    // 音频：推送跟不上录音时，整句都可能还没进识别器就被判「没有听清」。
    try {
      await _pushChain.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      debugPrint('tinyasr push drain timed out');
    } catch (e) {
      debugPrint('tinyasr push drain failed: $e');
    }
    // 结束会话：吐出尚未定稿的最后一句（整句精校）
    try {
      final json = await _worker?.request(['finish']).timeout(const Duration(seconds: 8));
      _t.apply(json as String?);
    } catch (e) {
      debugPrint('tinyasr finish failed: $e');
    }
    _finish();
  }

  @override
  Future<void> cancel() async {
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete('');
    _completer = null; // 让排队中的推送不再处理本轮音频
    _stopping = true;
    unawaited(_worker?.request(['finish']).catchError((_) => null));
    await _teardown();
  }
}

/// 后台 isolate：持有模型和当前会话，按请求顺序执行。
class _Worker {
  _Worker._(this._send, this._replies);

  final SendPort _send;
  final Stream<dynamic> _replies;
  var _seq = 0;

  static Future<_Worker> spawn({required String asr, required String vad, required int threads}) async {
    final rp = ReceivePort();
    await Isolate.spawn(_main, [rp.sendPort, asr, vad, threads]);
    final replies = rp.asBroadcastStream();
    final first = await replies.first.timeout(const Duration(seconds: 30));
    if (first is String) throw Exception(first); // 加载失败的原因
    return _Worker._(first as SendPort, replies);
  }

  Future<dynamic> request(List<Object?> msg) async {
    final id = ++_seq;
    final reply = _replies.firstWhere((r) => r is List && r[0] == id);
    _send.send([id, ...msg]);
    final r = await reply as List;
    if (r[1] == '#error') throw Exception(r[2]);
    return r[1];
  }

  static void _main(List<Object?> args) {
    final out = args[0] as SendPort;
    final lib = DynamicLibrary.open(_libName);
    final load = lib.lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int)>('tinyasr_load_file');
    final setThreads = lib.lookupFunction<Void Function(Pointer<Void>, Uint32), void Function(Pointer<Void>, int)>(
        'tinyasr_set_threads');
    final sessionNew = lib.lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>, Pointer<Void>, Uint32, Int32, Pointer<Utf8>, Size),
        Pointer<Void> Function(
            Pointer<Void>, Pointer<Utf8>, Pointer<Void>, int, int, Pointer<Utf8>, int)>('tinyasr_session_new');
    final setContext = lib.lookupFunction<
        Void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Float),
        void Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, double)>('tinyasr_session_set_context');
    final push = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, Size),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Float>, int)>('tinyasr_session_push');
    final finish = lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>), Pointer<Utf8> Function(Pointer<Void>)>(
        'tinyasr_session_finish');
    final free = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('tinyasr_session_free');

    final err = calloc<Uint8>(512).cast<Utf8>();
    final asr = (args[1] as String).toNativeUtf8(), vad = (args[2] as String).toNativeUtf8();
    final models = load(asr, vad, err, 512);
    calloc
      ..free(asr)
      ..free(vad);
    if (models == nullptr) {
      out.send('模型加载失败：${err.toDartString()}');
      return;
    }
    setThreads(models, args[3] as int);
    var session = nullptr.cast<Void>();
    var buf = calloc<Float>(16000);
    var bufLen = 16000;
    String? str(Pointer<Utf8> p) => p == nullptr ? null : p.toDartString();

    final inbox = ReceivePort();
    out.send(inbox.sendPort);
    inbox.listen((m) {
      final msg = m as List;
      final id = msg[0];
      try {
        switch (msg[1]) {
          case 'start':
            if (session != nullptr) free(session);
            final lang = 'en'.toNativeUtf8();
            session = sessionNew(models, lang, nullptr, 0, 0, err, 512);
            calloc.free(lang);
            if (session == nullptr) throw Exception(err.toDartString());
            final caption = msg[2] as String;
            if (caption.isNotEmpty) {
              final c = caption.toNativeUtf8();
              setContext(session, nullptr, nullptr, c, 0);
              calloc.free(c);
            }
            out.send([id, null]);
          case 'push':
            final samples = (msg[2] as TransferableTypedData).materialize().asFloat32List();
            if (session == nullptr) return out.send([id, null]);
            if (samples.length > bufLen) {
              calloc.free(buf);
              bufLen = samples.length;
              buf = calloc<Float>(bufLen);
            }
            buf.asTypedList(samples.length).setAll(0, samples);
            out.send([id, str(push(session, buf, samples.length))]);
          case 'finish':
            if (session == nullptr) return out.send([id, null]);
            final r = str(finish(session));
            free(session);
            session = nullptr;
            out.send([id, r]);
        }
      } catch (e) {
        out.send([id, '#error', '$e']);
      }
    });
  }
}
