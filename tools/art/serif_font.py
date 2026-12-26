#!/usr/bin/env python3
"""從 Noto Serif TC（字重 600）裁出畫面上用到的字，輸出 <專案>/assets/fonts/serif.woff2 與授權檔。
改了畫面文字、出現新的字就重跑。做法沿用動作版的 tools/art/serif_font.py。

產生：python3 -I tools/art/serif_font.py <專案資料夾> <字型套件的 files 資料夾> <暫存資料夾>
只檢查有沒有缺字：python3 -I tools/art/serif_font.py <專案資料夾> --check

字型套件是 npm 的 @fontsource/noto-serif-tc（SIL OFL 1.1，目前用 6.0.0 版，約 50MB）。下載並解開：
  mkdir -p /tmp/fontsrc/pkg && cd /tmp/fontsrc && npm pack @fontsource/noto-serif-tc@6.0.0 \
      && tar -xzf fontsource-noto-serif-tc-6.0.0.tgz -C pkg
<字型套件的 files 資料夾> 就是 /tmp/fontsrc/pkg/package/files，<暫存資料夾> 給一個空的（例如 /tmp/fontsrc/tmp）。
它是下載來的檔案，解開在獨立的資料夾，用 python3 -I 執行這支腳本，不要在那個資料夾裡執行任何東西。
要用到 fonttools 與 brotli（pip install fonttools brotli）。
"""
import glob
import os
import shutil
import sys

from fontTools import merge, subset
from fontTools.ttLib import TTFont

root = sys.argv[1]
out = os.path.join(root, 'assets/fonts/serif.woff2')
# 畫面上的字都寫在 .gd 裡。之後有資料檔（對白、物品名稱）時，把它們加進這個清單。
sources = [f for f in glob.glob(os.path.join(root, '**/*.gd'), recursive=True) if '/.godot/' not in f]
left = {ord(c) for f in sources for c in open(f, encoding='utf8').read() if ord(c) >= 32} | set(range(32, 127))

if sys.argv[2] == '--check':
    miss = left - set(TTFont(out, lazy=True).getBestCmap())
    print('缺字：' + ''.join(map(chr, sorted(miss))) if miss else '字型齊全')
    sys.exit(bool(miss))

src, tmp = sys.argv[2:4]
os.makedirs(os.path.dirname(out), exist_ok=True)
os.makedirs(tmp, exist_ok=True)
parts = []
# 套件把字切成一百多個檔（拉丁字母、標點、中文的各個區段……），每個用得到的檔各裁一次，最後合併成一個。
# 檔名有兩種：…-600-normal.woff2 與 …-600-normal-<編號>.woff2（6.0.0 版的中文是後者），兩種都要讀。
for f in sorted(glob.glob(os.path.join(src, 'noto-serif-tc-*-600-normal*.woff2'))):
    use = left & set(TTFont(f, lazy=True).getBestCmap())
    if not use:
        continue
    left -= use
    o = subset.Options()
    o.layout_features = []
    o.hinting = False
    o.notdef_outline = True
    font = subset.load_font(f, o)
    s = subset.Subsetter(o)
    s.populate(unicodes=use)
    s.subset(font)
    font.flavor = None
    parts.append(os.path.join(tmp, f'p{len(parts)}.ttf'))
    font.save(parts[-1])
merged = merge.Merger().merge(parts)
merged.flavor = 'woff2'
merged.save(out)
shutil.copyfile(os.path.join(src, '..', 'LICENSE'), os.path.join(os.path.dirname(out), 'serif-LICENSE.txt'))
print(len(parts), '段，', os.path.getsize(out), '位元組，字型裡沒有的字：', ''.join(map(chr, sorted(left))) or '無')
