"""音标规范化：把 ipa-dict（espeak 风格）与 ECDICT（旧 DJ 风格）音标统一为国内词典常见写法。

英音：bˈɪld → bɪld，ɹˈəʊbɒt → ˈrəʊbɒt，wˈɔːtɐ → ˈwɔːtə
美音：ˈbɪɫd → bɪld，ˈwɔtɝ → ˈwɔːtər，ˈɹɛkəɡˌnaɪz → ˈrekəɡnaɪz
ECDICT：ˈrekəgnaiz → ˈrekəɡnaɪz，bilt → bɪlt，gou → ɡəʊ
"""
import re

VOWELS = 'aeiouæɑɒɔəɛɜɪʊʌɐɝɚ'
ONSETS = {
    'pr', 'br', 'tr', 'dr', 'kr', 'ɡr', 'fr', 'θr', 'ʃr', 'pl', 'bl', 'kl', 'ɡl', 'fl', 'sl',
    'pj', 'bj', 'tj', 'dj', 'kj', 'ɡj', 'fj', 'vj', 'mj', 'nj', 'hj', 'lj', 'sj',
    'tw', 'dw', 'kw', 'ɡw', 'sw', 'θw', 'sp', 'st', 'sk', 'sm', 'sn',
    'spr', 'str', 'skr', 'spl', 'skw', 'spj', 'stj', 'skj',
}


def _tokens(s):
    out, i = [], 0
    while i < len(s):
        if s[i:i + 2] in ('tʃ', 'dʒ'):
            out.append(s[i:i + 2]); i += 2
        else:
            out.append(s[i]); i += 1
    return out


def _is_vowel(t):
    return t[0] in VOWELS


def _nuclei(s):
    return len(re.findall(f'[{VOWELS}]+', s.replace('ː', '')))


def _valid_onset(cons):
    return len(cons) <= 1 or ''.join(cons) in ONSETS


def fix_stress(s):
    """重音符统一放在音节开头（取最大合法首音）：bˈɪld → ˈbɪld，ɪnstˈɔːl → ɪnˈstɔːl，bitˈwin → biˈtwin。"""
    s = s.replace('ɹ', 'r').replace('ɫ', 'l').replace('g', 'ɡ')
    toks = _tokens(s)
    res = []
    i = 0
    while i < len(toks):
        t = toks[i]
        if t in 'ˈˌ':
            f = []  # 重音符后的辅音
            k2 = i + 1
            while k2 < len(toks) and not _is_vowel(toks[k2]) and toks[k2] not in 'ˈˌː ':
                f.append(toks[k2]); k2 += 1
            j = len(res)
            while j > 0 and not _is_vowel(res[j - 1]) and res[j - 1] not in 'ˈˌː ':
                j -= 1
            p = res[j:]
            if j == 0 or res[j - 1] == ' ':
                k = 0
            else:
                k = len(p)
                for start in range(len(p) + 1):
                    if _valid_onset(p[start:] + f):
                        k = start
                        break
            res = res[:j] + p[:k] + [t] + p[k:] + f
            i = k2
            continue
        res.append(t)
        i += 1
    return ''.join(res)


def _stressed(s, i, secondary=False):
    """位置 i 的元音是否在重读音节内（向前遇到重音符先于遇到其它元音）。"""
    j = i - 1
    while j >= 0:
        c = s[j]
        if c == 'ˈ' or (secondary and c == 'ˌ'):
            return True
        if c in VOWELS or c in 'ˌ ':
            return False
        j -= 1
    return False


def _map_stressed(s, ch, stressed, unstressed):
    out = []
    for i, c in enumerate(s):
        out.append((stressed if _stressed(s, i) else unstressed) if c == ch else c)
    return ''.join(out)


def _tidy(s):
    s = s.replace('ɹ', 'r').replace('ɫ', 'l').replace('ɛ', 'e').replace('g', 'ɡ')
    # 主重音之后的次重音一般不标
    out, seen = [], False
    for c in s:
        if c == 'ˈ':
            seen = True
        if c == 'ˌ' and seen:
            continue
        if c == ' ':
            seen = False
        out.append(c)
    s = ''.join(out)
    m = re.match('ˌ([^ˈ ]*)ˈ', s)
    if m and _nuclei(m.group(1)) <= 1:
        s = s[1:]
    if _nuclei(s) <= 1:
        s = s.replace('ˈ', '').replace('ˌ', '')
    return s


def norm_uk(p):
    s = fix_stress(p.strip().strip('/'))
    s = _map_stressed(s, 'ɐ', 'ʌ', 'ə')
    return _tidy(s)


def norm_us(p):
    s = fix_stress(p.strip().strip('/'))
    s = _map_stressed(s, 'ɝ', 'ɜːr', 'ər').replace('ɚ', 'ər')
    # ipa-dict 美音把重读的 ʌ 也写成 ə
    s = ''.join('ʌ' if c == 'ə' and _stressed(s, k, True) else c for k, c in enumerate(s))
    s = re.sub('ɔ(?![ɪː])', 'ɔː', s)
    s = re.sub('ɑ(?![ɪʊː])', 'ɑː', s)
    s = re.sub('(?<![ʊ])u(?!ː)', 'uː', s)
    # 重读音节里的 i 是长音 iː
    s = ''.join('iː' if c == 'i' and _stressed(s, k) and s[k + 1:k + 2] not in ('ː', 'ə') else c
                for k, c in enumerate(s))
    return _tidy(s)


def norm_ecdict(p):
    """ECDICT 旧式（DJ）音标 → 现代英式 IPA。含异常字符的返回空串。"""
    s = p.strip().replace('ә', 'ə').replace("'", 'ˈ').replace(',', 'ˌ').replace(':', 'ː')
    s = s.replace('^', 'ʌ').replace('ʒ', 'ʒ')
    if not s or re.search(r'[^a-zæɑɒɔəɛɜɪʊʌθðŋʃʒˈˌː \-]', s):
        return ''
    for a, b in (('ai', 'aɪ'), ('ei', 'eɪ'), ('au', 'aʊ'), ('ɔi', 'ɔɪ'), ('ou', 'əʊ'), ('əu', 'əʊ'),
                 ('iə', 'ɪə'), ('uə', 'ʊə'), ('ɛə', 'eə')):
        s = s.replace(a, b)
    s = re.sub(r'i(?!ː)(?=.)', 'ɪ', s)  # 短 i → ɪ（词尾 i 保留，如 happy）
    s = re.sub(r'(?<!ə)u(?!ː)', 'ʊ', s)
    s = s.replace('ɛ', 'e').replace('ɒː', 'ɔː').replace('əː', 'ɜː')
    return _tidy(s)


def first(field):
    return field.split(',')[0].strip()
