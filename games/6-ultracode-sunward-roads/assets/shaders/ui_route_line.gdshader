shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// GPS guide ribbon: UV.x = 0..1 across, UV.y = metres along the whole route (stable while the mesh
// is rebuilt). A thin translucent band in the UI accent with soft edges and slow chevrons in the travel
// direction; plain alpha blending (no glow), so it reads the same on dark tarmac and on snow. Vertex
// alpha fades the ends; the part under / behind the car is hidden.

uniform vec3 color : source_color = vec3(0.99, 0.71, 0.34);
uniform float energy = 1.0;
uniform vec3 car_pos = vec3(0.0, -10000.0, 0.0);
uniform vec3 car_fwd = vec3(0.0, 0.0, -1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float u = UV.x * 2.0 - 1.0;
	float au = abs(u);
	float along = UV.y;
	float body = 1.0 - smoothstep(0.55, 1.0, au);
	float phase = fract(along * 0.14 + au * 0.36 - TIME * 0.5);
	float chevron = smoothstep(0.0, 0.07, phase) * (1.0 - smoothstep(0.3, 0.4, phase));
	vec2 d = world_pos.xz - car_pos.xz;
	float ahead = smoothstep(-2.0, 7.0, dot(d, normalize(car_fwd.xz + vec2(1e-4))));
	float dist = length(d);
	float vis = COLOR.a * max(ahead * smoothstep(2.5, 7.0, dist), step(18.0, dist));
	float a = body * (0.36 + chevron * 0.34) * vis;
	ALBEDO = color * energy;
	ALPHA = clamp(a, 0.0, 1.0);
}
