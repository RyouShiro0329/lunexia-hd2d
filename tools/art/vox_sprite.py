#!/usr/bin/env python3
"""把動作版（RyouShiro0329/lunexia）的體素角色轉成 HD-2D 用的像素精靈圖：一格體素對一個像素，四個方向。

樣本階段的做法：直接讀動作版的建模腳本（tools/art/chars.py、weapons.py），不把它們複製過來。
主人選定做法之後，再決定兩個倉庫怎麼共用模型。

用法：python3 tools/art/vox_sprite.py <動作版的 tools/art 資料夾> <輸出資料夾> [--tilt 0.5] [--preview 預覽.png]
輸出：ryohaku_vox_front.png、ryohaku_vox_back.png、ryohaku_vox_left.png、ryohaku_vox_right.png
      （角色面向鏡頭、背對鏡頭、面向畫面左、面向畫面右）
--tilt 是俯視的程度：每往後一格，畫面上往上移幾個像素。0 是正前方平視。
要用到 numpy、scipy（動作版的腳本要用）、Pillow。
"""
import argparse
import contextlib
import io
import os
import runpy
import sys
import tempfile

import numpy as np
from PIL import Image

OUTLINE = (38, 29, 23)        # 外輪廓：深褐，不用純黑（照 Abendrot 的規格）
CELL = (64, 56)               # 每張圖的寬與高。腳底中線在底邊中央；寬度要放得下側面往後伸的刀鞘，高度要放得下俯視時的刀鞘
FACINGS = {'front': 0, 'right': 90, 'back': 180, 'left': 270}   # 角色繞垂直軸轉幾度
# 刀掛在左腰：握把的位置（相對腰的關節，單位是格）、刃尖方向、刀背方向。數值來自動作版 src/actors/player.gd 的 HOLSTER
DAO_GRIP = (5.9, 2.4, 3.4)
DAO_TIP = (0.16, -0.34, -0.93)
DAO_BACK = (0.0, -0.94, 0.34)
WEAPON_UNIT = 0.036           # 武器一格是幾公尺（人物是 0.04）


def load_parts(art_dir):
    """執行動作版的建模腳本，攔下每個零件的體素（原本會轉成網格）。"""
    sys.path.insert(0, art_dir)
    import voxlib
    got = {}
    voxlib.mesh = lambda name, v, u, piv=(0, 0, 0), off=(0, 0, 0), **k: got.__setitem__(name, dict(v.d))
    cwd = os.getcwd()
    os.chdir(tempfile.mkdtemp())            # weapons.py 會在目前的資料夾寫 weapons.json，讓它寫到暫存區
    try:
        with contextlib.redirect_stdout(io.StringIO()):     # 那兩支腳本會印自己的統計，這裡用不到
            chars = runpy.run_path(os.path.join(art_dir, 'chars.py'), run_name='vox_sprite')
            chars['ryohaku']()
            chars['saya']()
            runpy.run_path(os.path.join(art_dir, 'weapons.py'), run_name='vox_sprite')
    finally:
        os.chdir(cwd)
    return got, voxlib.PIV, voxlib.BEND, chars['U']


def place(src, origin, tip, back, scale, along=0.0):
    """把沿 +z 做的武器擺到身上：+z 對到 tip 的方向，+y 對到 back 的方向。每格取八個點落格，轉過之後才不會有洞。"""
    f = np.array(tip, float)
    f /= np.linalg.norm(f)
    u = np.array(back, float)
    u -= f * (u @ f)
    u /= np.linalg.norm(u)
    r = np.cross(u, f)
    out = {}
    for (i, j, k), col in src.items():
        for a in (.25, .75):
            for b in (.25, .75):
                for c in (.25, .75):
                    p = np.array(origin) + ((i - .5 + a) * r + (j - .5 + b) * u + (k + c + along) * f) * scale
                    out[tuple(np.floor(p).astype(int))] = col
    return out


def assemble(parts, piv, bend, unit, pre='h_'):
    """把所有零件依站姿合成一個體素模型：(x, y, z) -> (r, g, b, a)。x 正向是角色左側，y 向上，z 正向是正面。"""
    world = {}
    for name, d in parts.items():
        if not name.startswith(pre) or name in (pre + 'eyec', pre + 'eyeo', pre + 'saya'):
            continue
        # 圍巾尾和下襬是從關節往下垂的零件，體素要加上關節的位置
        off = np.round(np.array(piv[name]) / unit).astype(int) if name in bend else np.zeros(3, int)
        for k, col in d.items():
            world[tuple(np.array(k) + off)] = col
    world.update(parts[pre + 'eyeo'])                      # 睜開的眼睛，蓋在臉上
    grip = np.array(piv[pre + 'hips']) / unit + np.array(DAO_GRIP)
    k = WEAPON_UNIT / unit
    hilt = {q: col for q, col in parts['dao'].items() if q[2] < 5}     # 刀身在鞘裡，只露出柄和鐔
    world.update(place(parts[pre + 'saya'], grip, DAO_TIP, DAO_BACK, k, along=5))
    world.update(place(hilt, grip, DAO_TIP, DAO_BACK, k))
    return world


def project(world, turn, tilt):
    """轉到指定方向後正對著畫：一格一個像素，前面的蓋住後面的。回傳 RGBA 圖（還沒描邊）。"""
    w, h = CELL
    t = np.radians(turn)
    cs, sn = round(np.cos(t)), round(np.sin(t))
    dots = []
    for (x, y, z), col in world.items():
        cx, cz = x + .5, z + .5                              # 用格子的中心去轉，轉完再取回格子
        rx, rz = cx * cs + cz * sn, -cx * sn + cz * cs
        row = y - int(np.floor(rz * tilt))                   # 俯視時，靠近鏡頭的東西在畫面上比較低
        depth = rz + y * tilt                                # 俯視時，比較高的東西也比較靠近鏡頭
        dots.append((int(np.floor(rx)) + w // 2, row, depth, col))
    low = min(d[1] for d in dots)                            # 最低的那一列貼著底邊，底邊再留一列給輪廓
    img = np.zeros((h, w, 4), np.uint8)
    near = np.full((h, w), -1e9)
    for px, row, depth, col in dots:
        py = h - 2 - (row - low)
        if 0 <= px < w and 0 <= py < h and depth > near[py, px]:
            near[py, px] = depth
            img[py, px] = [round(col[0] * 255), round(col[1] * 255), round(col[2] * 255), 255]
    return img


def outline(img):
    """在圖的外圍加一像素的輪廓。只用全透明和全不透明的像素。"""
    solid = img[..., 3] > 0
    grow = np.zeros_like(solid)
    grow[1:, :] |= solid[:-1, :]
    grow[:-1, :] |= solid[1:, :]
    grow[:, 1:] |= solid[:, :-1]
    grow[:, :-1] |= solid[:, 1:]
    edge = grow & ~solid
    out = img.copy()
    out[edge] = (*OUTLINE, 255)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('art_dir')
    ap.add_argument('out_dir')
    ap.add_argument('--tilt', type=float, default=0.0)
    ap.add_argument('--preview')
    a = ap.parse_args()
    parts, piv, bend, unit = load_parts(os.path.abspath(a.art_dir))
    world = assemble(parts, piv, bend, unit)
    os.makedirs(a.out_dir, exist_ok=True)
    made = []
    for name, turn in FACINGS.items():
        img = outline(project(world, turn, a.tilt))
        rows = np.where(img[..., 3].any(1))[0]
        cols = np.where(img[..., 3].any(0))[0]
        assert rows.max() == CELL[1] - 1, '腳下的輪廓要在最底下一列，不然角色會浮在空中'
        assert rows.min() > 0 and cols.min() > 0 and cols.max() < CELL[0] - 1, '角色碰到畫布邊緣了，把 CELL 加大'
        Image.fromarray(img).save(os.path.join(a.out_dir, 'ryohaku_vox_%s.png' % name))
        made.append(img)
        print(name, '佔', cols.max() - cols.min() + 1, '×', rows.max() - rows.min() + 1, '像素')
    if a.preview:                                            # 放大八倍排在一起，給人看的
        sheet = np.concatenate(made, 1)
        bg = np.empty_like(sheet[..., :3])
        bg[:] = (86, 128, 70)
        alpha = sheet[..., 3:4] > 0
        flat = np.where(alpha, sheet[..., :3], bg)
        Image.fromarray(flat).resize((flat.shape[1] * 8, flat.shape[0] * 8), Image.NEAREST).save(a.preview)


if __name__ == '__main__':
    main()
