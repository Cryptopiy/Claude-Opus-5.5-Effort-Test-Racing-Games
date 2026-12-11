// Searchlight shaft of the police helicopter: a faint additive cone, brightest at the lamp, with soft edges.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec3 tint : source_color = vec3(0.8, 0.9, 1.0);
uniform float strength = 0.012;

varying float v_along;

void vertex() {
	// The cone mesh is 1 unit tall: 1 at the lamp (narrow end), 0 on the ground.
	v_along = VERTEX.y + 0.5;
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = tint;
	ALPHA = strength * pow(facing, 1.6) * mix(0.3, 1.0, v_along * v_along);
}
