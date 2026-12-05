#!/usr/bin/env python3
"""由 assets/brand/icon_512.webp 生成全平台图标、启动图与 App 内 Logo。

用法：python3 tool/build_icons.py（需要 Pillow）
"""
import json
import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
BLUE = (1, 73, 176)

src = Image.open('assets/brand/icon_512.webp').convert('RGB')
px = src.load()
mark = Image.new('RGBA', src.size)
mp = mark.load()
for y in range(src.height):
    for x in range(src.width):
        a = 255 - min(px[x, y])
        mp[x, y] = (*BLUE, 0 if a < 48 else min(255, int((a - 48) * 255 / 207)))
content = mark.crop(mark.getbbox())


def square(size, frac, bg=None):
    canvas = Image.new('RGBA', (size, size), bg or (0, 0, 0, 0))
    cw, ch = content.size
    s = frac * size / max(cw, ch)
    c = content.resize((max(1, round(cw * s)), max(1, round(ch * s))), Image.LANCZOS)
    canvas.alpha_composite(c, ((size - c.width) // 2, (size - c.height) // 2))
    return canvas


master = square(1024, 0.66, (255, 255, 255, 255)).convert('RGB')

os.makedirs('assets/images', exist_ok=True)
square(512, 0.92).save('assets/images/logo_mark.png')
master.resize((512, 512), Image.LANCZOS).save('assets/images/logo.png')

res = 'android/app/src/main/res'
dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
for d, k in dens.items():
    master.resize((round(48 * k),) * 2, Image.LANCZOS).save(f'{res}/mipmap-{d}/ic_launcher.png')
    square(round(108 * k), 0.56).save(f'{res}/mipmap-{d}/ic_launcher_foreground.png')
    square(round(120 * k), 0.92).save(f'{res}/mipmap-{d}/launch_logo.png')

ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
for im in json.load(open(f'{ios}/Contents.json'))['images']:
    if 'filename' in im:
        p = round(float(im['size'].split('x')[0]) * int(im['scale'][0]))
        master.resize((p, p), Image.LANCZOS).save(f"{ios}/{im['filename']}")
li = 'ios/Runner/Assets.xcassets/LaunchImage.imageset'
for n, s in [('LaunchImage.png', 160), ('LaunchImage@2x.png', 320), ('LaunchImage@3x.png', 480)]:
    square(s, 0.92).save(f'{li}/{n}')

master.resize((32, 32), Image.LANCZOS).save('web/favicon.png')
for s in (192, 512):
    master.resize((s, s), Image.LANCZOS).save(f'web/icons/Icon-{s}.png')
    square(s, 0.56, (255, 255, 255, 255)).convert('RGB').save(f'web/icons/Icon-maskable-{s}.png')
print('icons generated, content bbox', mark.getbbox())
