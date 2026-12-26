#!/bin/bash
# 錄一段遊戲畫面給主人看動作（主人只有手機，動畫只能用影片確認）。在 Godot 專案的根目錄執行：
#   bash ../tools/movie.sh <輸出資料夾> <名稱> <寬x高> [給遊戲的參數...]
# 例：bash ../tools/movie.sh $OUT walk 2400x1080 --shot=tour --nohud
# 給遊戲的參數裡要有一個會自己走完、印出「SPIKE tour done」後結束的劇本（例如 --shot=tour）。
# 成品是 <輸出資料夾>/<名稱>.mp4（每秒 30 格）。需要 ffmpeg。
#
# 引擎的 --write-movie 不理 --resolution，影格大小固定是專案設定的視窗大小，
# 所以這裡暫時在專案根目錄放一個 override.cfg 改視窗大小，錄完就刪掉。根目錄本來就有 override.cfg 的話不會動它，直接停下來。
OUT=$1; NAME=$2; RES=$3; shift 3
if [ -e override.cfg ]; then echo "專案根目錄已經有 override.cfg，先移走再錄"; exit 1; fi
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json
FR="$OUT/$NAME.frames"; rm -rf "$FR"; mkdir -p "$FR"
printf '[display]\n\nwindow/size/viewport_width=%s\nwindow/size/viewport_height=%s\n' "${RES%x*}" "${RES#*x}" > override.cfg
start=$(date +%s)
setsid xvfb-run -a -s "-screen 0 ${RES}x24" godot48 --path . --rendering-method mobile --rendering-driver vulkan \
  --resolution "$RES" --fixed-fps 30 --audio-driver Dummy --write-movie "$FR/f.png" -- "$@" > "$OUT/$NAME.log" 2>&1 &
pid=$!
state=timeout
for i in $(seq 1 1400); do
  sleep 0.5
  if grep -q "SPIKE tour done" "$OUT/$NAME.log" 2>/dev/null; then state=done; break; fi
  if ! kill -0 $pid 2>/dev/null; then state=exited_early; break; fi
done
sleep 2
if kill -0 $pid 2>/dev/null; then kill -- -$pid 2>/dev/null; sleep 0.3; kill -9 -- -$pid 2>/dev/null; fi
rm -f override.cfg
n=$(ls "$FR"/*.png 2>/dev/null | wc -l)
if [ $state = done ] && [ "$n" -gt 0 ]; then
  ffmpeg -y -loglevel error -framerate 30 -i "$FR/f%08d.png" -c:v libx264 -preset slow -crf 22 -pix_fmt yuv420p -movflags +faststart "$OUT/$NAME.mp4" && rm -rf "$FR"
fi
echo "$NAME state=$state frames=$n sec=$(( $(date +%s) - start )) mobile=$(grep -c 'Forward Mobile' "$OUT/$NAME.log") err=$(grep -cE 'SCRIPT ERROR|^ERROR:|SHADER ERROR' "$OUT/$NAME.log") mp4=$([ -f "$OUT/$NAME.mp4" ] && echo yes || echo no)"
