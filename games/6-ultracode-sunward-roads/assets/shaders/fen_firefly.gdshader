shader_type spatial;
// Murkholm Fen fireflies (fen_ambience.gd): camera-facing glow points that blink each on its own rhythm.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 glow : source_color = vec3(0.72, 1.0, 0.32);
uniform float energy = 3.2;
uniform float fade = 1.0;

varying float blink;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float ph = float(INSTANCE_ID) * 2.3999;
	float b = sin(TIME * (0.9 + fract(ph) * 1.4) + ph * 5.0);
	blink = smoothstep(0.2, 0.9, b) * COLOR.a;
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = 1.0 - smoothstep(0.0, 0.35, r);
	float halo = 1.0 - smoothstep(0.0, 1.0, r);
	// A firefly right at the lens would be a big green blob: fade the near ones out.
	float a = (core + halo * halo * 0.45) * blink * fade * smoothstep(2.0, 6.0, -VERTEX.z);
	ALBEDO = glow * energy;
	ALPHA = a;
}
