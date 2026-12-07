shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural de asfalto urbano empapado con charcos reflectantes y ondas de lluvia animadas.
// Optimizado para gama media en Godot 4 Forward+ (refleja neón y farolas con SSR + ReflectionProbe).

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

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * noise2d(p);
		p = p * 2.04 + vec2(13.7, 7.3);
		amp *= 0.5;
	}
	return v;
}

vec2 rain_ripples(vec2 uv, float t) {
	vec2 cell = floor(uv);
	vec2 local = fract(uv) - 0.5;
	vec2 grad = vec2(0.0);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 offs = vec2(float(x), float(y));
			vec2 id = cell + offs;
			float rnd = hash21(id);
			vec2 center = offs + (vec2(rnd, fract(rnd * 37.2)) - 0.5) * 0.65;
			vec2 diff = local - center;
			float d = length(diff);
			float phase = fract(t * 0.55 + rnd * 6.2831);
			float radius = phase * 0.52;
			float ring = exp(-abs(d - radius) * 26.0) * sin((d - radius) * 48.0) * (1.0 - phase);
			grad += normalize(diff + vec2(0.0001)) * ring;
		}
	}
	return grad;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = world_pos.xz;

	// Máscara de charcos macro + grietas/irregularidades del asfalto
	float macro = fbm(wp * 0.28);
	float micro_grain = noise2d(wp * 14.0) * 0.5 + noise2d(wp * 32.0) * 0.5;
	float puddle_raw = macro + (micro_grain - 0.5) * 0.14;
	float puddle_mask = clamp((puddle_raw - (1.0 - puddle_coverage)) * puddle_sharpness, 0.0, 1.0);

	// Albedo más oscuro y saturado en zonas mojadas / charcos
	vec3 grain_tint = mix(asphalt_dry_color * 0.85, asphalt_dry_color * 1.18, micro_grain);
	ALBEDO = mix(grain_tint, asphalt_wet_color, mix(0.45, 1.0, puddle_mask));

	// Charco casi espejo (0.03) para reflejar neón verde y farola; asfalto húmedo rugoso (0.42-0.56)
	ROUGHNESS = mix(0.42 + micro_grain * 0.18, 0.025, puddle_mask);
	METALLIC = mix(0.02, 0.12, puddle_mask);
	SPECULAR = mix(0.55, 0.95, puddle_mask);

	// Normales combinadas: grano del asfalto + ondas de gotas de lluvia en charcos
	float gx = noise2d((wp + vec2(0.018, 0.0)) * 22.0) - noise2d((wp - vec2(0.018, 0.0)) * 22.0);
	float gz = noise2d((wp + vec2(0.0, 0.018)) * 22.0) - noise2d((wp - vec2(0.0, 0.018)) * 22.0);
	vec2 asphalt_n = vec2(gx, gz) * 0.55 * (1.0 - puddle_mask * 0.88);

	vec2 rip1 = rain_ripples(wp * 1.45, TIME * rain_speed);
	vec2 rip2 = rain_ripples(wp * 2.15 + vec2(4.2, 9.1), TIME * rain_speed * 1.15);
	vec2 ripple_n = (rip1 + rip2 * 0.6) * rain_ripple_strength * puddle_mask;

	vec2 final_n = asphalt_n + ripple_n;
	NORMAL_MAP = vec3(final_n.x * 0.5 + 0.5, final_n.y * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 0.85;
}
