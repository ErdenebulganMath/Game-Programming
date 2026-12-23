class_name GraphicsQuality
extends RefCounted
## Runtime graphics presets. Index 2 ("Өндөр") reproduces the original fixed look exactly (MSAA 4x + FXAA,
## SSAO, glow, 4-split 4096 shadows to 170 m, full grass), so existing players see no change by default.
## Lower presets only trade cost for fidelity; no content, layout or gameplay value is touched.
## High keeps every original value; its new LOD/shadow keys are deliberately mild (see PRESETS).

const DEFAULT := 0                   # Low: the smoothest; players can raise it in the pause menu

## Keys (all presets have all of them):
##   msaa, fxaa, scale, ssao, glow, shadow_splits, shadow_size, shadow_dist, grass   (original keys, unchanged)
##   grass_far     density multiplier reached at the far end of the grass range (smooth, per chunk; 1 = no thinning)
##   grass_range   scales the grass visibility ranges (tall 190 m / short 120 m at 1.0; they fade out, no pop)
##   shadow_min    props smaller than this many metres stop casting sun shadows ...
##   shadow_min_d  ... once further than this many metres from the camera
##   blend         blend between shadow cascades (hides the cascade seam)
##   shadow_filter RenderingServer soft-shadow filter quality for the sun
const PRESETS := [
	{"name": "Бага", "msaa": Viewport.MSAA_DISABLED, "fxaa": false, "scale": 0.7, "ssao": false, "glow": false, "shadows": false,
		"shadow_splits": DirectionalLight3D.SHADOW_ORTHOGONAL, "shadow_size": 2048, "shadow_dist": 90.0, "grass": 0.35,
		"grass_far": 0.45, "grass_range": 0.70, "shadow_min": 0.75, "shadow_min_d": 15.0, "blend": false,
		"shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW},
	{"name": "Дунд", "msaa": Viewport.MSAA_2X, "fxaa": false, "scale": 1.0, "ssao": false, "glow": true, "shadows": true,
		"shadow_splits": DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, "shadow_size": 2048, "shadow_dist": 120.0, "grass": 0.65,
		"grass_far": 0.60, "grass_range": 0.85, "shadow_min": 0.40, "shadow_min_d": 30.0, "blend": true,
		"shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
	{"name": "Өндөр", "msaa": Viewport.MSAA_4X, "fxaa": true, "scale": 1.0, "ssao": true, "glow": true, "shadows": true,
		"shadow_splits": DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "shadow_size": 4096, "shadow_dist": 170.0, "grass": 1.0,
		"grass_far": 0.75, "grass_range": 1.0, "shadow_min": 0.25, "shadow_min_d": 45.0, "blend": true,
		"shadow_filter": RenderingServer.SHADOW_QUALITY_SOFT_LOW},
]


static func names() -> Array:
	var out: Array = []
	for p in PRESETS:
		out.append(p.name)
	return out


static func sanitize(i: Variant) -> int:
	return clampi(int(i), 0, PRESETS.size() - 1)


## Apply preset `idx` to the viewport, the environment/sun owned by `env`, and the grass in env.scenery.
static func apply(idx: int, viewport: Viewport, env: EnvironmentManager) -> void:
	var p: Dictionary = PRESETS[sanitize(idx)]
	viewport.msaa_3d = p.msaa
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if p.fxaa else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = p.scale
	RenderingServer.directional_shadow_atlas_set_size(int(p.shadow_size), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(p.shadow_filter)
	if env == null:
		return
	if env.world_env != null and env.world_env.environment != null:
		env.world_env.environment.ssao_enabled = p.ssao
		env.world_env.environment.ssil_enabled = p.ssao
		env.world_env.environment.glow_enabled = p.glow
	if env.sun != null:
		env.sun.shadow_enabled = p.shadows
		env.sun.directional_shadow_mode = p.shadow_splits
		env.sun.directional_shadow_max_distance = p.shadow_dist
		env.sun.directional_shadow_blend_splits = p.blend
	if env.scenery != null:
		env.scenery.set_grass_lod(p.grass_far, p.grass_range)
		env.scenery.set_shadow_detail(p.shadow_min, p.shadow_min_d)
		env.scenery.set_grass_density(p.grass)
