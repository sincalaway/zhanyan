#!/usr/bin/env python3
"""小学核心词（人教 PEP 3~6 年级）与新概念英语 1~4 册词书。

来源：
- 小学：kylebing/english-vocabulary 的「人教小学三~六年级」（BSD-3-Clause，含音标/释义/例句/记忆法）。
- 新概念：只取 qwerty-learner NCE_1~4 的**词头列表与顺序**（词表本身不涉及释义等内容）；
  释义、音标、例句全部来自斩言自有数据：CozyLingo Open 词池 → 斩言离线词典 dict.tsv（ECDICT）。

用法（源文件放 /tmp/src，见 README）：
    python3 tool/build_extra_books.py /tmp/src
输出：assets/data/extra/words.json（紧凑行，同 cozylingo 格式，无插画）与 books.json，并更新词书索引。
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tool'))
from build_cozylingo import clean_zh, pos_label, slash  # noqa: E402

OUT = os.path.join(ROOT, 'assets/data/extra')

NEW_BOOKS = {
    'nce2': {'name': '新概念英语 2', 'description': '实践与进步：初中至高一水平', 'level': 3, 'color': '#0ABDE3'},
    'nce3': {'name': '新概念英语 3', 'description': '培养技能：高中至四级水平', 'level': 5, 'color': '#10AC84'},
    'nce4': {'name': '新概念英语 4', 'description': '流利英语：六级、考研、出国', 'level': 6, 'color': '#5F27CD'},
}


def norm_head(w: str) -> str:
    w = re.sub(r'\s+[a-z]+\.$', '', w.strip())  # "benz n." → "benz"
    w = re.sub(r'\s+', ' ', w).strip(' .')
    return w


def load_dict():
    out = {}
    with open(os.path.join(ROOT, 'assets/data/dict.tsv'), encoding='utf-8') as f:
        for line in f:
            p = line.rstrip('\n').split('\t')
            if len(p) >= 4:
                out.setdefault(p[0].lower(), p)
    return out


def dict_meaning(raw: str) -> str:
    """ECDICT 释义 → "n. 苹果；苹果树  v. …"（去掉 [计] 等专业标签，最多两个词性）。"""
    parts = []
    seen = set()
    for line in raw.replace('\\n', '\n').split('\n'):
        if line.strip().startswith('[网络]'):
            continue
        line = re.sub(r'\[[^\]]{1,4}\]\s*', '', line).strip()
        if not line:
            continue
        m = re.match(r'^((?:[a-z]+\.\s*)+)(.*)$', line)
        pos, zh = (m.group(1).strip(), m.group(2)) if m else ('', line)
        zh = clean_zh(zh.replace('; ', '；').replace(';', '；').replace(', ', '，'))
        zh = '，'.join(zh.split('，')[:4])
        pos = ' '.join(pos_label(x.rstrip('.')) for x in pos.split()) if pos else ''
        if zh and zh not in seen and not (not pos and parts):
            seen.add(zh)
            parts.append(f'{pos} {zh}'.strip())
        if len(parts) == 2:
            break
    return '  '.join(parts)


def load_ecdict(src):
    """完整 ECDICT（MIT），补 dict.tsv 未收录的词与短语（thank you、put on …）。"""
    import csv
    path = os.path.join(src, 'ecdict.csv')
    out = {}
    if not os.path.exists(path):
        return out
    csv.field_size_limit(10 ** 8)
    with open(path, encoding='utf-8') as f:
        for r in csv.DictReader(f):
            if r['translation']:
                ph = (r['phonetic'].replace('^', 'ɡ').replace("'", 'ˈ').replace('ә', 'ə')
                      .replace(':', 'ː').replace('ɔ', 'ɔ'))
                out.setdefault(r['word'].lower(), [r['word'], ph, ph, r['translation']])
    return out


def main(src):
    cozy = {r[0].lower() for r in json.load(open(os.path.join(ROOT, 'assets/data/cozylingo/words.json')))['words']}
    dic = load_dict()
    for k, v in load_ecdict(src).items():
        dic.setdefault(k, v)
    rows, books = {}, {}

    def from_dict(w):
        p = dic.get(w.lower())
        if not p:
            return None
        meaning = dict_meaning(p[3])
        if not meaning:
            return None
        return [w, slash(p[1]), slash(p[2]), meaning, '', '', '']

    # 小学（PEP 3~6 年级，kylebing BSD-3）
    ids = []
    for g in '三四五六':
        for line in open(os.path.join(src, f'pep{g}.jsonl'), encoding='utf-8'):
            j = json.loads(line)
            head = norm_head(j['headWord'])
            wid = head.lower()
            if not wid or wid in ids:
                continue
            ids.append(wid)
            if wid in cozy or wid in rows:
                continue
            c = j['content']['word']['content']
            trans = c.get('trans') or []
            by_pos = {}
            for t in trans:
                p = pos_label(t.get('pos', ''))
                z = clean_zh(t.get('tranCn', ''))
                if z and p not in by_pos:
                    by_pos[p] = z
            meaning = '  '.join(f'{p} {z}'.strip() for p, z in list(by_pos.items())[:2])
            sent = ((c.get('sentence') or {}).get('sentences') or [{}])[0]
            rem = ((c.get('remMethod') or {}).get('val') or '').strip()
            if not meaning:
                r = from_dict(head)
                if r:
                    rows[wid] = r
                    continue
                ids.remove(wid)
                continue
            rows[wid] = [head, slash(c.get('ukphone', '').replace("'", 'ˈ')), slash(c.get('usphone', '').replace("'", 'ˈ')),
                         meaning, sent.get('sContent', ''), sent.get('sCn', ''), rem]
    books['primary'] = ids

    # 新概念 1~4（只用词头顺序）
    for n in range(1, 5):
        ids, missing = [], []
        for x in json.load(open(os.path.join(src, f'NCE_{n}.json'), encoding='utf-8')):
            head = norm_head(x['name'])
            if ' ' in head and head.replace(' ', '').isalpha() and head.lower() not in dic and head.lower() not in cozy:
                head = head  # 短语：词典没有就跳过
            wid = head.lower()
            if not wid or wid in ids:
                continue
            if wid not in cozy and wid not in rows:
                r = from_dict(head)
                if r is None:
                    missing.append(head)
                    continue
                rows[wid] = r
            ids.append(wid)
        books[f'nce{n}'] = ids
        print(f'nce{n}: {len(ids)} 词，跳过 {len(missing)}：{missing[:12]}')

    os.makedirs(OUT, exist_ok=True)
    meta = {
        'sources': ['kylebing/english-vocabulary 人教小学三~六年级 (BSD-3-Clause)',
                    '新概念 1~4 词头顺序参考 qwerty-learner；释义来自 CozyLingo Open / ECDICT'],
        'fields': ['word', 'uk', 'us', 'meaning', 'example', 'exampleCn', 'mnemonic'],
    }
    with open(os.path.join(OUT, 'words.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'words': list(rows.values())}, f, ensure_ascii=False, separators=(',', ':'))
    with open(os.path.join(OUT, 'books.json'), 'w', encoding='utf-8') as f:
        json.dump(books, f, ensure_ascii=False, separators=(',', ':'))

    index_path = os.path.join(ROOT, 'assets/data/books/index.json')
    index = json.load(open(index_path, encoding='utf-8'))
    have = {b['id'] for b in index}
    pos = [b['id'] for b in index].index('nce1') + 1
    for i, (bid, m) in enumerate(NEW_BOOKS.items()):
        if bid not in have:
            index.insert(pos + i, {'id': bid, 'name': m['name'], 'category': '教材', 'description': m['description'],
                                   'color': m['color'], 'estimatedTotal': 0, 'level': m['level'], 'wordCount': 0})
            p = os.path.join(ROOT, f'assets/data/books/{bid}.json')
            if not os.path.exists(p):
                open(p, 'w').write('[]\n')
    for b in index:
        if b['id'] in books:
            curated = [x['word'].lower() for x in json.load(open(os.path.join(ROOT, f"assets/data/books/{b['id']}.json")))]
            total = len(dict.fromkeys(curated + books[b['id']]))
            b['wordCount'] = total
            b['estimatedTotal'] = total
            b['source'] = 'extra'
        if b['id'] == 'primary':
            b['description'] = '人教版 PEP 三至六年级教材词汇'
    with open(index_path, 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print('primary', len(books['primary']), 'extra rows', len(rows))


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else '/tmp/src')
