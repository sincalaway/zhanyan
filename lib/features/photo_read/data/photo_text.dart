/// 拍照识别的文本整理（纯函数，便于测试）。
///
/// OCR 按「块 → 行」给出文字。这里把每块的多行拼回一段：英文行之间补空格、
/// 行尾连字符断词拼回（exam-\nple → example），中文行直接相连；
/// 再判断每段是英文还是中文，决定点读、翻译方向与朗读语言。
library;

final _han = RegExp(r'[\u3400-\u9fff\uf900-\ufaff]');
final _latin = RegExp(r'[A-Za-z]');

/// 一段识别出的文字。
class PhotoBlock {
  PhotoBlock(this.text) : isChinese = isMostlyChinese(text);

  final String text;

  /// 中文为主（汉字数 ≥ 英文字母数 / 3）。
  final bool isChinese;

  /// 英文段落按句切分（跟读用）。
  List<String> get sentences => isChinese
      ? [text]
      : text
          .split(RegExp(r'(?<=[.!?])\s+(?=[A-Z0-9"“‘\x27])'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
}

bool isMostlyChinese(String s) {
  final han = _han.allMatches(s).length;
  final latin = _latin.allMatches(s).length;
  return han > 0 && han * 3 >= latin;
}

/// 把一块里的多行拼成一段。
String joinLines(List<String> lines) {
  final b = StringBuffer();
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (b.isEmpty) {
      b.write(line);
      continue;
    }
    final prev = b.toString();
    if (RegExp(r'[A-Za-z]-$').hasMatch(prev) && RegExp(r'^[a-z]').hasMatch(line)) {
      // 行尾连字符断词
      final s = prev.substring(0, prev.length - 1);
      b
        ..clear()
        ..write(s)
        ..write(line);
    } else if (_han.hasMatch(prev[prev.length - 1]) || _han.hasMatch(line[0])) {
      b.write(line);
    } else {
      b
        ..write(' ')
        ..write(line);
    }
  }
  return b.toString();
}

/// OCR 结果（每块的行）→ 段落列表，丢掉空块和纯符号块。
List<PhotoBlock> buildBlocks(List<List<String>> blocks) => [
      for (final lines in blocks)
        if (joinLines(lines) case final t when RegExp(r'[A-Za-z\u3400-\u9fff]').hasMatch(t)) PhotoBlock(t),
    ];
