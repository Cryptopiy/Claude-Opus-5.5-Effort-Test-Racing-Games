shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Pavement strip: UV.x across (0..1), UV.y metres along. Concrete pavers from the PBR library in world
// space, a kerb stone along both edges and a little dirt gathered against it.

uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.345, 0.327, 0.292, 0.5);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec2 uv = wpos.xz * set_s.w;
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float detail = 1.0 - smoothstep(50.0, 120.0, dist_cam);
	vec4 a = texture(tex_s_a, uv);
	vec4 m = texture(tex_s_n, uv);
	vec3 col = a.rgb * vec3(1.1, 1.1, 1.08);
	float rough = mix(0.88, m.b, detail);
	float ao = mix(1.0, m.a, detail);
	vec2 nxy = (m.rg * 2.0 - 1.0) * detail;
	// Kerb stones: a smoother, lighter band along both edges, cut every 1 m.
	float e = min(UV.x, 1.0 - UV.x);
	float kerb = 1.0 - smoothstep(0.075, 0.09, e);
	float cut = smoothstep(0.47, 0.5, abs(fract(UV.y) - 0.5));
	vec3 kerb_col = vec3(0.44, 0.435, 0.42) * (0.9 + a.a * 0.2) * (1.0 - cut * 0.5);
	col = mix(col, kerb_col, kerb);
	nxy *= 1.0 - kerb * 0.8;
	// Dirt against the kerb.
	float dirt = (1.0 - smoothstep(0.09, 0.2, e)) * (1.0 - kerb) * smoothstep(0.3, 0.7, a.a);
	col = mix(col, vec3(0.09, 0.075, 0.055), dirt * 0.5);
	vec3 dn = vec3(nxy.x, 0.0, nxy.y);
	vec3 wn = normalize(n + (dn - n * dot(dn, n)));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.3;
	AO = ao;
	AO_LIGHT_AFFECT = 0.2;
}
