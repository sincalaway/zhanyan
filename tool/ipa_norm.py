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


_VUNIT = re.compile(r'(?:aɪ|eɪ|ɔɪ|aʊ|əʊ|oʊ|ɪə|eə|ʊə|[aeiouæɑɒɔəɛɜɪʊʌɐɝɚ]ː?)')


def _vunits(s):
    """音节核：双元音算一个，长元音 + 弱元音算两个（kruːəl、daɪɪŋ、ˈfaɪə 均为两个音节）。"""
    return _VUNIT.findall(s)


def _nuclei(s):
    return len(_vunits(s))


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


def _map_stressed(s, ch, stressed, unstressed, secondary=False):
    out = []
    for i, c in enumerate(s):
        out.append((stressed if _stressed(s, i, secondary) else unstressed) if c == ch else c)
    return ''.join(out)


def _weak_u(s):
    """非重读的 uː 写作 u（ˈdepjuːti → ˈdepjuti，ˌsɪtʃuːˈeɪʃən → ˌsɪtʃuˈeɪʃən），与牛津词典一致。"""
    out = []
    i = 0
    while i < len(s):
        if s.startswith('uː', i) and not _stressed(s, i, True) and _nuclei(s) > 1:
            nxt = s[i + 2:i + 3]
            if nxt in ('ˈ', 'ˌ'):
                nxt = s[i + 3:i + 4]
            if nxt != '' and (nxt in VOWELS or s[i - 1:i] == 'j'):
                out.append('u'); i += 2
                continue
        out.append(s[i]); i += 1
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
    s = re.sub('(?<![aeɪ])iə', 'ɪə', s)  # year jiə → jɪə，engineer -niə → -nɪə
    s = _weak_u(s)
    return _tidy(s)


def norm_us(p):
    s = p.strip().strip('/')
    s = _map_stressed(s, 'ɝ', 'ɜːr', 'ər', secondary=True).replace('ɚ', 'ər')
    s = fix_stress(s)
    s = re.sub('^([ˈˌ]?)hw', r'\1w', s)  # what / when：现代词典美音不标 h
    # ipa-dict 美音把重读的 ʌ 也写成 ə
    s = ''.join('ʌ' if c == 'ə' and _stressed(s, k, True) else c for k, c in enumerate(s))
    s = re.sub('ɔ(?![ɪː])', 'ɔː', s)
    s = re.sub('ɑ(?![ɪʊː])', 'ɑː', s)
    s = re.sub('(?<![ʊ])u(?!ː)', 'uː', s)
    # 重读音节里的 i 是长音 iː
    s = ''.join('iː' if c == 'i' and _stressed(s, k) and s[k + 1:k + 2] not in ('ː', 'ə') else c
                for k, c in enumerate(s))
    # 非重读、非词尾的 i 写作 ɪ（riˈlaɪ → rɪˈlaɪ）
    s = ''.join('ɪ' if c == 'i' and not _stressed(s, k, True) and k + 1 < len(s)
                and s[k + 1] not in 'ːə ' else c for k, c in enumerate(s))
    s = re.sub('iːr(?=$|[^aeiouæɑɒɔəɜɪʊʌ])', 'ɪr', s)  # year jiːr → jɪr
    s = _weak_u(s)
    return _tidy(s)


def norm_ecdict(p):
    """ECDICT 旧式（DJ）音标 → 现代英式 IPA。含异常字符的返回空串。"""
    s = p.strip()
    # 多个读音以「, 」或「,'」分隔，只取第一个；空格后的是变体片段（-həm）
    s = re.split(r",\s+|,(?=')", s)[0].strip()
    s = s.split(' ')[0].strip()
    if s.endswith('-') or s.startswith('-'):
        return ''
    # ECDICT 里 ^ 表示 ɡ（如 ^len = glen）
    s = s.replace('ә', 'ə').replace("'", 'ˈ').replace(',', 'ˌ').replace(':', 'ː').replace('^', 'ɡ').replace('.', 'ˌ')
    if not s or re.search(r'[^a-zæɑɒɔəɛɜɪʊʌθðŋʃʒˈˌːɡ]', s):
        return ''
    for a, b in (('ai', 'aɪ'), ('ei', 'eɪ'), ('au', 'aʊ'), ('ɔi', 'ɔɪ'), ('ou', 'əʊ'), ('əu', 'əʊ'),
                 ('iə', 'ɪə'), ('uə', 'ʊə'), ('ɛə', 'eə')):
        s = s.replace(a, b)
    s = re.sub(r'i(?!ː)(?=.)', 'ɪ', s)  # 短 i → ɪ（词尾 i 保留，如 happy）
    s = re.sub(r'(?<!ə)u(?!ː)', 'ʊ', s)
    # 成音节辅音补 ə：ˈpreznt → ˈprezənt，ˈæpl → ˈæpəl（与其它词条写法统一）
    s = re.sub(r'(?<=[ptkbdɡfvszʃʒθð])([nl])(?=$|[^aeiouæɑɒɔəɜɪʊʌːɛ])', r'ə\1', s)
    s = s.replace('ɛ', 'e').replace('ɒː', 'ɔː').replace('əː', 'ɜː')
    # 只有次重音、没有主重音：多半是两个读音用逗号连写（bəʊ,baʊ），取第一个
    if 'ˈ' not in s and 'ˌ' in s.lstrip('ˌ'):
        head = s.lstrip('ˌ').split('ˌ')[0]
        if head:
            s = head
    return _tidy(s)


def first(field):
    return field.split(',')[0].strip()


def nuclei_list(s):
    return _vunits(s)


def stress_index(s):
    """主重音落在第几个音节（从 0 起）；没有重音返回 None。"""
    if 'ˈ' not in s:
        return None
    return len(nuclei_list(s[:s.index('ˈ')]))


def set_primary(s, idx):
    """有多个主重音（ˈeɪˈsiː）时只保留第 idx 个音节上的一个，其余前面的改次重音、后面的去掉。"""
    if s.count('ˈ') <= 1 or ' ' in s:
        return s
    marks = [m.start() for m in re.finditer('ˈ', s)]
    idxs = [len(nuclei_list(s[:m])) for m in marks]
    keep = idxs.index(idx) if idx in idxs else len(marks) - 1
    out = list(s)
    for n, m in enumerate(marks):
        if n < keep:
            out[m] = 'ˌ'
        elif n > keep:
            out[m] = ''
    return _tidy(''.join(out))


def move_primary(s, idx):
    """把主重音移到第 idx 个音节（从 0 起），原主重音去掉。"""
    s2 = s.replace('ˈ', '')
    count = 0
    for m in _VUNIT.finditer(s2):
        if count == idx:
            j = m.start()
            if j > 0 and s2[j - 1] == 'ˌ':
                s2 = s2[:j - 1] + s2[j:]
                j -= 1
            return _tidy(fix_stress(s2[:j] + 'ˈ' + s2[j:]))
        count += 1
    return s


# ───────────── CMUdict（ARPAbet）→ 美音 IPA ─────────────
_ARPA_C = {
    'B': 'b', 'CH': 'tʃ', 'D': 'd', 'DH': 'ð', 'F': 'f', 'G': 'ɡ', 'HH': 'h', 'JH': 'dʒ', 'K': 'k',
    'L': 'l', 'M': 'm', 'N': 'n', 'NG': 'ŋ', 'P': 'p', 'R': 'r', 'S': 's', 'SH': 'ʃ', 'T': 't',
    'TH': 'θ', 'V': 'v', 'W': 'w', 'Y': 'j', 'Z': 'z', 'ZH': 'ʒ',
}


def _arpa_vowel(v, stress, nxt, last):
    if v == 'AH':
        return 'ʌ' if stress in '12' else 'ə'
    if v == 'ER':
        return 'ɜːr' if stress in '12' else 'ər'
    if v == 'IY':
        if stress == '1' or (stress == '2' and not last):
            return 'iː'
        # 非重读：词尾 / 元音前写 i（happy、create），辅音前写 ɪ（retirement → rɪˈtaɪərmənt）
        return 'i' if last or (nxt and nxt[-1] in '0123') else 'ɪ'
    if v == 'UW':
        return 'uː' if stress == '1' or last or (stress == '2' and nxt and nxt[-1] not in '0123') else 'u'
    if v == 'AA':
        return 'ɑː' if nxt != 'R' else 'ɑː'
    if v == 'AO':
        return 'ɔː'
    return {'AE': 'æ', 'AW': 'aʊ', 'AY': 'aɪ', 'EH': 'e', 'EY': 'eɪ', 'IH': 'ɪ', 'OW': 'oʊ',
            'OY': 'ɔɪ', 'UH': 'ʊ'}[v]


def cmu_to_ipa(phones, primary=None):
    """phones：['AE1','K','CH','UW0',…]。primary：有多个 1 时保留哪个音节（索引），默认最后一个。"""
    vowels = [i for i, p in enumerate(phones) if p[-1].isdigit()]
    # CMUdict 派生词常把主重音标错（circulation：S ER1 K Y AH0 L EY2 SH AH0 N）：
    # 若英音主重音所在音节在 CMU 里是次重音，则与原主重音互换
    if primary is not None and 0 <= primary < len(vowels) and phones[vowels[primary]].endswith('2'):
        phones = list(phones)
        for i in vowels:
            if phones[i].endswith('1'):
                phones[i] = phones[i][:-1] + '2'
        phones[vowels[primary]] = phones[vowels[primary]][:-1] + '1'
    prim = [n for n, i in enumerate(vowels) if phones[i].endswith('1')]
    keep = primary if primary in prim else (prim[-1] if prim else None)
    out = []
    n = -1
    seen_primary = False
    for k, p in enumerate(phones):
        if p[-1].isdigit():
            n += 1
            v, st = p[:-1], p[-1]
            if st == '1' and n != keep:
                st = '2'
            # 主重音之后的 AH2 / ER2 实际是弱读（kilometre：…M AH2 T ER0 → -mətər）
            if st == '2' and seen_primary and v in ('AH', 'ER'):
                st = '0'
            if st == '1':
                seen_primary = True
            nxt = phones[k + 1] if k + 1 < len(phones) else ''
            ipa = _arpa_vowel(v, st, nxt, k == len(phones) - 1)
            mark = 'ˈ' if st == '1' else ('ˌ' if st == '2' else '')
            out.append(mark + ipa)
        else:
            out.append(_ARPA_C.get(p, ''))
    s = ''.join(out)
    # ˈjuːʒəwəli → ˈjuːʒuəli，ˌɪndəˈvɪdʒəwəl → ˌɪndəˈvɪdʒuəl
    s = re.sub('(?<=[ʒʃ])əw(?=ə)', 'u', s)
    s = _tidy(fix_stress(s))
    # 主重音前连续两个次重音（ˌɪnˌtɜːrprɪˈteɪʃən）只留后一个
    m = re.match('ˌ([^ˌˈ]*)ˌ([^ˈ]*)ˈ', s)
    if m:
        s = s[1:]
    return s


def oxford_syllabic(p):
    """按牛津 / 有道写法把词尾弱读音节写成成音节辅音：ˈpæʃən → ˈpæʃn，ˈæpəl → ˈæpl，ˈɡɑːdən → ˈɡɑːdn。"""
    out = []
    for w in p.split(' '):
        w = re.sub(r'(?<=[tdszʃʒ])ən(?=$|z$|t$|s$)', 'n', w)
        w = re.sub(r'(?<=[pbtdkɡfvszʃθ])əl(?=$|z$|d$)', 'l', w)
        out.append(w)
    return ' '.join(out)
