#!/usr/bin/env bash
# 把主人用 GPT 畫的場景原圖（art_src/gpt/town_*）轉成小鎮場景用的貼圖（spike/assets/town/）。
# 在倉庫根目錄執行：bash tools/art/build_town.sh [輸出資料夾]
# 成品不手改；要調就改這裡的參數重跑。每一樣的說明在 gpt_scene.py 開頭。給第二個參數可以另外存預覽圖的資料夾。
set -euo pipefail
G=art_src/gpt
O=${1:-spike/assets/town}
P=${2:-}
run() { python3 -I tools/art/gpt_scene.py "$@"; }
pv() { if [ -n "$P" ]; then echo "--preview $P/$1.png --zoom ${2:-2}"; fi; }
mkdir -p "$O"
[ -z "$P" ] || mkdir -p "$P"

# 街上的小物：圖上最左邊的了白是比例尺。街燈照比例尺只有 2 公尺高、提燈在臉的高度，所以放大到 2.6 公尺
run cutout $G/town_props_v1.png "$O" --items ruler,lamp,barrel,crate,sacks --heights lamp=2.6 \
	--glow lamp --glow-spread 7 $(pv props 3)
# 樹：一張圖一棵，高度自己定
run cutout $G/town_tree_v1.png "$O" --items tree_a --heights tree_a=5.0 $(pv tree 1)
# 鋪滿的貼圖：做成上下左右接得起來的大張（約 8 公尺見方）
run tile $G/town_cobble_v1.png "$O/cobble.png" $(pv cobble 1)
run tile $G/town_roof_v1.png "$O/roof.png" $(pv roof 1)
# 民宅的正面牆：門含門框高 2.2 公尺，換算整面牆 4.43 公尺高、6.66 公尺寬
run face $G/town_house_a_v1.png "$O/house_a.png" --height-m 4.43 $(pv house_a)
# 從同一張圖拼出另外兩面牆：
#   house_b    窄一點的正面（左邊一開間加門），拿掉門右邊那一開間，直接接上右邊的角柱
#   house_side 沒有門的牆（兩開間都是窗），拿掉中間有門的那一段。當房子東西兩側的牆，也當沒有門的正面
run face $G/town_house_a_v1.png "$O/house_b.png" --height-m 4.43 --pieces 0-996,1474-1536 --piece-overlap 8 $(pv house_b)
run face $G/town_house_a_v1.png "$O/house_side.png" --height-m 4.43 --pieces 0-552,993-1536 $(pv house_side)
