---
name: hd2d-verify
description: Use when 改完 HD-2D 遊戲（Godot 4.8）的程式、場景、著色器、美術或介面，準備說「完成」「修好了」、提交、推送、開 PR 之前；或主人要求驗證、測試、試跑、截圖；或要在沒有顯示卡的雲端電腦讓 Godot 的 Mobile 渲染器跑出畫面、遇到 Vulkan 無法初始化、截圖全黑、拍圖指令卡住不結束的時候。
---

# 驗證 HD-2D 遊戲

沒有這一輪的執行結果，就不能說「完成」或「修好了」。只改 `docs/` 或 `*.md` 時不用跑，回報寫「只改文件，未執行遊戲」。

## 一、雲端電腦要先有的東西

雲端電腦沒有顯示卡。Mobile 渲染器需要 Vulkan，所以用軟體 Vulkan（lavapipe）加虛擬螢幕（Xvfb）。

```bash
command -v godot48 >/dev/null || (
  mkdir -p /opt/godot48 && cd /opt/godot48 &&
  curl -sSfL -o g.zip https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip &&
  unzip -q -o g.zip && rm g.zip && ln -sf /opt/godot48/Godot_v4.8-stable_linux.x86_64 /usr/local/bin/godot48 )
{ command -v xvfb-run >/dev/null && [ -f /usr/share/vulkan/icd.d/lvp_icd.json ]; } || {
  apt-get update -qq; apt-get install -y mesa-vulkan-drivers libvulkan1 xvfb libgl1-mesa-dri libegl1 \
    libxcursor1 libxinerama1 libxrandr2 libxi6 libasound2t64 libpulse0 libfontconfig1; }
```

## 二、三層檢查

以下指令都在專案根目錄執行。每一輪用自己的輸出資料夾，才不會看到上一輪留下的舊圖：

```bash
OUT=$(mktemp -d /tmp/verify.XXXXXX)
```

**1. 腳本能不能載入**（幾秒）

```bash
godot48 --headless --path . --import > $OUT/import.log 2>&1
godot48 --headless --path . --quit-after 300 > $OUT/run.log 2>&1
grep -nE "SCRIPT ERROR|^ERROR:" $OUT/import.log $OUT/run.log
```

grep 沒有印出任何東西才算過。腳本出錯時 Godot 的結束碼仍然是 0，所以不能只看結束碼。

**2. 拍圖**（第一次約 15 到 20 秒，之後每張約 2 到 5 秒）

```bash
export VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json
timeout 120 xvfb-run -a -s "-screen 0 1280x720x24" godot48 --path . \
  --rendering-method mobile --rendering-driver vulkan \
  --resolution 1280x576 --fixed-fps 30 --audio-driver Dummy \
  -- --out=$OUT/shot.png > $OUT/shot.log 2>&1; echo rc=$?
grep -n "Forward Mobile" $OUT/shot.log          # 有這行才是用 Mobile 渲染器拍的
grep -nE "SCRIPT ERROR|^ERROR:" $OUT/shot.log   # 沒有輸出才算過
```

`--` 後面的是給遊戲的參數（`OS.get_cmdline_user_args()`），由專案自己實作。這個專案的約定：

| 參數 | 作用 |
|---|---|
| `--out=<png>` | 拍一張後自動結束。沒給就正常跑遊戲，不會自己結束 |
| `--nofx` | 關掉景深、泛光、霧與調色，拍對照圖用 |
| `--shot=<劇本>` | 把遊戲帶到指定的畫面再拍。劇本清單在專案的截圖驅動程式開頭；沒有合適的就加一段 |

專案還沒有 `--out` 時先照下面加，不然拍圖指令會一直跑到 `timeout`（`rc=124`）：

```gdscript
for i in 6:
	await get_tree().process_frame
await RenderingServer.frame_post_draw
get_viewport().get_texture().get_image().save_png(out_path)
get_tree().quit()
```

用 `--headless` 拍不到圖，拍圖一定要走 `xvfb-run`。

**3. 用 Read 打開每一張圖親眼看。** 程式只抓得到錯誤訊息，看不出穿模、浮空、擋鏡頭、字太小、角色沒影子。看不清楚的地方裁下來放大再看。

## 三、看圖時逐項對

場景裡沒有的項目寫「不適用」，不要略過不寫。

- 主角清楚、在畫面裡、腳踩在地上
- 主角和 NPC 都有影子
- 前景與遠景有模糊，主角所在的距離是清楚的
- 燈、窗、水面有光暈
- 像素是清楚的方塊，沒有糊、沒有被壓扁；牆的正面和側面像素一樣大
- 沒有洋紅色或全黑的破圖，沒有東西浮在空中或陷進地面
- 畫面不偏白、不偏淡，陰影夠深
- 介面的字放在面板上、沒有超出畫面、拇指按得到

依這次改了什麼，另外拍：

| 改了什麼 | 加拍 |
|---|---|
| 光、景深、泛光、霧、色調 | 一張 `--nofx` 的對照，兩張一起看 |
| 角色的精靈、擺放、碰撞 | 一張角色貼著牆站的，確認整個人都在 |
| 角色的吃光方式（`hd2d_sprite.gdshader`）、主光或環境光的顏色 | 角色站在陽光下與站在影子裡各一張，和 `hd2d-look` 的 `evidence/sprite_light.png` 對照 |
| 觸控操作、按鈕、搖桿 | 用劇本送假的手指事件，拍操作之後的畫面，確認真的按得到、走得動 |
| 沒有修改，只是被要求驗證 | 預設畫面一張加 `--nofx` 一張 |

假的手指這樣送。送出後等一兩幀再做下一步或拍圖：

```gdscript
var ev := InputEventScreenTouch.new()       # 拖曳用 InputEventScreenDrag，一樣設 index 和 position
ev.index = 0
ev.position = button.get_global_rect().get_center()
ev.pressed = true                           # 放開時再送一次 pressed = false
Input.parse_input_event(ev)
```

## 四、雲端電腦量不到的

軟體 Vulkan 的速度和手機無關。幀數、發熱、觸控手感、載入時間一律寫「待主人實機驗收」，不用雲端的數字推測。

## 五、沒過的時候

看 log 修好後只重跑沒過的那幾項。不刪測試、不放寬檢查、不把檢查改成永遠通過。

寫自動測試時：不用裸的 `assert()`（正式版會被拿掉，而且不影響結束碼），自己數失敗次數，最後 `get_tree().quit(1 if fails > 0 else 0)`。

## 六、交 APK 之前

除了上面三層，再照 `godot-android-apk` 第一節第 5 步檢查 APK 本身。

## 七、回報格式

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
| Vulkan 無法初始化 | 沒設 `VK_ICD_FILENAMES`，或檔名寫成別的（正確是 `lvp_icd.json`） |
| log 沒有 `Forward Mobile` | 少了 `--rendering-method mobile`，或專案設定是 Compatibility |
| 圖是全黑或沒存檔 | 用了 `--headless`；或沒等 `frame_post_draw` 就抓圖 |
| 拍圖指令 `rc=124` | 遊戲沒有實作 `--out`，或拍完沒有 `quit()` |
| 結束碼是 0 但其實壞了 | 沒 grep `SCRIPT ERROR` |
| 看到的是舊圖 | 輸出路徑沿用上一輪的，這一輪其實沒拍成功 |
