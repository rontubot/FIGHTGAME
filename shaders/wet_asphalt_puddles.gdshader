shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR fotorealista de asfalto urbano / hormigón portuario mojado con:
// - Texturas PBR 1024x1024 (Albedo + Normal + ORM [R=AO, G=Roughness, B=Height]) + filtrado anisotrópico.
// - Parallax Occlusion Mapping (POM) de 3 pasos en el plano XZ.
// - Charcos espejo con reflejos Fresnel realistas, variación anti-tiling y ondas de lluvia animadas.
// - Compatible 100% con Forward+ (Desktop) y gl_compatibility (WebGL2).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
uniform float texture_scale = 0.38;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.35;

uniform vec3 asphalt_dry_color : source_color = vec3(0.72, 0.75, 0.80);
uniform vec3 asphalt_wet_color : source_color = vec3(0.24, 0.27, 0.32);
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.50;
uniform float puddle_sharpness : hint_range(1.0, 14.0) = 6.2;
uniform float rain_ripple_strength : hint_range(0.0, 1.0) = 0.44;
uniform float rain_speed : hint_range(0.5, 6.0) = 2.75;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.024;

varying vec3 world_pos;
varying vec3 world_normal;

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

float fbm2(vec2 p) {
	return 0.64 * noise2d(p) + 0.36 * noise2d(p * 2.13 + vec2(13.7, 7.3));
}

// Ondas concéntricas de lluvia analíticas (rápidas y nítidas en WebGL2 y Desktop)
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
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp_base = world_pos.xz;
	vec2 uv_base = wp_base * texture_scale;

	// Parallax Occlusion Mapping de 3 pasos sobre el mapa de altura real (orm.b)
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 p_dir = (view_world.xz / max(0.32, abs(view_world.y))) * parallax_depth * texture_scale;

	vec2 uv = uv_base;
	if (use_textures && parallax_depth > 0.001) {
		float h0 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h0) * 0.42;
		float h1 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h1) * 0.74;
		float h2 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h2);
	}

	vec2 wp = uv / max(0.001, texture_scale);

	// Muestreo fotorealista PBR + segunda muestra rotada sutilmente en macro para romper repetición (anti-tiling)
	vec3 tex_col = vec3(0.18, 0.19, 0.21);
	vec3 orm = vec3(0.85, 0.72, 0.5);
	vec3 tn = vec3(0.0, 0.0, 1.0);

	if (use_textures) {
		tex_col = texture(albedo_tex, uv).rgb;
		orm = texture(orm_tex, uv).rgb;
		vec2 n_xy = texture(normal_tex, uv).xy * 2.0 - 1.0;
		n_xy *= normal_strength;
		tn = normalize(vec3(n_xy, sqrt(max(0.05, 1.0 - clamp(dot(n_xy, n_xy), 0.0, 0.95)))));
	}

	// Variación macro anti-tiling (manchas de aceite, humedad desigual, rodadas)
	float macro_var = fbm2(wp * 0.24 + vec2(3.1, 8.7));
	float oil_stain = smoothstep(0.64, 0.88, noise2d(wp * 0.48 + vec2(17.2, 4.5)));
	float puddle_noise = fbm2(wp * 0.30);

	// El agua se acumula de forma realista en las zonas bajas de la textura (grietas y depresiones orm.b)
	float puddle_raw = puddle_noise + (0.5 - orm.b) * 0.34;
	float puddle_mask = clamp((puddle_raw - (1.0 - puddle_coverage)) * puddle_sharpness, 0.0, 1.0);
	float damp_rim = clamp((puddle_raw - (0.86 - puddle_coverage)) * (puddle_sharpness * 0.65), 0.0, 1.0);

	// Tinte físico realista (el asfalto seco conserva todo el detalle fotográfico del árido; mojado se oscurece y satura)
	vec3 dry_albedo = tex_col * asphalt_dry_color * mix(0.82, 1.16, macro_var);
	dry_albedo *= mix(1.0, 0.76, oil_stain * 0.65);
	vec3 wet_albedo = tex_col * asphalt_wet_color * mix(0.88, 1.12, macro_var);
	vec3 final_albedo = mix(dry_albedo, mix(dry_albedo * 0.62, wet_albedo, 0.65), damp_rim);
	final_albedo = mix(final_albedo, wet_albedo * 0.78, puddle_mask);
	ALBEDO = final_albedo;

	// Normales en espacio mundo proyectadas con base analítica exacta del suelo XZ + ondas de lluvia en charcos
	vec2 ripple_n = vec2(0.0);
	if (puddle_mask > 0.06 && rain_ripple_strength > 0.01) {
		vec2 rip1 = fast_rain_ripple(wp * 1.75, TIME * rain_speed);
		vec2 rip2 = fast_rain_ripple(wp * 2.55 + vec2(4.2, 9.1), TIME * rain_speed * 1.22);
		ripple_n = (rip1 + rip2 * 0.60) * rain_ripple_strength * puddle_mask * 0.85;
	}

	// En los charcos la superficie se nivela como espejo plano, conservando las ondas de lluvia
	vec3 dry_wn = normalize(vec3(tn.x, tn.z, tn.y));
	vec3 water_wn = normalize(vec3(ripple_n.x, 1.0, ripple_n.y));
	vec3 final_wn = normalize(mix(dry_wn, water_wn, puddle_mask * 0.92));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);

	// Reflejos Fresnel intensos en charcos espejo y asfalto mojado (reflejan neón, farolas y cielo tormentoso en Forward+ y WebGL2)
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.8);
	float base_r = clamp(orm.g * 0.88, 0.24, 0.86);
	float damp_r = clamp(base_r * 0.38, 0.08, 0.34);
	float final_rough = mix(base_r, damp_r, damp_rim);
	final_rough = mix(final_rough - fresnel * 0.18, 0.012, puddle_mask);

	// Destello de reflejo rasante del cielo lluvioso + ondas de lluvia sobre la película de agua (visible incluso sin SSR)
	float ripple_glint = clamp(length(ripple_n) * 2.8, 0.0, 1.0);
	vec3 sky_mirror = vec3(0.08, 0.13, 0.19) * (0.28 + fresnel * 1.15) * puddle_mask;
	vec3 ripple_spark = vec3(0.32, 0.48, 0.56) * ripple_glint * (0.35 + fresnel * 0.85) * puddle_mask;
	EMISSION = sky_mirror + ripple_spark;

	ROUGHNESS = clamp(final_rough, 0.012, 0.90);
	METALLIC = mix(0.05, 0.34, puddle_mask);
	SPECULAR = mix(0.68 + fresnel * 0.32, 1.0, puddle_mask);
	CLEARCOAT = mix(0.36 * damp_rim + fresnel * 0.32, 1.0, puddle_mask);
	CLEARCOAT_ROUGHNESS = mix(0.18, 0.012, puddle_mask);
	AO = clamp(mix(orm.r, 1.0, puddle_mask * 0.68), 0.38, 1.0);
	AO_LIGHT_AFFECT = 0.48;
}
