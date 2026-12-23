class_name ShootingManager
extends Node3D
## Live projectiles. Each bullet is integrated every frame (gravity + drag relative to the current wind), so
## wind acts on it for its entire flight and the impact point comes out of the physics. The path is tested as
## line segments against the paper target, the field targets and the terrain, so nothing tunnels even at
## 850 m/s. Bullets are pooled and drawn as a streak.

signal impact(info: Dictionary)

const POOL := 28

var main: Node
var wind: WindManager
var target: TargetManager
var field: FieldTargets
var zero_ang := 0.0
var zero_dist := 100.0
var pool: Array = []
var _drift_key := ""
var _drift_val: Dictionary = {}


func build() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(4, 3, 1.4)
	var bm := BoxMesh.new()
	bm.size = Vector3(1, 1, 1)
	for i in POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.material_override = mat
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		pool.append({"alive": false, "node": mi, "p": Vector3.ZERO, "v": Vector3.ZERO, "last": Vector3.ZERO,
			"trav": 0.0, "t": 0.0, "shot": -1, "drag": 0.001, "fade": 0.0, "streak": true})


func set_zero(gun_id: String, dist: float) -> void:
	var g: Dictionary = Data.GUNS[gun_id]
	zero_dist = dist
	zero_ang = Ballistics.zero_angle(g.vel, g.drag, dist)


func in_flight() -> int:
	var n := 0
	for b in pool:
		if b.alive:
			n += 1
	return n


func clear() -> void:
	for b in pool:
		b.alive = false
		b.fade = 0.0
		(b.node as Node3D).visible = false


func fire(shot_idx: int, origin: Vector3, dir: Vector3, muzzle: Vector3, gun_id: String, streak := true) -> void:
	var g: Dictionary = Data.GUNS[gun_id]
	var b: Dictionary = {}
	for x in pool:
		if not x.alive:
			b = x
			break
	if b.is_empty():
		b = pool[0]
	b.alive = true
	b.p = origin
	b.v = dir.normalized() * float(g.vel)
	b.last = muzzle
	b.trav = 0.0
	b.t = 0.0
	b.shot = shot_idx
	b.drag = g.drag
	b.fade = 0.0
	b.streak = streak
	(b.node as Node3D).visible = streak


func update(dt: float) -> void:
	if dt <= 0.0:
		return
	for b in pool:
		if b.alive:
			_step(b, dt)
			_draw(b)
		elif b.fade > 0.0:
			b.fade -= dt
			if b.fade <= 0.0:
				(b.node as Node3D).visible = false


func _step(b: Dictionary, dt: float) -> void:
	var n := maxi(1, int(ceil(dt / Ballistics.STEP)))
	var sub := dt / float(n)
	for i in n:
		b.v += Ballistics.accel(b.v, wind.vec, b.drag) * sub
		var p0: Vector3 = b.p
		var p1: Vector3 = p0 + (b.v as Vector3) * sub
		var seg_len := p0.distance_to(p1)
		var best_f := 2.0
		var kind := ""
		var data: Dictionary = {}
		if target != null:
			var th := target.test_segment(p0, p1)
			if not th.is_empty():
				best_f = th.t
				kind = th.kind
				data = th
		if field != null:
			var fh := field.test_segment(p0, p1, b.trav)
			if not fh.is_empty() and fh.frac < best_f:
				best_f = fh.frac
				kind = "field"
				data = fh
		var gh := Terrain.height_at(p1.x, p1.z)
		if p1.y <= gh:
			var f := 0.0
			if p0.y > gh:
				f = clampf((p0.y - gh) / maxf(1e-6, p0.y - p1.y), 0.0, 1.0)
			if f < best_f:
				best_f = f
				kind = "ground"
				data = {"world": p0.lerp(p1, f)}
		if main != null and main.is_indoor() and IndoorRange.blocks(p1) and best_f > 1.0:
			kind = "ground"
			data = {"world": p1}
		if kind != "":
			var hit_pos: Vector3 = data.world if data.has("world") else (data.pos if data.has("pos") else p0.lerp(p1, best_f))
			b.p = hit_pos
			b.alive = false
			b.fade = 0.12
			var info := {"shot": b.shot, "kind": kind, "world": hit_pos, "tof": b.t + sub * best_f, "trav": b.trav + seg_len * best_f,
				"data": data}
			_draw(b)
			impact.emit(info)
			return
		b.p = p1
		b.trav += seg_len
		b.t += sub
		if b.t > 9.0 or b.trav > 4500.0 or p1.y < -150.0:
			b.alive = false
			b.fade = 0.05
			impact.emit({"shot": b.shot, "kind": "gone", "world": p1, "tof": b.t, "trav": b.trav, "data": {}})
			return


func _draw(b: Dictionary) -> void:
	if not b.streak:
		return
	var a: Vector3 = b.last
	var c: Vector3 = b.p
	var len := a.distance_to(c)
	var node: MeshInstance3D = b.node
	if len < 0.3:
		return
	var up := Vector3.UP
	if absf((c - a).normalized().y) > 0.99:
		up = Vector3.RIGHT
	var dist := (main.cam as Camera3D).global_position.distance_to(c)
	var w := 0.012 + dist * 0.00045
	node.global_transform = Transform3D(Basis.looking_at(c - a, up).scaled(Vector3(w, w, len)), (a + c) * 0.5)
	node.visible = true
	b.last = c


## Predicted lateral drift (m) and flight time at `dist` for the current wind: used by the HUD wind aid.
func predict(gun_id: String, dist: float) -> Dictionary:
	var key := "%s/%d/%.1f/%.1f/%.1f" % [gun_id, int(dist), wind.vec.x, wind.vec.z, zero_ang * 1000.0]
	if key == _drift_key:
		return _drift_val
	var g: Dictionary = Data.GUNS[gun_id]
	_drift_val = Ballistics.trajectory_at(g.vel, g.drag, zero_ang, dist, wind.vec)
	_drift_key = key
	return _drift_val
