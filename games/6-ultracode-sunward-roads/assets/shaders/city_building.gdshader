shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Velmora's generic buildings (tools/bake_city.gd -> scripts/city/city_mesher.gd): world-space chunk meshes whose
// walls carry their own facade coordinates, so one material per PBR set draws every building of that set.
//   UV      = (metres along the wall, metres above the building's ground)
//   UV2     = (building seed 0..1, wall bay width in metres)
//   COLOR   = (tint rgb, style / 8): 0 blank, 1 homes, 2 office, 3 old town, 4 curtain wall, 5 shed
//   CUSTOM0 = (storey height, ground floor height (0 = no shopfront), top of the window zone, wall index)
// The PBR set (albedo + height, normal + roughness + AO) is mapped planar on that wall space; windows, shopfronts
// and signage are procedural and fade to their average colour where a window gets smaller than a few pixels.
// At night (`night`, pushed through dressing_materials.set_param) a stable share of rooms lights up.

uniform sampler2D tex_s_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_s_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_s = vec4(0.5, 0.5, 0.5, 0.5);
uniform float roughness = 0.9;
uniform float metallic = 0.0;
uniform float grime = 1.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform vec3 glow : source_color = vec3(1.0, 0.78, 0.5);
uniform float glow_energy = 1.1;
uniform float lit_share = 0.42;

varying vec3 v_wpos;
varying vec3 v_tint;
varying float v_style;
varying vec4 v_info;
varying vec2 v_extra;

float h13(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

// 1 inside [a, b] (soft edge of `aa`), 0 outside
float band(float x, float a, float b, float aa) {
	return smoothstep(a - aa, a + aa, x) * (1.0 - smoothstep(b - aa, b + aa, x));
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_tint = COLOR.rgb;
	v_style = floor(COLOR.a * 8.0 + 0.5);
	v_info = CUSTOM0;
	v_extra = UV2;
}

void fragment() {
	vec2 wuv = UV;
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float wall = 1.0 - smoothstep(0.5, 0.8, abs(wn.y));
	float dist = length(v_wpos - CAMERA_POSITION_WORLD);
	// PBR set on the wall plane
	vec2 tuv = vec2(wuv.x, -wuv.y) * set_s.w + v_extra.x * 7.0;
	vec4 a = texture(tex_s_a, tuv);
	vec4 m = texture(tex_s_n, tuv);
	vec3 lw = vec3(0.2126, 0.7152, 0.0722);
	float pat = dot(a.rgb, lw) / max(dot(set_s.rgb, lw), 0.001);
	vec3 ratio = a.rgb / max(set_s.rgb, vec3(0.001));
	float detail = 1.0 - smoothstep(120.0, 260.0, dist);
	vec3 col = v_tint * mix(vec3(1.0), mix(vec3(pat), ratio, 0.2), mix(0.5, 0.85, detail));
	col *= mix(0.86, 1.05, smoothstep(0.2, 0.8, a.a));
	float rough = clamp(roughness + (m.b - 0.75) * 0.5, 0.05, 1.0);
	float metal = metallic;
	vec3 emit = vec3(0.0);
	float spec = 0.4;
	float ao = mix(1.0, m.a, detail);
	vec2 nmap = m.rg;

	float fh = v_info.x;
	float g = v_info.y;
	float top = v_info.z;
	float bay = max(v_extra.y, 0.5);
	float seed = v_extra.x;
	float style = v_style;
	// derivatives outside the branches (undefined in non-uniform control flow)
	float aa_bay = max(fwidth(wuv.x / bay), 1e-4);
	float aa_y = max(fwidth(wuv.y), 1e-4);
	// rising damp at the foot of the walls
	col *= 1.0 - (1.0 - smoothstep(0.0, 1.0, wuv.y)) * wall * grime * 0.2;
	if (style > 0.5 && wall > 0.5 && wuv.y < top && wuv.y > 0.0) {
		float cell_u = floor(wuv.x / bay);
		float bu = fract(wuv.x / bay);
		float aa_u = aa_bay;
		float glass = 0.0;
		float frame = 0.0;
		float lit = 0.0;
		vec3 room = glow;
		float far_fade = smoothstep(0.12, 0.35, aa_u);
		if (g > 0.5 && wuv.y < g) {
			// shopfront: large glazing per bay, a coloured fascia above
			float aa_v = aa_y;
			float gl = band(bu, 0.06, 0.94, aa_u) * band(wuv.y, 0.35, g - 1.05, aa_v);
			float fascia = band(wuv.y, g - 0.95, g - 0.25, aa_v);
			float shop = h13(vec3(floor(wuv.x / (bay * 2.0)), seed * 91.0, v_info.w));
			vec3 sign_col = mix(vec3(0.12, 0.2, 0.32), vec3(0.45, 0.1, 0.08), step(0.35, shop));
			sign_col = mix(sign_col, vec3(0.1, 0.28, 0.16), step(0.7, shop));
			col = mix(col, sign_col, fascia * (1.0 - far_fade * 0.5));
			glass = gl;
			frame = band(bu, 0.02, 0.98, aa_u) * band(wuv.y, 0.3, g - 1.0, aa_v) - gl;
			lit = mix(0.55, 1.0, step(0.25, shop));
			room = mix(vec3(1.0, 0.9, 0.75), glow, shop);
			emit += sign_col * 2.0 * fascia * night * step(0.4, shop);
		} else {
			float fz = (wuv.y - g) / fh;
			float storey = floor(fz);
			float fv = fract(fz);
			float aa_v = aa_y / max(fh, 0.5);
			// windows only on full storeys below the top of the window zone
			float full = step(g + (storey + 1.0) * fh, top + 0.05);
			vec4 r = vec4(0.28, 0.72, 0.3, 0.82);           // homes: x0 x1 y0 y1 in the cell
			if (style > 1.5 && style < 2.5) r = vec4(0.1, 0.9, 0.24, 0.86);
			if (style > 2.5 && style < 3.5) r = vec4(0.32, 0.68, 0.2, 0.86);
			if (style > 3.5 && style < 4.5) r = vec4(0.025, 0.975, 0.16, 0.985);
			if (style > 4.5) r = vec4(0.08, 0.92, 0.72, 0.86);
			float gl = band(bu, r.x, r.y, aa_u) * band(fv, r.z, r.w, aa_v) * full;
			float fr = band(bu, r.x - 0.05, r.y + 0.05, aa_u) * band(fv, r.z - 0.05, r.w + 0.03, aa_v) * full - gl;
			// glazing bars: a cross on homes / old town, mullions on offices
			float bars = 0.0;
			if (style < 1.5 || (style > 2.5 && style < 3.5)) {
				bars = band(bu, (r.x + r.y) * 0.5 - 0.02, (r.x + r.y) * 0.5 + 0.02, aa_u);
				bars = max(bars, band(fv, mix(r.z, r.w, 0.62) - 0.02, mix(r.z, r.w, 0.62) + 0.02, aa_v));
			} else if (style > 1.5 && style < 2.5) {
				bars = band(bu, 0.48, 0.52, aa_u);
			}
			gl *= 1.0 - bars * (1.0 - far_fade);
			fr += bars * gl;
			// old town: shutters beside the windows
			if (style > 2.5 && style < 3.5) {
				float sh = (band(bu, 0.16, 0.3, aa_u) + band(bu, 0.7, 0.84, aa_u)) * band(fv, 0.2, 0.86, aa_v) * full;
				vec3 sc = mix(vec3(0.16, 0.3, 0.2), vec3(0.42, 0.22, 0.14), step(0.5, h13(vec3(seed * 13.0, v_info.w, 3.0))));
				col = mix(col, sc, sh * step(0.35, h13(vec3(seed * 17.0, 1.0, 9.0))) * (1.0 - far_fade));
			}
			// curtain walls and offices: floor slabs read as darker bands
			glass = gl;
			frame = fr;
			float rr = h13(vec3(cell_u * 1.7 + v_info.w * 13.0, storey * 3.1, seed * 151.0));
			lit = step(1.0 - lit_share, rr);
			if (style > 3.5 && style < 4.5) {
				lit = step(1.0 - lit_share * 1.2, h13(vec3(floor(cell_u / 3.0), storey, seed * 77.0)));
			}
			room = mix(glow, vec3(0.85, 0.92, 1.0), step(0.75, h13(vec3(rr * 9.0, storey, seed))));
		}
		// far away a window is its average: mix of glass and wall
		vec3 glass_col = mix(vec3(0.05, 0.07, 0.09), vec3(0.16, 0.2, 0.25), seed);
		if (style > 3.5 && style < 4.5) glass_col = mix(vec3(0.1, 0.16, 0.22), vec3(0.18, 0.24, 0.26), seed);
		vec3 frame_col = (style > 1.5 && style < 2.5) || (style > 3.5 && style < 4.5) ? vec3(0.22, 0.24, 0.26) : vec3(0.86, 0.85, 0.8);
		col = mix(col, frame_col, clamp(frame, 0.0, 1.0));
		col = mix(col, glass_col, glass);
		rough = mix(rough, 0.07, glass);
		spec = mix(spec, 0.6, glass);
		metal = mix(metal, 0.0, glass);
		ao = mix(ao, 1.0, glass);
		nmap = mix(nmap, vec2(0.5), glass);
		emit += room * glow_energy * lit * glass * night * mix(0.6, 1.0, h13(vec3(seed, cell_u, 5.0)));
	}
	float snow = snow_cover * smoothstep(0.55, 0.85, wn.y);
	col = mix(col, vec3(0.86, 0.9, 0.95), snow);
	col *= 1.0 - wetness * 0.22 * wall;
	ALBEDO = col;
	NORMAL_MAP = vec3(nmap, 1.0);
	NORMAL_MAP_DEPTH = 0.8 * detail;
	ROUGHNESS = mix(mix(rough, 0.6, snow), max(rough * 0.55, 0.06), wetness * (1.0 - snow));
	METALLIC = metal;
	SPECULAR = spec + wetness * 0.1;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	EMISSION = emit;
}
