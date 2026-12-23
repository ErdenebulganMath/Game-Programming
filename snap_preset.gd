# DEV TOOL (not used by the game). Env vars: PRESET=0|1|2 OUT=file.png [CAMPOS=x,y,z YAW=deg PITCH=deg]. See HANDOFF.md.
extends SceneTree
func _init() -> void:
	_run()
func _run() -> void:
	await process_frame   # let the SceneTree initialise so nodes are really inside the tree
	var pi := int(OS.get_environment("PRESET"))
	var r := Node3D.new(); root.add_child(r)
	var env := EnvironmentManager.new(); r.add_child(env); env.build()
	var cam := Camera3D.new(); cam.fov = 62.0; cam.near = 0.08; cam.far = 9000.0; r.add_child(cam)
	var pos := Vector3(0, 1.7, 0)
	if OS.get_environment("CAMPOS") != "":
		var pp := OS.get_environment("CAMPOS").split(",")
		pos = Vector3(float(pp[0]), float(pp[1]), float(pp[2]))
	cam.position = pos
	cam.rotation = Vector3(deg_to_rad(float(OS.get_environment("PITCH") if OS.get_environment("PITCH") != "" else "-1.7")), deg_to_rad(float(OS.get_environment("YAW") if OS.get_environment("YAW") != "" else "0")), 0.0)
	cam.make_current()
	GraphicsQuality.apply(pi, root, env)
	if env.scenery.has_method("update_lod"): env.scenery.update_lod(cam.position, true)
	for i in 8: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_environment("OUT"))
	quit()
