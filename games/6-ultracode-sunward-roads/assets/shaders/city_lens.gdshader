shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Velmora signal lenses (one MultiMesh, scripts/city/city_buildings.gd): instance COLOR = lens colour (rgb) and
// on / off (a). An unlit lens is dark tinted glass; a lit one glows (strong enough to read at noon) and keeps a
// hot white core.

uniform float energy_day = 9.0;
uniform float energy_night = 4.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;

varying vec4 v_col;

void vertex() {
	v_col = COLOR;
}

void fragment() {
	float on = v_col.a;
	vec3 c = v_col.rgb;
	ALBEDO = mix(c * 0.07, c * 0.25, on);
	ROUGHNESS = 0.15;
	SPECULAR = 0.6;
	EMISSION = mix(c, vec3(1.0), 0.15 * on) * on * mix(energy_day, energy_night, night);
}
