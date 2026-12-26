#!/usr/bin/env python3
"""小鎮試作場景的像素貼圖：阿爾比昂的平民城鎮（木骨灰泥民居、石板路、陶瓦）。全部由程式產生，要改就改這裡重跑。

用法：python3 tools/art/town_textures.py <輸出資料夾> [--sheet 總覽.png]
密度：每公尺 32 個像素。可以重複鋪的貼圖邊長是 32 或 64；房子的牆面一面一張，尺寸就是牆的大小。
房子的清單在 HOUSES。場景程式從圖的尺寸讀出房子的寬、高、深，所以改這裡的尺寸不用改場景程式。
畫法照主人定案的像素畫風：每種材質只用四五個顏色，深淺之間用網點過渡，暗部偏冷、亮部偏暖，邊線用深褐不用純黑。
"""
import argparse
import os

import numpy as np
from PIL import Image

PPM = 32
OUTLINE = (38, 29, 23)
BAYER = (np.array([[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]) + 0.5) / 16.0


def pal(*hexes):
    return np.array([(h >> 16 & 255, h >> 8 & 255, h & 255) for h in hexes], np.uint8)


# 由暗到亮
PLASTER = pal(0xa8977c, 0xc4b392, 0xd9c9a4, 0xe9dcb8, 0xf3e9cc)
TIMBER = pal(0x2f2219, 0x43301f, 0x574029, 0x6d5235, 0x846544)
STONE = pal(0x4a4742, 0x625e57, 0x7b766c, 0x958f83, 0xaea797)
COBBLE = pal(0x45464b, 0x5c5d63, 0x75767b, 0x8e8e92, 0xa6a6a8)
MORTAR = (48, 48, 54)
ROOF_RED = pal(0x54231c, 0x742f22, 0x92402b, 0xad5435, 0xc56d47)
ROOF_BLUE = pal(0x232a40, 0x303a57, 0x3f4c70, 0x516089, 0x6878a2)
GRASS = pal(0x27502a, 0x366a30, 0x4b8438, 0x659c43, 0x86b455)
DIRT = pal(0x5a442e, 0x71563a, 0x886a48, 0x9d7d57)
WOOD = pal(0x3b2a1c, 0x503a26, 0x674c31, 0x7e5f3f, 0x96744e)
LEAF = pal(0x16361f, 0x1f4a25, 0x2c602b, 0x417a31, 0x5d943b, 0x82ad49)
BARK = pal(0x2b2019, 0x3d2d21, 0x51392a, 0x664a36)
IRON = pal(0x1f2126, 0x30333a, 0x454952, 0x5e636e)
GLASS_LIT = pal(0xd9812b, 0xf0a53c, 0xffc75c, 0xffe08a, 0xfff3c0)
GLASS_DARK = pal(0x1a2336, 0x25324a, 0x34455f, 0x4a5f7c)
FLOWER = pal(0xc8324a, 0xe8b33a, 0xe9e2d4, 0x8a6bc4)
BLOSSOM = pal(0x6e2f4f, 0x96456a, 0xbf6488, 0xdc8fa8, 0xf2bfcb, 0xfbe3e6)
AWNING = (pal(0x7d1f26, 0xa32c30, 0xc4423c), pal(0xb9ae98, 0xd8cfba, 0xefe8d6))   # 紅條與白條，各三階


def tone(v, colors, dither=1.0):
    """把 0 到 1 的明暗換成色票裡的顏色，相鄰兩色之間用 4×4 網點過渡。"""
    h, w = v.shape
    yy, xx = np.mgrid[0:h, 0:w]
    n = len(colors)
    idx = np.floor(np.clip(v, 0, 1) * (n - 1) + 0.5 + (BAYER[yy % 4, xx % 4] - 0.5) * dither)
    return colors[np.clip(idx, 0, n - 1).astype(int)]


def vnoise(rng, h, w, cell):
    """上下左右接得起來的平滑雜訊。h 和 w 要能被 cell 整除。"""
    gh, gw = h // cell, w // cell
    g = rng.random((gh, gw))
    yy, xx = np.mgrid[0:h, 0:w]
    fy, fx = yy / cell, xx / cell
    y0, x0 = np.floor(fy).astype(int) % gh, np.floor(fx).astype(int) % gw
    y1, x1 = (y0 + 1) % gh, (x0 + 1) % gw
    ty, tx = fy % 1.0, fx % 1.0
    ty, tx = ty * ty * (3 - 2 * ty), tx * tx * (3 - 2 * tx)
    return g[y0, x0] * (1 - ty) * (1 - tx) + g[y0, x1] * (1 - ty) * tx + g[y1, x0] * ty * (1 - tx) + g[y1, x1] * ty * tx


def tiled(tex, h, w, oy=0, ox=0):
    """把可重複的貼圖鋪成 h×w。"""
    th, tw = tex.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    return tex[(yy + oy) % th, (xx + ox) % tw]


# ---------- 可以重複鋪的貼圖 ----------

def tex_plaster(rng, size=64):
    v = 0.52 + 0.30 * vnoise(rng, size, size, 16) + 0.16 * vnoise(rng, size, size, 4) + 0.06 * rng.random((size, size))
    return tone(v, PLASTER)


def tex_grass(rng, size=64):
    v = 0.18 + 0.42 * vnoise(rng, size, size, 16) + 0.30 * vnoise(rng, size, size, 4)
    for _ in range(size * size // 14):                       # 草葉：往上的短筆觸，上亮下暗
        x, y, n = rng.integers(size), rng.integers(size), rng.integers(2, 4)
        for k in range(n):
            v[(y - k) % size, x] += 0.10 + 0.07 * k
    return tone(v, GRASS, 0.8)


def tex_dirt(rng, size=32):
    v = 0.25 + 0.45 * vnoise(rng, size, size, 8) + 0.25 * rng.random((size, size))
    return tone(v, DIRT, 0.9)


def tex_cobble(rng, size=64, cell=8):
    """石板路：不規則的石塊，縫是深色的。"""
    n = size // cell
    pts = np.array([[(j + 0.5) * cell + rng.uniform(-2.6, 2.6), (i + 0.5) * cell + rng.uniform(-2.6, 2.6)]
                    for i in range(n) for j in range(n)])
    base = rng.uniform(0.30, 0.78, len(pts))
    yy, xx = np.mgrid[0:size, 0:size]
    d1 = np.full((size, size), 1e9)
    d2 = np.full((size, size), 1e9)
    who = np.zeros((size, size), int)
    off = np.zeros((size, size, 2))
    for i, (px, py) in enumerate(pts):
        dx = (xx - px + size / 2) % size - size / 2          # 繞一圈算距離，貼圖才接得起來
        dy = (yy - py + size / 2) % size - size / 2
        d = np.hypot(dx, dy * 1.15)
        closer = d < d1
        d2 = np.where(closer, d1, np.minimum(d2, d))
        who = np.where(closer, i, who)
        off = np.where(closer[..., None], np.stack([dx, dy], -1), off)
        d1 = np.where(closer, d, d1)
    v = base[who] - (off[..., 0] + off[..., 1]) * 0.035 + 0.10 * rng.random((size, size))   # 左上亮、右下暗
    img = tone(v, COBBLE, 0.7)
    img[(d2 - d1) < 1.15] = MORTAR
    return img


def tex_blocks(rng, colors, size=32, bh=8, bw=16):
    """砌石：一排一排的方石，隔排錯開半塊。"""
    v = np.zeros((size, size))
    edge = np.zeros((size, size), bool)
    for y in range(size):
        r = y // bh
        for x in range(size):
            lx = (x + (bw // 2 if r % 2 else 0)) % size
            b = lx // bw
            ly, lxx = y % bh, lx % bw
            seed = (r * 7919 + b * 104729) % 9973
            k = np.random.default_rng(seed + 11).uniform(0.38, 0.72)
            if ly == 0 or lxx == 0:
                edge[y, x] = True
            v[y, x] = k + (0.16 if ly == 1 or lxx == 1 else 0) - (0.14 if ly == bh - 1 or lxx == bw - 1 else 0)
    v += 0.12 * rng.random((size, size))
    img = tone(v, colors, 0.7)
    img[edge] = MORTAR
    return img


def tex_roof(rng, colors, size=32, th=8, tw=8):
    """陶瓦：一排一排的瓦片，隔排錯開半片，下緣是圓的。"""
    v = np.zeros((size, size))
    for y in range(size):
        r = y // th
        for x in range(size):
            lx = (x + (tw // 2 if r % 2 else 0)) % size
            t = lx // tw
            ly, lxx = y % th, lx % tw
            k = np.random.default_rng(r * 131 + t * 977 + 5).uniform(0.40, 0.70)
            if ly == 0:
                k += 0.22                                    # 瓦片上緣受光
            elif ly == 1:
                k += 0.10
            if ly == th - 1 or (ly == th - 2 and lxx in (0, tw - 1)):
                k -= 0.42                                    # 下緣的影子，兩角往上收成圓弧
            elif lxx == 0:
                k -= 0.20                                    # 瓦片之間的縫
            v[y, x] = k
    v += 0.10 * rng.random((size, size))
    return tone(v, colors, 0.6)


def tex_planks(rng, colors, size=32, pw=8):
    """直向的木板。"""
    v = np.zeros((size, size))
    for x in range(size):
        p = x // pw
        k = np.random.default_rng(p * 37 + 3).uniform(0.42, 0.66)
        streak = np.random.default_rng(x * 13 + 1).uniform(-0.10, 0.10)
        v[:, x] = k + streak
        if x % pw == 0:
            v[:, x] -= 0.45
        elif x % pw == 1:
            v[:, x] += 0.10
    v += 0.08 * rng.random((size, size))
    return tone(v, colors, 0.6)


def tex_leaf(rng, size=32):
    """樹冠：一簇一簇的葉子，簇心亮、簇與簇之間暗。"""
    pts = rng.uniform(0, size, (size * size // 22, 2))
    yy, xx = np.mgrid[0:size, 0:size]
    d1 = np.full((size, size), 1e9)
    for px, py in pts:
        dx = (xx - px + size / 2) % size - size / 2
        dy = (yy - py + size / 2) % size - size / 2
        d1 = np.minimum(d1, np.hypot(dx + dy * 0.4, dy))    # 往左上偏，像被光照到的那一面
    v = 0.92 - d1 * 0.21 + 0.10 * rng.random((size, size))
    return tone(v, LEAF, 0.8)


def tex_bark(rng, size=32):
    v = np.zeros((size, size))
    for x in range(size):
        v[:, x] = 0.25 + 0.5 * np.random.default_rng(x * 7 + 2).random()
    v = (v + np.roll(v, 1, 1)) / 2 + 0.15 * rng.random((size, size))
    return tone(v, BARK, 0.7)


# ---------- 房子的牆面 ----------

class Wall:
    """一面牆。先鋪灰泥，再疊石基、木骨、門窗，最後描邊。"""

    def __init__(self, rng, tiles, w, h, base=16):
        self.rng, self.t = rng, tiles
        self.w, self.h, self.base = w, h, base
        ox, oy = rng.integers(64), rng.integers(64)
        self.img = tiled(tiles['plaster'], h, w, oy, ox).copy()
        self.emi = np.zeros((h, w, 3), np.uint8)             # 會發光的地方（亮著的窗）
        self.alpha = np.full((h, w), 255, np.uint8)
        self.timber = np.zeros((h, w), bool)                 # 哪裡是木頭，最後描邊用
        self.solid = np.zeros((h, w), bool)                  # 門窗、石基佔掉的地方，木骨不要蓋上去
        if base:
            self.img[h - base:] = tiled(tiles['stone'], base, w, 0, rng.integers(32))
            self.img[h - base] = MORTAR
            self.solid[h - base:] = True

    def _wood(self, mask, along_x):
        """把 mask 的範圍畫成木頭，木紋順著樑的方向。"""
        h, w = self.h, self.w
        yy, xx = np.mgrid[0:h, 0:w]
        line = yy if along_x else xx
        grain = np.array([np.random.default_rng(int(i) * 31 + 7).uniform(-0.16, 0.16) for i in range(max(h, w))])
        v = 0.52 + grain[line] + 0.10 * self.rng.random((h, w))
        m = mask & ~self.solid
        self.img[m] = tone(v, TIMBER, 0.5)[m]
        self.timber |= m

    def beam_h(self, y, x0=0, x1=None, t=5):
        m = np.zeros((self.h, self.w), bool)
        m[y:y + t, x0:self.w if x1 is None else x1] = True
        self._wood(m, True)

    def beam_v(self, x, y0=0, y1=None, t=5):
        m = np.zeros((self.h, self.w), bool)
        m[y0:(self.h - self.base) if y1 is None else y1, x:x + t] = True
        self._wood(m, False)

    def brace(self, x0, y0, x1, y1, t=4.0):
        """斜撐：從 (x0, y0) 到 (x1, y1) 的斜木。"""
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        px, py = xx + 0.5 - x0, yy + 0.5 - y0
        dx, dy = x1 - x0, y1 - y0
        k = np.clip((px * dx + py * dy) / (dx * dx + dy * dy), 0, 1)
        d = np.hypot(px - k * dx, py - k * dy)
        self._wood(d < t / 2, abs(dx) > abs(dy))

    def window(self, x, y, w, h, lit=True, box=False, cols=2, rows=2):
        """窗：木框、玻璃、窗櫺。lit 是屋裡點著燈。box 是窗台下的花箱。"""
        img = self.img
        img[y - 3:y + h + 3, x - 3:x + w + 3] = tone(np.full((h + 6, w + 6), 0.45) + 0.1 * self.rng.random((h + 6, w + 6)), TIMBER, 0.4)
        img[y - 3, x - 3:x + w + 3] = TIMBER[4]                                       # 框的上緣受光
        yy = np.linspace(1.0, 0.25, h)[:, None] * np.ones((1, w))
        if lit:
            g = yy * 0.8 + 0.2 + 0.08 * self.rng.random((h, w))
            g[:, : w // 3] -= 0.12                                                    # 屋裡的燈偏一邊，窗才不會是一塊平的黃
            pane = tone(g, GLASS_LIT, 0.8)
            self.emi[y:y + h, x:x + w] = pane
        else:
            g = 0.25 + 0.15 * self.rng.random((h, w))
            for k in range(h):                                                        # 一道斜的反光
                c = int(w * 0.25 + (h - k) * 0.5)
                g[k, max(c - 1, 0):c + 2] += 0.55
            pane = tone(g, GLASS_DARK, 0.6)
        img[y:y + h, x:x + w] = pane
        for c in range(1, cols):                                                      # 窗櫺
            cx = x + round(c * w / cols)
            img[y:y + h, cx] = TIMBER[1]
            self.emi[y:y + h, cx] = 0
        for r in range(1, rows):
            ry = y + round(r * h / rows)
            img[ry, x:x + w] = TIMBER[1]
            self.emi[ry, x:x + w] = 0
        img[y + h + 3:y + h + 5, x - 4:x + w + 4] = tone(np.full((2, w + 8), 0.62), TIMBER, 0)   # 窗台
        img[y + h + 5, x - 4:x + w + 4] = OUTLINE
        self.solid[y - 3:y + h + 6, x - 4:x + w + 4] = True
        if box:
            by = y + h + 5
            img[by:by + 5, x - 3:x + w + 3] = tone(np.full((5, w + 6), 0.5) + 0.1 * self.rng.random((5, w + 6)), WOOD, 0.4)
            img[by + 5, x - 3:x + w + 3] = OUTLINE
            for fx in range(x - 3, x + w + 3):                                        # 花箱上冒出來的葉子與花
                top = by - self.rng.integers(1, 4)
                img[top:by, fx] = LEAF[self.rng.integers(2, 5)]
                if self.rng.random() < 0.35:
                    img[top, fx] = FLOWER[self.rng.integers(len(FLOWER))]
            self.solid[by - 4:by + 6, x - 3:x + w + 3] = True

    def door(self, x, w, h):
        """門：直木板、鐵條、門把，一直開到地面。"""
        y = self.h - h
        img = self.img
        img[y - 4:self.h, x - 4:x + w + 4] = tone(np.full((h + 4, w + 8), 0.40) + 0.1 * self.rng.random((h + 4, w + 8)), TIMBER, 0.4)
        img[y - 4, x - 4:x + w + 4] = TIMBER[4]
        img[y:self.h, x:x + w] = tiled(self.t['door'], h, w, 0, 1)
        img[y, x:x + w] = OUTLINE                                                     # 門楣在門板上的影子
        for by in (y + 7, self.h - 9):                                                # 兩道鐵條
            img[by:by + 2, x:x + w] = tone(np.full((2, w), 0.5), IRON, 0)
            img[by + 2, x:x + w] = OUTLINE
        img[y + h // 2:y + h // 2 + 3, x + w - 6:x + w - 4] = (201, 162, 77)          # 門把
        self.solid[y - 4:self.h, x - 4:x + w + 4] = True

    def gable(self):
        """把矩形切成山牆的三角形，三角形以外變透明。"""
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        half = self.w / 2
        inside = np.abs(xx + 0.5 - half) <= (yy + 1) * half / self.h
        self.alpha[~inside] = 0
        edge = inside & ~np.roll(inside, 1, 0)                                        # 沿著斜邊的木條
        for k in range(4):
            self._wood(np.roll(edge, k, 0) & inside, True)

    def finish(self, eave=6):
        """描邊與屋簷下的陰影。"""
        t = self.timber
        near = np.zeros_like(t)
        near[1:] |= t[:-1]
        near[:-1] |= t[1:]
        near[:, 1:] |= t[:, :-1]
        near[:, :-1] |= t[:, 1:]
        line = near & ~t & ~self.solid
        self.img[line] = (self.img[line] * 0.45 + np.array(OUTLINE) * 0.55).astype(np.uint8)
        if eave:
            yy, xx = np.mgrid[0:self.h, 0:self.w]
            dark = (yy < eave) & ((BAYER[yy % 4, xx % 4] < (eave - yy) / eave) | (yy < 2))
            self.img[dark] = (self.img[dark] * np.array([0.62, 0.60, 0.70])).astype(np.uint8)   # 暗部偏冷
        rgba = np.dstack([self.img, self.alpha])
        return rgba, self.emi


# 房子的清單。尺寸是公尺：w 寬（沿街）、h 牆高、d 深、rh 屋頂的高。
# 門窗的座標是像素，原點在牆面左上角。
HOUSES = {
    'a': dict(w=7, h=3.5, d=5, rh=3.0, roof='red'),
    'b': dict(w=5, h=5.5, d=5, rh=3.0, roof='blue'),
    'c': dict(w=8, h=3.5, d=6, rh=3.5, roof='red'),
}


def house_front(rng, tiles, key, spec):
    W, H = int(spec['w'] * PPM), int(spec['h'] * PPM)
    wall = Wall(rng, tiles, W, H)
    floor = H - 16
    if key == 'a':                                           # 平房：門在左，兩扇窗
        wall.door(30, 34, 68)
        wall.window(104, 34, 30, 34, lit=True, box=True)
        wall.window(168, 34, 30, 34, lit=False)
        posts = [0, 80, 148, W - 5]
        wall.brace(152, floor - 6, 166, 70)
        wall.brace(84, 10, 100, 30)
    elif key == 'b':                                         # 兩層樓：樓上兩扇窗，樓下門與一扇窗
        wall.door(20, 34, 68)
        wall.window(98, 108, 30, 34, lit=True)
        wall.window(24, 22, 28, 32, lit=True, box=True)
        wall.window(102, 22, 28, 32, lit=False, box=True)
        posts = [0, 76, W - 5]
        wall.beam_h(80, t=6)                                 # 樓板的橫樑
        wall.brace(8, 78, 30, 60, t=3.5)
        wall.brace(W - 8, 78, W - 30, 60, t=3.5)
    else:                                                    # 長屋：門在中間，三扇窗
        wall.door(110, 36, 70)
        wall.window(26, 34, 30, 34, lit=False, box=True)
        wall.window(180, 34, 30, 34, lit=True)
        posts = [0, 78, 166, 226, W - 5]
        wall.brace(6, floor - 6, 22, 74)
        wall.brace(W - 6, floor - 6, W - 22, 74)
        wall.brace(230, 10, 246, 30)
    wall.beam_h(0, t=6)
    wall.beam_h(floor - 5)
    for x in posts:
        wall.beam_v(x)
    return wall.finish()


def house_side(rng, tiles, key, spec):
    W, H = int(spec['d'] * PPM), int(spec['h'] * PPM)
    wall = Wall(rng, tiles, W, H)
    floor = H - 16
    if key == 'b':
        wall.window(W // 2 - 14, 24, 28, 32, lit=True)
        wall.beam_h(80, t=6)
    else:
        wall.window(W // 2 - 14, 36, 28, 32, lit=(key == 'c'))
    wall.beam_h(0, t=6)
    wall.beam_h(floor - 5)
    for x in (0, W // 2 - 26, W // 2 + 21, W - 5):
        wall.beam_v(x)
    wall.brace(6, floor - 6, W // 2 - 26, floor - 40)
    wall.brace(W - 6, floor - 6, W // 2 + 26, floor - 40)
    return wall.finish()


def house_gable(rng, tiles, key, spec):
    W, H = int(spec['d'] * PPM), int(spec['rh'] * PPM)
    wall = Wall(rng, tiles, W, H, base=0)
    wall.beam_h(H - 6, t=6)
    wall.beam_v(W // 2 - 2, 8, H)
    wall.brace(W // 2, H * 0.45, W * 0.22, H - 6, t=3.5)
    wall.brace(W // 2, H * 0.45, W * 0.78, H - 6, t=3.5)
    wall.gable()
    return wall.finish(eave=0)


# ---------- 小東西 ----------

def tex_barrel(rng):
    """木桶展開的一圈：寬 64（繞一圈）、高 32。直木條加兩道鐵箍。"""
    img = tiled(tex_planks(rng, WOOD, 32, 8), 32, 64)
    bulge = np.linspace(-1, 1, 32)[:, None] ** 2
    img = (img * (1.0 - 0.18 * bulge)[..., None]).astype(np.uint8)       # 上下兩端收進去，暗一點
    for y in (6, 24):
        img[y:y + 2] = tone(np.full((2, 64), 0.6), IRON, 0)
        img[y + 2] = OUTLINE
    return img


def tex_crate(rng):
    """木箱的一面：邊框加一道斜撐。"""
    img = tiled(tex_planks(rng, WOOD, 32, 8), 32, 32)
    frame = tone(np.full((32, 32), 0.72) + 0.08 * rng.random((32, 32)), WOOD, 0.4)
    m = np.zeros((32, 32), bool)
    m[:4] = m[-4:] = True
    m[:, :4] = m[:, -4:] = True
    yy, xx = np.mgrid[0:32, 0:32]
    m |= np.abs(xx - yy) < 3
    img[m] = frame[m]
    edge = m & ~np.roll(m, 1, 0) | m & ~np.roll(m, 1, 1)
    img[edge & (yy > 0) & (xx > 0)] = WOOD[0]
    img[0] = img[-1] = img[:, 0] = img[:, -1] = OUTLINE
    return img


def tex_clock(rng, tiles, size=64):
    """鐘面：石牆上的白色圓盤，十二個刻度，兩根指針。"""
    img = tiled(tiles['stone'], size, size).copy()
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = size / 2 - 0.5
    d = np.hypot(xx - cx, yy - cy)
    face = d < size * 0.42
    img[d < size * 0.46] = (201, 162, 77)                                # 金色的外圈
    img[face] = tone(0.75 + 0.15 * (-(xx - cx) - (yy - cy)) / size, PLASTER, 0.6)[face]
    for k in range(12):
        a = k * np.pi / 6
        for r in np.arange(size * 0.33, size * 0.40, 0.5):
            img[int(round(cy - np.cos(a) * r)), int(round(cx + np.sin(a) * r))] = OUTLINE
    for a, r1 in ((np.radians(305), size * 0.22), (np.radians(60), size * 0.32)):   # 時針與分針
        for r in np.arange(0, r1, 0.5):
            img[int(round(cy - np.cos(a) * r)), int(round(cx + np.sin(a) * r))] = OUTLINE
    ring = (d >= size * 0.46) & (d < size * 0.48)
    img[ring] = OUTLINE
    return img


def tex_bridge(rng, tiles, w=160, h=64):
    """石拱橋朝外的一面：砌石，中間開一個拱洞（透明），拱圈用淺色的石頭。"""
    img = tiled(tiles['stone'], h, w).copy()
    alpha = np.full((h, w), 255, np.uint8)
    yy, xx = np.mgrid[0:h, 0:w]
    cx, cy, r = w / 2 - 0.5, h + 26, 76.0                               # 圓心在底邊下方，拱才扁
    d = np.hypot(xx - cx, yy - cy)
    alpha[d < r] = 0
    ring = (d >= r) & (d < r + 6)
    img[ring] = tone(0.70 + 0.2 * rng.random((h, w)), STONE, 0.5)[ring]
    img[(d >= r + 6) & (d < r + 7)] = MORTAR
    ang = np.arctan2(yy - cy, xx - cx)
    img[ring & (np.floor(ang * 26) % 2 == 0) & (np.floor(ang * 26 + 0.12) % 2 == 1)] = MORTAR   # 拱石之間的縫
    img[:3] = tone(np.full((3, w), 0.8), STONE, 0)                      # 橋面的收邊石
    img[3] = MORTAR
    return np.dstack([img, alpha])


# ---------- 立起來的植物（當成像素角色那樣立在地上） ----------

def _blob(rng, w, h, n, colors, flowers=0.0, flat_bottom=True):
    """一團葉子：幾個圓疊成的輪廓，裡面一簇一簇，左上亮右下暗，外圍描一圈深色。"""
    yy, xx = np.mgrid[0:h, 0:w]
    inside = np.zeros((h, w), bool)
    for _ in range(n):
        r = rng.uniform(0.22, 0.34) * min(w, h * 1.3)
        cx = rng.uniform(r + 1, w - r - 1)
        cy = rng.uniform(r + 1, h - (1 if flat_bottom else r) - 1)
        inside |= np.hypot((xx - cx), (yy - cy) * 1.15) < r
    if flat_bottom:
        inside[h - 1] = False
    pts = rng.uniform(0, max(w, h), (w * h // 20 + 4, 2))
    d1 = np.full((h, w), 1e9)
    for px, py in pts:
        d1 = np.minimum(d1, np.hypot(xx - px + (yy - py) * 0.4, yy - py))
    v = 0.95 - d1 * 0.20 + 0.28 * (1 - (xx / w + yy / h)) + 0.08 * rng.random((h, w))
    img = np.zeros((h, w, 4), np.uint8)
    img[..., :3] = tone(v, colors, 0.8)
    if flowers:
        dots = inside & (rng.random((h, w)) < flowers)
        img[dots, :3] = FLOWER[rng.integers(len(FLOWER), size=int(dots.sum()))]
    img[..., 3] = np.where(inside, 255, 0)
    grow = np.zeros_like(inside)
    grow[1:] |= inside[:-1]
    grow[:-1] |= inside[1:]
    grow[:, 1:] |= inside[:, :-1]
    grow[:, :-1] |= inside[:, 1:]
    ring = grow & ~inside
    img[ring] = (*[int(c) for c in colors[0] * 0.6], 255)
    return img


def spr_tuft(rng, w=14, h=11, flower=False):
    """一叢草：幾根往外張的草葉。flower 是頂端開花。"""
    img = np.zeros((h, w, 4), np.uint8)
    for _ in range(rng.integers(5, 8)):
        x, lean, n = rng.uniform(3, w - 3), rng.uniform(-0.55, 0.55), rng.integers(4, h - 1)
        col = GRASS[rng.integers(2, 5)]
        for k in range(n):
            px, py = int(round(x + lean * k)), h - 2 - k
            if 1 <= px < w - 1 and py >= 1:
                img[py, px] = (*col, 255)
        if flower and py >= 1 and 1 <= px < w - 1:
            img[py, px] = (*FLOWER[rng.integers(len(FLOWER))], 255)
    solid = img[..., 3] > 0
    grow = np.zeros_like(solid)
    grow[1:] |= solid[:-1]
    grow[:-1] |= solid[1:]
    grow[:, 1:] |= solid[:, :-1]
    grow[:, :-1] |= solid[:, 1:]
    img[grow & ~solid] = (*[int(c) for c in GRASS[0] * 0.6], 255)
    img[h - 1] = 0                                           # 最底下一列留給自己的輪廓，不要再往下長
    img[h - 1, solid[h - 2]] = (*[int(c) for c in GRASS[0] * 0.6], 255)
    return img


def tex_awning(rng, w=96, h=48, stripe=12):
    """攤子的遮陽布：紅白直條，下緣是波浪邊（透明）。"""
    img = np.zeros((h, w, 4), np.uint8)
    yy, xx = np.mgrid[0:h, 0:w]
    v = 0.75 - 0.5 * yy / h + 0.08 * rng.random((h, w))     # 上亮下暗
    for i, colors in enumerate(AWNING):
        m = (xx // stripe) % 2 == i
        img[m, :3] = tone(v, colors, 0.7)[m]
    img[..., 3] = 255
    cut = (yy >= h - 4) & (np.abs((xx % stripe) - stripe / 2 + 0.5) > (h - yy) + 1.5)   # 每一條的下緣削成圓弧
    img[cut] = 0
    edge = (img[..., 3] > 0) & (np.roll(img[..., 3], -1, 0) == 0)
    img[edge, :3] = OUTLINE
    img[h - 1, img[h - 1, :, 3] > 0, :3] = OUTLINE
    return img


def save(path, arr):
    Image.fromarray(arr).save(path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out_dir')
    ap.add_argument('--sheet')
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)
    rng = np.random.default_rng(20261226)
    tiles = {
        'plaster': tex_plaster(rng),
        'grass': tex_grass(rng),
        'dirt': tex_dirt(rng),
        'cobble': tex_cobble(rng),
        'stone': tex_blocks(rng, STONE),
        'roof_red': tex_roof(rng, ROOF_RED),
        'roof_blue': tex_roof(rng, ROOF_BLUE),
        'planks': tex_planks(rng, WOOD),
        'door': tex_planks(rng, TIMBER[1:], 32, 7),
        'leaf': tex_leaf(rng),
        'bark': tex_bark(rng),
    }
    out = dict(tiles)
    del out['door']
    out['barrel'] = tex_barrel(rng)
    out['crate'] = tex_crate(rng)
    out['clock'] = tex_clock(rng, tiles)
    out['bridge'] = tex_bridge(rng, tiles)
    out['awning'] = tex_awning(rng)
    for i in range(3):
        out['bush_%d' % i] = _blob(rng, 30 + 4 * i, 22 + 2 * i, 5, LEAF, flowers=(0.0, 0.05, 0.0)[i])
        out['tuft_%d' % i] = spr_tuft(rng, flower=(i == 2))
    out['canopy_0'] = _blob(rng, 92, 72, 9, LEAF, flat_bottom=False)
    out['canopy_1'] = _blob(rng, 76, 60, 8, LEAF, flat_bottom=False)
    out['canopy_2'] = _blob(rng, 84, 66, 9, BLOSSOM, flat_bottom=False)
    for key, spec in HOUSES.items():
        for part, fn in (('front', house_front), ('side', house_side), ('gable', house_gable)):
            rgba, emi = fn(rng, tiles, key, spec)
            out['house_%s_%s' % (key, part)] = rgba
            if emi.any():
                out['house_%s_%s_e' % (key, part)] = emi
    for name, arr in out.items():
        save(os.path.join(a.out_dir, name + '.png'), arr)
    print('產生', len(out), '張，放在', a.out_dir)
    if a.sheet:                                              # 總覽：全部排在一張，放大兩倍，給人看的
        names = sorted(out)
        W = 1280
        x = y = rowh = 0
        boxes = []
        for n in names:
            h, w = out[n].shape[:2]
            if x + w * 2 > W:
                x, y, rowh = 0, y + rowh + 8, 0
            boxes.append((n, x, y))
            x += w * 2 + 8
            rowh = max(rowh, h * 2)
        sheet = Image.new('RGB', (W, y + rowh), (60, 90, 60))
        for n, bx, by in boxes:
            im = Image.fromarray(out[n]).convert('RGBA')
            im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)
            sheet.paste(im, (bx, by), im)
        sheet.save(a.sheet)


if __name__ == '__main__':
    main()
