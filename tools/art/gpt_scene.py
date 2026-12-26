#!/usr/bin/env python3
"""把主人用 GPT 畫的場景素材轉成遊戲用的貼圖。密度一律是每公尺 88 個像素（和角色相同）。

三種素材，三個子指令：

  cutout  去背的物件：洋紅（或綠）背景上排成一列的幾樣東西 → 一樣一張的立牌圖，底邊就是貼地的那條線。
          圖上有當比例尺的角色時（--items 裡叫 ruler 的那一個），其他東西照他的身高換算大小。
  tile    整張鋪滿的貼圖（石板路、屋頂）→ 上下左右接得起來的大張貼圖。
          做法是「拼貼合成」：從原圖剪一塊一塊、重疊的地方挑最不明顯的路線接起來，所以成品可以比原圖大，
          重複的感覺也比直接把原圖排好幾次少。
  face    整張鋪滿的牆面（房子的正面）→ 一面一張的牆面圖，另外存一張發光圖（亮著的窗），檔名多一個 _e。
          牆的上半是三角形（山牆）、外面是洋紅色背景的，加 --key magenta。

共同的做法和 gpt_sprite.py 一樣：GPT 的「像素畫」方塊大小不固定，所以不去對它的格子，
而是歸納出一組固定的顏色，再照需要的大小重新取樣，每一格取佔最多面積的顏色。

原圖是外來的檔案，請用 python3 -I 執行，原圖和這支腳本不要放同一個資料夾。需要 numpy、Pillow、scipy。

用法（在倉庫根目錄）：
  python3 -I tools/art/gpt_scene.py cutout <原圖> <輸出資料夾> --items ruler,lamp,barrel,crate,sacks [--glow lamp]
  python3 -I tools/art/gpt_scene.py cutout <原圖> <輸出資料夾> --items tree_a --heights tree_a=4.8
  python3 -I tools/art/gpt_scene.py tile <原圖> <輸出.png> [--block 4.8] [--size 704x704]
  python3 -I tools/art/gpt_scene.py face <原圖> <輸出.png> --height-m 4.43 [--pieces 0-552,993-1536]
每個子指令都可以加 --preview <圖> 存一張放大的總覽，轉完要親眼看。
小鎮場景實際用的指令都寫在 tools/art/build_town.sh，改素材就改那裡重跑。
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage, signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gpt_sprite import build_palette, despeckle, nearest, oklab_to_srgb, srgb_to_oklab  # noqa: E402

PPM = 88.0                      # 每公尺幾個像素。和 hd2d.gd 的 PX_PER_M 相同
RULER_M = 1.875                 # 當比例尺的角色（了白，含頭髮與靴底）有多高


# ---- 共用：去背、歸納顏色、重新取樣 ----

def key_background(rgb, key, margin):
    """回傳前景遮罩。洋紅背景：紅和藍都明顯高過綠；綠背景：綠明顯高過紅和藍。"""
    a = rgb.astype(np.int16)
    if key == 'magenta':
        spill = np.minimum(a[..., 0], a[..., 2]) - a[..., 1]
    else:
        spill = a[..., 1] - np.maximum(a[..., 0], a[..., 2])
    return spill < margin


def _grid(h, w, cell, shift):
    """原圖的每個像素屬於小圖的哪一格。shift：切格子前先往右、往下錯開幾個像素。小圖的最後一列對齊原圖的底邊。
    回傳 (每個像素的格子編號, 小圖的列數, 小圖的欄數)。"""
    rows = int(np.ceil((h + shift[1]) / cell))
    cols = int(np.ceil((w + shift[0]) / cell))
    cy = np.clip(rows - 1 - ((h - 1 - np.arange(h) + shift[1]) / cell).astype(int), 0, rows - 1)
    cx = np.clip(((np.arange(w) + shift[0]) / cell).astype(int), 0, cols - 1)
    return cy[:, None] * cols + cx[None, :], rows, cols


def vote(idx, fg, core, k, cell, shift):
    """把原圖每 cell 個像素合成一格，每格取佔最多面積的顏色。
    idx：每個像素的色票編號；fg：前景；core：拿來決定顏色的像素（前景裡離背景夠遠的）。
    回傳 (色票編號的小圖, 不透明遮罩, 這種切法的分數)。"""
    cid, rows, cols = _grid(idx.shape[0], idx.shape[1], cell, shift)
    n = rows * cols
    covered = np.bincount(cid[fg], minlength=n).reshape(rows, cols)
    hist = np.bincount(cid[core] * k + idx[core], minlength=n * k).reshape(rows, cols, k)
    opaque = covered >= 0.5 * cell * cell
    pick = hist.argmax(-1)
    total = hist.sum(-1)
    empty = total < 1
    if (empty & opaque).any():                       # 整格都在邊緣：退而用全部的前景像素
        rough = np.bincount(cid[fg] * k + idx[fg], minlength=n * k).reshape(rows, cols, k)
        pick = np.where(empty, rough.argmax(-1), pick)
    won = np.take_along_axis(hist, pick[..., None], -1)[..., 0] / np.maximum(total, 1)
    score = float(won[opaque].mean()) if opaque.any() else 0.0
    return pick, opaque, score


def best_vote(idx, fg, core, k, cell, search):
    """試幾種錯開的位置，挑每格顏色最一致的那一種（格子切得最準）。回傳的最後一項是挑中的錯開位置。"""
    best = None
    for sy in range(search):
        for sx in range(search):
            shift = (sx * cell / search, sy * cell / search)
            got = vote(idx, fg, core, k, cell, shift)
            if best is None or got[2] > best[2]:
                best = got + (shift,)
    return best


def quantize(rgb, core, k, seed=7):
    """歸納出 k 個顏色，回傳 (色票 RGB, 色票 OKLab, 每個像素的色票編號, 每個像素的 OKLab)。"""
    lab = srgb_to_oklab(rgb)
    centers = build_palette(lab[core], k, seed)
    centers = centers[~np.isnan(centers).any(1)]
    return oklab_to_srgb(centers), centers, nearest(lab, centers), lab


def glow_mask(lab, l_min, b_min):
    """原圖上哪些像素算「亮著的火光」：夠亮、偏黃橘；太紅的（花）和偏綠的（葉子）不算。
    直接看原圖的顏色，不看歸納後的色票：火焰只有一點點大，歸納時常被併進木頭的反光色。"""
    return (lab[..., 0] >= l_min) & (lab[..., 2] >= b_min) & (lab[..., 1] > -0.03) & (lab[..., 1] < 0.12)


def shrink_lit(rgb, lit, cell, shift):
    """把原圖上亮著的像素縮到小圖：一格裡有一半以上是亮的才算亮，顏色取那些亮像素的平均。
    回傳 (小圖的亮處遮罩, 小圖的顏色)。格子的切法要和 vote 用的一樣。"""
    cid, rows, cols = _grid(lit.shape[0], lit.shape[1], cell, shift)
    n = rows * cols
    count = np.bincount(cid[lit], minlength=n)
    color = np.zeros((n, 3))
    for c in range(3):
        color[:, c] = np.bincount(cid[lit], weights=rgb[..., c][lit].astype(np.float64), minlength=n)
    color /= np.maximum(count, 1)[:, None]
    on = count >= 0.5 * cell * cell
    return on.reshape(rows, cols), np.clip(np.rint(color), 0, 255).astype(np.uint8).reshape(rows, cols, 3)


def big_parts(mask, min_area):
    """只留連成一片、至少 min_area 個像素的部分。零星的亮點（木頭的反光）不算火光。"""
    labels, count = ndimage.label(mask, structure=np.ones((3, 3)))
    if count == 0:
        return mask & False
    sizes = np.bincount(labels.ravel(), minlength=count + 1)
    sizes[0] = 0
    return (sizes >= min_area)[labels]


def scale2x(pick, opaque):
    """把像素圖放大成兩倍（Scale2x／EPX）：每個像素變成 2×2，斜線的階梯順便補圓，看起來像本來就畫得比較細。
    GPT 把大東西（樹）畫得比角色粗一倍時用，放大後一格還是遊戲的一個像素。透明也當成一種顏色一起處理。"""
    p = np.where(opaque, pick, -1)
    q = np.pad(p, 1, mode='edge')
    a, d = q[:-2, 1:-1], q[2:, 1:-1]                  # 上、下
    c, b = q[1:-1, :-2], q[1:-1, 2:]                  # 左、右
    out = np.repeat(np.repeat(p, 2, 0), 2, 1)
    out[0::2, 0::2] = np.where((c == a) & (c != d) & (a != b), a, p)
    out[0::2, 1::2] = np.where((a == b) & (a != c) & (b != d), b, p)
    out[1::2, 0::2] = np.where((d == c) & (d != b) & (c != a), c, p)
    out[1::2, 1::2] = np.where((b == d) & (b != a) & (d != c), d, p)
    return np.maximum(out, 0), out >= 0


def save_preview(path, images, zoom, bg=(72, 78, 88)):
    """把幾張圖放大排成一列存起來，轉完親眼看用。"""
    hs = [im.shape[0] * zoom for im in images]
    ws = [im.shape[1] * zoom for im in images]
    sheet = Image.new('RGB', (sum(ws) + 16 * (len(images) + 1), max(hs) + 32), bg)
    x = 16
    for im, w, h in zip(images, ws, hs):
        mode = 'RGBA' if im.shape[2] == 4 else 'RGB'
        big = Image.fromarray(im, mode).resize((w, h), Image.NEAREST)
        sheet.paste(big, (x, 16 + max(hs) - h), big if mode == 'RGBA' else None)
        x += w + 16
    sheet.save(path)


# ---- cutout：去背的物件 ----

def find_items(fg, join, min_area):
    """把前景分成一樣一樣的東西：先把遮罩長大一點，相連的算同一樣。回傳由左到右的 (切片, 遮罩)。"""
    grown = ndimage.binary_dilation(fg, iterations=join)
    labels, count = ndimage.label(grown)
    items = []
    for i, box in enumerate(ndimage.find_objects(labels), 1):
        mask = (labels[box] == i) & fg[box]
        if mask.sum() >= min_area:
            items.append((box, mask))
    items.sort(key=lambda it: (it[0][1].start + it[0][1].stop) / 2.0)
    return items


def cmd_cutout(args):
    names = args.items.split(',')
    heights = dict((kv.split('=')[0], float(kv.split('=')[1])) for kv in args.heights.split(',')) if args.heights else {}
    glow_names = set(args.glow.split(',')) if args.glow else set()
    doubled = set(args.double.split(',')) if args.double else set()
    rgb = np.asarray(Image.open(args.source).convert('RGB'))
    fg = key_background(rgb, args.key, args.margin)
    items = find_items(fg, args.join, args.min_area)
    if len(items) != len(names):
        sys.exit('圖上切出 %d 樣東西，但 --items 給了 %d 個名稱。各樣的位置：%s' % (
            len(items), len(names), ['x %d..%d' % (b[1].start, b[1].stop) for b, _ in items]))
    core = ndimage.binary_erosion(fg, iterations=3)   # 邊緣三個像素混到了背景色，不拿來決定顏色
    for_palette = core.copy()                         # 比例尺不會輸出，不要讓他的顏色佔掉色票
    if 'ruler' in names:
        box, mask = items[names.index('ruler')]
        for_palette[box] &= ~mask
    colors, centers, idx, lab = quantize(rgb, for_palette, args.colors)
    k = len(colors)
    lit = glow_mask(lab, args.glow_l, args.glow_b) & fg

    def tall(box, mask):
        ys = np.where(mask.any(1))[0]
        return ys[-1] - ys[0] + 1

    sheet_scale = None                               # 這張圖上每公尺幾個原圖像素
    if 'ruler' in names:
        sheet_scale = tall(*items[names.index('ruler')]) / args.ruler
        print('比例尺：角色高 %d 個原圖像素，這張圖每公尺 %.1f 個原圖像素（每 %.2f 個合成一格）' % (
            tall(*items[names.index('ruler')]), sheet_scale, sheet_scale / PPM))
    os.makedirs(args.out_dir, exist_ok=True)
    shown = []
    for name, (box, mask) in zip(names, items):
        if name in ('ruler', '_'):
            continue
        if name in heights:
            cell = tall(box, mask) / (heights[name] * PPM)
        elif sheet_scale:
            cell = sheet_scale / PPM
        else:
            sys.exit('%s：不知道要多大。圖上放一個 ruler，或用 --heights %s=<公尺>' % (name, name))
        if name in doubled:
            cell *= 2.0                              # 先照兩倍粗轉，再放大兩倍
        pick, opaque, score, shift = best_vote(idx[box], mask, core[box] & mask, k, cell, args.search)
        on, fire = shrink_lit(rgb[box], lit[box] & mask, cell, shift)
        keep = np.where(opaque.any(1))[0]
        pick, opaque = pick[keep[0]:keep[-1] + 1], opaque[keep[0]:keep[-1] + 1]
        on, fire = on[keep[0]:keep[-1] + 1], fire[keep[0]:keep[-1] + 1]
        pick = despeckle(pick, opaque, np.zeros(k, bool))
        if name in doubled:
            pick, opaque = scale2x(pick, opaque)
            on, fire = (np.repeat(np.repeat(a, 2, 0), 2, 1) for a in (on, fire))
        rows = opaque.shape[0]
        xs = np.where(opaque.any(0))[0]
        # 左右以貼地的那一段為準（樹幹、燈柱的底部），放在畫布正中央：遊戲裡立牌的原點在底邊中央
        foot = np.where(opaque[rows - max(3, int(round(rows * 0.06))):].any(0))[0]
        mid = (foot.min() + foot.max() + 1) / 2.0
        half = int(np.ceil(max(mid - xs.min(), xs.max() + 1 - mid))) + 1
        x0 = half - int(round(mid))
        img = np.zeros((rows, half * 2, 4), np.uint8)
        ys, xx = np.where(opaque)
        img[ys, xx + x0, :3] = colors[pick[ys, xx]]
        img[ys, xx + x0, 3] = 255
        Image.fromarray(img, 'RGBA').save(os.path.join(args.out_dir, name + '.png'))
        note = ''
        if name in glow_names:
            # 火光：夠亮夠黃、而且連成一片的像素
            on = big_parts(on & opaque, args.glow_area)
            e = np.zeros((rows, half * 2, 3), np.uint8)
            ys, xx = np.where(on)
            if len(ys):
                e[ys, xx + x0] = fire[ys, xx]
                # 火光周圍的燈罩玻璃也跟著亮一點：離火光 --glow-spread 個像素以內、不是深色框架的地方，塗上淡一點的火光色
                if args.glow_spread > 0:
                    near = ndimage.binary_dilation(on, iterations=args.glow_spread) & opaque & ~on
                    near &= centers[pick][..., 0] > args.glow_frame
                    warm = fire[ys, xx].astype(np.float64).mean(0)
                    gy, gx = np.where(near)
                    e[gy, gx + x0] = np.clip(warm * args.glow_dim, 0, 255).astype(np.uint8)
                note = '，發光的部分 %d 個像素，中心離地 %.2f 公尺、離中線 %+.2f 公尺' % (
                    len(ys), (rows - ys.mean()) / PPM, (xx.mean() + x0 - half) / PPM)
            else:
                note = '，沒有找到發光的部分（調 --glow-l、--glow-b、--glow-area）'
            Image.fromarray(e, 'RGB').save(os.path.join(args.out_dir, name + '_e.png'))
            shown.append(np.dstack([e, np.full(e.shape[:2], 255, np.uint8)]))
        print('%s：%dx%d 像素，%.2f 公尺高、%.2f 公尺寬，每 %.2f 個原圖像素合成一格，分數 %.2f%s' % (
            name, img.shape[1], rows, rows / PPM, (xs.max() - xs.min() + 1) / PPM, cell, score, note))
        shown.append(img)
    if args.preview:
        save_preview(args.preview, shown, args.zoom)


# ---- tile：鋪滿的貼圖，做成接得起來的大張 ----

def flatten_light(rgb, strength):
    """把整張圖大範圍的明暗差拉平（GPT 常把中間畫亮、四角畫暗），不然拼起來會一塊亮一塊暗。"""
    lab = srgb_to_oklab(rgb)
    L = lab[..., 0]
    wide = ndimage.gaussian_filter(L, sigma=max(rgb.shape[:2]) * 0.12, mode='reflect')
    lab[..., 0] = np.clip(L - strength * (wide - wide.mean()), 0.0, 1.0)
    return oklab_to_srgb(lab)


def find_period(L, lo=6, hi=90, min_peak=0.2):
    """圖樣是不是規則重複的（一排一排的瓦、磚）。是的話回傳 (橫向幾個像素重複一次, 直向幾個像素重複一次)，不是就回傳 None。
    隔排錯開半個的圖樣，直向要兩排才算重複一次。"""
    z = L - L.mean()
    f = np.fft.rfft2(z)
    ac = np.fft.irfft2(f * np.conj(f), s=z.shape)
    ac /= ac[0, 0]
    hi = min(hi, z.shape[0] // 3, z.shape[1] // 3)

    def main_peak(profile):
        # 隔排錯開的圖樣在半個單位的地方也有一個小峰，所以不能拿第一個峰：先找最強的峰，再取和它差不多強的裡面最近的一個
        peaks = [d for d in range(lo, hi)
                 if profile[d] > min_peak and profile[d] >= profile[d - 1] and profile[d] >= profile[d + 1]]
        if not peaks:
            return None
        top = max(profile[d] for d in peaks)
        return min(d for d in peaks if profile[d] >= 0.9 * top)

    pw = main_peak(ac[0])
    if pw is None:
        return None
    side = np.r_[np.arange(0, pw // 2 + 1), np.arange(-(pw // 2), 0)]      # 往左右錯開多少都試
    band = ac[:, side]
    row = main_peak(band.max(1))
    if row is None:
        return None
    shift = abs(int(side[band[row].argmax()]))
    return pw, (row * 2 if shift > pw // 4 else row)


def _strip_cost(src, sums, sq, strip, top, left):
    """原圖每個位置當這一塊的左上角時，指定的那一條（strip）和已經鋪好的內容差多少（平方差的總和）。"""
    th, tw = strip.shape[:2]
    if (th, tw) not in sums:
        sums[(th, tw)] = signal.fftconvolve(sq, np.ones((th, tw)), mode='valid')
    cross = np.zeros(sums[(th, tw)].shape)
    for c in range(3):
        cross += signal.fftconvolve(src[..., c], strip[::-1, ::-1, c], mode='valid')
    cost = sums[(th, tw)] - 2.0 * cross + (strip ** 2).sum()
    return cost[top:, left:]


def _edges(lab):
    """每個像素和右邊、下面的鄰居差多少（顏色的距離）。"""
    g = np.zeros(lab.shape[:2])
    g[:, :-1] += np.sqrt(((lab[:, 1:] - lab[:, :-1]) ** 2).sum(-1))
    g[:-1, :] += np.sqrt(((lab[1:, :] - lab[:-1, :]) ** 2).sum(-1))
    return g


def _seam(err):
    """在一條重疊區裡由上到下找一條差異最小的路線。回傳每一列的切點（欄）。"""
    rows, cols = err.shape
    cost = err.copy()
    for r in range(1, rows):
        prev = cost[r - 1]
        cost[r] += np.minimum(prev, np.minimum(np.r_[prev[1:], np.inf], np.r_[np.inf, prev[:-1]]))
    path = np.zeros(rows, int)
    path[-1] = int(cost[-1].argmin())
    for r in range(rows - 2, -1, -1):
        c = path[r + 1]
        lo, hi = max(0, c - 1), min(cols, c + 2)
        path[r] = lo + int(cost[r, lo:hi].argmin())
    return path


def quilt(src_idx, src_lab, out_h, out_w, patch, overlap, rng, tol):
    """拼貼合成：輸出是一張上下左右都接得起來的圖（色票編號）。
    一塊一塊由左到右、由上到下鋪，每一塊和左邊、上面重疊；最後一欄和最後一列還要繞回去和第一欄、第一列重疊。"""
    B = patch
    sh, sw = src_idx.shape
    if sh < B + 8 or sw < B + 8:
        sys.exit('原圖縮小後只有 %dx%d，比一塊（%d）大不了多少，請把 --patch 調小' % (sw, sh, B))
    ny = max(2, int(round(out_h / float(B - overlap))))
    nx = max(2, int(round(out_w / float(B - overlap))))
    tops = [int(round(i * out_h / float(ny))) for i in range(ny)]
    lefts = [int(round(j * out_w / float(nx))) for j in range(nx)]
    src = src_lab.astype(np.float64)
    sq = (src ** 2).sum(-1)
    sums = {}
    edge = _edges(src)
    out_idx = np.zeros((out_h, out_w), np.int32)
    out_lab = np.zeros((out_h, out_w, 3))
    vy, vx = sh - B + 1, sw - B + 1                   # 左上角可以放的範圍
    used = np.zeros((vy, vx))                         # 原圖每個位置被用過幾次，用過的加一點分數，少重複
    half = (B - overlap) // 2
    for i in range(ny):
        for j in range(nx):
            ys = (tops[i] + np.arange(B)) % out_h
            xs = (lefts[j] + np.arange(B)) % out_w
            old = out_lab[np.ix_(ys, xs)]
            # 這一塊四邊各和已經鋪好的內容重疊多寬。0 是那一邊還沒有東西
            ol = lefts[j - 1] + B - lefts[j] if j > 0 else 0
            ot = tops[i - 1] + B - tops[i] if i > 0 else 0
            orr = lefts[j] + B - out_w if j == nx - 1 else 0
            ob = tops[i] + B - out_h if i == ny - 1 else 0
            if ol == 0 and ot == 0:
                py, px = int(rng.integers(vy)), int(rng.integers(vx))
            else:
                cost = np.zeros((vy, vx))
                if ol:
                    cost += _strip_cost(src, sums, sq, old[:, :ol], 0, 0)[:vy, :vx]
                if orr:
                    cost += _strip_cost(src, sums, sq, old[:, B - orr:], 0, B - orr)[:vy, :vx]
                if ot:
                    cost += _strip_cost(src, sums, sq, old[:ot, :], 0, 0)[:vy, :vx]
                if ob:
                    cost += _strip_cost(src, sums, sq, old[B - ob:, :], B - ob, 0)[:vy, :vx]
                cost = np.maximum(cost, 0.0) * (1.0 + 0.25 * used)
                ok = np.argwhere(cost <= cost.min() * (1.0 + tol) + 1e-9)
                py, px = (int(v) for v in ok[rng.integers(len(ok))])
            used[max(0, py - half):py + half + 1, max(0, px - half):px + half + 1] += 1.0
            new_lab = src[py:py + B, px:px + B]
            new_idx = src_idx[py:py + B, px:px + B]
            take = np.ones((B, B), bool)               # 這一塊哪些像素要蓋上去
            # 接縫走在兩邊差異小的地方；兩邊本來就有明顯邊線的地方（石縫、瓦縫）切下去最看不出來，所以再除以邊線的強度
            err = ((new_lab - old) ** 2).sum(-1) / (edge[py:py + B, px:px + B] + _edges(old) + 0.02)
            if ol:
                cut = _seam(err[:, :ol])
                take[:, :ol] &= np.arange(ol)[None, :] >= cut[:, None]
            if orr:
                cut = _seam(err[:, B - orr:])
                take[:, B - orr:] &= np.arange(orr)[None, :] <= cut[:, None]
            if ot:
                cut = _seam(err[:ot, :].T)
                take[:ot, :] &= np.arange(ot)[:, None] >= cut[None, :]
            if ob:
                cut = _seam(err[B - ob:, :].T)
                take[B - ob:, :] &= np.arange(ob)[:, None] <= cut[None, :]
            gy, gx = np.meshgrid(ys, xs, indexing='ij')
            out_idx[gy[take], gx[take]] = new_idx[take]
            out_lab[gy[take], gx[take]] = new_lab[take]
    return out_idx


def cmd_tile(args):
    out_w, out_h = (int(v) for v in args.size.lower().split('x'))
    rgb = np.asarray(Image.open(args.source).convert('RGB'))
    if args.crop:
        x0, y0, x1, y1 = (int(v) for v in args.crop.split(','))
        rgb = rgb[y0:y1, x0:x1]
    if args.flatten > 0:
        rgb = flatten_light(rgb, args.flatten)
    everything = np.ones(rgb.shape[:2], bool)
    colors, centers, idx, _ = quantize(rgb, everything, args.colors)
    k = len(colors)
    cell = args.block * args.scale
    pick, _, score, _ = best_vote(idx, everything, everything, k, cell, args.search)
    small_lab = centers[pick]
    print('原圖 %dx%d，每 %.2f 個像素合成一格，縮成 %dx%d（%.2f×%.2f 公尺），分數 %.2f' % (
        rgb.shape[1], rgb.shape[0], cell, pick.shape[1], pick.shape[0], pick.shape[1] / PPM, pick.shape[0] / PPM, score))
    # 規則重複的圖樣（瓦、磚）：成品的寬高要是重複單位的整數倍，繞一圈回來才接得上
    period = None
    if args.period == 'auto':
        period = find_period(small_lab[..., 0])
    elif args.period != 'none':
        period = tuple(int(v) for v in args.period.lower().split('x'))
    if period:
        out_w = max(1, int(round(out_w / float(period[0])))) * period[0]
        out_h = max(1, int(round(out_h / float(period[1])))) * period[1]
        print('圖樣每 %dx%d 個像素重複一次，成品的大小調成 %dx%d' % (period[0], period[1], out_w, out_h))
    else:
        print('圖樣不是規則重複的，成品的大小照 --size')
    rng = np.random.default_rng(args.seed)
    out = quilt(pick, small_lab, out_h, out_w, args.patch, args.overlap, rng, args.tol)
    img = colors[out]
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    Image.fromarray(img, 'RGB').save(args.out)
    print('%s：%dx%d 像素（%.2f×%.2f 公尺），%d 色' % (args.out, out_w, out_h, out_w / PPM, out_h / PPM, k))
    if args.preview:
        # 排成 2×2 看接縫，旁邊放縮小後的原圖對照
        twice = np.tile(img, (2, 2, 1))
        save_preview(args.preview, [colors[pick], twice], args.zoom)


# ---- face：一面一張的牆面 ----

def splice(rgb, pieces, overlap):
    """只取圖上的幾段直條，由左到右接起來。相鄰兩段各多取半個 overlap，在重疊的地方挑一條差異最小的路線切開。
    pieces：[(x0, x1), ...]（像素）。用來從一面寬的牆拼出比較窄的牆（例如拿掉中間有門的那一段）。"""
    half = overlap // 2
    out = rgb[:, pieces[0][0]:pieces[0][1] + (half if len(pieces) > 1 else 0)].astype(np.int32)
    for n, (x0, x1) in enumerate(pieces[1:], 1):
        more = rgb[:, x0 - half:x1 + (half if n < len(pieces) - 1 else 0)].astype(np.int32)
        ov = half * 2
        err = ((out[:, -ov:] - more[:, :ov]) ** 2).sum(-1).astype(np.float64)
        cut = _seam(err)
        left = np.arange(ov)[None, :] < cut[:, None]
        mixed = np.where(left[..., None], out[:, -ov:], more[:, :ov])
        out = np.concatenate([out[:, :-ov], mixed, more[:, ov:]], 1)
    return out.astype(np.uint8)


def cmd_face(args):
    rgb = np.asarray(Image.open(args.source).convert('RGB'))
    if args.crop:
        x0, y0, x1, y1 = (int(v) for v in args.crop.split(','))
        rgb = rgb[y0:y1, x0:x1]
    if args.pieces:
        rgb = splice(rgb, [tuple(int(v) for v in part.split('-')) for part in args.pieces.split(',')], args.piece_overlap)
    if args.flip:
        rgb = rgb[:, ::-1]
    everything = np.ones(rgb.shape[:2], bool)
    if args.key:
        # 牆不是長方形（山牆）：背景的地方填上離它最近的牆的顏色。形狀由遊戲裡的模型決定，
        # 這樣模型的邊緣就算比圖上的輪廓多出一兩個像素，也不會露出背景色。輪廓邊緣三個像素混到背景，一起換掉
        fg = ndimage.binary_erosion(key_background(rgb, args.key, args.margin), iterations=3, border_value=1)
        near = ndimage.distance_transform_edt(~fg, return_distances=False, return_indices=True)
        rgb = rgb[near[0], near[1]]
    colors, centers, idx, lab = quantize(rgb, everything, args.colors)
    k = len(colors)
    cell = rgb.shape[0] / (args.height_m * PPM)
    pick, _, score, shift = best_vote(idx, everything, everything, k, cell, args.search)
    img = colors[pick]
    # 亮著的窗：原圖上夠亮夠橘、而且成片的地方。窗格的木條不亮，所以每一格玻璃各自成一片
    glass = glow_mask(lab, args.glow_l, args.glow_b)
    for part in args.glow_skip.split(';') if args.glow_skip else []:
        x0, y0, x1, y1 = (int(v) for v in part.split(','))
        glass[y0:y1, x0:x1] = False
    on, _ = shrink_lit(rgb, glass, cell, shift)
    on = ndimage.binary_opening(on, structure=np.ones((3, 3)))     # 樑上一條細細的反光不算
    keep = big_parts(on, args.glow_area)
    e = np.where(keep[..., None], img, 0).astype(np.uint8)
    stem = args.out[:-4] if args.out.lower().endswith('.png') else args.out
    os.makedirs(os.path.dirname(os.path.abspath(stem)), exist_ok=True)
    Image.fromarray(img, 'RGB').save(stem + '.png')
    Image.fromarray(e, 'RGB').save(stem + '_e.png')
    print('%s.png：%dx%d 像素（%.2f×%.2f 公尺），每 %.2f 個原圖像素合成一格，分數 %.2f，%d 色，發光的部分 %d 個像素' % (
        stem, img.shape[1], img.shape[0], img.shape[1] / PPM, img.shape[0] / PPM, cell, score, k, int(keep.sum())))
    if args.preview:
        save_preview(args.preview, [img, e], args.zoom)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest='cmd', required=True)

    def common(p, colors, glow=None):
        p.add_argument('--colors', type=int, default=colors, help='歸納成幾個顏色')
        p.add_argument('--search', type=int, default=4, help='切格子時每個方向試幾種錯開的位置')
        if glow:
            p.add_argument('--glow-l', type=float, default=glow[0], help='原圖上多亮以上才算火光（OKLab 的 L，0 到 1）')
            p.add_argument('--glow-b', type=float, default=glow[1], help='原圖上多黃以上才算火光（OKLab 的 b）')
        p.add_argument('--preview', help='另外存一張放大的總覽圖')
        p.add_argument('--zoom', type=int, default=3, help='總覽圖放大幾倍')

    c = sub.add_parser('cutout', help='去背的物件')
    c.add_argument('source')
    c.add_argument('out_dir')
    c.add_argument('--items', required=True, help='圖上由左到右各是什麼，用逗號分開；ruler 是當比例尺的角色，_ 是不要的')
    c.add_argument('--heights', help='個別指定高度（公尺），例如 tree_a=4.8,lamp=2.6。沒指定的照比例尺換算')
    c.add_argument('--ruler', type=float, default=RULER_M, help='比例尺的角色有多高（公尺）')
    c.add_argument('--glow', help='哪幾樣有火光，另外存發光圖，用逗號分開')
    c.add_argument('--glow-area', type=int, default=6, help='連成一片的亮處至少幾個像素才算火光')
    c.add_argument('--glow-spread', type=int, default=0, help='火光周圍幾個像素以內的燈罩玻璃也跟著亮')
    c.add_argument('--glow-frame', type=float, default=0.42, help='多暗以下算燈的框架，不跟著亮（OKLab 的 L）')
    c.add_argument('--glow-dim', type=float, default=0.55, help='燈罩玻璃的亮度是火光的幾成')
    c.add_argument('--double', help='哪幾樣要先照兩倍粗轉、再放大兩倍（GPT 畫得比角色粗的大東西），用逗號分開')
    c.add_argument('--key', choices=('magenta', 'green'), default='magenta', help='背景的顏色')
    c.add_argument('--margin', type=int, default=60, help='背景色比其他顏色高出多少才算背景')
    c.add_argument('--join', type=int, default=8, help='相隔幾個像素以內算同一樣東西')
    c.add_argument('--min-area', type=int, default=600, help='小於這麼多像素的碎屑不算')
    common(c, 48, (0.80, 0.11))
    c.set_defaults(func=cmd_cutout)

    t = sub.add_parser('tile', help='鋪滿的貼圖，做成接得起來的大張')
    t.add_argument('source')
    t.add_argument('out')
    t.add_argument('--block', type=float, default=4.8, help='GPT 畫的一個方塊大約是幾個原圖像素')
    t.add_argument('--scale', type=float, default=1.0, help='再放大縮小幾倍：圖樣太大就給大於 1 的數，太小就給小於 1 的數')
    t.add_argument('--size', default='704x704', help='成品大約的寬x高（像素）。圖樣規則重複時會調成重複單位的整數倍')
    t.add_argument('--period', default='auto', help='圖樣多大重複一次：auto 自己量、none 當成不規則、或直接給 寬x高')
    t.add_argument('--patch', type=int, default=96, help='一次剪多大一塊（像素）。要比圖樣的一個單位（一顆石頭、一片瓦）大好幾倍')
    t.add_argument('--overlap', type=int, default=32, help='相鄰兩塊重疊多寬（像素）。至少一個單位寬，接縫才繞得過去')
    t.add_argument('--tol', type=float, default=0.03, help='和最佳的差多少以內都可以選，越大越不重複、接縫越明顯')
    t.add_argument('--flatten', type=float, default=0.8, help='大範圍的明暗差拉平幾成，0 是不處理')
    t.add_argument('--crop', help='先裁出原圖的這一塊：x0,y0,x1,y1')
    t.add_argument('--seed', type=int, default=3)
    common(t, 32)
    t.set_defaults(func=cmd_tile)

    f = sub.add_parser('face', help='一面一張的牆面')
    f.add_argument('source')
    f.add_argument('out')
    f.add_argument('--height-m', type=float, required=True, help='這面牆（裁切後）有多高（公尺）')
    f.add_argument('--crop', help='先裁出原圖的這一塊：x0,y0,x1,y1')
    f.add_argument('--pieces', help='只取這幾段直條、由左到右接起來（裁切後的原圖像素）：例如 0-552,994-1536')
    f.add_argument('--piece-overlap', type=int, default=40, help='相鄰兩段重疊多寬（原圖像素），接縫在這個範圍裡找')
    f.add_argument('--flip', action='store_true', help='左右翻過來')
    f.add_argument('--key', choices=('magenta', 'green'), help='牆不是長方形、外面是背景色時給：背景填成牆的顏色。--crop 要剛好框住牆')
    f.add_argument('--margin', type=int, default=60, help='背景色比其他顏色高出多少才算背景')
    f.add_argument('--glow-area', type=int, default=40, help='成片的亮處至少幾個像素才算窗')
    f.add_argument('--glow-skip', help='這幾塊不發光（裁切後的原圖像素），例如招牌上的麵包：x0,y0,x1,y1;x0,y0,x1,y1')
    common(f, 48, (0.60, 0.105))
    f.set_defaults(func=cmd_face)

    args = ap.parse_args()
    args.func(args)


if __name__ == '__main__':
    main()
