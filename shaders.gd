class_name Shaders
extends RefCounted
## Procedural shaders for the countryside. Everything is plain code: no textures are loaded.
## Wind-driven shaders take a `wind` uniform (world-space vec3, m/s) that EnvironmentManager updates every frame.

const NOISE_LIB := """
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}
"""

const TERRAIN := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform float lane_half_w = 22.0;
uniform float lane_z_near = 46.0;
uniform float lane_z_far = -336.0;
uniform vec3 track_col : source_color = vec3(0.47, 0.37, 0.25);
varying vec3 wpos;
varying vec3 wnrm;
""" + NOISE_LIB + """
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float d = length(VERTEX);
	float fade = 1.0 - smoothstep(30.0, 170.0, d);
	float n1 = fbm(wpos.xz * 0.35);
	vec3 col = COLOR.rgb * (0.80 + 0.40 * n1);
	if (fade > 0.0) {
		// close-range detail only: beyond ~170 m these terms are exactly zero, so the noise is skipped
		float n2 = vnoise(wpos.xz * 5.0);
		float n3 = vnoise(wpos.xz * 31.0);
		float n4 = vnoise(vec2(wpos.x * 90.0, wpos.z * 14.0));   // fine blade streaks
		col *= 1.0 + (n2 - 0.5) * 0.45 * fade + (n3 - 0.5) * 0.35 * fade + (n4 - 0.5) * 0.30 * fade;
	}
	// large-scale tonal breakup, strong enough to read on far hills and mountains
	float big = fbm(wpos.xz * 0.018 + vec2(3.1, 7.7));
	col *= 0.78 + 0.50 * big;
	// rock strata on steep faces: horizontal bands broken up by noise
	float steep = clamp((1.0 - wnrm.y) * 2.2, 0.0, 1.0);
	float strata = vnoise(vec2(wpos.y * 0.30 + vnoise(wpos.xz * 0.06) * 5.0, (wpos.x + wpos.z) * 0.02));
	col *= 1.0 + steep * (strata - 0.5) * 0.75;
	// a worn dirt track winding down the middle of the lane to the target line
	float tc = 3.2 * sin(wpos.z * 0.035) + 1.3 * sin(wpos.z * 0.11 + 1.7);
	float tw = 1.15 + 0.35 * vnoise(vec2(wpos.z * 0.4, 2.0));
	float td = abs(wpos.x - tc) + (vnoise(wpos.xz * 3.0) - 0.5) * 0.5;
	float track = (1.0 - smoothstep(tw * 0.6, tw, td)) * step(wpos.z, 8.0) * step(-330.0, wpos.z);
	float rut = smoothstep(0.30, 0.0, abs(abs(wpos.x - tc) - tw * 0.45));
	vec3 tcol = track_col * (0.80 + 0.40 * vnoise(wpos.xz * 9.0)) * (1.0 - 0.25 * rut);
	col = mix(col, tcol, track * (1.0 - smoothstep(0.0, 0.9, abs(wpos.x) / 22.0)) * 0.92);
	float inlane = (1.0 - smoothstep(lane_half_w - 2.0, lane_half_w + 1.0, abs(wpos.x))) * step(lane_z_far, wpos.z) * step(wpos.z, lane_z_near);
	float band = step(0.5, fract(-wpos.z / 50.0));
	col *= 1.0 + inlane * (band - 0.5) * 0.13;
	// surface relief: lumps and grass clumps close up, rocky ridges and gullies far away
	vec2 rp = wpos.xz;
	vec3 wn = wnrm;
	if (fade > 0.0) {
		float e = 0.04;
		float h0 = vnoise(rp * 2.6) * 0.10 + vnoise(rp * 9.0) * 0.045 + vnoise(rp * 38.0) * 0.014;
		float hx = vnoise((rp + vec2(e, 0.0)) * 2.6) * 0.10 + vnoise((rp + vec2(e, 0.0)) * 9.0) * 0.045 + vnoise((rp + vec2(e, 0.0)) * 38.0) * 0.014;
		float hz = vnoise((rp + vec2(0.0, e)) * 2.6) * 0.10 + vnoise((rp + vec2(0.0, e)) * 9.0) * 0.045 + vnoise((rp + vec2(0.0, e)) * 38.0) * 0.014;
		wn += vec3(-(hx - h0), 0.0, -(hz - h0)) / e * 0.85 * fade * (1.0 - 0.6 * track);
	}
	float far_k = smoothstep(70.0, 450.0, d);
	if (far_k > 0.0) {
		float e2 = 3.0;
		float f0 = fbm(rp * 0.045);
		float fx = fbm((rp + vec2(e2, 0.0)) * 0.045);
		float fz = fbm((rp + vec2(0.0, e2)) * 0.045);
		float g = (1.0 - wnrm.y) * 3.0 + 0.25;
		wn += vec3(-(fx - f0), 0.0, -(fz - f0)) / e2 * 14.0 * far_k * clamp(g, 0.0, 1.5);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn), 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

## Bench planks: per-board tint, long grain streaks and dark seams (object-space, so it needs no UVs).
const WOOD := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 base : source_color = vec3(0.50, 0.36, 0.22);
varying vec3 lp;
""" + NOISE_LIB + """
void vertex() {
	lp = VERTEX;
}
void fragment() {
	float plank = floor(lp.z * 9.0);
	float pr = hash21(vec2(plank, 3.7));
	float fz = fract(lp.z * 9.0);
	float seam = smoothstep(0.0, 0.06, fz) * smoothstep(1.0, 0.94, fz);
	float g = vnoise(vec2(lp.x * 4.0 + pr * 40.0, lp.z * 90.0 + plank * 5.0));
	float g2 = vnoise(vec2(lp.x * 26.0, lp.z * 170.0 + pr * 10.0));
	vec3 col = base * (0.78 + 0.45 * pr) * (0.78 + 0.34 * g) * (0.92 + 0.16 * g2);
	col *= mix(0.40, 1.0, seam);
	ALBEDO = col;
	ROUGHNESS = 0.8;
	SPECULAR = 0.3;
}
"""

## Sandbag canvas: fine weave and uneven dirt.
const CANVAS := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform vec3 base : source_color = vec3(0.60, 0.52, 0.34);
""" + NOISE_LIB + """
void fragment() {
	float weave = sin(UV.x * 360.0) * sin(UV.y * 180.0);
	float dirt = vnoise(UV * vec2(22.0, 11.0)) * 0.6 + vnoise(UV * vec2(90.0, 45.0)) * 0.4;
	float crease = smoothstep(0.35, 0.5, abs(vnoise(UV * vec2(6.0, 3.0)) - 0.5));
	ALBEDO = base * (0.80 + 0.30 * dirt) * (0.93 + 0.07 * weave) * (1.0 - 0.18 * crease);
	ROUGHNESS = 1.0;
}
"""

const ROAD := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform vec3 dirt : source_color = vec3(0.52, 0.40, 0.27);
uniform vec3 grass : source_color = vec3(0.30, 0.38, 0.16);
varying vec3 wpos;
""" + NOISE_LIB + """
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float c = abs(UV.x - 0.5) * 2.0;
	float rut = smoothstep(0.2, 0.0, abs(c - 0.5));
	float strip = smoothstep(0.2, 0.05, c);
	float n = fbm(wpos.xz * 0.8);
	float g = vnoise(wpos.xz * 14.0);
	vec3 col = dirt * (0.78 + 0.45 * n) * (1.0 - 0.22 * rut) * (0.92 + 0.16 * g);
	col = mix(col, grass * (0.8 + 0.4 * n), strip * 0.7);
	col = mix(col, grass * 0.9, smoothstep(0.82, 1.0, c) * 0.5);
	ALBEDO = col;
	ALPHA = smoothstep(1.0, 0.72, c);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

const GRAVEL := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform vec3 base : source_color = vec3(0.34, 0.31, 0.26);
varying vec3 wpos;
""" + NOISE_LIB + """
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float d = length(VERTEX);
	float fade = 1.0 - smoothstep(25.0, 120.0, d);
	float c = fbm(wpos.xz * 1.3);
	vec3 col = base * (0.8 + 0.4 * c);
	if (fade > 0.0) {
		float a = vnoise(wpos.xz * 22.0);
		float b = vnoise(wpos.xz * 70.0);
		col *= 1.0 + ((a - 0.5) * 0.5 + (b - 0.5) * 0.4) * fade;
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

const GRASS := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform vec3 wind = vec3(0.0);
uniform vec3 base_col : source_color = vec3(0.12, 0.20, 0.06);
uniform vec3 tip_col : source_color = vec3(0.50, 0.62, 0.22);
varying float hgt;
void vertex() {
	hgt = UV.y;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sp = length(wind);
	vec2 wd = sp > 0.01 ? wind.xz / sp : vec2(1.0, 0.0);
	float bend = UV.y * UV.y;
	float wave = sin(dot(wp.xz, wd) * 0.30 - TIME * (1.4 + sp * 0.55)) * 0.5 + 0.5;
	float flutter = sin(TIME * 3.1 + wp.x * 1.7 + wp.z * 1.3);
	float amt = bend * (0.04 + sp * 0.040 * (0.5 + 0.5 * wave) + flutter * 0.012 * (0.4 + sp * 0.12));
	vec3 disp = vec3(wd.x, 0.0, wd.y) * amt;
	// inverse(mat3(MODEL_MATRIX)) * disp without the matrix inverse: exact because every instance matrix here is
	// a yaw rotation with x/z-uniform scale, i.e. its columns are mutually orthogonal.
	mat3 mm3 = mat3(MODEL_MATRIX);
	VERTEX += vec3(dot(mm3[0], disp) / dot(mm3[0], mm3[0]), dot(mm3[1], disp) / dot(mm3[1], mm3[1]), dot(mm3[2], disp) / dot(mm3[2], mm3[2]));
	NORMAL = vec3(0.0, 1.0, 0.0);
}
void fragment() {
	ALBEDO = mix(base_col, tip_col, hgt) * COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	BACKLIGHT = vec3(0.14, 0.14, 0.06);
}
"""

const FOLIAGE := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform vec3 wind = vec3(0.0);
uniform float sway = 1.0;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sp = length(wind);
	vec2 wd = sp > 0.01 ? wind.xz / sp : vec2(1.0, 0.0);
	float wave = sin(dot(wp.xz, wd) * 0.22 - TIME * (1.1 + sp * 0.45)) * 0.5 + 0.5;
	float flutter = sin(TIME * 2.7 + wp.x * 1.3 + wp.z * 0.9 + VERTEX.y * 4.0);
	float h = clamp(UV.y, 0.0, 1.0);
	float amt = h * sway * ((0.012 + sp * 0.010) * (0.4 + 0.6 * wave) + 0.004 * flutter * (0.3 + sp * 0.10));
	vec3 disp = vec3(wd.x, 0.0, wd.y) * amt;
	// inverse(mat3(MODEL_MATRIX)) * disp without the matrix inverse: exact because every instance matrix here is
	// a yaw rotation with x/z-uniform scale, i.e. its columns are mutually orthogonal.
	mat3 mm3 = mat3(MODEL_MATRIX);
	VERTEX += vec3(dot(mm3[0], disp) / dot(mm3[0], mm3[0]), dot(mm3[1], disp) / dot(mm3[1], mm3[1]), dot(mm3[2], disp) / dot(mm3[2], mm3[2]));
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.1;
	BACKLIGHT = vec3(0.11, 0.12, 0.045);
}
"""

const FLAG := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform vec3 col_a : source_color = vec3(0.90, 0.32, 0.10);
uniform vec3 col_b : source_color = vec3(0.96, 0.94, 0.88);
uniform float wspeed = 3.0;
void vertex() {
	float u = UV.x;
	float amp = u * (0.015 + wspeed * 0.014);
	VERTEX.z += sin(u * 9.0 - TIME * (3.0 + wspeed * 1.1)) * amp;
	VERTEX.y += sin(u * 6.0 - TIME * (2.4 + wspeed * 0.8) + 1.0) * amp * 0.35;
}
void fragment() {
	float stripe = step(0.5, fract(UV.y * 2.0));
	ALBEDO = mix(col_a, col_b, stripe);
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
}
"""

const SOCK := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;
uniform vec3 col_a : source_color = vec3(0.92, 0.38, 0.08);
uniform vec3 col_b : source_color = vec3(0.97, 0.95, 0.90);
uniform float wspeed = 3.0;
void vertex() {
	float k = 1.0 - UV.y;
	VERTEX.x += sin(UV.y * 12.0 - TIME * (4.0 + wspeed)) * 0.012 * k * (0.3 + wspeed * 0.12);
}
void fragment() {
	float stripe = step(0.5, fract(UV.y * 5.0));
	ALBEDO = mix(col_a, col_b, stripe);
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
}
"""

## Paper targets. mode 0 = ten-ring standard, 1 = competition (black bull), 2 = painted texture (silhouette).
const PAPER := """
shader_type spatial;
render_mode specular_disabled, cull_disabled;
uniform int mode = 0;
uniform vec2 sheet = vec2(0.6, 0.6);
uniform float radius = 0.25;
uniform sampler2D art : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 paper_col : source_color = vec3(0.93, 0.91, 0.84);
uniform vec3 red_col : source_color = vec3(0.66, 0.09, 0.07);
uniform vec3 ink_col : source_color = vec3(0.07, 0.07, 0.07);
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
void fragment() {
	vec2 p = (UV - 0.5) * sheet;
	p.y = -p.y;
	vec3 col = paper_col * (0.965 + 0.04 * hash21(floor(UV * 700.0)));
	if (mode == 2) {
		vec4 a = texture(art, UV);
		col = mix(col, a.rgb, a.a);
	} else {
		float d = length(p) / radius;
		float rf = d * 10.0;
		float aa = max(fwidth(rf), 0.0001);
		float inside = 1.0 - smoothstep(10.0 - aa, 10.0 + aa, rf);
		float ring = floor(rf);
		vec3 fillc = paper_col;
		if (mode == 0) {
			fillc = mod(ring, 2.0) < 0.5 ? red_col : paper_col;
		} else {
			fillc = ring < 4.0 ? ink_col : paper_col;
		}
		float blur = smoothstep(0.2, 0.7, aa);   // 1 when a ring is about a pixel wide or less
		vec3 far_col = d < 0.35 ? red_col : mix(red_col, paper_col, 0.7);
		fillc = mix(fillc, far_col, blur);
		col = mix(col, fillc, inside);
		float w = max(0.035, aa * 0.7);
		float lp = abs(rf - floor(rf + 0.5));
		float line = 1.0 - smoothstep(w, w + aa, lp);
		float lim = 1.0 - smoothstep(10.0 + w, 10.0 + w + aa, rf);
		vec3 line_col = ink_col;
		if (mode == 1 && rf < 4.0) {
			line_col = paper_col * 0.95;
		}
		col = mix(col, line_col, line * lim * (1.0 - blur));
		if (mode == 1) {
			float xl = 1.0 - smoothstep(w, w + aa, abs(rf - 0.5));
			col = mix(col, paper_col * 0.95, xl * (1.0 - smoothstep(0.6, 0.6 + aa, rf)));
		}
	}
	vec2 e = abs(UV - 0.5) * 2.0;
	float edge = smoothstep(0.985, 1.0, max(e.x, e.y));
	col *= 1.0 - 0.18 * edge;
	ALBEDO = col;
	ROUGHNESS = 0.93;
	SPECULAR = 0.0;
}
"""

const SKY := """
shader_type sky;
uniform vec3 top_col : source_color = vec3(0.16, 0.38, 0.78);
uniform vec3 hor_col : source_color = vec3(0.66, 0.78, 0.90);
uniform vec3 ground_col : source_color = vec3(0.42, 0.45, 0.40);
uniform float cloud_cover = 0.60;
uniform vec2 cloud_offset = vec2(0.0);
""" + NOISE_LIB + """
void sky() {
	vec3 dir = EYEDIR;
	float h = dir.y;
	vec3 col = mix(hor_col, top_col, pow(clamp(h, 0.0, 1.0), 0.5));
	if (h < 0.0) {
		col = mix(hor_col, ground_col, clamp(-h * 5.0, 0.0, 1.0));
	}
	float haze = exp(-max(h, 0.0) * 9.0);
	col = mix(col, hor_col * 1.04, haze * 0.35);
	if (LIGHT0_ENABLED) {
		float sd = max(dot(dir, LIGHT0_DIRECTION), 0.0);
		col += LIGHT0_COLOR * (pow(sd, 900.0) * 6.0 + pow(sd, 14.0) * 0.18 + pow(sd, 3.0) * 0.05);
	}
	if (h > 0.0) {
		vec2 uv = dir.xz / (h + 0.18) * 0.9 + cloud_offset;
		float n = fbm(uv * 1.2);
		float cov = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.20, n);
		float body = fbm(uv * 3.1 + vec2(4.0, 1.0));
		// density sampled a step towards the sun: thinner there means the cloud edge faces the light
		vec2 sdir = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION.xz + vec2(0.001)) : vec2(0.0, -1.0);
		float n_s = fbm((uv + sdir * 0.07) * 1.2);
		float lit = clamp(0.55 + (n - n_s) * 6.0 + body * 0.5 - 0.25, 0.0, 1.0);
		float thick = clamp((n - (1.0 - cloud_cover)) * 3.0, 0.0, 1.0);
		vec3 cc = mix(vec3(0.52, 0.56, 0.65), vec3(1.0, 0.98, 0.94), lit * (1.0 - 0.35 * thick) + 0.1);
		if (LIGHT0_ENABLED) {
			cc *= 0.92 + 0.25 * max(dot(dir, LIGHT0_DIRECTION), 0.0);
		}
		col = mix(col, cc, cov * smoothstep(0.0, 0.10, h) * 0.95);
	}
	COLOR = col;
}
"""


## One compiled Shader per distinct source; every call still returns its own ShaderMaterial, so per-material
## uniforms (colours, wind, wspeed ...) stay independent.
static var _shader_cache := {}


static func make(code: String) -> ShaderMaterial:
	var sh: Shader = _shader_cache.get(code)
	if sh == null:
		sh = Shader.new()
		sh.code = code
		_shader_cache[code] = sh
	var m := ShaderMaterial.new()
	m.shader = sh
	return m
