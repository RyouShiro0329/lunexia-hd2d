#!/usr/bin/env python3
"""程式直接畫的了白（樣本）：一個零件一塊像素圖，疊起來之後加外輪廓。目前只有正面站姿。

用法：python3 tools/art/draw_ryohaku.py <輸出資料夾> [--preview 預覽.png]
輸出：ryohaku_draw_front.png（48×64，每公尺 32 個像素時身高約 1.8 公尺）
造型照動作版：銀白髮、赤紅眼、紅圍巾、深藍羽織、左肩甲、右臂繃帶、左腰的打刀。顏色也取自動作版的色票。
光從畫面左上來。畫面右邊是角色的左手邊。
"""
import argparse
import os

import numpy as np
from PIL import Image

SIZE = (48, 64)
OUTLINE = (38, 29, 23)        # 外輪廓：深褐，不用純黑（照 Abendrot 的規格）

# 一個字元一種顏色。'.' 是透明
PAL = {
    # 頭髮：銀白，由暗到亮
    '1': 0x434b66, '2': 0x626c88, '3': 0x848ea6, '4': 0xa3acbf, '5': 0xbcc3d1, '6': 0xd0d6e0, '7': 0xeef1f5,
    # 皮膚
    's': 0xf0c9a8, 't': 0xdba888, 'u': 0xb57f68,
    # 眼睛：暗紅、紅、亮紅、眼白、睫毛
    'e': 0x5a0f1a, 'E': 0xc22531, 'r': 0xef6a5a, 'w': 0xe9e6ea, 'l': 0x2a1f2c,
    # 羽織：深藍
    'a': 0x161b33, 'b': 0x202a4c, 'c': 0x2c3a65, 'd': 0x3d4f80,
    # 圍巾與腰帶：緋紅
    'A': 0x4a1220, 'B': 0x74192b, 'C': 0x9c2536, 'D': 0xbf3a45,
    # 白內襯與繃帶
    'x': 0x8f95a6, 'y': 0xb9bdc8, 'z': 0xd9dbe0,
    # 褲
    'h': 0x17161f, 'i': 0x21212e, 'j': 0x2d2e3e, 'k': 0x3b3d50,
    # 鋼：肩甲、手甲、護脛
    'm': 0x39414f, 'n': 0x566073, 'o': 0x78849a, 'p': 0xa4afc0,
    # 皮革：靴、手套
    'F': 0x2e2320, 'G': 0x453229, 'H': 0x5d4434, 'I': 0x745743,
    # 金
    'J': 0x6b4a24, 'K': 0xa07634, 'L': 0xcfa651,
    # 羽織的鑲邊
    'T': 0x9aa3b8, 'U': 0x6f7a94,
    # 刀：鞘的漆、鞘口的紅、柄卷的白與紅
    'P': 0x31152a, 'Q': 0x46213a, 'R': 0xcf3a4c, 'S': 0xb3283d, 'W': 0xd8d2c4, 'V': 0x7c2230,
}

# 每個零件：(左上角 x, 左上角 y, 一列一列的像素)。由後往前畫
SCARF_TAIL = (10, 23, [
    ".....BC",
    "....BCD",
    "...BCDC",
    "..BCDCB",
    "..CDCB.",
    ".BDCB..",
    ".CDCA..",
    "BCDB...",
    "BDCB...",
    "CDCA...",
    "BCB....",
    ".BA....",
    ".A.....",
])

LEGS = (18, 40, [
    ".ijjjiijjih.",
    ".ijjjiijjih.",
    ".ijjjiijjih.",
    ".ijjjhijjih.",
    ".ijjjhijjih.",
    ".ijjihhijih.",
    ".ijjihhijih.",
    ".ijjihhijih.",
    ".ijji..ijih.",
    ".hiji..hiih.",
    ".mnpn..mnon.",
    ".nopn..nopm.",
    ".nopn..nopm.",
    ".BCDC..BCCB.",
    ".nopn..nopm.",
    ".nopn..nonm.",
    ".mnon..mnnm.",
    ".GHHG..GHGF.",
    ".GHIG..GHHF.",
    ".GHHG..GHGF.",
    "GHIHG..GHHGF",
    "GHHHG..GHHGF",
    "FFFFF..FFFFF",
])

TORSO = (19, 24, [
    "cdTzzzyTcb",
    "cdTzzzyTcb",
    "cdTzzzyTcb",
    "cddTzyTccb",
    "cddTzyTccb",
    "bcdTzyTcba",
    "bcddTTccba",
    "bcddTUccba",
    "bcddcUccba",
    "bccddcccba",
    "bccddcccba",
    "bccdccccba",
])

SKIRT = (17, 39, [
    "bcddccbbcdccba",
    "bcddccbacdccba",
    "bcdcccbacdccba",
    "bcdccbiibdccba",
    "bcdccbihbdccba",
    "bcdccbihacdcba",
    "cddccaihhbccba",
    "TTTTTaihhaUUUU",
    "aaaaa.ihh.aaaa",
])

SASH = (18, 35, [
    "BCDDCCDCCCBA",
    "CDDCCDDCCCBA",
    "BCDCCDDCCBBA",
    "ABCCBCCCBBAA",
])

SASH_END = (25, 39, [
    "DC",
    "DC",
    "CB",
    "DC",
    "CB",
    "CB",
    "TU",
])

ARM_RIGHT = (15, 24, [          # 角色的右臂（畫面左）：羽織的袖子、繃帶、手
    ".bcd",
    "bcdb",
    "bcdb",
    "bcdb",
    "bcdb",
    "bcdb",
    "bccb",
    "acca",
    "UTTU",
    "xzzy",
    "yzyx",
    "xzzy",
    "yzyx",
    "xzzy",
    "yzyx",
    "xyyx",
    "tsst",
    "tsst",
    "tsst",
    ".tu.",
])

ARM_LEFT = (29, 23, [           # 角色的左臂（畫面右）：三層肩甲、手甲、皮手套
    ".mopn.",
    "mopppn",
    "nCoopm",
    "mnnnnm",
    ".opppn",
    ".Coopm",
    ".mnnnm",
    ".oppn.",
    ".Copm.",
    ".mnnm.",
    ".nopn.",
    ".nopm.",
    ".BCCB.",
    ".nopm.",
    ".nopm.",
    ".BCCB.",
    ".nonm.",
    ".GHHG.",
    ".GHIG.",
    ".GHHF.",
    "..GF..",
])

HEAD = (14, 3, [
    "..........6.........",
    ".......66676..5.....",
    ".....6677766655.....",
    "...566777766655544..",
    "..56677776665555443.",
    ".566777666665555443.",
    ".566776566665455443.",
    "45667656556545544332",
    ".456654s56ss5455433.",
    ".45565ttt5tttt54332.",
    ".4565slllsslllt5432.",
    "..465swEesseEwt543..",
    "..465ssrEssErst5432.",
    ".4565sssssssstt543..",
    "..455ssssuussst443..",
    "..4..5tsssssst4..3..",
    "......tsssssst......",
    ".......uttttu.......",
])

SCARF = (16, 20, [
    "..CD........DC..",
    ".CDDCBCCCCBCDDC.",
    "CDDCCBCDDCBCCDCB",
    "BCDCBCCDDCCBCCBA",
    ".BCCBBCCCCBBCBA.",
    "..ABBCBCCBCBBA..",
    "....AABBBBAA....",
])

HILT = (29, 33, [               # 刀柄從左腰往前上方伸出，蓋在手臂前面
    "....WV",
    "...WVW",
    "..VWV.",
    ".WVW..",
    "LKV...",
    "KL....",
])


def saya():
    """刀鞘：從左腰往右下斜出去，三個像素寬。上段是紅色的鞘口，尾端包金。"""
    rows = []
    starts = [29, 30, 30, 31, 31, 31, 32, 32, 33, 33, 33, 34, 34, 35, 35, 35, 36, 36]
    for i, x in enumerate(starts):
        tone = "RSS" if i < 4 else ("LKJ" if i >= len(starts) - 3 else "QPP")
        rows.append((x, 38 + i, tone))
    return rows


def paint(img, part):
    x0, y0, rows = part
    for dy, row in enumerate(rows):
        for dx, ch in enumerate(row):
            if ch != '.':
                v = PAL[ch]
                img[y0 + dy, x0 + dx] = (v >> 16 & 255, v >> 8 & 255, v & 255, 255)


def outline(img):
    """在圖的外圍加一像素的輪廓。只用全透明和全不透明的像素。"""
    solid = img[..., 3] > 0
    grow = np.zeros_like(solid)
    grow[1:, :] |= solid[:-1, :]
    grow[:-1, :] |= solid[1:, :]
    grow[:, 1:] |= solid[:, :-1]
    grow[:, :-1] |= solid[:, 1:]
    out = img.copy()
    out[grow & ~solid] = (*OUTLINE, 255)
    return out


def front():
    w, h = SIZE
    img = np.zeros((h, w, 4), np.uint8)
    paint(img, SCARF_TAIL)
    for x, y, tone in saya():
        paint(img, (x, y, [tone]))
    for part in (LEGS, TORSO, SKIRT, SASH, SASH_END, ARM_RIGHT, ARM_LEFT, HEAD, SCARF, HILT):
        assert len({len(r) for r in part[2]}) == 1, '同一個零件的每一列要一樣長'
        paint(img, part)
    img = outline(img)
    rows = np.where(img[..., 3].any(1))[0]
    assert rows.max() == h - 1, '腳下的輪廓要在最底下一列，不然角色會浮在空中'
    return img


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('out_dir')
    ap.add_argument('--preview')
    a = ap.parse_args()
    os.makedirs(a.out_dir, exist_ok=True)
    img = front()
    Image.fromarray(img).save(os.path.join(a.out_dir, 'ryohaku_draw_front.png'))
    rows = np.where(img[..., 3].any(1))[0]
    cols = np.where(img[..., 3].any(0))[0]
    print('front 佔', cols.max() - cols.min() + 1, '×', rows.max() - rows.min() + 1, '像素')
    if a.preview:                                            # 放大八倍，給人看的
        bg = np.empty_like(img[..., :3])
        bg[:] = (86, 128, 70)
        flat = np.where(img[..., 3:4] > 0, img[..., :3], bg)
        Image.fromarray(flat).resize((flat.shape[1] * 8, flat.shape[0] * 8), Image.NEAREST).save(a.preview)


if __name__ == '__main__':
    main()
