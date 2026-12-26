extends Node3D
const Hd2d := preload("res://hd2d.gd")
const Hud := preload("res://hud.gd")
const Town := preload("res://town.gd")
# 拋棄式 spike：程式化搭一個小場景，驗證 HD-2D 的繪圖功能，並當成手機測試版（看手機跑不跑得動、量幀數）。
# 只是測試場景：房子、樹、主角都是暫代的方塊與色塊，不是遊戲的美術。
# 操作：按住畫面拖曳移動主角；右上角切換效果、切換 3D 解析度、跑效能測試。
# 參數（放在 -- 後面）：
#   --out=<png>      拍一張後結束。沒給就正常跑，不會自己結束
#   --shot=walk      拍圖前先送假的手指拖曳，讓主角往右上走 1.5 秒
#   --shot=bench     拍圖前先跑完效能測試；--benchsec=<秒> 每一組量幾秒（預設 3）
#   --shot=tap:<n>   拍圖前先用假的手指按右上角第 n 顆鈕（從 0 數：效果、解析度、鏡頭、效能測試、收起介面），確認按鈕按得到、接對功能
#   --shot=tour      錄影用，不用給 --out：主角往下、右、上、左各走一段後結束。搭配引擎的 --write-movie
#   --nofx 關效果；--scale=<0|1|2> 3D 解析度用第幾檔；--nohud 不顯示介面
#   --herox= --heroz= 主角位置；--zoom= 拉近；--far=<0|1|2> 鏡頭遠近用第幾檔（近、中、遠）
#   --scene=old      改用最早那個方塊房子的測試場景。沒給就是小鎮試作場景（town.gd）
#   --hero=<名稱>    主角用哪一組像素圖（assets/sprites/<名稱>_front.png 等四張，
#                    走路是 <名稱>_walk_<方向>_<0 起算的格數>.png）。沒給就是了白；none 是程式裡的暫代小人
#   --ppm=<數字>     舊場景的貼圖和主角改成每公尺幾個像素。拍對照圖用
#   --spritelight=builtin        主角改回 Sprite3D 內建的吃光方式，拍對照圖用
#   --spritelight=<去色>,<強度>,<環境光幾成>,<補光>   試不同的吃光數值（後面的可以省略），定案後寫回 hd2d_sprite.gdshader
#   --alpha=blend、--bb=on、--nostretch 是故意換成錯誤設定，拍對照圖用

signal bench_done

const SPEED := 2.4                            # 主角每秒走幾公尺
const STEP_LEN := 0.7                         # 走路圖裡一步跨多遠（公尺）。走路動作照走過的距離換格，腳才不會滑
const OLD_PPM := 32.0                         # 舊的方塊場景與暫代小人是照每公尺 32 個像素畫的
const HERO_PPM := {"none": OLD_PPM}           # 這組圖是照每公尺幾個像素畫的。沒列的就照 hd2d.gd 的密度
const DEAD_ZONE := 0.15                       # 搖桿推不到這個程度不算
const HERO_RADIUS := 0.35                     # 主角佔地的半徑，擋牆用
const WALK_AREA := Rect2(-20, -28, 40, 35)    # 主角能走的範圍：x 從 -20 到 20，z 從 -28 到 7
const SCALES := [1.0, 0.75, 0.5]              # 3D 解析度的三檔
const FARS := [1.0, 1.25, 1.5]                # 鏡頭遠近的三檔：沿視線退後幾倍。主角約佔畫面高度的 27%、22%、18%
const FAR_NAMES := ["近", "中", "遠"]
const BENCH := [[0, true], [1, true], [2, true], [0, false]]   # 效能測試的四組：SCALES 的第幾檔、效果開關
const BENCH_WARMUP := 0.5                     # 每組切換設定後先等這麼久再量（秒）

var fx := true
var out_path := ""
var shot := ""
var show_hud := true
var bench_sec := 3.0
var alpha_mode := "discard"
var bb_mode := "y"
var hero_z := 0.0
var hero_x := 0.3
var stretch := true
var cam_zoom := 1.0
var far_i := 0                                # 目前是 FARS 的第幾檔
var hero_style := "ryohaku"                   # none 是暫代小人
var scene_name := "town"
var walk_area := WALK_AREA                    # 主角能走的範圍，小鎮場景會換成自己的
var ppm := OLD_PPM
var sprite_light := ""                        # 空的就照 hd2d.gd 的設定
var rng := RandomNumberGenerator.new()

var hero: Sprite3D
var hero_tex := {}                            # 主角四個方向站著的圖：front、back、left、right
var hero_walk := {}                           # 主角各方向走路的圖：方向 → 一個循環的每一格。沒畫的方向就沒有
var facing := "front"
var walk_dist := 0.0                          # 這一趟走了多遠，用來決定走路播到第幾格
var ppm_given := false
var cam: Camera3D
var we: WorldEnvironment
var hud: Hud
var blocks: Array[Rect2] = []                 # 房子佔的地（x 與 z），已往外擴主角的半徑
var trunks: Array[Vector2] = []               # 樹幹的位置（x 與 z）
var scale_i := 0                              # 目前是 SCALES 的第幾檔
var stick_id := -1                            # 當搖桿的那根手指，-1 是沒有
var stick_origin := Vector2.ZERO
var stick := Vector2.ZERO                     # 搖桿的方向與力道，長度 0 到 1
var walk_t := 0.0
var bench_i := -1                             # 正在量 BENCH 的第幾組，-1 是沒在測
var bench_rows: Array = []
var bench_restore: Array = []                 # 測試前的設定，測完還原
var bench_from := 0                           # 以下是量測中的累計，時間單位是微秒
var bench_last := 0
var bench_frames := -1                        # -1 表示還在等畫面穩定
var bench_worst := 0.0
var bench_ms := Vector2.ZERO


func _ready() -> void:
	rng.seed = 7
	for a in OS.get_cmdline_user_args():
		if a == "--nofx":
			fx = false
		elif a == "--nohud":
			show_hud = false
		elif a.begins_with("--out="):
			out_path = a.substr(6)
		elif a.begins_with("--shot="):
			shot = a.substr(7)
		elif a.begins_with("--benchsec="):
			bench_sec = float(a.substr(11))
		elif a.begins_with("--scale="):
			scale_i = clampi(int(a.substr(8)), 0, SCALES.size() - 1)
		elif a.begins_with("--alpha="):
			alpha_mode = a.substr(8)
		elif a.begins_with("--bb="):
			bb_mode = a.substr(5)
		elif a.begins_with("--heroz="):
			hero_z = float(a.substr(8))
		elif a.begins_with("--herox="):
			hero_x = float(a.substr(8))
		elif a == "--nostretch":
			stretch = false
		elif a.begins_with("--zoom="):
			cam_zoom = float(a.substr(7))
		elif a.begins_with("--far="):
			far_i = clampi(int(a.substr(6)), 0, FARS.size() - 1)
		elif a.begins_with("--hero="):
			hero_style = a.substr(7)
		elif a.begins_with("--scene="):
			scene_name = a.substr(8)
		elif a.begins_with("--ppm="):
			ppm = float(a.substr(6))
			ppm_given = true
		elif a.begins_with("--spritelight="):
			sprite_light = a.substr(14)
	print("SPIKE renderer=%s driver=%s adapter=%s" % [
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_name()])
	_build()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	hud = Hud.new()
	hud.visible = show_hud
	add_child(hud)
	hud.fx_pressed.connect(func(): set_fx(not fx))
	hud.scale_pressed.connect(func(): set_scale3d((scale_i + 1) % SCALES.size()))
	hud.far_pressed.connect(func(): set_far((far_i + 1) % FARS.size()))
	hud.bench_pressed.connect(start_bench)
	set_scale3d(scale_i)
	if out_path != "":
		_shoot()
	elif shot == "tour":
		_tour()


func _tex(w: int, h: int, f: Callable) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, f.call(x, y))
	return ImageTexture.create_from_image(img)


func _noise_tex(base: Color, spread: float, w := 32, h := 32) -> ImageTexture:
	return _tex(w, h, func(_x, _y):
		var k := rng.randf_range(-spread, spread)
		return Color(base.r + k, base.g + k * 1.2, base.b + k * 0.6, 1.0))


## 舊場景的貼圖材質：照舊場景自己的密度鋪
func _pmat(tex: Texture2D) -> Material:
	return Hd2d.pixel_material(tex, ppm)


func _add_mesh(mesh: Mesh, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	add_child(mi)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	_add_mesh(bm, pos, mat)


func _build() -> void:
	# 光與環境
	add_child(Hd2d.make_sun())
	we = WorldEnvironment.new()
	we.environment = Hd2d.make_environment(fx)
	add_child(we)
	# 鏡頭：長焦、俯視，跟著主角。要比場景先擺好，場景裡立著的草木要讀鏡頭的俯角
	cam = Camera3D.new()
	add_child(cam)
	Hd2d.setup_camera(cam, Vector3(hero_x, 0, hero_z), fx, cam_zoom, FARS[far_i])
	if scene_name == "old":
		_build_old_scene()
	else:
		var town := Town.new()
		town.build(self, cam)
		for r in town.blocks:
			blocks.append(r.grow(HERO_RADIUS))
		trunks.append_array(town.posts)
		walk_area = town.area
	# 像素角色：鏡頭擺好之後才設定，因為要讀鏡頭的俯角
	if hero_style == "none":
		hero_tex["front"] = _hero_tex()
	else:
		for f in ["front", "back", "left", "right"]:             # 還沒畫的方向就先用正面頂著
			var path := "res://assets/sprites/%s_%s.png" % [hero_style, f]
			if ResourceLoader.exists(path):
				hero_tex[f] = load(path)
			else:
				push_error("主角的圖少了這個方向：" + path)
			var frames: Array[Texture2D] = []
			while ResourceLoader.exists("res://assets/sprites/%s_walk_%s_%d.png" % [hero_style, f, frames.size()]):
				frames.append(load("res://assets/sprites/%s_walk_%s_%d.png" % [hero_style, f, frames.size()]))
			if frames.size() > 0:
				hero_walk[f] = frames
	hero = Sprite3D.new()
	hero.texture = hero_tex["front"]
	hero.position = Vector3(hero_x, 0.03, hero_z)
	add_child(hero)
	Hd2d.setup_sprite(hero, cam, hero.texture.get_width())
	hero.pixel_size = 1.0 / (ppm if ppm_given else float(HERO_PPM.get(hero_style, Hd2d.PX_PER_M)))
	if sprite_light == "builtin":
		hero.material_override = null
	elif sprite_light != "":
		var names := ["light_desat", "light_gain", "ambient_keep", "fill"]
		for i in sprite_light.get_slice_count(","):
			hero.material_override.set_shader_parameter(names[i], float(sprite_light.get_slice(",", i)))
	# 以下只給對照圖用：故意換成錯誤的設定。這兩項是 Sprite3D 內建材質的屬性，所以要先拿掉角色專用的著色器
	if alpha_mode == "blend":
		hero.material_override = null
		hero.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	if bb_mode == "on":
		hero.material_override = null
		hero.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if not stretch:
		hero.scale.y = 1.0


## 最早的測試場景：方塊房子、土路、球形的樹。留著拍技能裡的對照圖用
func _build_old_scene() -> void:
	# 地面：草與土路
	var grass := _noise_tex(Color(0.30, 0.52, 0.20), 0.07)
	var dirt := _noise_tex(Color(0.62, 0.47, 0.30), 0.05)
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	_add_mesh(pm, Vector3.ZERO, _pmat(grass))
	_box(Vector3(3.2, 0.06, 80), Vector3(0, 0.0, 0), _pmat(dirt))
	# 房子：白牆、深木樑、紅瓦或藍瓦
	var wall := _tex(32, 32, func(x, y):
		var beam: bool = (x % 16 == 0) or (y % 16 == 0) or (x == y % 32)
		return Color(0.20, 0.14, 0.10) if beam else Color(0.86, 0.82, 0.72))
	for i in 4:
		var px := -7.0 if i % 2 == 0 else 7.0
		var pz := -3.0 - 9.0 * float(i / 2)
		_box(Vector3(5, 3, 4), Vector3(px, 1.5, pz), _pmat(wall))
		blocks.append(Rect2(px - 2.5, pz - 2.0, 5, 4).grow(HERO_RADIUS))
		var roof_col := Color(0.72, 0.22, 0.14) if i % 2 == 0 else Color(0.20, 0.28, 0.62)
		var roof := _tex(16, 16, func(x, y):
			var d: float = 0.75 if (y % 4 == 0 or (x + (y / 4) * 2) % 4 == 0) else 1.0
			return Color(roof_col.r * d, roof_col.g * d, roof_col.b * d))
		var pr := PrismMesh.new()
		pr.size = Vector3(5.6, 2.2, 4.6)
		_add_mesh(pr, Vector3(px, 4.1, pz), _pmat(roof))
		# 窗內的暖光，用來看泛光
		var lamp := StandardMaterial3D.new()
		lamp.emission_enabled = true
		lamp.emission = Color(1.0, 0.72, 0.35)
		lamp.emission_energy_multiplier = 3.5
		lamp.albedo_color = Color(1.0, 0.8, 0.5)
		_box(Vector3(0.9, 0.9, 0.08), Vector3(px - sign(px) * 1.0, 1.6, pz + 2.02), lamp)
	# 樹
	var leaf := _pmat(_noise_tex(Color(0.20, 0.46, 0.16), 0.09, 16, 16))
	var bark := _pmat(_noise_tex(Color(0.36, 0.25, 0.16), 0.05, 16, 16))
	for i in 16:
		var tx := rng.randf_range(-22, 22)
		var tz := rng.randf_range(-30, 8)
		if absf(tx) < 3.5 or (absf(absf(tx) - 7.0) < 3.6 and tz < 1.0 and tz > -16.0):
			continue
		var cm := CylinderMesh.new()
		cm.top_radius = 0.22; cm.bottom_radius = 0.3; cm.height = 2.2; cm.radial_segments = 8
		_add_mesh(cm, Vector3(tx, 1.1, tz), bark)
		trunks.append(Vector2(tx, tz))
		for j in 3:
			var sm := SphereMesh.new()
			sm.radius = 1.5 - j * 0.3; sm.height = 2.4 - j * 0.4; sm.radial_segments = 10; sm.rings = 6
			_add_mesh(sm, Vector3(tx + rng.randf_range(-0.4, 0.4), 2.6 + j * 0.8, tz + rng.randf_range(-0.4, 0.4)), leaf)
	# 花：小小的發色方塊，共用一個模型和四種顏色的材質
	var flower := BoxMesh.new()
	flower.size = Vector3(0.14, 0.14, 0.14)
	var petals: Array[StandardMaterial3D] = []
	for c in [Color(0.95, 0.25, 0.2), Color(0.98, 0.85, 0.25), Color(0.95, 0.95, 0.98), Color(0.45, 0.5, 0.95)]:
		var fm := StandardMaterial3D.new()
		fm.albedo_color = c
		petals.append(fm)
	for i in 220:
		var fx_ := rng.randf_range(-16, 16)
		if absf(fx_) < 2.0:
			continue
		_add_mesh(flower, Vector3(fx_, 0.07, rng.randf_range(-22, 9)), petals[i % 4])


func _hero_tex() -> ImageTexture:
	# 24×31 的暫代小人：銀白髮、深藍衣、紅圍巾
	var rows := [
		"........hhhhhhhh........",
		"......hhhhhhhhhhhh......",
		".....hhhhhhhhhhhhhh.....",
		".....hhhhHhhhhHhhhh.....",
		"....hhhhhhhhhhhhhhhh....",
		"....hhhssssssssshhhh....",
		"....hhsssssssssssshh....",
		"....hhsseessssessshh....",
		"....hhsseessssessshh....",
		".....hsssssssssssh......",
		".....hhsssssssssshh.....",
		"......rrrrrrrrrrrr......",
		".....rrrrrrrrrrrrrr.....",
		"....bbrrrrrrrrrrrrbb....",
		"...bbbbbbbbbbbbbbbbbb...",
		"...bbbbbbbbbbbbbbbbbb...",
		"..bbbbBBbbbbbbbbBBbbbb..",
		"..bbbbBBbbbbbbbbBBbbbb..",
		"..ssbbBBbbbbbbbbBBbbss..",
		"..ssbbbbbbbbbbbbbbbbss..",
		"....bbbbbbkkkkbbbbbb....",
		"....bbbbbbbbbbbbbbbb....",
		"....bbbbbbbbbbbbbbbb....",
		"....BBbbbbbbbbbbbbBB....",
		"....BBbbbbbbbbbbbbBB....",
		".....bbbbbbbbbbbbbb.....",
		".....bbbbbb..bbbbbb.....",
		".....bbbbbb..bbbbbb.....",
		".....BBbbbb..bbbbBB.....",
		".....kkkkkk..kkkkkk.....",
		".....kkkkkk..kkkkkk.....",
	]
	var pal := {
		"h": Color(0.90, 0.92, 0.96), "H": Color(0.72, 0.76, 0.86),
		"s": Color(0.95, 0.80, 0.68), "e": Color(0.75, 0.12, 0.14),
		"r": Color(0.72, 0.16, 0.18), "b": Color(0.16, 0.20, 0.40),
		"B": Color(0.10, 0.13, 0.28), "k": Color(0.12, 0.10, 0.12),
	}
	var img := Image.create(24, rows.size(), false, Image.FORMAT_RGBA8)
	for y in rows.size():
		for x in 24:
			var c: String = rows[y][x]
			img.set_pixel(x, y, pal[c] if pal.has(c) else Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


# ---- 操作：按住畫面任何空白處拖曳，就是一支搖桿 ----

func _unhandled_input(ev: InputEvent) -> void:
	if bench_i >= 0:
		return
	if ev is InputEventScreenTouch:
		if ev.pressed and stick_id == -1:
			stick_id = ev.index
			stick_origin = ev.position
			stick = Vector2.ZERO
			hud.set_stick(true, stick_origin, stick)
		elif not ev.pressed and ev.index == stick_id:
			_release_stick()
	elif ev is InputEventScreenDrag and ev.index == stick_id:
		stick = ((ev.position - stick_origin) / Hud.STICK_RADIUS).limit_length(1.0)
		hud.set_stick(true, stick_origin, stick)


func _release_stick() -> void:
	stick_id = -1
	stick = Vector2.ZERO
	if hud:
		hud.set_stick(false)


func _notification(what: int) -> void:
	# 切到別的 App 時系統不一定會送「手指放開」，不處理的話主角會一直走
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_release_stick()


func _process(delta: float) -> void:
	if bench_i >= 0:
		_bench_tick()
	elif stick.length() > DEAD_ZONE:
		_walk(delta)
	elif walk_t > 0.0:
		walk_t = 0.0
		walk_dist = 0.0
		hero.position.y = 0.03
		hero.texture = hero_tex.get(facing, hero_tex["front"])


func _walk(delta: float) -> void:
	# 畫面的上方是世界的 -z。兩個方向分開試，撞到牆時還能沿著牆滑
	var step := Vector3(stick.x, 0, stick.y) * SPEED * delta
	var p := hero.position
	var stuck := _blocked(p.x, p.z)          # 起點就在障礙裡（用參數指定位置時）就不擋，讓他走得出來
	if stuck or not _blocked(p.x + step.x, p.z):
		p.x += step.x
	if stuck or not _blocked(p.x, p.z + step.z):
		p.z += step.z
	# 面向：左右推得比較多就看側面，否則往畫面上方走是背面、往下是正面
	facing = ("right" if stick.x > 0 else "left") if absf(stick.x) > absf(stick.y) else ("back" if stick.y < 0 else "front")
	walk_t += delta * stick.length()
	walk_dist += step.length()
	var frames: Array = hero_walk.get(facing, [])
	if frames.size() > 0:
		# 一個循環是兩步。從併腳的那一格開始播，起步才不會一下子跨很大
		hero.texture = frames[(int(walk_dist / STEP_LEN * frames.size() / 2.0) + 1) % frames.size()]
		p.y = 0.03
	else:
		hero.texture = hero_tex.get(facing, hero_tex["front"])
		p.y = 0.03 + absf(sin(walk_t * 11.0)) * 0.05     # 這個方向還沒有走路圖：小小地上下顛
	hero.position = p
	Hd2d.follow_camera(cam, Vector3(p.x, 0, p.z))


func _blocked(x: float, z: float) -> bool:
	var p := Vector2(x, z)
	if not walk_area.has_point(p):
		return true
	for r in blocks:
		if r.has_point(p):
			return true
	for t in trunks:
		if p.distance_to(t) < 0.3 + HERO_RADIUS:
			return true
	return false


# ---- 切換設定 ----

func set_fx(on: bool) -> void:
	fx = on
	we.environment = Hd2d.make_environment(fx)
	Hd2d.setup_camera(cam, Vector3(hero.position.x, 0, hero.position.z), fx, cam_zoom, FARS[far_i])
	hud.set_state(fx, SCALES[scale_i], FAR_NAMES[far_i])


func set_scale3d(i: int) -> void:
	scale_i = i
	get_viewport().scaling_3d_scale = SCALES[i]
	hud.set_state(fx, SCALES[i], FAR_NAMES[far_i])


## 鏡頭遠近：沿視線前後移動，俯角不變
func set_far(i: int) -> void:
	far_i = i
	Hd2d.setup_camera(cam, Vector3(hero.position.x, 0, hero.position.z), fx, cam_zoom, FARS[far_i])
	hud.set_state(fx, SCALES[scale_i], FAR_NAMES[far_i])


# ---- 效能測試：四組設定各量幾秒，量完列成一張表 ----
# 用真實時間量，不受 --fixed-fps 影響。手機開著垂直同步，幀數最高就是螢幕的更新率，
# 所以另外記繪圖耗時，才看得出還有多少餘裕。

func start_bench() -> void:
	if bench_i >= 0:
		return
	_release_stick()
	bench_rows.clear()
	bench_restore = [scale_i, fx]
	_bench_begin(0)


func _bench_begin(i: int) -> void:
	bench_i = i
	set_scale3d(BENCH[i][0])
	set_fx(BENCH[i][1])
	bench_from = Time.get_ticks_usec()
	bench_frames = -1
	hud.show_progress(i, BENCH.size())


func _bench_tick() -> void:
	var now := Time.get_ticks_usec()
	if bench_frames < 0:
		if now - bench_from >= BENCH_WARMUP * 1e6:
			bench_from = now
			bench_last = now
			bench_frames = 0
			bench_worst = 0.0
			bench_ms = Vector2.ZERO
		return
	bench_frames += 1
	bench_worst = maxf(bench_worst, (now - bench_last) / 1000.0)
	bench_last = now
	bench_ms += Hud.render_ms(get_viewport().get_viewport_rid())
	var sec := (now - bench_from) / 1e6
	if sec < bench_sec:
		return
	bench_rows.append({
		"label": Hud.state_text(fx, SCALES[scale_i]),
		"fps": bench_frames / sec, "worst": bench_worst,
		"cpu": bench_ms.x / bench_frames, "gpu": bench_ms.y / bench_frames})
	if bench_i + 1 < BENCH.size():
		_bench_begin(bench_i + 1)
		return
	bench_i = -1
	set_scale3d(bench_restore[0])
	set_fx(bench_restore[1])
	hud.show_result(bench_rows)
	bench_done.emit()


# ---- 拍圖（雲端檢查用）----

func _shoot() -> void:
	await _frames(6)
	if shot == "walk":
		_send_touch(Vector2(300, 400), true)
		await _frames(1)
		_send_drag(Vector2(370, 360))
		await _frames(45)
	elif shot == "bench":
		start_bench()
		await bench_done
		await _frames(3)
	elif shot.begins_with("tap:"):
		var at := hud.button_center(int(shot.substr(4)))
		_send_touch(at, true)
		await _frames(2)
		_send_touch(at, false)
		await _frames(4)
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_path)
	print("SPIKE saved %s %s hero=%s" % [out_path, str(img.get_size()), str(hero.position)])
	get_tree().quit()


## 錄影用：四個方向各走一段，走路動作都看得到
func _tour() -> void:
	await _frames(20)
	var origin := Vector2(300, 400)
	_send_touch(origin, true)
	for dir in [Vector2.DOWN, Vector2.RIGHT, Vector2.UP, Vector2.LEFT, Vector2.DOWN]:
		_send_drag(origin + dir * Hud.STICK_RADIUS)
		await _frames(36)
	_send_touch(origin, false)
	await _frames(25)
	print("SPIKE tour done")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _send_touch(pos: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = down
	Input.parse_input_event(ev)


func _send_drag(pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = 0
	ev.position = pos
	Input.parse_input_event(ev)
