#!/usr/bin/env bash
# 把主人用 GPT 畫的了白原圖（art_src/gpt/ryohaku_*）轉成遊戲用的精靈圖（spike/assets/sprites/）。
# 在倉庫根目錄執行：bash tools/art/build_ryohaku.sh [輸出資料夾] [預覽資料夾]
# 成品不手改；要調就改這裡的參數重跑。每個參數的說明在 gpt_sprite.py 開頭。
# 新角色照這份另外寫一支，色票各用各的。走路圖還沒有時只留站姿那一行。
# 站姿的原圖換過之後，--cell 要改成新印出來的值。
set -euo pipefail
G=art_src/gpt
O=${1:-spike/assets/sprites}
P=${2:-}
PAL=art_src/palettes/ryohaku.png
if [ -n "${1:-}" ]; then PAL="$O/palette.png"; fi      # 試轉到別處時，色票也存到別處，不動倉庫裡的
CANVAS=128x168                  # 每一格的畫布。165 像素高的人加上頭髮、圍巾擺動的空間
run() { python3 -I tools/art/gpt_sprite.py "$@"; }
pv() { if [ -n "$P" ]; then echo "--preview $P/$1.png"; fi; }
mkdir -p "$O"
[ -z "$P" ] || mkdir -p "$P"

# 站姿：一張四個方向。165 像素高是主人 2026-12-26 選定的（照 GPT 原樣）。
# 這一張歸納出 32 色的色票並存下來；它最後會印出 --cell 的值，走路圖要用同一個值。
run $G/ryohaku_stand_v1.png "$O" --name ryohaku --height 165 --canvas $CANVAS --save-palette $PAL $(pv stand)
# 走路：一個方向一張、一張四格。用站姿的 --cell 和同一份色票，大小和顏色才會和站姿一模一樣
for d in front back left right; do
	run $G/ryohaku_walk_${d}_v1.png "$O" --name ryohaku_walk_$d --order 0,1,2,3 --cell 4.7939 \
		--canvas $CANVAS --palette $PAL $(pv walk_$d)
done
