#!/usr/bin/env python3
"""把主人用 GPT 畫的角色圖（純綠背景、幾個全身的人物排成一橫列）轉成遊戲用的像素精靈圖。

GPT 畫的「像素畫」不是真的像素畫：方塊大小不固定（大約 4.8 個像素一格，會飄）、邊緣有雜色。
所以這裡不去對它的格子，而是重新取樣：
  1. 去掉綠色背景，把每個人物切出來
  2. 歸納出一組固定的顏色（色票）。同一個角色的每一張圖都要用同一份色票，
     站姿和走路的顏色才會一模一樣：第一張圖用 --save-palette 存下來，之後的圖用 --palette 讀回去
  3. 把人物縮到指定的大小：每一格取「佔最多面積的那個顏色」，不取平均，顏色才不會糊掉
  4. 同一張圖上的人物維持原圖的上下位置（走路時哪一格腳抬高，照 GPT 畫的），左右以頭為準置中，
     這樣站姿和走路的每一格疊起來，頭都在同一個位置，播放時不會左右晃

--lines 有兩種：
  keep  照原圖的精細度轉（每格約 1 到 1.5 個 GPT 方塊）。原圖的描線照留，不另外描外框。
  drop  縮小很多倍（每格 2 個方塊以上）。描線不到一格寬，參加投票只會變成零碎的黑點，所以丟掉，
        只留整格都是黑的地方，最後重描一圈深褐色的外輪廓；眼睛這種又小又鮮豔的特徵另外加權。

原圖是外來的檔案，請用 python3 -I 執行，原圖和這支腳本不要放同一個資料夾。

用法：
  python3 -I tools/art/gpt_sprite.py <原圖.png> <輸出資料夾> --name ryohaku \\
      [--order front,back,left,right] [--height 165 | --cell 4.7939] [--canvas 128x168] [--lines keep]
      [--save-palette 色票.png | --palette 色票.png] [--preview 預覽.png]

輸出：<輸出資料夾>/<name>_<order 的每一項>.png，畫布一樣大，人物腳底在畫布底邊。
需要 numpy、Pillow、scipy。
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage
from scipy.cluster.vq import kmeans2

OUTLINE = (38, 29, 23)          # 重描外輪廓用的深褐色，和場景、其他角色一致，不用純黑


# ---- 顏色空間：在 OKLab 裡比較顏色，分群的結果比較接近眼睛看到的差別 ----

def srgb_to_oklab(rgb):
    c = rgb.astype(np.float64) / 255.0
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    l = 0.4122214708 * lin[..., 0] + 0.5363325363 * lin[..., 1] + 0.0514459929 * lin[..., 2]
    m = 0.2119034982 * lin[..., 0] + 0.6806995451 * lin[..., 1] + 0.1073969566 * lin[..., 2]
    s = 0.0883024619 * lin[..., 0] + 0.2817188376 * lin[..., 1] + 0.6299787005 * lin[..., 2]
    l, m, s = np.cbrt(l), np.cbrt(m), np.cbrt(s)
    return np.stack([
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s], axis=-1)


def oklab_to_srgb(lab):
    L, a, b = lab[..., 0], lab[..., 1], lab[..., 2]
    l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s = (L - 0.0894841775 * a - 1.2914855480 * b) ** 3
    lin = np.stack([
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s], axis=-1)
    lin = np.clip(lin, 0.0, 1.0)
    c = np.where(lin <= 0.0031308, lin * 12.92, 1.055 * lin ** (1 / 2.4) - 0.055)
    return np.clip(np.round(c * 255.0), 0, 255).astype(np.uint8)


# ---- 1. 去背、切人物 ----

def key_green(rgb, margin):
    """回傳前景遮罩。背景是綠色明顯高過紅和藍的像素。"""
    a = rgb.astype(np.int16)
    spill = a[..., 1] - np.maximum(a[..., 0], a[..., 2])
    return spill < margin


def split_figures(fg, gap=20):
    """依空白的直欄把一橫列的人物切開，回傳每個人物的 (x0, x1)，右邊不含。"""
    cols = np.where(fg.sum(0) > 2)[0]
    if len(cols) == 0:
        sys.exit('圖裡找不到人物：整張都被當成背景了')
    spans, start, prev = [], cols[0], cols[0]
    for x in list(cols[1:]) + [None]:
        if x is None or x - prev > gap:
            spans.append((int(start), int(prev) + 1))
            start = x
        prev = x
    return spans


# ---- 2. 色票 ----

def build_palette(lab_pixels, k, seed=7):
    rng = np.random.default_rng(seed)
    sample = lab_pixels if len(lab_pixels) <= 60000 else lab_pixels[rng.choice(len(lab_pixels), 60000, replace=False)]
    centers, _ = kmeans2(sample, k, minit='++', seed=seed, iter=40)
    return centers[np.argsort(centers[:, 0])]          # 由暗到亮排，存成圖比較好看


def nearest(lab, centers):
    """每個像素最接近色票的哪一色。分批算，省記憶體。"""
    flat = lab.reshape(-1, 3)
    out = np.empty(len(flat), dtype=np.int32)
    for i in range(0, len(flat), 200000):
        d = ((flat[i:i + 200000, None, :] - centers[None, :, :]) ** 2).sum(-1)
        out[i:i + 200000] = d.argmin(1)
    return out.reshape(lab.shape[:-1])


# ---- 3. 縮小：每一格取佔最多面積的顏色 ----

def shrink(idx, fg, core, kinds, cell, shift, opt):
    """idx：每個像素的色票編號；fg：前景；core：離背景夠遠、顏色沒被綠色污染的前景。
    kinds：色票每一色是不是描線的黑（ink）、是不是鮮豔的點綴色（accent）。
    cell：幾個原圖像素合成一格；shift：切格子前先往右、往下錯開幾個像素。
    回傳 (色票編號的小圖, 不透明遮罩, 這種切法的分數)。小圖的最後一列對齊這一段原圖的底邊。"""
    ink, accent = kinds
    k = len(ink)
    h, w = fg.shape
    rows = int(np.ceil((h + shift[1]) / cell))
    cols = int(np.ceil((w + shift[0]) / cell))
    cy = np.clip(rows - 1 - ((h - 1 - np.arange(h) + shift[1]) / cell).astype(int), 0, rows - 1)
    cx = np.clip(((np.arange(w) + shift[0]) / cell).astype(int), 0, cols - 1)
    gy, gx = np.meshgrid(cy, cx, indexing='ij')

    covered = np.zeros((rows, cols))
    np.add.at(covered, (gy[fg], gx[fg]), 1.0)
    opaque = covered >= opt.cover * cell * cell
    hist = np.zeros((rows, cols, k))
    np.add.at(hist, (gy[core], gx[core], idx[core]), 1.0)
    total = np.maximum(hist.sum(-1), 1.0)
    share = hist / total[..., None]
    if opt.lines == 'keep':
        pick = hist.argmax(-1)
        has = np.zeros((rows, cols), dtype=bool)
    else:
        fill = hist * ~ink
        ink_share = (hist * ink).sum(-1) / total
        pick = fill.argmax(-1)
        # 整格幾乎都是黑的（刀鞘、很深的陰影）才用黑色
        dark = (ink_share >= opt.ink) | (fill.sum(-1) < 1.0)
        pick = np.where(dark, (hist * ink).argmax(-1), pick)
        # 又小又鮮豔的特徵（眼睛、刀鐔）：這一格佔得不多，但周圍幾乎沒有這個顏色，就讓它贏
        near = ndimage.uniform_filter(share, size=(3, 3, 1), mode='constant')
        boosted = np.where(accent & (share >= opt.accent) & (near < 0.34), share, 0.0)
        has = (boosted.max(-1) > 0) & ~dark
        pick = np.where(has, boosted.argmax(-1), pick)
    # 一格裡完全沒有可用的顏色（整格都在邊緣）：退而用全部的前景像素
    empty = hist.sum(-1) < 1.0
    if (empty & opaque).any():
        rough = np.zeros((rows, cols, k))
        np.add.at(rough, (gy[fg], gx[fg], idx[fg]), 1.0)
        pick = np.where(empty, rough.argmax(-1), pick)
    # 分數：每格被選中的顏色佔了多少。越高表示格子切得越準
    won = np.take_along_axis(share, pick[..., None], -1)[..., 0]
    score = (won * np.where(has, 3.0, 1.0))[opaque].mean() if opaque.any() else 0.0
    return pick, opaque, score


def shrink_sheet(figures, kinds, cell, opt):
    """整張圖的人物用同一個上下錯位（不然各格的頭會差一個像素、播放時會抖），左右錯位各自挑最好的。"""
    best = None
    for sy in range(opt.search):
        picked, total = [], 0.0
        for idx, fg, core in figures:
            cands = [shrink(idx, fg, core, kinds, cell, (sx * cell / opt.search, sy * cell / opt.search), opt)
                     for sx in range(opt.search)]
            top = max(cands, key=lambda c: c[2])
            picked.append(top)
            total += top[2]
        if best is None or total > best[0]:
            best = (total, picked)
    return best[1]


def despeckle(pick, opaque, keep):
    """單獨一個、和上下左右都不同色的像素，換成鄰居裡最多的顏色。keep 裡的顏色（鮮豔的小特徵）不動。"""
    out = pick.copy()
    rows, cols = pick.shape
    for y in range(rows):
        for x in range(cols):
            if not opaque[y, x] or keep[pick[y, x]]:
                continue
            around = [pick[j, i] for j, i in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1))
                      if 0 <= j < rows and 0 <= i < cols and opaque[j, i]]
            if len(around) >= 3 and pick[y, x] not in around:
                vals, counts = np.unique(around, return_counts=True)
                if counts.max() >= 2:
                    out[y, x] = vals[counts.argmax()]
    return out


# ---- 4. 對齊畫布、外輪廓 ----

def to_canvas(pick, opaque, colors, canvas_w, canvas_h, ring_on, label):
    """opaque 的最後一列是這張圖的地面（整張圖裡站得最低的那隻腳）。"""
    rows, cols = opaque.shape
    pad = 1 if ring_on else 0
    ys, xs = np.where(opaque)
    used = rows - ys.min()                             # 從頭頂到這張圖的底線
    # 左右以頭為準：頭頂往下一成八的範圍裡，不透明像素的中間位置
    head = np.where(opaque[ys.min():ys.min() + max(3, int(round(used * 0.18)))])[1]
    x0 = int(round(canvas_w / 2.0 - (np.median(head) + 0.5)))
    y0 = canvas_h - pad - rows
    if used + 2 * pad > canvas_h or xs.min() + x0 < pad or xs.max() + x0 > canvas_w - 1 - pad:
        sys.exit('%s：人物佔 %dx%d，以頭置中後放不進 %dx%d 的畫布，請加大 --canvas'
                 % (label, xs.max() - xs.min() + 1, used, canvas_w, canvas_h))
    img = np.zeros((canvas_h, canvas_w, 4), dtype=np.uint8)
    img[y0 + ys, x0 + xs, :3] = colors[pick[ys, xs]]
    img[y0 + ys, x0 + xs, 3] = 255
    if ring_on:
        solid = img[..., 3] > 0
        ring = np.zeros_like(solid)
        ring[1:, :] |= solid[:-1, :]
        ring[:-1, :] |= solid[1:, :]
        ring[:, 1:] |= solid[:, :-1]
        ring[:, :-1] |= solid[:, 1:]
        ring &= ~solid
        img[ring] = OUTLINE + (255,)
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('source')
    ap.add_argument('out_dir')
    ap.add_argument('--name', required=True, help='輸出檔名的開頭，例如 ryohaku 或 ryohaku_walk_front')
    ap.add_argument('--order', default='front,back,left,right', help='圖上由左到右各是什麼，接在檔名後面')
    ap.add_argument('--height', type=int, default=165, help='圖上最高的人物縮到幾個像素高')
    ap.add_argument('--cell', type=float, help='直接指定幾個原圖像素合成一格。同一個角色的第二張圖起用這個，大小才會和第一張一樣')
    ap.add_argument('--canvas', default='128x168', help='輸出畫布的寬x高')
    ap.add_argument('--lines', choices=('keep', 'drop'), default='keep', help='見上面的說明')
    ap.add_argument('--colors', type=int, default=32, help='色票有幾色（有給 --palette 時不用）')
    ap.add_argument('--palette', help='讀這份色票（--save-palette 存出來的圖）')
    ap.add_argument('--save-palette', help='把這次歸納出的色票存成圖')
    ap.add_argument('--green', type=int, default=40, help='綠色比紅藍高出多少才算背景')
    ap.add_argument('--cover', type=float, default=0.5, help='一格裡人物佔幾成以上才算不透明')
    ap.add_argument('--ink', type=float, default=0.6, help='--lines drop：一格裡描線的黑佔幾成以上才留成黑色')
    ap.add_argument('--accent', type=float, default=0.2, help='--lines drop：鮮豔的小特徵在一格裡佔幾成以上就保留')
    ap.add_argument('--search', type=int, default=6, help='切格子時每個方向試幾種錯開的位置')
    ap.add_argument('--preview', help='另外存一張放大的總覽圖')
    args = ap.parse_args()

    names = args.order.split(',')
    canvas_w, canvas_h = (int(v) for v in args.canvas.lower().split('x'))
    rgb = np.asarray(Image.open(args.source).convert('RGB'))
    fg = key_green(rgb, args.green)
    spans = split_figures(fg)
    if len(spans) != len(names):
        sys.exit('圖上切出 %d 個人物，但 --order 給了 %d 個名稱' % (len(spans), len(names)))
    # 整張圖共用同一段上下範圍，人物之間的高低差才會保留
    rows_used = np.where(fg.sum(1) > 2)[0]
    y0, y1 = int(rows_used[0]), int(rows_used[-1]) + 1

    # 人物邊緣三個像素混到了背景的綠，不拿來決定顏色
    core = ndimage.binary_erosion(fg, iterations=3)
    lab = srgb_to_oklab(rgb)
    if args.palette:
        colors = np.asarray(Image.open(args.palette).convert('RGB'))[0]
        centers = srgb_to_oklab(colors)
    else:
        centers = build_palette(lab[core], args.colors)
        colors = oklab_to_srgb(centers)
    if args.save_palette:
        Image.fromarray(colors[None, :, :], 'RGB').save(args.save_palette)
    idx = nearest(lab, centers)
    chroma = np.hypot(centers[:, 1], centers[:, 2])
    ink = (centers[:, 0] < 0.245) & (chroma < 0.05)     # 描線用的近黑色
    accent = (chroma > 0.105) & ~ink                     # 鮮豔的顏色：紅、金
    kinds = (ink, accent)

    cell = args.cell if args.cell else (y1 - y0) / float(args.height)
    figures = [(idx[y0:y1, a:b], fg[y0:y1, a:b], core[y0:y1, a:b]) for a, b in spans]
    os.makedirs(args.out_dir, exist_ok=True)
    outputs = []
    shrunk = shrink_sheet(figures, kinds, cell, args)
    # 切格子時往下錯開過，最底下可能多出空的列：整張圖一起裁掉，站得最低的腳才會踩在畫布底邊
    ground = max(np.where(opaque.any(1))[0].max() for _, opaque, _ in shrunk) + 1
    for name, (pick, opaque, score) in zip(names, shrunk):
        pick, opaque = pick[:ground], opaque[:ground]
        pick = despeckle(pick, opaque, accent)
        img = to_canvas(pick, opaque, colors, canvas_w, canvas_h, args.lines == 'drop', name)
        Image.fromarray(img, 'RGBA').save(os.path.join(args.out_dir, '%s_%s.png' % (args.name, name)))
        solid = np.where(img[..., 3] > 0)
        print('%s：佔 %dx%d，離畫布底邊 %d 列，切格子的分數 %.2f' % (
            name, solid[1].max() - solid[1].min() + 1, solid[0].max() - solid[0].min() + 1,
            canvas_h - 1 - solid[0].max(), score))
        outputs.append(img)
    if not any((img[-1, :, 3] > 0).any() for img in outputs):
        sys.exit('沒有任何一格的腳踩在畫布底邊，請檢查原圖或 --canvas')
    print('--cell %.4f（每 %.2f 個原圖像素合成一格），色票 %d 色，放在 %s' % (cell, cell, len(colors), args.out_dir))

    if args.preview:
        zoom = max(1, 512 // canvas_h)
        sheet = Image.new('RGB', ((canvas_w * zoom + 16) * len(outputs) + 16, canvas_h * zoom + 32), (72, 78, 88))
        for i, img in enumerate(outputs):
            big = Image.fromarray(img, 'RGBA').resize((canvas_w * zoom, canvas_h * zoom), Image.NEAREST)
            sheet.paste(big, (16 + i * (canvas_w * zoom + 16), 16), big)
        sheet.save(args.preview)


if __name__ == '__main__':
    main()
