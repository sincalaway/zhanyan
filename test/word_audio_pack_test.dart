// 单词发音离线包：中央目录解析、断点续传下载、按词解出单段 mp3。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:zhanyan/core/models/accent.dart';
import 'package:zhanyan/core/services/word_audio_pack.dart';

void main() {
  final zip = File('test/fixtures/word_audio_sample.zip').readAsBytesSync();
  final spec = WordAudioPackSpec(Accent.us, 'audio-us.zip', zip.length, 'test');

  test('解析中央目录与词键', () {
    final idx = parseCentralDirectory(zip, 0);
    expect(idx.keys, containsAll(['us/hello.mp3', 'us/used-to.mp3', 'us/stored.mp3']));
    expect(idx.containsKey('us/'), isFalse);
    expect(keyOfEntry('us/Used-To.mp3'), 'used-to');
    expect(keyOfEntry('us/'), isNull);
    expect(kWordAudioPacks[Accent.uk]!.url,
        'https://github.com/litchixx-ob/cozylingo-open/releases/download/v0.2.0/audio-uk.zip');
  });

  test('下载（含续传）后按词解出', () async {
    final base = await Directory.systemTemp.createTemp('zy_pack');
    var calls = 0;
    var failFirst = true;
    final client = MockClient.streaming((req, _) async {
      calls++;
      final range = req.headers['Range'];
      var start = 0;
      if (range != null) start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
      var body = zip.sublist(start);
      if (failFirst) {
        failFirst = false;
        body = body.sublist(0, 100); // 第一次只给 100 字节就断
      }
      return http.StreamedResponse(Stream.value(body), start > 0 ? 206 : 200);
    });
    final pack = WordAudioPack(spec, baseDir: () async => base, clientFactory: () => client);
    expect(await pack.download(), isFalse);
    expect(pack.state.value.status, PackStatus.failed);
    expect(pack.state.value.received, 100);
    expect(await pack.download(), isTrue);
    expect(calls, 2);
    expect(pack.installed, isTrue);

    final hello = await pack.fileFor('Hello');
    expect(hello, isNotNull);
    expect(File(hello!).readAsBytesSync().length, 3 + 256 * 20);
    final phrase = await pack.fileFor('used to');
    expect(File(phrase!).readAsStringSync(), 'ID3used' * 300);
    expect(File((await pack.fileFor('stored'))!).readAsStringSync(), 'STOREDDATA');
    expect(await pack.fileFor('missing'), isNull);
    expect(await pack.fileFor('../x'), isNull);

    await pack.delete();
    expect(pack.installed, isFalse);
    expect(await pack.fileFor('hello'), isNull);
  });

  final real = Platform.environment['ZHANYAN_REAL_PACK'];
  test('真实离线包（需 ZHANYAN_REAL_PACK=audio-us.zip 路径）', () async {
    final base = await Directory.systemTemp.createTemp('zy_real');
    Directory('${base.path}/word_audio').createSync();
    Link('${base.path}/word_audio/audio-us.zip').createSync(real!);
    final pack = WordAudioPack(kWordAudioPacks[Accent.us]!, baseDir: () async => base);
    expect(await pack.checkInstalled(), isTrue);
    for (final w in ['cancel', 'used to', 'X-ray', 'mosquito']) {
      final f = await pack.fileFor(w);
      expect(f, isNotNull, reason: w);
      final b = File(f!).readAsBytesSync();
      expect(b.length, greaterThan(2000));
      expect(String.fromCharCodes(b.sublist(0, 3)) == 'ID3' || b[0] == 0xFF, isTrue);
    }
  }, skip: real == null ? '未提供真实离线包' : false);
}
