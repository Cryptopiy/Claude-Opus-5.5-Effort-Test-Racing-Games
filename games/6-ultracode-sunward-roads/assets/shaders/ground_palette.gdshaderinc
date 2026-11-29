// Shared ground palette (linear multipliers on the mean colour of the grass / sand texture sets).
// terrain.gdshader tints its texture layers with these, grass.gdshader tints the tufts with the same
// functions, so the 3D grass always grows out of ground of its own colour. nl / nm / nd are the
// noise_large (0.0011, 0.0073) and noise_detail (0.09) samples both shaders already take.

vec3 tint_meadow(float nl, float nd) {
	return mix(vec3(0.86, 0.95, 0.66), vec3(1.22, 1.06, 0.74), clamp(nl * 1.2 - 0.1 + nd * 0.3, 0.0, 1.0));
}

vec3 tint_alpine(float nm, float nd) {
	return mix(vec3(0.84, 0.86, 0.8), vec3(1.14, 1.0, 1.05), clamp(nm + nd * 0.3 - 0.2, 0.0, 1.0));
}

vec3 tint_coastal(float nm) {
	return mix(vec3(0.92, 0.96, 0.8), vec3(1.18, 1.05, 0.95), nm);
}

vec3 tint_mesa_sand(float nm, float nd) {
	return mix(vec3(0.9, 0.7, 0.48), vec3(1.0, 0.78, 0.54), clamp(nm + nd * 0.4 - 0.2, 0.0, 1.0));
}
