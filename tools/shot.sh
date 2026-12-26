#!/bin/bash
# 在沒有顯示卡的雲端電腦，用 Mobile 渲染器（軟體 Vulkan）拍一張遊戲畫面。在 Godot 專案的根目錄執行：
#   bash ../tools/shot.sh <輸出資料夾> <名稱> [寬x高，預設 1280x576] [給遊戲的參數...]
# 例：bash ../tools/shot.sh $OUT wall --nohud --heroz=-2.4
# 圖存成 <輸出資料夾>/<名稱>.png，log 是同名的 .log。最後印一行結果，state=saved 而且 err=0 才算拍成功。
# 要拍「打包出來的內容」（確認圖、字型都有包進去）：先 --export-pack 出一個 .pck，換到一個空資料夾，
#   PACK=<.pck 的路徑> bash <倉庫>/tools/shot.sh <輸出資料夾> <名稱> [...]
# 有給 PACK 就不讀目前資料夾的專案，只讀那個 .pck。
#
# 為什麼不直接跑 godot48：場景的材質一多，引擎會在背景編譯著色器；軟體 Vulkan 編得慢，
# 遊戲存完圖呼叫 quit() 時如果還沒編完，程式會卡在結束階段不退出（實測所有執行緒都在睡）。
# 所以這裡看到遊戲印出存檔訊息之後，等兩秒還沒結束就停掉自己啟動的那一組程式。這不算失敗，hung_at_exit=1 只是記錄。
OUT=$1; NAME=$2; shift 2
RES=1280x576
if [[ "$1" =~ ^[0-9]+x[0-9]+$ ]]; then RES=$1; shift; fi
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json
rm -f "$OUT/$NAME.png"
start=$(date +%s)
SRC=(--path .)
if [ -n "${PACK:-}" ]; then SRC=(--main-pack "$PACK"); fi
setsid xvfb-run -a -s "-screen 0 ${RES}x24" godot48 "${SRC[@]}" --rendering-method mobile --rendering-driver vulkan \
  --resolution "$RES" --fixed-fps 30 --audio-driver Dummy -- --out="$OUT/$NAME.png" "$@" > "$OUT/$NAME.log" 2>&1 &
pid=$!
state=timeout
for i in $(seq 1 300); do
  sleep 0.5
  if grep -q "SPIKE saved" "$OUT/$NAME.log" 2>/dev/null; then state=saved; break; fi
  if ! kill -0 $pid 2>/dev/null; then state=exited_without_saving; break; fi
done
if [ $state = saved ]; then
  for i in 1 2 3 4; do kill -0 $pid 2>/dev/null || break; sleep 0.5; done
fi
hung=0
if kill -0 $pid 2>/dev/null; then hung=1; kill -- -$pid 2>/dev/null; sleep 0.3; kill -9 -- -$pid 2>/dev/null; fi
echo "$NAME state=$state hung_at_exit=$hung sec=$(( $(date +%s) - start )) mobile=$(grep -c 'Forward Mobile' "$OUT/$NAME.log") err=$(grep -cE 'SCRIPT ERROR|^ERROR:|SHADER ERROR' "$OUT/$NAME.log") png=$([ -f "$OUT/$NAME.png" ] && echo yes || echo no)"
