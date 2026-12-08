shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural de asfalto urbano empapado con charcos reflectantes y ondas de lluvia animadas.
// Optimizado para alto rendimiento en WebGL2 (gl_compatibility) y escritorio Forward+.

uniform vec3 asphalt_dry_color : source_color = vec3(0.09, 0.095, 0.11);
uniform vec3 asphalt_wet_color : source_color = vec3(0.032, 0.038, 0.046);
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.56;
uniform float puddle_sharpness : hint_range(1.0, 14.0) = 6.5;
uniform float rain_ripple_strength : hint_range(0.0, 1.0) = 0.34;
uniform float rain_speed : hint_range(0.5, 6.0) = 2.6;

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
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
	float v = 0.66 * noise2d(p);
	v += 0.34 * noise2d(p * 2.07 + vec2(13.7, 7.3));
	return v;
}

// Ondas de lluvia analíticas de una sola celda (sin bucle 3x3 ni exp() por píxel): ~10x más rápido en WebGL2
vec2 fast_rain_ripple(vec2 uv, float t) {
	vec2 cell = floor(uv);
	vec2 local = fract(uv) - 0.5;
	float rnd = hash21(cell);
	vec2 center = (vec2(rnd, fract(rnd * 37.2)) - 0.5) * 0.42;
	vec2 diff = local - center;
	float d = length(diff);
	float phase = fract(t * 0.52 + rnd * 6.2831);
	float radius = phase * 0.44;
	float delta = abs(d - radius);
	float env = max(0.0, 1.0 - delta * 14.0) * (1.0 - phase);
	float ring = env * env * sin((d - radius) * 44.0);
	return (diff / (d + 0.001)) * ring;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = world_pos.xz;

	// Máscara de charcos macro (2 octavas) + grano del asfalto (1 evaluación)
	float macro = fbm2(wp * 0.28);
	float micro_grain = noise2d(wp * 16.0);
	float puddle_raw = macro + (micro_grain - 0.5) * 0.14;
	float puddle_mask = clamp((puddle_raw - (1.0 - puddle_coverage)) * puddle_sharpness, 0.0, 1.0);

	// Albedo más oscuro y saturado en zonas mojadas / charcos
	vec3 grain_tint = mix(asphalt_dry_color * 0.85, asphalt_dry_color * 1.18, micro_grain);
	ALBEDO = mix(grain_tint, asphalt_wet_color, mix(0.45, 1.0, puddle_mask));

	// Charco casi espejo (0.03) para reflejar neón verde y farola; asfalto húmedo rugoso (0.42-0.58)
	ROUGHNESS = mix(0.42 + micro_grain * 0.16, 0.03, puddle_mask);
	METALLIC = mix(0.02, 0.12, puddle_mask);
	SPECULAR = mix(0.55, 0.92, puddle_mask);

	// Normales combinadas económicas: micro-relieve + ondas de gotas solo donde hay charco
	float g_off = noise2d((wp + vec2(0.024, 0.024)) * 16.0) - micro_grain;
	vec2 asphalt_n = vec2(g_off, -g_off) * 0.48 * (1.0 - puddle_mask * 0.85);

	vec2 ripple_n = vec2(0.0);
	if (puddle_mask > 0.08 && rain_ripple_strength > 0.01) {
		vec2 rip1 = fast_rain_ripple(wp * 1.65, TIME * rain_speed);
		vec2 rip2 = fast_rain_ripple(wp * 2.35 + vec2(4.2, 9.1), TIME * rain_speed * 1.18);
		ripple_n = (rip1 + rip2 * 0.55) * rain_ripple_strength * puddle_mask;
	}

	vec2 final_n = asphalt_n + ripple_n;
	NORMAL_MAP = vec3(final_n.x * 0.5 + 0.5, final_n.y * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.82;
}
