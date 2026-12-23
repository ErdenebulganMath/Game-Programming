# DEV TOOL (not used by the game). Run from the project root; see HANDOFF.md, "Rendering and benchmarking without a GPU".
extends SceneTree
func _tri(mesh: Mesh) -> int:
	var a := mesh.surface_get_arrays(0)
	return (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 if a[Mesh.ARRAY_INDEX] != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
func _in_wedge(p: Vector2, cam: Vector2, half: float) -> bool:
	var v := p - cam
	if v.length() < 1.0: return true
	return v.y < 0.0 and absf(atan2(v.x, -v.y)) <= half
func _init():
	_run()
func _run():
	await process_frame
	var r := Node3D.new(); root.add_child(r)
	var env := EnvironmentManager.new(); r.add_child(env); env.build()
	var sc: Scenery = env.scenery
	var cam := Vector3(0, 1.7, 0)
	var half := atan(tan(deg_to_rad(31.0)) * 16.0 / 9.0)
	var tris_tall := _tri(((sc.grass_tall[0] as MultiMeshInstance3D).multimesh).mesh)
	var tris_short := _tri(((sc.grass_short[0] as MultiMeshInstance3D).multimesh).mesh)
	print("EST tris per tuft: tall=%d short=%d  half-FOV=%.1f deg" % [tris_tall, tris_short, rad_to_deg(half)])
	print("EST baseline (single MultiMesh per layer, no cell culling): 35000 grass instances = %d tris submitted every pass" % (24000 * tris_tall + 11000 * tris_short))
	for pi in [2, 1, 0]:
		GraphicsQuality.apply(pi, root, env)
		sc.update_lod(cam, true)
		var inst := 0; var tris := 0; var chunks := 0
		for c in sc._lod_chunks:
			var rc: Rect2 = c.rect
			var cp := Vector2(clampf(cam.x, rc.position.x, rc.end.x), clampf(cam.z, rc.position.y, rc.end.y))
			if cp.distance_to(Vector2(cam.x, cam.z)) > float(c.end) * sc._range_scale: continue
			var pts := [rc.position, Vector2(rc.end.x, rc.position.y), Vector2(rc.position.x, rc.end.y), rc.end, rc.get_center(), Vector2(rc.get_center().x, rc.position.y), Vector2(rc.get_center().x, rc.end.y), Vector2(rc.position.x, rc.get_center().y), Vector2(rc.end.x, rc.get_center().y)]
			var hit := rc.has_point(Vector2(cam.x, cam.z))
			for p in pts: hit = hit or _in_wedge(p, Vector2(cam.x, cam.z), half)
			if not hit: continue
			var m: MultiMesh = c.mm
			var vc := m.instance_count if m.visible_instance_count < 0 else m.visible_instance_count
			inst += vc; chunks += 1
			tris += vc * (tris_tall if c.layer == "grass_tall" else tris_short)
		print("EST %s: %d chunks, %d grass instances, %d grass triangles per pass; tiny props shadowless: %d" % [["Low","Medium","High"][pi], chunks, inst, tris, sc.shadow_off_count])
	quit()
