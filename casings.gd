class_name Casings
extends Node3D
## Ejected cartridge cases: 7.62x39 (olive steel), 9x19 (brass) and 7.62x54R (rimmed brass). Pooled; they tumble,
## bounce on the bench or the ground and stay there until the next session.

const POOL := 140          # more than the largest load (120 rounds), so a session's cases all stay
const SCALE := 2.6         # oversized so they read on screen
const BENCH_TOP := 0.985   # ShootingStation.TABLE_H + 0.035

## profile rings from head to mouth: [mm along the case, radius mm, colour]
const BRASS := Color(0.78, 0.60, 0.27)
const STEEL := Color(0.62, 0.58, 0.32)
const SOOT := Color(0.38, 0.28, 0.17)
const DARK := Color(0.07, 0.06, 0.04)
const SHAPES := {
	"rifle": [[0, 5.6, STEEL], [1.4, 5.7, STEEL], [1.8, 4.8, STEEL], [2.8, 4.8, STEEL], [3.6, 5.65, STEEL], [30.0, 5.05, STEEL], [33.5, 4.3, STEEL], [38.7, 4.3, STEEL]],
	"pistol": [[0, 4.7, BRASS], [1.3, 4.98, BRASS], [1.7, 4.4, BRASS], [2.6, 4.4, BRASS], [3.4, 4.96, BRASS], [19.15, 4.82, BRASS]],
	"sniper": [[0, 7.0, BRASS], [1.6, 7.2, BRASS], [1.7, 6.2, BRASS], [39.0, 5.8, BRASS], [43.5, 4.3, BRASS], [53.7, 4.3, SOOT]],
}
## ejection port in weapon space (origin on the bore at the rear of the receiver / slide)
const PORT := {"rifle": Vector3(0.02, 0.022, -0.21), "pistol": Vector3(0.018, 0.008, -0.07), "sniper": Vector3(0.03, 0.012, -0.14)}

var meshes: Dictionary = {}
var pool: Array = []
var next := 0


func build() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.metallic = 0.7
	mat.roughness = 0.35
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	for id in SHAPES:
		meshes[id] = _mesh(SHAPES[id], mat)
	for i in POOL:
		var mi := MeshInstance3D.new()
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		pool.append({"node": mi, "v": Vector3.ZERO, "spin": Vector3.ZERO, "moving": false})


func _mesh(prof: Array, mat: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mid: float = prof[-1][0] * 0.5
	var mouth: float = prof[-1][1]
	var rings: Array = [[0.0, 0.0, prof[0][2]]]                    # head face
	rings.append_array(prof)
	rings.append([prof[-1][0], mouth - 0.6, DARK])                 # lip
	rings.append([4.0, mouth - 0.7, DARK])                         # inside of the empty case
	rings.append([4.0, 0.0, DARK])
	_revolve(st, rings, mid)
	_revolve(st, [[-0.15, 0.0, BRASS], [-0.15, 2.2, BRASS], [0.0, 2.4, DARK]], mid)   # primer
	st.generate_normals()
	st.set_material(mat)
	return st.commit()


## Revolve rings around the local Z axis (head at +Z, mouth towards -Z).
func _revolve(st: SurfaceTool, rings: Array, mid: float) -> void:
	const SEG := 14
	for i in rings.size() - 1:
		for s in SEG:
			var q: Array = []
			for k in [[i, s], [i + 1, s], [i + 1, s + 1], [i, s], [i + 1, s + 1], [i, s + 1]]:
				var r: Array = rings[k[0]]
				var a := TAU * float(k[1]) / SEG
				q.append([Vector3(cos(a) * r[1], sin(a) * r[1], mid - r[0]) * 0.001 * SCALE, r[2]])
			for v in q:
				st.set_smooth_group(-1)
				st.set_color(v[1])
				st.add_vertex(v[0])


func eject(gun_id: String, gun_xf: Transform3D, view: Basis) -> void:
	var c: Dictionary = pool[next]
	next = (next + 1) % POOL
	var n: MeshInstance3D = c.node
	n.mesh = meshes[gun_id]
	n.global_transform = Transform3D(gun_xf.basis.orthonormalized(), gun_xf * (PORT[gun_id] as Vector3))
	# out to the right, up and forward, so it comes down on the bench (or floor) where the shooter can see it
	c.v = view * Vector3(randf_range(0.65, 1.0), randf_range(0.9, 1.3), randf_range(-1.5, -1.05))
	c.spin = Vector3(randf_range(-18, 18), randf_range(8, 22), randf_range(-18, 18))
	c.moving = true
	n.visible = true


var bench := true                 # false while the bench is cleared away (prone)


func update(dt: float) -> void:
	for c in pool:
		if not c.moving:
			continue
		var n: MeshInstance3D = c.node
		var before := n.global_position
		c.v += Vector3(0, -9.8, 0) * dt
		var p: Vector3 = before + (c.v as Vector3) * dt
		var floor_y := maxf(ShootingStation.DECK_Y, Terrain.height_at(p.x, p.z))
		if bench and absf(p.x) < 1.35 and absf(p.z - ShootingStation.TABLE_Z) < 0.4 and before.y >= BENCH_TOP:
			floor_y = BENCH_TOP
		floor_y += 0.008
		n.rotate_x(c.spin.x * dt)
		n.rotate_y(c.spin.y * dt)
		n.rotate_z(c.spin.z * dt)
		if p.y <= floor_y:
			p.y = floor_y
			c.v = Vector3(c.v.x * 0.55, -c.v.y * 0.35, c.v.z * 0.55)
			c.spin *= 0.5
			if c.v.y < 0.25:       # at rest, lying on its side
				c.moving = false
				n.rotation = Vector3(0, n.rotation.y, 0)
		n.global_position = p


func clear() -> void:
	next = 0
	for c in pool:
		c.moving = false
		(c.node as Node3D).visible = false


func count() -> int:
	return pool.filter(func(c: Dictionary) -> bool: return (c.node as Node3D).visible).size()
