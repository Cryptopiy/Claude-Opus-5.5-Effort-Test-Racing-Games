shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Road surface: UV.x = 0..1 across the paved width (incl. shoulders), <0 / >1 = verge skirt.
// UV.y = metres along the road / 4. Markings are drawn procedurally from per-instance parameters.
// Vertex colour (road_builder.gd): r = dirty-edge strength (0 around junction mouths), g = bridge-deck end
// fade (concrete takes up the asphalt look), b = dead-end apron (the road runs out into dirt).
// Surfaces come from the PBR library (assets/textures/pbr) in world space, so they continue across junctions:
// asphalt / concrete for paved kinds, dirt / gravel / sand for tracks. Wear (cracks, sealed repair patches,
// stains) comes from road_detail_m.png mapped along the road and is gated by noise so no stretch repeats.
// The paving edge goes asphalt -> dust and grit -> the terrain's verge ground (same layers, same tints,
// see terrain.gdshader) over 0.4-1.5 m with a noisy border; the lane and the edge line stay clean.

instance uniform float road_width = 8.0;      // paved lanes width (edge line to edge line)
instance uniform float shoulder = 0.9;
instance uniform int lanes = 1;               // lanes per direction
instance uniform int marking = 1;             // 0 none, 1 rural, 2 highway, 3 street
instance uniform int surface_kind = 0;        // 0 asphalt, 1 dirt, 2 gravel, 3 sand, 4 concrete
instance uniform float covered = 0.0;         // 1 under a tunnel tube: no rain wetness, puddles, snow or sky reflection
instance uniform vec4 city_a = vec4(0.0);     // Velmora streets (marking 4/5): median, parking strip, length, end flags

#include "res://assets/shaders/road_verge.gdshaderinc"
#include "res://assets/shaders/ground_layer.gdshaderinc"

uniform sampler2D noise_detail : filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_large : filter_linear_mipmap, repeat_enable;
// Murkholm Fen mask (data/world/rally_mask.png, see terrain.gdshader): G mud on the rally roads, B wet ground.
uniform sampler2D rally_mask_tex : hint_default_black, filter_linear, repeat_disable;
uniform vec4 rally_rect = vec4(0.0, 0.0, 0.0, 0.0);
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
// Detail layer (second fetch + normal map) fades out between these distances; (0, 0) switches it off.
uniform vec2 detail_range = vec2(70.0, 150.0);
// Retroreflective paint: the player's headlights (xyz = lamp position, w = strength, 0 by day) and their
// forward direction; lit markings send the light back towards the driver and glow ahead of the car.
uniform vec4 retro = vec4(0.0);
uniform vec3 retro_dir = vec3(0.0, 0.0, 1.0);
// Strength of cracks / patches / stains (0 = clean new road).
uniform float wear : hint_range(0.0, 1.0) = 1.0;

uniform sampler2D tex_asphalt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_asphalt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_asphalt = vec4(0.06, 0.06, 0.064, 0.33);
uniform sampler2D tex_concrete_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_concrete_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_concrete = vec4(0.34, 0.33, 0.3, 0.5);
uniform sampler2D tex_dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_dirt_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_dirt = vec4(0.15, 0.09, 0.05, 0.4);
uniform sampler2D tex_gravel_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_gravel_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_gravel = vec4(0.17, 0.16, 0.16, 0.5);
uniform sampler2D tex_sand_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tex_sand_n : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 set_sand = vec4(0.56, 0.44, 0.25, 0.4);
// R = cracks, G = tar-sealed patch outlines, B = stains, A = repair patch id. 8 x 8 m, u across, v along.
uniform sampler2D road_detail : filter_linear_mipmap_anisotropic, repeat_enable;

const vec3 ASPHALT = vec3(0.083, 0.085, 0.088);
const vec3 CONCRETE = vec3(0.24, 0.236, 0.225);
const vec3 TAR = vec3(0.022, 0.022, 0.024);
const vec3 PAINT_WHITE = vec3(0.8, 0.8, 0.77);
const vec3 PAINT_YELLOW = vec3(0.86, 0.62, 0.1);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float line_mask(float x, float center, float half_w) {
	float aa = fwidth(x) * 1.2;
	return 1.0 - smoothstep(half_w - aa, half_w + aa, abs(x - center));
}

void fragment() {
	vec3 n = normalize(wnrm);
	float total = road_width + shoulder * 2.0;
	float x = UV.x * total - total * 0.5;        // metres from the centre line (+ right)
	float along = UV.y * 4.0;                     // metres along the road
	vec2 xz = wpos.xz;
	vec2 gx = dFdx(xz);
	vec2 gy = dFdy(xz);
	float nd = texture(noise_detail, xz * 0.35).r;
	float nf = texture(noise_detail, xz * 1.7).r;
	float nl = texture(noise_large, xz * 0.02).r;
	float dist_cam = length(wpos - CAMERA_POSITION_WORLD);
	float near = detail_range.y > 0.0 ? 1.0 - smoothstep(detail_range.x, detail_range.y, dist_cam) : 0.0;
	vec3 ax = vec3(1.0, 0.0, 0.0);
	vec3 az = vec3(0.0, 0.0, 1.0);
	float hw = road_width * 0.5;
	float ed = abs(x) - hw;                       // metres past the lane edge

	vec3 col;
	vec3 dn;
	float rough;
	float ao;
	float paint = 0.0;
	vec3 retro_col = vec3(0.0);
	float verge_amt;                              // how much of this pixel is verge ground
	float dirt_k;                                 // ... for the wet look (mud, not mirror puddles)
	float puddle_bias = 0.0;
	if (surface_kind == 0 || surface_kind == 4) {
		// ---- Asphalt / concrete deck ---------------------------------------------------------------------
		// Bridge deck ends: the asphalt lay stops at a slightly ragged joint, the concrete deck goes on.
		float asphalt_k = surface_kind == 0 ? 1.0 : smoothstep(0.46, 0.54, COLOR.g + (nd - 0.5) * 0.05);
		vec3 a_col = vec3(0.0);
		vec3 a_dn = vec3(0.0);
		vec3 a_ra = vec3(0.0);
		layer(tex_asphalt_a, tex_asphalt_n, set_asphalt, 0.8, asphalt_k, ASPHALT / set_asphalt.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		layer(tex_concrete_a, tex_concrete_n, set_concrete, 0.85, 1.0 - asphalt_k, CONCRETE / set_concrete.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		float inv_w = 1.0 / max(a_ra.z, 1e-12);
		col = a_col * inv_w;
		dn = a_dn * inv_w;
		rough = a_ra.x * inv_w;
		ao = a_ra.y * inv_w;
		// Lays of different age: slow tone drift along the road.
		col *= 0.88 + nl * 0.26;

		float in_road = step(abs(x), hw);
		float lane_w = road_width / float(lanes * 2);
		float in_lane = fract(abs(x) / lane_w);
		float tracks = (1.0 - smoothstep(0.08, 0.16, abs(in_lane - 0.28))) + (1.0 - smoothstep(0.08, 0.16, abs(in_lane - 0.72)));
		tracks *= in_road * step(0.01, shoulder);
		// Wheel paths: polished, slightly darker and smoother.
		col *= 1.0 - tracks * 0.1;
		rough -= tracks * 0.07;
		dn *= 1.0 - tracks * 0.3;
		puddle_bias = tracks * 0.06;
		// Shoulder: older, lighter asphalt.
		if (abs(x) > hw) {
			col *= 1.15;
		}
		if (surface_kind == 4) {
			// Expansion joints across the deck every 6 m.
			float j = 1.0 - smoothstep(0.012, 0.03, abs(fract(along / 6.0) - 0.5) * 6.0);
			col = mix(col, TAR * 1.5, j * (1.0 - asphalt_k) * 0.85);
			ao *= 1.0 - j * (1.0 - asphalt_k) * 0.5;
		}

		// Wear from the road-space mask. Each kind is gated separately so no 8 m stretch looks like the next.
		float crack_cut = 0.0;
		float wear_k = wear * asphalt_k * (1.0 - smoothstep(180.0, 320.0, dist_cam));
		if (wear_k > 0.01) {
			vec2 mu = vec2(x / 8.0 + 0.5, along / 8.0);
			vec4 wm = texture(road_detail, mu);
			float cell = floor(mu.y);
			float crack_gate = smoothstep(0.5, 0.68, texture(noise_large, xz * 0.0057 + vec2(0.37, 0.11)).r);
			float patch_gate = step(0.78, hash2(vec2(cell, 3.7))) * in_road;
			// at full strength the crack / seam network read as black scribbles from the chase camera (review
			// round 1), so both stay a hint
			float cracks = wm.r * crack_gate * wear_k * 0.7;
			float seams = wm.g * patch_gate * wear_k * 0.6;
			float patch_k = step(0.01, wm.a) * patch_gate * wear_k;
			// Repair patch: a younger, darker and smoother lay.
			col = mix(col, col * mix(0.62, 0.85, wm.a), patch_k);
			rough -= patch_k * 0.05;
			// Stains and oil drips, mostly between the wheel paths.
			float stain = wm.b * wear_k * (0.35 + 0.65 * nd);
			col *= 1.0 - stain * 0.22;
			rough -= stain * 0.1;
			// Open cracks are dark and rough, sealed seams are tar: black and glossy.
			col = mix(col, col * 0.45, cracks);
			ao *= 1.0 - cracks * 0.5;
			col = mix(col, mix(col, TAR, 0.75), seams);
			rough = mix(rough, 0.42, seams * 0.9);
			dn *= 1.0 - seams * 0.8;
			crack_cut = max(cracks, seams);
			// Transverse construction joint on some cell borders.
			float tj = step(0.86, hash2(vec2(cell, 9.1))) * (1.0 - smoothstep(0.02, 0.05, abs(fract(mu.y) - 0.5) * 8.0)) * in_road * wear_k;
			col = mix(col, TAR, tj * 0.85);
			rough = mix(rough, 0.42, tj * 0.85);
		}

		// Markings
		vec3 paint_col = PAINT_WHITE;
		float edge = line_mask(abs(x), hw - 0.12, 0.075);
		float dash = step(fract(along / 12.0), 0.42);
		if (marking == 1) {
			paint = max(paint, edge);
			paint = max(paint, line_mask(x, 0.0, 0.07) * dash);
		} else if (marking == 2) {
			paint = max(paint, edge);
			// Double solid centre line (yellow) + dashed lane dividers.
			float c = max(line_mask(x, -0.16, 0.07), line_mask(x, 0.16, 0.07));
			if (c > 0.0) {
				paint_col = mix(paint_col, PAINT_YELLOW, c);
			}
			paint = max(paint, c);
			for (int i = 1; i < 4; i++) {
				if (i >= lanes) break;
				float o = lane_w * float(i);
				float lmask = max(line_mask(x, o, 0.07), line_mask(x, -o, 0.07)) * step(fract(along / 15.0), 0.33);
				paint = max(paint, lmask);
			}
		} else if (marking == 3) {
			paint = max(paint, line_mask(x, 0.0, 0.06) * step(fract(along / 6.0), 0.5));
		} else if (marking >= 4) {
			// Velmora streets (4) and lanes (5): kerbed, no edge dirt. city_a = (median, parking strip, length, flags).
			int cf = int(city_a.w + 0.5);
			bool oneway = (cf & 1) != 0;
			float len = city_a.z;
			float inner = city_a.x * 0.5;
			float outer = hw - 0.3 - city_a.y;                    // edge of the driving lanes (parking outside)
			float cw = hw - 0.3;                                    // kerb to kerb half width (minus the gutter)
			float zs = (cf & 32) != 0 ? 3.4 : 0.6;                 // stop / give-way bar setback at the start ...
			float ze = (cf & 64) != 0 ? 3.4 : 0.6;                 // ... and at the end
			float mid = step(zs + 0.6, along) * step(along, len - ze - 0.6);
			float dash3 = step(fract(along / 6.0), 0.5);
			if (marking == 4) {
				if (oneway) {
					float lw1 = 2.0 * outer / float(lanes);
					for (int i = 1; i < 4; i++) {
						if (i >= lanes) break;
						paint = max(paint, line_mask(x, -outer + lw1 * float(i), 0.06) * dash3 * mid);
					}
				} else if (inner > 0.01) {
					paint = max(paint, max(line_mask(x, inner + 0.25, 0.06), line_mask(x, -inner - 0.25, 0.06)) * mid);
				} else if (lanes >= 2) {
					paint = max(paint, max(line_mask(x, 0.12, 0.055), line_mask(x, -0.12, 0.055)) * mid);
				} else {
					paint = max(paint, line_mask(x, 0.0, 0.06) * dash3 * mid);
				}
				if (!oneway) {
					float lw = (outer - inner) / float(lanes);
					for (int i = 1; i < 4; i++) {
						if (i >= lanes) break;
						float o = inner + lw * float(i);
						paint = max(paint, max(line_mask(x, o, 0.06), line_mask(x, -o, 0.06)) * step(fract(along / 9.0), 0.34) * mid);
					}
				}
				if (city_a.y > 0.1) {
					// Parking strip: a solid line along the lane edge and a tick between bays every 6 m.
					float pk = step(12.0, along) * step(along, len - 12.0);
					paint = max(paint, line_mask(abs(x), outer, 0.05) * pk);
					float tick = (1.0 - smoothstep(0.05, 0.08, abs(fract(along / 6.0) - 0.5) * 6.0)) * step(outer, abs(x)) * step(abs(x), cw - 0.2);
					paint = max(paint, tick * pk);
				}
			}
			// Stop (solid) / give-way (dashed) bars across the lanes that arrive at an end, and zebra crossings.
			float give = step(0.45, fract(x / 0.9));
			float end_lanes = oneway ? step(abs(x), cw) : step(0.0, x) * step(x, outer);
			float start_lanes = oneway ? 0.0 : step(x, 0.0) * step(-outer, x);
			float bar_e = step(len - ze - 0.5, along) * step(along, len - ze) * end_lanes;
			float bar_s = step(zs, along) * step(along, zs + 0.5) * start_lanes;
			if ((cf & 4) != 0) paint = max(paint, bar_e);
			if ((cf & 16) != 0) paint = max(paint, bar_e * give);
			if ((cf & 2) != 0) paint = max(paint, bar_s);
			if ((cf & 8) != 0) paint = max(paint, bar_s * give);
			float stripes = step(0.5, fract(x / 1.0 + 0.25)) * step(abs(x), cw - 0.3);
			if ((cf & 64) != 0) paint = max(paint, stripes * step(len - 3.1, along) * step(along, len - 0.4));
			if ((cf & 32) != 0) paint = max(paint, stripes * step(0.4, along) * step(along, 3.1));
		}
		if (paint > 0.0) {
			// Worn paint: chipped off the aggregate tops in patches, cut by cracks, never fully gone.
			float chips = texture(noise_detail, xz * 5.3).r;
			float worn = clamp(0.18 + (nl - 0.5) * 0.9 + (nd - 0.5) * 0.5, 0.0, 0.62) * wear;
			paint *= mix(1.0, smoothstep(worn - 0.2, worn + 0.12, chips), 0.8) * (1.0 - crack_cut * 0.8);
			paint_col *= 0.86 + nf * 0.2;
			col = mix(col, paint_col, clamp(paint, 0.0, 1.0));
			retro_col = paint_col * clamp(paint, 0.0, 1.0);
			rough = mix(rough, 0.55, paint);
			dn *= 1.0 - paint * 0.6;
			ao = mix(ao, 1.0, paint);
		}

		// Dirty edge: dust and grit first, the verge ground further out.
		float irr = (nd - 0.5) * 0.55 + (nf - 0.5) * 0.25;       // ragged border
		float wd = mix(0.45, 1.5, smoothstep(0.25, 0.75, nl));   // transition width varies along the road
		float endk = COLOR.b + (nd - 0.5) * 0.5;                  // dead-end apron: runs out into dirt
		float dust_k = smoothstep(0.0, 1.0, (ed + irr) / wd) * COLOR.r;
		float soil_k = smoothstep(0.0, 1.0, (ed + irr * 1.4 - 0.2 - wd * 0.25) / wd) * COLOR.r;
		dust_k = max(dust_k, smoothstep(0.0, 0.6, endk));
		soil_k = max(soil_k, smoothstep(0.3, 0.9, endk));
		// The skirt always ends in the terrain's verge ground, whatever the strength.
		soil_k = max(soil_k, smoothstep(shoulder + 0.3, shoulder + 1.1, ed));
		float keep = 1.0 - paint * 0.75;                          // paint stays readable through the dust
		vec3 dust = mix(VERGE_DUST, VERGE_GRIT, smoothstep(0.55, 0.8, nf) * 0.8) * (0.8 + nd * 0.4);
		float dust_amt = dust_k * 0.85 * keep;
		col = mix(col, dust, dust_amt);
		rough = mix(rough, 0.95, dust_amt * 0.8);
		verge_amt = soil_k * keep;
		dirt_k = max(dust_k * 0.4, verge_amt);
	} else {
		// ---- Unpaved: dirt / gravel / sand with two worn wheel ruts ---------------------------------------
		vec3 a = surface_kind == 1 ? vec3(0.42, 0.33, 0.23) : (surface_kind == 2 ? vec3(0.4, 0.375, 0.34) : vec3(0.82, 0.74, 0.55));
		vec3 b = surface_kind == 1 ? vec3(0.32, 0.24, 0.16) : (surface_kind == 2 ? vec3(0.3, 0.285, 0.26) : vec3(0.72, 0.64, 0.46));
		// a / b are display (sRGB) colours: the layers take linear albedo
		vec3 target = pow(mix(a, b, nf * 0.35 + nd * 0.3 + 0.17), vec3(2.2));
		float rut = 1.0 - smoothstep(0.25, 0.6, abs(abs(x) - 1.0));
		vec3 a_col = vec3(0.0);
		vec3 a_dn = vec3(0.0);
		vec3 a_ra = vec3(0.0);
		if (surface_kind == 1) {
			layer(tex_dirt_a, tex_dirt_n, set_dirt, 0.93, 1.0, target / set_dirt.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		} else if (surface_kind == 2) {
			// Loose stones on the crown and the edges, packed fines in the ruts.
			layer(tex_gravel_a, tex_gravel_n, vec4(set_gravel.rgb, set_gravel.w * 3.0), 0.88, 1.0 - rut * 0.5, target * 0.85 / set_gravel.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
			layer(tex_dirt_a, tex_dirt_n, set_dirt, 0.93, rut * 0.5, target * 0.8 / set_dirt.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		} else {
			layer(tex_sand_a, tex_sand_n, set_sand, 0.9, 1.0, target / set_sand.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		}
		float inv_w = 1.0 / max(a_ra.z, 1e-12);
		col = a_col * inv_w;
		dn = a_dn * inv_w;
		rough = a_ra.x * inv_w;
		ao = a_ra.y * inv_w;
		col *= 1.0 - rut * 0.2;
		dn *= 1.0 - rut * 0.45;
		ao *= 1.0 - rut * 0.12;
		puddle_bias = rut * 0.12;
		// Grass strip in the middle of gravel tracks.
		if (surface_kind == 2) {
			float strip = (1.0 - smoothstep(0.15, 0.4, abs(x))) * smoothstep(0.4, 0.6, nd);
			col = mix(col, VERGE_GRASS * (0.9 + nf * 0.5), strip * 0.7);
		}
		// Fen roads: churned peat mud in the mud baths and soft sections, darkest and glossiest in the ruts.
		if (rally_rect.z > 0.0) {
			vec2 fuv = (xz - rally_rect.xy) / rally_rect.zw;
			if (all(greaterThanEqual(fuv, vec2(0.0))) && all(lessThanEqual(fuv, vec2(1.0)))) {
				vec4 fen = texture(rally_mask_tex, fuv);
				float m = clamp(fen.g * (0.7 + rut * 0.5) + (nd - 0.5) * 0.3 * fen.g, 0.0, 1.0);
				if (m > 0.004) {
					vec3 mud_col = pow(mix(vec3(0.25, 0.19, 0.13), vec3(0.16, 0.115, 0.075), nf * 0.6 + nd * 0.4), vec3(2.2));
					col = mix(col, mud_col * (1.0 - rut * 0.25), m);
					rough = mix(rough, mix(0.5, 0.3, rut), m);
					dn *= 1.0 - m * 0.35;
					puddle_bias += m * rut * 0.08;
				}
				col *= 1.0 - fen.b * 0.15;
			}
		}
		// The edge of an unpaved road melts into the verge ground (same as the terrain beside it).
		float irr = (nd - 0.5) * 0.6 + (nf - 0.5) * 0.3;
		float soil_k = max(smoothstep(0.0, 1.0, (ed + 0.7 + irr) / 1.2), smoothstep(shoulder + 0.3, shoulder + 1.1, ed));
		soil_k = max(soil_k, smoothstep(0.3, 0.9, COLOR.b + (nd - 0.5) * 0.5));
		verge_amt = soil_k;
		dirt_k = 1.0;
	}

	// ---- Verge ground: the terrain's own verge layers (keep in sync with terrain.gdshader) ---------------
	if (verge_amt > 0.004) {
		float t_nf = texture(noise_detail, xz * 0.47).r;
		float t_macro = texture(noise_large, xz * 0.00042).r;
		float gmix = clamp(0.3 + t_nf * 0.45, 0.0, 1.0);
		vec3 a_col = vec3(0.0);
		vec3 a_dn = vec3(0.0);
		vec3 a_ra = vec3(0.0);
		layer(tex_dirt_a, tex_dirt_n, set_dirt, 0.92, 1.0 - gmix, VERGE_SOIL / set_dirt.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		layer(tex_gravel_a, tex_gravel_n, set_gravel, 0.85, gmix, VERGE_SOIL * VERGE_GRAVEL_GAIN / set_gravel.rgb, xz, gx, gy, ax, az, near, true, a_col, a_dn, a_ra);
		float inv_w = 1.0 / max(a_ra.z, 1e-12);
		vec3 v_col = macro_tone(a_col * inv_w, t_macro);
		col = mix(col, v_col, verge_amt);
		dn = mix(dn, a_dn * inv_w, verge_amt);
		rough = mix(rough, a_ra.x * inv_w, verge_amt);
		ao = mix(ao, a_ra.y * inv_w, verge_amt);
	}

	float open_sky = 1.0 - clamp(covered, 0.0, 1.0);
	// Snow at altitude
	float snow = snow_cover * open_sky * smoothstep(0.3, 0.8, abs(x) / (total * 0.5) + nd * 0.3);
	col = mix(col, vec3(0.8, 0.83, 0.88), snow);
	dn *= 1.0 - snow * 0.7;
	// Wet: darker with glossy puddles in the low spots and wheel paths (never under a roof).
	float wet = wetness * open_sky;
	float puddle = smoothstep(0.47, 0.63, nl + nd * 0.15 + puddle_bias);
	col *= 1.0 - wet * mix(0.4, 0.28, dirt_k);
	// Wet soil is dark and satin like the terrain's, not mirror-glossy; puddles only on the paving.
	rough = mix(rough, mix(mix(0.2, 0.04, puddle), 0.27, dirt_k), wet);
	dn *= 1.0 - wet * mix(mix(0.6, 0.97, puddle), 0.3, dirt_k);

	vec3 wn = normalize(n + (dn - n * dot(dn, n)) * 1.1);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = mix(rough, max(rough, 0.9), covered);
	SPECULAR = (0.4 + wet * 0.35) * mix(1.0, 0.3, covered);
	// The tube roof shades the sky's ambient light and reflections; lamps (direct light) are unaffected.
	AO = mix(ao, ao * 0.4, covered);
	if (retro.w > 0.001 && dot(retro_col, vec3(1.0)) > 0.0) {
		vec3 to_p = wpos - retro.xyz;
		float d = length(to_p);
		float cone = smoothstep(0.7, 0.93, dot(to_p / max(d, 0.01), retro_dir));
		float k = retro.w * cone * (1.0 - smoothstep(55.0, 100.0, d)) / (1.0 + d * d / 600.0);
		EMISSION = retro_col * k * (1.0 - wet * 0.5) * open_sky;
	}
	AO_LIGHT_AFFECT = 0.0;
}
