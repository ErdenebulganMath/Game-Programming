# DEV TOOL (not used by the game). Renders the SVD view-model on a neutral background from a chosen angle.
#   VIEW=left|right|rear|top|fps  OUT=file.png xvfb-run -a godot --path . --rendering-driver vulkan --resolution 1100x420 -s tools/snap_svd.gd
extends SceneTree
const SvdModel := preload("res://scripts/svd_model.gd")
const GlockModel := preload("res://scripts/glock_model.gd")
const AkmModel := preload("res://scripts/akm_model.gd")
func _init() -> void:
	_run()
func _run() -> void:
	await process_frame
	var r := Node3D.new(); root.add_child(r)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.7, 0.8)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new(); we.environment = env; r.add_child(we)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, -35, 0); sun.light_energy = 1.1; r.add_child(sun)
	var m: Node3D = (GlockModel.build() if OS.get_environment("GUN") == "glock" else (AkmModel.build() if OS.get_environment("GUN") == "akm" else SvdModel.build())); r.add_child(m)
	var cam := Camera3D.new(); cam.fov = 30.0; r.add_child(cam)
	var view := OS.get_environment("VIEW"); if view == "": view = "left"
	var c := Vector3(0, 0.0, (-0.09 if OS.get_environment("GUN") == "glock" else (-0.3 if OS.get_environment("GUN") == "akm" else -0.45)))
	var d := 0.2 if OS.get_environment("GUN") == "glock" else (0.7 if OS.get_environment("GUN") == "akm" else 1.0)
	match view:
		"left":  cam.position = c + Vector3(-2.4 * d, 0.02 * d, 0); cam.fov = 28
		"right": cam.position = c + Vector3(2.4 * d, 0.02 * d, 0); cam.fov = 28
		"top":   cam.position = c + Vector3(0, 2.4, 0.001); cam.fov = 28
		"rear":  cam.position = Vector3(-0.35 * d, 0.25 * d, 1.1 * d); cam.fov = 40; c = Vector3(0, 0.0, -0.5)
		"q":     cam.position = Vector3(-0.8 * d, 0.45 * d, 0.9 * d); cam.fov = 45; c = Vector3(0, 0.0, -0.45)
		"fps":   cam.position = Vector3(-0.21, 0.215, 0.66); cam.fov = 62; c = Vector3(-0.21 * 0.0, 0.0, -2.0)
	cam.look_at(c, Vector3.UP if view != "top" else Vector3(0, 0, -1))
	cam.make_current()
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(OS.get_environment("OUT") if OS.get_environment("OUT") != "" else "snap.png")
	quit()
