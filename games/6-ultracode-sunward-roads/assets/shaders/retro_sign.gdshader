shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Retroreflective sheeting (sign faces, delineator / guard-rail reflectors). Lit like a plain painted
// surface; at night the player's low beam (retro / retro_dir, driven every frame by the environment
// controller, w = 0 by day) is sent back towards the car: the face glows in its own colour when it lies
// inside the beam cone and faces the lamp. The base emission keeps the kit's constant reflector glow.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness = 0.4;
uniform float metallic = 0.0;
uniform vec3 emission : source_color = vec3(0.0);
uniform float emission_energy = 0.0;
uniform float retro_gain = 1.0;               // sheeting grade: reflectors > sign faces
uniform vec4 retro = vec4(0.0);               // xyz lamp position, w strength
uniform vec3 retro_dir = vec3(0.0, 0.0, 1.0); // beam axis
uniform float wetness = 0.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	ALBEDO = albedo.rgb;
	ROUGHNESS = mix(roughness, roughness * 0.5, wetness);
	METALLIC = metallic;
	vec3 e = emission * emission_energy;
	if (retro.w > 0.001) {
		vec3 to_p = wpos - retro.xyz;
		float d = length(to_p);
		vec3 dir = to_p / max(d, 0.01);
		float cone = smoothstep(0.62, 0.9, dot(dir, retro_dir));
		float facing = smoothstep(0.15, 0.6, dot(normalize(wnrm), -dir));
		float k = retro.w * retro_gain * cone * facing * (1.0 - smoothstep(110.0, 160.0, d)) / (1.0 + d * d / 900.0);
		e += albedo.rgb * k;
	}
	EMISSION = e;
}
