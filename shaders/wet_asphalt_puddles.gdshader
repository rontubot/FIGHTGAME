shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural de asfalto urbano empapado con Parallax de 2 pasos, charcos espejo,
// reflejos Fresnel de lluvia y ondas concéntricas animadas. Optimizado para WebGL2 y Forward+.

uniform vec3 asphalt_dry_color : source_color = vec3(0.09, 0.095, 0.11);
uniform vec3 asphalt_wet_color : source_color = vec3(0.026, 0.032, 0.042);
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.58;
uniform float puddle_sharpness : hint_range(1.0, 14.0) = 6.8;
uniform float rain_ripple_strength : hint_range(0.0, 1.0) = 0.40;
uniform float rain_speed : hint_range(0.5, 6.0) = 2.75;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.024;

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

float asphalt_height(vec2 wp) {
	float macro = fbm2(wp * 0.28);
	float pebbles = noise2d(wp * 14.5);
	float crack = abs(noise2d(wp * 1.45) - 0.5);
	float crack_groove = smoothstep(0.018, 0.065, crack);
	return clamp(macro * 0.68 + pebbles * 0.22 + crack_groove * 0.16, 0.0, 1.0);
}

// Ondas de lluvia analíticas de una sola celda: nítidas y ~10x más rápidas en WebGL2
vec2 fast_rain_ripple(vec2 uv, float t) {
	vec2 cell = floor(uv);
	vec2 local = fract(uv) - 0.5;
	float rnd = hash21(cell);
	vec2 center = (vec2(rnd, fract(rnd * 37.2)) - 0.5) * 0.44;
	vec2 diff = local - center;
	float d = length(diff);
	float phase = fract(t * 0.56 + rnd * 6.2831);
	float radius = phase * 0.45;
	float delta = abs(d - radius);
	float env = max(0.0, 1.0 - delta * 15.0) * (1.0 - phase);
	float ring = env * env * sin((d - radius) * 48.0);
	return (diff / (d + 0.001)) * ring;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp_base = world_pos.xz;

	// Parallax de 2 pasos proyectado sobre el plano XZ del asfalto (profundidad real de grietas y charcos)
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 p_dir = (view_world.xz / max(0.32, abs(view_world.y))) * parallax_depth;
	float h0 = asphalt_height(wp_base);
	vec2 wp1 = wp_base - p_dir * (1.0 - h0) * 0.55;
	float h1 = asphalt_height(wp1);
	vec2 wp = wp_base - p_dir * (1.0 - h1);

	// Máscara de charcos macro + borde húmedo + grano táctil del asfalto
	float macro = fbm2(wp * 0.28);
	float micro_grain = noise2d(wp * 18.0);
	float crack_n = abs(noise2d(wp * 1.45) - 0.5);
	float crack_mask = 1.0 - smoothstep(0.015, 0.055, crack_n);

	float puddle_raw = macro + (micro_grain - 0.5) * 0.12 - crack_mask * 0.08;
	float puddle_mask = clamp((puddle_raw - (1.0 - puddle_coverage)) * puddle_sharpness, 0.0, 1.0);
	float damp_rim = clamp((puddle_raw - (0.88 - puddle_coverage)) * (puddle_sharpness * 0.65), 0.0, 1.0);

	// Albedo oscuro saturado en bordes húmedos y charcos, con grietas marcadas
	vec3 grain_tint = mix(asphalt_dry_color * 0.80, asphalt_dry_color * 1.22, micro_grain);
	grain_tint *= mix(1.0, 0.52, crack_mask * (1.0 - puddle_mask));
	vec3 wet_col = mix(grain_tint, asphalt_wet_color * 1.15, damp_rim * 0.65);
	ALBEDO = mix(wet_col, asphalt_wet_color, puddle_mask);

	// Reflejos Fresnel realistas: charcos espejo cristalinos + asfalto mojado reflectante en ángulos rasantes
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	float asphalt_rough = mix(0.46 + micro_grain * 0.18, 0.24 + micro_grain * 0.10, damp_rim);
	ROUGHNESS = mix(asphalt_rough - fresnel * 0.12, 0.025, puddle_mask);
	METALLIC = mix(0.03, 0.14, puddle_mask);
	SPECULAR = mix(0.58 + fresnel * 0.28, 0.96, puddle_mask);
	CLEARCOAT = mix(0.24 * damp_rim + fresnel * 0.25, 0.94, puddle_mask);
	CLEARCOAT_ROUGHNESS = mix(0.30, 0.03, puddle_mask);
	AO = clamp(mix(1.0, 0.62, crack_mask * (1.0 - puddle_mask)), 0.55, 1.0);
	AO_LIGHT_AFFECT = 0.45;

	// Normales combinadas: micro-grano + grietas + 2 capas de ondas concéntricas de gotas en charcos
	float gx = noise2d((wp + vec2(0.022, 0.0)) * 18.0) - micro_grain;
	float gy = noise2d((wp + vec2(0.0, 0.022)) * 18.0) - micro_grain;
	vec2 asphalt_n = (vec2(gx, gy) * 0.65 + vec2(crack_mask, -crack_mask) * 0.28) * (1.0 - puddle_mask * 0.90);

	vec2 ripple_n = vec2(0.0);
	if (puddle_mask > 0.06 && rain_ripple_strength > 0.01) {
		vec2 rip1 = fast_rain_ripple(wp * 1.75, TIME * rain_speed);
		vec2 rip2 = fast_rain_ripple(wp * 2.55 + vec2(4.2, 9.1), TIME * rain_speed * 1.22);
		ripple_n = (rip1 + rip2 * 0.60) * rain_ripple_strength * puddle_mask;
	}

	vec2 final_n = asphalt_n + ripple_n;
	NORMAL_MAP = vec3(clamp(final_n.x * 0.5 + 0.5, 0.0, 1.0), clamp(final_n.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 0.92;
}
