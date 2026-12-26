---
name: hd2d-look
description: Use when 在 Godot 4.8 做或改 HD-2D 畫面（像素角色站在 3D 場景）：加角色或 NPC 的 Sprite3D、AnimatedSprite3D，調鏡頭、景深、泛光、主光、霧、色調、場景貼圖；或出現這些症狀：角色沒有影子、角色靠牆時上半身不見、角色被壓扁、像素糊掉、畫面沒有前後模糊、燈和窗沒有光暈、整個畫面偏白偏淡、牆的側面貼圖被擠扁、看起來不像 HD-2D。
---

# HD-2D 畫面規格（Godot 4.8，Mobile 渲染器）

HD-2D 是六件事同時成立，少一件就不像：

1. 像素角色是 `Sprite3D`，最近點取樣
2. 3D 場景貼像素貼圖，全專案同一個密度（每公尺幾個像素）
3. 淺景深：主角清楚，前景和遠景模糊
4. 泛光：燈、窗、水面反光會暈開
5. 低角度的暖色主光加冷色環境光，所有東西（含角色）都有真的影子，暗部要夠深
6. 長焦俯視鏡頭

**設定都寫在這個技能附的 `hd2d.gd`，直接放進專案用（`src/render/hd2d.gd`），不要另外抄數值。** 它是 2026-12-26 在 Godot 4.8-stable、Mobile 渲染器實際跑過、拍過圖的程式，對照圖在 `evidence/`。之後以主人看過的截圖為準；改了數值就重拍對照圖並更新這份。標「未實測」的是從文件推得、還沒拍圖確認的。

## 專案設定

| 設定 | 值 | 原因 |
|---|---|---|
| `rendering/renderer/rendering_method` 與 `rendering_method.mobile` | `"mobile"` | Compatibility 沒有景深，泛光是簡化版 |
| 發布平台 | 只出安卓 APK | 網頁版只能用 Compatibility；主人 2026-12-26 決定不做網頁版 |
| `rendering/textures/vram_compression/import_etc2_astc` | `true` | 安卓匯出需要 |

## 搭一個畫面的順序

```gdscript
const Hd2d := preload("res://src/render/hd2d.gd")

add_child(Hd2d.make_sun())
var we := WorldEnvironment.new()
we.environment = Hd2d.make_environment()
add_child(we)

var cam := Camera3D.new()
add_child(cam)                                        # 先進場景樹
Hd2d.setup_camera(cam, hero_pos)                      # hero_pos 是主角腳底的位置

var hero := Sprite3D.new()
hero.texture = tex
hero.position = hero_pos + Vector3(0, 0.03, 0)        # 離地 0.03，腳才不會和地面搶深度
add_child(hero)
Hd2d.setup_sprite(hero, cam, tex.get_width())         # 一定在鏡頭擺好之後，它要讀鏡頭的俯角

wall.material_override = Hd2d.pixel_material(wall_tex) # 場景的每一種貼圖都走這個
```

鏡頭跟著主角移動時每幀呼叫 `Hd2d.follow_camera(cam, hero_pos)`，它只平移鏡頭。不要每幀呼叫 `setup_camera`，它每次都會重建景深設定。俯角有變（升降、拉近）就重新呼叫 `setup_camera`，再對每個角色呼叫 `Hd2d.restretch`。

## 像素角色：為什麼是這組設定

實測對照 `evidence/sprite3d_settings.png`：

| 格 | 設定 | 結果 |
|---|---|---|
| A | `hd2d.gd` 的設定，站在空地 | 正確：有影子，比例對 |
| B | `alpha_cut` 留預設（透明混合） | 沒有影子 |
| C | `BILLBOARD_FIXED_Y` 但沒有拉長 | 角色被壓扁，高度只剩 cos(俯角) 倍 |
| D | `BILLBOARD_ENABLED`，站在空地 | 看起來正常，所以很容易誤用 |
| E | `BILLBOARD_ENABLED`，站在牆前 0.2 公尺 | 上半身插進牆裡，只剩腰以下 |
| F | `hd2d.gd` 的設定，站在牆前 0.2 公尺 | 正確：整個人都在，影子落在牆上 |

- `BILLBOARD_ENABLED` 會讓精靈往後仰去正對鏡頭，頭頂比腳底退後「身高 × sin(俯角)」，一靠近牆、樹、櫃台就被吃掉。不要用。
- 直立的精靈從上往下看會變矮，所以 `scale.y` 乘 1/cos(俯角) 拉回來。圖本身不要預先拉長。
- 精靈圖只用全透明和全不透明的像素。半透明的邊會被硬邊去背切成鋸齒或消失。

## 鏡頭、景深、光：要知道的事

| 項目 | `hd2d.gd` 的值 | 說明 |
|---|---|---|
| 鏡頭 | 視角 26 度；在主角後上方高 9.5、後退 13；看向主角腳上方 0.9 公尺 | 俯角約 33 度，距離約 15.6 公尺 |
| 景深 | 近：距離減 2.1 以內開始模糊；遠：距離加 3.4 以外開始模糊；強度 0.13 | 「距離」是鏡頭到注視點，程式會自己算 |
| 泛光 | 強度 0.9、門檻 1.0、`glow_bloom` 0.04 | `glow_bloom` 調高會讓整個畫面蒙一層白 |
| 發光體 | `emission_energy_multiplier` 3.5 | 超過門檻才會暈開 |
| 主光 | 暖橘 `(1.0, 0.78, 0.52)`，能量 2.3，`rotation_degrees (-32, -48, 0)` | 低角度，影子長 |
| 環境光 | 冷色 `(0.50, 0.55, 0.78)`，能量 0.40 | 再高陰影就不夠深，畫面變平 |
| 色調 | Filmic；飽和 1.30、對比 1.15；霧 0.002 | ACES 會過曝，AgX 偏悶（都拍過） |

- **前景要放東西。** 鏡頭和主角之間沒有樹冠、屋簷、旗子、柵欄時，近處的模糊完全看不出來，畫面就少了一半 HD-2D 的感覺。
- 俯角維持在 25 到 35 度。俯角越大角色要拉得越長（45 度是 1.41 倍），影子也跟著失真。
- 開關效果的整體差別看 `evidence/fx_on.png` 與 `evidence/fx_off.png`。

## 場景貼圖

- 一律用 `Hd2d.pixel_material(貼圖)`。它用世界座標三向投影，物體不管多大、哪一面，貼圖都是每公尺 32 個像素。
- 不要對 `BoxMesh` 直接設 `uv1_scale` 來平鋪：它的六個面共用一張展開圖，正面和側面的像素會一大一小（拍過，側面被擠成細線）。
- 貼圖的圖樣會對齊世界座標的整數公尺。門框、樑柱這種要對齊物體邊緣的，物體的位置與尺寸取 1/32 公尺的倍數。
- 用 PNG 檔當貼圖時的匯入設定（未實測）：`compress/mode=0`（無失真）、`detect_3d/compress_to=0`（不要因為用在 3D 就自動改成有損壓縮）；角色精靈另外 `mipmaps/generate=false`。第一次用 PNG 時拍圖確認，再把「未實測」拿掉。

## 3D 解析度不要低於 100%

`scaling_3d_scale` 調到 1 以下，3D 畫面是用線性內插放大回螢幕的，像素角色和貼圖的方塊邊緣會跟著糊掉。2026-12-26 在 1280×576 拍過：75% 看得出變糊，50% 整個糊成一團。手機螢幕的解析度高很多，實際有多糊還沒在實機上看過。要靠它省效能之前，先請主人在實機上看角色還清不清楚。

## Mobile 渲染器沒有的東西

沒有 SSAO、SSR、SSIL、SDFGI、VoxelGI、體積霧、TAA、FSR、自動曝光（出處是 `docs/reference/godotprompter/rendering-pipeline`，未逐項實測）。

| 想要 | 改用 |
|---|---|
| 物體接地的暗角 | 貼地的假陰影片，或把暗角畫進貼圖 |
| 水面反射 | 著色器裡的假反射（天空色加波紋位移） |
| 光束、濃霧 | 半透明面片加捲動貼圖；深度霧與高度霧是有的 |
| 很多盞燈 | 每個物體最多吃 8 盞點光加 8 盞聚光；多的用發光材質加泛光代替 |

## 常見錯誤

| 症狀 | 原因 |
|---|---|
| 角色沒影子 | `alpha_cut` 不是 `ALPHA_CUT_DISCARD` |
| 角色靠牆時上半身不見 | 用了 `BILLBOARD_ENABLED` |
| 角色矮胖 | 沒呼叫 `setup_sprite` 或 `restretch`；或在鏡頭擺好之前就呼叫 |
| 像素糊 | `texture_filter` 不是 NEAREST；貼圖匯入時被壓縮；或 3D 解析度調到 100% 以下 |
| 整個畫面沒有前後模糊 | 渲染器不是 Mobile；或手機不支援 Vulkan，Godot 退回了 OpenGL |
| 只有遠景模糊、近景沒有 | 鏡頭和主角之間沒有前景物件 |
| 窗戶、燈不會暈開 | 發光強度沒超過泛光門檻 |
| 畫面偏白、偏淡、對比低 | 霧太濃、環境光太亮或 `glow_bloom` 太高 |
| 角色和場景的像素一大一小，或牆的側面被擠扁 | 場景材質沒走 `pixel_material` |

手機不支援 Vulkan 時畫面會少掉景深，而且不會報錯。遊戲要在設定頁顯示 `RenderingServer.get_current_rendering_method()`，實機驗收時請主人看一眼。

## 改完之後

照 `hd2d-verify` 拍圖並親眼看。和畫面有關的修改，沒有截圖就不算完成。
