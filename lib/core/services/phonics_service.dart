/// 自然拼读拆解服务。
///
/// 把单词拆成音节，并为每个音节标注它命中的拼读规则（如「魔术 e」「元音组合 ee」
/// 「r 控制元音 ar」「辅音组合 sh」「后缀 -tion」），帮助学习者「见词能读、听音能写」。
///
/// 这是一个基于规则的启发式算法（不依赖网络与词典）：
/// 1. 先识别常见后缀（-tion/-sion/-ture/-ous/-able/-ment/-ness/-ful/-less/-ly/-ing/-ed/-er/-est 等）；
/// 2. 再按元音群切分：V|CV（开音节）、VC|CV（闭音节），辅音组合/连缀不拆开；
/// 3. 词尾「辅音 + le」自成音节，词尾不发音的 e 并入前一音节（魔术 e）。
///
/// 对绝大多数规则词效果良好；不规则词（如 colonel）可在将来接入词典音节数据覆盖。
library;

class PhonicsChunk {
  const PhonicsChunk(this.text, this.rules);

  /// 音节文本。
  final String text;

  /// 命中的拼读规则说明，可为空。
  final List<String> rules;
}

class PhonicsService {
  const PhonicsService();

  static const _vowels = 'aeiou';
  static const _digraphs = ['tch', 'sh', 'ch', 'th', 'ph', 'wh', 'ck', 'ng', 'gh', 'qu', 'kn', 'wr'];
  static const _blends = [
    'str', 'spr', 'scr', 'spl', 'thr', 'shr',
    'bl', 'br', 'cl', 'cr', 'dr', 'fl', 'fr', 'gl', 'gr', 'pl', 'pr',
    'sc', 'sk', 'sl', 'sm', 'sn', 'sp', 'st', 'sw', 'tr', 'tw',
  ];
  static const _suffixes = [
    'tion', 'sion', 'ture', 'ous', 'able', 'ible', 'ment', 'ness', 'ful', 'less',
    'ity', 'ly', 'ing', 'est',
  ];
  static const _vowelTeams = {
    'igh': '元音组合 igh 读 /aɪ/',
    'ee': '元音组合 ee 读 /iː/',
    'ea': '元音组合 ea 常读 /iː/ 或 /e/',
    'ai': '元音组合 ai 读 /eɪ/',
    'ay': '元音组合 ay 读 /eɪ/',
    'oa': '元音组合 oa 读 /əʊ/',
    'oo': '元音组合 oo 读 /uː/ 或 /ʊ/',
    'ou': '元音组合 ou 常读 /aʊ/',
    'ow': '元音组合 ow 读 /aʊ/ 或 /əʊ/',
    'oi': '元音组合 oi 读 /ɔɪ/',
    'oy': '元音组合 oy 读 /ɔɪ/',
    'au': '元音组合 au 读 /ɔː/',
    'aw': '元音组合 aw 读 /ɔː/',
    'ew': '元音组合 ew 读 /juː/',
    'ie': '元音组合 ie 常读 /aɪ/ 或 /iː/',
  };
  static const _rControlled = {
    'ar': 'r 控制元音 ar 读 /ɑː/',
    'or': 'r 控制元音 or 读 /ɔː/',
    'er': 'r 控制元音 er 读 /ɜː/ 或 /ə/',
    'ir': 'r 控制元音 ir 读 /ɜː/',
    'ur': 'r 控制元音 ur 读 /ɜː/',
  };
  static const _digraphRules = {
    'sh': '辅音组合 sh 读 /ʃ/',
    'ch': '辅音组合 ch 读 /tʃ/',
    'tch': '辅音组合 tch 读 /tʃ/',
    'th': '辅音组合 th 读 /θ/ 或 /ð/',
    'ph': '辅音组合 ph 读 /f/',
    'wh': '辅音组合 wh 读 /w/',
    'ck': '辅音组合 ck 读 /k/',
    'ng': '辅音组合 ng 读 /ŋ/',
    'kn': 'kn 中 k 不发音',
    'wr': 'wr 中 w 不发音',
    'qu': 'qu 读 /kw/',
  };
  static const _suffixRules = {
    'tion': '后缀 -tion 读 /ʃən/',
    'sion': '后缀 -sion 读 /ʃən/ 或 /ʒən/',
    'ture': '后缀 -ture 读 /tʃə/',
    'ous': '后缀 -ous 读 /əs/（形容词）',
    'able': '后缀 -able 读 /əbl/（能…的）',
    'ible': '后缀 -ible 读 /əbl/（能…的）',
    'ment': '后缀 -ment 读 /mənt/（名词）',
    'ness': '后缀 -ness 读 /nəs/（名词）',
    'ful': '后缀 -ful 读 /fl/（充满…的）',
    'less': '后缀 -less 读 /ləs/（没有…的）',
    'ity': '后缀 -ity 读 /əti/（名词）',
    'ly': '后缀 -ly 读 /li/',
    'ing': '后缀 -ing 读 /ɪŋ/',
    'est': '后缀 -est 读 /ɪst/',
  };

  bool _isVowel(String s, int i) {
    final c = s[i];
    if (_vowels.contains(c)) return true;
    // y 在词中/词尾且前面是辅音时当作元音（happy, gym）。
    return c == 'y' && i > 0 && !_vowels.contains(s[i - 1]);
  }

  /// 拆分音节。
  List<String> syllables(String word) {
    final w = word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    if (w.length <= 3) return [w];

    // 1. 剥离后缀
    String stem = w;
    String? suffix;
    for (final s in _suffixes) {
      if (w.endsWith(s) && w.length - s.length >= 3) {
        suffix = s;
        stem = w.substring(0, w.length - s.length);
        break;
      }
    }

    final parts = _splitStem(stem);
    if (suffix != null) parts.add(suffix);
    return parts.where((p) => p.isNotEmpty).toList();
  }

  List<String> _splitStem(String w) {
    // 词尾「辅音 + le」
    String? leTail;
    if (w.length > 3 && w.endsWith('le') && !_isVowel(w, w.length - 3)) {
      leTail = w.substring(w.length - 3);
      w = w.substring(0, w.length - 3);
    }

    // 找出元音群 [start, end)
    final groups = <List<int>>[];
    var i = 0;
    while (i < w.length) {
      if (_isVowel(w, i)) {
        final start = i;
        while (i < w.length && _isVowel(w, i)) {
          i++;
        }
        groups.add([start, i]);
      } else {
        i++;
      }
    }
    // 词尾不发音的 e：若最后一个元音群是单独的 e 且在词尾，并入前一音节。
    if (groups.length > 1 && groups.last[0] == w.length - 1 && w.endsWith('e')) {
      groups.removeLast();
    }
    // 词尾 -ed（非 t/d 结尾）不单独成音节。
    if (groups.length > 1 && w.endsWith('ed') && groups.last[0] == w.length - 2) {
      final before = w.length >= 3 ? w[w.length - 3] : '';
      if (before != 't' && before != 'd') groups.removeLast();
    }

    if (groups.length <= 1) {
      return [w, if (leTail != null) leTail];
    }

    final cuts = <int>[];
    for (var g = 0; g < groups.length - 1; g++) {
      final cStart = groups[g][1];
      final cEnd = groups[g + 1][0];
      final cons = w.substring(cStart, cEnd);
      int cut;
      if (cons.isEmpty) {
        continue; // 元音相邻（如 di-et）—— 简化处理，不在此处切
      } else if (cons.length == 1) {
        cut = cStart; // V|CV 开音节
      } else if (_digraphs.contains(cons) || _blends.contains(cons)) {
        cut = cStart; // 组合/连缀不拆开
      } else {
        // 尝试保留后半部分的组合（如 mon-ster 中的 st）
        var keep = 1;
        for (final b in [..._digraphs, ..._blends]) {
          if (cons.endsWith(b) && b.length > keep && b.length < cons.length) keep = b.length;
        }
        cut = cEnd - keep;
      }
      cuts.add(cut);
    }

    final result = <String>[];
    var prev = 0;
    for (final c in cuts) {
      if (c > prev) {
        result.add(w.substring(prev, c));
        prev = c;
      }
    }
    result.add(w.substring(prev));
    if (leTail != null) result.add(leTail);
    return result;
  }

  /// 拆分并标注拼读规则。
  List<PhonicsChunk> analyze(String word) {
    final w = word.toLowerCase();
    final parts = syllables(word);
    final chunks = <PhonicsChunk>[];
    for (var idx = 0; idx < parts.length; idx++) {
      final s = parts[idx];
      final rules = <String>[];
      final isLast = idx == parts.length - 1;
      if (_suffixRules.containsKey(s) && isLast && parts.length > 1) {
        rules.add(_suffixRules[s]!);
      } else {
        if (isLast && s.length >= 3 && w.endsWith('e') && s.endsWith('e') &&
            !_isVowel(s, s.length - 2) && _isVowel(s, s.length - 3)) {
          rules.add('魔术 e：词尾 e 不发音，前面元音读字母本音');
        }
        if (s.endsWith('le') && s.length == 3 && isLast) rules.add('辅音 + le 读 /l/');
        for (final e in _vowelTeams.entries) {
          if (s.contains(e.key)) {
            rules.add(e.value);
            break;
          }
        }
        for (final e in _rControlled.entries) {
          if (s.contains(e.key)) {
            rules.add(e.value);
            break;
          }
        }
        for (final e in _digraphRules.entries) {
          if (s.contains(e.key)) rules.add(e.value);
        }
        if (rules.isEmpty) {
          final lastIsVowel = s.isNotEmpty && _vowels.contains(s[s.length - 1]);
          if (lastIsVowel && parts.length > 1 && !isLast) {
            rules.add('开音节：元音结尾，常读长音');
          } else if (RegExp(r'[aeiou][^aeiouy]+$').hasMatch(s)) {
            rules.add('闭音节：辅音结尾，元音读短音');
          }
        }
      }
      chunks.add(PhonicsChunk(s, rules));
    }
    return chunks;
  }
}
