shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Jirones de niebla sobre la bahía: separan los barcos de la ciudad. UV.x recorre el anillo en metros, UV.y sube 0..1.

#include "res://shaders/lib/surface_common.gdshaderinc"

uniform vec3 tint : source_color = vec3(0.20, 0.23, 0.29);
uniform float density = 0.55;
uniform float drift = 1.0;

void fragment() {
	vec2 p = vec2(UV.x * 0.020 + TIME * 0.012 * drift, UV.y * 1.3 - TIME * 0.006);
	float n = sf_fbm(p + vec2(noise2d(p * 0.7) * 0.8, 0.0));
	float h = smoothstep(0.0, 0.06, UV.y) * pow(1.0 - UV.y, 1.7);
	ALBEDO = tint * mix(vec3(1.0), vec3(1.25, 1.05, 0.85), 1.0 - UV.y);
	ALPHA = clamp(smoothstep(0.30, 0.80, n) * h * density, 0.0, 1.0);
}
