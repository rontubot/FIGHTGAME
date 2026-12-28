shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, fog_disabled;

// Océano nocturno oscuro y peligroso para el Muelle (Stage 3): oleaje animado,
// micro-ondas de lluvia y reflejos Fresnel de luna y balizas rojas. 100% WebGL2 safe.

#include "res://shaders/lib/surface_common.gdshaderinc"
#include "res://shaders/lib/planar_reflection.gdshaderinc"
#include "res://shaders/lib/harbor_shore.gdshaderinc"

uniform vec3 deep_color : source_color = vec3(0.006, 0.014, 0.024);
uniform vec3 crest_color : source_color = vec3(0.018, 0.042, 0.062);
uniform float wave_speed = 0.85;

varying vec3 world_pos;

float wave_h(vec2 wp, float t) {
	float w1 = noise2d(wp * 0.22 + vec2(t * 0.28, -t * 0.19));
	float w2 = noise2d(wp * 0.58 + vec2(-t * 0.42, t * 0.34));
	float w3 = sin(wp.x * 0.85 + wp.y * 0.45 + t * 1.6) * 0.5 + 0.5;
	return w1 * 0.48 + w2 * 0.34 + w3 * 0.18;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = world_pos.xz;
	float t = TIME * wave_speed;
	float h0 = wave_h(wp, t);
	float hx = wave_h(wp + vec2(0.14, 0.0), t);
	float hz = wave_h(wp + vec2(0.0, 0.14), t);
	float wave_px = sqrt(max(length(dFdx(wp)) * length(dFdy(wp)), 0.0001));
	float wave_fade = 1.0 - smoothstep(0.35, 2.4, wave_px);
	vec2 n_xy = vec2(h0 - hx, h0 - hz) * 3.8 * wave_fade;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.2);
	ALBEDO = mix(deep_color, crest_color, clamp(h0 * 0.65 + fresnel * 0.55, 0.0, 1.0));
	ROUGHNESS = mix(mix(0.14, 0.09, fresnel), 0.26, 1.0 - wave_fade);
	METALLIC = 0.16;
	SPECULAR = 0.95;
	CLEARCOAT = 0.92;
	CLEARCOAT_ROUGHNESS = 0.35;

	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 0.95;

	// El espejo se calcula a la altura del muelle; con este oleaje la diferencia no se aprecia
	RADIANCE = vec4(0.0);
	if (planar_amount > 0.0) {
		RADIANCE = vec4(pr_reflect(SCREEN_UV, n_xy * 1.6, 0.14) * 0.26, planar_amount * 0.85);
	}

	// De cerca es agua iluminada por el muelle; a media distancia se funde con el agua de la bahía
	float away = smoothstep(9.0, 38.0, distance(world_pos, CAMERA_POSITION_WORLD));
	EMISSION = bay_water(world_pos, CAMERA_POSITION_WORLD, t) * mix(0.55, 1.0, away);
	ALBEDO *= 1.0 - away;
	SPECULAR *= 1.0 - away;
	METALLIC *= 1.0 - away;
	CLEARCOAT *= 1.0 - away;
	RADIANCE.rgb *= 1.0 - away;
	if (planar_amount <= 0.0) RADIANCE = vec4(0.0, 0.0, 0.0, away);
}
