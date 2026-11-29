// Shared ground-layer sampler (terrain.gdshader, road.gdshader). A layer is one PBR set of assets/textures/pbr
// (albedo + height, normal xy + roughness + AO) projected on a world plane.

const float FAR_SCALE = 0.19;
const float FAR_MIN_FOOTPRINT = 0.02;
const mat2 FAR_ROT = mat2(vec2(0.819, 0.574), vec2(-0.574, 0.819));

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// One ground layer in one projection. uv is in metres on the projection plane whose world axes are ax_u / ax_v;
// gx / gy are its screen derivatives. set: xyz = mean albedo of the set, w = repeats per metre.
// near = detail factor (0 far .. 1 close). rotate = turn the large-scale sample (off for side projections,
// where the strata must stay level). Accumulates height-weighted colour, world-space normal offset and
// (roughness, AO, weight); the caller divides by the accumulated weight.
void layer(sampler2D ta, sampler2D tn, vec4 set, float mean_rough, float w, vec3 tint, vec2 uv, vec2 gx, vec2 gy,
		vec3 ax_u, vec3 ax_v, float near, bool rotate, inout vec3 a_col, inout vec3 a_dn, inout vec3 a_ra) {
	if (w < 0.004) {
		return;
	}
	float s = set.w;
	float sf = s * FAR_SCALE;
	// Close to the camera the large sample would show its texels magnified: clamp its footprint so it only
	// carries tone there (a texel never covers less than FAR_MIN_FOOTPRINT of the tile).
	float fp = max(length(gx), length(gy)) * sf;
	float blur = sf * max(1.0, FAR_MIN_FOOTPRINT / max(fp, 1e-6));
	vec4 m;
	if (rotate) {
		m = textureGrad(ta, FAR_ROT * uv * sf, FAR_ROT * gx * blur, FAR_ROT * gy * blur);
	} else {
		m = textureGrad(ta, uv * sf, gx * blur, gy * blur);
	}
	// Once a tile of the large sample covers only a few pixels it would read as a lattice: fade to the mean.
	float tiles_px = min(length(gx), length(gy)) * sf;
	vec3 c = mix(m.rgb, set.rgb, smoothstep(0.02, 0.07, tiles_px));
	float hgt = m.a;
	float r = mean_rough;
	float ao = 1.0;
	vec2 nxy = vec2(0.0);
	if (near > 0.001) {
		vec4 d = textureGrad(ta, uv * s, gx * s, gy * s);
		// Detail carries the pattern, the large sample keeps modulating its brightness and hue.
		c = mix(c, d.rgb * (0.4 + 0.6 * c / set.rgb), near);
		hgt = mix(hgt, d.a, near);
		vec4 nn = textureGrad(tn, uv * s, gx * s, gy * s);
		nxy = (nn.rg * 2.0 - 1.0) * near;
		r = mix(r, nn.b, near);
		ao = mix(1.0, nn.a, near);
	}
	float b = w * (0.1 + hgt);
	b *= b;
	b *= b;
	a_col += c * tint * b;
	a_dn += (ax_u * nxy.x + ax_v * nxy.y) * b;
	a_ra += vec3(r, ao, 1.0) * b;
}

// Large-scale colour variation (macro = noise_large at 0.00042 /m): breaks the "same everywhere" feel on far
// hillsides. Shared so the road skirt matches the terrain beside it.
vec3 macro_tone(vec3 col, float macro) {
	vec3 v = col * (0.82 + macro * 0.36);
	return mix(v, v * vec3(0.94, 0.98, 1.06), smoothstep(0.4, 0.75, macro) * 0.4);
}
