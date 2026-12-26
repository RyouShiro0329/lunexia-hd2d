extends RefCounted
## 小鎮試作場景：阿爾比昂平民城鎮的一角（木骨灰泥民居、石板路、井、攤子）。
## 貼圖由 tools/art/town_textures.py 產生，放在 assets/town/。房子的寬、高、深從圖的尺寸讀出來。
## 只是試作：用來看 HD-2D 的畫面做不做得出來，不是遊戲的正式地圖。
## 座標：x 往東、z 往南（朝鏡頭）。大街沿東西向，房子在大街北側，正面朝南。

const Hd2d := preload("res://hd2d.gd")
const DIR := "res://assets/town/"
const PPM := 32.0

var area := Rect2(-24, -12.5, 48, 15.2)   # 主角能走的範圍（x 與 z）
var blocks: Array[Rect2] = []             # 主角不能走進去的範圍，還沒往外擴主角的半徑
var posts: Array[Vector2] = []            # 細的障礙物：樹幹、燈柱、木桶
var root: Node3D
var cam: Camera3D
var _mats := {}
var _rng := RandomNumberGenerator.new()


func build(p_root: Node3D, p_cam: Camera3D) -> void:
	root = p_root
	cam = p_cam
	_rng.seed = 11
	_ground()
	_house("b", -17.5, -3.0, "blue")
	_house("a", -9.5, -3.0, "red")
	_house("c", 11.5, -3.0, "red")
	_house("a", 21.5, -3.0, "blue")
	_house("b", -7.5, -9.5, "red")          # 廣場西側、後排
	_house("c", 12.0, -11.0, "blue")
	_well(1.0, -8.0)
	_stall(3.6, -4.4)
	_props()
	_plants()


# ---- 材質 ----

func _tex(name: String) -> Texture2D:
	return load(DIR + name + ".png")


## 可以重複鋪的貼圖（地面、石牆、木頭）：照世界座標鋪，每公尺 32 個像素
func _tile(name: String) -> Material:
	if not _mats.has(name):
		_mats[name] = Hd2d.pixel_material(_tex(name), PPM)
	return _mats[name]


## 一面一張的貼圖（房子的牆面）：整張圖剛好貼滿一個面。同名加 _e 的圖是會發光的部分（亮著的窗）
func _face(name: String, cutout := false) -> Material:
	var key := "face:" + name
	if not _mats.has(key) and not cutout:
		var glow: Texture2D = _tex(name + "_e") if ResourceLoader.exists(DIR + name + "_e.png") else null
		_mats[key] = Hd2d.face_material(_tex(name), glow)
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_texture = _tex(name)
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		m.roughness = 1.0
		if cutout:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		if ResourceLoader.exists(DIR + name + "_e.png"):
			m.emission_enabled = true
			m.emission_texture = _tex(name + "_e")
			m.emission_energy_multiplier = 3.5
		_mats[key] = m
	return _mats[key]


func _flat(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 1.0
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


# ---- 模型 ----

func _mesh(mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	(parent if parent else root).add_child(mi)
	return mi


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(b, pos, mat, rot, parent)


func _quad(size: Vector2, pos: Vector3, mat: Material, rot := Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	return _mesh(q, pos, mat, rot, parent)


func _tube(radius: float, height: float, pos: Vector3, mat: Material, sides := 10) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = sides
	c.rings = 1
	return _mesh(c, pos, mat)


# ---- 地面 ----

func _patch(r: Rect2, name: String) -> void:
	var p := PlaneMesh.new()
	p.size = r.size
	_mesh(p, Vector3(r.position.x + r.size.x / 2.0, 0, r.position.y + r.size.y / 2.0), _tile(name))


func _ground() -> void:
	_patch(Rect2(-40, -2.5, 80, 5), "cobble")              # 大街
	_patch(Rect2(-4, -13, 10, 10.5), "cobble")             # 廣場
	_patch(Rect2(-40, -40, 36, 37.5), "grass")
	_patch(Rect2(6, -40, 34, 37.5), "grass")
	_patch(Rect2(-4, -40, 10, 27), "grass")
	_patch(Rect2(-40, 2.5, 80, 14), "grass")
	# 大街南側的矮石牆，中間留缺口
	for seg in [[-22.0, -9.0], [-5.0, 6.0], [10.0, 22.0]]:
		var len: float = seg[1] - seg[0]
		_box(Vector3(len, 0.75, 0.5), Vector3(seg[0] + len / 2.0, 0.375, 3.25), _tile("stone"))
		blocks.append(Rect2(seg[0], 3.0, len, 0.5))


# ---- 房子 ----

func _house(key: String, cx: float, front_z: float, roof: String) -> void:
	var w := _tex("house_%s_front" % key).get_width() / PPM
	var h := _tex("house_%s_front" % key).get_height() / PPM
	var d := _tex("house_%s_side" % key).get_width() / PPM
	var rh := _tex("house_%s_gable" % key).get_height() / PPM
	var cz := front_z - d / 2.0
	_box(Vector3(w - 0.04, h, d - 0.04), Vector3(cx, h / 2.0, cz), _tile("plaster"))     # 牆體：擋光、擋視線
	_quad(Vector2(w, h), Vector3(cx, h / 2.0, front_z), _face("house_%s_front" % key))
	for s in [-1.0, 1.0]:                                   # 東西兩面的牆與山牆
		var rot := Vector3(0, s * PI / 2.0, 0)
		_quad(Vector2(d, h), Vector3(cx + s * w / 2.0, h / 2.0, cz), _face("house_%s_side" % key), rot)
		_quad(Vector2(d, rh), Vector3(cx + s * w / 2.0, h + rh / 2.0, cz), _face("house_%s_gable" % key, true), rot)
	# 屋頂：屋脊沿東西向，南北各一片斜面，比牆多伸出一截
	var over_x := 0.45
	var over_z := 0.5
	var pitch := atan2(rh, d / 2.0)
	var run := d / 2.0 + over_z
	var slope := run / cos(pitch)
	var tiles := _tex("roof_" + roof)
	var tm := StandardMaterial3D.new()
	tm.albedo_texture = tiles
	tm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	tm.roughness = 1.0
	tm.uv1_scale = Vector3((w + over_x * 2.0) * PPM / tiles.get_width(), slope * PPM / tiles.get_height(), 1)
	var dark := _flat(Color(0.16, 0.11, 0.08))
	for s in [0.0, PI]:
		var pivot := Node3D.new()                           # 原點在屋脊中央；轉半圈就是另一面
		pivot.position = Vector3(cx, h + rh, cz)
		pivot.rotation.y = s
		root.add_child(pivot)
		var mid := Vector3(0, -run * tan(pitch) / 2.0, run / 2.0)
		var tilt := Vector3(pitch - PI / 2.0, 0, 0)
		_quad(Vector2(w + over_x * 2.0, slope), mid, tm, tilt, pivot)
		var normal := Vector3(0, cos(pitch), sin(pitch))
		_box(Vector3(w + over_x * 2.0, slope, 0.14), mid - normal * 0.08, dark, tilt, pivot)   # 屋頂的厚度
	_box(Vector3(w + over_x * 2.0 + 0.1, 0.2, 0.3), Vector3(cx, h + rh + 0.02, cz), dark)       # 屋脊
	_box(Vector3(0.64, 1.5, 0.64), Vector3(cx + w * 0.26, h + rh * 0.72, cz - d * 0.14), _tile("stone"))   # 煙囪
	blocks.append(Rect2(cx - w / 2.0, cz - d / 2.0, w, d))


# ---- 廣場上的東西 ----

func _well(x: float, z: float) -> void:
	_tube(0.9, 0.8, Vector3(x, 0.4, z), _tile("stone"), 12)
	_tube(0.68, 0.04, Vector3(x, 0.79, z), _flat(Color(0.10, 0.16, 0.26)), 12)             # 井裡的水
	for s in [-1.0, 1.0]:
		_box(Vector3(0.16, 2.0, 0.16), Vector3(x + s * 0.82, 1.0, z), _tile("planks"))
	_box(Vector3(2.0, 0.14, 0.16), Vector3(x, 1.9, z), _tile("planks"))
	var cover := _tile("roof_blue")
	for s in [-1.0, 1.0]:                                   # 小屋頂：兩片斜板
		_box(Vector3(2.3, 0.08, 0.9), Vector3(x, 2.25, z + s * 0.36), cover, Vector3(s * 0.6, 0, 0))
	blocks.append(Rect2(x - 0.9, z - 0.9, 1.8, 1.8))


func _stall(x: float, z: float) -> void:
	_box(Vector3(2.8, 0.85, 1.0), Vector3(x, 0.425, z), _tile("planks"))                    # 攤桌
	for i in 4:                                             # 四根柱子
		var px := x + (-1.35 if i % 2 == 0 else 1.35)
		var pz := z + (-0.45 if i < 2 else 0.45)
		_box(Vector3(0.1, 2.3 if i < 2 else 1.9, 0.1), Vector3(px, 1.15 if i < 2 else 0.95, pz), _tile("planks"))
	var cloth := _tex("awning")
	var size := Vector2(cloth.get_width() / PPM, cloth.get_height() / PPM)
	_quad(size, Vector3(x, 2.1, z + 0.1), _face("awning", true), Vector3(-1.15, 0, 0))      # 遮陽布：後高前低
	var goods := [Color(0.78, 0.16, 0.14), Color(0.92, 0.62, 0.16), Color(0.36, 0.56, 0.22)]
	for i in 3:                                             # 桌上的三箱貨
		_box(Vector3(0.7, 0.22, 0.6), Vector3(x - 0.9 + i * 0.9, 0.96, z), _tile("planks"))
		_box(Vector3(0.58, 0.1, 0.48), Vector3(x - 0.9 + i * 0.9, 1.1, z), _flat(goods[i]))
	blocks.append(Rect2(x - 1.4, z - 0.5, 2.8, 1.0))


func _barrel(x: float, z: float) -> void:
	_tube(0.32, 0.9, Vector3(x, 0.45, z), _tile("planks"))
	var iron := _flat(Color(0.20, 0.21, 0.24))
	for y in [0.2, 0.7]:
		_tube(0.335, 0.06, Vector3(x, y, z), iron)
	posts.append(Vector2(x, z))


func _lamp(x: float, z: float) -> void:
	var iron := _flat(Color(0.13, 0.13, 0.15))
	_box(Vector3(0.12, 2.7, 0.12), Vector3(x, 1.35, z), iron)
	_box(Vector3(0.36, 0.08, 0.36), Vector3(x, 3.02, z), iron)
	_box(Vector3(0.26, 0.3, 0.26), Vector3(x, 2.84, z), _flat(Color(1.0, 0.78, 0.42), 4.0))  # 燈罩：亮到會暈開
	var light := OmniLight3D.new()
	light.position = Vector3(x, 2.6, z + 0.3)
	light.light_color = Color(1.0, 0.70, 0.36)
	light.light_energy = 2.2
	light.omni_range = 6.5
	root.add_child(light)
	posts.append(Vector2(x, z))


func _props() -> void:
	# 木箱是 1 公尺見方，要放在整數座標上，箱子的邊框才會對齊貼圖
	for c in [Vector3(-5.5, 0.5, -3.5), Vector3(16.5, 0.5, -3.5)]:
		_box(Vector3.ONE, c, _tile("crate"))
		blocks.append(Rect2(c.x - 0.5, c.z - 0.5, 1, 1))
	for b in [Vector2(-4.6, -3.2), Vector2(-4.5, -4.0), Vector2(6.9, -3.3), Vector2(17.6, -3.2), Vector2(-13.6, -2.9)]:
		_barrel(b.x, b.y)
	for l in [Vector2(-3.4, -2.9), Vector2(5.4, -2.9), Vector2(-14.2, 2.75), Vector2(8.0, 2.75), Vector2(18.2, -2.85)]:
		_lamp(l.x, l.y)


# ---- 植物 ----

func _on_ground(p: Vector2, margin := 0.3) -> bool:
	if absf(p.y) < 2.5 + margin or Rect2(-4, -13, 10, 10.5).grow(margin).has_point(p):
		return false                                        # 石板路上不長草
	for r in blocks:
		if r.grow(margin).has_point(p):
			return false
	return true


func _field(tex_name: String, spots: PackedVector3Array) -> void:
	if spots.size() > 0:
		root.add_child(Hd2d.make_sprite_field(_tex(tex_name), cam, spots))


func _tree(x: float, z: float, blossom := false) -> Array:
	_tube(0.24, 2.6, Vector3(x, 1.3, z), _tile("bark"), 8)
	posts.append(Vector2(x, z))
	# 樹冠：三片立著的葉叢，前後錯開，才不會擠在同一個深度閃爍
	var kinds := ["canopy_2", "canopy_2", "canopy_2"] if blossom else ["canopy_0", "canopy_1", "canopy_1"]
	var offs := [Vector3(0, 2.3, 0.05), Vector3(-1.0, 1.7, 0.3), Vector3(1.05, 1.9, -0.25)]
	var out := []
	for i in 3:
		out.append([kinds[i], Vector3(x, 0, z) + offs[i]])
	return out


func _plants() -> void:
	var fields := {}                                        # 圖的名稱 → 要放的位置
	var add := func(name: String, p: Vector3) -> void:
		if not fields.has(name):
			fields[name] = PackedVector3Array()
		fields[name].append(p)
	# 樹：大街南側的當前景，房子後面的當背景
	var trees := [[-11.0, 7.5, false], [9.5, 8.5, false], [-1.5, 9.5, true], [20.0, 6.5, false], [-22.5, 6.0, true],
		[-3.0, -15.5, false], [5.5, -16.0, true], [-13.5, -10.5, false], [18.0, -9.5, false], [2.5, -19.0, false],
		[-22.5, -8.0, false], [27.0, -6.0, false], [6.9, -9.5, true]]
	for t in trees:
		for leaf in _tree(t[0], t[1], t[2]):
			add.call(leaf[0], leaf[1])
	# 樹叢：沿著房子的牆腳、矮牆與草地邊緣
	for i in 70:
		var p := Vector2(_rng.randf_range(-24, 24), _rng.randf_range(-13, 4.6))
		var near_wall := false
		for r in blocks:
			if r.grow(0.9).has_point(p) and not r.grow(0.35).has_point(p):
				near_wall = true
		if near_wall and _on_ground(p, 0.4):
			add.call("bush_%d" % (i % 3), Vector3(p.x, 0, p.y))
	# 草叢與小花：草地上到處都有
	for i in 420:
		var p := Vector2(_rng.randf_range(-26, 26), _rng.randf_range(-14, 9))
		if _on_ground(p, 0.15):
			add.call("tuft_%d" % (i % 3), Vector3(p.x, 0, p.y))
	for name in fields:
		_field(name, fields[name])
