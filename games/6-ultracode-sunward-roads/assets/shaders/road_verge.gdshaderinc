// Shared road-verge colours (linear). road.gdshader (dusty edge of the paving, verge skirt) and
// terrain.gdshader (worn ground beside the road) both take their colours from here, so the asphalt edge,
// the skirt and the terrain meet without a seam.
//
// Both shaders draw the verge with the same two PBR sets (dirt and gravel, assets/textures/pbr) tinted by
// VERGE_SOIL / mean(set), so the mean verge colour is VERGE_SOIL whatever the textures are.

const vec3 VERGE_SOIL = vec3(0.075, 0.058, 0.042);       // packed earth beside the road
const vec3 VERGE_DUST = vec3(0.150, 0.130, 0.100);       // wind-blown sand and dust on the paving edge
const vec3 VERGE_GRIT = vec3(0.230, 0.215, 0.190);       // fine gravel specks
const vec3 VERGE_GRASS = vec3(0.040, 0.100, 0.015);      // grass breaking through at the edge
const float VERGE_GRAVEL_GAIN = 1.35;                    // the gravel share of the verge is a little lighter
