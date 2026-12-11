shader_type spatial;
// Marker light of an activity portal: matte paint in the event colour with a low, even emission (reads at
// night, does not bloom by day). `glow` (per instance) lifts it for a moment when the gate is passed.
render_mode cull_back, diffuse_burley;

uniform vec4 color : source_color = vec4(0.93, 0.58, 0.3, 1.0);
uniform float emission = 0.3;
instance uniform float glow = 0.0;

void fragment() {
	ALBEDO = color.rgb;
	ROUGHNESS = 0.6;
	EMISSION = color.rgb * (emission + glow * 0.9);
}
