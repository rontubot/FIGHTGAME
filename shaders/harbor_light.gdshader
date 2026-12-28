shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Luces lejanas del puerto en un solo MultiMesh. INSTANCE_CUSTOM: x = tamaño (m), y = destellos por segundo (0 = fija),
// z = fase, w = 0 luz / 1 reflejo alargado sobre el agua que apunta a quien mira.

#include "res://shaders/lib/surface_common.gdshaderinc"

uniform float water_y = -1.75;

varying flat vec4 data;
varying flat vec3 tint;
varying vec3 wpos;

void vertex() {
	data = INSTANCE_CUSTOM;
	tint = COLOR.rgb;
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 cam = CAMERA_POSITION_WORLD;
	float dist = distance(cam, c);
	vec3 world;
	if (data.w > 0.5) {
		float up = max(c.y - water_y, 0.3);
		float eye = max(cam.y - water_y, 0.5);
		vec2 to = cam.xz - c.xz;
		float flat_d = max(length(to), 0.1);
		vec2 dir = to / flat_d;
		float reach = flat_d * up / (up + eye);
		float width = data.x * (0.45 + 0.006 * dist);
		world.xz = c.xz + dir * reach * UV.y + vec2(-dir.y, dir.x) * (UV.x - 0.5) * width;
		world.y = water_y + 0.03;
	} else {
		float size = max(data.x, dist * 0.0085);
		vec3 r = INV_VIEW_MATRIX[0].xyz;
		vec3 u = INV_VIEW_MATRIX[1].xyz;
		world = c + (r * (UV.x - 0.5) + u * (UV.y - 0.5)) * size;
	}
	wpos = world;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	tint *= exp(-dist * 0.0020) * (0.55 + 0.45 * smoothstep(400.0, 40.0, dist));
}

void fragment() {
	float on = 1.0;
	if (data.y > 0.001) {
		float ph = fract(TIME * data.y + data.z);
		on = smoothstep(0.0, 0.04, ph) * smoothstep(0.30, 0.16, ph);
	}
	float a;
	if (data.w > 0.5) {
		float side = 1.0 - abs(UV.x * 2.0 - 1.0);
		float n = noise2d(vec2(wpos.x + wpos.z, wpos.z - wpos.x) * vec2(0.8, 0.8) + vec2(TIME * 0.9, -TIME * 0.6));
		float lod = smoothstep(0.5, 1.6, fwidth(wpos.x) + fwidth(wpos.z));
		a = side * side * mix(smoothstep(0.36, 0.72, n), 0.42, lod) * smoothstep(1.0, 0.45, UV.y) * smoothstep(0.0, 0.03, UV.y) * 0.34;
	} else {
		float r = length(UV - 0.5) * 2.0;
		a = smoothstep(0.26, 0.10, r) * 1.7 + pow(max(1.0 - r, 0.0), 3.0) * 0.38;
	}
	ALBEDO = tint * a * on;
}
