import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/features/speech_evaluation/data/asr_model_manager.dart';
import 'package:zhanyan/features/speech_evaluation/data/mic_stream.dart';
import 'package:zhanyan/features/speech_evaluation/data/tinyasr_speech_recognizer.dart';

void main() {
  test('TinyASR 模型：两个文件、压缩包约 34 MB、固定版本', () {
    const s = kTinyAsrModel;
    expect(s.files, ['en-ru-uk.tzf', 'silero_vad.onnx']);
    expect(s.totalBytes, 33400935 + 1936861);
    expect(s.downloadBytesOf('en-ru-uk.tzf'), 33400935);
    expect(s.revision.length, 40);
    expect(retiredAsrModelIds(kTinyAsrModel), contains(kDefaultAsrModel.id));
    expect(retiredAsrModelIds(kDefaultAsrModel), isNot(contains(kDefaultAsrModel.id)));
  });

  test('非 Android 环境不加载原生库', () {
    expect(tinyAsrAvailable, isFalse);
  });

  test('事件累积：partial 替换、commit 追加、eou 判断说完', () {
    final t = TinyAsrTranscript();
    expect(t.apply('[{"type":"partial","open":[{"text":"I"},{"text":"usually"}],"tail":[]}]'), isTrue);
    expect(t.text, 'I usually');
    t.apply('[{"type":"eou","at":1.2,"p":0.2}]');
    expect(t.sentenceEnded, isFalse);
    t.apply('[{"type":"commit","words":[{"text":"I"},{"text":"usually"},{"text":"take"},{"text":"the"},{"text":"bus."}]},'
        '{"type":"partial","open":[],"tail":[]},{"type":"eou","at":2.0,"p":0.93}]');
    expect(t.text, 'I usually take the bus.');
    expect(t.committedWords, 5);
    expect(t.sentenceEnded, isTrue);
    t.apply('[{"type":"partial","open":[{"text":"to..."}],"tail":[]}]');
    expect(t.sentenceEnded, isFalse);
    expect(t.text, 'I usually take the bus. to...');
    expect(t.apply('[]'), isFalse);
    expect(t.apply(null), isFalse);
  });

  test('MicStats 快照冻结：停止后麦克风继续累积不影响快照', () {
    final stats = MicStats()..source = '语音识别';
    stats.add(Float32List(16000)..fillRange(0, 16000, 0.5)); // 1 秒，-6 dB
    final snap = stats.snapshot();
    expect(snap.seconds, 1.0);
    expect(snap.peak, closeTo(-6.02, 0.1));
    expect(snap.describe('TinyASR'), contains('1.0 秒'));
    // 停止后麦克风还在录：原统计继续涨，快照保持冻结
    stats.add(Float32List(16000)..fillRange(0, 16000, 0.9));
    expect(stats.seconds, 2.0);
    expect(snap.seconds, 1.0);
    expect(snap.peak, closeTo(-6.02, 0.1));
  });

  test('gzip 模型：下载 .gz、按固定版本取、解压并校验大小', () async {
    final tmp = await Directory.systemTemp.createTemp('tinyasr');
    final raw = {'a.bin': List.generate(5000, (i) => i % 7), 'b.bin': List.generate(300, (i) => i % 3)};
    final gz = {for (final e in raw.entries) e.key: gzip.encode(e.value)};
    final spec = AsrModelSpec(
      id: 'g', title: 'g', repo: 'o/r', encoder: 'a.bin', decoder: '', joiner: '', tokens: '',
      fileList: const ['a.bin', 'b.bin'], remoteDir: 'models/', revision: 'abc',
      sizes: {for (final e in raw.entries) e.key: e.value.length},
      gzipSizes: {for (final e in gz.entries) e.key: e.value.length},
    );
    final urls = <String>[];
    final m = AsrModelManager(
      baseDir: () async => tmp,
      spec: spec,
      mirrors: const ['https://m1'],
      clientFactory: () => MockClient((req) async {
        urls.add(req.url.toString());
        final name = req.url.pathSegments.last.replaceAll('.gz', '');
        return http.Response.bytes(gz[name]!, 200);
      }),
    );
    expect(await m.download(), isTrue);
    expect(urls.first, 'https://m1/o/r/resolve/abc/models/a.bin.gz');
    expect(await File(await m.pathOf('a.bin')).readAsBytes(), raw['a.bin']);
    expect(File('${await m.pathOf('a.bin')}.gz').existsSync(), isFalse);
    expect(m.state.value.progress, 1.0);
    expect(await m.checkInstalled(), isTrue);
    await tmp.delete(recursive: true);
  });

  test('PCM16 奇数字节分块不错位', () {
    final samples = [0, 1000, -1000, 32767, -32768, 12345];
    final bytes = Uint8List(samples.length * 2);
    final bd = ByteData.sublistView(bytes);
    for (var i = 0; i < samples.length; i++) {
      bd.setInt16(i * 2, samples[i], Endian.little);
    }
    final d = Pcm16Decoder();
    final out = <double>[
      ...d.convert(Uint8List.sublistView(bytes, 0, 3)),
      ...d.convert(Uint8List.sublistView(bytes, 3, 4)),
      ...d.convert(Uint8List.sublistView(bytes, 4, 9)),
      ...d.convert(Uint8List.sublistView(bytes, 9)),
    ];
    expect(out.map((v) => (v * 32768).round()).toList(), samples);
  });

  group('双声道交错检测', () {
    Float32List load() {
      final b = File('test/fixtures/interleaved_stereo_pcm16.raw').readAsBytesSync();
      return Pcm16Decoder().convert(b);
    }

    List<double> feed(ChannelFixer f, Float32List x, int chunk) {
      final out = <double>[];
      for (var i = 0; i < x.length; i += chunk) {
        out.addAll(f.add(Float32List.sublistView(x, i, (i + chunk).clamp(0, x.length))));
      }
      return out;
    }

    test('华为录音（左右交错）拆成干净的一路', () {
      final x = load();
      final f = ChannelFixer();
      final out = feed(f, x, 1023); // 奇数块大小，检验相位
      expect(f.mode, 2);
      final want = [for (var i = 1; i < x.length; i += 2) x[i]];
      expect(out.length, greaterThan(want.length - 600));
      expect(out.sublist(0, 500), want.sublist(0, 500));
    });

    test('真单声道不拆', () {
      final x = load();
      final mono = Float32List.fromList([for (var i = 1; i < x.length; i += 2) x[i]]);
      final f = ChannelFixer();
      final out = feed(f, mono, 800);
      expect(f.mode, 0);
      expect(out.length, mono.length);
    });
  });
}
