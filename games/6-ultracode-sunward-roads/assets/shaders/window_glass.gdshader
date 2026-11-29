shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Kit window glass (buildings_kit "Window"). By day: dark, glossy glass that reflects the sky (and SSR) with a
// hint of the room behind it. At night (`night`, pushed by the dressing / settlement managers through
// dressing_materials.set_param): rooms light up per floor and facade of each building (stable hash of the
// building position, so a house keeps its pattern), with varied warmth and brightness along the wall.

uniform vec4 albedo : source_color = vec4(0.24, 0.3, 0.37, 1.0);
uniform vec3 glow : source_color = vec3(1.0, 0.77, 0.49);
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float glow_energy = 0.9;
uniform float lit_share = 0.6;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_lpos;
varying vec3 v_lnrm;
varying float v_seed;

float h13(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	v_lpos = VERTEX;
	v_lnrm = NORMAL;
	v_seed = h13(floor(MODEL_MATRIX[3].xyz * 0.5));
}

void fragment() {
	vec3 n = normalize(v_lnrm);
	// facade (4 directions in the building's frame) and floor (3 m storeys) identify a group of rooms
	float side = floor(mod(atan(n.z, n.x) / 1.5708 + 4.5, 4.0));
	float storey = floor((v_lpos.y - 0.2) / 3.0);
	float r = h13(vec3(side * 3.1 + 1.0, storey * 5.7 + 2.0, v_seed * 131.0));
	float r2 = h13(vec3(storey + 7.0, side + 3.0, v_seed * 57.0 + 11.0));
	float along = dot(v_lpos.xz, vec2(-n.z, n.x));
	float lit = night * step(1.0 - lit_share, r);
	vec3 room = mix(glow, vec3(1.0, 0.82, 0.6), r2 * 0.5);
	float vary = 0.55 + 0.45 * (0.5 + 0.5 * sin(along * 1.3 + r2 * 6.28));
	// a darker room interior, slightly brighter towards the floor of the window (sky-lit sill by day)
	vec3 day = albedo.rgb * mix(0.28, 0.4, r2);
	ALBEDO = day * (1.0 - night * 0.6);
	ROUGHNESS = 0.06 - wetness * 0.03;
	METALLIC = 0.0;
	SPECULAR = 0.55;
	EMISSION = room * glow_energy * lit * vary;
}
