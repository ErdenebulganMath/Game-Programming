class_name FX
extends Node3D
## Pooled dust puffs and sparks (moved out of main.gd unchanged in behaviour).

var dust_pool: Array = []
var spark_pool: Array = []
var dirt_pool: Array = []          # soil kicked up where a bullet strikes the ground
const DIRT_SCALE := 0.4          # overall size of the ground-strike spray
var dirt_i := 0
var pool_i := 0
var spark_i := 0


func build() -> void:
	for i in 10:
		dust_pool.append(_make_particles(false))
		spark_pool.append(_make_particles(true))
		dirt_pool.append(_make_dirt())
		plume_pool.append(_make_plume())
		haze_pool.append(_make_haze())
		speck_pool.append(_make_specks())


func _make_particles(spark: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = 10 if spark else 8
	p.lifetime = 0.45 if spark else 0.9
	p.direction = Vector3(0, 1, 0.4)
	p.spread = 70.0
	p.initial_velocity_min = 2.0 if spark else 0.4
	p.initial_velocity_max = 6.0 if spark else 1.6
	p.gravity = Vector3(0, -10.0 if spark else -0.6, 0)
	var sm := SphereMesh.new()
	sm.radius = 0.035 if spark else 0.14
	sm.height = sm.radius * 2.0
	sm.radial_segments = 6
	sm.rings = 3
	p.mesh = sm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(4, 2.2, 0.7) if spark else Color(0.78, 0.72, 0.6, 0.55)
	if not spark:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	p.material_override = m
	if not spark:
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.6
	add_child(p)
	return p


## Ground strike: soil is blasted up in a fan of billowing dust plumes with flying clods and grit, and a low haze
## rolls out along the ground (see the reference photo). All pools are indexed together by dirt_i.
var plume_pool: Array = []
var haze_pool: Array = []
var speck_pool: Array = []
var _puff_tex: ImageTexture


## Soft, ragged-edged dust sprite (radial falloff multiplied by noise), made once.
func _puff_texture() -> ImageTexture:
	if _puff_tex != null:
		return _puff_tex
	var n := 64
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.06
	noise.fractal_octaves = 3
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x - n * 0.5 + 0.5, y - n * 0.5 + 0.5).length() / (n * 0.5)
			var a := pow(clampf(1.0 - d, 0.0, 1.0), 0.6)
			a *= clampf(0.75 + noise.get_noise_2d(x, y) * 1.2, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_puff_tex = ImageTexture.create_from_image(img)
	return _puff_tex


func _dust_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _puff_texture()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _ramp(cols: Array, offs: Array) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offs)
	g.colors = PackedColorArray(cols)
	return g


## Tall billowing plumes that fan out and grow while they fade.
func _make_plume() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = true
	p.amount = 44
	p.lifetime = 1.4
	p.lifetime_randomness = 0.4
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.25
	p.direction = Vector3.UP
	p.spread = 52.0
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 17.0
	p.damping_min = 30.0
	p.damping_max = 48.0
	p.gravity = Vector3(0, 0.35, 0)
	p.angle_min = 0.0
	p.angle_max = 360.0
	var q := QuadMesh.new()
	q.size = Vector2(1.3, 1.3)
	p.mesh = q
	p.material_override = _dust_material()
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.5
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.55))
	c.add_point(Vector2(0.12, 0.95))
	c.add_point(Vector2(1.0, 1.3))
	p.scale_amount_curve = c
	p.color_ramp = _ramp([Color(0.36, 0.27, 0.17, 1.0), Color(0.55, 0.43, 0.30, 0.92), Color(0.74, 0.64, 0.50, 0.0)], [0.0, 0.25, 1.0])
	add_child(p)
	return p


## Flat haze that rolls outwards along the ground.
func _make_haze() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = true
	p.amount = 22
	p.lifetime = 1.8
	p.lifetime_randomness = 0.35
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.3
	p.direction = Vector3.UP
	p.spread = 90.0
	p.flatness = 0.92
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 12.0
	p.damping_min = 20.0
	p.damping_max = 32.0
	p.gravity = Vector3(0, 0.1, 0)
	p.angle_min = 0.0
	p.angle_max = 360.0
	var q := QuadMesh.new()
	q.size = Vector2(1.7, 1.7)
	p.mesh = q
	p.material_override = _dust_material()
	p.scale_amount_min = 0.8
	p.scale_amount_max = 1.6
	var c := Curve.new()
	c.add_point(Vector2(0.0, 0.6))
	c.add_point(Vector2(0.15, 1.0))
	c.add_point(Vector2(1.0, 1.25))
	p.scale_amount_curve = c
	p.color_ramp = _ramp([Color(0.52, 0.41, 0.29, 0.8), Color(0.64, 0.53, 0.38, 0.6), Color(0.78, 0.68, 0.53, 0.0)], [0.0, 0.3, 1.0])
	add_child(p)
	return p


## Small solid clods that fly up and fall back under gravity (not a drifting cloud).
func _make_dirt() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = true          # so node scale enlarges the whole spray for far hits
	p.amount = 90
	p.lifetime = 1.0
	p.lifetime_randomness = 0.3
	p.direction = Vector3.UP
	p.spread = 48.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 11.0
	p.gravity = Vector3(0, -9.8, 0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.035, 0.045)
	p.mesh = bm
	p.scale_amount_min = 0.4
	p.scale_amount_max = 2.2
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	m.vertex_color_use_as_albedo = true
	m.roughness = 1.0
	p.material_override = m
	p.color_initial_ramp = _ramp([Color(0.25, 0.17, 0.10), Color(0.45, 0.33, 0.20), Color(0.58, 0.47, 0.33)], [0.0, 0.6, 1.0])
	add_child(p)
	return p


## Fine grit and sparkle of dust specks thrown wide.
func _make_specks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 1.0
	p.local_coords = true
	p.amount = 170
	p.lifetime = 1.1
	p.lifetime_randomness = 0.4
	p.direction = Vector3.UP
	p.spread = 68.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 16.0
	p.damping_min = 6.0
	p.damping_max = 12.0
	p.gravity = Vector3(0, -7.0, 0)
	var sm := SphereMesh.new()
	sm.radius = 0.014
	sm.height = 0.028
	sm.radial_segments = 4
	sm.rings = 2
	p.mesh = sm
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.6
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	p.material_override = m
	p.color_initial_ramp = _ramp([Color(0.38, 0.28, 0.18), Color(0.62, 0.5, 0.36), Color(0.8, 0.7, 0.55)], [0.0, 0.5, 1.0])
	add_child(p)
	return p


func _fire(p: CPUParticles3D, pos: Vector3, size: float) -> void:
	p.scale = Vector3.ONE * size * DIRT_SCALE
	p.global_position = pos
	p.restart()
	p.emitting = true


func dirt(pos: Vector3, size := 1.0) -> void:
	var i := dirt_i
	dirt_i = (dirt_i + 1) % dirt_pool.size()
	_fire(dirt_pool[i], pos, size)
	_fire(plume_pool[i], pos, size)
	_fire(haze_pool[i], pos, size)
	_fire(speck_pool[i], pos, size)


## `size` scales the puff so impacts far away are still visible.
func burst(pos: Vector3, spark: bool, tint: Color = Color(0.78, 0.72, 0.6, 0.55), size := 1.0) -> void:
	var p: CPUParticles3D
	if spark:
		p = spark_pool[spark_i]
		spark_i = (spark_i + 1) % spark_pool.size()
	else:
		p = dust_pool[pool_i]
		pool_i = (pool_i + 1) % dust_pool.size()
		(p.material_override as StandardMaterial3D).albedo_color = tint
	p.scale = Vector3.ONE * size
	p.global_position = pos
	p.restart()
	p.emitting = true
