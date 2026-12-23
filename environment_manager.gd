class_name EnvironmentManager
extends Node3D
## Builds and animates the countryside: sky with drifting clouds, sun, atmospheric fog, terrain, roads,
## scenery and the secondary shooting stations. Wind-driven visuals (grass, bushes, flags, wind sock,
## clouds) are updated from the WindManager every frame.

var world_env: WorldEnvironment
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var terrain_mi: MeshInstance3D
var scenery: Scenery
var cloud_off := Vector2.ZERO
var _cloud_push_t := 0.0
const CLOUD_PUSH_INTERVAL := 0.05
var stations: Array = []
const SKY_TOP := Color(0.17, 0.38, 0.74)
const SKY_HORIZON := Color(0.70, 0.80, 0.91)
const FOG_COLOR := Color(0.71, 0.80, 0.90)   # ~ the horizon colour; density below is unchanged (target visibility)


func build() -> void:
	_build_sky_and_light()
	_build_terrain()
	scenery = Scenery.new()
	scenery.name = "Scenery"
	add_child(scenery)
	scenery.build()
	# secondary shooting positions further along the range, reached by the dirt roads
	for p in [Vector2(-60.0, 4.0), Vector2(62.0, -10.0)]:
		var st := ShootingStation.new()
		st.position = Vector3(p.x, Terrain.height_at(p.x, p.y), p.y)
		add_child(st)
		st.build(true)
		stations.append(st)
		scenery.collect_shadow_nodes(st)   # non-interactive stations: tiny far parts may drop their shadow (Scenery LOD)


func _build_sky_and_light() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	sky_mat = Shaders.make(Shaders.SKY)
	sky.sky_material = sky_mat
	# Dry continental air: a clear but not over-saturated blue, and a pale neutral-warm horizon that the fog colour
	# matches, so distant ridges fade into the sky instead of into a lilac band.
	sky_mat.set_shader_parameter("top_col", SKY_TOP)
	sky_mat.set_shader_parameter("hor_col", SKY_HORIZON)
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.15
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 5.0
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.5
	env.fog_enabled = true
	env.fog_light_color = FOG_COLOR
	env.fog_density = 0.00021
	env.fog_sky_affect = 0.25
	env.fog_aerial_perspective = 0.18
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.10
	env.adjustment_contrast = 1.10
	env.ssao_enabled = true
	env.ssil_enabled = true
	env.ssil_intensity = 0.9
	env.ssao_radius = 1.5
	env.ssao_intensity = 1.2
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34, -24, 0)
	sun.light_color = Color("ffe8c2")
	sun.light_energy = 1.45
	sun.light_angular_distance = 0.6
	sun.shadow_blur = 1.6
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.86
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 170.0
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.2
	add_child(sun)


func _build_terrain() -> void:
	terrain_mi = MeshInstance3D.new()
	terrain_mi.mesh = Terrain.build_mesh()
	terrain_mi.material_override = Shaders.make(Shaders.TERRAIN)
	terrain_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain_mi)
	var rm := Shaders.make(Shaders.ROAD)
	for m in Terrain.build_road_meshes():
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = rm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func height_at(x: float, z: float) -> float:
	return Terrain.height_at(x, z)


func set_marker(dist: float, show: bool) -> void:
	scenery.set_marker_distance(dist, show)


func update(dt: float, wind: WindManager) -> void:
	scenery.update(dt, wind)
	cloud_off += Vector2(wind.vec.x, wind.vec.z) * (0.0006 * dt) + Vector2(0.0008, 0.0) * dt
	# Clouds drift well under a pixel per frame, so the offset is accumulated every frame but only pushed to the
	# sky shader at 20 Hz: the sky material is not marked dirty (and the radiance map not re-queued) every frame.
	_cloud_push_t += dt
	if _cloud_push_t >= CLOUD_PUSH_INTERVAL:
		_cloud_push_t = 0.0
		sky_mat.set_shader_parameter("cloud_offset", cloud_off)
