import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/services/dictionary_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dict = DictionaryService();

  test('任意常用词可查到音标与释义', () async {
    final have = await dict.lookup('have');
    expect(have, isNotNull);
    expect(have!.phoneticUk, 'hæv');
    expect(have.meanings.first, contains('有'));
    final laundry = await dict.lookup('Laundry,');
    expect(laundry!.phoneticUk, 'ˈlɔːndri');
    expect((await dict.lookup('seventy'))!.phoneticUs, 'ˈsevənti');
    expect((await dict.lookup('circulation'))!.phoneticUs, 'ˌsɜːrkjəˈleɪʃn');
    final go = await dict.lookup('go');
    expect(go!.phoneticUk, 'ɡəʊ');
    expect(go.phoneticUs, 'ɡoʊ');
    expect(go.phoneticLabel, '英 /ɡəʊ/  美 /ɡoʊ/');
  });

  test('词形还原：built → build，towels → towel，went → go', () async {
    final built = await dict.lookup('built');
    expect(built!.word, 'build');
    expect(built.isInflection, isTrue);
    expect((await dict.lookup('towels'))!.word, 'towel');
    expect((await dict.lookup('went'))!.word, 'go');
  });

  test('前缀联想', () async {
    final s = await dict.suggest('recog');
    expect(s.map((e) => e.word), contains('recognize'));
    expect(await dict.suggest(''), isEmpty);
  });

  test('未收录的词返回 null', () async {
    expect(await dict.lookup('qwzxv'), isNull);
  });
}
