#!/usr/bin/env python3
"""把 tool/words_src.txt 编译为 assets/data/books/*.json。

用法：python3 tool/build_wordbooks.py
新增/修改词条只需改 words_src.txt 再执行一次脚本。
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'tool', 'words_src.txt')
OUT = os.path.join(ROOT, 'assets', 'data', 'books')


def main():
    os.makedirs(OUT, exist_ok=True)
    books, current = [], None
    with open(SRC, encoding='utf-8') as f:
        for raw in f:
            line = raw.strip()
            if not line or line.startswith('#'):
                continue
            if line.startswith('@book'):
                bid, name, cat, desc, color, total, level = line[5:].strip().split('|')
                current = {
                    'id': bid, 'name': name, 'category': cat, 'description': desc,
                    'color': color, 'estimatedTotal': int(total), 'level': int(level),
                    'words': [],
                }
                books.append(current)
                continue
            parts = line.split('|')
            while len(parts) < 8:
                parts.append('')
            word, us, uk, meaning, ex, ex_cn, emoji, mnemonic = parts[:8]
            current['words'].append({
                'word': word,
                'phoneticUs': f'/{us}/',
                'phoneticUk': f'/{us if uk in ("-", "") else uk}/',
                'meaning': meaning,
                'example': ex,
                'exampleCn': ex_cn,
                'emoji': emoji,
                'mnemonic': mnemonic,
            })
    index = []
    for b in books:
        with open(os.path.join(OUT, f"{b['id']}.json"), 'w', encoding='utf-8') as f:
            json.dump(b['words'], f, ensure_ascii=False, indent=1)
        meta = {k: v for k, v in b.items() if k != 'words'}
        meta['wordCount'] = len(b['words'])
        index.append(meta)
    with open(os.path.join(OUT, 'index.json'), 'w', encoding='utf-8') as f:
        json.dump(index, f, ensure_ascii=False, indent=1)
    print(f'{len(books)} books, {sum(len(b["words"]) for b in books)} words')


if __name__ == '__main__':
    main()
