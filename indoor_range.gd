class_name IndoorRange
extends Node3D
## Indoor hall (assets/indoor/range.glb). Model: booths face +Z, hall 17 x 17 m. World: the player's booth is at
## the origin, shooting toward -Z. Everything past the booths (model z > CUT) is pushed EXTRA metres further so
## that a 25 m target fits; the booths themselves are not stretched.

const LANE_X := 0.83        # model x of the player's booth
const EYE_Z := -4.3         # model z of the shooter's eye
const CUT := -3.0
const EXTRA := 14.5
const FAR_Z := -(8.35 + EXTRA - EYE_Z)   # world z of the far wall
const HALF_X := 8.3

var environment: Environment


static func blocks(p: Vector3) -> bool:
	return p.z <= FAR_Z or absf(p.x + LANE_X) >= HALF_X or p.y >= 2.9


func build() -> void:
	var model: Node3D = load("res://assets/indoor/range.glb").instantiate()
	var holder := Node3D.new()
	holder.rotation.y = PI
	holder.position = Vector3(LANE_X, 0, EYE_Z)
	add_child(holder)
	holder.add_child(model)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D()
		var n: Node = mi
		while n != model:
			xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var box := xf * mi.get_aabb()
		# the moving target uses the player's lane, so the model's own paper there is hidden
		if "Target Holder" in String(mi.name) and absf(box.get_center().x - LANE_X) < 0.5:
			mi.visible = false
		mi.mesh = _stretch(mi.mesh, xf)
	for p in [Vector3(-4, 2.2, -1), Vector3(3, 2.2, -1), Vector3(-4, 2.2, -10), Vector3(3, 2.2, -10),
			Vector3(-4, 2.2, -19), Vector3(3, 2.2, -19), Vector3(-0.8, 2.2, -25)]:
		var l := OmniLight3D.new()
		l.position = p
		l.omni_range = 11.0
		l.light_energy = 0.8
		add_child(l)
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.05, 0.05, 0.06)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.8, 0.82, 0.86)
	environment.ambient_light_energy = 0.8
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES


func _stretch(src: Mesh, xf: Transform3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	var inv := xf.affine_inverse()
	for s in src.get_surface_count():
		var arr := src.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			var p := xf * verts[i]
			if p.z > CUT:
				p.z += EXTRA
				verts[i] = inv * p
		arr[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mat: BaseMaterial3D = src.surface_get_material(s).duplicate()
		if "Glass" in mat.resource_name:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.7, 0.8, 0.85, 0.22)
		elif mat.albedo_texture == null:
			mat.albedo_color = mat.albedo_color.darkened(0.3)
		# stretched surfaces: map the texture in world space so it does not smear
		if mat.resource_name in ["Ceiling", "Wall Accent"]:
			mat.uv1_triplanar = true
			mat.uv1_world_triplanar = true
			mat.uv1_scale = Vector3.ONE * 0.3
		out.surface_set_material(s, mat)
	return out
