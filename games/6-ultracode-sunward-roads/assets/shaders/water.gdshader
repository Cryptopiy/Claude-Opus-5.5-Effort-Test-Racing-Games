shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// Sea / river / lake water. Three scrolling normal layers (the large one breaks the tiling, the fine ones fade
// with distance so far water does not shimmer), refraction of the scene below with depth absorption and
// in-scattering (clear in the shallows, the water's own colour in the deep), Fresnel-weighted sky / sun
// reflection from the lighting, shoreline foam broken up by the wave pattern, rain rings when it rains.
// storminess (environment_controller) roughens and darkens the surface; rain (0..1) adds the rings.

uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 shallow_color : source_color = vec3(0.12, 0.42, 0.45);
uniform vec3 deep_color : source_color = vec3(0.02, 0.12, 0.2);
uniform vec2 flow = vec2(0.02, 0.01);
uniform float wave_scale = 0.045;
uniform float foam_amount = 1.0;
uniform float roughness_base = 0.04;
uniform float storminess : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
uniform float clarity = 1.0;                  // scales the absorption distance (1 = lake, lower = murky)
uniform float refraction = 0.035;

varying vec3 wpos;

float hash12(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Expanding rings of raindrops in a 0.6 m grid; returns a slope (xz) to tilt the normal by.
vec2 rain_rings(vec2 p, float t) {
	vec2 acc = vec2(0.0);
	for (int k = 0; k < 2; k++) {
		vec2 q = p / 0.6 + float(k) * vec2(0.37, 0.61);
		vec2 c = floor(q);
		vec2 f = fract(q) - 0.5;
		float h = hash12(c + float(k) * 7.3);
		float ph = fract(t * (0.9 + h * 0.5) + h);
		vec2 o = vec2(hash12(c + 1.7), hash12(c + 3.1)) - 0.5;
		vec2 d = f - o * 0.5;
		float r = length(d);
		float ring = sin((r - ph * 0.45) * 60.0) * smoothstep(0.06, 0.0, abs(r - ph * 0.45)) * (1.0 - ph);
		acc += d / max(r, 1e-3) * ring;
	}
	return acc;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float fine = 1.0 - smoothstep(60.0, 320.0, dist);
	vec2 uv1 = wpos.xz * wave_scale + TIME * flow;
	vec2 uv2 = wpos.xz * wave_scale * 2.3 - TIME * flow.yx * 1.7;
	vec2 uv3 = wpos.xz * wave_scale * 0.21 + TIME * flow * 0.45;
	vec3 n1 = texture(normal_a, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(normal_b, uv2).rgb * 2.0 - 1.0;
	vec3 n3 = texture(normal_a, uv3).rgb * 2.0 - 1.0;
	vec2 slope = (n1.xy * 0.5 + n2.xy * 0.5) * mix(0.35, 1.0, fine) + n3.xy * 0.6;
	if (rain > 0.01 && dist < 45.0) {
		slope += rain_rings(wpos.xz, TIME) * rain * 0.6 * (1.0 - smoothstep(20.0, 45.0, dist));
	}
	NORMAL_MAP = normalize(vec3(slope * 0.5, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.55 + storminess * 1.2;

	// Depth of the scene behind the surface along the view ray.
	float surf = -VERTEX.z;
	float d0 = texture(depth_tex, SCREEN_UV).r;
	vec4 v0 = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d0, 1.0);
	float scene0 = -v0.z / v0.w;
	float depth0 = max(scene0 - surf, 0.0);
	// Refraction: shift the lookup by the wave slope, less near the shore and far away; reject shifts that
	// land on something in front of the water.
	vec2 off = slope * refraction * clamp(depth0, 0.0, 1.0) / (1.0 + dist * 0.02);
	vec2 ruv = SCREEN_UV + off;
	float d1 = texture(depth_tex, ruv).r;
	vec4 v1 = INV_PROJECTION_MATRIX * vec4(ruv * 2.0 - 1.0, d1, 1.0);
	float scene1 = -v1.z / v1.w;
	if (scene1 < surf) {
		ruv = SCREEN_UV;
		scene1 = scene0;
	}
	float path = max(scene1 - surf, 0.0);
	vec3 below = textureLod(screen_tex, ruv, 0.0).rgb;

	// Absorption (red goes first) and in-scattering towards the water colour.
	float murk = 1.0 + storminess * 1.5;
	vec3 absorb = vec3(0.42, 0.11, 0.075) * murk / max(clarity, 0.05);
	vec3 trans = exp(-absorb * path);
	float scatter_k = 1.0 - exp(-path * 0.16 * murk / max(clarity, 0.05));
	vec3 water = mix(shallow_color, deep_color, smoothstep(0.0, 1.0, scatter_k));
	water = mix(water, water * 0.65 + vec3(0.06, 0.07, 0.08), storminess);

	// Shore foam: a band at the waterline, torn into streaks by the wave pattern.
	float band = 1.0 - smoothstep(0.0, 0.7 + storminess * 0.8, depth0);
	float streak = smoothstep(0.35, 0.75, n2.x * 0.5 + 0.5 + n1.y * 0.25 + 0.25 * sin(TIME * 1.3 + wpos.x * 0.35 + wpos.z * 0.2));
	float foam = clamp(band * (0.35 + 0.65 * streak) * foam_amount, 0.0, 0.85);
	foam += storminess * 0.25 * smoothstep(0.62, 0.8, n3.x * 0.5 + 0.5) * smoothstep(1.0, 3.0, depth0);

	vec3 nv = normalize(NORMAL);
	float ndv = clamp(dot(nv, VIEW), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);
	// What comes up through the surface is emitted (it is already lit); the scattering medium is lit as albedo.
	ALBEDO = mix(water * scatter_k, vec3(0.9, 0.93, 0.95), foam);
	EMISSION = below * trans * (1.0 - scatter_k) * (1.0 - fres) * (1.0 - foam);
	ALPHA = 1.0;
	// Far water gets rougher: the sub-pixel wave normals there would otherwise alias into a field of
	// over-bright sparkles (sun / moon glitter); a wider, softer glint is what the eye expects at range.
	float far_r = smoothstep(25.0, 400.0, dist) * 0.13;
	ROUGHNESS = mix(roughness_base + far_r + storminess * 0.12, 0.7, foam);
	METALLIC = 0.0;
	// water F0 is ~0.02 (SPECULAR 0.25); a little above keeps the sky reflection readable from the road
	SPECULAR = mix(0.34, 0.2, foam);
}
