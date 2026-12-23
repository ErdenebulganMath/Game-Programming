class_name HUDManager
extends CanvasLayer
## All 2D interface: the setup screen shown before each session, the in-session HUD, pause menu, target
## inspection panel and the results screen. Visual identity: dusk teal, parchment, gold (see ui_style.gd).

signal match_pressed
signal profile_pressed
signal start_pressed
signal retrieve_pressed
signal return_pressed
signal cease_pressed
signal send_pressed
signal results_pressed
signal new_session_pressed
signal inspect_pressed
signal fresh_paper_pressed
signal resume_pressed
signal restart_pressed
signal menu_pressed
signal quit_pressed
signal setup_changed
signal gfx_changed

const UIStyle := preload("res://scripts/ui_style.gd")
const VERSION := "v36"
const C_CHAR := Color("0e1a20")
const C_CHAR2 := Color("17262e")
const C_INK := UIStyle.INK
const C_GOLD := UIStyle.GOLD
const C_SAND := UIStyle.PARCHMENT
const C_DIM := Color("9fa9a6")
const C_WHITE := Color("f5f3ea")
const C_ORANGE := Color("d9803a")

var main: Node
var theme_res: Theme
var root: Control
var overlay: Control
const VIGNETTE := """
shader_type canvas_item;
void fragment() {
	vec2 q = (SCREEN_UV - 0.5) * vec2(1.0, 0.85);
	float v = smoothstep(0.30, 0.82, length(q));
	COLOR = vec4(0.02, 0.02, 0.03, v * 0.34);
}
"""
var chips := {}
var stance_box: VBoxContainer

# in-session widgets
var top_bar: Control
var v_dist: Label
var v_time: Label
var c_time: Label
var v_score: Label
var v_shots: Label
var status_l: Label
var status2_l: Label
var wind_box: Control
var wind_speed_l: Label
var wind_from_l: Label
var wind_cross_l: Label
var wind_aid_l: Label
var ammo_l: Label
var gun_l: Label
var msg_l: Label
var hint_l: Label
var last_l: Label
var monitor_panel: Control
var monitor: ResultsManager.TargetMap
var _monitor_n := -1
var _monitor_type := ""
var action_box: HBoxContainer
var btn := {}
var inspect_panel: Control
var inspect_sum: Label
var inspect_hit: Label
var inspect_miss: Label
var inspect_head: Label

var setup_root: Control
var pages := {}                  # menu pages: home / play / about
const GunCard := preload("res://scripts/gun_card.gd")
var gun_card: GunCard
var load_box: PanelContainer
var load_l: Label
var page := "home"
var pause_root: Control
var results_root: Control
var results_holder: Control
var _msg_size := 0
var _hint_cache := ""


# ------------------------------------------------------------------ helpers
func _sb(bg: Color, border := Color(0, 0, 0, 0), radius := 5, bw := 0, pad := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.set_color("font_color", "Label", C_SAND)
	t.set_color("font_color", "Button", C_SAND)
	t.set_color("font_hover_color", "Button", Color("fff3cd"))
	t.set_color("font_pressed_color", "Button", C_INK)
	t.set_color("font_hover_pressed_color", "Button", C_INK)
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.48, 0.47))
	t.set_color("font_focus_color", "Button", C_SAND)
	t.set_font_size("font_size", "Button", 16)
	t.set_font_size("font_size", "Label", 16)
	t.set_stylebox("normal", "Button", _sb(Color(C_CHAR2, 0.9), Color(C_GOLD, 0.55), 0, 1, 8))
	t.set_stylebox("hover", "Button", _sb(Color("22404c"), C_SAND, 0, 1, 8))
	t.set_stylebox("pressed", "Button", _sb(C_SAND, C_GOLD, 0, 2, 8))
	t.set_stylebox("hover_pressed", "Button", _sb(Color("fff3cd"), C_GOLD, 0, 2, 8))
	t.set_stylebox("disabled", "Button", _sb(Color(C_CHAR, 0.85), Color("2c3a40"), 0, 1, 8))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PanelContainer", _sb(Color(C_CHAR, 0.9), Color(C_GOLD, 0.6), 0, 1, 14))
	var sl := _sb(Color("2a3a42"), Color(0, 0, 0, 0), 3, 0, 0)
	sl.content_margin_top = 4
	sl.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", sl)
	t.set_stylebox("grabber_area", "HSlider", _sb(C_GOLD, Color(0, 0, 0, 0), 3, 0, 0))
	t.set_stylebox("grabber_area_highlight", "HSlider", _sb(C_GOLD, Color(0, 0, 0, 0), 3, 0, 0))
	return t


func _lbl(txt: String, size: int, parent: Node, col := C_SAND, outline := false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if outline:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _btn(txt: String, parent: Node, cb: Callable, size := 18, h := 44) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(0, h)
	b.add_theme_font_size_override("font_size", size)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _accent_btn(txt: String, parent: Node, cb: Callable, col: Color, size := 20, h := 54) -> Button:
	var b := _btn(txt, parent, cb, size, h)
	b.add_theme_stylebox_override("normal", _sb(col, C_GOLD, 0, 2, 12))
	b.add_theme_stylebox_override("hover", _sb(col.lightened(0.3), C_SAND, 0, 2, 12))
	b.add_theme_stylebox_override("pressed", _sb(col.darkened(0.15), C_SAND, 0, 2, 12))
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, C_INK)
	return b


## A menu banner with ornaments on both sides.
func _banner(txt: String, parent: Node, cb: Callable, size := 24, w := 300) -> Button:
	var b := UIStyle.Banner.new()
	b.text = txt
	b.custom_minimum_size.x = w
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", size)
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, C_INK)
	b.add_theme_stylebox_override("normal", _sb(C_SAND, C_SAND, 0))
	b.add_theme_stylebox_override("hover", _sb(Color("fff3cd"), Color("fff3cd"), 0))
	b.add_theme_stylebox_override("pressed", _sb(C_GOLD, C_GOLD, 0))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _ignore_mouse(n: Node) -> void:
	if n is Control and not (n is BaseButton) and not (n is Slider) and not (n is ScrollContainer):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in n.get_children():
		_ignore_mouse(c)


## Anchor a control to a screen point. Setting `position` after the anchors put several widgets off screen.
func _pin(c: Control, preset: Control.LayoutPreset, at: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = at.x
	c.offset_right = at.x
	c.offset_top = at.y
	c.offset_bottom = at.y


## Row of exclusive toggle buttons.
func _chip_row(parent: Node, key: String, labels: Array, cb: Callable, size := 15) -> void:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 5)
	row.add_theme_constant_override("v_separation", 5)
	parent.add_child(row)
	var group := ButtonGroup.new()
	var arr: Array = []
	for i in labels.size():
		var b := Button.new()
		b.text = str(labels[i])
		b.toggle_mode = true
		b.button_group = group
		b.custom_minimum_size = Vector2(0, 32)
		b.add_theme_font_size_override("font_size", size)
		b.pressed.connect(cb.bind(i))
		row.add_child(b)
		arr.append(b)
	chips[key] = arr


func _set_chip(key: String, idx: int) -> void:
	var arr: Array = chips[key]
	for i in arr.size():
		(arr[i] as Button).set_pressed_no_signal(i == idx)


# ------------------------------------------------------------------ build
func build(m: Node) -> void:
	main = m
	layer = 10
	theme_res = _make_theme()
	root = Control.new()
	root.theme = theme_res
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var vg := ColorRect.new()
	vg.set_anchors_preset(Control.PRESET_FULL_RECT)
	vg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vsh := Shader.new()
	vsh.code = VIGNETTE
	var vmat := ShaderMaterial.new()
	vmat.shader = vsh
	vg.material = vmat
	root.add_child(vg)
	root.move_child(vg, 0)
	overlay = Control.new()
	overlay.set_script(load("res://scripts/hud_overlay.gd"))
	overlay.main = main
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(overlay)
	_build_session_hud()
	_build_inspect()
	_build_setup()
	_build_pause()
	_build_results_shell()


func _build_session_hud() -> void:
	# top bar
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.position = Vector2(0, 10)
	root.add_child(pc)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 30)
	pc.add_child(hb)
	var mk := func(cap: String, val: String) -> Array:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -2)
		hb.add_child(v)
		var c := _lbl(cap, 12, v, C_DIM)
		c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var l := _lbl(val, 30, v, C_WHITE)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.custom_minimum_size = Vector2(110, 0)
		return [c, l]
	var a: Array = mk.call("ЗАЙ", "100 м")
	v_dist = a[1]
	a = mk.call("ҮЛДСЭН ХУГАЦАА", "1:00")
	c_time = a[0]
	v_time = a[1]
	a = mk.call("ОНОО", "0")
	v_score = a[1]
	a = mk.call("БУУДАЛТ", "0")
	v_shots = a[1]
	top_bar = pc
	# top-left status
	var tl := VBoxContainer.new()
	tl.position = Vector2(18, 14)
	root.add_child(tl)
	status_l = _lbl("", 18, tl, C_WHITE, true)
	status2_l = _lbl("", 16, tl, C_ORANGE, true)
	hint_l = _lbl("", 14, tl, C_DIM, true)
	# wind labels under the dial drawn by the overlay
	var wb := VBoxContainer.new()
	wb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	wb.position = Vector2(-206, 160)
	wb.custom_minimum_size = Vector2(190, 0)
	root.add_child(wb)
	wind_box = wb
	wind_speed_l = _lbl("", 26, wb, C_WHITE, true)
	wind_speed_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wind_from_l = _lbl("", 15, wb, C_SAND, true)
	wind_from_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wind_cross_l = _lbl("", 15, wb, C_SAND, true)
	wind_cross_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	wind_aid_l = _lbl("", 15, wb, C_ORANGE, true)
	wind_aid_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# match loading steps, under the middle of the screen
	load_box = PanelContainer.new()
	load_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	load_box.add_theme_stylebox_override("panel", _sb(Color(C_CHAR, 0.82), Color(C_GOLD, 0.6), 12))
	root.add_child(load_box)
	load_l = _lbl("", 19, load_box, C_SAND)
	load_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pin(load_box, Control.PRESET_CENTER, Vector2(0, 130))
	load_box.grow_horizontal = Control.GROW_DIRECTION_BOTH

	# bottom-right ammo
	ammo_l = _lbl("30", 48, root, C_WHITE, true)
	_pin(ammo_l, Control.PRESET_BOTTOM_RIGHT, Vector2(-20, -44))
	ammo_l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	ammo_l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	gun_l = _lbl("", 18, root, C_SAND, true)
	_pin(gun_l, Control.PRESET_BOTTOM_RIGHT, Vector2(-20, -12))
	gun_l.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	gun_l.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# bottom-left: last shot readout above the overlay's target monitor
	last_l = _lbl("", 16, root, C_WHITE, true)
	_pin(last_l, Control.PRESET_BOTTOM_LEFT, Vector2(18, -276))
	# live target monitor: where every shot landed, since holes are too small to see at range
	var mp := PanelContainer.new()
	mp.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	mp.position = Vector2(18, -246)
	root.add_child(mp)
	var mv := VBoxContainer.new()
	mv.add_theme_constant_override("separation", 2)
	mp.add_child(mv)
	_lbl("БАЙН ДЭЛГЭЦ", 11, mv, C_GOLD)
	monitor = ResultsManager.TargetMap.new()
	monitor.custom_minimum_size = Vector2(190, 190)
	monitor.show_numbers = false
	mv.add_child(monitor)
	_ignore_mouse(mp)
	monitor_panel = mp
	# centre message
	msg_l = _lbl("", 96, root, C_WHITE, true)
	_pin(msg_l, Control.PRESET_CENTER, Vector2(0, -190))
	msg_l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	msg_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_l.custom_minimum_size = Vector2(600, 0)
	# action buttons
	action_box = HBoxContainer.new()
	_pin(action_box, Control.PRESET_CENTER_BOTTOM, Vector2(0, -100))
	action_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	action_box.custom_minimum_size = Vector2(600, 0)
	action_box.alignment = BoxContainer.ALIGNMENT_CENTER
	action_box.add_theme_constant_override("separation", 12)
	root.add_child(action_box)
	btn["send"] = _accent_btn("БАЙ ИЛГЭЭХ", action_box, func() -> void: send_pressed.emit(), C_SAND)
	btn["back"] = _btn("ЦЭС", action_box, func() -> void: menu_pressed.emit(), 16, 54)
	btn["retrieve"] = _accent_btn("БАЙГ ТАТАХ", action_box, func() -> void: retrieve_pressed.emit(), C_SAND)
	btn["return"] = _accent_btn("БАЙГ БУЦААХ", action_box, func() -> void: return_pressed.emit(), C_GOLD)
	btn["results"] = _accent_btn("ДҮН", action_box, func() -> void: results_pressed.emit(), C_GOLD)
	btn["fresh"] = _btn("ШИНЭ ЦААС", action_box, func() -> void: fresh_paper_pressed.emit(), 16, 54)
	btn["newsession"] = _accent_btn("ШИНЭ ТОГЛОЛТ", action_box, func() -> void: new_session_pressed.emit(), C_GOLD)
	for k in btn:
		btn[k].custom_minimum_size.x = 210
	_ignore_mouse(pc)


func _build_inspect() -> void:
	var pc := PanelContainer.new()
	_pin(pc, Control.PRESET_CENTER_RIGHT, Vector2(-20, 0))
	pc.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.custom_minimum_size = Vector2(330, 0)
	root.add_child(pc)
	inspect_panel = pc
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	pc.add_child(v)
	_lbl("БАЙ ШАЛГАХ", 14, v, C_GOLD)
	inspect_head = _lbl("", 24, v, C_ORANGE)
	inspect_sum = _lbl("", 22, v, C_WHITE)
	inspect_hit = _lbl("", 26, v, Color(0.42, 0.9, 0.36))
	inspect_miss = _lbl("", 26, v, Color(1.0, 0.32, 0.26))


## One framed, centred menu page with a title. Returns the box its contents go in.
func _page(id: String, title: String, title_size: int) -> VBoxContainer:
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	setup_root.add_child(cc)
	pages[id] = cc
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(700, 560)
	panel.add_theme_stylebox_override("panel", _sb(Color(C_CHAR, 0.55), Color(0, 0, 0, 0), 0))
	cc.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	panel.add_child(margin)
	panel.add_child(UIStyle.Frame.new())
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 9)
	margin.add_child(v)
	_lbl(title, title_size, v, C_SAND, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return v


func show_page(id: String) -> void:
	page = id
	for k in pages:
		(pages[k] as Control).visible = k == id


func _spacer(parent: Node, h: int) -> void:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	parent.add_child(c)


func _build_setup() -> void:
	setup_root = Control.new()
	setup_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(setup_root)
	var dim := ColorRect.new()
	var sh := Shader.new()
	sh.code = UIStyle.BACKDROP
	var mat := ShaderMaterial.new()
	mat.shader = sh
	dim.material = mat
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	setup_root.add_child(dim)

	var home := _page("home", "RANGE MASTER", 52)
	_spacer(home, 30)
	home.add_theme_constant_override("separation", 12)
	btn["play"] = _banner("ТОГЛОХ", home, func() -> void: show_page("play"))
	btn["match"] = _banner("ТЭМЦЭЭН", home, func() -> void: match_pressed.emit())
	btn["profile"] = _banner("ПРОФАЙЛ", home, func() -> void: profile_pressed.emit())
	btn["about"] = _banner("ТУХАЙ", home, func() -> void: show_page("about"))
	btn["exit"] = _banner("ГАРАХ", home, func() -> void: quit_pressed.emit())
	_spacer(home, 24)
	_lbl("Хувилбар : " + VERSION, 13, home, C_SAND).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var about := _page("about", "ТУХАЙ", 40)
	_spacer(about, 20)
	var txt := _lbl("Range Master бол нэгдүгээр этгээдийн буудлагын талбайн симулятор.\n\nЗэвсэг, байрлал, зайгаа сонгоод 1 минутын дотор цаасан бай буудна. Дараа нь байгаа татаж авчран оноогоо шалгана.\n\nЗүүн товч: буудах  ·  Баруун: онилох\nДугуй доош: цэнэглэх  ·  Дунд товч: цэс", 17, about, C_SAND)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	txt.custom_minimum_size = Vector2(540, 0)
	_spacer(about, 40)
	_banner("БУЦАХ", about, func() -> void: show_page("home"))

	# two halves: the chosen weapon on the left, the choices on the right
	var outer := _page("play", "", 1)
	outer.get_child(0).queue_free()
	var margin := outer.get_parent() as MarginContainer
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	var halves := HBoxContainer.new()
	halves.add_theme_constant_override("separation", 22)
	outer.add_child(halves)
	gun_card = GunCard.new()
	halves.add_child(gun_card)
	halves.add_child(VSeparator.new())
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(500, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 9)
	halves.add_child(v)
	_lbl("БУУДЛАГЫН ТОХИРГОО", 30, v, C_SAND, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_lbl("ЗЭВСЭГ", 14, v, C_GOLD)
	var gl: Array = []
	for k in Data.GUN_ORDER:
		gl.append(Data.GUNS[k].name)
	_chip_row(v, "gun", gl, func(i: int) -> void:
		main.cfg.gun = Data.GUN_ORDER[i]
		main._fit_distance()
		_cfg_changed(), 18)

	_lbl("ТАЛБАЙ", 14, v, C_GOLD)
	_chip_row(v, "place", Data.PLACE_NAMES, func(i: int) -> void:
		main.cfg.place = Data.PLACES[i]
		main._fit_distance()
		_cfg_changed(), 18)

	stance_box = VBoxContainer.new()
	stance_box.add_theme_constant_override("separation", 10)
	v.add_child(stance_box)
	_lbl("БАЙРЛАЛ", 14, stance_box, C_GOLD)
	var sl: Array = []
	for k in Data.STANCE_ORDER:
		sl.append(Data.STANCES[k].name)
	_chip_row(stance_box, "stance", sl, func(i: int) -> void:
		main.cfg.stance = Data.STANCE_ORDER[i]
		_cfg_changed(), 18)

	_lbl("БУУДАХ ЗАЙ", 14, v, C_GOLD)
	# one row per place: the hall is shorter than the countryside
	for place in Data.PLACES:
		var list: Array = Data.INDOOR_DISTANCES if place == "indoor" else Data.MENU_DISTANCES
		var dl: Array = []
		for d in list:
			dl.append("%d м" % d)
		_chip_row(v, ("dist" if place == "field" else "dist_indoor"), dl, func(i: int) -> void:
			main.cfg.dist = list[i]
			_cfg_changed(), 18)

	# equal-width, tall buttons: easy to hit with the mouse
	for key in ["gun", "place", "stance", "dist", "dist_indoor"]:
		for b in chips[key]:
			b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.custom_minimum_size = Vector2(0, 44)

	_spacer(v, 6)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 96)
	v.add_child(foot)
	_banner("БУЦАХ", foot, func() -> void: show_page("home"), 20, 130)
	_banner("ЭХЛЭХ", foot, func() -> void: start_pressed.emit(), 24, 160)
	show_page(page)


func _build_pause() -> void:
	pause_root = Control.new()
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(pause_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.06, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.add_child(cc)
	var pc := PanelContainer.new()
	pc.custom_minimum_size = Vector2(380, 0)
	cc.add_child(pc)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	var t := _lbl("ТҮР ЗОГССОН", 44, v, C_SAND)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_accent_btn("Үргэлжлүүлэх", v, func() -> void: resume_pressed.emit(), C_SAND)
	btn["cease"] = _btn("Буудлага зогсоох / байг татах", v, func() -> void:
		resume_pressed.emit()
		cease_pressed.emit(), 20, 50)
	btn["restart"] = _btn("Дахин эхлэх", v, func() -> void: restart_pressed.emit(), 20, 50)
	_btn("Үндсэн цэс", v, func() -> void: menu_pressed.emit(), 20, 50)
	_lbl("ДҮРСНИЙ ЧАНАР", 13, v, C_DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_chip_row(v, "gfx_p", GraphicsQuality.names(), func(i: int) -> void:
		_set_gfx(i))
	pause_root.visible = false


func _build_results_shell() -> void:
	results_root = Control.new()
	results_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(results_root)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.05, 0.06, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	results_root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	results_root.add_child(cc)
	results_holder = PanelContainer.new()
	cc.add_child(results_holder)
	results_root.visible = false


# ------------------------------------------------------------------ setup screen sync
var _time_col := Color(0, 0, 0, 0)


## Theme overrides rebuild the control's style; only touch it when the colour actually changes.
func _set_time_col(c: Color) -> void:
	if c != _time_col:
		_time_col = c
		v_time.add_theme_color_override("font_color", c)


func _set_gfx(i: int) -> void:
	main.cfg.gfx = GraphicsQuality.sanitize(i)
	sync_gfx()
	gfx_changed.emit()


func sync_gfx() -> void:
	_set_chip("gfx_p", int(main.cfg.gfx))


func _cfg_changed() -> void:
	sync_setup()
	setup_changed.emit()


func sync_setup() -> void:
	var c: Dictionary = main.cfg
	_set_chip("gun", Data.GUN_ORDER.find(c.gun))
	gun_card.show_gun(c.gun)
	_set_chip("stance", Data.STANCE_ORDER.find(c.stance))
	_set_chip("place", Data.PLACES.find(c.place))
	stance_box.visible = c.place == "field"
	for place in Data.PLACES:
		chips[("dist" if place == "field" else "dist_indoor")][0].get_parent().visible = c.place == place
		var all: Array = Data.INDOOR_DISTANCES if place == "indoor" else Data.MENU_DISTANCES
		var row: Array = chips["dist" if place == "field" else "dist_indoor"]
		for i in row.size():
			row[i].visible = all[i] in Data.distances(place, c.gun)
		_set_chip(("dist" if place == "field" else "dist_indoor"), all.find(int(c.dist)))
	sync_gfx()


# ------------------------------------------------------------------ per frame
func refresh() -> void:
	var s: SessionManager = main.session
	var st := s.state
	setup_root.visible = (st == "menu")
	pause_root.visible = (st == "pause")
	if pause_root.visible:
		sync_gfx()
		btn["cease"].visible = s.paused_from == "play" and s.is_paper() and not main.match_mgr.must_keep_shooting()
	results_root.visible = (st == "results")
	var in_session := st != "menu" and st != "results"
	var playing_ui := in_session
	top_bar.visible = playing_ui
	status_l.get_parent().visible = false  # top-left status text hidden
	wind_box.visible = playing_ui and st != "inspect" and st != "preview"
	ammo_l.visible = (st == "play" or st == "count" or st == "pause" or st == "deploy")
	gun_l.visible = ammo_l.visible
	load_box.visible = ammo_l.visible and main.load_step > 0 and main.load_step < 4 and main.session.state in ["count", "play"]
	if load_box.visible:
		var steps := ["1 сумыг магазинд хий", "Магазиныг бууд залга", "Замгийг тат"]
		var full: int = main.ammo - (1 if main.load_step == 1 else 0)
		load_l.text = "ЦЭНЭГЛЭЛТ %d / 3\nR товч: %s\nМагазин:  %s" % [main.load_step, steps[main.load_step - 1], "▮".repeat(full) + "▯".repeat(main.ammo - full)]
	last_l.visible = playing_ui and s.is_paper()
	monitor_panel.visible = playing_ui and s.is_paper() and (st == "return" or st == "standby")
	if monitor_panel.visible and (_monitor_n != main.target.hits.size() or _monitor_type != main.target.type or _monitor_n < 0):
		_monitor_n = main.target.hits.size()
		_monitor_type = main.target.type
		monitor.set_data(main.target)
	overlay.visible = true
	if not in_session:
		msg_l.text = ""
		action_box.visible = false
		inspect_panel.visible = false
		return
	var paper := s.is_paper()
	# top bar
	v_dist.text = ("%d м" % int(main.session_distance)) if paper else "ТАЛБАЙ"
	if s.timed:
		c_time.text = "ҮЛДСЭН ХУГАЦАА"
		v_time.text = Data.fmt_time(s.time_left)
		_set_time_col(C_ORANGE if (s.time_left < 10.0 and st == "play") else C_WHITE)
	else:
		c_time.text = "ӨНГӨРСӨН"
		v_time.text = "%d:%02d" % [int(s.elapsed) / 60, int(s.elapsed) % 60]
		_set_time_col(C_WHITE)
	v_score.text = main.score_text()
	v_shots.text = str(s.shots.size()) if paper else "%d / %d" % [s.hits, s.shots.size()]
	status_l.text = main.mode_line()
	status2_l.text = main.target_status() if paper else ""
	hint_l.text = main.hint_text()
	# wind
	var w: WindManager = main.wind
	wind_speed_l.text = "%.1f м/с" % w.speed
	wind_from_l.text = "%s зүгээс" % w.from_clock() if w.speed > 0.15 else "намуун"
	wind_cross_l.text = "хөндлөн салхи %s %.1f" % ["→" if w.vec.x > 0.0 else "←", absf(w.vec.x)]
	if main.cfg.aid and paper and st != "inspect":
		var pr: Dictionary = main.shooting.predict(main.cfg.gun, main.session_distance)
		wind_aid_l.text = "хазайлт %s %.0f см" % ["→" if pr.x > 0.0 else "←", absf(pr.x) * 100.0]
	else:
		wind_aid_l.text = ("ШУУРГА" if w.is_gusting() else "")
	ammo_l.text = "…" if main.reload_t > 0.0 else "%d / %d" % [main.ammo, main.reserve]
	var g: Dictionary = Data.GUNS[main.cfg.gun]
	gun_l.text = g.name
	last_l.text = main.last_shot_text
	# centre message
	var msg: String = main.center_message()
	if msg_l.text != msg:
		msg_l.text = msg
	var want := 96 if (st == "count" or (st == "play" and msg == "ГАЛ")) else 44
	if want != _msg_size:
		_msg_size = want
		msg_l.add_theme_font_size_override("font_size", want)
	# action buttons
	var cf := st == "ceasefire"
	var ins := st == "inspect"
	var sb := st == "standby"
	var pre := st == "preview"
	action_box.visible = cf or ins or sb or pre
	btn["send"].visible = pre
	btn["send"].disabled = not main.retrieval.at_home()
	btn["back"].visible = pre
	btn["retrieve"].visible = cf
	btn["retrieve"].disabled = main.shooting.in_flight() > 0
	btn["return"].visible = ins
	btn["results"].visible = ins or sb
	btn["results"].text = "ДҮН ҮЗЭХ" if (s.finished or sb) else "ДУУСГАХ"
	btn["fresh"].visible = ins and not s.timed
	btn["newsession"].visible = sb
	inspect_panel.visible = ins


## Totals only: no per-bullet rows.
func fill_inspect() -> void:
	var tm: TargetManager = main.target
	var total := 0.0
	for hit in tm.hits:
		total += hit.score
	var fired: int = maxi(main.session.shots.size() - main.paper_shot_base, tm.hits.size())
	var pts := ("%.1f" % total) if tm.type == "competition" else str(int(total))
	var mx := tm.max_per_shot() * float(fired)
	inspect_head.text = "ДҮН  %s / %s оноо" % [pts, ("%.1f" % mx) if tm.type == "competition" else str(int(mx))] if fired > 0 else "БУУДААГҮЙ"
	inspect_sum.text = "Буудсан: %d" % fired
	inspect_hit.text = "Оносон: %d" % tm.scoring_count()
	inspect_miss.text = "Алдсан: %d" % (fired - tm.scoring_count())
	tm.select_hit(0)


# ------------------------------------------------------------------ results screen
func show_results(res: Dictionary, new_record: bool) -> void:
	for c in results_holder.get_children():
		c.queue_free()
	var paper: bool = res.paper
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	results_holder.add_child(outer)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	outer.add_child(head)
	var gl := _lbl(str(res.grade), 64, head, C_ORANGE)
	gl.custom_minimum_size = Vector2(64, 0)
	gl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", -2)
	head.add_child(hv)
	_lbl("ТОГЛОЛТЫН ДҮН" + ("   ·   ШИНЭ АМЖИЛТ" if new_record else ""), 26, hv, C_SAND)
	var sub := "%s · %s" % [res.mode_name, res.gun]
	if paper:
		sub += " · %d м · %s бай %d см" % [int(res.distance), res.target_name, int(round(res.size_cm))]
	_lbl(sub, 13, hv, C_GOLD)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	outer.add_child(cols)
	var grid := GridContainer.new()
	grid.columns = 1
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 7)
	cols.add_child(grid)
	var stat := func(cap: String, val: String, col: Color = C_WHITE) -> void:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -3)
		v.custom_minimum_size = Vector2(170, 0)
		grid.add_child(v)
		_lbl(cap, 12, v, C_DIM)
		_lbl(val, 22, v, col)
	var score_txt := ("%.1f" % res.score) if (paper and res.target_type == "competition") else str(int(res.score))
	stat.call("НИЙТ БУУДАЛТ", str(res.shots))
	stat.call("НИЙТ ОНОО", score_txt, C_ORANGE)
	stat.call("ЗАЙ", ("%d м" % int(res.distance)) if paper else "талбайн бай")
	stat.call("АЛДСАН СУМ", "%d" % res.misses)
	stat.call("ДУНДАЖ ОНОВЧ", "%.0f %%" % res.accuracy)
	if paper:
		var mv := VBoxContainer.new()
		cols.add_child(mv)
		var map := ResultsManager.TargetMap.new()
		map.custom_minimum_size = Vector2(260, 260)
		map.set_data(main.target)
		mv.add_child(map)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	outer.add_child(foot)
	var b1 := _accent_btn("ШИНЭ ТОГЛОЛТ", foot, func() -> void: new_session_pressed.emit(), C_SAND, 20, 52)
	b1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if paper:
		var b2 := _btn("БАЙГ ШАЛГАХ", foot, func() -> void: inspect_pressed.emit(), 18, 52)
		b2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn("Гарах", foot, func() -> void: quit_pressed.emit(), 16, 52).custom_minimum_size.x = 90
