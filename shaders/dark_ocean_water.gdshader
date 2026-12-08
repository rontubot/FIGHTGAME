shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Océano nocturno oscuro y peligroso para el Muelle (Stage 3): oleaje animado,
// micro-ondas de lluvia y reflejos Fresnel de luna y balizas rojas. 100% WebGL2 safe.

uniform vec3 deep_color : source_color = vec3(0.006, 0.014, 0.024);
uniform vec3 crest_color : source_color = vec3(0.018, 0.042, 0.062);
uniform float wave_speed = 0.85;

varying vec3 world_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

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
	vec2 n_xy = vec2(h0 - hx, h0 - hz) * 3.8;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.2);
	ALBEDO = mix(deep_color, crest_color, clamp(h0 * 0.65 + fresnel * 0.55, 0.0, 1.0));
	ROUGHNESS = mix(0.14, 0.03, fresnel);
	METALLIC = 0.16;
	SPECULAR = 0.95;
	CLEARCOAT = 0.92;
	CLEARCOAT_ROUGHNESS = 0.05;

	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 0.95;
}
