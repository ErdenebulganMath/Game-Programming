# DEV TOOL (not used by the game). Run from the project root; see HANDOFF.md, "Rendering and benchmarking without a GPU".
extends SceneTree
# Fixed-camera render benchmark on whatever renderer is active (here: Vulkan Forward+ on llvmpipe = CPU rasteriser).
const WARM := 4
const FRAMES := 16
func _init() -> void:
	_run()
func _run() -> void:
	await process_frame   # let the SceneTree initialise so nodes are really inside the tree
	var r := Node3D.new(); root.add_child(r)
	var env := EnvironmentManager.new(); r.add_child(env); env.build()
	var cam := Camera3D.new(); cam.fov = 62.0; cam.near = 0.08; cam.far = 9000.0; r.add_child(cam)
	cam.position = Vector3(0, 1.7, 0); cam.make_current()
	var out := ""
	for pi in [2, 1, 0]:
		GraphicsQuality.apply(pi, root, env)
		if env.scenery.has_method("update_lod"): env.scenery.update_lod(cam.position, true)
		for i in WARM: await RenderingServer.frame_post_draw
		var t0 := Time.get_ticks_usec()
		for i in FRAMES: await RenderingServer.frame_post_draw
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / FRAMES
		out += "%s=%.0f ms/frame  " % [["Low","Medium","High"][pi], ms]
	print("BENCH ", out)
	quit()
