---
name: hd2d-verify
description: Use when 改完 HD-2D 遊戲（Godot 4.8）的程式、場景、著色器、美術或介面，準備說「完成」「修好了」、提交、推送、開 PR 之前；或主人要求驗證、測試、試跑、截圖、錄影；或要在沒有顯示卡的雲端電腦讓 Godot 的 Mobile 渲染器跑出畫面、遇到 Vulkan 無法初始化、截圖全黑、拍圖指令卡住不結束、錄出來的影片大小不對、介面的字變成方框的時候。
---

# 驗證 HD-2D 遊戲

沒有這一輪的執行結果，就不能說「完成」或「修好了」。只改 `docs/` 或 `*.md` 時不用跑，回報寫「只改文件，未執行遊戲」。

## 一、雲端電腦要先有的東西

雲端電腦沒有顯示卡。Mobile 渲染器需要 Vulkan，所以用軟體 Vulkan（lavapipe）加虛擬螢幕（Xvfb）。錄影另外要 `ffmpeg`。

```bash
command -v godot48 >/dev/null || (
  mkdir -p /opt/godot48 && cd /opt/godot48 &&
  curl -sSfL -o g.zip https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip &&
  unzip -q -o g.zip && rm g.zip && ln -sf /opt/godot48/Godot_v4.8-stable_linux.x86_64 /usr/local/bin/godot48 )
{ command -v xvfb-run >/dev/null && [ -f /usr/share/vulkan/icd.d/lvp_icd.json ]; } || {
  apt-get update -qq; apt-get install -y mesa-vulkan-drivers libvulkan1 xvfb libgl1-mesa-dri libegl1 \
    libxcursor1 libxinerama1 libxrandr2 libxi6 libasound2t64 libpulse0 libfontconfig1; }
command -v ffmpeg >/dev/null || apt-get install -y --no-install-recommends ffmpeg
```

## 二、三層檢查

指令都在 Godot 專案的根目錄執行（試作專案是倉庫的 `spike/`）。拍圖與錄影的工具在倉庫根目錄的 `tools/`。每一輪用自己的輸出資料夾，才不會看到上一輪留下的舊圖：

```bash
REPO=$(git rev-parse --show-toplevel)
OUT=$(mktemp -d /tmp/verify.XXXXXX); echo $OUT
```

shell 的變數不會留到下一次指令。把 `$OUT` 印出來的路徑記下來，之後每次指令的開頭重新設這兩個變數。

**1. 腳本能不能載入**（幾秒）

```bash
godot48 --headless --path . --import > $OUT/import.log 2>&1
godot48 --headless --path . --quit-after 300 > $OUT/run.log 2>&1
grep -nE "SCRIPT ERROR|^ERROR:|SHADER ERROR" $OUT/import.log $OUT/run.log
```

grep 沒有印出任何東西才算過。腳本出錯時 Godot 的結束碼仍然是 0，所以不能只看結束碼。這樣跑只會載入了白；改的是別的角色時，第二行最後加 `-- --hero=<名稱>`。

改了場景的擺設、佔地或可走範圍時，再掃一次主角走得到哪裡（幾秒）。印 `SCAN ok` 才算過，還會印一張地圖，看得到每樣東西擋住的範圍：

```bash
timeout 60 godot48 --headless --path . -s $REPO/tools/walkscan.gd
```

**2. 拍圖**（著色器第一次編譯時一張要二三十秒，之後每張 3 到 5 秒）

```bash
bash $REPO/tools/shot.sh $OUT default                                   # 預設畫面，含介面，1280x576
bash $REPO/tools/shot.sh $OUT wall 1280x576 --nohud --herox=-1.6 --heroz=-3.05
```

用法是 `shot.sh <輸出資料夾> <名稱> [寬x高] [給遊戲的參數...]`，圖存成 `$OUT/<名稱>.png`，log 是同名的 `.log`。每張印一行結果：

```
default state=saved hung_at_exit=0 sec=3 mobile=1 err=0 png=yes
```

| 欄位 | 要看到 | 不是的時候 |
|---|---|---|
| `state` | `saved` | `timeout` 是 150 秒內沒存檔，`exited_without_saving` 是程式先結束了。看 log |
| `mobile` | `1` | `0` 表示不是用 Mobile 渲染器拍的 |
| `err` | `0` | log 裡有 `SCRIPT ERROR`、`ERROR:` 或 `SHADER ERROR` |
| `png` | `yes` | 沒存成 |
| `hung_at_exit` | `0` 或 `1` 都算過 | 見下面 |

幾張圖可以同時拍（每行最後加 `&`，再 `wait`；四核心的雲端電腦同時跑三到五張正常）。拍圖和錄影不要在同一個專案資料夾同時跑：錄影會暫時改專案的視窗大小。要一起跑就把專案複製一份到暫存資料夾，在那裡錄影。

不要直接跑 `godot48` 拍圖。場景的材質一多，引擎會在背景編譯著色器；軟體 Vulkan 編得慢，遊戲存完圖呼叫 `quit()` 時如果還沒編完，程式會卡在結束階段不退出。`shot.sh` 看到遊戲印出存檔訊息後，等兩秒還沒結束就停掉自己啟動的那一組程式，並記成 `hung_at_exit=1`。圖已經存好，不算失敗。

`shot.sh` 靠遊戲存完圖印出的 `SPIKE saved` 判斷拍好了。新專案的截圖程式要印同樣開頭的一行，或改腳本裡的字串。專案還沒有 `--out` 時照下面加：

```gdscript
for i in 6:
	await get_tree().process_frame
await RenderingServer.frame_post_draw
get_viewport().get_texture().get_image().save_png(out_path)
print("SPIKE saved ", out_path)
get_tree().quit()
```

給遊戲的參數（`OS.get_cmdline_user_args()`）由專案自己實作。試作專案常用的，完整清單在 `spike/main.gd` 開頭：

| 參數 | 作用 |
|---|---|
| `--nohud` | 不顯示介面。看場景和角色時用 |
| `--nofx` | 關掉景深、泛光、霧與調色，拍對照圖用 |
| `--herox=` `--heroz=` | 主角站哪裡。x 往東，z 往南（朝鏡頭） |
| `--hero=<名稱>` | 主角換成 `assets/sprites/<名稱>_<方向>.png` 那一組。少了哪個方向會印 `ERROR:` |
| `--far=<0\|1\|2>` | 鏡頭用近、中、遠哪一檔 |
| `--zoom=<倍數>` | 拉近看細節 |
| `--shot=walk` | 拍之前先送假的手指拖曳，讓主角從起點往右上走 1.5 秒 |
| `--shot=tap:<n>` | 拍之前先用假的手指按右邊第 n 顆鈕（從 0 數） |
| `--shot=bench` | 拍之前先跑完效能測試；`--benchsec=1` 縮短每一組 |
| `--scene=old` | 改用最早的方塊場景 |

沒有合適的劇本就加一段。用 `--headless` 拍不到圖。

**3. 用 Read 打開每一張圖親眼看。** 程式只抓得到錯誤訊息，看不出穿模、浮空、擋鏡頭、字太小、角色沒影子。看不清楚的地方用 `--zoom` 重拍，或裁下來放大再看。

## 三、看圖時逐項對

場景裡沒有的項目寫「不適用」，不要略過不寫。

- 主角清楚、在畫面裡、腳踩在地上
- 主角和 NPC 都有影子
- 前景與遠景有模糊，主角所在的距離是清楚的
- 燈、窗、水面有光暈
- 像素是清楚的方塊，沒有糊、沒有被壓扁；角色、牆、地面、屋頂的像素一樣大
- 沒有洋紅色或全黑的破圖，沒有東西浮在空中或陷進地面
- 畫面不偏白、不偏淡、不偏橘，陰影夠深
- 介面的字放在面板上、沒有超出畫面、沒有方框、拇指按得到

依這次改了什麼，另外拍：

| 改了什麼 | 加拍 |
|---|---|
| 光、景深、泛光、霧、色調 | 一張 `--nofx` 的對照，兩張一起看 |
| 角色的精靈 | 一張貼著牆站的，確認整個人都在；再錄 `--shot=tour`，抽格看四個方向（沒有指定面向的參數）。新角色另外和了白在同一個位置各拍一張，並排看高矮 |
| 碰撞、可走範圍 | 用上面的 `walkscan.gd`。`--herox` `--heroz` 會把主角直接放進障礙物裡，測不出擋不擋得住 |
| 角色的吃光方式（`hd2d_sprite.gdshader`）、主光或環境光的顏色 | 角色站在陽光下與站在影子裡各一張，和 `hd2d-look` 的 `evidence/sprite_light.png` 對照（拍法寫在那份） |
| 房子、屋頂、場景的擺設 | 用 `--herox` `--heroz` 把主角移到新東西旁邊，鏡頭近和遠各一張（`--far=0`、`--far=2`）。近的左右只看得到主角兩邊各 7 公尺，也看不到屋頂。擋得到主角的東西，再拍一張主角站在它背後的 |
| 街燈、整條街共用的立牌、共用的材質 | 修改前後同樣的參數各拍一張，相減看有沒有動到不該動的地方。做法在下面 |
| 走路、動畫、任何會動的東西 | 錄一段影片，見第四節 |
| 觸控操作、按鈕、搖桿 | 用劇本送假的手指事件，拍操作之後的畫面，確認真的按得到、走得動 |
| 沒有修改，只是被要求驗證 | 預設畫面一張加 `--nofx` 一張 |

修改前後相減（修改前的圖用 `git stash` 或另開一個 worktree 拍）。印出的範圍要只包住這次改的地方：

```bash
python3 -I -c "
import sys; from PIL import Image, ImageChops
a, b = (Image.open(p).convert('RGB') for p in sys.argv[1:3]); d = ImageChops.difference(a, b).convert('L').point(lambda v: 255 if v > 12 else 0)
print('有差別的範圍（左、上、右、下）', d.getbbox()); d.save(sys.argv[3])" 前.png 後.png 差別.png
```

假的手指這樣送。送出後等一兩幀再做下一步或拍圖：

```gdscript
var ev := InputEventScreenTouch.new()       # 拖曳用 InputEventScreenDrag，一樣設 index 和 position
ev.index = 0
ev.position = button.get_global_rect().get_center()
ev.pressed = true                           # 放開時再送一次 pressed = false
Input.parse_input_event(ev)
```

## 四、錄影：會動的東西

主人只有手機，動作對不對只能靠影片確認。

```bash
bash $REPO/tools/movie.sh $OUT tour 1920x864 --shot=tour --nohud
ffmpeg -y -loglevel error -ss 2.6 -i $OUT/tour.mp4 -frames:v 1 $OUT/tour_2.6.jpg    # 抽一格出來看
```

成品是 `$OUT/tour.mp4`（每秒 30 格），印一行 `tour state=done frames=225 … err=0 mp4=yes`。試作的 `--shot=tour` 約一分半鐘錄完。

- 給遊戲的參數裡要有一個會自己走完、印出 `SPIKE tour done` 的劇本。
- 引擎的 `--write-movie` 不理 `--resolution`，影格大小固定是專案設定的視窗大小。`movie.sh` 會暫時在專案根目錄放一個 `override.cfg` 改視窗大小，錄完刪掉；根目錄本來就有 `override.cfg` 時它會停下來，不會動那個檔。
- 交出去之前抽三四格出來看，每個方向、每個動作至少一格。

## 五、雲端電腦量不到的

軟體 Vulkan 的速度和手機無關。幀數、發熱、觸控手感、載入時間一律寫「待主人實機驗收」，不用雲端的數字推測。走動時遠處的貼圖會不會閃，雲端的靜止圖也看不出來。

## 六、沒過的時候

看 log 修好後只重跑沒過的那幾項。不刪測試、不放寬檢查、不把檢查改成永遠通過。

寫自動測試時：不用裸的 `assert()`（正式版會被拿掉，而且不影響結束碼），自己數失敗次數，最後 `get_tree().quit(1 if fails > 0 else 0)`。

## 七、交 APK 之前

除了上面三層，依序做：

**1. 版本號三處一致，而且比上一版大。** 試作專案是 `hud.gd` 的 `VERSION`、`project.godot` 的 `config/version`、`export_presets.cfg` 的 `version/name` 與 `version/code`（整數，每次交出去加一）。

**2. 介面的字型沒有缺字。** 字型是裁過的，只含 `.gd` 檔裡出現過的字（註解也算）。在倉庫根目錄：

```bash
python3 -I tools/art/serif_font.py spike --check      # 印「字型齊全」才行
```

缺字就照 `tools/art/serif_font.py` 開頭的說明重新產生，再檢查一次。平常改註解造成的缺字不影響畫面，可以留到打包前一起處理；改的是畫面上的字就要當場處理。

**3. 打包出來的內容單獨跑得起來。** 確認圖和字型都包進去了：

```bash
godot48 --headless --path . --export-pack "Android" $OUT/game.pck > $OUT/pack.log 2>&1; echo rc=$?
bash $REPO/tools/shot.sh $OUT proj 1280x576 --nohud                     # 專案直接拍的，當對照
mkdir -p $OUT/empty                                                     # 在空資料夾裡跑，才不會讀到專案的檔
(cd $OUT/empty && godot48 --headless --main-pack $OUT/game.pck --quit-after 300 > $OUT/packrun.log 2>&1)
grep -nE "SCRIPT ERROR|^ERROR:|SHADER ERROR" $OUT/pack.log $OUT/packrun.log
(cd $OUT/empty && PACK=$OUT/game.pck bash $REPO/tools/shot.sh $OUT pack 1280x576 --nohud)
cmp $OUT/pack.png $OUT/proj.png && echo 相同
```

要看到 `rc=0`、grep 沒有輸出、`pack` 那一行 `state=saved err=0`、兩張圖相同。少了圖不一定有錯誤訊息（程式先問檔案在不在才載入的那種，例如發光圖，少了只是窗不亮），所以要比圖。

**4. 照 `godot-android-apk` 第一節第 5 步檢查 APK 本身。**

## 八、回報格式

每一段都要寫，沒有就寫「無」：

- **結果**：一句話，過了或哪裡沒過
- **通過**：實際跑過的項目
- **畫面**：看了哪幾張、逐項看到什麼，附上最能說明這次修改的一張（沒有修改時附最能代表現況的一張）
- **未測試**：項目與原因
- **待主人實機驗收**：手感、流暢度、觸控、幀數，以及這次修改要特別試的地方
- **待決定**：例如版本號還沒加

## 常見錯誤

| 症狀 | 原因 |
|---|---|
| Vulkan 無法初始化 | 沒設 `VK_ICD_FILENAMES`，或檔名寫成別的（正確是 `lvp_icd.json`）。`shot.sh` 會自己設 |
| `mobile=0`，或 log 沒有 `Forward Mobile` | 專案設定是 Compatibility，或自己跑 `godot48` 時少了 `--rendering-method mobile` |
| 圖是全黑或沒存檔 | 用了 `--headless`；或沒等 `frame_post_draw` 就抓圖 |
| 拍圖指令一直不結束 | 自己直接跑 `godot48`，卡在結束階段。改用 `shot.sh` |
| `state=timeout` | 遊戲沒有實作 `--out`，或存完圖沒有印 `SPIKE saved` |
| 結束碼是 0 但其實壞了 | 沒 grep `SCRIPT ERROR` |
| 看到的是舊圖 | 輸出路徑沿用上一輪的，這一輪其實沒拍成功。`shot.sh` 拍之前會先刪掉同名的舊圖 |
| 錄出來的影片大小不是指定的 | 自己用 `--write-movie` 配 `--resolution`。改用 `movie.sh` |
| `movie.sh` 說根目錄已經有 `override.cfg` | 上一次錄影被中斷留下來的，或專案自己放的。確認是前者才刪 |
| 介面的字變成方框 | 加了新的字但沒有重新產生字型，見第七節第 2 步 |
