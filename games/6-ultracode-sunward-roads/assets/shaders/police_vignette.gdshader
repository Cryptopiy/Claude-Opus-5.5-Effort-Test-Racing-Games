shader_type canvas_item;
// Light tension vignette of a police chase: the corners of the picture darken a little, with a faint red cast
// while the arrest bar fills. Nothing is drawn in the middle of the screen.

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform float heat : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.0, 0.86);
	float edge = smoothstep(0.34, 0.78, length(d));
	vec3 tint = mix(vec3(0.0, 0.01, 0.04), vec3(0.32, 0.02, 0.02), heat * 0.6);
	COLOR = vec4(tint, edge * edge * strength * 0.42);
}
