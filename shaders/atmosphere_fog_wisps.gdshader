shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Volutas de neblina densa y vapor de alcantarilla/radiador para atmósferas oscuras y peligrosas.

uniform vec4 mist_color : source_color = vec4(0.32, 0.44, 0.50, 0.16);
uniform float drift_speed = 0.18;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.53);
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

void vertex() {
	// Billboard suave hacia cámara para partículas de vapor y bancos de neblina
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)) * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(vec3(0.0, 1.0, 0.0) * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * length(MODEL_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	if (r >= 1.0) {
		discard;
	}
	float radial = smoothstep(1.0, 0.12, r);
	float wisp1 = noise2d(UV * 3.4 + vec2(TIME * drift_speed, -TIME * drift_speed * 0.65));
	float wisp2 = noise2d(UV * 6.8 + vec2(-TIME * drift_speed * 0.8, TIME * drift_speed * 0.45));
	float cloud = smoothstep(0.24, 0.86, wisp1 * 0.65 + wisp2 * 0.35);
	ALBEDO = mist_color.rgb;
	ALPHA = radial * radial * cloud * mist_color.a;
}
