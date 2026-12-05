#!/usr/bin/env python3
"""从 ECDICT（MIT 协议，https://github.com/skywind3000/ECDICT）裁剪离线词典。

收录：考试大纲词（中高考/四六级/考研/雅思/托福/GRE）、柯林斯星级词、牛津 3000，
以及 BNC/当代语料词频前 20000 的词。输出 assets/data/dict.tsv：
    word \t phonetic \t 释义（\\n 分隔，最多 4 行，去掉 [网络] 行）
另输出词形映射行： @inflected \t lemma （如 built → build）。

用法：python3 tool/build_dict.py /path/to/ecdict.csv
"""
import csv
import re
import sys

src = sys.argv[1] if len(sys.argv) > 1 else '/tmp/ecdict.csv'
entries = {}
for r in csv.DictReader(open(src, encoding='utf-8')):
    w = r['word'].strip()
    if not re.fullmatch(r"[A-Za-z][A-Za-z'\-]*", w) or len(w) > 24:
        continue
    tr = r['translation'].replace('\\n', '\n')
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
    ph = r['phonetic'].strip().replace('\t', ' ')
    # 规范化为标准 IPA：Cyrillic ә → ə，' → ˈ，, → ˌ，: → ː
    ph = ph.replace('ә', 'ə').replace("'", 'ˈ').replace(',', 'ˌ').replace(':', 'ː')
    entries[key] = (w, ph, lines, r['exchange'])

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
        w, ph, lines, _ = entries[key]
        f.write(f"{w}\t{ph}\t{'\\n'.join(lines)}\n")
    for form in sorted(lemma):
        f.write(f"@{form}\t{lemma[form]}\n")
print(len(entries), 'entries,', len(lemma), 'inflections')
