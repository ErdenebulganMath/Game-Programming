class_name Scenery
extends Node3D
## All the dressing of the countryside range: grass, bushes, trees, rocks, fences, signs, flags, huts, barn.
## Large repeated objects use MultiMeshInstance3D so the whole world is a few dozen draw calls.

var rng := RandomNumberGenerator.new()
var wind_mats: Array = []        # ShaderMaterials that take a `wind` uniform
var flag_mats: Array = []        # ShaderMaterials that take `wspeed`
var flags: Array = []            # {"piv", "cloth", "ang"}
var sock: Dictionary = {}
var marker_root: Node3D
var marker_flags: Array = []
var marker_label: Label3D
var marker_strip: MeshInstance3D
var _mats := {}
var grass_tall: Array = []       # MultiMeshInstance3D chunks (spatial cells), see _mm_chunks
var grass_short: Array = []
var grass_lane: Array = []
## Per-layer count and origin sums of what was handed to the MultiMeshes. The self-test compares these with values
## recorded from the pre-LOD project, which proves the seeded scenery layout did not change.
var layout_stats := {}
var _lod_chunks: Array = []      # {mm, mi, n, rect, end, shown, layer}
var _lod_pos := Vector3(0.0, 1.7, 0.0)
var _grass_base := 1.0           # preset: overall grass density
var _grass_far := 1.0            # preset: density multiplier reached at the far end of the grass range
var _range_scale := 1.0          # preset: scales the grass visibility ranges
var _shadow_nodes: Array = []    # {n, size, pos, on}: small static props whose shadow may be dropped
var _shadow_min_extent := 0.0
var _shadow_min_dist := 0.0
var shadow_off_count := 0
## Pines further than this from the range centre are beyond the sun-shadow distance and never cast shadows.
const PINE_SHADOW_DIST := 175.0


func _lin(c: Color) -> Color:
	return c.srgb_to_linear()


func _m(key: String, col: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	if not _mats.has(key):
		_mats[key] = MeshKit.mat(col, rough, metal)
	return _mats[key]


func _box(parent: Node, size: Vector3, pos: Vector3, mat: Material, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _cyl(parent: Node, r_top: float, r_bot: float, h: float, pos: Vector3, mat: Material, segs := 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


## Instance-colour statistics per layer (count and sums of the tint). Recorded from the arrays given to the
## MultiMeshes because the headless renderer cannot read instance colours back; the self-test checks ranges and
## deterministic reference values.
var colour_stats := {}
var grass_mat: ShaderMaterial
## Steppe grass tint range (linear multipliers on the shader's tip/base colours): fresh sage-olive -> sun-cured straw.
const GRASS_TINT_SAGE := Color(0.70, 0.84, 0.62)
const GRASS_TINT_STRAW := Color(1.12, 1.04, 0.96)
const GRASS_TIP_COL := Color(0.66, 0.62, 0.38)    # sRGB uniform values for the grass shader: blade tips a touch lighter than the ground
## Muted steppe foliage palettes (sRGB, bottom -> top of each blob). Shrubs and trees stay darker than the grass tips.
const BUSH_BASE := [Color(0.16, 0.21, 0.09), Color(0.20, 0.22, 0.09), Color(0.27, 0.24, 0.11)]
const BUSH_TOP := [Color(0.31, 0.37, 0.16), Color(0.38, 0.39, 0.17), Color(0.50, 0.43, 0.22)]
const CROWN_A := [Color(0.14, 0.21, 0.08), Color(0.32, 0.38, 0.17)]
const CROWN_B := [Color(0.16, 0.21, 0.09), Color(0.40, 0.40, 0.18)]
const PINE_COLS := [Color(0.07, 0.15, 0.10), Color(0.15, 0.27, 0.16)]
const GRASS_BASE_COL := Color(0.38, 0.36, 0.20)   # roots ~ ground tone (a dark base reads as dark smudges against the soil)


## Deterministic 0..1 value from a position (no RNG: calling it never changes any random sequence).
static func _hash2(x: float, z: float, salt: float) -> float:
	return fposmod(sin(x * 127.1 + z * 311.7 + salt * 74.7) * 43758.5453, 1.0)


## Grass tint for position (x, z); t = 0 fresh .. 1 sun-cured. Brightness and a slight warm/cool drift vary per tuft.
static func _grass_tint(x: float, z: float, t: float) -> Color:
	var c := GRASS_TINT_SAGE.lerp(GRASS_TINT_STRAW, clampf(t, 0.0, 1.0))
	var v := 0.90 + 0.20 * _hash2(x, z, 1.0)
	var hue := (_hash2(x, z, 2.0) - 0.5) * 0.10
	return Color(c.r * v * (1.0 + hue), c.g * v, c.b * v * (1.0 - hue), 1.0)


## Bush/tree tint: the original per-instance tint `c`, shifted a little toward duller/golden on dry ground and greener
## on fresh ground (same noise as the terrain colour), with a subtle per-plant brightness variation.
static func _veg_tint(c: Color, x: float, z: float) -> Color:
	var d := Terrain.dryness_at(x, z)
	var shift := Color(0.96, 1.0, 0.95).lerp(Color(1.06, 1.0, 0.86), d)
	var v := 0.93 + 0.14 * _hash2(x, z, 3.0)
	return Color(c.r * shift.r * v, c.g * shift.g * v, c.b * shift.b * v, 1.0)


## Rocks: warm/cool grey variation with the odd lichen-olive stone.
static func _rock_tint(x: float, z: float) -> Color:
	var c := Color(0.94, 0.95, 0.97).lerp(Color(1.10, 1.00, 0.88), _hash2(x, z, 4.0))
	if _hash2(x, z, 5.0) > 0.82:
		c = Color(c.r * 0.95, c.g * 1.03, c.b * 0.85)
	var v := 0.92 + 0.16 * _hash2(x, z, 6.0)
	return Color(c.r * v, c.g * v, c.b * v, 1.0)


func _record_colours(layer: String, cols: Array) -> void:
	if layer == "" or cols.is_empty():
		return
	var st: Dictionary = colour_stats.get(layer, {"n": 0, "r": 0.0, "g": 0.0, "b": 0.0, "lo": 99.0, "hi": -99.0})
	for c in cols:
		st.n += 1
		st.r += (c as Color).r
		st.g += (c as Color).g
		st.b += (c as Color).b
		var br := ((c as Color).r + (c as Color).g + (c as Color).b) / 3.0
		st.lo = minf(st.lo, br)
		st.hi = maxf(st.hi, br)
	colour_stats[layer] = st


func _record(layer: String, xf: Array) -> void:
	if layer == "":
		return
	# plain floats (64-bit) so the sums do not depend on summation order
	var st: Dictionary = layout_stats.get(layer, {"n": 0, "x": 0.0, "y": 0.0, "z": 0.0, "sumsq": 0.0})
	for t in xf:
		var o: Vector3 = (t as Transform3D).origin
		st.n += 1
		st.x += o.x
		st.y += o.y
		st.z += o.z
		st.sumsq += o.x * o.x + o.y * o.y + o.z * o.z
	layout_stats[layer] = st


func _mm(mesh: Mesh, mat: Material, xf: Array, cols: Array = [], shadows := false, vis_end := 0.0, layer := "") -> MultiMeshInstance3D:
	_record(layer, xf)
	_record_colours(layer, cols)
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = cols.size() > 0
	m.mesh = mesh
	m.instance_count = xf.size()
	for i in xf.size():
		m.set_instance_transform(i, xf[i])
		if m.use_colors:
			m.set_instance_color(i, cols[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = m
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if vis_end > 0.0:
		mi.visibility_range_end = vis_end
	add_child(mi)
	return mi


## Split one layer into square cells (instances keep their generation order inside a cell). The transforms come
## from the same seeded RNG sequence as before, so layout is identical; only the draw grouping changes. Each cell
## is culled by the frustum and by its own visibility range, and fades out over `margin` metres instead of popping.
func _mm_chunks(layer: String, mesh: Mesh, mat: Material, xf: Array, cols: Array, vis_end: float, margin: float, cell: float) -> Array:
	var bins := {}
	for i in xf.size():
		var o: Vector3 = (xf[i] as Transform3D).origin
		var key := Vector2i(floori(o.x / cell), floori(o.z / cell))
		if not bins.has(key):
			bins[key] = []
		bins[key].append(i)
	var keys: Array = bins.keys()
	keys.sort()
	var out: Array = []
	for key in keys:
		var sub_xf: Array = []
		var sub_col: Array = []
		for i in bins[key]:
			sub_xf.append(xf[i])
			if cols.size() > 0:
				sub_col.append(cols[i])
		var mi := _mm(mesh, mat, sub_xf, sub_col, false, vis_end, layer)
		mi.visibility_range_end_margin = margin
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF if margin > 0.0 else GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		var k: Vector2i = key
		_lod_chunks.append({"mm": mi.multimesh, "mi": mi, "n": sub_xf.size(), "rect": Rect2(k.x * cell, k.y * cell, cell, cell),
				"end": vis_end, "shown": -1, "layer": layer})
		out.append(mi)
	return out


## Grass density LOD: full density near the camera, thinning smoothly towards the far end of each chunk's range.
## Instances inside a chunk are in random order, so showing a prefix is an unbiased thinning (no visible bands),
## and every chunk always keeps at least one tuft so the ground never looks empty.
func _chunk_fraction(c: Dictionary, cam: Vector3) -> float:
	var r: Rect2 = c.rect
	var dx := maxf(maxf(r.position.x - cam.x, 0.0), cam.x - r.end.x)
	var dz := maxf(maxf(r.position.y - cam.z, 0.0), cam.z - r.end.y)
	var d := sqrt(dx * dx + dz * dz)
	var end: float = float(c.end) * _range_scale
	return _grass_base * lerpf(1.0, _grass_far, smoothstep(end * 0.35, end, d))


## Re-evaluate grass density and small-prop shadows for a camera position. Cheap early-out unless the camera moved.
func update_lod(cam: Vector3, force := false) -> void:
	if not force and Vector2(cam.x - _lod_pos.x, cam.z - _lod_pos.z).length() < 6.0:
		return
	_lod_pos = cam
	for c in _lod_chunks:
		var n: int = c.n
		var f := _chunk_fraction(c, cam)
		var want := -1 if f >= 0.999 else clampi(int(round(n * f)), 1, n)
		if want != c.shown:
			(c.mm as MultiMesh).visible_instance_count = want
			c.shown = want
	_update_shadow_casters(cam)


## Preset hook (kept from the earlier API): overall grass density, 0..1.
func set_grass_density(frac: float) -> void:
	_grass_base = clampf(frac, 0.0, 1.0)
	update_lod(_lod_pos, true)


## Preset hook: far-density multiplier and visibility-range scale for the grass chunks.
func set_grass_lod(far_mult: float, range_scale: float) -> void:
	_grass_far = clampf(far_mult, 0.05, 1.0)
	_range_scale = clampf(range_scale, 0.3, 1.5)
	for c in _lod_chunks:
		(c.mi as MultiMeshInstance3D).visibility_range_end = float(c.end) * _range_scale
	update_lod(_lod_pos, true)


## Register static props (children of `root`) whose shadow can be dropped when tiny and far from the camera.
func collect_shadow_nodes(root: Node) -> void:
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		if mi.mesh != null and mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON and mi.is_inside_tree():
			var sz := mi.mesh.get_aabb().size * mi.global_transform.basis.get_scale().abs()
			_shadow_nodes.append({"n": mi, "size": maxf(sz.x, maxf(sz.y, sz.z)), "pos": mi.global_position, "on": true})
	for ch in root.get_children():
		collect_shadow_nodes(ch)


## Props smaller than `min_extent` (m) stop casting sun shadows once further than `min_dist` from the camera.
func set_shadow_detail(min_extent: float, min_dist: float) -> void:
	_shadow_min_extent = min_extent
	_shadow_min_dist = min_dist
	_update_shadow_casters(_lod_pos)


func _update_shadow_casters(cam: Vector3) -> void:
	var off := 0
	for e in _shadow_nodes:
		if not is_instance_valid(e.n):
			continue
		var kill: bool = float(e.size) < _shadow_min_extent and cam.distance_to(e.pos) > _shadow_min_dist
		if kill:
			off += 1
		if kill == e.on:
			(e.n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kill else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			e.on = not kill
	shadow_off_count = off


func _xf(pos: Vector3, yaw: float, sc: Vector3) -> Transform3D:
	return Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(sc), pos)


func _near_pad(x: float, z: float, extra := 0.0) -> bool:
	for p in Terrain.PAD_DEFS:
		if Vector2(x - p[0], z - p[1]).length() < p[2] + extra:
			return true
	return false


func _label(parent: Node, txt: String, size: float, col: Color, pos: Vector3, rot := Vector3.ZERO) -> Label3D:
	var l := Label3D.new()
	l.text = txt
	l.font_size = 64
	l.pixel_size = size / 64.0
	l.modulate = col
	l.outline_size = 0
	l.double_sided = true
	l.position = pos
	l.rotation = rot
	l.shaded = false
	parent.add_child(l)
	return l


func build() -> void:
	rng.seed = 20260
	_build_grass()
	_build_bushes()
	_build_trees()
	_build_rocks()
	_build_fences()
	_build_markers()
	_build_flags()
	_build_huts()
	_build_power_line()
	_build_parking()
	_build_barn()
	_build_range_marker()
	collect_shadow_nodes(self)
	update_lod(_lod_pos, true)


# ------------------------------------------------------------------ grass
func _build_grass() -> void:
	var gm := Shaders.make(Shaders.GRASS)
	gm.set_shader_parameter("tip_col", GRASS_TIP_COL)
	gm.set_shader_parameter("base_col", GRASS_BASE_COL)
	grass_mat = gm
	wind_mats.append(gm)
	var tall := MeshKit.grass_tuft(0.55, 0.17)
	var short := MeshKit.grass_tuft(0.17, 0.10)
	var xf_t: Array = []
	var col_t: Array = []
	var tries := 0
	while xf_t.size() < 24000 and tries < 90000:
		tries += 1
		var x := rng.randf_range(-130.0, 130.0)
		var z := rng.randf_range(70.0, -345.0)
		# denser near the player
		if absf(x) > 70.0 and rng.randf() < 0.55:
			continue
		if Terrain.in_lane(x, z, 0.5) or Terrain.road_clearance(x, z) < 0.8:
			continue
		var y := Terrain.height_at(x, z)
		var dry := clampf(0.5 + 0.9 * sin(x * 0.043 + z * 0.021) * cos(z * 0.037) + rng.randf_range(-0.25, 0.25), 0.0, 1.0)
		var c := _grass_tint(x, z, 0.7 * Terrain.dryness_at(x, z) + 0.3 * dry)   # follows the ground's own dry/fresh patches
		xf_t.append(_xf(Vector3(x, y - 0.02, z), rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.65, 1.35)))
		col_t.append(c)
	grass_tall = _mm_chunks("grass_tall", tall, gm, xf_t, col_t, 190.0, 20.0, 32.0)
	var xf_s: Array = []
	var col_s: Array = []
	tries = 0
	while xf_s.size() < 11000 and tries < 40000:
		tries += 1
		var x := rng.randf_range(-FLAT_W_G, FLAT_W_G)
		var z := rng.randf_range(30.0, -110.0)
		if absf(x) < 1.1 and z < 0.0:
			continue
		if z > -6.0 and absf(x) < 9.0:
			continue
		if Terrain.road_clearance(x, z) < 0.5:
			continue
		var tv := rng.randf()   # same single RNG draw as before (was rng.randf() * 0.5)
		var c2 := _grass_tint(x, z, 0.75 * Terrain.dryness_at(x, z) + 0.25 * tv)
		xf_s.append(_xf(Vector3(x, 0.0, z), rng.randf() * TAU, Vector3.ONE * rng.randf_range(0.6, 1.2)))
		col_s.append(c2)
	grass_short = _mm_chunks("grass_short", short, gm, xf_s, col_s, 120.0, 14.0, 32.0)
	# extra lane turf on its own layer (and RNG), so the seeded layers above keep their exact layout
	var xf_l: Array = []
	var col_l: Array = []
	var lrng := RandomNumberGenerator.new()
	lrng.seed = 7741
	var extra := 0
	var etries := 0
	while extra < 17000 and etries < 60000:
		etries += 1
		var ex := lrng.randf_range(-FLAT_W_G, FLAT_W_G)
		var ez := lrng.randf_range(24.0, -90.0)
		var etv := lrng.randf()
		var esc := lrng.randf_range(0.7, 1.5)
		var eyaw := lrng.randf() * TAU
		if absf(ex) < 1.1 and ez < 0.0:
			continue
		if ez > -6.0 and absf(ex) < 9.0:
			continue
		if ez < 8.0 and absf(ex - (3.2 * sin(ez * 0.035) + 1.3 * sin(ez * 0.11 + 1.7))) < 1.25:
			continue
		if Terrain.road_clearance(ex, ez) < 0.5:
			continue
		xf_l.append(_xf(Vector3(ex, 0.0, ez), eyaw, Vector3.ONE * esc))
		col_l.append(_grass_tint(ex, ez, 0.75 * Terrain.dryness_at(ex, ez) + 0.25 * etv))
		extra += 1
	grass_lane = _mm_chunks("grass_lane", short, gm, xf_l, col_l, 120.0, 14.0, 32.0)


const FLAT_W_G := 21.0


# ------------------------------------------------------------------ bushes
func _foliage_mat() -> ShaderMaterial:
	var fm := Shaders.make(Shaders.FOLIAGE)
	wind_mats.append(fm)
	return fm


func _build_bushes() -> void:
	var fm := _foliage_mat()
	var variants: Array = []
	for i in 3:
		var cb: Color = BUSH_BASE[i]
		var ct: Color = BUSH_TOP[i]
		variants.append(MeshKit.blob(Vector3(1.0, 0.7, 1.0), 0.28, 4, 8, 100 + i, _lin(cb), _lin(ct)))
	var buckets: Array = [[], [], []]
	var tries := 0
	var count := 0
	while count < 170 and tries < 3000:
		tries += 1
		var x := rng.randf_range(-190.0, 190.0)
		var z := rng.randf_range(55.0, -340.0)
		if Terrain.in_lane(x, z, 4.0) or _near_pad(x, z, 1.5):
			continue
		var rc := Terrain.road_clearance(x, z)
		if rc < 1.2:
			continue
		# prefer clumps near fences and road edges
		var want := 0.25 + (0.75 if (absf(absf(x) - 27.0) < 6.0 or rc < 6.0) else 0.0)
		if rng.randf() > want:
			continue
		var sc := rng.randf_range(0.55, 1.35)
		var y := Terrain.height_at(x, z)
		var v := rng.randi() % 3
		buckets[v].append(_xf(Vector3(x, y + 0.45 * sc, z), rng.randf() * TAU, Vector3(sc, sc * rng.randf_range(0.8, 1.2), sc)))
		count += 1
		if rng.randf() < 0.55:
			var sx := rng.randf_range(-1.3, 1.3)
			var sz := rng.randf_range(-1.3, 1.3)
			var s2 := sc * rng.randf_range(0.5, 0.8)
			buckets[(v + 1) % 3].append(_xf(Vector3(x + sx, Terrain.height_at(x + sx, z + sz) + 0.4 * s2, z + sz), rng.randf() * TAU, Vector3.ONE * s2))
	for i in 3:
		var cols: Array = []
		for k in buckets[i].size():
			var bo: Vector3 = (buckets[i][k] as Transform3D).origin
			cols.append(_veg_tint(Color.WHITE.lerp(Color(1.2, 1.1, 0.9), rng.randf() * 0.4), bo.x, bo.z))
		_mm(variants[i], fm, buckets[i], cols, true, 260.0, "bush%d" % i)


# ------------------------------------------------------------------ trees
func _build_trees() -> void:
	var fm := _foliage_mat()
	fm.set_shader_parameter("sway", 1.6)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.10
	trunk.bottom_radius = 0.20
	trunk.height = 1.0
	trunk.radial_segments = 6
	trunk.rings = 1
	var trunk_mat := _m("bark", Color(0.27, 0.19, 0.12), 0.95)
	var crown_a := MeshKit.blob(Vector3(1.0, 0.85, 1.0), 0.25, 5, 9, 201, _lin(CROWN_A[0]), _lin(CROWN_A[1]))
	var crown_b := MeshKit.blob(Vector3(0.85, 1.1, 0.85), 0.22, 5, 9, 202, _lin(CROWN_B[0]), _lin(CROWN_B[1]))
	var pine := MeshKit.conifer(1.0, 0.36, 4, 303, _lin(PINE_COLS[0]), _lin(PINE_COLS[1]))
	var trunk_xf: Array = []
	var crown_xf: Array = [[], []]
	var crown_col: Array = [[], []]
	var pine_xf: Array = []
	var pine_col: Array = []
	var tries := 0
	var near := 0
	while near < 62 and tries < 3000:
		tries += 1
		var x := rng.randf_range(-170.0, 170.0)
		var z := rng.randf_range(45.0, -345.0)
		if Terrain.in_lane(x, z, 6.0) or _near_pad(x, z, 3.0) or Terrain.road_clearance(x, z) < 3.0:
			continue
		var y := Terrain.height_at(x, z)
		var s := rng.randf_range(0.8, 1.5)
		if rng.randf() < 0.65:
			var th := 2.6 * s
			trunk_xf.append(_xf(Vector3(x, y + th * 0.5 - 0.1, z), rng.randf() * TAU, Vector3(s, th, s)))
			var vi := rng.randi() % 2
			var cr := 1.9 * s
			crown_xf[vi].append(_xf(Vector3(x, y + th + cr * 0.35, z), rng.randf() * TAU, Vector3.ONE * cr))
			crown_col[vi].append(_veg_tint(Color.WHITE.lerp(Color(1.25, 1.1, 0.8), rng.randf() * 0.5), x, z))
			var ox := rng.randf_range(-1.0, 1.0) * s
			var oz := rng.randf_range(-1.0, 1.0) * s
			var c2 := cr * rng.randf_range(0.55, 0.75)
			crown_xf[1 - vi].append(_xf(Vector3(x + ox, y + th + c2 * 0.2 + 0.4, z + oz), rng.randf() * TAU, Vector3.ONE * c2))
			crown_col[1 - vi].append(_veg_tint(Color.WHITE.lerp(Color(1.2, 1.1, 0.85), rng.randf() * 0.4), x + ox, z + oz))
		else:
			var h := rng.randf_range(5.0, 8.5) * s
			trunk_xf.append(_xf(Vector3(x, y + 0.7, z), 0.0, Vector3(0.7 * s, 1.4, 0.7 * s)))
			pine_xf.append(_xf(Vector3(x, y + 0.6, z), rng.randf() * TAU, Vector3(h * 0.38, h, h * 0.38)))
			pine_col.append(_veg_tint(Color.WHITE.lerp(Color(1.3, 1.2, 0.8), rng.randf() * 0.35), x, z))
		near += 1
	# distant woods (cheap conifers only)
	tries = 0
	var far := 0
	var wood := FastNoiseLite.new()
	wood.seed = 55
	wood.frequency = 0.004
	while far < 340 and tries < 6000:
		tries += 1
		var x := rng.randf_range(-750.0, 750.0)
		var z := rng.randf_range(-60.0, -850.0)
		if absf(x) < 60.0 and z > -420.0:
			continue
		if wood.get_noise_2d(x, z) < 0.12:
			continue
		var y := Terrain.height_at(x, z)
		if y > 120.0 or Terrain.slope_at(x, z) > 0.6:
			continue
		var h := rng.randf_range(9.0, 16.0)
		pine_xf.append(_xf(Vector3(x, y - 0.3, z), rng.randf() * TAU, Vector3(h * 0.4, h, h * 0.4)))
		pine_col.append(_veg_tint(Color.WHITE.lerp(Color(1.25, 1.15, 0.8), rng.randf() * 0.4), x, z))
		far += 1
	_mm(trunk, trunk_mat, trunk_xf, [], true, 300.0, "trunk")
	_mm(crown_a, fm, crown_xf[0], crown_col[0], true, 420.0, "crown_a")
	_mm(crown_b, fm, crown_xf[1], crown_col[1], true, 420.0, "crown_b")
	# pines beyond the sun-shadow distance are a separate layer without shadows (same instances, same positions)
	var pn_xf: Array = []
	var pn_col: Array = []
	var pf_xf: Array = []
	var pf_col: Array = []
	for i in pine_xf.size():
		var po: Vector3 = (pine_xf[i] as Transform3D).origin
		if Vector2(po.x, po.z).length() > PINE_SHADOW_DIST:
			pf_xf.append(pine_xf[i])
			pf_col.append(pine_col[i])
		else:
			pn_xf.append(pine_xf[i])
			pn_col.append(pine_col[i])
	if pn_xf.size() > 0:
		_mm(pine, fm, pn_xf, pn_col, true, 1400.0, "pine")
	if pf_xf.size() > 0:
		_mm(pine, fm, pf_xf, pf_col, false, 1400.0, "pine")


# ------------------------------------------------------------------ rocks
func _build_rocks() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.96
	var rocks: Array = []
	for i in 3:
		rocks.append(MeshKit.blob(Vector3(1.0, 0.7, 0.9), 0.38, 3, 7, 400 + i, Color(0.34, 0.31, 0.27), Color(0.57, 0.53, 0.46), 0.14))
	var buckets: Array = [[], [], []]
	var tries := 0
	var n := 0
	while n < 170 and tries < 3000:
		tries += 1
		var x := rng.randf_range(-230.0, 230.0)
		var z := rng.randf_range(60.0, -360.0)
		if Terrain.in_lane(x, z, 2.0) or _near_pad(x, z, 1.0) or Terrain.road_clearance(x, z) < 1.0:
			continue
		var sl := Terrain.slope_at(x, z)
		if rng.randf() > 0.25 + sl * 1.5:
			continue
		var sc := rng.randf_range(0.25, 1.1) * (1.0 + sl * 1.5)
		var y := Terrain.height_at(x, z)
		buckets[rng.randi() % 3].append(_xf(Vector3(x, y + sc * 0.2, z), rng.randf() * TAU, Vector3(sc, sc * rng.randf_range(0.6, 1.0), sc * rng.randf_range(0.8, 1.2))))
		n += 1
	for i in 3:
		var rcols: Array = []
		for t in buckets[i]:
			rcols.append(_rock_tint((t as Transform3D).origin.x, (t as Transform3D).origin.z))
		_mm(rocks[i], mat, buckets[i], rcols, true, 320.0, "rock%d" % i)


# ------------------------------------------------------------------ fences and signs
func _build_fences() -> void:
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(0.13, 1.25, 0.13)
	var rail_mesh := BoxMesh.new()
	rail_mesh.size = Vector3(0.05, 0.10, 1.0)
	var wood := _m("fence", Color(0.42, 0.33, 0.23), 0.95)
	var posts: Array = []
	var rails: Array = []
	var zs: Array = []
	var z := 44.0
	while z > -342.0:
		zs.append(z)
		z -= 3.0
	for side in [-1.0, 1.0]:
		var fx: float = 24.0 * side
		for i in zs.size():
			var pz: float = zs[i]
			var py := Terrain.height_at(fx, pz)
			posts.append(_xf(Vector3(fx, py + 0.55, pz), 0.0, Vector3.ONE))
			if i < zs.size() - 1:
				var nz: float = zs[i + 1]
				var ny := Terrain.height_at(fx, nz)
				for h in [0.55, 1.02]:
					var a := Vector3(fx, py + h, pz)
					var b := Vector3(fx, ny + h, nz)
					rails.append(Transform3D(Basis.looking_at(b - a, Vector3.UP) * Basis.from_scale(Vector3(1, 1, a.distance_to(b))), (a + b) * 0.5))
	# cross fence at the far end
	var fz := -344.0
	var xx := -24.0
	while xx < 24.0:
		posts.append(_xf(Vector3(xx, Terrain.height_at(xx, fz) + 0.55, fz), 0.0, Vector3.ONE))
		var a2 := Vector3(xx, Terrain.height_at(xx, fz), fz)
		var b2 := Vector3(xx + 3.0, Terrain.height_at(xx + 3.0, fz), fz)
		for h in [0.55, 1.02]:
			var a := a2 + Vector3(0, h, 0)
			var b := b2 + Vector3(0, h, 0)
			rails.append(Transform3D(Basis.looking_at(b - a, Vector3.UP) * Basis.from_scale(Vector3(1, 1, a.distance_to(b))), (a + b) * 0.5))
		xx += 3.0
	_mm(post_mesh, wood, posts, [], true, 420.0, "fence_post")
	_mm(rail_mesh, wood, rails, [], true, 420.0, "fence_rail")
	# danger signs on the fence
	for dz in [-30.0, -120.0, -210.0, -300.0]:
		for side in [-1.0, 1.0]:
			var root := Node3D.new()
			root.position = Vector3(24.5 * side, Terrain.height_at(24.5 * side, dz), dz)
			add_child(root)
			root.rotation.y = (PI / 2.0) * (1.0 if side > 0 else -1.0)
			_box(root, Vector3(0.1, 1.9, 0.1), Vector3(0, 0.95, 0), _m("fence", Color(0.42, 0.33, 0.23), 0.95))
			_box(root, Vector3(0.9, 0.6, 0.04), Vector3(0, 1.75, 0.06), _m("signred", Color(0.70, 0.10, 0.08), 0.6))
			_label(root, "АЮУЛТАЙ\nБУУДЛАГЫН ТАЛБАЙ", 0.12, Color(0.97, 0.95, 0.9), Vector3(0, 1.75, 0.09))


func _build_markers() -> void:
	var white := _m("white", Color(0.90, 0.90, 0.85), 0.7)
	var post_m := _m("fence", Color(0.42, 0.33, 0.23), 0.95)
	var chalk := MeshKit.unshaded(Color(0.95, 0.95, 0.9, 0.85))
	chalk.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	for d in range(25, 301, 25):
		var preset: bool = d in Data.DISTANCES
		for side in [-1.0, 1.0]:
			var x: float = 15.5 * side
			var root := Node3D.new()
			root.position = Vector3(x, 0.0, -float(d))
			add_child(root)
			if preset:
				_box(root, Vector3(0.1, 1.5, 0.1), Vector3(0, 0.75, 0), post_m)
				var board := _box(root, Vector3(1.0, 0.52, 0.04), Vector3(0, 1.45, 0), white)
				board.rotation.y = -side * 0.5
				var lb := _label(board, "%d м" % d, 0.30, Color(0.10, 0.10, 0.10), Vector3(0, 0, 0.03))
				var lb2 := _label(board, "%d м" % d, 0.30, Color(0.10, 0.10, 0.10), Vector3(0, 0, -0.03), Vector3(0, PI, 0))
				lb.double_sided = false
				lb2.double_sided = false
			else:
				_box(root, Vector3(0.1, 0.7, 0.1), Vector3(0, 0.35, 0), post_m)
				_box(root, Vector3(0.12, 0.14, 0.12), Vector3(0, 0.72, 0), white)
		if preset:
			var line := _box(self, Vector3(Terrain.FLAT_W * 2.0 - 4.0, 0.02, 0.22), Vector3(0, 0.025, -float(d)), _m("chalk", Color(0.93, 0.93, 0.88), 0.9), false)
			line.name = "Chalk%d" % d
			for sx in [-7.0, 7.0]:
				_label(self, "%d" % d, 2.6, Color(0.97, 0.97, 0.93), Vector3(sx, 0.06, -float(d) + 2.2), Vector3(-PI / 2.0, 0.0, 0.0))


# ------------------------------------------------------------------ flags and wind sock
func _make_flag(parent: Node, pos: Vector3, height: float, ca: Color, cb: Color) -> Dictionary:
	var root := Node3D.new()
	root.position = pos
	parent.add_child(root)
	_box(root, Vector3(0.07, height, 0.07), Vector3(0, height * 0.5, 0), _m("pole", Color(0.72, 0.73, 0.75), 0.4, 0.8))
	var piv := Node3D.new()
	piv.position = Vector3(0, height - 0.45, 0)
	root.add_child(piv)
	var pm := PlaneMesh.new()
	pm.orientation = PlaneMesh.FACE_Z
	pm.size = Vector2(1.1, 0.62)
	pm.subdivide_width = 10
	pm.subdivide_depth = 2
	pm.center_offset = Vector3(0.55, 0.0, 0.0)
	var cloth := MeshInstance3D.new()
	cloth.mesh = pm
	var fm := Shaders.make(Shaders.FLAG)
	fm.set_shader_parameter("col_a", ca)
	fm.set_shader_parameter("col_b", cb)
	flag_mats.append(fm)
	cloth.material_override = fm
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piv.add_child(cloth)
	var f := {"piv": piv, "cloth": cloth, "ang": 0.0}
	flags.append(f)
	return f


func _build_flags() -> void:
	for d in [50, 100, 150, 200, 250, 300]:
		for side in [-1.0, 1.0]:
			var h := 4.5 + float(d) / 100.0
			_make_flag(self, Vector3(19.0 * side, Terrain.height_at(19.0 * side, -float(d)), -float(d)), h, Color(0.90, 0.32, 0.10), Color(0.97, 0.95, 0.88))
	# wind sock near the firing line
	var root := Node3D.new()
	root.position = Vector3(-5.6, 0.0, -9.0)
	add_child(root)
	var ph := 4.6
	_box(root, Vector3(0.09, ph, 0.09), Vector3(0, ph * 0.5, 0), _m("pole", Color(0.72, 0.73, 0.75), 0.4, 0.8))
	var piv := Node3D.new()
	piv.position = Vector3(0, ph, 0)
	root.add_child(piv)
	var tilt := Node3D.new()
	piv.add_child(tilt)
	var cm := CylinderMesh.new()
	cm.top_radius = 0.07
	cm.bottom_radius = 0.25
	cm.height = 1.5
	cm.radial_segments = 12
	cm.rings = 6
	cm.cap_top = false
	cm.cap_bottom = false
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	var sm := Shaders.make(Shaders.SOCK)
	flag_mats.append(sm)
	mi.material_override = sm
	mi.rotation.z = -PI / 2.0
	mi.position = Vector3(0.75, 0, 0)
	tilt.add_child(mi)
	sock = {"piv": piv, "tilt": tilt, "ang": 0.0}


func _build_range_marker() -> void:
	# Moves to the selected distance so the lane itself shows how far the target is.
	marker_root = Node3D.new()
	add_child(marker_root)
	for side in [-1.0, 1.0]:
		var f := _make_flag(marker_root, Vector3(17.5 * side, 0.0, 0.0), 3.6, Color(1.0, 0.45, 0.05), Color(1.0, 0.92, 0.7))
		marker_flags.append(f)
	var strip_mat := MeshKit.unshaded(Color(1.0, 0.50, 0.08, 1.0), false)
	marker_strip = _box(marker_root, Vector3(Terrain.FLAT_W * 2.0 - 4.0, 0.03, 0.30), Vector3(0, 0.035, 0), strip_mat, false)
	marker_label = _label(marker_root, "100 м", 3.2, Color(1.0, 0.62, 0.15), Vector3(0, 0.07, 3.0), Vector3(-PI / 2.0, 0.0, 0.0))


func set_marker_distance(d: float, show: bool) -> void:
	marker_root.visible = show
	marker_root.position = Vector3(0, 0, -d)
	marker_label.text = "%d м" % int(round(d))
	for f in marker_flags:
		(f.piv as Node3D).get_parent().position.y = Terrain.height_at(17.5, -d)


# ------------------------------------------------------------------ huts, poles, yard, barn
func _roof_prism(parent: Node, size: Vector3, pos: Vector3, mat: Material) -> void:
	# gable roof along X: two sloped boxes
	var pitch := atan2(size.y, size.z * 0.5)
	var slab := sqrt(size.y * size.y + size.z * size.z * 0.25) + 0.15
	for s in [-1.0, 1.0]:
		var b := _box(parent, Vector3(size.x, 0.09, slab), pos + Vector3(0, size.y * 0.5, s * size.z * 0.25), mat)
		b.rotation.x = -s * pitch


func _hut(pos: Vector3, yaw: float, size: Vector3, closed_front: bool, label: String) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = yaw
	add_child(root)
	var wood := _m("hutwall", Color(0.46, 0.36, 0.25), 0.95)
	var dark := _m("hutdark", Color(0.22, 0.16, 0.11), 0.95)
	var tin := _m("tin", Color(0.40, 0.43, 0.44), 0.55, 0.55)
	var w := size.x
	var d := size.z
	var h := size.y
	_box(root, Vector3(w + 0.3, 0.3, d + 0.3), Vector3(0, 0.0, 0), _m("pad", Color(0.40, 0.38, 0.34), 1.0))
	_box(root, Vector3(w, 0.1, d), Vector3(0, 0.2, 0), dark)
	# walls: back, left, right (door side = +z)
	_box(root, Vector3(w, h, 0.12), Vector3(0, 0.25 + h * 0.5, -d * 0.5), wood)
	_box(root, Vector3(0.12, h, d), Vector3(-w * 0.5, 0.25 + h * 0.5, 0), wood)
	_box(root, Vector3(0.12, h, d), Vector3(w * 0.5, 0.25 + h * 0.5, 0), wood)
	if closed_front:
		_box(root, Vector3(w * 0.36, h, 0.12), Vector3(-w * 0.32, 0.25 + h * 0.5, d * 0.5), wood)
		_box(root, Vector3(w * 0.28, h, 0.12), Vector3(w * 0.36, 0.25 + h * 0.5, d * 0.5), wood)
		_box(root, Vector3(w * 0.36, h * 0.3, 0.12), Vector3(0.0 + w * 0.0, 0.25 + h * 0.85, d * 0.5), wood)
		_box(root, Vector3(w * 0.22, h * 0.45, 0.04), Vector3(w * 0.34, 0.25 + h * 0.62, d * 0.5 + 0.05), _m("glass", Color(0.12, 0.2, 0.26), 0.2, 0.2))
	_roof_prism(root, Vector3(w + 0.8, 1.0, d + 0.9), Vector3(0, 0.25 + h, 0), tin)
	# bench and sign
	_box(root, Vector3(w * 0.7, 0.08, 0.4), Vector3(0, 0.75, -d * 0.5 + 0.35), dark)
	if label != "":
		var board := _box(root, Vector3(1.8, 0.4, 0.05), Vector3(0, 0.25 + h + 0.05, d * 0.5 + 0.25), _m("white", Color(0.90, 0.90, 0.85), 0.7))
		_label(board, label, 0.2, Color(0.12, 0.15, 0.08), Vector3(0, 0, 0.03))
	return root


func _build_huts() -> void:
	var y1 := Terrain.height_at(-28.0, 10.0)
	_hut(Vector3(-28.0, y1, 10.0), PI / 2.0, Vector3(4.6, 2.4, 3.4), true, "УДИРДЛАГА")
	var y2 := Terrain.height_at(32.0, -150.0)
	_hut(Vector3(32.0, y2, -150.0), -PI / 2.0, Vector3(3.0, 2.2, 2.4), false, "АЖИГЛАГЧИД")
	var y3 := Terrain.height_at(14.0, -320.0)
	_hut(Vector3(14.0, y3, -320.0), -PI / 2.0, Vector3(3.2, 2.3, 2.6), true, "БАЙНЫ БАЙР")
	# picnic benches by range control
	for i in 2:
		var bx := -30.0 + i * 3.4
		var by := Terrain.height_at(bx, 17.0)
		_box(self, Vector3(1.8, 0.07, 0.7), Vector3(bx, by + 0.78, 17.0), _m("fence", Color(0.42, 0.33, 0.23), 0.95))
		_box(self, Vector3(1.8, 0.07, 0.3), Vector3(bx, by + 0.45, 16.3), _m("fence", Color(0.42, 0.33, 0.23), 0.95))
		_box(self, Vector3(1.8, 0.07, 0.3), Vector3(bx, by + 0.45, 17.7), _m("fence", Color(0.42, 0.33, 0.23), 0.95))


func _build_power_line() -> void:
	var pole_m := _m("pole_wood", Color(0.30, 0.22, 0.15), 0.95)
	var wire_m := _m("wire", Color(0.05, 0.05, 0.05), 0.5)
	var x := -21.0
	var prev := Vector3.ZERO
	var first := true
	var z := 30.0
	while z > -325.0:
		var y := Terrain.height_at(x, z)
		var root := Node3D.new()
		root.position = Vector3(x, y, z)
		add_child(root)
		_box(root, Vector3(0.22, 7.2, 0.22), Vector3(0, 3.6, 0), pole_m)
		_box(root, Vector3(0.12, 0.12, 1.5), Vector3(0, 6.7, 0), pole_m)
		for s in [-0.65, 0.65]:
			_cyl(root, 0.05, 0.05, 0.14, Vector3(0, 6.82, s), _m("insul", Color(0.7, 0.72, 0.68), 0.4), 6)
		if not first:
			for s in [-0.65, 0.65]:
				var a := prev + Vector3(0, 6.85, s)
				var b := Vector3(x, y + 6.85, z + s)
				var mid := (a + b) * 0.5 - Vector3(0, 0.9, 0)
				for k in 2:
					var p0 := a if k == 0 else mid
					var p1 := mid if k == 0 else b
					var wire := _box(self, Vector3(0.02, 0.02, p0.distance_to(p1)), (p0 + p1) * 0.5, wire_m, false)
					wire.look_at_from_position((p0 + p1) * 0.5, p1, Vector3.UP)
		prev = Vector3(x, y, z)
		first = false
		z -= 45.0


func _build_parking() -> void:
	var y := Terrain.height_at(30.0, 24.0)
	var gm := Shaders.make(Shaders.GRAVEL)
	var pad := _box(self, Vector3(26.0, 0.5, 16.0), Vector3(30.0, y - 0.18, 24.0), gm, false)
	pad.rotation.y = 0.12
	# pickup truck
	var t := Node3D.new()
	t.position = Vector3(30.0, y + 0.32, 25.0)
	t.rotation.y = 0.5
	add_child(t)
	var body := _m("truck", Color(0.24, 0.31, 0.20), 0.45, 0.35)
	var glass := _m("tglass", Color(0.08, 0.12, 0.15), 0.1, 0.3)
	var tire := _m("tire", Color(0.06, 0.06, 0.06), 0.9)
	_box(t, Vector3(4.6, 0.7, 1.9), Vector3(0, 0.65, 0), body)
	_box(t, Vector3(1.9, 0.72, 1.76), Vector3(0.45, 1.34, 0), body)
	_box(t, Vector3(1.84, 0.5, 1.8), Vector3(0.45, 1.36, 0), glass)
	_box(t, Vector3(2.1, 0.5, 1.9), Vector3(-1.2, 1.15, 0), body)
	for wx in [-1.5, 1.5]:
		for wz in [-0.95, 0.95]:
			var wm := _cyl(t, 0.42, 0.42, 0.28, Vector3(wx, 0.42, wz), tire, 14)
			wm.rotation.x = PI / 2.0
	# crates and barrels
	for i in 4:
		var cx := 20.0 + i * 1.3
		_box(self, Vector3(1.0, 0.8, 1.0), Vector3(cx, y + 0.4, 31.0 + (i % 2) * 0.6), _m("crate", Color(0.36, 0.29, 0.20), 0.9))
	for i in 3:
		_cyl(self, 0.32, 0.32, 0.95, Vector3(37.0 + i * 0.8, y + 0.48, 30.0), _m("barrel", Color(0.45, 0.17, 0.10), 0.5, 0.4), 12)
	# entrance sign
	var sroot := Node3D.new()
	sroot.position = Vector3(14.0, Terrain.height_at(14.0, 38.0), 38.0)
	sroot.rotation.y = -0.6
	add_child(sroot)
	_box(sroot, Vector3(0.14, 2.4, 0.14), Vector3(-1.2, 1.2, 0), _m("fence", Color(0.42, 0.33, 0.23), 0.95))
	_box(sroot, Vector3(0.14, 2.4, 0.14), Vector3(1.2, 1.2, 0), _m("fence", Color(0.42, 0.33, 0.23), 0.95))
	var board := _box(sroot, Vector3(3.0, 0.8, 0.08), Vector3(0, 2.1, 0), _m("olive", Color(0.25, 0.31, 0.17), 0.7))
	_label(board, "RANGE MASTER\nХөдөөгийн буудлагын талбай", 0.32, Color(0.92, 0.86, 0.68), Vector3(0, 0, 0.05))


func _build_barn() -> void:
	var bx := -165.0
	var bz := -245.0
	var by := Terrain.height_at(bx, bz)
	var root := Node3D.new()
	root.position = Vector3(bx, by, bz)
	root.rotation.y = 0.5
	add_child(root)
	var red := _m("barn", Color(0.46, 0.14, 0.10), 0.9)
	var white := _m("white", Color(0.90, 0.90, 0.85), 0.7)
	var tin := _m("tin", Color(0.40, 0.43, 0.44), 0.55, 0.55)
	_box(root, Vector3(14.0, 5.5, 9.0), Vector3(0, 2.7, 0), red)
	_roof_prism(root, Vector3(15.0, 3.6, 10.0), Vector3(0, 5.5, 0), tin)
	_box(root, Vector3(3.6, 4.0, 0.2), Vector3(0, 2.0, 4.55), white)
	_cyl(root, 2.0, 2.0, 12.0, Vector3(10.0, 6.0, -2.0), _m("silo", Color(0.70, 0.72, 0.72), 0.5, 0.5), 14)
	var cap := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 2.0
	sph.height = 2.4
	cap.mesh = sph
	cap.material_override = tin
	cap.position = Vector3(10.0, 12.0, -2.0)
	root.add_child(cap)


# ------------------------------------------------------------------ per frame
func update(dt: float, wind: WindManager) -> void:
	var vcam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if vcam != null:
		update_lod(vcam.global_position)
	for m in wind_mats:
		(m as ShaderMaterial).set_shader_parameter("wind", wind.vec)
	for m in flag_mats:
		(m as ShaderMaterial).set_shader_parameter("wspeed", wind.speed)
	var sp := wind.speed
	var target_ang := atan2(-wind.vec.z, wind.vec.x)
	var k := 1.0 - exp(-dt * 3.0)
	var droop := lerpf(1.35, 0.04, clampf(sp / 5.0, 0.0, 1.0))
	var stretch := lerpf(0.7, 1.0, clampf(sp / 6.0, 0.0, 1.0))
	for f in flags:
		f.ang = lerp_angle(f.ang, target_ang, k)
		(f.piv as Node3D).rotation = Vector3(0.0, f.ang, -droop)
		(f.cloth as Node3D).scale = Vector3(stretch, 1.0, 1.0)
	if not sock.is_empty():
		sock.ang = lerp_angle(sock.ang, target_ang, k)
		(sock.piv as Node3D).rotation.y = sock.ang
		(sock.tilt as Node3D).rotation.z = -lerpf(1.25, 0.0, clampf(sp / 5.5, 0.0, 1.0))
