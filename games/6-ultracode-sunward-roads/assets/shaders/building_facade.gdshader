shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Kit building surfaces (buildings_kit BK_Plaster_*, BK_Stone_*, BK_Brick, BK_Roof_*, BK_Wood_* ...), set up by
// prop_library.gd _adapt_surfaces: the flat kit colours get an object-space triplanar PBR set (plaster, brick,
// stone wall, roof tile, planks ...) tinted to the kit colour, so walls read as built material up close and keep
// their palette from afar. Object space keeps courses level and sharp on rotated copies. Weathering: grime at
// the foot of the walls, faint streaks running down from the top, crevices (texture height) darker.
// The per-building seed (pattern offset, streaks) is a hash of the placement origin.

#include "res://assets/shaders/triplanar.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.9;
uniform float metallic = 0.0;
uniform bool use_vertex_color = false;
uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.5, 0.5, 0.5, 0.5);
uniform float detail_far = 140.0;
uniform float grime = 1.0;                  // 0 for roofs and metal (no rising damp)
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_lpos;
varying vec3 v_lnrm;
varying vec3 v_wpos;
varying vec3 v_tint;
varying float v_seed;
varying vec3 v_mx;
varying vec3 v_my;
varying vec3 v_mz;

void vertex() {
	v_lpos = VERTEX;
	v_lnrm = NORMAL;
	// object -> world basis for the detail normal (MultiMesh instance included)
	v_mx = (MODEL_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz;
	v_my = (MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	v_mz = (MODEL_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz;
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// buildings carry no instance custom data: the seed comes from the placement
	v_tint = vec3(1.0);
	v_seed = fract(sin(dot(floor(MODEL_MATRIX[3].xyz), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void fragment() {
	vec3 n = normalize(v_lnrm);
	float dist = length(v_wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(detail_far * 0.5, detail_far, dist);
	vec3 p = v_lpos + vec3(fract(v_seed * 7.1) * 3.0, 0.0, fract(v_seed * 3.7) * 3.0);
	TriSample t = triplanar(tex_s_a, tex_s_n, set_s, p, n, dFdx(p), dFdy(p), detail);
	vec3 base = albedo.rgb * (use_vertex_color ? COLOR.rgb : vec3(1.0));
	// keep the kit colour on average, take the pattern (courses, grain) from the set: mostly its brightness,
	// only a little of its hue, so a moss-green stone or a warm plaster sample cannot repaint the palette
	vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	vec3 ratio = t.albedo / max(set_s.rgb, vec3(0.001));
	vec3 pattern = mix(vec3(dot(t.albedo, lw) / max(dot(set_s.rgb, lw), 0.001)), ratio, 0.2);
	vec3 col = base * mix(vec3(1.0), pattern, mix(0.55, 0.9, detail)) * v_tint;
	col *= mix(0.84, 1.06, smoothstep(0.2, 0.8, t.height));
	// rising damp / splash grime at the foot, soft streaks from the eaves on the walls
	float wall = 1.0 - smoothstep(0.55, 0.8, abs(n.y));
	float foot = (1.0 - smoothstep(0.0, 0.9, v_lpos.y)) * wall * grime;
	float sx = dot(p.xz, normalize(vec2(-n.z, n.x) + vec2(1e-4)));
	float streak = smoothstep(0.55, 0.9, fract(sin(floor(sx * 2.3) * 12.9898 + v_seed * 31.0) * 43758.5)) * wall * grime;
	col *= 1.0 - foot * 0.22 - streak * 0.05;
	float snow = snow_cover * smoothstep(0.45, 0.8, n.y + (t.height - 0.5) * 0.3);
	col = mix(col, vec3(0.86, 0.9, 0.95), snow);
	col *= 1.0 - wetness * 0.25 * wall;
	ALBEDO = col;
	vec3 wn = detail_normal(n, t.dn, 0.85);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(v_mx * wn.x + v_my * wn.y + v_mz * wn.z), 0.0)).xyz);
	float r = clamp(roughness + (t.rough - 0.75) * 0.5, 0.05, 1.0);
	ROUGHNESS = mix(mix(r, 0.6, snow), max(r * 0.55, 0.2), wetness * (1.0 - snow));
	METALLIC = metallic;
	AO = t.ao;
	AO_LIGHT_AFFECT = 0.25;
	SPECULAR = 0.4 + wetness * 0.15;
}
