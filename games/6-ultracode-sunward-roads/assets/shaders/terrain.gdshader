shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Terrain material. Nine PBR ground sets (assets/textures/pbr: albedo + height, normal + roughness + AO)
// blended by region vertex colour (r vale, g highlands, b mesa, a coast), slope, altitude and noise.
//  - Only the layers that are present at a pixel are sampled (explicit gradients inside the branches).
//  - Two scales per layer: a rotated large-scale sample carries the colour to the horizon, the detail sample
//    (albedo, normal, roughness, AO) fades in near the camera and is modulated by the large one, so the
//    tile never repeats visibly. Layers meet by height (the taller texel wins), not by a linear mix.
//  - Rock and sandstone switch to side projections on steep faces (strata stay horizontal on cliffs).
// Region tints come from ground_palette.gdshaderinc (shared with grass.gdshader). Wetness, puddles,
// snow_line / snow_cover and the road verge behave as before.

#include "res://assets/shaders/road_verge.gdshaderinc"
#include "res://assets/shaders/ground_palette.gdshaderinc"
#include "res://assets/shaders/ground_layer.gdshaderinc"

uniform sampler2D noise_large : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D road_dist_tex : filter_linear, repeat_disable;
uniform float map_half = 2048.0;
// City ground mask (data/world/city_mask.png): R city, G paved lots, B park lawn. city_rect = x0, z0, width, depth.
uniform sampler2D city_mask_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec4 city_rect = vec4(0.0, 0.0, 0.0, 0.0);
// Murkholm Fen mask (data/world/rally_mask.png): R zone, G mud, B wet ground, A moss. rally_rect = x0, z0, width, depth.
uniform sampler2D rally_mask_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec4 rally_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow_line = 330.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Detail layer (second fetch + normal map) fades out between these distances; (0, 0) switches it off.
uniform vec2 detail_range = vec2(70.0, 150.0);

// set_<name>: xyz = mean linear albedo of the set, w = repeats per metre (PbrLibrary.bind).
uniform sampler2D tex_grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_grass_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_grass = vec4(0.05, 0.09, 0.02, 0.33);
uniform sampler2D tex_field_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_field_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_field = vec4(0.13, 0.07, 0.03, 0.4);
uniform sampler2D tex_dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_dirt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_dirt = vec4(0.15, 0.09, 0.05, 0.4);
uniform sampler2D tex_gravel_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_gravel_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_gravel = vec4(0.17, 0.16, 0.16, 0.5);
uniform sampler2D tex_sand_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_sand_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_sand = vec4(0.56, 0.44, 0.25, 0.4);
uniform sampler2D tex_rock_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_rock_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_rock = vec4(0.21, 0.2, 0.17, 0.25);
uniform sampler2D tex_sandstone_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_sandstone_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_sandstone = vec4(0.38, 0.24, 0.13, 0.33);
uniform sampler2D tex_snow_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_snow_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_snow = vec4(0.77, 0.81, 0.89, 0.33);
uniform sampler2D tex_pebbles_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_pebbles_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_pebbles = vec4(0.31, 0.26, 0.2, 0.5);

varying vec3 wpos;
varying vec4 region;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	region = COLOR;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wnrm);
	float slope = 1.0 - n.y;
	float h = wpos.y;
	vec2 xz = wpos.xz;
	float nl = texture(noise_large, xz * 0.0011).r;
	float nm = texture(noise_large, xz * 0.0073).r;
	float nd = texture(noise_detail, xz * 0.09).r;
	float nf = texture(noise_detail, xz * 0.47).r;
	float macro_var = texture(noise_large, xz * 0.00042).r;
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float near = detail_range.y > 0.0 ? 1.0 - smoothstep(detail_range.x, detail_range.y, dist_cam) : 0.0;
	vec4 rw = region / max(region.r + region.g + region.b + region.a, 0.001);
	vec4 cm = vec4(0.0);
	if (city_rect.z > 0.0) {
		vec2 cuv = (xz - city_rect.xy) / city_rect.zw;
		if (all(greaterThanEqual(cuv, vec2(0.0))) && all(lessThanEqual(cuv, vec2(1.0)))) {
			cm = texture(city_mask_tex, cuv);
		}
	}
	float city = cm.r;
	vec4 fen = vec4(0.0);
	if (rally_rect.z > 0.0) {
		vec2 fuv = (xz - rally_rect.xy) / rally_rect.zw;
		if (all(greaterThanEqual(fuv, vec2(0.0))) && all(lessThanEqual(fuv, vec2(1.0)))) {
			fen = texture(rally_mask_tex, fuv);
		}
	}

	// ---- Layer weights and tints -------------------------------------------------------------------------
	// Vale: meadows and a patchwork of fields (rotated grid cells with crop rows).
	float ang = 0.35 + floor(nl * 4.0) * 0.4;
	mat2 rot = mat2(vec2(cos(ang), -sin(ang)), vec2(sin(ang), cos(ang)));
	vec2 fp = rot * xz;
	vec2 cell = floor(fp / vec2(150.0, 95.0));
	float crop = hash2(cell);
	vec2 local = fract(fp / vec2(150.0, 95.0));
	float edge = smoothstep(0.0, 0.025, local.x) * smoothstep(1.0, 0.975, local.x) * smoothstep(0.0, 0.04, local.y) * smoothstep(1.0, 0.96, local.y);
	// Crop rows fade out before they fall under two pixels (no moire on far fields).
	float row_k = 1.0 - smoothstep(0.5, 1.6, fwidth(fp.x * 2.2));
	float rows = mix(0.5, 0.5 + 0.5 * sin(fp.x * 2.2), row_k);
	float field_mask = edge * smoothstep(0.62, 0.8, region.r) * (1.0 - smoothstep(0.12, 0.2, slope)) * smoothstep(0.45, 0.6, nl) * (1.0 - smoothstep(55.0, 70.0, h));
	field_mask *= 1.0 - city;
	vec3 field_tint = mix(vec3(0.105, 0.082, 0.05), vec3(0.15, 0.118, 0.068), nd) / set_field.rgb;   // fallow (on the soil texture)
	vec3 crop_tint = vec3(1.0);             // on the grass texture (standing green crop)
	float field_green = 0.0;
	if (crop < 0.25) {
		field_tint = mix(vec3(0.2, 0.125, 0.032), vec3(0.3, 0.2, 0.055), rows * 0.65 + nd * 0.35) / set_field.rgb;      // ripe wheat
	} else if (crop < 0.45) {
		field_tint = mix(vec3(0.075, 0.05, 0.032), vec3(0.115, 0.078, 0.05), rows) / set_field.rgb;                 // ploughed
	} else if (crop < 0.65) {
		crop_tint = mix(vec3(0.04, 0.1, 0.025), vec3(0.07, 0.15, 0.035), rows) / set_grass.rgb;                     // green crop
		field_green = 1.0;
	} else if (crop < 0.75) {
		crop_tint = mix(vec3(0.15, 0.15, 0.05), vec3(0.12, 0.15, 0.045), rows * 0.5 + nd * 0.5) / set_grass.rgb;     // hay meadow
		field_green = 1.0;
	}
	// Bare-soil spots in the meadows (scuffed ground a metre or two across).
	float bare = smoothstep(0.66, 0.8, nd * 0.55 + nf * 0.5) * 0.7;
	bare *= 1.0 - city * 0.85;

	// Highlands: alpine grass, grey rock, snow above the snow line.
	float rock_h = smoothstep(0.22, 0.42, slope + nd * 0.1);
	float snow = smoothstep(snow_line - 25.0, snow_line + 40.0, h + nl * 70.0 + nd * 25.0) * (1.0 - smoothstep(0.22, 0.42, slope + nd * 0.15));
	snow = max(snow, snow_cover * (1.0 - smoothstep(0.35, 0.55, slope)) * smoothstep(80.0, 140.0, h));

	// Mesa: sand flats, dry scrub ground, banded red sandstone on the slopes.
	float red_m = smoothstep(0.16, 0.34, slope + nd * 0.08);
	float strata = 0.5 + 0.5 * sin(h * 1.15 + nd * 3.0 + nl * 6.0);
	float dry_m = smoothstep(0.55, 0.75, nm) * 0.6;

	// Coast: beach sand and pebbles, cliff-top grass, cliff rock, sand under water.
	float beach = 1.0 - smoothstep(2.6, 4.8, h + nd * 1.2);
	float cliff = smoothstep(0.3, 0.5, slope);
	float under = 1.0 - smoothstep(-0.5, 0.5, h);
	float pebble_k = beach * smoothstep(0.42, 0.62, nm * 0.6 + nd * 0.5) * (1.0 - smoothstep(1.2, 2.6, h)) * 0.85;

	float steep = smoothstep(0.5, 0.7, slope);
	float flat_k = 1.0 - steep;

	float g_vale = rw.r * (1.0 - field_mask) * (1.0 - bare) * flat_k;
	float g_crop = rw.r * field_mask * field_green * flat_k;
	float g_alp = rw.g * (1.0 - rock_h) * (1.0 - snow) * flat_k;
	float g_coast = rw.a * (1.0 - beach) * (1.0 - cliff) * flat_k;
	float w_grass = g_vale + g_crop + g_alp + g_coast;
	// City lawns: mown, even and a little greener than the vale meadows (lusher in the parks).
	vec3 lawn = mix(vec3(0.062, 0.1, 0.03), vec3(0.075, 0.118, 0.034), nd) * mix(0.94, 1.05, nf) / set_grass.rgb;
	lawn = mix(lawn, lawn * vec3(0.92, 1.06, 0.9), cm.b);
	vec3 meadow = mix(tint_meadow(nl, nd) * (0.85 + nf * 0.3), lawn, city);
	vec3 t_grass = (meadow * g_vale + crop_tint * g_crop + tint_alpine(nm, nd) * g_alp
			+ tint_coastal(nm) * g_coast) / max(w_grass, 0.0001);
	if (fen.r > 0.0) {
		// Fen: dark olive moss on the hummocks, tawny sedge on the wet flats.
		vec3 moss = mix(vec3(0.035, 0.06, 0.018), vec3(0.06, 0.085, 0.025), nf) / set_grass.rgb;
		vec3 sedge = mix(vec3(0.11, 0.095, 0.045), vec3(0.075, 0.08, 0.035), nd) / set_grass.rgb;
		t_grass = mix(t_grass, mix(sedge, moss, smoothstep(0.15, 0.7, fen.a)), fen.r * 0.85);
	}

	float w_field = rw.r * field_mask * (1.0 - field_green) * flat_k;
	float w_bare = rw.r * (1.0 - field_mask) * bare * flat_k;
	float w_snow = rw.g * snow * mix(1.0, flat_k, 0.5);

	float s_mesa = rw.b * (1.0 - red_m) * flat_k;
	float s_beach = rw.a * beach * (1.0 - cliff) * (1.0 - pebble_k) * flat_k;
	float w_sand = s_mesa + s_beach;
	vec3 t_sand = (mix(tint_mesa_sand(nm, nd) * (0.9 + nf * 0.15), vec3(0.6, 0.55, 0.36), dry_m) * s_mesa
			+ mix(vec3(1.0, 0.97, 0.86), vec3(0.66, 0.64, 0.54), under) * mix(0.96, 1.06, nd) * s_beach) / max(w_sand, 0.0001);
	float w_pebbles = rw.a * beach * (1.0 - cliff) * pebble_k * flat_k;

	float r_hl = rw.g * rock_h * (1.0 - snow) * flat_k;
	float r_coast = rw.a * cliff * flat_k;
	float r_steep = (1.0 - rw.b) * steep * (1.0 - rw.g * snow * 0.5);
	float w_rock = r_hl + r_coast + r_steep;
	vec3 t_rock = (mix(vec3(0.85, 0.85, 0.9), vec3(1.1, 1.08, 1.05), nm) * (r_hl + r_steep) + vec3(1.0, 0.96, 0.88) * r_coast) / max(w_rock, 0.0001);
	float w_sst = rw.b * (red_m * flat_k + steep);
	vec3 t_sst = mix(vec3(0.82, 0.56, 0.46), vec3(1.12, 0.8, 0.64), strata);

	// Road verge: packed earth and gravel within a few metres of the paving, pinned to the shared verge colour.
	vec2 ruv = (xz + vec2(map_half)) / (2.0 * map_half);
	float rd = texture(road_dist_tex, ruv).r * 255.0;
	float verge = 1.0 - smoothstep(1.6, 3.0 + nd * 2.5, rd);
	verge *= 1.0 - city * 0.6;
	float verge_k = verge * 0.92 * (1.0 - snow * 0.5);
	// Paved lots, yards and squares inside the city (grey concrete on the gravel texture), patchy at block scale.
	float lot = smoothstep(0.36, 0.52, cm.g + (nm - 0.5) * 0.5 + (nd - 0.5) * 0.08) * flat_k;
	verge_k *= 1.0 - lot;
	float keep = (1.0 - verge_k) * (1.0 - lot);
	float mud = fen.g * (1.0 - steep);
	keep *= 1.0 - mud;
	float gmix = clamp(0.3 + nf * 0.45, 0.0, 1.0);
	float w_dirt = w_bare * keep + verge_k * (1.0 - gmix);
	vec3 t_dirt = (vec3(0.8, 0.78, 0.72) * w_bare * keep + (VERGE_SOIL / set_dirt.rgb) * verge_k * (1.0 - gmix)) / max(w_dirt, 0.0001);
	float w_gravel = verge_k * gmix + lot;
	vec3 lot_tint = mix(vec3(0.15, 0.148, 0.14), vec3(0.205, 0.2, 0.19), nd) * mix(0.85, 1.1, nm) / set_gravel.rgb;
	vec3 t_gravel = (VERGE_SOIL * VERGE_GRAVEL_GAIN / set_gravel.rgb * verge_k * gmix + lot_tint * lot) / max(w_gravel, 0.0001);

	// ---- Sampling ----------------------------------------------------------------------------------------
	vec2 gx = dFdx(xz);
	vec2 gy = dFdy(xz);
	vec3 ax = vec3(1.0, 0.0, 0.0);
	vec3 az = vec3(0.0, 0.0, 1.0);
	vec3 a_col = vec3(0.0);
	vec3 a_dn = vec3(0.0);
	vec3 a_ra = vec3(0.0);
	layer(tex_grass_a, tex_grass_n, set_grass, 0.82, w_grass * keep, t_grass, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_field_a, tex_field_n, set_field, 0.9, w_field * keep, field_tint, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_dirt_a, tex_dirt_n, set_dirt, 0.92, w_dirt, t_dirt, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_gravel_a, tex_gravel_n, set_gravel, 0.85, w_gravel, t_gravel, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_sand_a, tex_sand_n, set_sand, 0.9, w_sand * keep, t_sand, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_snow_a, tex_snow_n, set_snow, 0.6, w_snow * keep, vec3(0.94 + nf * 0.06), xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	layer(tex_pebbles_a, tex_pebbles_n, set_pebbles, 0.7, w_pebbles * keep, mix(vec3(1.0), vec3(0.7, 0.7, 0.66), under), xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
	if (mud > 0.004) {
		// Fen mud: dark wet peat on the soil texture.
		vec3 mud_tint = mix(vec3(0.05, 0.036, 0.022), vec3(0.085, 0.062, 0.04), nf * 0.6 + nd * 0.4) / set_dirt.rgb;
		layer(tex_dirt_a, tex_dirt_n, set_dirt, 0.55, mud, mud_tint, xz * 1.3, gx * 1.3, gy * 1.3, ax, az, near, true, a_col, a_dn, a_ra);
	}
	// Rock and sandstone: top projection on gentle ground, the two side projections on steep faces.
	float w_cliffs = (w_rock + w_sst) * keep;
	if (w_cliffs > 0.004) {
		float side = smoothstep(0.3, 0.55, slope);
		float kx = smoothstep(-0.2, 0.2, abs(n.x) - abs(n.z));
		float p_top = 1.0 - side;
		float p_x = side * kx;
		float p_z = side * (1.0 - kx);
		vec2 ux = vec2(wpos.z, -wpos.y);
		vec2 uz = vec2(wpos.x, -wpos.y);
		vec2 gxx = dFdx(ux);
		vec2 gyx = dFdy(ux);
		vec2 gxz = dFdx(uz);
		vec2 gyz = dFdy(uz);
		vec3 ay = vec3(0.0, -1.0, 0.0);
		float wr = w_rock * keep;
		float ws = w_sst * keep;
		layer(tex_rock_a, tex_rock_n, set_rock, 0.88, wr * p_top, t_rock, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		layer(tex_rock_a, tex_rock_n, set_rock, 0.88, wr * p_x, t_rock, ux, gxx, gyx, az, ay, near, false, a_col, a_dn, a_ra);
		layer(tex_rock_a, tex_rock_n, set_rock, 0.88, wr * p_z, t_rock, uz, gxz, gyz, ax, ay, near, false, a_col, a_dn, a_ra);
		layer(tex_sandstone_a, tex_sandstone_n, set_sandstone, 0.9, ws * p_top, t_sst, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		layer(tex_sandstone_a, tex_sandstone_n, set_sandstone, 0.9, ws * p_x, t_sst, ux, gxx, gyx, az, ay, near, false, a_col, a_dn, a_ra);
		layer(tex_sandstone_a, tex_sandstone_n, set_sandstone, 0.9, ws * p_z, t_sst, uz, gxz, gyz, ax, ay, near, false, a_col, a_dn, a_ra);
	}
	float inv_w = 1.0 / max(a_ra.z, 1e-12);
	vec3 col = a_col * inv_w;
	vec3 dn = a_dn * inv_w;
	float rough = a_ra.x * inv_w;
	float ao = a_ra.y * inv_w;
	if (a_ra.z <= 1e-12) {
		col = set_grass.rgb;
		rough = 0.85;
		ao = 1.0;
	}

	// Large-scale colour variation breaks the "same everywhere" feel on far hillsides.
	float snow_w = w_snow * keep;
	vec3 var_col = macro_tone(col, macro_var);
	col = mix(var_col, col, clamp(snow_w * 2.0, 0.0, 1.0) * 0.6);

	// Wetness: porous ground darkens and turns glossy, puddles fill the flat low spots.
	float puddle = smoothstep(0.62, 0.75, nd) * (1.0 - smoothstep(0.05, 0.12, slope)) * wetness;
	col *= 1.0 - wetness * (0.3 + 0.2 * puddle);
	rough = mix(rough, 0.22, wetness * 0.4 + puddle * 0.6);
	dn *= 1.0 - puddle * 0.85;

	// Fen: wet ground darkens and glistens, the mud shines; rain fills the ruts and hollows sooner.
	if (fen.r > 0.0) {
		float wet_g = clamp(fen.b + mud * 0.6, 0.0, 1.0);
		float fen_pud = smoothstep(0.55, 0.7, nd) * mud * (0.35 + 0.65 * wetness);
		col *= 1.0 - wet_g * 0.22 - fen_pud * 0.2;
		rough = mix(rough, 0.18, clamp(mud * 0.45 + wet_g * 0.15 + fen_pud * 0.7, 0.0, 1.0));
		dn *= 1.0 - fen_pud * 0.8;
	}
	// World-space detail normal: tangential part of the accumulated offsets.
	vec3 wn = normalize(n + (dn - n * dot(dn, n)) * 1.15);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.32 + wetness * 0.25;
	AO = ao;
	AO_LIGHT_AFFECT = 0.2;
}
