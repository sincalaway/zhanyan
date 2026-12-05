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
from ipa_norm import first, norm_ecdict, norm_uk, norm_us  # noqa: E402

# 英 / 美音标：open-dict-data/ipa-dict（MIT）https://github.com/open-dict-data/ipa-dict
IPA_DIR = os.environ.get('IPA_DIR', '/tmp')


def load_ipa(name):
    d = {}
    path = os.path.join(IPA_DIR, name)
    if os.path.exists(path):
        for line in open(path, encoding='utf-8'):
            if '\t' in line:
                w, p = line.rstrip('\n').split('\t', 1)
                d[w.lower()] = first(p)
    return d


IPA_UK, IPA_US = load_ipa('en_UK.txt'), load_ipa('en_US.txt')

src = sys.argv[1] if len(sys.argv) > 1 else '/tmp/ecdict.csv'
def _one(key, ec):
    uk = norm_uk(IPA_UK[key]) if key in IPA_UK else ''
    us = norm_us(IPA_US[key]) if key in IPA_US else ''
    if not uk:
        uk = norm_ecdict(ec) if ec else ''
    # 单音节虚词（the / a / of）：英音是 ə 时美音也用 ə
    if uk and us and 'ʌ' in us and 'ʌ' not in uk and 'ə' in uk and len(re.findall('[aeiouæɑɒɔəɜɪʊʌ]+', us)) == 1:
        us = us.replace('ʌ', 'ə')
    return uk or us, us or uk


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
        f.write(f"{w}\t{uk}\t{us}\t{'\\n'.join(lines)}\n")
    for form in sorted(lemma):
        f.write(f"@{form}\t{lemma[form]}\n")
print(len(entries), 'entries,', len(lemma), 'inflections')
