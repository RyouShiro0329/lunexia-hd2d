# 露涅希亞 HD-2D 版：給所有 AI 的入口

把小說《露涅希亞》做成 HD-2D 畫風的安卓遊戲：像素角色站在 3D 場景，加上景深、泛光與光影。用 Godot 4.8 製作，只出安卓 APK，不做網頁版。動作版在另一個倉庫 `RyouShiro0329/lunexia`，兩款各自獨立。

目前階段：試作（阿爾比昂小鎮的一條街加主角了白，在 `spike/`）。主人驗收過畫面方向之後，才開始做正式內容。

**硬規則（細節見 `docs/RULES.md`）**
1. 遊戲文字、文件、回報一律用台灣繁體中文與台灣用語。
2. 繪圖模式固定是 Mobile 渲染器，不改成 Compatibility，也不做網頁版（主人 2026-12-26：「不要網頁的限制實在太多了」）。
3. 世界觀與角色外觀照 `.claude/skills/lunexia-adaptation`。正典沒寫或有衝突的，交給主人決定。
4. 美術的原圖由主人用 GPT 畫（主人 2026-12-26：「然後可以給我提示指令 我去用gpt畫圖給你」）。提示詞放 `docs/gpt-prompts/`，每次給主人都貼全文；畫回來的原圖放 `art_src/gpt/`，不改動；遊戲用的圖一律由 `tools/art/` 的腳本從原圖轉出來，成品不手改。
5. 不自己合併 PR，主人說可以合併才合併。
6. 不為了讓檢查通過而刪測試或放寬檢查。
7. 改完遊戲，回報之前先照 `.claude/skills/hd2d-verify` 驗證，並親眼看截圖。

開工前依序讀（只讀需要的部分）：
1. `docs/RULES.md`：開發規則、檔案放哪裡、怎麼測試
2. `docs/HANDOFF.md`：目前版本、待主人決定、待辦、已知問題
3. 依要做的事讀 `.claude/skills/` 裡的技能：畫面與場景素材讀 `hd2d-look`、像素角色讀 `hd2d-pixel-character`、驗證讀 `hd2d-verify`、打包讀 `godot-android-apk`、小說設定讀 `lunexia-adaptation`。要請主人畫圖時，先看 `docs/gpt-prompts/` 裡已經給過的提示詞與畫回來的結果
4. `docs/reference/INDEX.md`：從網路上蒐集、審查過的 Godot 參考資料，查做法時用

規則有衝突時，以主人（了白）在對話裡最新的明確指示為準，並在回報裡寫出衝突。
