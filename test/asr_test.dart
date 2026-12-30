import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/features/speech_evaluation/data/asr_model_manager.dart';
import 'package:zhanyan/features/speech_evaluation/data/auto_speech_recognizer.dart';
import 'package:zhanyan/features/speech_evaluation/data/sherpa_speech_recognizer.dart';
import 'package:zhanyan/features/speech_evaluation/data/speech_recognizer.dart';

const _spec = AsrModelSpec(
  id: 'tiny',
  title: 'tiny',
  repo: 'o/r',
  encoder: 'e.onnx',
  decoder: 'd.onnx',
  joiner: 'j.onnx',
  tokens: 't.txt',
  sizes: {'e.onnx': 4, 'd.onnx': 3, 'j.onnx': 2, 't.txt': 1},
);

class _FakeRecognizer implements SpeechRecognizer {
  _FakeRecognizer(this.name, {this.readyError, this.recognizeError, this.text = 'hello'});
  @override
  final String name;
  RecognitionException? readyError;
  RecognitionException? recognizeError;
  final String text;
  int calls = 0;

  @override
  Future<void> ensureReady() async {
    if (readyError != null) throw readyError!;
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
    calls++;
    if (recognizeError != null) throw recognizeError!;
    return text;
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> cancel() async {}
}

class _PreloadFake extends _FakeRecognizer implements PreloadableRecognizer {
  _PreloadFake(super.name);
  int preloads = 0;
  @override
  Future<void> preload() async => preloads++;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('asr'));
  tearDown(() => tmp.deleteSync(recursive: true));

  AsrModelManager manager(MockClient client) =>
      AsrModelManager(baseDir: () async => tmp, spec: _spec, clientFactory: () => client, mirrors: ['https://m1', 'https://m2']);

  group('模型下载', () {
    test('首个镜像成功，进度到 100%，再次检查为已安装', () async {
      final hosts = <String>[];
      final m = manager(MockClient((req) async {
        hosts.add(req.url.host);
        final name = req.url.pathSegments.last;
        return http.Response.bytes(List.filled(_spec.sizes[name]!, 1), 200);
      }));
      expect(await m.checkInstalled(), isFalse);
      expect(await m.download(), isTrue);
      expect(m.state.value.status, AsrModelStatus.installed);
      expect(m.state.value.progress, 1.0);
      expect(hosts.toSet(), {'m1'});
      expect(await m.checkInstalled(), isTrue);
      expect(await m.pathOf('e.onnx'), endsWith('asr/tiny/e.onnx'));
    });

    test('镜像失败时回退到下一个', () async {
      final m = manager(MockClient((req) async {
        if (req.url.host == 'm1') return http.Response('', 503);
        return http.Response.bytes(List.filled(_spec.sizes[req.url.pathSegments.last]!, 1), 200);
      }));
      expect(await m.download(), isTrue);
    });

    test('全部失败 → failed 状态并给出提示，不留半截文件', () async {
      final m = manager(MockClient((req) async => http.Response.bytes([1], 200))); // 大小不符
      expect(await m.download(), isFalse);
      expect(m.state.value.status, AsrModelStatus.failed);
      expect(m.state.value.error, contains('不完整'));
      expect(await m.checkInstalled(), isFalse);
      final left = (await m.modelDir()).listSync().map((f) => f.path).where((p) => p.endsWith('.part'));
      expect(left, isEmpty);
    });

    test('删除模型', () async {
      final m = manager(MockClient(
          (req) async => http.Response.bytes(List.filled(_spec.sizes[req.url.pathSegments.last]!, 1), 200)));
      await m.download();
      await m.delete();
      expect(await m.checkInstalled(), isFalse);
      expect(m.state.value.status, AsrModelStatus.notInstalled);
    });

    test('错误文案', () {
      expect(AsrModelManager.describeError(const SocketException('x')), contains('网络'));
      expect(AsrModelManager.describeError(const HttpException('HTTP 404')), contains('404'));
    });

    test('默认模型约 45 MB，四个文件', () {
      expect(kDefaultAsrModel.files.length, 4);
      expect(kDefaultAsrModel.totalBytes ~/ (1024 * 1024), inInclusiveRange(60, 75));
      expect(kAsrModelMirrors.first, contains('hf-mirror.com'));
    });
  });

  group('音频工具', () {
    test('PCM16 转浮点与音量', () {
      final bytes = Uint8List(4)..buffer.asByteData().setInt16(0, 16384, Endian.little);
      final f = pcm16ToFloat32(bytes);
      expect(f.length, 2);
      expect(f[0], closeTo(0.5, 1e-6));
      expect(f[1], 0);
      expect(rmsLevel(Float32List(10)), 0);
      expect(rmsLevel(Float32List.fromList(List.filled(10, 1.0))), 1.0);
    });

    test('转写文本规范化', () {
      expect(normalizeTranscript('  HELLO   WORLD '), 'hello world');
      expect(normalizeTranscript('Good morning. How are you today?'), 'good morning how are you today');
      expect(normalizeTranscript("I'm fine, thanks!"), "i'm fine thanks");
    });

    test('分段累积：句中停顿不截断，读够七成才结束', () {
      final t = SegmentTracker(referenceWords: 8); // She has been learning English for three years
      expect(t.endSegment('She has been'), isFalse); // 中途停顿
      expect(t.textWith('learning'), 'She has been learning');
      expect(t.endSegment('learning English for three years'), isTrue);
      expect(t.textWith(''), 'She has been learning English for three years');
      // 说过话后又安静很久 → 结束；还没说话时的静音 → 继续等
      expect(SegmentTracker(referenceWords: 8).endSegment(''), isFalse);
      final u = SegmentTracker(referenceWords: 8)..endSegment('She has');
      expect(u.endSegment(''), isTrue);
      // 不知道参考句长度：第一段结束即收尾
      expect(SegmentTracker(referenceWords: 0).endSegment('hello'), isTrue);
    });
  });

  group('自动选择引擎', () {
    test('系统识别不可用 → 离线识别，并记住', () async {
      final system = _FakeRecognizer('sys', readyError: const RecognitionException(RecognitionErrorType.notAvailable));
      final offline = _FakeRecognizer('off', text: 'offline text');
      bool? detected;
      final auto = AutoSpeechRecognizer(system: system, offline: offline, onDetected: (v) => detected = v);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'offline text');
      expect(detected, isFalse);
      expect(auto.systemAvailable, isFalse);
      expect(auto.name, 'off');
    });

    test('有系统识别时直接使用', () async {
      final system = _FakeRecognizer('sys');
      final offline = _FakeRecognizer('off');
      final auto = AutoSpeechRecognizer(system: system, offline: offline);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'hello');
      expect(offline.calls, 0);
    });

    test('权限被拒照常报错，不切换', () async {
      final system =
          _FakeRecognizer('sys', readyError: const RecognitionException(RecognitionErrorType.permissionDenied));
      final auto = AutoSpeechRecognizer(system: system, offline: _FakeRecognizer('off'));
      expect(
        () => auto.recognize(localeId: 'en-US', onDevice: false),
        throwsA(isA<RecognitionException>().having((e) => e.type, 'type', RecognitionErrorType.permissionDenied)),
      );
    });

    test('断网且无离线语言包 → 用离线模型', () async {
      final system =
          _FakeRecognizer('sys', recognizeError: const RecognitionException(RecognitionErrorType.offlineUnavailable));
      final offline = _FakeRecognizer('off', text: 'ok');
      final auto = AutoSpeechRecognizer(system: system, offline: offline);
      expect(await auto.recognize(localeId: 'en-US', onDevice: true), 'ok');
    });

    test('系统识别报未知错误（如 error_client）→ 改用离线识别', () async {
      final system = _FakeRecognizer('sys',
          recognizeError: const RecognitionException(RecognitionErrorType.unknown, 'error_something'));
      final offline = _FakeRecognizer('off', text: 'ok');
      final auto = AutoSpeechRecognizer(system: system, offline: offline);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'ok');
    });

    test('系统识别连续两次没听清 → 之后改用离线识别', () async {
      final system =
          _FakeRecognizer('sys', recognizeError: const RecognitionException(RecognitionErrorType.noMatch));
      final offline = _FakeRecognizer('off', text: 'ok');
      bool? detected;
      final auto = AutoSpeechRecognizer(system: system, offline: offline, onDetected: (v) => detected = v);
      for (var i = 0; i < 2; i++) {
        await expectLater(auto.recognize(localeId: 'en-US', onDevice: false), throwsA(isA<RecognitionException>()));
      }
      expect(detected, isFalse);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'ok');
      expect(system.calls, 2);
    });

    test('离线模型已下载 → 直接用离线识别，不碰系统识别', () async {
      final system = _FakeRecognizer('sys');
      final offline = _FakeRecognizer('off', text: 'ok');
      final auto = AutoSpeechRecognizer(system: system, offline: offline, offlineInstalled: () async => true);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'ok');
      expect(system.calls, 0);
    });

    test('离线引擎加载失败 → 回到系统识别', () async {
      final system = _FakeRecognizer('sys');
      final offline =
          _FakeRecognizer('off', readyError: const RecognitionException(RecognitionErrorType.notAvailable));
      final auto = AutoSpeechRecognizer(system: system, offline: offline, offlineInstalled: () async => true);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'hello');
    });

    test('系统识别返回中文（不支持英语）两次 → 改用离线识别', () async {
      final system = _FakeRecognizer('sys', text: '爱是有了');
      final offline = _FakeRecognizer('off', text: 'ok');
      bool? detected;
      final auto = AutoSpeechRecognizer(system: system, offline: offline, onDetected: (v) => detected = v);
      await auto.recognize(localeId: 'en-US', onDevice: false);
      await auto.recognize(localeId: 'en-US', onDevice: false);
      expect(detected, isFalse);
      expect(await auto.recognize(localeId: 'en-US', onDevice: false), 'ok');
    });

    test('记住的检测结果：上次判定系统不可用，启动后直接离线；模型没下载则提示下载', () async {
      final system = _FakeRecognizer('sys');
      final auto = AutoSpeechRecognizer(
          system: system,
          offline: _FakeRecognizer('off', readyError: const RecognitionException(RecognitionErrorType.modelMissing)),
          systemAvailable: false);
      await expectLater(auto.recognize(localeId: 'en-US', onDevice: false),
          throwsA(isA<RecognitionException>().having((e) => e.type, 'type', RecognitionErrorType.modelMissing)));
      expect(system.calls, 0);
    });

    test('系统识别语言列表', () {
      expect(hasEnglishLocale(['zh_CN', 'en_US']), isTrue);
      expect(hasEnglishLocale(['zh-CN', 'yue-HK']), isFalse);
    });

    test('错误码映射', () {
      expect(mapSttError('error_client'), RecognitionErrorType.notAvailable);
      expect(mapSttError('error_server_disconnected'), RecognitionErrorType.notAvailable);
      expect(mapSttError('error_recognizer_busy'), RecognitionErrorType.notAvailable);
      expect(mapSttError('service-not-allowed'), RecognitionErrorType.notAvailable);
      expect(mapSttError('audio-capture'), RecognitionErrorType.microphone);
      expect(mapSttError('error_audio_error'), RecognitionErrorType.microphone);
      expect(mapSttError('not-allowed'), RecognitionErrorType.permissionDenied);
      expect(mapSttError('aborted'), RecognitionErrorType.noMatch);
      expect(mapSttError('error_network'), RecognitionErrorType.network);
      expect(mapSttError('weird'), RecognitionErrorType.unknown);
    });

    test('离线模型未下载 → modelMissing', () async {
      final system = _FakeRecognizer('sys', readyError: const RecognitionException(RecognitionErrorType.notAvailable));
      final offline =
          _FakeRecognizer('off', readyError: const RecognitionException(RecognitionErrorType.modelMissing));
      final auto = AutoSpeechRecognizer(system: system, offline: offline);
      expect(
        () => auto.recognize(localeId: 'en-US', onDevice: false),
        throwsA(isA<RecognitionException>().having((e) => e.type, 'type', RecognitionErrorType.modelMissing)),
      );
    });

    test('引擎设置解析', () {
      expect(AsrEngine.parse('offline'), AsrEngine.offline);
      expect(AsrEngine.parse(null), AsrEngine.auto);
      expect(AsrEngine.parse('x'), AsrEngine.auto);
    });
  });

  group('预加载', () {
    test('模型已下载：进跟读页即预加载离线模型', () async {
      final off = _PreloadFake('offline');
      final auto = AutoSpeechRecognizer(system: _FakeRecognizer('system'), offline: off, offlineInstalled: () async => true);
      await auto.preload();
      expect(off.preloads, 1);
    });

    test('模型未下载且系统识别未知：不预加载', () async {
      final off = _PreloadFake('offline');
      final auto = AutoSpeechRecognizer(system: _FakeRecognizer('system'), offline: off, offlineInstalled: () async => false);
      await auto.preload();
      expect(off.preloads, 0);
    });

    test('线程数 1~4', () {
      expect(asrThreads, inInclusiveRange(1, 4));
    });
  });
}
