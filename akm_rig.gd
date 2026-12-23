extends Node3D
## Animated AKM with the shooter's arms (assets/akm_rig/AKM_Animated.fbx). The file holds one long clip, which is cut
## into pieces here and seeked by hand, so shooting, both reloads and pause stay in step with the game.

const DIR := "res://assets/akm_rig/"
const FPS := 30.0
## Frame ranges inside the clip. Each starts and ends in the rest pose.
const FIRE := [0, 8]
const RELOAD_EMPTY := [8, 97]     # magazine change, then the charging handle
const RELOAD := [98, 152]         # magazine change only (a round is still chambered)
const IDLE := [199, 221]          # breathing
## Fit to the game's gun space (barrel along -Z, bore at y = 0), measured from the mesh in the rest pose.
const S := 0.81                               # model units to metres
const MUZZLE_SRC := Vector3(0.0, 0.129, 0.7507)
const MUZZLE_Z := -0.66                       # same as Data.GUNS.rifle.muzzle
## Nose-up tilt so the front post tip shows just above the rear leaf (the mesh has almost no notch).
const SIGHT_TILT := 0.0237
const MATS := {
	"arms.001": ["armColor", "armNormal", "armmetallic", "armRoughness"],
	"M_AKM_body": ["AKM_body_Albedo", "AKM_body_Normal", "AKM_body_Metalness", "AKM_body_Roughness"],
	"M_AKM_furniture": ["AKM_furniture_Albedo", "AKM_furniture_Normal", "AKM_furniture_Metalness", "AKM_furniture_Roughness"],
	"Material.012": ["AK-74_mag_bak30rds_Albedo", "AK-74_mag_bak30rds_Normal", "AK-74_mag_bak30rds_Metalness", "AK-74_mag_bak30rds_Roughness"],
}

var anim: AnimationPlayer
var frame := 0.0          # frame of the clip being shown
var _fire_t := 1.0        # seconds since the last shot
var _idle_t := 0.0


func _init() -> void:
	name = "AKM"
	var model: Node3D = (load(DIR + "AKM_Animated.fbx") as PackedScene).instantiate()
	var basis := Basis(Vector3.RIGHT, SIGHT_TILT) * Basis(Vector3.UP, PI).scaled(Vector3.ONE * S)
	model.transform = Transform3D(basis, Vector3(0.0, 0.0, MUZZLE_Z) - basis * MUZZLE_SRC)
	add_child(model)
	var made := {}
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		mi.extra_cull_margin = 2.0       # the skinned arms move outside their rest bounds
		for i in mi.mesh.get_surface_count():
			var key: String = mi.mesh.surface_get_material(i).resource_name
			if not made.has(key):
				made[key] = _material(MATS[key])
			mi.set_surface_override_material(i, made[key])
	anim = model.find_child("AnimationPlayer", true, false)
	anim.play(anim.get_animation_list()[0])
	anim.pause()
	anim.seek(0.0, true)


static func _material(t: Array) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(DIR + t[0] + ".png")
	m.normal_enabled = true
	m.normal_texture = load(DIR + t[1] + ".png")
	m.metallic = 1.0
	m.metallic_texture = load(DIR + t[2] + ".png")
	m.roughness_texture = load(DIR + t[3] + ".png")
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.metallic_specular = 0.4       # less blue sky glare than the default 0.5
	if t[0].begins_with("AK-74_mag"):
		m.metallic_texture = null    # worn blued-steel magazine
		m.metallic = 0.7
	elif t[0].begins_with("AKM_furniture"):
		m.roughness = 0.9
	return m


func shot() -> void:
	_fire_t = 0.0


## `reload_prog` is 0..1 while reloading, negative otherwise. While aiming the rig holds still so the sights line up.
func advance(dt: float, reload_prog: float, empty: bool, aiming: bool) -> void:
	_fire_t += dt
	_idle_t += dt
	if reload_prog >= 0.0:
		var r: Array = RELOAD_EMPTY if empty else RELOAD
		frame = lerpf(r[0], r[1], reload_prog)
	elif _fire_t * FPS < FIRE[1]:
		frame = _fire_t * FPS
	elif aiming:
		frame = 0.0
		_idle_t = 0.0
	else:
		frame = IDLE[0] + fmod(_idle_t * FPS * 0.3, float(IDLE[1] - IDLE[0]))
	anim.seek(frame / FPS, true)
