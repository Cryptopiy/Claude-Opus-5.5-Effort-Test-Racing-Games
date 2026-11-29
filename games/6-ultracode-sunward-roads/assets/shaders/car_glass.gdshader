shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Car window glass (player and traffic, surfaces named "Glass*"). A plain alpha-blended material scales its
// reflection by the alpha, so the windows read as flat grey film. Here the opacity follows a Fresnel term: nearly
// see-through when looked at head-on, an increasingly clear sky / sun reflection towards grazing angles, as on a
// real windscreen. From inside the car (back faces) the glass stays light so the cockpit view is not veiled.

uniform vec4 tint : source_color = vec4(0.05, 0.07, 0.08, 1.0);
uniform float base_alpha = 0.3;
uniform float edge_alpha = 0.92;
uniform float inside_alpha = 0.1;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0);
	// a softer exponent than physical Schlick: the car bodies are small on screen and the raked windscreens
	// would otherwise never reach the bright part of the curve
	float f = pow(1.0 - ndv, 3.0);
	float a = FRONT_FACING ? mix(base_alpha, edge_alpha, f) : inside_alpha + f * 0.15;
	ALBEDO = tint.rgb;
	ALPHA = clamp(a + wetness * 0.05, 0.0, 1.0);
	METALLIC = 0.0;
	ROUGHNESS = 0.03 + wetness * 0.05;
	SPECULAR = 0.6;
}
