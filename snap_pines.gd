# DEV TOOL (not used by the game). Renders the real scenery from a camera aimed at one pine. See HANDOFF.md (Session 7).
# Env vars: OUT=file.png  PRESET=0|1|2 (default 2)  PINE=near|far (near = within the shadow distance, far = distant woods)
#           IDX=n (n-th pine of that group, sorted by distance from the shooter, default 0)  DIST=metres from camera to the pine (default 30)
#           FOV=degrees (default 62; use ~12 for a scope-like view of far woods)  FROM=shooter (camera at the bench, aimed at the pine; DIST ignored)
#           SWEEP=n STEP=deg: save n frames (OUT with _kNN before .png) with the camera yawed by k*STEP degrees (sub-pixel shimmer test)
extends SceneTree
func _init() -> void:
	_run()
func _run() -> void:
	await process_frame
	var preset := int(OS.get_environment("PRESET") if OS.get_environment("PRESET") != "" else "2")
	var r := Node3D.new(); root.add_child(r)
	var env := EnvironmentManager.new(); r.add_child(env); env.build()
	var pines: Array = []
	for ch in env.scenery.get_children():
		if ch is MultiMeshInstance3D and (ch as MultiMeshInstance3D).visibility_range_end == 1400.0:
			var mm := (ch as MultiMeshInstance3D).multimesh
			for i in mm.instance_count:
				pines.append(mm.get_instance_transform(i))
	var want_far := OS.get_environment("PINE") == "far"
	var group: Array = []
	for t in pines:
		var o: Vector3 = (t as Transform3D).origin
		var d := Vector2(o.x, o.z).length()
		if (d > 175.0) == want_far and d > 20.0:
			group.append(t)
	group.sort_custom(func(a, b): return Vector2(a.origin.x, a.origin.z).length() < Vector2(b.origin.x, b.origin.z).length())
	var idx := clampi(int(OS.get_environment("IDX") if OS.get_environment("IDX") != "" else "0"), 0, group.size() - 1)
	var pt: Transform3D = group[idx]
	var h: float = pt.basis.y.length()
	var aim := pt.origin + Vector3(0, h * 0.5, 0)
	var cam := Camera3D.new(); cam.fov = float(OS.get_environment("FOV") if OS.get_environment("FOV") != "" else "62"); cam.near = 0.08; cam.far = 9000.0; r.add_child(cam)
	var pos := Vector3(0, 1.7, 0)
	if OS.get_environment("FROM") != "shooter":
		var dist := float(OS.get_environment("DIST") if OS.get_environment("DIST") != "" else "30")
		var dir := Vector3(-pt.origin.x, 0, -pt.origin.z).normalized()
		pos = pt.origin + dir * dist
		pos.y = Terrain.height_at(pos.x, pos.z) + 1.7
	cam.position = pos
	cam.look_at_from_position(pos, aim, Vector3.UP)
	cam.make_current()
	GraphicsQuality.apply(preset, root, env)
	if env.scenery.has_method("update_lod"): env.scenery.update_lod(cam.position, true)
	print("PINE group=%s idx=%d of %d at %s height %.2f m, camera %s, distance %.1f m" % ["far" if want_far else "near", idx, group.size(), pt.origin, h, pos, pos.distance_to(pt.origin)])
	for i in 8: await RenderingServer.frame_post_draw
	var sweep := int(OS.get_environment("SWEEP") if OS.get_environment("SWEEP") != "" else "0")
	if sweep <= 0:
		root.get_texture().get_image().save_png(OS.get_environment("OUT"))
	else:
		var step := float(OS.get_environment("STEP") if OS.get_environment("STEP") != "" else "0.04")
		for k in sweep:
			if k > 0:
				cam.rotate_y(deg_to_rad(-step))
			for i in 3: await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OS.get_environment("OUT").replace(".png", "_k%02d.png" % k))
	quit()
