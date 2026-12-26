---
name: godot-android-apk
description: Use when 要把 Godot 4.8 專案打包成安卓 APK、交 APK 給主人實機測試、設定匯出範本或簽章金鑰；或打包時出現「Unable to find Android SDK package」「No export template found」「A valid Java SDK path is required」、dl.google.com 回 403、APK 裝不上手機或蓋不掉舊版。
---

# Godot 4.8 打包安卓 APK

兩條路：雲端電腦直接打包（給主人試玩）；GitHub Actions 打包發布（正式版）。

## 一、雲端電腦打包

2026-12-26 實測兩次：打包本身約 7 到 8 秒，APK 約 27MB，簽章驗證通過。第一次要先下載約 1.35GB 的範本。

專案要先有：`project.godot` 裡 `rendering/textures/vram_compression/import_etc2_astc=true`，以及專案根目錄的 `export_presets.cfg`（第 4 步）。

**1. 匯出範本。** 只需要範本包裡的三個檔，但 GitHub 的下載不能只抓一部分，要整包抓完再取出。

```bash
T=~/.local/share/godot/export_templates/4.8.stable
[ -f "$T/android_release.apk" ] || (
  mkdir -p "$T" && W=$(mktemp -d) && cd "$W" &&
  curl -sSfL -o t.tpz https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_export_templates.tpz &&
  unzip -j -o t.tpz templates/android_debug.apk templates/android_release.apk templates/version.txt -d "$T"; rm -rf "$W" )
```

**2. 簽章工具。** Godot 4.8 打包前會檢查 SDK 資料夾裡有 `build-tools/36.1.0`、`platforms/android-36`、`cmdline-tools/latest`，三個都在才肯打包；不用 Gradle 時真正執行的只有 `apksigner`。官方 SDK 在 `dl.google.com`，這個專案的雲端環境目前沒有放行（回 403），所以用系統套件庫的工具補位：

```bash
command -v apksigner >/dev/null || { apt-get update -qq; apt-get install -y --no-install-recommends apksigner zipalign adb aapt; }
command -v java >/dev/null || apt-get install -y --no-install-recommends openjdk-21-jdk-headless
SDK=/opt/android-sdk-apt
mkdir -p $SDK/build-tools $SDK/platform-tools $SDK/platforms/android-36 $SDK/cmdline-tools/latest
ln -sfn /usr/lib/android-sdk/build-tools/debian $SDK/build-tools/36.1.0
ln -sfn /usr/lib/android-sdk/platform-tools/adb $SDK/platform-tools/adb
```

`platforms/android-36` 和 `cmdline-tools/latest` 是空的，只為了通過檢查。所以這套不能做 Gradle 建置（`gradle_build/use_gradle_build=true`、AAB、安卓外掛）。要用 Gradle 就走第四節，或請主人在雲端環境放行 `dl.google.com` 後改裝官方 SDK（未實測）。

**3. 編輯器設定與金鑰。** 設定檔名帶小版號。

```bash
mkdir -p ~/.config/godot ~/.local/share/godot/keystores
printf '[gd_resource type="EditorSettings" format=3]\n\n[resource]\nexport/android/java_sdk_path = "%s"\nexport/android/android_sdk_path = "%s"\n' \
  "${JAVA_HOME:-/usr/lib/jvm/java-21-openjdk-amd64}" /opt/android-sdk-apt > ~/.config/godot/editor_settings-4.8.tres
cp /mnt/project-files/lunexia-hd2d/keys/debug.keystore ~/.local/share/godot/keystores/debug.keystore
```

**4. `export_presets.cfg`。** 專案已經有就不要覆蓋，只核對 `[preset.0.options]` 的幾項。沒有才建立：

```ini
[preset.0]

name="Android"
platform="Android"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter="tools/*,docs/*,export/*"
export_path="export/game.apk"
script_export_mode=2

[preset.0.options]

gradle_build/use_gradle_build=false
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
version/code=1
version/name="0.0.1"
package/unique_name="org.lunexia.hd2d"
package/name="露涅希亞"
package/signed=true
screen/immersive_mode=true
```

`package/unique_name` 是手機認這個 App 的身分，定了就不能改，改了會變成另一個 App。上面是這款遊戲的；試作或實驗用另一個名稱（例如結尾加 `.spike`），才不會蓋掉主人手機上的正式版。`version/code` 每次交出去都要加一，`version/name` 跟著遊戲版本。

`export_filter="all_resources"` 只會放 Godot 認得的資源。其他要跟著進 APK 的檔案寫進 `include_filter`，例如字型的授權檔：`include_filter="assets/fonts/*.txt"`。

**5. 打包與檢查。** 在專案根目錄執行。

```bash
godot48 --headless --path . --export-debug "Android" /tmp/game.apk > /tmp/export.log 2>&1; echo rc=$?
grep -nE "^ERROR|Unable to find" /tmp/export.log
apksigner verify --verbose /tmp/game.apk 2>/dev/null | grep -E "^Verifies|v2 scheme|v3 scheme"
aapt dump badging /tmp/game.apk 2>/dev/null | grep -E "^package|sdkVersion"
unzip -l /tmp/game.apk | grep libgodot_android.so
```

要看到：`rc=0`、`Verifies`、v2 與 v3 是 `true`、套件名稱與版本正確、有 `lib/arm64-v8a/libgodot_android.so`。

| log 裡的訊息 | 意思 |
|---|---|
| `ERROR: No project icon specified` | 專案還沒設圖示，APK 會用 Godot 的預設圖示。試作可以不管，正式版要補 |
| 其他 `ERROR` 或 `Unable to find` | 沒過，看「常見錯誤」 |
| `cannot connect to daemon at tcp:5037`（不一定出現） | Godot 在找接在電腦上的手機，不用理 |
| `aapt` 印 `failed to read attribute 'android:required'` 並以非零結束 | 舊版 `aapt` 讀不懂新的欄位，要看的兩行在那之前已經印出來了 |

**6. 交給主人。**

```bash
mkdir -p /mnt/project-files/lunexia-hd2d/apk && cp /tmp/game.apk /mnt/project-files/lunexia-hd2d/apk/<名稱>-v<版本>.apk
```

在訊息裡附檔。回報寫明版本、這次要試什麼，並請主人看設定頁顯示的渲染器是不是 `mobile`。

## 二、實測得到的 APK 性質

| 項目 | 值 |
|---|---|
| 最低安卓版本 | 7.0（API 24） |
| 目標版本 | API 36 |
| CPU | 只包 arm64-v8a |
| Vulkan | 宣告為非必要（1.1）。不支援的手機照樣裝得上，但 Godot 會退回 OpenGL，景深會消失 |

## 三、金鑰與覆蓋安裝

- 手機只讓「同一把金鑰簽的」新版蓋掉舊版。金鑰不同時，主人要先移除舊版才裝得上，存檔也會跟著不見。
- 測試版一律用 `/mnt/project-files/lunexia-hd2d/keys/debug.keystore`（別名 `androiddebugkey`，密碼 `android`）。不要讓 Godot 在新的雲端電腦自己產生一把，那樣每台都不一樣。
- 正式版用另一把固定的 release 金鑰，經環境變數交給 Godot：`GODOT_ANDROID_KEYSTORE_RELEASE_PATH`、`GODOT_ANDROID_KEYSTORE_RELEASE_USER`、`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`，指令改 `--export-release`。金鑰與密碼不以明文進倉庫。可照 `RyouShiro0329/lunexia` 的做法：加密後的金鑰放 `android-key` 分支，密碼放 GitHub secret。
- 測試版和正式版的金鑰不同，兩者要互蓋就得先移除。金鑰不可刪、不可換。

## 四、GitHub Actions（正式發布，4.8 尚未實測）

照 `RyouShiro0329/lunexia` 的 `.github/workflows/release.yml`：下載 Godot 與範本、寫編輯器設定（那裡的機器內建官方 SDK，路徑是 `$ANDROID_SDK_ROOT`，Java 是 `$JAVA_HOME_17_X64`）、`--export-release`、把成品發布到公開的 `-play` 倉庫。升到 4.8 要改三處：版本號、設定檔名 `editor_settings-4.8.tres`、確認機器上有 `build-tools;36.1.0` 與 `platforms;android-36`（沒有就用 `sdkmanager` 裝）。

## 常見錯誤

| 訊息或症狀 | 原因 |
|---|---|
| `Unable to find Android SDK package 'xxx'` | 第一節第 2 步的三個資料夾少了那一個 |
| `No export template found` | 範本不在 `export_templates/4.8.stable/`，或 `version.txt` 沒一起放 |
| 設定好像沒被讀到 | 設定檔名寫成 `editor_settings-4.tres` |
| `dl.google.com` 回 403 | 雲端環境沒放行。不要換別的鏡像站亂試，照第一節第 2 步 |
| 手機說「應用程式未安裝」 | 金鑰和手機上的舊版不同，或手機不是 64 位元 ARM |
