shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Kit rocks and boulders (nature_kit NK_Rock / NK_Sandstone_*), set up by prop_library.gd _adapt_rock: the kit's
// flat faces get a world-space triplanar PBR set (rock or sandstone) tinted to the kit colour, so the low-poly
// shapes read as stone up close and keep their palette from afar. Crevices (low height) are darkened, the
// faces that look up collect a little lichen / dust, the foot of the rock picks up earth.
// COLOR.rgb multiplies the albedo when use_vertex_color is set (kit corner colours).
// INSTANCE_CUSTOM (MultiMesh): rgb = brightness tint (all zero = none), a = per-instance seed.

#include "res://assets/shaders/triplanar.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform bool use_vertex_color = false;
uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.21, 0.2, 0.17, 0.25);
uniform float detail_far = 160.0;           // normal / roughness / AO detail fades out by this distance
uniform vec3 lichen : source_color = vec3(0.42, 0.45, 0.33);
uniform float lichen_amount = 0.35;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying vec3 v_tint;
varying float v_seed;
varying float v_foot;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_tint = dot(INSTANCE_CUSTOM.rgb, vec3(1.0)) > 0.001 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	v_seed = INSTANCE_CUSTOM.a;
	// height above the prop origin, in metres (the kit puts the origin at the base)
	v_foot = v_wpos.y - MODEL_MATRIX[3].y;
}

void fragment() {
	vec3 n = normalize(v_wnrm);
	float dist = length(v_wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(detail_far * 0.5, detail_far, dist);
	// the seed shifts the projection so neighbouring copies of a prop do not share a pattern
	vec3 p = v_wpos + vec3(v_seed * 17.0, 0.0, v_seed * 11.0);
	TriSample t = triplanar(tex_s_a, tex_s_n, set_s, p, n, dFdx(p), dFdy(p), detail);
	vec3 base = albedo.rgb * (use_vertex_color ? COLOR.rgb : vec3(1.0));
	vec3 col = t.albedo * (base / max(set_s.rgb, vec3(0.001))) * v_tint;
	// crevices hold shade and grime, raised grains catch light
	col *= mix(0.78, 1.08, smoothstep(0.25, 0.75, t.height));
	// lichen / dust on the faces that look up, broken up by the texture's height
	float up = smoothstep(0.45, 0.9, n.y);
	float lk = up * smoothstep(0.42, 0.62, t.height + fract(v_seed * 5.3) * 0.15) * lichen_amount;
	col = mix(col, lichen * (0.8 + 0.4 * t.height), lk);
	// earthy foot where the rock meets the ground
	col *= mix(0.72, 1.0, smoothstep(0.0, 0.45, v_foot));
	float snow = snow_cover * smoothstep(0.55, 0.85, n.y + (t.height - 0.5) * 0.3);
	col = mix(col, vec3(0.86, 0.9, 0.95), snow);
	col *= 1.0 - wetness * 0.3;
	ALBEDO = col;
	NORMAL = normalize((VIEW_MATRIX * vec4(detail_normal(n, t.dn, 0.9), 0.0)).xyz);
	ROUGHNESS = mix(mix(t.rough, 0.6, snow), 0.32, wetness * (1.0 - snow));
	AO = t.ao;
	AO_LIGHT_AFFECT = 0.3;
	SPECULAR = 0.35 + wetness * 0.15;
}
