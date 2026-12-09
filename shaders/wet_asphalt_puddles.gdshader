shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR fotorealista de asfalto / hormigón húmedo con charcos cristalinos transparentes:
// - Texturas PBR 1024x1024 (Albedo + Normal + ORM [R=AO, G=Roughness, B=Height]) + Parallax Occlusion Mapping.
// - Charcos localizados (sin aspecto inundado) con agua 100% transparente (CERO emisión azulada),
//   dejando ver el asfalto real debajo mientras refleja el entorno con nitidez dieléctrica (SSR + ReflectionProbe).
// - Ondas concéntricas de lluvia puramente por normales + 8 ondas interactivas en tiempo real al pisar o caer en charcos.
// - Compatible 100% con Forward+ (Desktop) y gl_compatibility (WebGL2).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
uniform float texture_scale = 0.38;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.40;

uniform vec3 asphalt_dry_color : source_color = vec3(0.64, 0.67, 0.72);
uniform vec3 asphalt_wet_color : source_color = vec3(0.24, 0.26, 0.29);
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.35;
uniform float puddle_sharpness : hint_range(1.0, 14.0) = 8.2;
uniform float rain_ripple_strength : hint_range(0.0, 1.0) = 0.42;
uniform float rain_speed : hint_range(0.5, 6.0) = 2.75;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.022;

// 8 ondas interactivas activas por pisadas, carreras y caídas en charcos:
// xy = posición mundial (x, z), z = progreso normalizado (0..1), w = intensidad (0..1.5)
uniform vec4 foot_ripple_0 = vec4(0.0);
uniform vec4 foot_ripple_1 = vec4(0.0);
uniform vec4 foot_ripple_2 = vec4(0.0);
uniform vec4 foot_ripple_3 = vec4(0.0);
uniform vec4 foot_ripple_4 = vec4(0.0);
uniform vec4 foot_ripple_5 = vec4(0.0);
uniform vec4 foot_ripple_6 = vec4(0.0);
uniform vec4 foot_ripple_7 = vec4(0.0);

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

// Ondas concéntricas sutiles de gotas de lluvia (solo alteran la normal del agua cristalina)
vec2 fast_rain_ripple(vec2 uv, float t) {
	vec2 cell = floor(uv);
	vec2 local = fract(uv) - 0.5;
	float rnd = hash21(cell);
	vec2 center = (vec2(rnd, fract(rnd * 37.2)) - 0.5) * 0.44;
	vec2 diff = local - center;
	float d = length(diff);
	float phase = fract(t * 0.54 + rnd * 6.2831);
	float radius = phase * 0.44;
	float delta = abs(d - radius);
	float env = max(0.0, 1.0 - delta * 17.0) * (1.0 - phase);
	float ring = env * env * sin((d - radius) * 52.0);
	return (diff / (d + 0.001)) * ring;
}

// Onda circular interactiva real al pisar un charco (deforma el reflejo en 2-3 crestas concéntricas expansivas)
vec2 eval_foot_ripple(vec2 wp, vec4 fr) {
	if (fr.w <= 0.01 || fr.z >= 1.0) {
		return vec2(0.0);
	}
	vec2 diff = wp - fr.xy;
	float d = length(diff);
	float max_r = mix(0.68, 1.28, clamp(fr.w * 0.72, 0.0, 1.0));
	if (d > max_r + 0.25) {
		return vec2(0.0);
	}
	float t = clamp(fr.z, 0.0, 1.0);
	float lead_r = mix(0.05, max_r, sqrt(t));
	float packet_w = mix(0.11, 0.22, t);
	float dist_to_front = d - lead_r;
	// Paquete de ondas concéntricas con 2-3 crestas detrás del frente principal
	float behind_mask = smoothstep(0.09, -0.02, dist_to_front) * smoothstep(-packet_w * 2.1, -0.02, dist_to_front);
	float env = exp(-pow(dist_to_front / packet_w, 2.0)) * behind_mask;
	float fade = smoothstep(0.0, 0.06, t) * pow(1.0 - t, 1.28);
	float wave = cos(dist_to_front * 34.0) * env * fade * fr.w;
	return (diff / (d + 0.002)) * wave;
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

	vec3 tex_col = vec3(0.20, 0.21, 0.22);
	vec3 orm = vec3(0.85, 0.74, 0.5);
	vec3 tn = vec3(0.0, 0.0, 1.0);

	if (use_textures) {
		tex_col = texture(albedo_tex, uv).rgb;
		orm = texture(orm_tex, uv).rgb;
		vec2 n_xy = texture(normal_tex, uv).xy * 2.0 - 1.0;
		n_xy *= normal_strength;
		tn = normalize(vec3(n_xy, sqrt(max(0.05, 1.0 - clamp(dot(n_xy, n_xy), 0.0, 0.95)))));
	}

	// Charcos orgánicos localizados en depresiones reales del pavimento (sin cubrir ni inundar toda la calle)
	float macro_var = fbm2(wp * 0.22 + vec2(3.1, 8.7));
	float oil_stain = smoothstep(0.68, 0.90, noise2d(wp * 0.46 + vec2(17.2, 4.5)));
	float puddle_noise = fbm2(wp * 0.28 + vec2(1.4, -2.6));

	float puddle_raw = puddle_noise + (0.5 - orm.b) * 0.36;
	float puddle_mask = clamp((puddle_raw - (1.0 - puddle_coverage)) * puddle_sharpness, 0.0, 1.0);
	float damp_rim = clamp((puddle_raw - (0.88 - puddle_coverage)) * (puddle_sharpness * 0.55), 0.0, 1.0);

	// Agua cristalina transparente: NO añade color azul ni opacidad lechosa; solo oscurece físicamente el asfalto mojado visible debajo
	vec3 dry_albedo = tex_col * asphalt_dry_color * mix(0.84, 1.14, macro_var);
	dry_albedo *= mix(1.0, 0.78, oil_stain * 0.55);
	vec3 wet_albedo = tex_col * asphalt_wet_color * mix(0.88, 1.12, macro_var);
	vec3 final_albedo = mix(dry_albedo, mix(dry_albedo * 0.68, wet_albedo, 0.60), damp_rim);
	final_albedo = mix(final_albedo, wet_albedo * 0.76, puddle_mask);

	// Ondas de lluvia sutiles + ondas interactivas por pisadas deformando la normal del espejo de agua
	vec2 rain_n = vec2(0.0);
	if (puddle_mask > 0.05 && rain_ripple_strength > 0.01) {
		vec2 rip1 = fast_rain_ripple(wp * 1.65, TIME * rain_speed);
		vec2 rip2 = fast_rain_ripple(wp * 2.45 + vec2(4.2, 9.1), TIME * rain_speed * 1.18);
		rain_n = (rip1 + rip2 * 0.52) * rain_ripple_strength * puddle_mask * 0.52;
	}

	vec2 foot_n = vec2(0.0);
	float water_presence = max(puddle_mask, damp_rim * 0.48);
	if (water_presence > 0.04) {
		foot_n += eval_foot_ripple(wp_base, foot_ripple_0);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_1);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_2);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_3);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_4);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_5);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_6);
		foot_n += eval_foot_ripple(wp_base, foot_ripple_7);
		foot_n *= water_presence * 0.78;
	}

	vec2 total_water_n = rain_n + foot_n;

	// Superficie plana de agua cristalina en los charcos con perturbación óptica exacta de las ondas
	vec3 dry_wn = normalize(vec3(tn.x, tn.z, tn.y));
	vec3 water_wn = normalize(vec3(total_water_n.x, 1.0, total_water_n.y));
	vec3 final_wn = normalize(mix(dry_wn, water_wn, clamp(puddle_mask * 0.96 + clamp(length(foot_n), 0.0, 0.35), 0.0, 1.0)));
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);

	// Reflejo cristalino dieléctrico real (CERO emisión azulada, CERO aspecto metálico pintado):
	// Refleja con nitidez luces, neón, edificios y siluetas vía SSR + ReflectionProbe manteniendo el asfalto visible debajo
	float ndotv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 4.0);
	float base_r = clamp(orm.g * 0.92, 0.34, 0.90);
	float damp_r = clamp(base_r * 0.42, 0.14, 0.42);
	float final_rough = mix(base_r, damp_r, damp_rim);
	final_rough = mix(final_rough - fresnel * 0.12, 0.012, puddle_mask);

	// Sutil refracción en la cresta de las ondas al pisar para que se sienta viva incluso en sombra
	float foot_crest = clamp(length(foot_n) * 1.45, 0.0, 1.0);
	ALBEDO = final_albedo + vec3(0.06, 0.07, 0.08) * foot_crest * water_presence;
	ROUGHNESS = clamp(final_rough, 0.010, 0.92);
	METALLIC = mix(0.02, 0.06, puddle_mask);
	SPECULAR = mix(0.55 + fresnel * 0.35, 1.0, puddle_mask);
	CLEARCOAT = mix(0.24 * damp_rim + fresnel * 0.22, 1.0, puddle_mask);
	CLEARCOAT_ROUGHNESS = mix(0.22, 0.010, puddle_mask);
	AO = clamp(mix(orm.r, 1.0, puddle_mask * 0.45), 0.38, 1.0);
	AO_LIGHT_AFFECT = 0.55;
}
