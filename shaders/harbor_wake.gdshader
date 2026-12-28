shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Estela de espuma detrás de un barco. UV.y = 0 en la proa y 1 al final.

#include "res://shaders/lib/surface_common.gdshaderinc"

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float open = mix(0.20, 0.92, UV.y);
	float arms = smoothstep(0.13, 0.0, abs(x - open)) * (1.0 - UV.y);
	float wash = smoothstep(0.24, 0.0, x) * smoothstep(0.42, 0.55, UV.y) * (1.0 - smoothstep(0.55, 1.0, UV.y));
	float n = smoothstep(0.35, 0.75, noise2d(wpos.xz * 0.9 + vec2(TIME * 0.4, 0.0)));
	float d = distance(CAMERA_POSITION_WORLD, wpos);
	ALBEDO = vec3(0.16, 0.20, 0.25) * (arms * 0.9 + wash * 0.8) * mix(n, 0.5, smoothstep(60.0, 200.0, d)) * exp(-d * 0.003);
}
