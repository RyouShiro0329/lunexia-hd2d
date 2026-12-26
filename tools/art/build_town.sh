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
# 水井與攤子：圖上有了白當比例尺。攤子照比例尺只有 2 公尺高、布棚壓在頭頂，放大到 2.4 公尺
run cutout $G/town_square_v1.png "$O" --items ruler,well,stall --heights stall=2.4 $(pv square 2)
# 灌木花草：都照比例尺
run cutout $G/town_plants_v1.png "$O" --items ruler,sapling,bush,flowers,weeds $(pv plants 3)
# 樹：一張圖一棵，高度自己定
run cutout $G/town_tree_v1.png "$O" --items tree_a --heights tree_a=5.0 $(pv tree 1)
# 鋪滿的貼圖：做成上下左右接得起來的大張（約 8 公尺見方）
run tile $G/town_cobble_v1.png "$O/cobble.png" $(pv cobble 1)
run tile $G/town_roof_v1.png "$O/roof.png" $(pv roof 1)
# 草地：這張是真的像素畫，剛好四個原圖像素一格，所以照它的格子取、不拉平明暗。顏色少於 64 色時白花和黃花會併成同一色
run tile $G/town_grass_v1.png "$O/grass.png" --block 4 --flatten 0 --colors 64 $(pv grass 1)
# 石牆：一層石頭 23 個像素高（0.26 公尺），兩層重複一次。--period 直接給定，上下繞一圈才接得上
run tile $G/town_stonewall_v1.png "$O/stonewall.png" --period 44x46 $(pv stonewall 1)
# 民宅的正面牆：門含門框高 2.2 公尺，換算整面牆 4.43 公尺高、6.66 公尺寬
run face $G/town_house_a_v1.png "$O/house_a.png" --height-m 4.43 $(pv house_a)
# 從同一張圖拼出另外兩面牆：
#   house_b    窄一點的正面（左邊一開間加門），拿掉門右邊那一開間，直接接上右邊的角柱
#   house_side 沒有門的牆（兩開間都是窗），拿掉中間有門的那一段。當房子東西兩側的牆，也當沒有門的正面
run face $G/town_house_a_v1.png "$O/house_b.png" --height-m 4.43 --pieces 0-996,1474-1536 --piece-overlap 8 $(pv house_b)
run face $G/town_house_a_v1.png "$O/house_side.png" --height-m 4.43 --pieces 0-552,993-1536 $(pv house_side)
# 山牆朝街的民宅（洋紅背景，上半是三角形）。原圖上：牆在 x 48 到 976、y 31 到 1457，斜邊的斜度是 1.023（約 45.7 度），
# 斜邊延伸到牆角的高度是 y=488。--glow-area 120：窗台的黃花成片的只有五六十個像素，不算窗。y=488 以下縮成 391 個像素高，和 house_side 一樣，兩側的牆才接得上
run face $G/town_house_gable_v1.png "$O/house_gable.png" --height-m 6.538 --crop 48,31,976,1457 --key magenta \
	--glow-area 120 $(pv house_gable)
# 只取上面的三角形，寬度縮成 house_side 的寬（4.75 公尺）：補屋脊沿街的房子東西兩側的山牆
run face $G/town_house_gable_v1.png "$O/gable.png" --height-m 2.339 --crop 48,31,976,488 --key magenta $(pv gable)
# 麵包店：門含門框 2.29 公尺，和民宅差不多。招牌上的麵包、櫥窗裡的麵包也又亮又黃，用 --glow-skip 排除
run face $G/town_bakery_v1.png "$O/bakery.png" --height-m 4.43 --glow-area 120 \
	--glow-skip "330,490,540,580;760,680,936,800;944,732,1290,800" $(pv bakery)
