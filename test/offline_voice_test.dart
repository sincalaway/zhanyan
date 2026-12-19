// 离线朗读：数字转英文、缓存哈希、语速映射；设置 ZHANYAN_TTS_MODEL_DIR 时用真模型合成一次。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:zhanyan/features/speech_evaluation/data/asr_model_manager.dart';
import 'package:zhanyan/features/speech_evaluation/data/offline_voice.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('数字转英文单词', () {
    expect(numberToWords(0), 'zero');
    expect(numberToWords(42), 'forty two');
    expect(numberToWords(115), 'one hundred fifteen');
    expect(numberToWords(2026), 'two thousand twenty six');
    expect(numberToWords(3000000), 'three million');
    expect(spellNumbers('I have 3 cats and 1,200 books, 2.5 km.'),
        'I have three cats and one thousand two hundred books, two point five km.');
  });

  test('缓存哈希稳定、语速映射', () {
    expect(stableHash('hello'), stableHash('hello'));
    expect(stableHash('hello'), isNot(stableHash('hello!')));
    expect(stableHash(''), 'cbf29ce484222325');
    expect(lengthScaleForRate(0.5), 1.0);
    expect(lengthScaleForRate(0.25), closeTo(1.6, 1e-9));
    expect(lengthScaleForRate(1.0), closeTo(0.7, 1e-9));
  });

  test('模型清单', () {
    expect(kOfflineVoiceModel.files, ['en_US-amy-low.onnx', 'tokens.txt']);
    expect(kOfflineVoiceModel.totalBytes, 63104657 + 763);
  });

  final modelDir = Platform.environment['ZHANYAN_TTS_MODEL_DIR'];
  test('真模型合成（需 ZHANYAN_TTS_MODEL_DIR + LD_LIBRARY_PATH）', () async {
    final base = await Directory.systemTemp.createTemp('zy_tts');
    final dir = Directory('${base.path}/tts/${kOfflineVoiceModel.id}')..createSync(recursive: true);
    for (final f in kOfflineVoiceModel.files) {
      Link('${dir.path}/$f').createSync('$modelDir/$f');
    }
    Hive.init(base.path);
    final box = await Hive.openBox('meta_tts_test');
    final voice = OfflineVoice(AsrModelManager(baseDir: () async => base, spec: kOfflineVoiceModel), box,
        cacheDir: () async => base);
    expect(await voice.models.checkInstalled(), isTrue);
    expect(voice.active, isTrue);
    final sw = Stopwatch()..start();
    final path = await voice.synthesize('Hello! I have 3 apples and a quick brown fox.', 0.5);
    expect(path, isNotNull);
    expect(File(path!).lengthSync(), greaterThan(16000));
    // 第二次命中缓存
    expect(await voice.synthesize('Hello! I have 3 apples and a quick brown fox.', 0.5), path);
    // ignore: avoid_print
    print('synth ${sw.elapsedMilliseconds} ms, ${File(path).lengthSync()} bytes');
    voice.dispose();
    await box.close();
  }, skip: modelDir == null ? '未提供模型目录' : false, timeout: const Timeout(Duration(minutes: 2)));
}
