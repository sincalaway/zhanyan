// 句子在线朗读：长段落切块。
import 'package:flutter_test/flutter_test.dart';
import 'package:zhanyan/core/services/audio_service.dart';

void main() {
  test('短句不切', () {
    expect(AudioService.splitForOnlineVoice('Hello there. How are you?'), ['Hello there. How are you?']);
  });
  test('长段落按句子切块，每块不超过上限，内容不丢', () {
    final text = List.generate(30, (i) => 'This is sentence number $i, and it goes on for a while.').join(' ');
    final chunks = AudioService.splitForOnlineVoice(text);
    expect(chunks.length, greaterThan(1));
    expect(chunks.every((c) => c.length <= AudioService.maxOnlineChunk), isTrue);
    expect(chunks.join(' ').replaceAll(RegExp(r'\s+'), ' '), text);
  });
  test('超长单句按逗号/空格切', () {
    final text = List.generate(80, (i) => 'word$i').join(' ');
    final chunks = AudioService.splitForOnlineVoice(text);
    expect(chunks.every((c) => c.length <= AudioService.maxOnlineChunk + 1), isTrue);
    expect(chunks.join(' '), text);
  });
}
