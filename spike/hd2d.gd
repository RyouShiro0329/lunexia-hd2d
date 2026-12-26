extends RefCounted
## HD-2D 畫面的共用設定。用法：const Hd2d := preload("res://src/render/hd2d.gd")
## 每個數值的由來、對照圖與常見錯誤寫在技能 hd2d-look。改這裡的數值就要重拍對照圖並更新那份。

## 全專案唯一的像素密度：角色和場景貼圖都是每公尺 88 個像素。
## 由來：主人 2026-12-26 選定了白照 GPT 畫的原樣用 165 像素高，165 像素對 1.875 公尺（含頭髮與靴底）。
const PX_PER_M := 88.0

## 鏡頭相對於主角的位置，以及看向主角身上多高的地方。俯角約 33 度，距離約 15.6 公尺。
const CAM_OFFSET := Vector3(0, 9.5, 13.0)
const CAM_LOOK_HEIGHT := 0.9
const CAM_FOV := 26.0

## 發光圖（亮著的窗、燈火）的強度。要超過泛光的門檻（1.0）才會暈開；太高的話窗玻璃會被沖成一片死黃，看不出畫的明暗。
const GLOW_ENERGY := 2.4

## 兩個著色器和這個檔放在同一個資料夾：像素角色與立牌用的、場景貼圖用的。
const SPRITE_SHADER := preload("hd2d_sprite.gdshader")
const SCENE_SHADER := preload("hd2d_scene.gdshader")


## 像素角色（Sprite3D 或 AnimatedSprite3D）。
## cam 要先加進場景樹並擺好角度（setup_camera 之後）再呼叫，因為要讀鏡頭的俯角。
## 位置由呼叫的人決定；放的時候 y 比地面高 0.03，腳才不會和地面搶深度。
static func setup_sprite(spr: SpriteBase3D, cam: Camera3D, tex_width: int) -> void:
	spr.pixel_size = 1.0 / PX_PER_M
	spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD      # 預設的透明混合不會投影
	spr.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y    # 直立，只繞 Y 軸面向鏡頭
	spr.shaded = true                                    # 吃主光與環境光，才會融進場景
	spr.double_sided = true
	spr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	spr.centered = false
	spr.offset = Vector2(-tex_width / 2.0, 0)            # 原點在腳底中央
	restretch(spr, cam)
	if spr is Sprite3D:
		_use_sprite_shader(spr)


## 換上角色專用的著色器：照樣有影子、照樣隨燈光明暗，但只吃一部分燈光的顏色，角色自己的顏色才留得住。
## 掛上之後，上面那幾個 Sprite3D 的材質屬性（去背、面向鏡頭、取樣）改由著色器負責，寫法和內建的相同。
## 目前只支援 Sprite3D。AnimatedSprite3D 還沒做，會照引擎內建的方式吃光。
static func _use_sprite_shader(spr: Sprite3D) -> void:
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	m.set_shader_parameter("tex", spr.texture)
	spr.material_override = m
	# 之後換圖（換方向、換動作）時，著色器裡的圖要跟著換
	spr.texture_changed.connect(func(): m.set_shader_parameter("tex", spr.texture))


## 把精靈縱向拉長，補回俯視造成的壓扁。鏡頭俯角變了（升降、拉近）就再呼叫一次。
static func restretch(spr: SpriteBase3D, cam: Camera3D) -> void:
	spr.scale.y = 1.0 / cos(-cam.global_rotation.x)


## 一次立很多個同一張圖的立牌：樹、街燈、木桶、草叢這類不會動的東西。spots 是每一個的腳底位置。
## 吃光方式和像素角色一樣，一樣會投影。整批只算一次繪製，比一個一個放 Sprite3D 省。
## 圖一律照原大小放（每公尺 PX_PER_M 個像素），不提供縮放，像素才會和場景一樣大。
## glow 是和 tex 同樣大小的發光圖（街燈的火光），沒有就不給。
## cam 要先擺好角度。回傳的節點由呼叫的人加進場景；之後俯角變了要重建。
static func make_sprite_field(tex: Texture2D, cam: Camera3D, spots: PackedVector3Array,
		glow: Texture2D = null, glow_energy := GLOW_ENERGY) -> MultiMeshInstance3D:
	var size := Vector2(tex.get_width(), tex.get_height()) / PX_PER_M
	var quad := QuadMesh.new()
	quad.size = size
	quad.center_offset = Vector3(0, size.y / 2.0, 0)     # 原點在底邊中央
	var m := ShaderMaterial.new()
	m.shader = SPRITE_SHADER
	m.set_shader_parameter("tex", tex)
	if glow:
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("glow_energy", glow_energy)
	quad.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = spots.size()
	var stretch := Basis.from_scale(Vector3(1, 1.0 / cos(-cam.global_rotation.x), 1))
	for i in spots.size():
		mm.set_instance_transform(i, Transform3D(stretch, spots[i] + Vector3(0, 0.03, 0)))
	var field := MultiMeshInstance3D.new()
	field.multimesh = mm
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return field


## 可以重複鋪的場景貼圖（地面、石牆）的材質。照世界座標鋪，物體不管多大、哪一面，都是每公尺 PX_PER_M 個像素。
## 只適合水平和垂直的面；斜面（屋頂）用 slope_material。ppm 只給密度不同的舊素材用，平常不要給。
static func pixel_material(tex: Texture2D, ppm := PX_PER_M) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCENE_SHADER
	m.set_shader_parameter("tex", with_mipmaps(tex))
	m.set_shader_parameter("px_per_m", ppm)
	return m


## 一面一張的場景貼圖（房子的正面牆）的材質：整張圖照模型的 UV 貼滿那個面，面的大小要等於圖的像素數除以 PX_PER_M。
## glow 是同樣大小的發光圖（亮著的窗），沒有就不給。
static func face_material(tex: Texture2D, glow: Texture2D = null, glow_energy := GLOW_ENERGY) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCENE_SHADER
	m.set_shader_parameter("tex", with_mipmaps(tex))
	m.set_shader_parameter("mapping", 1)
	if glow:
		m.set_shader_parameter("glow", with_mipmaps(glow))
		m.set_shader_parameter("glow_energy", glow_energy)
	return m


## 斜面（屋頂）用的材質：可以重複鋪，照模型的 UV 鋪，UV 的單位是公尺。模型用 slope_quad 做。
## 斜面如果照世界座標鋪，貼圖會沿著斜坡被拉長，像素就比別的地方大。
static func slope_material(tex: Texture2D) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SCENE_SHADER
	m.set_shader_parameter("tex", with_mipmaps(tex))
	m.set_shader_parameter("mapping", 2)
	return m


## 一片四個角的斜面，UV 以公尺計：u 沿上緣由左到右，v 由上緣往下，所以貼圖的上方朝屋脊、下方朝屋簷。
## 四個角是從外面看的左上、右上、右下、左下。uv_off 是貼圖錯開多少公尺，每片屋頂給不一樣的才不會長得一模一樣。
static func slope_quad(tl: Vector3, tr: Vector3, br: Vector3, bl: Vector3, uv_off := Vector2.ZERO) -> ArrayMesh:
	var n := (bl - tl).cross(tr - tl).normalized()
	var w := tl.distance_to(tr)
	var h := tl.distance_to(bl)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([tl, tr, br, bl])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([n, n, n, n])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([uv_off, uv_off + Vector2(w, 0), uv_off + Vector2(w, h), uv_off + Vector2(0, h)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## 替貼圖加上縮小版（mipmap）。專案的匯入設定不產生縮小版（角色的圖不能有），場景貼圖在載入時自己補。
## 沒有縮小版的話，每公尺 88 個像素的貼圖在遠處一個螢幕像素要蓋好幾個圖上的像素，鏡頭一動就閃成雜點。
static func with_mipmaps(tex: Texture2D) -> Texture2D:
	var img := tex.get_image()
	if img.has_mipmaps():
		return tex
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 把鏡頭擺到 target（主角腳底的位置）的後上方，並設定景深。cam 要先加進場景樹。
## 場景開始、切換效果、改變遠近時呼叫；之後每幀跟著主角走用 follow_camera。
## zoom 大於 1 是拉近（只給拍特寫檢查用，遊戲中維持 1）。fx 為 false 時關掉景深，拍對照圖用。
## far 是鏡頭退後幾倍：沿著視線往後退，俯角不變，所以角色不用重新拉長。1 的時候主角約佔畫面高度的 27%，1.5 約 18%。
static func setup_camera(cam: Camera3D, target: Vector3, fx := true, zoom := 1.0, far := 1.0) -> void:
	var up := Vector3(0, CAM_LOOK_HEIGHT, 0)
	var look := target + up
	var offset := up + (CAM_OFFSET - up) * far
	cam.set_meta("hd2d_offset", offset)
	cam.fov = CAM_FOV / zoom
	cam.position = target + offset
	cam.look_at(look)
	var dist := cam.position.distance_to(look)
	var ca := CameraAttributesPractical.new()
	ca.dof_blur_near_enabled = fx
	ca.dof_blur_near_distance = dist - 2.1               # 比這更近的開始模糊
	ca.dof_blur_near_transition = 3.0
	ca.dof_blur_far_enabled = fx
	ca.dof_blur_far_distance = dist + 3.4                # 比這更遠的開始模糊
	ca.dof_blur_far_transition = 7.0
	ca.dof_blur_amount = 0.13
	cam.attributes = ca
	cam.current = true


## 鏡頭跟著主角平移。方向、視角、景深都不變，只動位置，所以每幀呼叫用這個，不要每幀呼叫 setup_camera。
static func follow_camera(cam: Camera3D, target: Vector3) -> void:
	cam.position = target + cam.get_meta("hd2d_offset", CAM_OFFSET)


## 主光：低角度的暖色陽光，影子長。
static func make_sun() -> DirectionalLight3D:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32, -48, 0)
	sun.light_color = Color(1.0, 0.89, 0.74)
	sun.light_energy = 2.3
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0
	sun.shadow_blur = 1.2
	return sun


## 環境：冷色環境光、泛光、薄霧、調色。fx 為 false 時關掉泛光、霧與調色，拍對照圖用。
static func make_environment(fx := true) -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.74, 0.90)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.50, 0.55, 0.78)    # 冷色，和暖色主光互補；陰影才會偏藍紫
	env.ambient_light_energy = 0.46
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.glow_enabled = fx
	env.glow_intensity = 0.9
	env.glow_bloom = 0.04                                # 再高整個畫面會蒙上一層白
	env.glow_hdr_threshold = 1.0
	env.fog_enabled = fx
	env.fog_light_color = Color(0.72, 0.74, 0.92)
	env.fog_density = 0.002
	env.adjustment_enabled = fx
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.15
	return env
