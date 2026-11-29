shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Tunnel lining: UV.x = 0..1 around the arch profile, UV.y = metres along the tunnel.
// Cast concrete rings (6 m panels with grooves, water stains from the crown), a band of glazed tiles on the
// lower walls, grime near the road and emissive lamp strips every 18 m along the crown.

#include "res://assets/shaders/triplanar.gdshaderinc"

uniform vec3 lamp_color : source_color = vec3(1.0, 0.82, 0.55);
uniform float lamp_energy = 6.0;
uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.34, 0.33, 0.3, 0.5);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float x = UV.x;
	float along = UV.y;
	float side = min(x, 1.0 - x);                 // 0 at the road, 0.5 at the crown
	vec3 n = normalize(wnrm) * (FRONT_FACING ? 1.0 : -1.0);
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(50.0, 120.0, dist_cam);
	TriSample t = triplanar(tex_s_a, tex_s_n, set_s, wpos, n, dFdx(wpos), dFdy(wpos), detail);
	vec3 base = vec3(0.36, 0.345, 0.32) * (t.albedo / set_s.rgb);
	float rough = t.rough;
	float ao = t.ao;
	// Ring joints every 6 m: a dark groove.
	float groove = 1.0 - smoothstep(0.02, 0.05, abs(fract(along / 6.0) - 0.5) * 6.0);
	base *= 1.0 - groove * 0.55;
	ao *= 1.0 - groove * 0.4;
	// Water stains running down from the crown.
	float streak = textureLod(tex_s_a, vec2(along * 0.23, side * 0.6), 1.0).a;
	base *= 1.0 - smoothstep(0.52, 0.8, streak) * smoothstep(0.1, 0.35, side) * 0.3;
	// Glazed tiles on the lower walls (0.3 m tiles, dark joints).
	float band = step(0.05, side) * (1.0 - step(0.22, side));
	vec2 tuv = vec2(along / 0.3, side * 68.0);
	vec2 tf = abs(fract(tuv) - 0.5);
	float joint = smoothstep(0.455, 0.49, max(tf.x, tf.y)) * (1.0 - smoothstep(25.0, 70.0, dist_cam));
	float tone = fract(sin(dot(floor(tuv), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 tile = vec3(0.62, 0.62, 0.58) * (0.9 + tone * 0.14);
	tile = mix(tile, vec3(0.3, 0.29, 0.27), joint);
	float tile_k = band;
	base = mix(base, tile, tile_k);
	rough = mix(rough, mix(0.22, 0.8, joint), tile_k);
	vec3 dn = t.dn * (1.0 - tile_k);
	ao = mix(ao, 1.0 - joint * 0.3, tile_k);
	// Exhaust grime near the road.
	float grime = 1.0 - smoothstep(0.0, 0.16, side);
	base = mix(base, vec3(0.06, 0.058, 0.054), grime * 0.75);
	rough = mix(rough, 0.9, grime * 0.8);
	// Lamps: a fitting along the crown, lit strip inside it.
	float crown = 1.0 - smoothstep(0.03, 0.06, abs(x - 0.5));
	float lamp = crown * step(fract(along / 18.0), 0.18);
	vec3 wn = detail_normal(n, dn, 1.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = mix(base, vec3(0.8), lamp);
	ROUGHNESS = rough;
	SPECULAR = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	EMISSION = lamp_color * lamp * lamp_energy;
}
