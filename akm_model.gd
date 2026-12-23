extends RefCounted
## AKM (AK-47 family) view-model built from a reference photo (assets/akm.png, see tools/build_akm_assets.py).
## Same technique as svd_model.gd: photo silhouettes (stock, grip, receiver, hand-guard, curved magazine, trigger
## guard, sights) are extruded sideways, round parts (barrel, upper hand-guard, cleaning rod, muzzle nut) are lathes
## measured on the photo, and the photo is projected onto the flanks (the left flank shows it mirrored). The rear
## sight is two blades with a notch between them. Without the texture it still builds.
##
## Local space: origin on the bore axis at the rear of the receiver, -Z towards the muzzle (z = -0.66 as in
## Data.GUNS.rifle.muzzle), +Y up. The sight line is SIGHT_H above the bore (Data.GUNS.rifle.sight).

const Data_ := preload("res://scripts/akm_model_data.gd")
const TEX_PATH := "res://assets/akm.png"

const S := 0.00073        # metres per photo pixel (a real AKM is about 0.00071)
const PX0 := 392.0        # photo x of the rear of the receiver -> local z = 0
const PY0 := 326.5        # photo y of the bore axis -> local y = 0
const TX0 := 52.0
const TY0 := 240.0
const TW := 1253.0
const TH := 370.0
const SIGHT_H := (PY0 - 252.0) * S   # = 0.0544, keep Data.GUNS.rifle.sight equal to this

const HANDGUARD := [[822, 19], [826, 21], [976, 21], [980, 19]]   # upper (gas tube) hand-guard, centre py 284
const BARREL := [[975, 11.5], [1245, 11.5], [1245, 12.8], [1276, 12.8], [1283, 11], [1294, 11]]
const ROD := [[985, 3], [1235, 3]]


static func build() -> Node3D:
	var root := Node3D.new()
	root.name = "AKM"
	var tex: Texture2D = null
	if ResourceLoader.exists(TEX_PATH):
		tex = load(TEX_PATH) as Texture2D
	var mats: Array[StandardMaterial3D] = [
		_material(tex, Color("c8b09a"), 0.5, 0.0, true),     # wood / bakelite
		_material(tex, Color("b8b8b8"), 0.6, 0.15, false),   # steel
		_material(tex, Color("c8b09a"), 0.5, 0.0, true),     # butt-stock (own mesh, hidden while aiming down the sights)
	]
	var sts: Array[SurfaceTool] = []
	for i in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts.append(st)
	for name in Data_.PARTS:
		var p: Array = Data_.PARTS[name]
		for sh in p[3]:
			if name == "frontsight":   # cut the wide silhouette below the sight line; the thin post is added after
				sh = _lowered(sh, 275.0)
			_extrude(sts[2 if name == "stock" else int(p[2])], sh, float(p[0]), float(p[1]))
	# front post narrower than the rear notch, its tip exactly on the sight line (py 252), with a low ear each side
	_extrude(sts[1], _box(1232.0, 252.0, 1242.0, 276.0), 2.6, 0.0)
	for x in [-8.0, 8.0]:
		_extrude(sts[1], _box(1228.0, 258.0, 1246.0, 276.0), 1.2, x)
	_lathe(sts[0], HANDGUARD, 284.0, 1.0, 24)
	_lathe(sts[1], BARREL, 326.5, 1.0, 20)
	_lathe(sts[1], ROD, 344.5, 1.0, 8)
	var mesh := ArrayMesh.new()
	for i in 2:
		sts[i].commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats[i])
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# The shoulder stock sits right under the camera; main.gd hides it while aiming so it does not fill the sight picture.
	var smesh := ArrayMesh.new()
	sts[2].commit(smesh)
	smesh.surface_set_material(0, mats[2])
	var si := MeshInstance3D.new()
	si.name = "Stock"
	si.mesh = smesh
	si.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(si)
	return root


static func _material(tex: Texture2D, tint: Color, rough: float, metal: float, wood: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.5
	if tex != null:
		m.albedo_texture = tex
		m.albedo_color = tint
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	else:
		m.albedo_color = Color("6b4a2c") if wood else Color("33383d")
	return m


static func _p(px: float, py: float, depth: float) -> Vector3:
	return Vector3(depth * S, (PY0 - py) * S, -(px - PX0) * S)


static func _uv(px: float, py: float) -> Vector2:
	return Vector2((px - TX0) / TW, (py - TY0) / TH)


## Adds one triangle; winding is fixed so that the front face looks along n (Godot: clockwise = front).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, ua: Vector2, ub: Vector2, uc: Vector2,
		na := Vector3.ZERO, nb := Vector3.ZERO, nc := Vector3.ZERO) -> void:
	if na == Vector3.ZERO:
		na = n; nb = n; nc = n
	if (b - a).cross(c - a).dot(n) > 0.0:
		var tp := b; b = c; c = tp
		var tu := ub; ub = uc; uc = tu
		var tn := nb; nb = nc; nc = tn
	st.set_normal(na); st.set_uv(ua); st.add_vertex(a)
	st.set_normal(nb); st.set_uv(ub); st.add_vertex(b)
	st.set_normal(nc); st.set_uv(uc); st.add_vertex(c)


## A photo silhouette pushed out +-hw (photo px) to both sides.
static func _box(x0: float, y0: float, x1: float, y1: float) -> Array:
	return [[x0, y0, x1, y0, x1, y1, x0, y1], [4], [0, 1, 2, 0, 2, 3]]


static func _lowered(sh: Array, top: float) -> Array:
	var f: Array = sh[0].duplicate()
	for i in range(1, f.size(), 2):
		f[i] = maxf(f[i], top)
	return [f, sh[1], sh[2]]


static func _extrude(st: SurfaceTool, sh: Array, hw: float, off: float) -> void:
	var f: Array = sh[0]
	var ends: Array = sh[1]
	var tris: Array = sh[2]
	for side in [-1.0, 1.0]:
		var n := Vector3(side, 0, 0)
		for i in range(0, tris.size(), 3):
			var ia: int = tris[i]; var ib: int = tris[i + 1]; var ic: int = tris[i + 2]
			var a := Vector2(f[ia * 2], f[ia * 2 + 1])
			var b := Vector2(f[ib * 2], f[ib * 2 + 1])
			var c := Vector2(f[ic * 2], f[ic * 2 + 1])
			_tri(st, _p(a.x, a.y, off + side * hw), _p(b.x, b.y, off + side * hw), _p(c.x, c.y, off + side * hw), n, _uv(a.x, a.y), _uv(b.x, b.y), _uv(c.x, c.y))
	var start := 0
	for e in ends:
		var cnt: int = e - start
		var edge_n: Array[Vector2] = []
		for k in cnt:
			var a := Vector2(f[(start + k) * 2], f[(start + k) * 2 + 1])
			var b := Vector2(f[(start + (k + 1) % cnt) * 2], f[(start + (k + 1) % cnt) * 2 + 1])
			var d := b - a
			edge_n.append(Vector2(d.y, -d.x).normalized())   # outward in photo space (outer ring +area, holes -area)
		for k in cnt:
			var k2 := (k + 1) % cnt
			var a := Vector2(f[(start + k) * 2], f[(start + k) * 2 + 1])
			var b := Vector2(f[(start + k2) * 2], f[(start + k2) * 2 + 1])
			var en: Vector2 = edge_n[k]
			var n_a := en
			var n_b := en
			var prev: Vector2 = edge_n[(k + cnt - 1) % cnt]
			var nxt: Vector2 = edge_n[k2]
			if prev.dot(en) > 0.6: n_a = (prev + en).normalized()
			if nxt.dot(en) > 0.6: n_b = (nxt + en).normalized()
			var w := Vector3(0, -en.y, -en.x)
			var wa := Vector3(0, -n_a.y, -n_a.x)
			var wb := Vector3(0, -n_b.y, -n_b.x)
			var a0 := _p(a.x, a.y, off - hw); var a1 := _p(a.x, a.y, off + hw)
			var b0 := _p(b.x, b.y, off - hw); var b1 := _p(b.x, b.y, off + hw)
			# top / bottom / end faces: one flat colour per quad, taken from the photo just inside the edge
			# (projecting the side photo onto them would only smear stripes across the face)
			var inside := (a + b) * 0.5 - en * 4.0
			var uc := _uv(inside.x, inside.y)
			_tri(st, a0, b0, b1, w, uc, uc, uc, wa, wb, wb)
			_tri(st, a0, b1, a1, w, uc, uc, uc, wa, wb, wa)
		start = e


## Body of revolution around a horizontal axis. prof = [[px, radius, (centre py)], ...]; xs squashes the section sideways.
static func _lathe(st: SurfaceTool, prof: Array, cy: float, xs: float, seg: int) -> void:
	for i in prof.size() - 1:
		var a: Array = prof[i]
		var b: Array = prof[i + 1]
		var cya: float = a[2] if a.size() > 2 else cy
		var cyb: float = b[2] if b.size() > 2 else cy
		var dpx: float = b[0] - a[0]
		var dr: float = b[1] - a[1]
		# profile normal in (radial, forward) space
		var nrm := Vector2(dpx, -dr).normalized() if (absf(dpx) + absf(dr)) > 0.0001 else Vector2(1, 0)
		if absf(dpx) < 0.0001:
			nrm = Vector2(0, -1.0 if dr > 0.0 else 1.0)     # flat step: faces the rear when it grows, the muzzle when it shrinks
		for s in seg:
			var t0 := TAU * float(s) / seg
			var t1 := TAU * float(s + 1) / seg
			var p00 := _p(a[0], cya - a[1] * cos(t0), a[1] * sin(t0) * xs)
			var p01 := _p(a[0], cya - a[1] * cos(t1), a[1] * sin(t1) * xs)
			var p10 := _p(b[0], cyb - b[1] * cos(t0), b[1] * sin(t0) * xs)
			var p11 := _p(b[0], cyb - b[1] * cos(t1), b[1] * sin(t1) * xs)
			var u00 := _uv(a[0], cya - a[1] * cos(t0)); var u01 := _uv(a[0], cya - a[1] * cos(t1))
			var u10 := _uv(b[0], cyb - b[1] * cos(t0)); var u11 := _uv(b[0], cyb - b[1] * cos(t1))
			var n0 := _ring_n(t0, nrm, xs)
			var n1 := _ring_n(t1, nrm, xs)
			var nm := (n0 + n1).normalized()
			_tri(st, p00, p10, p11, nm, u00, u10, u11, n0, n0, n1)
			_tri(st, p00, p11, p01, nm, u00, u11, u01, n0, n1, n1)
	# end caps
	for end in [0, 1]:
		var q: Array = prof[0] if end == 0 else prof[prof.size() - 1]
		var cyq: float = q[2] if q.size() > 2 else cy
		var nn := Vector3(0, 0, 1.0 if end == 0 else -1.0)
		var ctr := _p(q[0], cyq, 0.0)
		for s in seg:
			var t0 := TAU * float(s) / seg
			var t1 := TAU * float(s + 1) / seg
			_tri(st, ctr, _p(q[0], cyq - q[1] * cos(t0), q[1] * sin(t0) * xs), _p(q[0], cyq - q[1] * cos(t1), q[1] * sin(t1) * xs), nn,
				_uv(q[0], cyq), _uv(q[0], cyq - q[1] * cos(t0)), _uv(q[0], cyq - q[1] * cos(t1)))


static func _ring_n(t: float, nrm: Vector2, xs: float) -> Vector3:
	# nrm.x = radial part, nrm.y = part along +photo x (forward = local -Z)
	var radial := Vector3(sin(t) / maxf(xs, 0.01), cos(t), 0.0).normalized()
	return (radial * nrm.x + Vector3(0, 0, -nrm.y)).normalized()
