extends CanvasLayer
## 手機測試版的畫面資訊：繪圖模式、幀數、切換鈕、搖桿、效能測試的結果。只有 spike 用，不是遊戲的介面。
## 顏色與樣式照動作版的介面規格：近黑半透明底、米白字、暗金細框、直角、明體。
## 版面以 1280×576 為準，專案設定的 stretch 會照螢幕放大。

signal fx_pressed
signal scale_pressed
signal far_pressed
signal bench_pressed

const FONT := preload("res://assets/fonts/serif.woff2")
const VERSION := "v0.0.3"
const EDGE := 56.0                 # 左右留白，避開螢幕圓角與挖孔鏡頭
const STICK_RADIUS := 70.0         # 手指拖多遠算推到底
const GLASS := Color(0.040, 0.038, 0.034, 0.76)
const BOX := Color(0.094, 0.098, 0.082, 0.72)
const SEL := Color(0.196, 0.173, 0.118, 0.86)
const BOX_LINE := Color("534d3e")
const LINE := Color("8d7a51")
const INK := Color("efe6cc")
const DIM := Color("a89f86")
const GOLD := Color("d2b579")
const RED := Color("d0705f")
const METHOD_NAMES := {"mobile": "Mobile", "forward_plus": "Forward+", "gl_compatibility": "Compatibility"}
const DRIVER_NAMES := {"vulkan": "Vulkan", "opengl3": "OpenGL", "opengl3_es": "OpenGL ES", "d3d12": "Direct3D 12", "metal": "Metal"}

var _info_box: PanelContainer
var _info: Label
var _fx_btn: Button
var _scale_btn: Button
var _far_btn: Button
var _bench_btn: Button
var _fold_btn: Button
var _btns: VBoxContainer
var _hint: Label
var _hint_wanted := true           # 第一次拖曳之後就不再提示
var _folded := false               # 介面收起來，只留一顆「顯示介面」
var _progress: Label
var _result: PanelContainer
var _grid: GridContainer
var _device: Label
var _stick_layer: Control
var _stick_on := false
var _stick_origin := Vector2.ZERO
var _stick_vec := Vector2.ZERO
var _state := ""                   # 目前的設定，例如「解析度 100%　效果開」
var _last_usec := 0
var _shown_usec := 0
var _worst_ms := 0.0


func _ready() -> void:
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE      # 不擋手指，空白處的拖曳要留給搖桿
	ui.theme = _theme()
	add_child(ui)

	_stick_layer = Control.new()
	_stick_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stick_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_layer.draw.connect(_draw_stick)
	ui.add_child(_stick_layer)

	# 左上：繪圖模式與幀數
	_info_box = PanelContainer.new()
	_info_box.position = Vector2(EDGE, 14)
	_info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_info_box)
	var info_col := VBoxContainer.new()
	_info_box.add_child(info_col)
	_info = Label.new()
	info_col.add_child(_info)
	var warn := Label.new()
	warn.text = "這支手機沒有用 Vulkan 繪圖，景深與泛光不完整"
	warn.add_theme_color_override("font_color", RED)
	warn.visible = RenderingServer.get_current_rendering_method() != "mobile"
	info_col.add_child(warn)

	# 右上：切換鈕。「收起介面」之後只剩它自己，方便看乾淨的畫面
	_btns = VBoxContainer.new()
	_btns.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_btns.offset_left = -EDGE - 220
	_btns.offset_right = -EDGE
	_btns.offset_top = 14
	_btns.add_theme_constant_override("separation", 10)
	ui.add_child(_btns)
	_fx_btn = _button(_btns, fx_pressed)
	_scale_btn = _button(_btns, scale_pressed)
	_far_btn = _button(_btns, far_pressed)
	_bench_btn = _button(_btns, bench_pressed)
	_bench_btn.text = "跑效能測試"
	_fold_btn = _button(_btns, Signal())
	_fold_btn.pressed.connect(func():
		_folded = not _folded
		_refresh())

	# 下方：操作提示，第一次拖曳後收起來
	_hint = _plate("按住畫面拖曳，移動主角", 20, Color(0, 0, 0, 0))
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -14
	ui.add_child(_hint)

	# 中央：效能測試的進度與結果
	_progress = _plate("", 26, LINE)
	_progress.set_anchors_preset(Control.PRESET_CENTER)
	_progress.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_progress.grow_vertical = Control.GROW_DIRECTION_BOTH
	_progress.visible = false
	ui.add_child(_progress)

	_result = PanelContainer.new()
	_result.add_theme_stylebox_override("panel", _box(Color(GLASS, 0.93), LINE, 18))
	_result.set_anchors_preset(Control.PRESET_CENTER)
	_result.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_result.grow_vertical = Control.GROW_DIRECTION_BOTH
	_result.visible = false
	ui.add_child(_result)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	_result.add_child(col)
	var title := Label.new()
	title.text = "效能測試結果　請把這個畫面截圖回報"
	title.add_theme_color_override("font_color", GOLD)
	title.add_theme_font_size_override("font_size", 24)
	col.add_child(title)
	_grid = GridContainer.new()
	_grid.columns = 5
	_grid.add_theme_constant_override("h_separation", 34)
	_grid.add_theme_constant_override("v_separation", 6)
	col.add_child(_grid)
	_device = Label.new()
	_device.add_theme_color_override("font_color", DIM)
	_device.add_theme_font_size_override("font_size", 18)
	col.add_child(_device)
	var close := _button(col, Signal())
	close.text = "關閉"
	close.pressed.connect(func():
		_result.visible = false
		_refresh())
	_refresh()


## 由主程式在設定改變時呼叫：更新按鈕上的字與左上角的狀態。
## far_name 是鏡頭遠近那一檔的名稱（近、中、遠）。
func set_state(fx: bool, scale3d: float, far_name: String) -> void:
	_fx_btn.text = "效果　" + ("開" if fx else "關")
	_scale_btn.text = "解析度　%d%%" % roundi(scale3d * 100)
	_far_btn.text = "鏡頭　" + far_name
	_state = state_text(fx, scale3d)
	_shown_usec = 0                # 下一幀就重寫左上角的字，不等半秒


## 例如「解析度 75%　效果開」。解析度指的是 3D 畫面，介面的字一律用螢幕原本的解析度。
static func state_text(fx: bool, scale3d: float) -> String:
	return "解析度 %d%%　效果%s" % [roundi(scale3d * 100), "開" if fx else "關"]


## 畫出搖桿。origin 是手指按下的位置，vec 是推的方向與力道（長度 0 到 1）。
func set_stick(on: bool, origin := Vector2.ZERO, vec := Vector2.ZERO) -> void:
	_stick_on = on
	_stick_origin = origin
	_stick_vec = vec
	if on and _hint_wanted:
		_hint_wanted = false
		_refresh()
	_stick_layer.queue_redraw()


## 右上角第 i 顆鈕（從 0 數）的中心位置。拍圖劇本用假的手指按它。
func button_center(i: int) -> Vector2:
	return (_btns.get_child(i) as Control).get_global_rect().get_center()


func show_progress(i: int, n: int) -> void:
	_result.visible = false
	_progress.text = "效能測試中　%d / %d" % [i + 1, n]
	_progress.visible = true
	_refresh()


## rows 的每一筆：{label, fps, worst, cpu, gpu}，後三個是毫秒。
func show_result(rows: Array) -> void:
	_progress.visible = false
	for c in _grid.get_children():
		c.free()
	for head in ["設定", "幀數", "最慢一幀", "CPU 耗時", "GPU 耗時"]:
		_cell(head, DIM)
	for r in rows:
		_cell(r.label, INK)
		_cell("%.1f" % r.fps, GOLD)
		_cell("%.1f ms" % r.worst, INK)
		_cell("%.1f ms" % r.cpu, INK)
		_cell(_gpu_text(r.gpu), INK)
	var size := DisplayServer.window_get_size()
	var hz := DisplayServer.screen_get_refresh_rate()
	_device.text = "幀數最高就是螢幕的更新率。繪圖耗時越短，餘裕越多。\n裝置　%s　%s %s\n顯示晶片　%s\n繪圖模式　%s\n螢幕　%d×%d%s" % [
		OS.get_model_name(), OS.get_name(), OS.get_version(),
		RenderingServer.get_video_adapter_name(), renderer_text(),
		size.x, size.y, "　%d Hz" % roundi(hz) if hz > 0.0 else ""]
	_result.visible = true
	_refresh()


## 這一幀花在繪圖的時間（毫秒）：x 是 CPU，y 是 GPU。要先對這個 viewport 開啟量測。
## 有些手機的驅動量不到 GPU 的時間，會回 0。
static func render_ms(viewport: RID) -> Vector2:
	return Vector2(
		RenderingServer.viewport_get_measured_render_time_cpu(viewport) + RenderingServer.get_frame_setup_time_cpu(),
		RenderingServer.viewport_get_measured_render_time_gpu(viewport))


## 例如「Mobile（Vulkan 1.3.250）」。手機不支援 Vulkan 時 Godot 會自己退回 Compatibility，從這裡看得出來。
static func renderer_text() -> String:
	var method := RenderingServer.get_current_rendering_method()
	var driver := RenderingServer.get_current_rendering_driver_name()
	# 版本字串只取開頭的號碼。OpenGL 的驅動會在後面接一長串廠商資訊，會把資訊牌撐得很寬
	return "%s（%s %s）" % [METHOD_NAMES.get(method, method), DRIVER_NAMES.get(driver, driver),
		RenderingServer.get_video_adapter_api_version().get_slice(" ", 0)]


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last_usec != 0 and Engine.get_process_frames() > 10:     # 剛啟動的頭幾幀在載入，不算
		_worst_ms = maxf(_worst_ms, (now - _last_usec) / 1000.0)
	_last_usec = now
	if now - _shown_usec < 500000:
		return
	_shown_usec = now
	var ms := render_ms(get_viewport().get_viewport_rid())
	var size := DisplayServer.window_get_size()
	_info.text = "HD-2D 繪圖測試　%s\n繪圖模式　%s\n顯示晶片　%s\n畫面　%d×%d　%s\n幀數　%d　最慢一幀 %.1f ms\n繪圖耗時　CPU %.1f ms　GPU %s" % [
		VERSION, renderer_text(), RenderingServer.get_video_adapter_name(),
		size.x, size.y, _state,
		roundi(Engine.get_frames_per_second()), _worst_ms, ms.x, _gpu_text(ms.y)]
	_worst_ms = 0.0


func _draw_stick() -> void:
	if not _stick_on:
		return
	var knob := _stick_origin + _stick_vec * STICK_RADIUS
	_stick_layer.draw_arc(_stick_origin, STICK_RADIUS, 0.0, TAU, 48, Color(GOLD, 0.55), 2.0, true)
	_stick_layer.draw_circle(knob, 26.0, Color(INK, 0.28))
	_stick_layer.draw_arc(knob, 26.0, 0.0, TAU, 32, Color(GOLD, 0.85), 1.5, true)


## 依現在的狀況決定哪些東西要顯示：測試中把左上角的資訊讓開，看結果時只留結果；介面收起時只留一顆鈕。
func _refresh() -> void:
	var busy := _progress.visible or _result.visible
	_info_box.visible = not _folded and not busy
	_hint.visible = _hint_wanted and not _folded and not busy
	_btns.visible = not _result.visible
	_fold_btn.text = "顯示介面" if _folded else "收起介面"
	for b: Button in [_fx_btn, _scale_btn, _far_btn, _bench_btn]:
		b.visible = not _folded
		b.disabled = _progress.visible
	_fold_btn.disabled = _progress.visible


static func _gpu_text(ms: float) -> String:
	return "%.1f ms" % ms if ms > 0.0 else "量不到"


func _cell(text: String, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", 22)
	_grid.add_child(l)


## 按鈕夠大，拇指按得到。sig 是按下時要發的訊號，給空的 Signal() 就不接。
func _button(parent: Control, sig: Signal) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(220, 60)
	b.focus_mode = Control.FOCUS_NONE
	if not sig.is_null():
		b.pressed.connect(sig.emit)
	parent.add_child(b)
	return b


## 有底色的一行字，不擋手指。
func _plate(text: String, font_size: int, line: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_stylebox_override("normal", _box(GLASS, line, 14))
	return l


static func _box(bg: Color, line: Color, pad := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = line
	s.set_border_width_all(1)
	s.set_corner_radius_all(0)
	s.set_content_margin_all(pad)
	s.anti_aliasing = false
	return s


static func _theme() -> Theme:
	var t := Theme.new()
	t.default_font = FONT
	t.default_font_size = 20
	t.set_color("font_color", "Label", INK)
	t.set_constant("line_spacing", "Label", 6)
	t.set_stylebox("panel", "PanelContainer", _box(GLASS, LINE))
	for state in ["normal", "hover", "disabled"]:
		t.set_stylebox(state, "Button", _box(BOX, BOX_LINE))
	t.set_stylebox("pressed", "Button", _box(SEL, GOLD))
	t.set_font_size("font_size", "Button", 22)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_disabled_color", "Button", Color(DIM, 0.5))
	return t
