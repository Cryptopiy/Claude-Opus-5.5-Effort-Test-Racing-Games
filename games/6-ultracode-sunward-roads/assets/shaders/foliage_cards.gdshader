shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, world_vertex_coords;

// Leaf cards of the near vegetation level (tools/blender/props/nature_lod.py -> <Prop>_Cards): alpha-tested
// sprays from a leaf atlas (assets/textures/pbr/leaves_*_leaf.png) drawn over the prop's solid shell.
// COLOR.rgb = tint / AO of the shell under the card, COLOR.a = random value per card.
// INSTANCE_CUSTOM: rgb = foliage tint, a = per-instance seed (the same MultiMesh buffer as the shell, and the
// same sway, so cards stay on their branches). Normals are authored "puffed" and are not flipped on back faces.
// fade: between fade.x and fade.y metres from the main camera the alpha threshold rises - the atlas stores a
// per-leaf persistence in alpha, so leaves drop out one by one - and past fade.y the instance collapses.
// The level never casts shadows (the shell does), so this alpha test only runs in the camera passes.

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 leaf_gain = vec3(1.0);        // linear leaf colour of the prop / mean of the atlas
uniform float wind_strength = 1.0;
uniform vec2 wind_dir = vec2(0.82, 0.57);
uniform float sway_height = 9.0;
uniform float snow_cover : hint_range(0.0, 1.0) = 0.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform vec2 fade = vec2(70.0, 110.0);
uniform float translucency = 0.32;

varying vec3 v_tint;
varying float v_var;
varying float v_keep;
varying float v_dist;
varying float v_up;

void vertex() {
	vec3 base = MODEL_MATRIX[3].xyz;
	float seed = INSTANCE_CUSTOM.a;
	float h = max(VERTEX.y - base.y, 0.0);
	float ph = seed * 6.2831 + dot(base.xz, vec2(0.021, 0.017));
	float along = dot(base.xz, wind_dir);
	float gust = 0.6 + 0.25 * sin(TIME * 0.31 - along * 0.012) + 0.15 * sin(TIME * 0.83 - along * 0.041 + 1.7);
	float bend = pow(h / sway_height, 1.5) * wind_strength * gust;
	vec2 sway = wind_dir * (0.09 + 0.08 * sin(TIME * 1.15 + ph)) * bend;
	sway += vec2(-wind_dir.y, wind_dir.x) * 0.035 * sin(TIME * 0.83 + ph * 1.7) * bend;
	v_up = NORMAL.y;
	VERTEX.xz += sway;
	// Flutter: the shell's own motion plus a card-sized shiver with its own phase.
	float fl = wind_strength * clamp(h * 0.5, 0.0, 1.0);
	VERTEX += vec3(sin(TIME * 3.9 + VERTEX.y * 1.7 + ph), 0.5 * sin(TIME * 3.1 + VERTEX.x * 1.9), sin(TIME * 4.3 + VERTEX.z * 1.6 + ph)) * fl * 0.04;
	float cp = COLOR.a * 6.2831;
	VERTEX += NORMAL * sin(TIME * (2.3 + COLOR.a * 1.9) * (0.7 + 0.3 * gust) + cp + dot(VERTEX, vec3(2.1, 1.3, 1.7))) * fl * 0.03 * gust;
	v_tint = dot(INSTANCE_CUSTOM.rgb, vec3(1.0)) > 0.001 ? INSTANCE_CUSTOM.rgb : vec3(1.0);
	v_var = (fract(seed * 13.17) - 0.5) * 0.14 + (COLOR.a - 0.5) * 0.12;
	float dist = distance(base, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	v_keep = 1.0 - smoothstep(fade.x, fade.y, dist + (fract(seed * 7.31 + 0.37) - 0.5) * 12.0);
	if (v_keep <= 0.001) {
		VERTEX = base;
	}
	v_dist = dist;
}

void fragment() {
	vec4 t = texture(atlas, UV);
	// Mipmaps average the mask down, which would thin the crowns with distance: lower the threshold there.
	float thr = mix(0.5, 0.3, smoothstep(12.0, 55.0, v_dist));
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = mix(1.02, thr, v_keep);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec3 col = t.rgb * leaf_gain * COLOR.rgb * v_tint * (1.0 + v_var);
	float snow = snow_cover * smoothstep(0.2, 0.75, v_up);
	col = mix(col, vec3(0.86, 0.9, 0.95), snow);
	col *= 1.0 - wetness * 0.2;
	ALBEDO = col;
	ROUGHNESS = mix(0.72, 0.45, wetness);
	SPECULAR = 0.25 + wetness * 0.2;
	BACKLIGHT = col * translucency;
}
