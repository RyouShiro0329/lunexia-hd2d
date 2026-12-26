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

**設定都寫在這個技能附的兩個檔：`hd2d.gd` 與 `hd2d_sprite.gdshader`。兩個一起放進專案的同一個資料夾（`src/render/`）直接用，不要另外抄數值。** 它們是 2026-12-26 在 Godot 4.8-stable、Mobile 渲染器實際跑過、拍過圖的程式，對照圖在 `evidence/`。之後以主人看過的截圖為準；改了數值就重拍對照圖並更新這份。標「未實測」的是從文件推得、還沒拍圖確認的。

## 專案設定

| 設定 | 值 | 原因 |
|---|---|---|
| `rendering/renderer/rendering_method` 與 `rendering_method.mobile` | `"mobile"` | Compatibility 沒有景深，泛光是簡化版 |
| 發布平台 | 只出安卓 APK | 網頁版只能用 Compatibility；主人 2026-12-26 決定不做網頁版 |
| `rendering/textures/vram_compression/import_etc2_astc` | `true` | 安卓匯出需要 |
| `[importer_defaults]` 的 `texture`（寫法見下） | 不壓縮、不產生縮小版、不因為用在 3D 就改成有損壓縮 | 像素圖一被壓縮或縮小就糊。設成預設值，之後放進來的 PNG 不用逐張改 |

```ini
[importer_defaults]
texture={
"compress/mode": 0,
"detect_3d/compress_to": 0,
"mipmaps/generate": false
}
```

這一段要在放進第一張 PNG 之前就寫好。已經匯入過的圖不會跟著變，要去改那張圖旁邊的 `.import`。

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

實測對照 `evidence/sprite3d_settings.png`（用引擎內建的材質拍的；現在的角色著色器擺放方式相同）：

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

## 像素角色怎麼吃光

`setup_sprite` 會替 `Sprite3D` 換上 `hd2d_sprite.gdshader`。位置、去背、面向鏡頭的做法和內建材質相同（兩者拍出來的輪廓沒有差別），只改吃光的方式。對照 `evidence/sprite_light.png`，由左到右：

| 格 | 設定 | 結果 |
|---|---|---|
| 1 | 內建材質，站在陽光下 | 暖色主光把銀白髮染成米灰色、深藍衣染成灰紫色 |
| 2 | 角色著色器，站在陽光下 | 銀髮和藍衣留住了，仍帶一點暖色 |
| 3 | 內建材質，站在影子裡 | 冷色環境光把整個人染藍，皮膚發紫 |
| 4 | 角色著色器，站在影子裡 | 明顯變暗，但顏色還認得出來 |

| 著色器的參數 | 值 | 作用 |
|---|---|---|
| `light_desat` | 0.6 | 燈光的顏色去掉六成，只有四成染到角色身上 |
| `light_gain` | 0.62 | 直射光的強度。不看精靈那片板子朝哪邊，所以鏡頭或太陽轉向時角色不會忽明忽暗 |
| `ambient_keep` | 0.35 | 環境光只吃三成半 |
| `fill` | 0.1 | 不帶顏色的補光，補回少吃的環境光 |

- 掛上著色器之後，`alpha_cut`、`billboard`、`shaded`、`texture_filter` 這幾個屬性不再影響畫面，改由著色器負責。`pixel_size`、`offset`、`scale`、`cast_shadow` 照常有效。
- 換方向、換動作時照常寫 `spr.texture = 新的圖`，著色器裡的圖會跟著換。
- 目前只支援 `Sprite3D`。`AnimatedSprite3D` 還沒做，會照內建的方式吃光；要用之前先補上並重拍這張對照圖。
- 四個值是在黃昏的戶外調的。夜晚、室內這種光很不一樣的場景還沒拍過，換場景時要再看一次角色的顏色。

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
- 角色精靈用 PNG 檔：2026-12-26 拍過，照〈專案設定〉的匯入預設值，放大看每個像素都是清楚的方塊。
- 場景貼圖用 PNG 檔還沒試過（未實測），遠處要不要產生縮小版也還沒定。第一次用的時候拍圖確認，再回來改這一條。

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
| 角色沒影子 | 沒呼叫 `setup_sprite`（內建材質預設的透明混合不會投影）；或 `cast_shadow` 被關掉 |
| 角色靠牆時上半身不見 | 用了 `BILLBOARD_ENABLED`，或自己寫的材質讓精靈整片正對鏡頭 |
| 角色的白色、藍色被染成米灰、灰紫，走進影子整個發藍 | 沒掛上角色著色器：沒呼叫 `setup_sprite`，或用的是 `AnimatedSprite3D` |
| 載入時說找不到 `hd2d_sprite.gdshader` | 兩個檔沒有放在同一個資料夾 |
| 角色矮胖 | 沒呼叫 `setup_sprite` 或 `restretch`；或在鏡頭擺好之前就呼叫 |
| 像素糊 | 貼圖匯入時被壓縮（看那張圖的 `.import` 是不是 `detect_3d/compress_to=0`）；3D 解析度調到 100% 以下；或自己寫的材質沒用最近點取樣 |
| 整個畫面沒有前後模糊 | 渲染器不是 Mobile；或手機不支援 Vulkan，Godot 退回了 OpenGL |
| 只有遠景模糊、近景沒有 | 鏡頭和主角之間沒有前景物件 |
| 窗戶、燈不會暈開 | 發光強度沒超過泛光門檻 |
| 畫面偏白、偏淡、對比低 | 霧太濃、環境光太亮或 `glow_bloom` 太高 |
| 角色和場景的像素一大一小，或牆的側面被擠扁 | 場景材質沒走 `pixel_material` |

手機不支援 Vulkan 時畫面會少掉景深，而且不會報錯。遊戲要在設定頁顯示 `RenderingServer.get_current_rendering_method()`，實機驗收時請主人看一眼。

## 改完之後

照 `hd2d-verify` 拍圖並親眼看。和畫面有關的修改，沒有截圖就不算完成。
