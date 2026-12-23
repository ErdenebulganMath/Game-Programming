class_name TargetManager
extends Node3D
## The paper target: frame + paper sheet (procedural shader), scoring, persistent bullet holes, group statistics
## and the inspection overlay. `root` is the node that gets attached to the electric carrier; the paper centre
## sits at root's origin, the sheet faces +Z (toward the shooter).

const MAX_HOLES := 600
const HOLE_VIS := 0.022          # visual hole diameter (m): a little bigger than a real bullet so it reads

var type := "circle"
var size_m := 0.5                 # outer scoring ring diameter (silhouette: nominal scale)
var R := 0.25
var sheet := Vector2(0.6, 0.6)
var backer := Vector2(0.72, 0.72)
var distance := 100.0
var root: Node3D
var hits: Array = []              # persistent record of every bullet that went through the paper
var active := false

var _paper_mat: ShaderMaterial
var _holes: MultiMeshInstance3D
var _hole_tex: ImageTexture
var _sil_cache := {}
var _sel: Node3D                  # highlight ring on the selected hole (inspection)
var selected := 0                 # shot number of the highlighted hole, 0 = none
var _numbers: Node3D
var _sway := 0.0
var _sway_v := 0.0
var _frame: Node3D

# silhouette geometry, in units of the paper HEIGHT (x right, y up, origin = paper centre)
const SIL_ASPECT := 0.70
const SIL_D_TORSO := [Vector2(-0.33, -0.49), Vector2(0.33, -0.49), Vector2(0.33, 0.12), Vector2(0.25, 0.22), Vector2(0.10, 0.25), Vector2(-0.10, 0.25), Vector2(-0.25, 0.22), Vector2(-0.33, 0.12)]
const SIL_C_TORSO := [Vector2(-0.27, -0.46), Vector2(0.27, -0.46), Vector2(0.27, 0.11), Vector2(0.20, 0.185), Vector2(0.085, 0.21), Vector2(-0.085, 0.21), Vector2(-0.20, 0.185), Vector2(-0.27, 0.11)]
const SIL_HEAD := Vector2(0.0, 0.335)
const SIL_A_CENTER := Vector2(0.0, 0.025)

# torso target of the indoor hall, in units of the paper HEIGHT (x right, y up, origin = paper centre)
const TORSO_SHEET := Vector2(0.585, 0.9)    # metres
const TORSO_CENTER := Vector2(0.0, -0.139)  # red centre on the chest
const TORSO_HEAD := Vector2(0.0, 0.347)
const TORSO_BODY := [Vector2(-0.245, -0.43), Vector2(0.24, -0.43), Vector2(0.222, 0.092), Vector2(0.14, 0.13), Vector2(0.045, 0.167), Vector2(-0.045, 0.167), Vector2(-0.14, 0.139), Vector2(-0.21, 0.097), Vector2(-0.226, 0.07)]
static var _torso_tex: ImageTexture


func _ready() -> void:
	_ensure()


func _ensure() -> void:
	if root != null:
		return
	root = Node3D.new()
	root.name = "TargetRoot"
	add_child(root)
	_hole_tex = _make_hole_texture()


# ------------------------------------------------------------------ build
func configure(new_type: String, new_size: float, dist: float) -> void:
	_ensure()
	type = new_type
	distance = dist
	size_m = new_size if new_size > 0.0 else Data.auto_target_size(dist)
	R = size_m * 0.5
	if type == "torso":
		sheet = TORSO_SHEET
		size_m = TORSO_SHEET.x
		R = size_m * 0.5
	elif type == "silhouette":
		var h := size_m * 1.45
		sheet = Vector2(h * SIL_ASPECT, h)
	else:
		sheet = Vector2(size_m * 1.18, size_m * 1.18)
	backer = sheet + (Vector2(0.03, 0.03) if type == "torso" else Vector2(0.14, 0.14))
	hits.clear()
	_rebuild()


func _rebuild() -> void:
	for c in root.get_children():
		c.queue_free()
	_sel = null
	selected = 0
	_numbers = null
	var wood := MeshKit.mat(Color(0.50, 0.38, 0.25), 0.95)
	var wood_d := MeshKit.mat(Color(0.32, 0.23, 0.15), 0.95)
	var steel := MeshKit.mat(Color(0.55, 0.57, 0.6), 0.35, 0.85)
	if type == "torso":
		wood = MeshKit.mat(Color(0.05, 0.05, 0.055), 0.8)
		wood_d = wood
	_frame = Node3D.new()
	root.add_child(_frame)
	# backer board and timber border
	_box(_frame, Vector3(backer.x, backer.y, 0.03), Vector3(0, 0, -0.06), wood)
	var bw := 0.012 if type == "torso" else 0.045
	_box(_frame, Vector3(backer.x + bw, bw, 0.06), Vector3(0, backer.y * 0.5, -0.02), wood_d)
	_box(_frame, Vector3(backer.x + bw, bw, 0.06), Vector3(0, -backer.y * 0.5, -0.02), wood_d)
	_box(_frame, Vector3(bw, backer.y + bw, 0.06), Vector3(-backer.x * 0.5, 0, -0.02), wood_d)
	_box(_frame, Vector3(bw, backer.y + bw, 0.06), Vector3(backer.x * 0.5, 0, -0.02), wood_d)
	# rear battens
	_box(_frame, Vector3(0.07, backer.y, 0.05), Vector3(-backer.x * 0.3, 0, -0.1), wood_d)
	_box(_frame, Vector3(0.07, backer.y, 0.05), Vector3(backer.x * 0.3, 0, -0.1), wood_d)
	# paper sheet
	var pm := PlaneMesh.new()
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = sheet
	var paper := MeshInstance3D.new()
	paper.mesh = pm
	paper.position = Vector3(0, 0, 0.0)
	paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_paper_mat = Shaders.make(Shaders.PAPER)
	_paper_mat.set_shader_parameter("sheet", sheet)
	_paper_mat.set_shader_parameter("radius", R)
	if type == "torso":
		_paper_mat.set_shader_parameter("mode", 2)
		_paper_mat.set_shader_parameter("art", torso_texture())
	elif type == "silhouette":
		_paper_mat.set_shader_parameter("mode", 2)
		_paper_mat.set_shader_parameter("art", _silhouette_texture())
	else:
		_paper_mat.set_shader_parameter("mode", 1 if type == "competition" else 0)
	paper.material_override = _paper_mat
	_frame.add_child(paper)
	# clips
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			_box(_frame, Vector3(0.05, 0.03, 0.012), Vector3(sx * (sheet.x * 0.5 - 0.02), sy * (sheet.y * 0.5 - 0.012), 0.006), steel, false)
	# bullet holes
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	mm.mesh = qm
	mm.instance_count = MAX_HOLES
	mm.visible_instance_count = 0
	_holes = MultiMeshInstance3D.new()
	_holes.multimesh = mm
	var hm := StandardMaterial3D.new()
	hm.albedo_texture = _hole_tex
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	hm.alpha_scissor_threshold = 0.5
	hm.cull_mode = BaseMaterial3D.CULL_DISABLED
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_holes.material_override = hm
	_holes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_frame.add_child(_holes)
	if type != "silhouette" and type != "torso":
		_build_numbers()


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


func _build_numbers() -> void:
	_numbers = Node3D.new()
	_frame.add_child(_numbers)
	var band := R / 10.0
	for n in range(1, 10):
		var r := R * float(10 - n) / 10.0 + band * 0.5
		for dir in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			var l := Label3D.new()
			l.text = str(n)
			l.font_size = 64
			l.pixel_size = (band * 0.62) / 64.0
			l.shaded = false
			l.double_sided = false
			var white_bg := true
			if type == "competition":
				white_bg = n <= 6
			l.modulate = Color(0.05, 0.05, 0.05) if white_bg else Color(0.95, 0.94, 0.9)
			l.outline_size = 0
			l.position = Vector3(dir.x * r, dir.y * r, 0.002)
			l.visibility_range_end = 40.0 + R * 160.0
			_numbers.add_child(l)


func _make_hole_texture() -> ImageTexture:
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var v := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5)
			var r := v.length() / (n * 0.5)
			var a := atan2(v.y, v.x)
			var jag := 0.80 + 0.20 * sin(a * 5.0 + 1.3) * cos(a * 3.0) + 0.08 * sin(a * 13.0)
			var col := Color(0, 0, 0, 0)
			if r < 0.40 * jag:
				col = Color(0.03, 0.03, 0.03, 1.0)
			elif r < 0.78 * jag:
				col = Color(0.74, 0.72, 0.64, 1.0).lerp(Color(0.20, 0.19, 0.17, 1.0), clampf((0.55 - r) / 0.3, 0.0, 1.0))
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ silhouette
static func _in_poly(p: Vector2, poly: Array) -> bool:
	var inside := false
	var j := poly.size() - 1
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[j]
		if (a.y > p.y) != (b.y > p.y) and p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x:
			inside = not inside
		j = i
	return inside


## 0 = outside, 1 = D, 2 = C, 3 = A. `p` is in paper-height units.
static func sil_zone(p: Vector2) -> int:
	# A: centre chest block and the head box
	if absf(p.x) <= 0.105 and p.y >= -0.10 and p.y <= 0.15:
		return 3
	if p.distance_to(SIL_HEAD) <= 0.055:
		return 3
	if _in_poly(p, SIL_C_TORSO) or p.distance_to(SIL_HEAD) <= 0.105:
		return 2
	if _in_poly(p, SIL_D_TORSO) or p.distance_to(SIL_HEAD) <= 0.145:
		return 1
	return 0


func _silhouette_texture() -> ImageTexture:
	if _sil_cache.has("tex"):
		return _sil_cache.tex
	var w := 308
	var h := 440
	var zones := PackedByteArray()
	zones.resize(w * h)
	for y in h:
		for x in w:
			var p := Vector2((float(x) + 0.5) / float(h) - SIL_ASPECT * 0.5, 0.5 - (float(y) + 0.5) / float(h))
			zones[y * w + x] = sil_zone(p)
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var fills := [Color(0, 0, 0, 0), Color(0.74, 0.60, 0.42, 1), Color(0.67, 0.53, 0.36, 1), Color(0.60, 0.46, 0.30, 1)]
	for y in h:
		for x in w:
			var z: int = zones[y * w + x]
			var c: Color = fills[z]
			var edge := false
			for o in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				var nx: int = x + o.x
				var ny: int = y + o.y
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var zn: int = zones[ny * w + nx]
				if zn != z and (z > 0 or zn > 0):
					edge = true
			if edge:
				c = Color(0.06, 0.06, 0.06, 1.0)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	_sil_cache["tex"] = tex
	return tex


# ------------------------------------------------------------------ torso (indoor hall)
static func _oval(p: Vector2, c: Vector2, rx: float, ry: float) -> float:
	return Vector2((p.x - c.x) / rx, (p.y - c.y) / ry).length()


## Points 0..10 at `p` (paper-height units). 0 = white paper.
static func torso_points(p: Vector2) -> int:
	if p.distance_to(TORSO_HEAD) <= 0.028:
		return 10
	var head := _oval(p, TORSO_HEAD, 0.062, 0.094) <= 1.0
	var neck := absf(p.x) <= 0.043 and p.y >= 0.14 and p.y <= 0.28
	var body := _in_poly(p, TORSO_BODY)
	if not (head or neck or body):
		return 0
	if head or neck:
		return 7
	var rings := [Vector2(0.053, 0.082), Vector2(0.09, 0.13), Vector2(0.13, 0.188), Vector2(0.17, 0.245), Vector2(0.21, 0.30)]
	for i in rings.size():
		if _oval(p, TORSO_CENTER, rings[i].x, rings[i].y) <= 1.0:
			return 10 - i
	return 5


static func torso_texture() -> ImageTexture:
	if _torso_tex != null:
		return _torso_tex
	var h := 720
	var w := int(round(h * TORSO_SHEET.x / TORSO_SHEET.y))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var white := Color(0.97, 0.97, 0.96)
	var black := Color(0.075, 0.045, 0.045)
	var line := Color(0.46, 0.34, 0.34)
	var red := Color(0.88, 0.07, 0.05)
	var px := 1.0 / h
	var aspect := TORSO_SHEET.x / TORSO_SHEET.y
	for y in h:
		for x in w:
			var p := Vector2((float(x) + 0.5) * px - aspect * 0.5, 0.5 - (float(y) + 0.5) * px)
			var z := torso_points(p)
			var c := white if z == 0 else black
			# zone borders: the oval rings on the body and the head
			if z > 0:
				for o in [Vector2(4, 0), Vector2(0, 4)]:
					var zn := torso_points(p + o * px)
					if zn > 0 and zn != z:
						c = line
			if z == 10:
				c = red
			if absf(p.y - TORSO_CENTER.y) < 0.0022 and absf(p.x) > 0.06 and absf(p.x) < 0.2 and z > 0:
				c = line
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	_torso_tex = ImageTexture.create_from_image(img)
	return _torso_tex


# ------------------------------------------------------------------ scoring
## Score a point on the paper. `local` is metres from the paper centre (x right, y up).
func score_at(local: Vector2, bullet_r: float) -> Dictionary:
	var d := local.length()
	var res := {"ring": 0, "score": 0.0, "label": "АЛДСАН", "d": d, "acc": 0.0, "scoring": false}
	if type == "torso":
		var tp := local / sheet.y
		var best := torso_points(tp)
		# a bullet edge touching a higher zone counts
		for k in 8:
			var a := TAU * float(k) / 8.0
			best = maxi(best, torso_points(tp + Vector2(cos(a), sin(a)) * (bullet_r / sheet.y)))
		res.ring = best
		res.score = float(best)
		res.scoring = best > 0
		res.label = str(best) if best > 0 else "АЛДСАН"
		res.acc = clampf(1.0 - (tp - TORSO_CENTER).length() / 0.4, 0.0, 1.0) if best > 0 else 0.0
		return res
	if type == "silhouette":
		var p := local / sheet.y
		var z := sil_zone(p)
		# a bullet edge touching a higher zone counts: test the bullet outline too
		for k in 8:
			var a := TAU * float(k) / 8.0
			z = maxi(z, sil_zone(p + Vector2(cos(a), sin(a)) * (bullet_r / sheet.y)))
		var pts := {0: 0.0, 1: 1.0, 2: 3.0, 3: 5.0}
		var names := {0: "АЛДСАН", 1: "D", 2: "C", 3: "A"}
		res.score = pts[z]
		res.ring = z
		res.label = names[z]
		res.scoring = z > 0
		var dd := (local / sheet.y - SIL_A_CENTER).length()
		res.acc = clampf(1.0 - dd / 0.34, 0.0, 1.0) if z > 0 else 0.0
		return res
	var t := maxf(0.0, d - bullet_r) / R
	if t >= 1.0:
		return res
	var f := t * 10.0
	var ring := 10 - int(floor(f))
	ring = clampi(ring, 1, 10)
	res.ring = ring
	res.scoring = true
	res.acc = clampf(1.0 - d / R, 0.0, 1.0)
	if type == "competition":
		res.score = snappedf(float(ring) + 0.9 * (1.0 - (f - floor(f))), 0.1)
		res.label = "%.1f" % res.score
		if ring == 10 and t < 0.05:
			res.label += " X"
	else:
		res.score = float(ring)
		res.label = str(ring)
	return res


## Holes that earned points. A hole in the blank paper round the target is kept and drawn, but counts as a miss.
func scoring_count() -> int:
	return hits.filter(func(h: Dictionary) -> bool: return h.scoring).size()


func max_per_shot() -> float:
	return float(Data.TARGET_TYPES[type].max)


## Segment test against the sheet / frame. Returns {} or {"kind", "local", "t", "world"}.
func test_segment(p0: Vector3, p1: Vector3) -> Dictionary:
	if not active or not root.is_inside_tree() or not root.visible:
		return {}
	var inv := root.global_transform.affine_inverse()
	var a := inv * p0
	var b := inv * p1
	if a.z < 0.0 or b.z >= 0.0:
		return {}
	var t := a.z / (a.z - b.z)
	var q := a.lerp(b, t)
	var lp := Vector2(q.x, q.y)
	var kind := ""
	if absf(lp.x) <= sheet.x * 0.5 and absf(lp.y) <= sheet.y * 0.5:
		kind = "paper"
	elif absf(lp.x) <= backer.x * 0.5 + 0.02 and absf(lp.y) <= backer.y * 0.5 + 0.02:
		kind = "frame"
	else:
		return {}
	return {"kind": kind, "local": lp, "t": t, "world": root.global_transform * Vector3(q.x, q.y, 0.0)}


## Record a bullet hole. Returns the hit dictionary that was stored.
func register_hit(local: Vector2, bullet_r: float, shot_no: int, extra := {}) -> Dictionary:
	var sc := score_at(local, bullet_r)
	var h := {"n": shot_no, "pos": local, "score": sc.score, "ring": sc.ring, "label": sc.label, "d": sc.d,
		"acc": sc.acc, "scoring": sc.scoring}
	h.merge(extra)
	hits.append(h)
	var i := hits.size() - 1
	if i < MAX_HOLES:
		var mm := _holes.multimesh
		var rot := randf() * TAU
		var s := HOLE_VIS * randf_range(0.9, 1.15)
		var b := Basis.from_euler(Vector3(0, 0, rot)).scaled(Vector3(s, s, s))
		mm.set_instance_transform(i, Transform3D(b, Vector3(local.x, local.y, 0.003 + float(i) * 0.00002)))
		mm.visible_instance_count = mini(hits.size(), MAX_HOLES)
	_sway_v += 0.9 + randf() * 0.4
	return h


func clear_holes() -> void:
	hits.clear()
	select_hit(0)
	if _holes != null:
		_holes.multimesh.visible_instance_count = 0


## Re-create the instances from the stored hit list (proves hits survive a trip on the carrier).
func rebuild_holes_from_hits() -> void:
	if _holes == null:
		return
	var mm := _holes.multimesh
	for i in mini(hits.size(), MAX_HOLES):
		var p: Vector2 = hits[i].pos
		var s := HOLE_VIS
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(p.x, p.y, 0.003 + float(i) * 0.00002)))
	mm.visible_instance_count = mini(hits.size(), MAX_HOLES)


func hole_count_visible() -> int:
	return _holes.multimesh.visible_instance_count if _holes != null else 0


func update(dt: float) -> void:
	if absf(_sway) > 0.0005 or absf(_sway_v) > 0.001:
		_sway_v += (-_sway * 160.0 - _sway_v * 7.0) * dt
		_sway += _sway_v * dt * 0.01
		_sway = clampf(_sway, -0.04, 0.04)
		root.rotation.x = _sway
	elif root.rotation.x != 0.0:
		root.rotation.x = 0.0


# ------------------------------------------------------------------ group statistics
func group_stats() -> Dictionary:
	var pts: Array = []
	for h in hits:
		pts.append(h.pos)
	var n := pts.size()
	var res := {"n": n, "cx": 0.0, "cy": 0.0, "mean_r": 0.0, "radius": 0.0, "spread": 0.0, "moa": 0.0, "mil": 0.0}
	if n == 0:
		return res
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(n)
	res.cx = c.x
	res.cy = c.y
	var mr := 0.0
	var mx := 0.0
	for p in pts:
		var dd := (p as Vector2).distance_to(c)
		mr += dd
		mx = maxf(mx, dd)
	res.mean_r = mr / float(n)
	res.radius = mx
	var spread := 0.0
	if n >= 2:
		var lim := mini(n, 250)
		for i in lim:
			for j in range(i + 1, lim):
				spread = maxf(spread, (pts[i] as Vector2).distance_to(pts[j]))
	res.spread = spread
	var dist := maxf(1.0, distance)
	res.moa = spread / dist * 3437.75
	res.mil = spread / dist * 1000.0
	return res


# ------------------------------------------------------------------ inspection
## Highlight one bullet hole (by shot number) with a bright ring on the paper; 0 or an unknown number clears it.
func select_hit(n: int) -> void:
	if _sel != null:
		_sel.queue_free()
		_sel = null
	selected = 0
	if n <= 0 or _frame == null:
		return
	for h in hits:
		if h.n == n:
			selected = n
			_sel = Node3D.new()
			_frame.add_child(_sel)
			var rr := maxf(0.02, size_m * 0.03)
			var rm := MeshInstance3D.new()
			rm.mesh = MeshKit.ring(rr, rr + maxf(0.004, size_m * 0.007), 32)
			rm.material_override = MeshKit.unshaded(Color(0.2, 0.9, 1.0, 0.98))
			rm.position = Vector3(h.pos.x, h.pos.y, 0.013)
			rm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_sel.add_child(rm)
			return


## Plain-words description of one hit for the inspection panel.
func describe_hit(n: int) -> String:
	for h in hits:
		if h.n == n:
			var p: Vector2 = h.pos
			return "Сум %d  ·  %s  ·  төвөөс %.1f см\n%s  ·  %s  ·  нислэг %.2f с" % [n, (str(h.label) if h.scoring else "онооны гадна"), p.length() * 100.0, offset_words(p), "оноотой" if h.scoring else "оноогүй", float(h.get("tof", 0.0))]
	return ""


static func offset_words(p: Vector2) -> String:
	return "%.1f см %s, %.1f см %s" % [absf(p.x) * 100.0, "баруун" if p.x >= 0.0 else "зүүн", absf(p.y) * 100.0, "дээш" if p.y >= 0.0 else "доош"]
