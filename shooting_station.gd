class_name ShootingStation
extends Node3D
## The player's firing position: gravel pad and timber deck, roofed bench with weapon rest, ammunition area,
## spotting scope, a wind dial, an information board (distance / wind / timer / score) and a physical control
## panel with RETRIEVE / RETURN / CEASE buttons that can be clicked in the world.
##
## simple = true builds a lighter copy used for the decorative stations further along the range.

signal button_pressed(id: String)

const DECK_Y := 0.10
const TABLE_Z := -1.5
const TABLE_H := 0.95

var simple := false
var _mats := {}
var _labels := {}
var _last_text := {}
var _dial_arrow: Node3D
var _board_arrow: Node3D
var _board: Node3D               # the electronic information board on its posts
var _buttons := {}     # id -> {"mat": StandardMaterial3D, "base": Color, "body": MeshInstance3D}
var _lamp_mats := {}
var _hover := ""
var _press_t := {}
var _bench: Array[Node3D] = []      # the bench and everything lying on it
var bench_visible := true


func _m(key: String, col: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = MeshKit.mat(col, rough, metal)
	return _mats[key]


func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node, rt: float, rb: float, h: float, pos: Vector3, mat: Material, segs := 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _label(parent: Node, txt: String, px: float, col: Color, pos: Vector3, rot := Vector3.ZERO, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.font_size = 64
	l.pixel_size = px / 64.0
	l.modulate = col
	l.outline_size = 0
	l.shaded = false
	l.double_sided = false
	l.horizontal_alignment = align
	l.position = pos
	l.rotation = rot
	parent.add_child(l)
	return l


func build(is_simple := false) -> void:
	simple = is_simple
	var wood := _m("wood", Color(0.47, 0.36, 0.24), 0.95)
	var wood_d := _m("wood_d", Color(0.30, 0.22, 0.15), 0.95)
	var tin := _m("tin", Color(0.42, 0.45, 0.46), 0.5, 0.6)
	var olive := _m("olive", Color(0.27, 0.32, 0.18), 0.75)
	var steel := _m("steel", Color(0.55, 0.57, 0.60), 0.35, 0.85)
	var char := _m("char", Color(0.13, 0.14, 0.16), 0.6, 0.2)
	var sand := _m("sand", Color(0.70, 0.62, 0.44), 1.0)

	# --- ground work: gravel apron + timber deck
	var gm := Shaders.make(Shaders.GRAVEL)
	_box(self, Vector3(15.0, 0.3, 15.0), Vector3(0, -0.12, 5.5), gm, false)
	var deck_m := Shaders.make(Shaders.WOOD)
	deck_m.set_shader_parameter("base", Color(0.36, 0.27, 0.18))
	_box(self, Vector3(9.0, 0.14, 7.4), Vector3(0, DECK_Y - 0.07 + 0.0, 1.9), deck_m)
	for i in 12:
		var plank := _box(self, Vector3(9.0, 0.012, 0.015), Vector3(0, DECK_Y + 0.002, -1.7 + i * 0.62), _m("seam", Color(0.15, 0.11, 0.08), 1.0), false)
		plank.name = "Seam%d" % i
	_box(self, Vector3(9.0, 0.014, 0.12), Vector3(0, DECK_Y + 0.004, -0.55), _m("line", Color(0.93, 0.75, 0.14), 0.9), false)

	# --- roof frame
	for sx in [-2.7, 2.7]:
		_box(self, Vector3(0.16, 3.1, 0.16), Vector3(sx, 1.65, -1.05), wood)
		_box(self, Vector3(0.16, 3.6, 0.16), Vector3(sx, 1.9, 4.1), wood)
	_box(self, Vector3(6.0, 0.18, 0.16), Vector3(0, 3.18, -1.05), wood)
	_box(self, Vector3(6.0, 0.18, 0.16), Vector3(0, 3.68, 4.1), wood)
	for i in 5:
		var rz := lerpf(-1.05, 4.1, float(i) / 4.0)
		var ry := lerpf(3.18, 3.68, float(i) / 4.0)
		_box(self, Vector3(0.1, 0.14, 0.12), Vector3(-2.7, ry - 0.02, rz), wood)
	var roof := _box(self, Vector3(6.6, 0.07, 5.9), Vector3(0, 3.5, 1.55), tin)
	roof.rotation.x = atan2(0.5, 5.15)
	# side dividers (typical bench-rest bays)
	for sx in [-2.6, 2.6]:
		_box(self, Vector3(0.08, 1.25, 2.6), Vector3(sx, 0.75, 0.45), wood)

	# --- bench
	var bench_from := get_child_count()
	var tz := TABLE_Z
	_box(self, Vector3(2.7, 0.07, 0.8), Vector3(0, TABLE_H, tz), Shaders.make(Shaders.WOOD))
	for lx in [-1.25, 1.25]:
		for lz in [-0.32, 0.32]:
			_box(self, Vector3(0.08, TABLE_H - DECK_Y, 0.08), Vector3(lx, DECK_Y + (TABLE_H - DECK_Y) * 0.5, tz + lz), wood_d)
	_box(self, Vector3(2.5, 0.05, 0.06), Vector3(0, 0.42, tz + 0.32), wood_d)
	var top_y := TABLE_H + 0.035

	# weapon rest: two sandbags and a front rest block
	# black rubber shooting mat under everything
	_box(self, Vector3(2.5, 0.008, 0.74), Vector3(0, top_y + 0.004, tz), _m("rubber", Color(0.17, 0.175, 0.165), 0.9), false)
	var burlap := Shaders.make(Shaders.CANVAS)
	for i in 2:
		var bag := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.2
		sph.height = 0.2
		sph.radial_segments = 14
		sph.rings = 6
		bag.mesh = sph
		bag.material_override = burlap
		bag.scale = Vector3(1.25, 0.75, 0.8)
		bag.position = Vector3(-0.22 + i * 0.44, top_y + 0.08, tz - 0.12)
		add_child(bag)
	_box(self, Vector3(0.12, 0.2, 0.3), Vector3(0.0, top_y + 0.1, tz + 0.12), _m("restblock", Color(0.20, 0.22, 0.16), 0.6, 0.3))
	_label(self, "ТУЛГУУР", 0.07, Color(0.9, 0.85, 0.65), Vector3(0.0, top_y + 0.003, tz + 0.28), Vector3(-PI / 2.0, 0, 0))

	# ammunition area (left)
	_box(self, Vector3(0.40, 0.012, 0.30), Vector3(-0.95, top_y + 0.006, tz + 0.04), _m("mat", Color(0.16, 0.2, 0.12), 1.0), false)
	_box(self, Vector3(0.34, 0.22, 0.17), Vector3(-1.02, top_y + 0.12, tz - 0.05), olive)
	_box(self, Vector3(0.30, 0.03, 0.02), Vector3(-1.02, top_y + 0.24, tz - 0.05), steel)
	for i in 3:
		_box(self, Vector3(0.12, 0.06, 0.08), Vector3(-0.78 + (i % 2) * 0.13, top_y + 0.035 + (i / 2) * 0.062, tz + 0.12), _m("ammobox", Color(0.72, 0.6, 0.32), 0.9))
	for i in 9:
		var brass := _cyl(self, 0.006, 0.006, 0.04, Vector3(-0.96 + (i % 5) * 0.03, top_y + 0.007, tz + 0.2 + (i / 5) * 0.03), _m("brass", Color(0.80, 0.62, 0.22), 0.3, 0.9), 6)
		brass.rotation.z = PI / 2.0
	for i in 2:
		_box(self, Vector3(0.04, 0.12, 0.09), Vector3(-1.2 + i * 0.07, top_y + 0.06, tz + 0.16), char)
	_label(self, "СУМ", 0.05, Color(0.9, 0.85, 0.65), Vector3(-0.95, top_y + 0.003, tz + 0.31), Vector3(-PI / 2.0, 0, 0))

	if not simple:
		# soft warm fill so the roofed bench is not a black hole against the bright range
		var fill := OmniLight3D.new()
		fill.light_color = Color(1.0, 0.92, 0.80)
		fill.light_energy = 0.7
		fill.omni_range = 6.0
		fill.shadow_enabled = false
		fill.position = Vector3(0.0, 2.7, 0.2)
		add_child(fill)

	if simple:
		_build_target_stand()
		return

	# spotting scope on a mini tripod (right)
	var sc := Node3D.new()
	sc.position = Vector3(0.78, top_y, tz - 0.06)
	add_child(sc)
	for i in 3:
		var a := TAU * float(i) / 3.0
		var leg := _cyl(sc, 0.006, 0.006, 0.3, Vector3(cos(a) * 0.07, 0.13, sin(a) * 0.07), steel, 5)
		leg.rotation = Vector3(sin(a) * 0.35, 0.0, -cos(a) * 0.35)
	var tube := _cyl(sc, 0.04, 0.05, 0.38, Vector3(0, 0.3, -0.04), char, 14)
	tube.rotation.x = PI / 2.0 + 0.04
	var eye := _cyl(sc, 0.025, 0.03, 0.08, Vector3(0, 0.31, 0.2), char, 10)
	eye.rotation.x = PI / 2.0 + 0.04
	_box(sc, Vector3(0.05, 0.02, 0.2), Vector3(0, 0.37, -0.05), olive)
	# logbook, pen, mug
	_box(self, Vector3(0.22, 0.02, 0.3), Vector3(0.38, top_y + 0.01, tz + 0.05), _m("book", Color(0.55, 0.12, 0.10), 0.8))
	_box(self, Vector3(0.2, 0.004, 0.28), Vector3(0.38, top_y + 0.0225, tz + 0.05), _m("paper", Color(0.9, 0.88, 0.8), 1.0), false)
	_cyl(self, 0.04, 0.035, 0.09, Vector3(0.05, top_y + 0.045, tz + 0.27), _m("mug", Color(0.78, 0.78, 0.72), 0.4), 12)

	# wind dial lying on the bench (arrow points where the wind is blowing)
	var dial := Node3D.new()
	dial.position = Vector3(-0.35, top_y + 0.01, tz + 0.25)
	add_child(dial)
	var disc := _cyl(dial, 0.13, 0.13, 0.015, Vector3.ZERO, char, 24)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pv := Node3D.new()
	pv.position = Vector3(0, 0.012, 0)
	dial.add_child(pv)
	var flat := Node3D.new()
	flat.rotation.x = -PI / 2.0
	pv.add_child(flat)
	var am := MeshInstance3D.new()
	am.mesh = MeshKit.arrow()
	am.scale = Vector3(0.20, 0.20, 1.0)
	am.material_override = MeshKit.unshaded(Color(0.95, 0.55, 0.15))
	flat.add_child(am)
	_dial_arrow = pv
	_label(dial, "САЛХИ", 0.035, Color(0.9, 0.85, 0.65), Vector3(0, 0.014, 0.17), Vector3(-PI / 2.0, 0, 0))

	_build_panel(top_y, tz)
	for i in range(bench_from, get_child_count()):
		var n := get_child(i)
		if n is Node3D and not n is Light3D:
			_bench.append(n)
	_build_board()


func _build_target_stand() -> void:
	# decorative paper target on posts 50 m downrange of a secondary station
	var wood := _m("wood", Color(0.47, 0.36, 0.24), 0.95)
	var root := Node3D.new()
	root.position = Vector3(0, 0, -50.0)
	root.name = "TargetStand"
	add_child(root)
	_box(root, Vector3(0.12, 2.2, 0.12), Vector3(-0.45, 1.1, 0), wood)
	_box(root, Vector3(0.12, 2.2, 0.12), Vector3(0.45, 1.1, 0), wood)
	_box(root, Vector3(1.1, 0.9, 0.04), Vector3(0, 1.55, 0.05), wood)
	var pm := PlaneMesh.new()
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = Vector2(0.8, 0.8)
	var paper := MeshInstance3D.new()
	paper.mesh = pm
	var sm := Shaders.make(Shaders.PAPER)
	sm.set_shader_parameter("mode", 0)
	sm.set_shader_parameter("sheet", Vector2(0.8, 0.8))
	sm.set_shader_parameter("radius", 0.34)
	paper.material_override = sm
	paper.position = Vector3(0, 1.55, 0.085)
	root.add_child(paper)


func _build_panel(top_y: float, tz: float) -> void:
	var char := _m("char", Color(0.13, 0.14, 0.16), 0.6, 0.2)
	var panel := Node3D.new()
	panel.position = Vector3(1.2, top_y + 0.02, tz + 0.12)
	panel.rotation.x = 0.35
	add_child(panel)
	_box(panel, Vector3(0.52, 0.04, 0.3), Vector3(0, 0.0, 0), char)
	_box(panel, Vector3(0.54, 0.02, 0.32), Vector3(0, -0.02, 0), _m("panelrim", Color(0.55, 0.46, 0.26), 0.7))
	var defs := [
		{"id": "retrieve", "txt": "ТАТАХ", "col": Color(0.30, 0.62, 0.22), "x": -0.17},
		{"id": "return", "txt": "БУЦААХ", "col": Color(0.85, 0.50, 0.14), "x": 0.0},
		{"id": "cease", "txt": "ЗОГСОО", "col": Color(0.74, 0.16, 0.12), "x": 0.17},
	]
	for d in defs:
		var mat := MeshKit.mat(d.col, 0.4, 0.1)
		mat.emission_enabled = true
		mat.emission = d.col
		mat.emission_energy_multiplier = 0.0
		var body := _cyl(panel, 0.045, 0.05, 0.03, Vector3(d.x, 0.03, 0.02), mat, 16)
		var sb := StaticBody3D.new()
		sb.collision_layer = 1 << 3
		sb.collision_mask = 0
		sb.set_meta("btn", d.id)
		var cs := CollisionShape3D.new()
		var sh := CylinderShape3D.new()
		sh.radius = 0.07
		sh.height = 0.08
		cs.shape = sh
		sb.add_child(cs)
		sb.position = Vector3(d.x, 0.04, 0.02)
		panel.add_child(sb)
		_label(panel, d.txt, 0.032, Color(0.92, 0.9, 0.8), Vector3(d.x, 0.022, 0.12), Vector3(-PI / 2.0, 0, 0))
		_buttons[d.id] = {"mat": mat, "base": d.col, "body": body}
	# status lamps
	var lamp_defs := [{"id": "idle", "col": Color(0.2, 1.0, 0.3), "x": -0.2}, {"id": "moving", "col": Color(1.0, 0.65, 0.1), "x": -0.14}]
	for l in lamp_defs:
		var lm := MeshKit.mat(l.col * 0.3, 0.4)
		lm.emission_enabled = true
		lm.emission = l.col
		lm.emission_energy_multiplier = 0.2
		var lamp := MeshInstance3D.new()
		var sph := SphereMesh.new()
		sph.radius = 0.014
		sph.height = 0.028
		sph.radial_segments = 8
		sph.rings = 4
		lamp.mesh = sph
		lamp.material_override = lm
		lamp.position = Vector3(l.x, 0.028, -0.1)
		panel.add_child(lamp)
		_lamp_mats[l.id] = {"mat": lm, "col": l.col}
	_label(panel, "БАЙ ЗӨӨГЧ", 0.026, Color(0.9, 0.85, 0.65), Vector3(0.06, 0.022, -0.1), Vector3(-PI / 2.0, 0, 0))


func _build_board() -> void:
	var char := _m("char", Color(0.13, 0.14, 0.16), 0.6, 0.2)
	var root := Node3D.new()
	root.position = Vector3(-1.75, 0.0, -2.75)
	root.rotation.y = atan2(1.75, 2.75)   # board front (+Z) faces the shooter at the origin
	add_child(root)
	_board = root
	_box(root, Vector3(0.1, 2.0, 0.1), Vector3(-0.42, 1.0, -0.05), _m("wood", Color(0.47, 0.36, 0.24), 0.95))
	_box(root, Vector3(0.1, 2.0, 0.1), Vector3(0.42, 1.0, -0.05), _m("wood", Color(0.47, 0.36, 0.24), 0.95))
	_box(root, Vector3(1.12, 0.92, 0.05), Vector3(0, 1.55, 0.0), _m("boardrim", Color(0.55, 0.46, 0.26), 0.7))
	_box(root, Vector3(1.06, 0.86, 0.06), Vector3(0, 1.55, 0.005), char)
	var sand := Color(0.88, 0.80, 0.60)
	var dim := Color(0.76, 0.68, 0.46)
	var org := Color(1.0, 0.62, 0.20)
	var z := 0.04
	_labels["head"] = _label(root, "1-Р ЭГНЭЭ · ГАЛЫН ШУГАМ", 0.052, dim, Vector3(0, 1.93, z))
	var rows := [["ЗАЙ", "dist"], ["САЛХИ", "wind"], ["ХУГАЦАА", "time"], ["ОНОО", "score"], ["БУУДАЛТ", "shots"], ["БАЙ", "status"]]
	for i in rows.size():
		var y := 1.80 - i * 0.125
		_label(root, rows[i][0], 0.05, dim, Vector3(-0.49, y, z), Vector3.ZERO, HORIZONTAL_ALIGNMENT_LEFT)
		_labels[rows[i][1]] = _label(root, "--", 0.075, org if i != 5 else sand, Vector3(0.49, y, z), Vector3.ZERO, HORIZONTAL_ALIGNMENT_RIGHT)
	# arrow in the wind row (up = downrange, right = right)
	var piv := Node3D.new()
	piv.position = Vector3(-0.04, 1.80 - 0.125, z + 0.005)
	root.add_child(piv)
	var am := MeshInstance3D.new()
	am.mesh = MeshKit.arrow()
	am.scale = Vector3(0.1, 0.1, 1.0)
	am.material_override = MeshKit.unshaded(Color(0.95, 0.55, 0.15))
	piv.add_child(am)
	_board_arrow = piv


func set_bench_visible(v: bool) -> void:
	if v == bench_visible:
		return
	bench_visible = v
	for n in _bench:
		n.visible = v


## Matches are shot without the electronic board.
func set_board_visible(v: bool) -> void:
	if _board:
		_board.visible = v


func update_display(info: Dictionary) -> void:
	if simple:
		return
	_set_text("head", info.get("head", "1-Р ЭГНЭЭ · ГАЛЫН ШУГАМ"))
	_set_text("dist", info.get("dist", "--"))
	_set_text("wind", info.get("wind", "--"))
	_set_text("time", info.get("time", "--"))
	_set_text("score", info.get("score", "--"))
	_set_text("shots", info.get("shots", "--"))
	_set_text("status", info.get("status", "--"))
	if info.has("wind_dir"):
		var phi: float = info.wind_dir
		_dial_arrow.rotation.y = phi
		_board_arrow.rotation.z = phi
		var sc: float = clampf(0.06 + float(info.get("wind_speed", 0.0)) * 0.012, 0.05, 0.18)
		_board_arrow.scale = Vector3.ONE * (sc / 0.1) * 0.8
		_dial_arrow.scale = Vector3.ONE * clampf(0.5 + float(info.get("wind_speed", 0.0)) * 0.08, 0.4, 1.3)


func _set_text(key: String, txt: String) -> void:
	if _last_text.get(key, "") == txt:
		return
	_last_text[key] = txt
	(_labels[key] as Label3D).text = txt


## idle = carrier parked at the bench, moving = carrier travelling, off = both dark
func set_lamps(state: String) -> void:
	for k in _lamp_mats:
		var on: bool = (k == state)
		var lm: StandardMaterial3D = _lamp_mats[k].mat
		lm.emission_energy_multiplier = 2.5 if on else 0.15
		lm.albedo_color = (_lamp_mats[k].col as Color) * (1.0 if on else 0.25)


func set_button_enabled(id: String, enabled: bool) -> void:
	if not _buttons.has(id):
		return
	var b: Dictionary = _buttons[id]
	var mat: StandardMaterial3D = b.mat
	mat.emission_energy_multiplier = 1.4 if enabled else 0.0
	mat.albedo_color = (b.base as Color) if enabled else (b.base as Color) * 0.35


func pick_button(cam: Camera3D, mouse: Vector2) -> String:
	if simple:
		return ""
	var from := cam.project_ray_origin(mouse)
	var to := from + cam.project_ray_normal(mouse) * 12.0
	var q := PhysicsRayQueryParameters3D.create(from, to, 1 << 3)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return ""
	return String((hit.collider as Node).get_meta("btn", ""))


func press_visual(id: String) -> void:
	if not _buttons.has(id):
		return
	var body: MeshInstance3D = _buttons[id].body
	var tw := body.create_tween()
	tw.tween_property(body, "position:y", 0.015, 0.06)
	tw.tween_property(body, "position:y", 0.03, 0.12)
