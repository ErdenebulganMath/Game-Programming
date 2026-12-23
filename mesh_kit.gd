class_name MeshKit
extends RefCounted
## Small procedural mesh helpers (lumpy blobs, rocks, grass tufts, ribbons, rings, arrows).


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, center: Vector3, ca: Color, cb: Color, cc: Color, ua: float, ub: float, uc: float) -> void:
	# Godot front faces are clockwise: (b-a)x(c-a) must point INTO the solid.
	var n := (b - a).cross(c - a)
	if n.dot((a + b + c) / 3.0 - center) > 0.0:
		var t := b
		b = c
		c = t
		var tc := cb
		cb = cc
		cc = tc
		var tu := ub
		ub = uc
		uc = tu
	st.set_color(ca)
	st.set_uv(Vector2(0.0, ua))
	st.add_vertex(a)
	st.set_color(cb)
	st.set_uv(Vector2(0.0, ub))
	st.add_vertex(b)
	st.set_color(cc)
	st.set_uv(Vector2(0.0, uc))
	st.add_vertex(c)


## Lumpy flat-shaded ellipsoid. UV.y = 0 at the bottom, 1 at the top (used for wind sway).
static func blob(rad: Vector3, amp: float, rings: int, segs: int, sd: int, c_bot: Color, c_top: Color, jitter := 0.08) -> ArrayMesh:
	var nz := FastNoiseLite.new()
	nz.seed = sd
	nz.frequency = 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var pts: Array = []
	for r in range(rings + 1):
		var phi := PI * float(r) / float(rings)
		var y := -cos(phi)
		var rr := sin(phi)
		var row: Array = []
		for s in range(segs):
			var a := TAU * float(s) / float(segs) + (0.0 if r % 2 == 0 else PI / float(segs))
			var dir := Vector3(cos(a) * rr, y, sin(a) * rr)
			var n := nz.get_noise_3d(dir.x * 1.7, dir.y * 1.7, dir.z * 1.7)
			var k := 1.0 + n * amp + rng.randf_range(-jitter, jitter) * (0.0 if (r == 0 or r == rings) else 1.0)
			row.append(Vector3(dir.x * k * rad.x, dir.y * k * rad.y, dir.z * k * rad.z))
		pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rings:
		for s in segs:
			var s2 := (s + 1) % segs
			var p00: Vector3 = pts[r][s]
			var p01: Vector3 = pts[r][s2]
			var p10: Vector3 = pts[r + 1][s]
			var p11: Vector3 = pts[r + 1][s2]
			var v0 := float(r) / float(rings)
			var v1 := float(r + 1) / float(rings)
			var col0 := c_bot.lerp(c_top, v0)
			var col1 := c_bot.lerp(c_top, v1)
			# little per-face brightness variation for a hand-painted look
			var shade := rng.randf_range(0.9, 1.08)
			col0 = Color(col0.r * shade, col0.g * shade, col0.b * shade)
			col1 = Color(col1.r * shade, col1.g * shade, col1.b * shade)
			_tri(st, p00, p01, p10, Vector3.ZERO, col0, col0, col1, v0, v0, v1)
			_tri(st, p01, p11, p10, Vector3.ZERO, col0, col1, col1, v0, v1, v1)
	st.generate_normals()
	return st.commit()


## Irregular tiered conifer (single flat-shaded mesh, same signature and same UV/colour contract as the old cone stack).
## `layers` main tiers, each split into a long lower whorl and a shorter upper one -> layers * 2 tiers (8 for the game's
## layers = 4). Every tier is a skirt of drooping branches: the branch tips alternate with raised, shorter "notches", so the
## outline is jagged with real gaps between the tiers, and tier size/rotation/droop vary from tier to tier. Branch counts
## shrink toward the top; the top tier is a narrow upright leader. UV.y = height fraction (0 at the base, 1 at the leader
## tip) and the vertex colour runs c_bot -> c_top with that fraction, exactly what the foliage shader's sway and tint expect.
## Only a local RNG seeded with `sd` is used (never Scenery's), so the mesh is fully deterministic. Normals are flat per facet.
const CONIFER_BRANCHES := [7, 6, 6, 6, 5, 5, 4, 3]   # branches per tier, bottom -> top
const CONIFER_TOP := 0.97                            # leader tip height as a fraction of `height`
const CONIFER_TAPER := 0.86                          # how much the tier radius shrinks from bottom to top
const CONIFER_NOTCH := [0.46, 0.64]                  # notch radius as a fraction of the neighbouring branch tips (never razor thin)


static func conifer(height: float, radius: float, layers: int, sd: int, c_bot: Color, c_top: Color) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)   # flat facets: the irregular branches share apex/tip vertices, so averaged normals would shade them wrongly
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var tiers := maxi(layers * 2, 2)
	var top_y := height * CONIFER_TOP
	var nb := CONIFER_BRANCHES.size()
	for t in tiers:
		var f := float(t) / float(tiers - 1)
		var n: int = CONIFER_BRANCHES[clampi(roundi(f * float(nb - 1)), 0, nb - 1)]
		var last := t == tiers - 1
		var yb := maxf(height * (0.03 + 0.74 * f) + (0.0 if t == 0 else rng.randf_range(-0.012, 0.012) * height), 0.0)
		var apex_y := minf(yb + height * (0.30 - 0.12 * f) * rng.randf_range(0.9, 1.1), top_y)
		if last:
			apex_y = top_y
		var r_tier := radius * (1.0 - CONIFER_TAPER * f) * rng.randf_range(0.85, 1.05)
		var off := Vector2.ZERO if last else Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * radius * 0.06
		var rot := rng.randf() * TAU
		var step := TAU / float(n)
		var droop_k := height * lerpf(0.07, -0.01, f)
		# branch tips
		var tips: Array = []
		for k in n:
			var a := rot + (float(k) + rng.randf_range(-0.25, 0.25)) * step
			var rk := r_tier * rng.randf_range(0.75, 1.2)
			var yk := maxf(yb - droop_k * rng.randf_range(0.5, 1.2) * (rk / r_tier), 0.0)
			tips.append(Vector3(off.x + cos(a) * rk, yk, off.y + sin(a) * rk))
		# raised, shorter notches between neighbouring tips
		var notches: Array = []
		for k in n:
			var p0: Vector3 = tips[k]
			var p1: Vector3 = tips[(k + 1) % n]
			var am := rot + (float(k) + 0.5 + rng.randf_range(-0.15, 0.15)) * step
			var rn := 0.5 * (Vector2(p0.x - off.x, p0.z - off.y).length() + Vector2(p1.x - off.x, p1.z - off.y).length()) * rng.randf_range(CONIFER_NOTCH[0], CONIFER_NOTCH[1])
			notches.append(Vector3(off.x + cos(am) * rn, 0.5 * (p0.y + p1.y) + height * 0.035, off.y + sin(am) * rn))
		var shade := rng.randf_range(0.94, 1.06)
		var apex := Vector3(0.0 if last else off.x, apex_y, 0.0 if last else off.y)
		var center := Vector3(off.x, yb - height * 0.05, off.y)
		for k in n:
			var tip: Vector3 = tips[k]
			var nl: Vector3 = notches[(k + n - 1) % n]
			var nr: Vector3 = notches[k]
			_tri(st, apex, nl, tip, center, _con_col(apex.y, top_y, c_bot, c_top, shade), _con_col(nl.y, top_y, c_bot, c_top, shade), _con_col(tip.y, top_y, c_bot, c_top, shade),
					clampf(apex.y / top_y, 0.0, 1.0), clampf(nl.y / top_y, 0.0, 1.0), clampf(tip.y / top_y, 0.0, 1.0))
			_tri(st, apex, tip, nr, center, _con_col(apex.y, top_y, c_bot, c_top, shade), _con_col(tip.y, top_y, c_bot, c_top, shade), _con_col(nr.y, top_y, c_bot, c_top, shade),
					clampf(apex.y / top_y, 0.0, 1.0), clampf(tip.y / top_y, 0.0, 1.0), clampf(nr.y / top_y, 0.0, 1.0))
	st.generate_normals()
	return st.commit()


static func _con_col(y: float, top_y: float, c_bot: Color, c_top: Color, shade: float) -> Color:
	var c := c_bot.lerp(c_top, clampf(y / top_y, 0.0, 1.0))
	return Color(c.r * shade, c.g * shade, c.b * shade, c.a)


## Three crossed blades, UV.y = blade height fraction.
## A steppe grass tuft: three crossed blades with the same topology as before (15 vertices, 9 triangles, UV.y 0 / 0.55 / 1
## that the grass shader uses for bend and colour), but each blade has its own height, a curved lean and a slightly
## twisted tip, and tapers more, so tufts no longer read as identical symmetric spikes. Fixed per-blade constants: no
## RNG, fully deterministic. The tallest blade is exactly `h` high; blades start at y = 0.
const TUFT_BLADE_ANGLE := [0.0, 0.20, -0.14]    # radians added to the 60 degree spacing
const TUFT_BLADE_HEIGHT := [1.00, 0.72, 0.86]
const TUFT_BLADE_LEAN := [0.36, -0.30, 0.22]    # tip offset across the blade plane, fraction of h (the middle follows a curve)
const TUFT_BLADE_TWIST := [0.22, -0.30, 0.14]   # tip offset along the blade width, fraction of w
const TUFT_BLADE_WIDTH := [1.00, 0.90, 1.05]


static func grass_tuft(h: float, w: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for b in 3:
		var ang: float = PI * float(b) / 3.0 + TUFT_BLADE_ANGLE[b]
		var dx := Vector3(cos(ang), 0.0, sin(ang))
		var nz := Vector3(-sin(ang), 0.0, cos(ang))      # across the blade plane: the direction the blade leans
		var hb: float = h * TUFT_BLADE_HEIGHT[b]
		var wb: float = w * TUFT_BLADE_WIDTH[b]
		var lean: float = hb * TUFT_BLADE_LEAN[b]
		var o := verts.size()
		verts.append(-dx * wb * 0.5)
		verts.append(dx * wb * 0.5)
		verts.append(-dx * wb * 0.21 + Vector3(0, hb * 0.55, 0) + nz * lean * 0.35)
		verts.append(dx * wb * 0.21 + Vector3(0, hb * 0.55, 0) + nz * lean * 0.35)
		verts.append(Vector3(0, hb, 0) + dx * (wb * 0.05 + w * TUFT_BLADE_TWIST[b]) + nz * lean)
		uvs.append(Vector2(0, 0))
		uvs.append(Vector2(1, 0))
		uvs.append(Vector2(0, 0.55))
		uvs.append(Vector2(1, 0.55))
		uvs.append(Vector2(0.5, 1.0))
		for k in 5:
			cols.append(Color.WHITE)
		idx.append_array(PackedInt32Array([o, o + 1, o + 3, o, o + 3, o + 2, o + 2, o + 3, o + 4]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Flat strip following a polyline. UV.x = 0..1 across, UV.y = metres along.
static func ribbon(points: PackedVector3Array, width: float, lift := 0.0) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var norms := PackedVector3Array()
	var idx := PackedInt32Array()
	var along := 0.0
	for i in points.size():
		var p := points[i]
		var fwd := Vector3.ZERO
		if i < points.size() - 1:
			fwd = points[i + 1] - p
		else:
			fwd = p - points[i - 1]
		fwd.y = 0.0
		fwd = fwd.normalized()
		var side := Vector3(-fwd.z, 0.0, fwd.x)
		if i > 0:
			along += p.distance_to(points[i - 1])
		verts.append(p - side * width * 0.5 + Vector3(0, lift, 0))
		verts.append(p + side * width * 0.5 + Vector3(0, lift, 0))
		uvs.append(Vector2(0.0, along))
		uvs.append(Vector2(1.0, along))
		norms.append(Vector3.UP)
		norms.append(Vector3.UP)
		if i < points.size() - 1:
			var o := i * 2
			# clockwise seen from above (Godot front face)
			idx.append_array(PackedInt32Array([o, o + 2, o + 1, o + 1, o + 2, o + 3]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Flat annulus in the XY plane facing +Z (double sided via cull_disabled material).
static func ring(r_in: float, r_out: float, segs := 48) -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for i in segs + 1:
		var a := TAU * float(i) / float(segs)
		verts.append(Vector3(cos(a) * r_in, sin(a) * r_in, 0.0))
		verts.append(Vector3(cos(a) * r_out, sin(a) * r_out, 0.0))
		if i < segs:
			var o := i * 2
			idx.append_array(PackedInt32Array([o, o + 1, o + 2, o + 1, o + 3, o + 2]))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Flat arrow polygon in the XY plane pointing +Y (length 1, centred on the origin). Double sided material needed.
static func arrow() -> ArrayMesh:
	var v := PackedVector3Array([
		Vector3(0.0, 0.5, 0.0), Vector3(-0.28, 0.08, 0.0), Vector3(0.28, 0.08, 0.0),
		Vector3(-0.09, 0.08, 0.0), Vector3(-0.09, -0.5, 0.0), Vector3(0.09, -0.5, 0.0), Vector3(0.09, 0.08, 0.0)])
	var idx := PackedInt32Array([0, 2, 1, 3, 6, 5, 3, 5, 4])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func mat(col: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


static func unshaded(col: Color, double_sided := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	if col.a < 0.999:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
