shader_type spatial;
// Faint veil in the plane of an activity gate. Additive, strongest at road level, still (no sweep, no
// scan lines). `flash` (per instance) lifts it softly when the gate is passed; `dim` fades inactive gates.
// No fog: fog on an additive sheet adds the fog colour over the whole gate (a grey pane in the night haze).
// Additive light reads far stronger over a dark scene, so `light` (the sky light level, set every frame by
// GateBuilder.update_light) scales it down at night, and the sheet fades out within a few metres of the camera
// (driving through a gate, or a chase camera parked just behind one, would otherwise see a full-screen veil).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.93, 0.58, 0.3, 1.0);
uniform float intensity = 0.1;
uniform float light = 1.0;
instance uniform float flash = 0.0;
instance uniform float dim = 1.0;

void fragment() {
	float y = 1.0 - UV.y;
	float base = pow(1.0 - y, 2.2);
	float edge = smoothstep(0.0, 0.04, UV.x) * smoothstep(1.0, 0.96, UV.x);
	float a = base * intensity * dim;
	a += flash * (0.15 + 0.85 * (1.0 - y)) * 0.16;
	a *= mix(0.22, 1.0, light) * smoothstep(3.0, 12.0, -VERTEX.z);
	ALBEDO = color.rgb;
	ALPHA = clamp(a * edge, 0.0, 1.0);
}
