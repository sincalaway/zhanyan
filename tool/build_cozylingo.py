#!/usr/bin/env python3
"""把 CozyLingo Open 词库（CC BY 4.0）转换为斩言内置词书。

用法：
    curl -L -o /tmp/cozylingo_words.json \
      https://raw.githubusercontent.com/litchixx-ob/cozylingo-open/<commit>/data/words.json
    python3 tool/build_cozylingo.py /tmp/cozylingo_words.json

输出：
- assets/data/cozylingo/words.json：紧凑词条数组
  [word, 英音, 美音, 释义, 例句, 例句译文, 记忆法, (插画 id)]
- assets/data/cozylingo/books.json：{词书 id: [单词 id…]}
- 更新 assets/data/books/index.json 的 wordCount / estimatedTotal / source

处理：音标优先用 assets/data/dict.tsv（已审校）；释义按词性合并、清理多余空格；
插画不入包，App 运行时按单词 id 从 CDN 加载（见 lib/core/services/illustration_service.dart）。
修改说明（CC BY 署名要求）：重排释义格式、替换部分音标、按 libs / tags 重新分组词书。
"""
import json
import os
import re
import sys
from collections import OrderedDict

# 插画所在的 CozyLingo 仓库提交（固定版本，CDN 缓存永久有效）
COMMIT = 'cff1af9df57d15fb3f7382bdf50376af2216ed7f'

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'assets/data/cozylingo')

# 斩言词书 id → (CozyLingo libs 名, 或 tags 名)
BOOKS = OrderedDict([
    ('junior', ('libs', 'junior')),
    ('senior', ('libs', 'senior')),
    ('cet4', ('libs', 'cet4')),
    ('cet6', ('libs', 'cet6')),
    ('kaoyan', ('libs', 'kaoyan')),
    ('ielts', ('tags', 'ielts')),
    ('toefl', ('libs', 'toefl')),
    ('sat', ('libs', 'sat')),
    ('gre', ('tags', 'gre')),
])

NEW_BOOK_META = {
    'sat': {'name': 'SAT 词汇', 'category': '出国', 'description': '美国本科申请 SAT 核心词', 'color': '#5F27CD',
            'level': 7},
    'gre': {'name': 'GRE 词汇', 'category': '出国', 'description': '研究生入学 GRE 高阶词', 'color': '#222F3E',
            'level': 7},
}

POS = {'n': 'n.', 'v': 'v.', 'vt': 'vt.', 'vi': 'vi.', 'adj': 'adj.', 'a': 'adj.', 'adv': 'adv.', 'pron': 'pron.',
       'prep': 'prep.', 'conj': 'conj.', 'num': 'num.', 'int': 'int.', 'abbr': 'abbr.', 'aux': 'aux.', 'art': 'art.'}


def pos_label(p: str) -> str:
    parts = [POS.get(x.strip(), x.strip() + '.') for x in re.split(r'[&/]', p or '') if x.strip()]
    return '&'.join(parts)


def clean_zh(s: str) -> str:
    s = re.sub(r'^\s*(v&vi|vt&vi|n&v|v&n)\s*', '', s or '')
    s = re.sub(r'\s*([；;，,])\s*', lambda m: {'；': '；', ';': '；', '，': '，', ',': '，'}[m.group(1)], s)
    s = re.sub(r'\s+', ' ', s).strip(' ；，')
    items = [x for x in s.split('；') if x]
    seen, out = set(), []
    for x in items:
        if x not in seen:
            seen.add(x)
            out.append(x)
    return '；'.join(out[:3])


def meaning(senses) -> str:
    by_pos = OrderedDict()
    for s in senses:
        p = pos_label(s.get('pos', ''))
        z = clean_zh(s.get('zh', ''))
        if z and p not in by_pos:
            by_pos[p] = z
    return '  '.join(f'{p} {z}'.strip() for p, z in list(by_pos.items())[:2])


def clean_en(s: str) -> str:
    return re.sub(r'\s+', ' ', (s or '').replace('’', "'")).strip()


def load_dict_phonetics():
    path = os.path.join(ROOT, 'assets/data/dict.tsv')
    out = {}
    if not os.path.exists(path):
        return out
    with open(path, encoding='utf-8') as f:
        for line in f:
            parts = line.rstrip('\n').split('\t')
            if len(parts) >= 3:
                out.setdefault(parts[0].lower(), (parts[1], parts[2]))
    return out


def slash(p: str) -> str:
    # kylebing 音标用 ' 表示主重音
    p = (p or '').strip().strip('/').replace("'", 'ˈ')
    return f'/{p}/' if p else ''


def main(src):
    data = json.load(open(src, encoding='utf-8'))
    dict_ph = load_dict_phonetics()
    words, books = [], {k: [] for k in BOOKS}
    seen = set()
    for w in data['words']:
        wid = w['word'].strip().lower()
        if not wid or wid in seen:
            continue
        seen.add(wid)
        uk, us = dict_ph.get(wid, ('', ''))
        uk = uk or w.get('ipa_uk') or w.get('ipa_us') or ''
        us = us or w.get('ipa_us') or w.get('ipa_uk') or ''
        ex = (w.get('ex') or [{}])[0]
        mnemonic = (w.get('remmethod') or '').strip()
        if '功能词' in mnemonic:
            mnemonic = ''
        row = [
            w['word'].strip(), slash(uk), slash(us), meaning(w.get('senses') or []),
            clean_en(ex.get('en', '')), (ex.get('zh') or '').strip(), mnemonic,
        ]
        if w['id'] != wid:
            row.append(w['id'])  # 插画文件名（public/img/<id>.webp）与小写拼写不同时
        words.append(row)
        libs, tags = set(w.get('libs') or []), set((w.get('tags') or '').split())
        for book, (kind, key) in BOOKS.items():
            if (libs if kind == 'libs' else tags).__contains__(key):
                books[book].append(wid)
    os.makedirs(OUT, exist_ok=True)
    meta = {
        'source': 'CozyLingo Open',
        'url': 'https://github.com/litchixx-ob/cozylingo-open',
        'license': 'CC BY 4.0',
        'attribution': 'CozyLingo Open contributors — CC BY 4.0；词头/音标/释义/例句源自 kylebing/english-vocabulary '
                       '(BSD-3-Clause, Copyright (c) 2022-2026 KyleBing)',
        'modified': '斩言重排了释义格式、以斩言词典替换部分音标、按 libs/tags 重新分组词书',
        'fields': ['word', 'uk', 'us', 'meaning', 'example', 'exampleCn', 'mnemonic', 'imageKey?'],
        'commit': COMMIT,
    }
    with open(os.path.join(OUT, 'words.json'), 'w', encoding='utf-8') as f:
        json.dump({'meta': meta, 'words': words}, f, ensure_ascii=False, separators=(',', ':'))
    with open(os.path.join(OUT, 'books.json'), 'w', encoding='utf-8') as f:
        json.dump(books, f, ensure_ascii=False, separators=(',', ':'))

    index_path = os.path.join(ROOT, 'assets/data/books/index.json')
    index = json.load(open(index_path, encoding='utf-8'))
    ids = [b['id'] for b in index]
    for book, m in NEW_BOOK_META.items():
        if book not in ids:
            index.insert(ids.index('nce1') if 'nce1' in ids else len(index),
                         {'id': book, 'name': m['name'], 'category': m['category'], 'description': m['description'],
                          'color': m['color'], 'estimatedTotal': 0, 'level': m['level'], 'wordCount': 0})
            ids = [b['id'] for b in index]
    for b in index:
        if b['id'] in books:
            curated = []
            p = os.path.join(ROOT, f"assets/data/books/{b['id']}.json")
            if os.path.exists(p):
                curated = [x['word'].lower() for x in json.load(open(p, encoding='utf-8'))]
            total = len(set(curated) | set(books[b['id']]))
            b['wordCount'] = total
            b['estimatedTotal'] = max(b.get('estimatedTotal') or 0, total)
            b['source'] = 'cozylingo'
            if not os.path.exists(p):
                with open(p, 'w', encoding='utf-8') as f:
                    f.write('[]\n')
    with open(index_path, 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
        f.write('\n')
    print(f'{len(words)} words →', {k: len(v) for k, v in books.items()})
    print('size', os.path.getsize(os.path.join(OUT, 'words.json')) // 1024, 'KB')


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else '/tmp/cozylingo_words.json')
