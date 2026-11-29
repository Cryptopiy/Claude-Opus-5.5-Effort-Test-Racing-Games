shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx, world_vertex_coords;

// Solid vegetation (tree and bush shells, trunks, hedges, reeds, flowers, far stand-ins). Opaque, no discard,
// so the depth prepass and the shadow passes never run a fragment shader for it.
// COLOR.rgb = albedo, COLOR.a = foliage mask (1 leaves, 0 bark) unless leaf_override >= 0 (kit meshes).
// INSTANCE_CUSTOM (MultiMesh): rgb = foliage tint (all zero = none), a = per-instance seed.
// Height-driven wind sway + leaf flutter, per-instance colour variation, snow and wetness response.
// Distance LOD (set by dressing on the tree / hedge meshes): an instance is drawn while its distance from the
// main camera lies in [lod_range.xy, lod_range.zw); each bound is a band and every instance picks its own
// threshold inside it from its seed, so neighbouring detail levels hand over one tree at a time and exactly
// one level draws a tree (hidden levels collapse to a point in the vertex shader, in shadow passes too).
// crown: leaf shells shade as one soft volume - the normal leans towards the direction away from the crown
// centre (xyz, local) by crown.w; crown_ky squashes that direction vertically for tall crowns.
// core_fade: where leaf cards cover the shell (closer than .x) it is darkened to the shade inside a crown.

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool use_texture = false;
uniform float leaf_override = -1.0;
uniform float wind_strength = 1.0;
uniform vec2 wind_dir = vec2(0.82, 0.57);
uniform float sway_height = 9.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform vec4 lod_range = vec4(-1.0, -1.0, 1.0e9, 1.0e9);
uniform vec4 crown = vec4(0.0);
uniform float crown_ky = 1.0;
uniform vec2 core_fade = vec2(0.0);
uniform float core_shade = 0.5;
uniform sampler2D detail_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform vec4 detail_set = vec4(0.0);          // xyz = mean albedo of detail_tex, w = repeats per UV unit (0 = off)

varying vec3 v_tint;
varying float v_leaf;
varying float v_var;
varying float v_up;
varying float v_core;
varying float v_dist;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float leaf = leaf_override >= 0.0 ? leaf_override : COLOR.a;
	float seed = INSTANCE_CUSTOM.a;
	float h = max(VERTEX.y - base.y, 0.0);
	float ph = seed * 6.2831 + dot(base.xz, vec2(0.021, 0.017));
	// Gusts travel across the land along the wind: a slow swell plus a faster front.
	float along = dot(base.xz, wind_dir);
	float gust = 0.6 + 0.25 * sin(TIME * 0.31 - along * 0.012) + 0.15 * sin(TIME * 0.83 - along * 0.041 + 1.7);
	float bend = pow(h / sway_height, 1.5) * wind_strength * gust;
	vec2 sway = wind_dir * (0.09 + 0.08 * sin(TIME * 1.15 + ph)) * bend;
	sway += vec2(-wind_dir.y, wind_dir.x) * 0.035 * sin(TIME * 0.83 + ph * 1.7) * bend;
	v_up = NORMAL.y;
	if (crown.w > 0.0 && leaf > 0.5) {
		vec3 d = VERTEX - (MODEL_MATRIX * vec4(crown.xyz, 1.0)).xyz;
		d.y *= crown_ky;
		NORMAL = normalize(mix(NORMAL, normalize(d + vec3(0.0, 0.15 * length(d), 0.0)), crown.w));
	}
	VERTEX.xz += sway;
	float fl = leaf * wind_strength * clamp(h * 0.5, 0.0, 1.0) * 0.04;
	VERTEX += vec3(sin(TIME * 3.9 + VERTEX.y * 1.7 + ph), 0.5 * sin(TIME * 3.1 + VERTEX.x * 1.9), sin(TIME * 4.3 + VERTEX.z * 1.6 + ph)) * fl;
	v_tint = dot(INSTANCE_CUSTOM.rgb, vec3(1.0)) > 0.001 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	v_leaf = leaf;
	v_var = fract(seed * 13.17) - 0.5;
	// main camera even in shadow passes, so shadows switch with the model
	float dist = distance(base, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	float pick = fract(seed * 7.31 + 0.37);
	if (dist < mix(lod_range.x, lod_range.y, pick) || dist >= mix(lod_range.z, lod_range.w, pick)) {
		VERTEX = base;
	}
	v_core = core_fade.y > 0.0 ? leaf * (1.0 - smoothstep(core_fade.x, core_fade.y, dist)) : 0.0;
	v_dist = dist;
}

void fragment() {
	vec3 col = COLOR.rgb * albedo.rgb;
	if (use_texture) {
		col *= texture(albedo_tex, UV).rgb;
	}
	float rough = 0.88;
	if (detail_set.w > 0.0) {
		float k = 1.0 - smoothstep(60.0, 140.0, v_dist);
		vec3 d = texture(detail_tex, UV * detail_set.w).rgb / detail_set.rgb;
		col *= mix(vec3(1.0), d, k);
	}
	col *= mix(vec3(1.0), v_tint, v_leaf);
	col *= 1.0 + v_var * 0.14 * v_leaf;
	col *= 1.0 - v_core * (1.0 - core_shade);
	float snow = snow_cover * smoothstep(0.35, 0.8, v_up) * (0.4 + 0.6 * v_leaf);
	col = mix(col, vec3(0.86, 0.9, 0.95), snow);
	col *= 1.0 - wetness * 0.22;
	ALBEDO = col;
	ROUGHNESS = mix(rough, 0.55, wetness);
	SPECULAR = 0.22 + wetness * 0.2;
	BACKLIGHT = col * 0.3 * v_leaf * (1.0 - v_core);
}
