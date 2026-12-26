extends Node3D
const Hd2d := preload("res://hd2d.gd")
# 拋棄式 spike：程式化搭一個小場景驗證 HD-2D 的繪圖功能。只是測試場景，不是遊戲的美術。
# 參數（放在 -- 後面）：--out=<png> 拍一張後結束；--nofx 關效果；--herox= --heroz= 主角位置；--zoom= 拉近；
# --alpha=blend、--bb=on、--nostretch 是故意換成錯誤設定，拍對照圖用。

var fx := true
var out_path := ""
var alpha_mode := "discard"
var bb_mode := "y"
var hero_z := 0.0
var hero_x := 0.3
var stretch := true
var cam_zoom := 1.0
var rng := RandomNumberGenerator.new()

func _ready() -> void:
	rng.seed = 7
	for a in OS.get_cmdline_user_args():
		if a == "--nofx":
			fx = false
		elif a.begins_with("--out="):
			out_path = a.substr(6)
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
	print("SPIKE renderer=%s driver=%s adapter=%s" % [
		RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name(),
		RenderingServer.get_video_adapter_name()])
	_build()
	if out_path != "":
		_shoot()

func _tex(w: int, h: int, f: Callable) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, f.call(x, y))
	return ImageTexture.create_from_image(img)

func _mat(tex: Texture2D, _tile: Vector2, rough := 1.0) -> StandardMaterial3D:
	return Hd2d.pixel_material(tex, rough)

func _noise_tex(base: Color, spread: float, w := 32, h := 32) -> ImageTexture:
	return _tex(w, h, func(_x, _y):
		var k := rng.randf_range(-spread, spread)
		return Color(base.r + k, base.g + k * 1.2, base.b + k * 0.6, 1.0))

func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	add_child(mi)
	return mi

func _build() -> void:
	# 地面：草與土路
	var grass := _noise_tex(Color(0.30, 0.52, 0.20), 0.07)
	var dirt := _noise_tex(Color(0.62, 0.47, 0.30), 0.05)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	ground.material_override = _mat(grass, Vector2(40, 40))
	add_child(ground)
	_box(Vector3(3.2, 0.06, 80), Vector3(0, 0.0, 0), _mat(dirt, Vector2(2, 40)))
	# 房子：白牆、深木樑、紅瓦或藍瓦
	var wall := _tex(32, 32, func(x, y):
		var beam: bool = (x % 16 == 0) or (y % 16 == 0) or (x == y % 32)
		return Color(0.20, 0.14, 0.10) if beam else Color(0.86, 0.82, 0.72))
	for i in 4:
		var px := -7.0 if i % 2 == 0 else 7.0
		var pz := -3.0 - 9.0 * float(i / 2)
		_box(Vector3(5, 3, 4), Vector3(px, 1.5, pz), _mat(wall, Vector2(5, 3)))
		var roof_col := Color(0.72, 0.22, 0.14) if i % 2 == 0 else Color(0.20, 0.28, 0.62)
		var roof := _tex(16, 16, func(x, y):
			var d: float = 0.75 if (y % 4 == 0 or (x + (y / 4) * 2) % 4 == 0) else 1.0
			return Color(roof_col.r * d, roof_col.g * d, roof_col.b * d))
		var rm := MeshInstance3D.new()
		var pr := PrismMesh.new()
		pr.size = Vector3(5.6, 2.2, 4.6)
		rm.mesh = pr
		rm.position = Vector3(px, 4.1, pz)
		rm.material_override = _mat(roof, Vector2(6, 3))
		add_child(rm)
		# 窗內的暖光，用來看泛光
		var lamp := StandardMaterial3D.new()
		lamp.emission_enabled = true
		lamp.emission = Color(1.0, 0.72, 0.35)
		lamp.emission_energy_multiplier = 3.5
		lamp.albedo_color = Color(1.0, 0.8, 0.5)
		_box(Vector3(0.9, 0.9, 0.08), Vector3(px - sign(px) * 1.0, 1.6, pz + 2.02), lamp)
	# 樹
	var leaf := _noise_tex(Color(0.20, 0.46, 0.16), 0.09, 16, 16)
	var bark := _noise_tex(Color(0.36, 0.25, 0.16), 0.05, 16, 16)
	for i in 16:
		var tx := rng.randf_range(-22, 22)
		var tz := rng.randf_range(-30, 8)
		if absf(tx) < 3.5 or (absf(absf(tx) - 7.0) < 3.6 and tz < 1.0 and tz > -16.0):
			continue
		var trunk := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.22; cm.bottom_radius = 0.3; cm.height = 2.2; cm.radial_segments = 8
		trunk.mesh = cm
		trunk.position = Vector3(tx, 1.1, tz)
		trunk.material_override = _mat(bark, Vector2(2, 3))
		add_child(trunk)
		for j in 3:
			var crown := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 1.5 - j * 0.3; sm.height = 2.4 - j * 0.4; sm.radial_segments = 10; sm.rings = 6
			crown.mesh = sm
			crown.position = Vector3(tx + rng.randf_range(-0.4, 0.4), 2.6 + j * 0.8, tz + rng.randf_range(-0.4, 0.4))
			crown.material_override = _mat(leaf, Vector2(6, 4))
			add_child(crown)
	# 花：小小的發色方塊
	for i in 220:
		var fx_ := rng.randf_range(-16, 16)
		if absf(fx_) < 2.0:
			continue
		var cols := [Color(0.95, 0.25, 0.2), Color(0.98, 0.85, 0.25), Color(0.95, 0.95, 0.98), Color(0.45, 0.5, 0.95)]
		var fm := StandardMaterial3D.new()
		fm.albedo_color = cols[i % 4]
		_box(Vector3(0.14, 0.14, 0.14), Vector3(fx_, 0.07, rng.randf_range(-22, 9)), fm)
	# 光與環境
	add_child(Hd2d.make_sun())
	var we := WorldEnvironment.new()
	we.environment = Hd2d.make_environment(fx)
	add_child(we)
	# 鏡頭：長焦、俯視，跟著主角
	var cam := Camera3D.new()
	add_child(cam)
	Hd2d.setup_camera(cam, Vector3(hero_x, 0, hero_z), fx, cam_zoom)
	# 像素角色：鏡頭擺好之後才設定，因為要讀鏡頭的俯角
	var hero := Sprite3D.new()
	hero.texture = _hero_tex()
	hero.position = Vector3(hero_x, 0.03, hero_z)
	add_child(hero)
	Hd2d.setup_sprite(hero, cam, hero.texture.get_width())
	# 以下只給對照圖用：故意換成錯誤的設定
	if alpha_mode == "blend":
		hero.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	if bb_mode == "on":
		hero.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	if not stretch:
		hero.scale.y = 1.0

func _hero_tex() -> ImageTexture:
	# 24×44 的暫代小人：銀白髮、深藍衣、紅圍巾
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

func _shoot() -> void:
	for i in 6:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_path)
	print("SPIKE saved %s %s" % [out_path, str(img.get_size())])
	get_tree().quit()
