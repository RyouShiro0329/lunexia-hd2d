extends RefCounted
## 小鎮試作場景：阿爾比昂平民城鎮的一條街（木骨灰泥民居、石板路、街燈、橡樹）。
## 看得到的東西全部來自主人用 GPT 畫的圖（art_src/gpt/town_*），由 tools/art/build_town.sh 轉成 assets/town/ 的貼圖，
## 每公尺 88 個像素，和角色一樣。房子的寬、高、深從圖的尺寸讀出來。
## 只是試作：用來看 HD-2D 的畫面做不做得出來，不是遊戲的正式地圖。
## 座標：x 往東、z 往南（朝鏡頭）。大街沿東西向，房子在大街北側，正面朝南；南側是一道矮石牆，牆外是草地。

const Hd2d := preload("res://hd2d.gd")
const DIR := "res://assets/town/"
const PPM := Hd2d.PX_PER_M
const FRONT_Z := -3.6                      # 房子的正面大約在這條線上
const SOUTH_Z := 2.9                       # 大街南側那一排街燈大約在這條線上
const WALL_Z := 3.75                       # 南側矮牆朝街的那一面
const BACK_Z := -8.95                      # 後院矮牆朝街的那一面，在房子後面
const ROOF_PITCH := 0.7968                 # 屋頂的斜度，約 45.7 度。照山牆那張圖的斜邊（往旁邊 1、往上 1.023）
const ROOF_ROW := 20.0                     # 屋頂貼圖一排瓦高幾個像素。從圖的最上面那一列算起，所以屋脊和屋簷都切在整排上
const ROOF_TILE := 20.0                    # 一片瓦寬幾個像素
# 石牆貼圖上石縫在第幾列（像素）。牆的上緣和下緣切在石縫上，石頭才不會被切一半。石牆重轉過就要重量
const STONE_TOP := 43                      # 從這一列開始當牆的上緣
const STONE_2 := 88                        # 往下兩層、三層、四層的石縫
const STONE_3 := 112
const STONE_4 := 135
# 街燈的火光在立牌上的位置（離腳底中央多遠）。轉檔時 build_town.sh 會印出來，街燈的圖換了就要跟著改
const LAMP_FLAME := Vector3(0.41, 1.93, 0.15)
# 每棟房子的色調輪著用，同一張牆才不會每棟都一模一樣
const GRASS_TINT := Color(0.74, 0.76, 0.68)   # 草地的原圖很鮮豔，曬到太陽會變成螢光綠，壓暗一點
const WALL_TINTS: Array[Color] = [Color(1, 1, 1), Color(1.0, 0.95, 0.87), Color(0.93, 0.96, 1.0)]
const ROOF_TINTS: Array[Color] = [Color(1, 1, 1), Color(0.78, 0.72, 0.74), Color(1.0, 0.88, 0.74)]

var area := Rect2(-14.0, -3.1, 28.0, 6.4)  # 主角能走的範圍（x 與 z）：大街的路面，南邊到矮牆前面
var blocks: Array[Rect2] = []              # 主角不能走進去的範圍，還沒往外擴主角的半徑
var posts: Array[Vector2] = []             # 細的障礙物：樹幹、燈柱、木桶
var root: Node3D
var cam: Camera3D
var _mats := {}
var _texs := {}
var _spots := {}                           # 立牌：圖的名稱 → 每一個的腳底位置
var _rng := RandomNumberGenerator.new()


func build(p_root: Node3D, p_cam: Camera3D) -> void:
	root = p_root
	cam = p_cam
	_rng.seed = 11
	_ground()
	_street()
	_walls()
	_props()
	_trees()
	_plants()
	for name: String in _spots:
		var glow: Texture2D = _tex(name + "_e") if ResourceLoader.exists(DIR + name + "_e.png") else null
		root.add_child(Hd2d.make_sprite_field(_tex(name), cam, _spots[name], glow))


# ---- 材質 ----

func _tex(name: String) -> Texture2D:
	return load(DIR + name + ".png")


## 場景貼圖要帶縮小版（見 hd2d.gd 的 with_mipmaps）。同一張圖只做一次
func _mip(name: String) -> Texture2D:
	if not _texs.has(name):
		_texs[name] = Hd2d.with_mipmaps(_tex(name))
	return _texs[name]


## 可以重複鋪的貼圖（石板）：照世界座標鋪。只用在水平和垂直的面
func _tile(name: String, tint := Color.WHITE) -> ShaderMaterial:
	var key := "tile:%s:%s" % [name, tint.to_html()]
	if not _mats.has(key):
		var m := Hd2d.pixel_material(_mip(name))
		m.set_shader_parameter("tint", tint)
		_mats[key] = m
	return _mats[key]


## 斜屋頂的瓦：照模型的 UV 鋪
func _slope(name: String, tint := Color.WHITE) -> ShaderMaterial:
	var key := "slope:%s:%s" % [name, tint]
	if not _mats.has(key):
		var m := Hd2d.slope_material(_mip(name))
		m.set_shader_parameter("tint", tint)
		_mats[key] = m
	return _mats[key]


## 一面一張的貼圖（房子的牆面）：整張圖剛好貼滿一個面。同名加 _e 的圖是會發光的部分（亮著的窗）
func _face(name: String, tint := Color.WHITE) -> ShaderMaterial:
	var key := "face:%s:%s" % [name, tint.to_html()]
	if not _mats.has(key):
		var glow: Texture2D = _mip(name + "_e") if ResourceLoader.exists(DIR + name + "_e.png") else null
		var m := Hd2d.face_material(_mip(name), glow)
		m.set_shader_parameter("tint", tint)
		_mats[key] = m
	return _mats[key]


func _flat(c: Color) -> StandardMaterial3D:
	var key := "flat:" + c.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 1.0
		_mats[key] = m
	return _mats[key]


# ---- 模型 ----

func _mesh(mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	root.add_child(mi)
	return mi


func _box(size: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = size
	return _mesh(b, pos, mat, rot)


func _quad(size: Vector2, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var q := QuadMesh.new()
	q.size = size
	return _mesh(q, pos, mat, rot)


## 一面不是長方形的牆（山牆）。outline 是輪廓（公尺，牆腳左邊是原點、往右往上），從外面看順時針、凸的；
## origin 是牆腳左邊的角，right 是從外面看的右邊。size 是整張圖換算的寬和高，圖照左下角對齊
func _wall_shape(outline: PackedVector2Array, size: Vector2, origin: Vector3, right: Vector3, mat: Material) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for p in outline:
		verts.append(origin + right * p.x + Vector3.UP * p.y)
		normals.append(right.cross(Vector3.UP))
		uvs.append(Vector2(p.x / size.x, 1.0 - p.y / size.y))
	for i in range(1, outline.size() - 1):
		indices.append_array([0, i, i + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _mesh(mesh, Vector3.ZERO, mat)


## 一塊石砌的東西（矮牆、牆柱）：四面加頂面，都從貼圖的 STONE_TOP 那一列開始。row 是牆腳切在哪一列，決定高度。底在地面上
func _stone_block(x0: float, x1: float, z0: float, z1: float, row: int) -> void:
	var mat := _slope("stonewall")
	var h := (row - STONE_TOP) / PPM
	var v := STONE_TOP / PPM
	var nw := Vector3(x0, h, z0)
	var ne := Vector3(x1, h, z0)
	var se := Vector3(x1, h, z1)
	var sw := Vector3(x0, h, z1)
	var down := Vector3(0, -h, 0)
	var shade := _slope("stonewall", Color(1.6, 1.6, 1.6))         # 東面曬不到太陽，石頭的顏色深，不調亮會黑成一片
	for f: Array in [[sw, se, x0, mat], [ne, nw, -x1, mat], [se, ne, -z1, shade], [nw, sw, z0, mat]]:      # 南、北、東、西
		_mesh(Hd2d.slope_quad(f[0], f[1], f[1] + down, f[0] + down, Vector2(f[2], v)), Vector3.ZERO, f[3])
	_mesh(Hd2d.slope_quad(nw, ne, se, sw, Vector2(x0 + 3.3, v)), Vector3.ZERO, mat)


## 立一個立牌（街燈、木桶、樹）。同一張圖的最後一起放，整批只算一次繪製
func _stand(name: String, x: float, z: float) -> void:
	if not _spots.has(name):
		_spots[name] = PackedVector3Array()
	_spots[name].append(Vector3(x, 0, z))


# ---- 地面 ----

func _ground() -> void:
	# 大街是石板，兩道矮牆外面是草地，交界壓在牆底下。
	# 切成幾塊：手機的繪圖模式每個物體最多吃 8 盞燈，整片只有一塊的話，街燈一多就有幾盞照不到地
	for strip: Array in [["grass", -32.0, BACK_Z - 0.25, GRASS_TINT],
			["cobble", BACK_Z - 0.25, WALL_Z + 0.25, Color.WHITE], ["grass", WALL_Z + 0.25, 16.0, GRASS_TINT]]:
		var z0: float = strip[1]
		var z1: float = strip[2]
		for ix in range(-3, 3):
			var p := PlaneMesh.new()
			p.size = Vector2(16, z1 - z0)
			_mesh(p, Vector3(ix * 16 + 8, 0, (z0 + z1) / 2.0), _tile(strip[0], strip[3]))


# ---- 矮牆 ----

func _walls() -> void:
	var thick := (STONE_2 - STONE_TOP) / PPM
	_stone_block(-48.0, 48.0, WALL_Z, WALL_Z + thick, STONE_3)
	_stone_block(-48.0, 48.0, BACK_Z - thick, BACK_Z, STONE_3)
	for i in range(-5, 6):                                  # 南側的牆每隔一段一根高一點的柱子
		var x := i * 6.4 + 2.0
		_stone_block(x - 0.32, x + 0.32, WALL_Z - 0.06, WALL_Z + thick + 0.06, STONE_4)


# ---- 房子 ----

func _street() -> void:
	# 北側一排房子，由西到東。每一項：正面用哪一張牆、和前一棟隔多寬、正面比基準線退後多少、用第幾組色調
	var row := [
		["house_gable", 0.0, 0.0, 0], ["house_a", 1.49, -0.3, 1], ["house_b", 2.6, 0.1, 2],
		["house_gable", 1.14, -0.2, 0], ["bakery", 1.55, 0.0, 0], ["house_b", 2.5, -0.3, 1],
		["house_a", 0.9, 0.1, 2], ["house_gable", 1.64, -0.2, 1], ["house_b", 1.24, 0.0, 0]]
	var x := -30.0
	for h: Array in row:
		var front: String = h[0]
		var w := _tex(front).get_width() / PPM
		x += float(h[1])
		if front == "house_gable":
			_house_gable(x + w / 2.0, FRONT_Z + float(h[2]), int(h[3]))
		else:
			_house(front, x + w / 2.0, FRONT_Z + float(h[2]), int(h[3]))
		x += w


## 屋脊沿著街的房子：正面是長方形，東西兩側是山牆
func _house(front: String, cx: float, front_z: float, look: int) -> void:
	var w := _tex(front).get_width() / PPM
	var h := _tex(front).get_height() / PPM
	var d := _tex("house_side").get_width() / PPM
	var cz := front_z - d / 2.0
	var wall_tint := WALL_TINTS[look]
	var dark := _flat(Color(0.13, 0.09, 0.07))
	_box(Vector3(w - 0.04, h, d - 0.04), Vector3(cx, h / 2.0, cz), dark)                 # 牆體：擋光、擋視線
	_quad(Vector2(w, h), Vector3(cx, h / 2.0, front_z), _face(front, wall_tint))
	for s: float in [-1.0, 1.0]:                            # 東西兩面的牆
		_quad(Vector2(d, h), Vector3(cx + s * w / 2.0, h / 2.0, cz), _face("house_side", wall_tint), Vector3(0, s * PI / 2.0, 0))
	# 屋頂：屋脊沿東西向，南北各一片斜面，比牆多伸出一截。斜面的長度取整排瓦，屋簷才會切在瓦的下緣
	var over_x := 0.35
	var rows := roundf((d / 2.0 + 0.45) / cos(ROOF_PITCH) * PPM / ROOF_ROW)
	var slope := rows * ROOF_ROW / PPM
	var run := slope * cos(ROOF_PITCH)                       # 斜面在水平方向佔多寬
	var ridge := h + d / 2.0 * tan(ROOF_PITCH)
	var eave := ridge - slope * sin(ROOF_PITCH)
	var x0 := cx - w / 2.0 - over_x
	var x1 := cx + w / 2.0 + over_x
	var roof_tint := ROOF_TINTS[look]
	var tiles := _slope("roof", roof_tint)
	var off := Vector2(_rng.randi_range(0, 34) * ROOF_TILE, _rng.randi_range(0, 17) * ROOF_ROW * 2.0) / PPM   # 每棟錯開整數片瓦
	for s: float in [1.0, -1.0]:                            # 1 是朝南的那一片，-1 是朝北的
		var ze := cz + s * run
		_mesh(Hd2d.slope_quad(Vector3(cx - s * (x1 - x0) / 2.0, ridge, cz), Vector3(cx + s * (x1 - x0) / 2.0, ridge, cz),
			Vector3(cx + s * (x1 - x0) / 2.0, eave, ze), Vector3(cx - s * (x1 - x0) / 2.0, eave, ze), off), Vector3.ZERO, tiles)
		# 屋頂的厚度：瓦片底下墊一片深色的板，屋簷才有厚度、也才擋得住光
		var normal := Vector3(0, cos(ROOF_PITCH), s * sin(ROOF_PITCH))
		var mid := Vector3(cx, (ridge + eave) / 2.0, cz + s * run / 2.0) - normal * 0.07
		_box(Vector3(x1 - x0, slope, 0.12), mid, dark, Vector3(s * (ROOF_PITCH - PI / 2.0), 0, 0))
	# 山牆：屋頂底下東西兩側的三角形
	var shape := PackedVector2Array([Vector2(0, 0), Vector2(d / 2.0, ridge - h), Vector2(d, 0)])
	for s: float in [1.0, -1.0]:                            # 1 是東側，-1 是西側
		_wall_shape(shape, Vector2(d, _tex("gable").get_height() / PPM), Vector3(cx + s * w / 2.0, h, cz + s * d / 2.0),
			Vector3(0, 0, -s), _face("gable", wall_tint))
	_box(Vector3(x1 - x0 + 0.04, 0.14, 0.26), Vector3(cx, ridge + 0.02, cz), _tile("roof", roof_tint * Color(0.72, 0.72, 0.72)))   # 屋脊
	_box(Vector3(0.62, 1.5, 0.62), Vector3(cx + w * 0.26, ridge - 0.1, cz - 0.75), _tile("stonewall"))      # 煙囪
	blocks.append(Rect2(cx - w / 2.0, cz - d / 2.0, w, d))


## 山牆朝街的房子：屋脊沿南北向，正面上半是三角形，屋頂的兩片斜面朝東和朝西
func _house_gable(cx: float, front_z: float, look: int) -> void:
	var size := Vector2(_tex("house_gable").get_width(), _tex("house_gable").get_height()) / PPM
	var w := size.x
	var h := _tex("house_side").get_height() / PPM           # 屋簷的高度。圖就是照這個高度轉的，兩側的牆才接得上
	var d := _tex("house_side").get_width() / PPM
	var cz := front_z - d / 2.0
	var ridge := h + w / 2.0 * tan(ROOF_PITCH)
	var wall_tint := WALL_TINTS[look]
	var dark := _flat(Color(0.13, 0.09, 0.07))
	_box(Vector3(w - 0.04, h, d - 0.04), Vector3(cx, h / 2.0, cz), dark)
	_wall_shape(PackedVector2Array([Vector2(0, 0), Vector2(0, h), Vector2(w / 2.0, ridge), Vector2(w, h), Vector2(w, 0)]),
		size, Vector3(cx - w / 2.0, 0, front_z), Vector3.RIGHT, _face("house_gable", wall_tint))
	for s: float in [-1.0, 1.0]:
		_quad(Vector2(d, h), Vector3(cx + s * w / 2.0, h / 2.0, cz), _face("house_side", wall_tint), Vector3(0, s * PI / 2.0, 0))
	# 屋頂只比正面的牆多伸出一點：鏡頭從上往下看，伸太多會蓋住山牆上的木板
	var zs := front_z + 0.12
	var zn := cz - d / 2.0 - 0.35
	var rows := roundf((w / 2.0 + 0.4) / cos(ROOF_PITCH) * PPM / ROOF_ROW)
	var slope := rows * ROOF_ROW / PPM
	var run := slope * cos(ROOF_PITCH)
	var eave := ridge - slope * sin(ROOF_PITCH)
	var roof_tint := ROOF_TINTS[look]
	var tiles := _slope("roof", roof_tint)
	var off := Vector2(_rng.randi_range(0, 34) * ROOF_TILE, _rng.randi_range(0, 17) * ROOF_ROW * 2.0) / PPM
	for s: float in [1.0, -1.0]:                            # 1 是朝東的那一片，-1 是朝西的
		var za := zs if s > 0.0 else zn                      # 從外面看，左邊的那一頭
		var zb := zn if s > 0.0 else zs
		var xe := cx + s * run
		_mesh(Hd2d.slope_quad(Vector3(cx, ridge, za), Vector3(cx, ridge, zb), Vector3(xe, eave, zb), Vector3(xe, eave, za), off),
			Vector3.ZERO, tiles)
		var normal := Vector3(s * sin(ROOF_PITCH), cos(ROOF_PITCH), 0)
		var mid := Vector3(cx + s * run / 2.0, (ridge + eave) / 2.0, (zs + zn) / 2.0) - normal * 0.06
		_box(Vector3(slope, 0.1, zs - zn), mid, _flat(Color(0.26, 0.14, 0.08)), Vector3(0, 0, -s * ROOF_PITCH))
	_box(Vector3(0.26, 0.14, zs - zn + 0.04), Vector3(cx, ridge + 0.02, (zs + zn) / 2.0), _tile("roof", roof_tint * Color(0.72, 0.72, 0.72)))
	_box(Vector3(0.62, 1.5, 0.62), Vector3(cx + 0.85, ridge - 0.35, cz - 0.9), _tile("stonewall"))
	blocks.append(Rect2(cx - w / 2.0, cz - d / 2.0, w, d))


# ---- 街上的東西 ----

func _lamp(x: float, z: float) -> void:
	_stand("lamp", x, z)
	var light := OmniLight3D.new()
	light.position = Vector3(x, 0, z) + LAMP_FLAME
	light.light_color = Color(1.0, 0.70, 0.36)
	light.light_energy = 2.0
	light.omni_range = 6.0
	root.add_child(light)
	posts.append(Vector2(x, z))


func _props() -> void:
	# 街燈：北側立在房子之間的空隙前，南側和北側錯開
	for l: Vector2 in [Vector2(-16.4, -3.0), Vector2(-4.3, -3.0), Vector2(4.2, -3.0), Vector2(18.4, -3.0),
			Vector2(-19.2, SOUTH_Z), Vector2(-6.6, SOUTH_Z), Vector2(6.9, SOUTH_Z), Vector2(19.4, SOUTH_Z)]:
		_lamp(l.x, l.y)
	# 靠著房子牆腳的木桶、木箱、麻袋。前後錯開一點，立牌才不會擠在同一個深度
	var by_wall := [
		["barrel", -2.95, -3.12], ["sacks", 1.9, -3.05], ["sacks", 2.65, -3.2],
		["crate", -8.9, -3.3], ["crate", -8.35, -3.22], ["barrel", -5.4, -3.3], ["sacks", -12.2, -3.0],
		["crate", 12.0, -3.05], ["barrel", 12.65, -2.98],
		["barrel", -19.0, -3.4], ["crate", -22.6, -3.4], ["sacks", 20.2, -3.3], ["barrel", 23.0, -3.3]]
	for p: Array in by_wall:
		_stand(p[0], p[1], p[2])
		posts.append(Vector2(p[1], p[2]))
	# 路中間的水井和攤子。圖是從斜上方畫的，立牌的底邊是最靠鏡頭的那一條，東西的深度往北算
	for b: Array in [["well", -5.3, -0.3, 1.1], ["stall", 5.7, -0.6, 1.0]]:
		_stand(b[0], b[1], b[2])
		var w := _tex(b[0]).get_width() / PPM * 0.86          # 屋頂、布棚比底下寬一點
		blocks.append(Rect2(b[1] - w / 2.0, b[2] - b[3], w, b[3]))
	# 大街南側的幾堆：靠著矮牆，離鏡頭近，當前景。再往南會被矮牆擋住下半截
	var south := [
		["crate", -3.7, 2.75], ["crate", -3.1, 2.85], ["sacks", -2.3, 2.9], ["barrel", 3.3, 2.75], ["barrel", 3.95, 2.9],
		["sacks", 10.2, 2.85], ["crate", 11.0, 2.75], ["barrel", -12.6, 2.8], ["sacks", -11.8, 2.9], ["crate", -15.6, 2.85],
		["barrel", 15.8, 2.8], ["crate", 16.5, 2.9], ["sacks", -23.0, 2.85], ["barrel", 23.5, 2.8]]
	for p: Array in south:
		_stand(p[0], p[1], p[2])
		posts.append(Vector2(p[1], p[2]))


func _trees() -> void:
	# 房子後院的樹：從房子之間的空隙看得到
	for t: Vector2 in [Vector2(-16.3, -10.5), Vector2(4.45, -10.8), Vector2(-4.1, -12.5), Vector2(18.6, -10.5),
			Vector2(-24.8, -10.0), Vector2(10.7, -12.0), Vector2(-10.0, -11.5), Vector2(24.5, -11.0)]:
		_stand("tree_a", t.x, t.y)
	# 大街南邊的樹：離鏡頭近，主角走到大街南側時在畫面下緣當前景。
	# 主角最南走到 z=3.3，高 h 公尺的立牌要再往南 1.7 × h 公尺以上才不會擋住他（立牌為了補回俯視拉長了 1.2 倍）
	for t: Vector2 in [Vector2(-21.0, 12.0), Vector2(-9.5, 12.3), Vector2(1.5, 12.0), Vector2(12.5, 12.4), Vector2(23.0, 12.0)]:
		_stand("tree_a", t.x, t.y)
	for t: Vector2 in [Vector2(-15.6, 7.6), Vector2(-4.4, 7.3), Vector2(7.2, 7.8), Vector2(18.0, 7.4)]:
		_stand("sapling", t.x, t.y)


func _plants() -> void:
	# 街上：房子牆腳與巷口。小樹是擋路的，其他的踩得過去也看不出來，不另外擋
	_stand("sapling", 10.75, -3.35)
	posts.append(Vector2(10.75, -3.35))
	for p: Array in [["bush", -10.0, -3.5], ["bush", 3.75, -3.75], ["flowers", 1.05, -3.45], ["flowers", 7.9, -3.55],
			["flowers", -13.6, -3.4], ["weeds", -3.75, -3.5], ["weeds", 3.1, -3.45], ["weeds", 5.5, -3.75], ["weeds", -6.1, -3.6],
			["weeds", 11.5, -3.4], ["flowers", 14.0, -3.35], ["weeds", 17.6, -3.4], ["weeds", -17.2, -3.8]]:
		_stand(p[0], p[1], p[2])
	# 南側矮牆外的牆腳：一路長滿野草和花，蓋住牆和草地的交界
	var foot := WALL_Z + (STONE_2 - STONE_TOP) / PPM + 0.1
	var x := -30.0
	while x < 30.0:
		var kind: String = ["weeds", "weeds", "flowers", "weeds", "bush"][_rng.randi_range(0, 4)]
		_stand(kind, x, foot + _rng.randf_range(0.0, 0.2))
		x += _rng.randf_range(0.7, 2.0)
	# 草地上零散的
	for i in 34:
		_stand(["weeds", "flowers", "bush", "weeds"][i % 4], _rng.randf_range(-30.0, 30.0), _rng.randf_range(5.2, 9.5))
	for i in 14:
		_stand(["weeds", "bush"][i % 2], _rng.randf_range(-28.0, 28.0), _rng.randf_range(-13.0, -9.9))
