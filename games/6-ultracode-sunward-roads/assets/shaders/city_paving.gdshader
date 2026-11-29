shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Velmora pavements, kerbs and planted medians (scripts/city/city_road_builder.gd).
// UV.x = metres across from the kerb line (0 at the kerb face), UV.y = metres along.
// Vertex colour: r = kerb stone, g = planted (grass) top, b = soil skirt (blends to the terrain verge).
// The pavement takes world-space pavers; the kerb is cut every 1 m along the road.

uniform sampler2D tex_p_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_p_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_p = vec4(0.3, 0.3, 0.3, 0.5);
uniform sampler2D tex_g_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_g_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_g = vec4(0.1, 0.15, 0.05, 0.5);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wnrm);
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(50.0, 130.0, dist_cam);
	vec2 uv = wpos.xz * set_p.w;
	vec4 a = texture(tex_p_a, uv);
	vec4 m = texture(tex_p_n, uv);
	vec3 col = a.rgb * vec3(1.06, 1.05, 1.02);
	float rough = mix(0.86, m.b, detail);
	float ao = mix(1.0, m.a, detail);
	vec2 nxy = (m.rg * 2.0 - 1.0) * detail;
	// Kerb stone: lighter granite, smoother, cut every metre along.
	float kerb = clamp(COLOR.r, 0.0, 1.0);
	float cut = smoothstep(0.46, 0.5, abs(fract(UV.y) - 0.5));
	vec3 kerb_col = vec3(0.47, 0.465, 0.45) * (0.9 + a.a * 0.2) * (1.0 - cut * 0.45);
	col = mix(col, kerb_col, kerb);
	nxy *= 1.0 - kerb * 0.8;
	rough = mix(rough, 0.7, kerb);
	// A little grit against the kerb on the pavement side.
	float grit = (1.0 - smoothstep(0.25, 0.6, UV.x)) * step(0.2, UV.x) * (1.0 - kerb) * smoothstep(0.35, 0.7, a.a);
	col = mix(col, vec3(0.1, 0.085, 0.065), grit * 0.35);
	// Planted tops: grass.
	float g = clamp(COLOR.g, 0.0, 1.0);
	if (g > 0.001) {
		vec2 guv = wpos.xz * set_g.w;
		vec4 ga = texture(tex_g_a, guv);
		vec4 gn = texture(tex_g_n, guv);
		col = mix(col, ga.rgb * 0.95, g);
		nxy = mix(nxy, (gn.rg * 2.0 - 1.0) * detail, g);
		rough = mix(rough, 0.92, g);
	}
	// Soil skirt behind the pavement (meets the terrain).
	float soil = clamp(COLOR.b, 0.0, 1.0);
	col = mix(col, vec3(0.075, 0.06, 0.042), soil);
	rough = mix(rough, 0.95, soil);
	// Wet: darker and glossy (less on grass and soil).
	float wk = wetness * (1.0 - max(g, soil) * 0.6);
	col *= 1.0 - wk * 0.35;
	rough = mix(rough, 0.18, wk * 0.85);
	nxy *= 1.0 - wk * 0.5;
	vec3 dn = vec3(nxy.x, 0.0, nxy.y);
	vec3 wn = normalize(n + (dn - n * dot(dn, n)));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3 + wk * 0.3;
	AO = ao;
	AO_LIGHT_AFFECT = 0.2;
}
