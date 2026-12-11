shader_type spatial;
// Murkholm Fen: low mist drifting over the streams and pools (fen_ambience.gd). Stacked sheets just above the water,
// torn by two scrolling noise layers, soft where they meet the banks and the water (scene depth), faded near the
// camera (no flat sheet in the face) and far away. Unshaded: the colour comes from the sky / fog light every frame.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform vec3 tint : source_color = vec3(0.78, 0.82, 0.8);
uniform float density = 0.5;
uniform float layer = 0.0;          // 0 lowest .. 1 top sheet (thinner, slower)
uniform vec2 drift = vec2(0.010, 0.006);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv1 = wpos.xz * 0.021 + TIME * drift * (1.0 - layer * 0.4) + layer * 0.37;
	vec2 uv2 = wpos.xz * 0.063 - TIME * drift.yx * 1.7 + layer * 0.61;
	float n = texture(noise, uv1).r * 1.25 * (0.45 + 0.75 * texture(noise, uv2).r);
	n = smoothstep(0.22, 0.85, n);
	// Across the ribbon (UV.x 0..1) / out to the rim of a pool disc (UV radial).
	float edge = smoothstep(0.0, 0.32, UV.x) * smoothstep(1.0, 0.68, UV.x);
	// Soft against whatever stands in it (banks, reeds, cars) and the water below.
	float surf = -VERTEX.z;
	float d0 = texture(depth_tex, SCREEN_UV).r;
	vec4 v0 = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d0, 1.0);
	float scene = -v0.z / v0.w;
	float soft = clamp((scene - surf) / 1.6, 0.0, 1.0);
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float fade = smoothstep(2.5, 14.0, dist) * (1.0 - smoothstep(240.0, 420.0, dist));
	// A sheet seen edge-on would show as a line: keep it, a stack of them reads as a layer.
	ALBEDO = tint;
	ALPHA = clamp(density * n * edge * soft * fade * (1.0 - layer * 0.35), 0.0, 0.85);
}
