shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Generated civil structures (bridge piers and parapets, retaining walls, portals, culverts): one PBR set
// projected in world space, tinted by the vertex colour (authored colour / set mean), with rain streaks on
// the walls and grime towards the ground line.

#include "res://assets/shaders/triplanar.gdshaderinc"

uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.34, 0.33, 0.3, 0.5);
uniform vec3 base_color : source_color = vec3(0.62, 0.6, 0.57);
uniform vec2 detail_range = vec2(60.0, 140.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float detail = detail_range.y > 0.0 ? 1.0 - smoothstep(detail_range.x, detail_range.y, dist_cam) : 0.0;
	vec3 gpx = dFdx(wpos);
	vec3 gpy = dFdy(wpos);
	TriSample t = triplanar(tex_s_a, tex_s_n, set_s, wpos, n, gpx, gpy, detail);
	vec3 col = t.albedo / set_s.rgb * base_color * COLOR.rgb;
	// Rain streaks: the set's own height channel stretched down the wall.
	float wall = 1.0 - smoothstep(0.35, 0.7, abs(n.y));
	vec2 su = (abs(n.x) > abs(n.z) ? vec2(wpos.z, wpos.y) : vec2(wpos.x, wpos.y)) * vec2(0.31, 0.012);
	float streak = textureLod(tex_s_a, su, 2.0).a;
	col *= 1.0 - wall * smoothstep(0.5, 0.8, streak) * 0.22;
	// Soot under decks and overhangs.
	col *= 1.0 - smoothstep(0.3, 0.9, -n.y) * 0.3;
	col *= 1.0 - wetness * 0.25;
	vec3 wn = detail_normal(n, t.dn, 1.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = mix(t.rough, 0.45, wetness * 0.6);
	SPECULAR = 0.35;
	AO = t.ao;
	AO_LIGHT_AFFECT = 0.25;
}
