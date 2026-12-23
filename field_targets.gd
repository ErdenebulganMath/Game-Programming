class_name FieldTargets
extends Node3D
## The original Classic / Moving / Flying modes, moved out of main.gd.
## Round wooden targets (still, popping up or sliding on rails) and clay discs thrown from trap houses.
## Hit detection now receives bullet path segments (see ShootingManager) instead of a straight ray.

const DISC_SPEED_NOTE := 0.0

var main: Node
var targets: Array = []
var discs: Array = []
var rails := {}
var traps: Node3D
var launch_t := 1.0
var active := false


func build(m: Node) -> void:
	main = m
	var tex_n := _target_texture(false)
	var tex_g := _target_texture(true)
	var hole_img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			hole_img.set_pixel(x, y, Color(0.05, 0.05, 0.05, 1.0) if Vector2(x - 15.5, y - 15.5).length() < 14.0 else Color(0, 0, 0, 0))
	var hole_tex := ImageTexture.create_from_image(hole_img)
	for i in 7:
		var root := Node3D.new()
		root.visible = false
		add_child(root)
		var head := Node3D.new()
		root.add_child(head)
		var face := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(2, 2)
		face.mesh = q
		var fm := StandardMaterial3D.new()
		fm.albedo_texture = tex_n
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		fm.cull_mode = BaseMaterial3D.CULL_DISABLED
		fm.roughness = 0.7
		face.material_override = fm
		head.add_child(face)
		var hole := MeshInstance3D.new()
		var hq := QuadMesh.new()
		hq.size = Vector2(2, 2)
		hole.mesh = hq
		var hm := StandardMaterial3D.new()
		hm.albedo_texture = hole_tex
		hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hole.material_override = hm
		hole.visible = false
		head.add_child(hole)
		var post := _box(Vector3(0.06, 1.0, 0.06), Vector3.ZERO, Color("6b4a2c"), root, 0.8)
		targets.append({"root": root, "head": head, "face": face, "hole": hole, "post": post, "mat": fm,
			"tex_n": tex_n, "tex_g": tex_g, "x": 0.0, "y": 2.0, "z": -20.0, "r": 0.5, "vx": 0.0,
			"down": 0.0, "a": 0.0, "gold": false})
	var dm := CylinderMesh.new()
	dm.top_radius = 0.22
	dm.bottom_radius = 0.22
	dm.height = 0.06
	for i in 8:
		var m2 := MeshInstance3D.new()
		m2.mesh = dm
		m2.material_override = MeshKit.mat(Color("ff7a30"), 0.5)
		m2.visible = false
		add_child(m2)
		discs.append({"m": m2, "v": Vector3.ZERO, "on": false, "g": 9.0, "gold": false, "tr": 0.0})
	_build_rails()


func _box(size: Vector3, pos: Vector3, col: Color, parent: Node, rough := 0.85, metal := 0.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = MeshKit.mat(col, rough, metal)
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build_rails() -> void:
	# timber gantries with steel rails for the Moving mode, one set per weapon; trap houses for Flying
	for k in Data.LANES_Z.keys():
		var g := Node3D.new()
		g.visible = false
		add_child(g)
		rails[k] = g
		for i in 5:
			var lz: float = -float(Data.LANES_Z[k][i])
			var ly: float = Data.LANES_Y[i]
			_box(Vector3(24, 0.09, 0.09), Vector3(0, ly - 1.05, lz - 0.12), Color("6f7782"), g, 0.5, 0.7)
			_box(Vector3(24, 0.16, 0.3), Vector3(0, 0.08, lz - 0.12), Color("5b4a36"), g, 0.9)
			for x in [-12.0, -6.0, 0.0, 6.0, 12.0]:
				_box(Vector3(0.14, ly - 1.0, 0.14), Vector3(x, (ly - 1.0) / 2.0, lz - 0.12), Color("5b4a36"), g, 0.9)
	traps = Node3D.new()
	add_child(traps)
	for s in [-1.0, 1.0]:
		_box(Vector3(1.4, 0.9, 1.4), Vector3(s * 11.2, 0.45, 0.0), Color("5b4a36"), traps, 0.9)
		_box(Vector3(1.5, 0.12, 1.5), Vector3(s * 11.2, 0.96, 0.0), Color("3f4a52"), traps, 0.6, 0.3)
		_box(Vector3(0.2, 0.2, 1.3), Vector3(s * 11.2, 1.1, 0.0), Color("e0b020"), traps)
	traps.visible = false


func _target_texture(gold: bool) -> ImageTexture:
	var n := 128
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var a := Color("f2f0e6") if not gold else Color("fff0a8")
	var b := Color("d0402a") if not gold else Color("e8a812")
	for y in n:
		for x in n:
			var r := Vector2(x - n / 2.0 + 0.5, y - n / 2.0 + 0.5).length() / (n / 2.0)
			var col := Color(0, 0, 0, 0)
			if r <= 1.0:
				var ring := int(r * 10.0)
				col = b if ring % 2 == 0 else a
				if r > 0.96 or absf(r * 10.0 - roundf(r * 10.0)) < 0.03:
					col = Color(0.12, 0.12, 0.12)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ setup / placement
func setup(mode: String, gun: String) -> void:
	active = mode == "classic" or mode == "moving" or mode == "flying"
	var fly := mode == "flying"
	for k in rails:
		rails[k].visible = (mode == "moving" and k == gun)
	traps.visible = fly
	traps.position.z = Data.TRAP_Z[gun]
	for t in targets:
		t.root.visible = false
	for d in discs:
		d.on = false
		d.m.visible = false
	launch_t = 1.0
	if active and not fly:
		for i in targets.size():
			_place(targets[i], i)


func _place(o: Dictionary, i: int) -> void:
	var cfg: Dictionary = main.cfg
	var d: Dictionary = Data.DIFF[cfg.diff]
	var el: float = main.session.elapsed
	o.down = 0.0
	o.a = 0.0
	o.hole.visible = false
	o.gold = el > 3.0 and randf() < 0.12
	o.mat.albedo_texture = o.tex_g if o.gold else o.tex_n
	if cfg.mode == "moving":
		var li := i % 5
		var lz: float = -float(Data.LANES_Z[cfg.gun][li])
		o.z = lz
		o.y = Data.LANES_Y[li]
		o.r = Data.base_r(lz) * d.size * (0.72 if o.gold else 1.0)
		var dir := 1.0 if i % 2 == 1 else -1.0
		var sp: float = (1.4 + li * 0.45 + el * 0.025) * d.speed * (1.6 if o.gold else 1.0)
		o.vx = dir * sp
		if i < 5:
			o.x = randf_range(-9.0, 9.0)
			if el > 0.0:
				o.x = -dir * 10.5
		else:
			var src: Dictionary = targets[i - 5]
			o.x = randf_range(-9.0, -3.0) if src.x > 0.0 else randf_range(3.0, 9.0)
			o.vx = src.vx
	else:
		var b: Array = Data.BAND[cfg.gun]
		var near := i < 3
		var x := 0.0
		var y := 0.0
		var z := 0.0
		var n := 0
		while true:
			z = -randf_range(b[0] if near else b[2], b[1] if near else b[3])
			var w := 5.0 if -z < 15.0 else (8.0 if -z < 30.0 else 10.0)
			x = randf_range(-w, w)
			y = randf_range(1.35, 2.6 if i % 3 != 0 else 3.6)
			n += 1
			var clash := false
			for t in targets:
				if t != o and t.root.visible and absf(t.x / -t.z - x / -z) < (t.r / -t.z + Data.base_r(z) / -z) * 1.2 \
						and absf((t.y - main.EYE) / -t.z - (y - main.EYE) / -z) < 0.07:
					clash = true
					break
			if not clash or n >= 60:
				break
		o.x = x
		o.y = y
		o.z = z
		o.r = Data.base_r(z) * d.size * (0.7 if o.gold else 1.0)
		o.vx = 0.0
		if o.gold or (el > 5.0 and randf() < minf(0.7, el / 70.0) * d.speed * 0.6):
			o.vx = randf_range(0.8, 1.8) * d.speed * (1.8 if o.gold else 1.0) * (1.0 if randf() < 0.5 else -1.0)
	o.root.visible = true
	_sync_target(o)


func _sync_target(o: Dictionary) -> void:
	var moving: bool = main.cfg.mode == "moving"
	var base_y: float = o.y - 1.02 if moving else 0.0
	var h: float = o.y - base_y
	o.root.position = Vector3(o.x, base_y, o.z)
	o.root.rotation.x = o.a
	o.head.position.y = h
	o.head.scale = Vector3.ONE * o.r
	o.post.position = Vector3(0, h / 2.0 - o.r * 0.5, -0.1)
	o.post.scale = Vector3(1, maxf(0.1, h - o.r), 1)


func _launch() -> void:
	var d: Dictionary = {}
	for x in discs:
		if not x.on:
			d = x
			break
	if d.is_empty():
		return
	var cfg: Dictionary = main.cfg
	var el: float = main.session.elapsed
	var s := 1.0 if randf() < 0.5 else -1.0
	var D: Dictionary = Data.DIFF[cfg.diff]
	var k: float = D.speed * (1.0 + minf(0.25, el / 240.0))
	var gold := el > 3.0 and randf() < 0.12
	d.on = true
	d.gold = gold
	d.g = 9.0 * k * k
	(d.m.material_override as StandardMaterial3D).albedo_color = Color("ffc61a") if gold else Color("ff7a30")
	d.m.visible = true
	var tz: float = Data.TRAP_Z[cfg.gun]
	d.m.position = Vector3(s * 11.2, 1.1, tz)
	d.m.scale = Vector3.ONE * ((2.0 if cfg.gun == "sniper" else 1.35) * D.size * (0.75 if gold else 1.0))
	d.v = Vector3(-s * randf_range(7.0, 11.0) * k * (1.15 if gold else 1.0), randf_range(8.5, 11.5) * k, randf_range(-6.0, 2.5) * k)
	main.fx.burst(Vector3(s * 11.2, 1.1, tz), false, Color(0.78, 0.72, 0.6, 0.55))
	main.sfx("throw", -6.0)


func break_disc(d: Dictionary) -> void:
	d.on = false
	d.m.visible = false
	main.fx.burst(d.m.position, true)
	main.fx.burst(d.m.position, false, Color(1.0, 0.48, 0.19, 0.6))
	main.sfx("shatter", -2.0)


# ------------------------------------------------------------------ per frame
func update(dt: float, t: float, playing: bool) -> void:
	var cfg: Dictionary = main.cfg
	if playing and cfg.mode == "flying":
		launch_t -= dt
		if launch_t <= 0.0:
			_launch()
			var el: float = main.session.elapsed
			if el > 20.0 and randf() < [0.2, 0.35, 0.55][cfg.diff]:
				_launch()
			launch_t = [2.4, 1.9, 1.5][cfg.diff] * (1.0 - minf(0.35, el / 150.0))
	if active and cfg.mode != "flying":
		for i in targets.size():
			var o: Dictionary = targets[i]
			if not o.root.visible:
				continue
			if o.down > 0.0:
				o.down -= dt
				o.a = maxf(-1.45, o.a - dt * 7.0)
				if o.down <= 0.0:
					_place(o, i)
					continue
			if o.vx != 0.0 and o.down <= 0.0:
				o.x += o.vx * dt
				var lim := 11.0 if cfg.mode == "moving" else 10.5
				if o.x > lim:
					o.x = lim
					o.vx = -absf(o.vx)
				if o.x < -lim:
					o.x = -lim
					o.vx = absf(o.vx)
			_sync_target(o)
	for d in discs:
		if not d.on:
			continue
		d.v.y -= d.g * dt
		d.m.position += d.v * dt
		d.m.rotation.y += dt * 22.0
		d.m.rotation.x = sin(t * 3.0) * 0.12 + 0.22
		var p: Vector3 = d.m.position
		if p.y < 0.1:
			d.on = false
			d.m.visible = false
			main.fx.burst(Vector3(p.x, 0.1, p.z), false, Color(1.0, 0.48, 0.19, 0.5))
			if main.session.state == "play":
				main.session.combo = 0
		elif absf(p.x) > 24.0:
			d.on = false
			d.m.visible = false


# ------------------------------------------------------------------ bullet interaction
## Earliest hit along the bullet segment p0 -> p1. `trav` = distance flown before p0.
## Returns {} or {"obj", "kind", "frac", "pos", "x", "y", "dist"}.
func test_segment(p0: Vector3, p1: Vector3, trav: float) -> Dictionary:
	if not active:
		return {}
	var best: Dictionary = {}
	var seg := p1 - p0
	var seg_len := seg.length()
	if main.cfg.mode == "flying":
		var bf := 2.0
		for d in discs:
			if not d.on:
				continue
			var c: Vector3 = d.m.position
			var f := clampf((c - p0).dot(seg) / maxf(1e-6, seg.length_squared()), 0.0, 1.0)
			var q := p0 + seg * f
			var dist := trav + seg_len * f
			var rad: float = maxf(0.7, dist * 0.03) * Data.DIFF[main.cfg.diff].size * (0.8 if d.gold else 1.0)
			if q.distance_to(c) < rad and f < bf:
				bf = f
				best = {"obj": d, "kind": "disc", "frac": f, "pos": c, "dist": dist}
	else:
		var bf := 2.0
		for tg in targets:
			if not tg.root.visible or tg.down > 0.0:
				continue
			if p0.z < tg.z or p1.z >= tg.z:
				continue
			var f: float = (p0.z - float(tg.z)) / (p0.z - p1.z)
			var q: Vector3 = p0 + seg * f
			var dd: float = Vector2(q.x - float(tg.x), q.y - float(tg.y)).length()
			if dd <= float(tg.r) and f < bf:
				bf = f
				best = {"obj": tg, "kind": "target", "frac": f, "pos": q, "x": q.x, "y": q.y, "d": dd, "dist": trav + seg_len * f}
	return best


## Score a hit found by test_segment (the logic that used to live in main._shoot).
func apply_hit(hit: Dictionary) -> void:
	var s: SessionManager = main.session
	if hit.kind == "disc":
		var d: Dictionary = hit.obj
		s.combo += 1
		s.max_combo = maxi(s.max_combo, s.combo)
		var pts := int(round(10.0 + hit.dist * 0.3 + minf(8.0, s.combo) * 2.0))
		if d.gold:
			pts *= 3
		main.scored(pts, "+%d%s" % [pts, " АЛТ" if d.gold else ""], d.m.position, Color("ffd54a") if d.gold else Color.WHITE)
		break_disc(d)
		return
	var tg: Dictionary = hit.obj
	var ring := maxi(1, 10 - int(floor(hit.d / tg.r * 10.0)))
	var pts := ring + (2 if main.cfg.mode == "moving" else 0)
	if ring >= 9:
		s.combo += 1
		pts += mini(5, s.combo)
	else:
		s.combo = 0
	s.max_combo = maxi(s.max_combo, s.combo)
	if tg.gold:
		pts *= 3
	if ring == 10:
		s.bull += 1
	tg.hole.position = Vector3((hit.x - tg.x) / tg.r, (hit.y - tg.y) / tg.r, 0.008)
	tg.hole.scale = Vector3.ONE * (0.055 / tg.r)
	tg.hole.visible = true
	tg.down = 1.1
	main.scored(pts, "+%d%s" % [pts, "  ЯГ ТӨВ" if ring == 10 else ""], Vector3(hit.x, hit.y, tg.z), Color("ffd54a") if tg.gold else (Color("ff8a4a") if ring >= 9 else Color.WHITE))
	main.fx.burst(Vector3(hit.x, hit.y, tg.z + 0.1), false, Color(0.72, 0.54, 0.33, 0.6))
	main.fx.burst(Vector3(hit.x, hit.y, tg.z + 0.1), true)
	main.sfx("wood", -3.0)
	main.sfx("ding", -3.0, 1.0)
