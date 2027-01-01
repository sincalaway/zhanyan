import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/features/photo_read/data/photo_text.dart';

void main() {
  test('英文多行拼段、连字符断词拼回', () {
    expect(joinLines(['The quick brown', 'fox jumps over an exam-', 'ple dog.']),
        'The quick brown fox jumps over an example dog.');
  });

  test('中文行直接相连', () {
    expect(joinLines(['我有一只', '猫。']), '我有一只猫。');
  });

  test('判断中英文并丢掉纯符号块', () {
    final b = buildBlocks([
      ['I have a cat. It is white.'],
      ['我的猫咪咪'],
      ['— 12 —'],
      ['Unit 3 第三单元'],
    ]);
    expect(b.length, 3);
    expect(b[0].isChinese, false);
    expect(b[0].sentences, ['I have a cat.', 'It is white.']);
    expect(b[1].isChinese, true);
    expect(b[2].isChinese, true);
  });
}
