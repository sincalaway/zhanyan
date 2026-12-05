#!/usr/bin/env python3
"""从 ECDICT（MIT 协议，https://github.com/skywind3000/ECDICT）裁剪离线词典。

收录：考试大纲词（中高考/四六级/考研/雅思/托福/GRE）、柯林斯星级词、牛津 3000，
以及 BNC/当代语料词频前 20000 的词。输出 assets/data/dict.tsv：
    word \t 英音 \t 美音 \t 释义（\\n 分隔，最多 4 行，去掉 [网络] 行）
另输出词形映射行： @inflected \t lemma （如 built → build）。

用法：python3 tool/build_dict.py /path/to/ecdict.csv
"""
import csv
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
from ipa_norm import cmu_to_ipa, first, oxford_syllabic, move_primary, norm_ecdict, norm_uk, norm_us, nuclei_list, set_primary, stress_index  # noqa: E402

# 英 / 美音标：open-dict-data/ipa-dict（MIT）https://github.com/open-dict-data/ipa-dict
IPA_DIR = os.environ.get('IPA_DIR', '/tmp')


VARIANTS = {}


def load_ipa(name):
    d = {}
    path = os.path.join(IPA_DIR, name)
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            if '\t' in line:
                w, p = line.rstrip('\n').split('\t', 1)
                d[w.lower()] = first(p)
                VARIANTS.setdefault(name, {})[w.lower()] = [v.strip() for v in p.split(',') if v.strip()]
    return d


VARIANTS = {}


IPA_UK, IPA_US = load_ipa('en_UK.txt'), load_ipa('en_US.txt')


def load_cmu():
    """CMUdict（BSD）：美音的主要来源（取每个词的首个读音），并用来仲裁重音位置。"""
    d = {}
    path = os.path.join(IPA_DIR, 'cmudict.dict')
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            parts = line.split('#')[0].split()
            if not parts or '(' in parts[0]:
                continue
            vowels = [ph for ph in parts[1:] if ph[-1].isdigit()]
            prim = [i for i, ph in enumerate(vowels) if ph.endswith('1')]
            CMU_PHONES[parts[0].lower()] = parts[1:]
            if len(prim) == 1:  # 有多个主重音的条目不可靠，不用于仲裁
                d[parts[0].lower()] = (prim[0], len(vowels))
    return d


CMU_PHONES = {}
CMU = load_cmu()


def load_overrides():
    """人工校正表 tool/phonetic_overrides.tsv：word \t 英音 \t 美音（留空表示不改）。"""
    d = {}
    path = os.path.join(os.path.dirname(__file__), 'phonetic_overrides.tsv')
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            if line.startswith('#') or '\t' not in line:
                continue
            parts = line.rstrip('\n').split('\t')
            d[parts[0].lower()] = (parts[1] if len(parts) > 1 else '', parts[2] if len(parts) > 2 else '')
    return d


OVERRIDES = load_overrides()
STATS = {'uk_from_ecdict': 0, 'multi_fixed': 0}

src = sys.argv[1] if len(sys.argv) > 1 else '/tmp/ecdict.csv'
def _one(key, ec):
    uk = norm_uk(IPA_UK[key]) if key in IPA_UK else ''
    us = norm_us(IPA_US[key]) if key in IPA_US else ''
    euk = norm_ecdict(ec) if ec else ''
    cmu = CMU.get(key)
    # 多个主重音：美音按 CMUdict，英音按 ECDICT（再退到 CMUdict）
    if us.count('ˈ') > 1:
        ref = -1
        if cmu:
            ref = cmu[0]
        elif uk and uk.count('ˈ') == 1 and len(nuclei_list(uk)) == len(nuclei_list(us)):
            ref = stress_index(uk)
        us = set_primary(us, ref)
        STATS['multi_fixed'] += 1
    if uk.count('ˈ') > 1:
        ref = stress_index(euk) if euk and euk.count('ˈ') == 1 else (cmu[0] if cmu else -1)
        uk = set_primary(uk, ref)
        STATS['multi_fixed'] += 1
    # 英音重音与 ECDICT（源自英式词典）不一致、音节数相同且 CMUdict 也支持 ECDICT → 以 ECDICT 为准
    if uk and euk and euk.count('ˈ') == 1 and len(nuclei_list(uk)) == len(nuclei_list(euk)) \
            and stress_index(uk) != stress_index(euk) and (not cmu or cmu[0] == stress_index(euk)):
        uk = euk
        STATS['uk_from_ecdict'] += 1
    if not uk:
        uk = euk
    # 美音优先由 CMUdict 首个读音生成（ipa-dict 美音常取口语化读音，如 seventy → ˈsevəni）；
    # 英式拼写（kilometre / colour / realise）用美式拼写去查
    ckey = next((k for k in us_spellings(key) if k in CMU_PHONES), None)
    if ckey:
        ref = None
        if uk and uk.count('ˈ') == 1 and (not euk or stress_index(euk) == stress_index(uk)):
            ref = stress_index(uk)  # 英音与 ECDICT 一致时才用来纠正 CMU 的重音
        cus = cmu_to_ipa(CMU_PHONES[ckey])
        if ref is None or stress_index(cus) == ref:
            us = cus
        else:
            # CMU 首个读音重音与英音不同：先找 ipa-dict 里与英音重音一致的美音读音（sometimes / subject / address），
            # 找不到再把 CMU 的对应次重音提升为主重音（circulation）
            alt = [norm_us(v) for v in VARIANTS.get('en_US.txt', {}).get(key, [])]
            alt = [a for a in alt if a.count('ˈ') == 1 and stress_index(a) == ref
                   and len(nuclei_list(a)) == len(nuclei_list(uk))]
            us = alt[0] if alt else cmu_to_ipa(CMU_PHONES[ckey], ref)
    uk, us = _final(uk, cmu), _final(us, cmu)
    if key in OVERRIDES:
        ouk, ous = OVERRIDES[key]
        uk, us = ouk or uk, ous or us
    # 单音节虚词（the / a / of）：英音是 ə 时美音也用 ə
    if uk and us and 'ʌ' in us and 'ʌ' not in uk and 'ə' in uk and len(re.findall('[aeiouæɑɒɔəɜɪʊʌ]+', us)) == 1:
        us = us.replace('ʌ', 'ə')
    return uk or us, us or uk


def us_spellings(key):
    out = [key]
    for a, b in (('tre', 'ter'), ('our', 'or'), ('ise', 'ize'), ('isation', 'ization'), ('yse', 'yze'),
                 ('ogue', 'og'), ('ence', 'ense'), ('ll', 'l'), ('ae', 'e'), ('oe', 'e')):
        if a in key:
            out.append(key.replace(a, b))
    return out


def _final(p, cmu):
    p = p.replace('ʲ', '')
    if p.count('ˈ') > 1:
        p = set_primary(p, cmu[0] if cmu else -1)
    if 'ˈ' not in p and 'ˌ' in p and cmu and ' ' not in p:
        # 只有次重音没有主重音（ipa-dict 偶发）：按 CMUdict 把对应音节改为主重音
        marks = [m.start() for m in re.finditer('ˌ', p)]
        for m in marks:
            if len(nuclei_list(p[:m])) == cmu[0]:
                p = p[:m] + 'ˈ' + p[m + 1:]
                break
    if 'ˈ' not in p and ' ' not in p and len(nuclei_list(p)) >= 2:
        # 仍无主重音（Auckland / customize）：英语多数落在首音节
        p = move_primary(p.replace('ˌ', ''), cmu[0] if cmu else 0)
    return p


def phonetics(key, ec):
    """返回 (英音, 美音)。复合词（go-between）按各部分拼接。"""
    uk, us = _one(key, ec)
    if (not uk or key not in IPA_UK) and re.search(r"[- ]", key):
        parts = [p for p in re.split(r"[- ]", key) if p]
        got = [_one(p, '') for p in parts]
        if all(g[0] for g in got):
            return ' '.join(g[0] for g in got), ' '.join(g[1] for g in got)
    return uk, us


entries = {}
for r in csv.DictReader(open(src, encoding='utf-8')):
    w = r['word'].strip()
    if not re.fullmatch(r"[A-Za-z][A-Za-z'\-]*", w) or len(w) > 24:
        continue
    tr = r['translation'].replace('\\r', '').replace('\r', '').replace('\\n', '\n')
    lines = [l.strip() for l in tr.split('\n') if l.strip() and not l.startswith('[网络]') and not l.startswith('[人名]')]
    if not lines:
        continue
    bnc = int(r['bnc'] or 0); frq = int(r['frq'] or 0)
    keep = bool(r['tag']) or int(r['collins'] or 0) > 0 or r['oxford'] == '1' \
        or 0 < bnc <= 20000 or 0 < frq <= 20000
    if not keep:
        continue
    key = w.lower()
    if key in entries and w != key:  # 优先小写词条（the 而非 The）
        continue
    lines = [re.sub(r'\s+', ' ', l)[:80] for l in lines[:4]]
    entries[key] = (w, phonetics(key, r['phonetic']), lines, r['exchange'])

lemma = {}
for key, (w, ph, lines, ex) in entries.items():
    for part in ex.split('/'):
        if ':' not in part:
            continue
        t, form = part.split(':', 1)
        form = form.strip().lower()
        if t in 'pdi3rst' and form and form != key and re.fullmatch(r"[a-z'\-]+", form):
            lemma.setdefault(form, key)

with open('assets/data/dict.tsv', 'w', encoding='utf-8') as f:
    for key in sorted(entries):
        w, (uk, us), lines, _ = entries[key]
        uk, us = oxford_syllabic(uk), oxford_syllabic(us)
        f.write(f"{w}\t{uk}\t{us}\t{'\\n'.join(lines)}\n")
    for form in sorted(lemma):
        f.write(f"@{form}\t{lemma[form]}\n")
print(len(entries), 'entries,', len(lemma), 'inflections', STATS)
