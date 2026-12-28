shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, shadows_disabled;

// Agua de la bahía hasta el horizonte. El tramo cercano al muelle lo pinta dark_ocean_water y se funde con este.

#include "res://shaders/lib/surface_common.gdshaderinc"
#include "res://shaders/lib/planar_reflection.gdshaderinc"
#include "res://shaders/lib/harbor_shore.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = bay_water(wpos, CAMERA_POSITION_WORLD, TIME * 0.85);
	if (planar_amount > 0.0) {
		ALBEDO += bay_mirror(wpos, CAMERA_POSITION_WORLD, SCREEN_UV, TIME * 0.85) * planar_amount;
	}
}
