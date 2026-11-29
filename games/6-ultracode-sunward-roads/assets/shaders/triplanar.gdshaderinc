// World-space triplanar sampling of one PBR set (assets/textures/pbr: albedo + height, normal xy + roughness
// + AO). Only the projections that matter at a pixel are fetched (explicit gradients inside the branches).
// Used by structures, buildings and rocks so one texel density holds everywhere without UV work.

struct TriSample {
	vec3 albedo;
	vec3 dn;        // world-space normal offset (add its tangential part to the surface normal)
	float rough;
	float ao;
	float height;
};

// p = world (or object) position in metres, n = unit normal in the same space, gpx / gpy = dFdx(p) / dFdy(p),
// set.w = repeats per metre, detail = 0..1 strength of normal / roughness / AO detail (fade it with distance).
TriSample triplanar(sampler2D ta, sampler2D tn, vec4 set, vec3 p, vec3 n, vec3 gpx, vec3 gpy, float detail) {
	vec3 w = abs(n);
	w = max(w - 0.2, 0.0);
	w *= w;
	w /= max(w.x + w.y + w.z, 1e-5);
	float s = set.w;
	TriSample o;
	o.albedo = vec3(0.0);
	o.dn = vec3(0.0);
	o.rough = 0.0;
	o.ao = 0.0;
	o.height = 0.0;
	if (w.x > 0.01) {
		vec2 uv = vec2(p.z, -p.y) * s;
		vec2 dx = vec2(gpx.z, -gpx.y) * s;
		vec2 dy = vec2(gpy.z, -gpy.y) * s;
		vec4 a = textureGrad(ta, uv, dx, dy);
		vec4 m = textureGrad(tn, uv, dx, dy);
		vec2 nxy = m.rg * 2.0 - 1.0;
		o.albedo += a.rgb * w.x;
		o.height += a.a * w.x;
		o.dn += (vec3(0.0, 0.0, 1.0) * nxy.x + vec3(0.0, -1.0, 0.0) * nxy.y) * w.x;
		o.rough += m.b * w.x;
		o.ao += m.a * w.x;
	}
	if (w.y > 0.01) {
		vec2 uv = p.xz * s;
		vec2 dx = gpx.xz * s;
		vec2 dy = gpy.xz * s;
		vec4 a = textureGrad(ta, uv, dx, dy);
		vec4 m = textureGrad(tn, uv, dx, dy);
		vec2 nxy = m.rg * 2.0 - 1.0;
		o.albedo += a.rgb * w.y;
		o.height += a.a * w.y;
		o.dn += (vec3(1.0, 0.0, 0.0) * nxy.x + vec3(0.0, 0.0, 1.0) * nxy.y) * w.y;
		o.rough += m.b * w.y;
		o.ao += m.a * w.y;
	}
	if (w.z > 0.01) {
		vec2 uv = vec2(p.x, -p.y) * s;
		vec2 dx = vec2(gpx.x, -gpx.y) * s;
		vec2 dy = vec2(gpy.x, -gpy.y) * s;
		vec4 a = textureGrad(ta, uv, dx, dy);
		vec4 m = textureGrad(tn, uv, dx, dy);
		vec2 nxy = m.rg * 2.0 - 1.0;
		o.albedo += a.rgb * w.z;
		o.height += a.a * w.z;
		o.dn += (vec3(1.0, 0.0, 0.0) * nxy.x + vec3(0.0, -1.0, 0.0) * nxy.y) * w.z;
		o.rough += m.b * w.z;
		o.ao += m.a * w.z;
	}
	o.dn *= detail;
	o.rough = mix(0.85, o.rough, detail);
	o.ao = mix(1.0, o.ao, detail);
	return o;
}

// Surface normal with the tangential part of a world-space offset applied.
vec3 detail_normal(vec3 n, vec3 dn, float strength) {
	return normalize(n + (dn - n * dot(dn, n)) * strength);
}
