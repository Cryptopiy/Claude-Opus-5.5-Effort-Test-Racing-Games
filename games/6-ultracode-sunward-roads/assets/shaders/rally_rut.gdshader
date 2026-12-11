shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx;
// Lasting tyre rut in soft ground (MultiMesh ring buffer, scripts/rally/rally_ruts.gd). A rut never fades with
// age, only when its slot is about to be reused. Across the quad: a pressed groove (dark, wet, glossy bottom,
// water standing in the deepest ruts) between two squeezed-up lips (lighter, rough), shaded through NORMAL_MAP.
// INSTANCE_CUSTOM = (depth 0..1, sequence number, alpha at start, alpha at end); COLOR.rgb = ground colour.

uniform float head_seq = 0.0;
uniform float capacity = 12000.0;
uniform float seq_wrap = 1048576.0;
uniform float wetness = 0.0;

varying vec4 v_color;
varying vec4 v_custom;
varying vec2 v_local;

void vertex() {
	v_color = COLOR;
	v_custom = INSTANCE_CUSTOM;
	v_local = vec2(VERTEX.x + 0.5, VERTEX.z + 0.5);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x), mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float x = v_local.x * 2.0 - 1.0;               // -1 .. 1 across (groove 0.7 wide, lips outside)
	float a = mix(v_custom.z, v_custom.w, clamp(v_local.y, 0.0, 1.0));
	float depth = v_custom.x;
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float n = vnoise(wp.xz * 3.1) * 0.6 + vnoise(wp.xz * 13.0) * 0.4;
	float ax = abs(x);
	float groove = 1.0 - smoothstep(0.45, 0.72, ax);
	float lip = smoothstep(0.55, 0.78, ax) * (1.0 - smoothstep(0.82, 1.0, ax));
	// profile slope across: down into the groove, up over the lip
	float slope = sign(x) * (smoothstep(0.35, 0.7, ax) * (1.0 - smoothstep(0.7, 0.95, ax)) * 1.3 - lip * 0.4);
	float tread = 0.5 + 0.5 * sin(wp.x * 9.0 + wp.z * 9.0 + n * 3.0);
	vec3 col = v_color.rgb;
	col *= mix(1.0, 0.55 - 0.1 * depth, groove);
	col = mix(col, col * 1.06, lip * 0.5);
	float pool = groove * smoothstep(0.55, 0.95, depth + wetness * 0.35) * smoothstep(0.35, 0.6, n);
	col = mix(col, col * 0.45, pool);
	ALBEDO = col * (0.9 + 0.2 * n);
	ROUGHNESS = mix(mix(0.85, 0.42, groove * (0.4 + 0.6 * max(depth, wetness))), 0.08, pool);
	SPECULAR = 0.4;
	NORMAL_MAP = normalize(vec3(-slope * (0.6 + 0.4 * depth) * (1.0 - pool) + (tread - 0.5) * 0.15 * groove, 0.0, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	float seq_age = mod(head_seq - v_custom.y + seq_wrap, seq_wrap);
	float fade = 1.0 - smoothstep(capacity * 0.8, capacity * 0.98, seq_age);
	float edge = 1.0 - smoothstep(0.92, 1.0, ax);
	ALPHA = clamp(a * 1.4, 0.0, 1.0) * edge * fade * (0.75 + 0.25 * n) * (groove * 0.95 + lip * 0.45 + 0.1);
}
