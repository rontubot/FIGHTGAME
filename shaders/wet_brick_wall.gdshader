shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR fotorealista de muro de ladrillo urbano húmedo con:
// - Texturas PBR 1024x1024 (Albedo + Normal + ORM [R=AO, G=Roughness, B=Height]) + filtrado anisotrópico.
// - Parallax Occlusion Mapping (POM) de 3 pasos sobre mortero real.
// - Base tangente triplanar analítica exacta para que cualquier muro X/Z reciba luz y relieve 3D nítido.
// - Regueros animados de lluvia, humedad ascendente y variación anti-tiling.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
uniform float texture_scale = 0.72;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.45;

uniform vec3 wall_tint : source_color = vec3(0.86, 0.80, 0.78);
uniform float wetness : hint_range(0.0, 1.0) = 0.68;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.028;

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n_w = normalize(world_normal);
	bool is_x_wall = abs(n_w.x) > 0.5;

	// Coordenadas mundo U (horizontal) y V (vertical hacia abajo para coincidir exactamente con la imagen y el normal map)
	vec2 uv_world_m = is_x_wall ? vec2(world_pos.z * sign(n_w.x), -world_pos.y) : vec2(world_pos.x * sign(n_w.z), -world_pos.y);
	vec2 uv_base = uv_world_m * texture_scale;

	// Base ortonormal exacta en espacio mundo (T = +U, B = +V = abajo, N = normal del muro)
	vec3 T_w = is_x_wall ? vec3(0.0, 0.0, sign(n_w.x)) : vec3(sign(n_w.z), 0.0, 0.0);
	vec3 B_w = vec3(0.0, -1.0, 0.0);

	// Parallax Occlusion Mapping de 3 pasos proyectado en la base tangente exacta del muro
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float v_dot_n = max(0.32, abs(dot(view_world, n_w)));
	vec2 p_dir = vec2(dot(view_world, T_w), dot(view_world, B_w)) / v_dot_n * parallax_depth * texture_scale;

	vec2 uv = uv_base;
	if (use_textures && parallax_depth > 0.001) {
		float h0 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h0) * 0.42;
		float h1 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h1) * 0.74;
		float h2 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h2);
	}

	vec3 tex_col = vec3(0.24, 0.14, 0.12);
	vec3 orm = vec3(0.85, 0.82, 0.5);
	vec3 tn = vec3(0.0, 0.0, 1.0);

	if (use_textures) {
		tex_col = texture(albedo_tex, uv).rgb;
		orm = texture(orm_tex, uv).rgb;
		vec2 n_xy = texture(normal_tex, uv).xy * 2.0 - 1.0;
		n_xy *= normal_strength;
		tn = normalize(vec3(n_xy, sqrt(max(0.05, 1.0 - clamp(dot(n_xy, n_xy), 0.0, 0.95)))));
	}

	// Variación macro anti-tiling: hollín, manchas de humedad ascendente y regueros animados de lluvia
	float macro_grime = noise2d(uv_world_m * 0.34 + vec2(4.2, 1.7));
	float soot_bands = noise2d(vec2(uv_world_m.x * 0.55, uv_world_m.y * 0.18));
	float rain_streak = noise2d(vec2(uv_world_m.x * 4.2, uv_world_m.y * 0.45 + TIME * 0.22));
	float drip_gloss = smoothstep(0.56, 0.88, rain_streak) * wetness;
	float base_damp = smoothstep(2.1, 0.0, max(0.0, world_pos.y)) * 0.42 * wetness;
	float wet_zone = clamp(wetness * 0.52 + drip_gloss * 0.55 + base_damp, 0.0, 1.0);

	vec3 col = tex_col * wall_tint;
	col *= mix(0.76, 1.14, macro_grime * 0.65 + soot_bands * 0.35);
	col *= mix(1.0, 0.64, wet_zone);
	ALBEDO = col;

	// Normal 3D final en espacio vista (conserva el bisel de cada ladrillo + gotas deslizándose)
	tn.y -= drip_gloss * 0.14;
	vec3 final_wn = normalize(T_w * tn.x + B_w * tn.y + n_w * tn.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);
	float base_r = clamp(orm.g, 0.52, 0.96);
	ROUGHNESS = clamp(mix(base_r, 0.22, wet_zone * smoothstep(0.25, 0.65, orm.b)) - drip_gloss * 0.14 - fresnel * 0.08 * wetness, 0.12, 0.95);
	METALLIC = 0.02;
	SPECULAR = mix(0.38, 0.84, wet_zone);
	CLEARCOAT = clamp(wet_zone * 0.46 * smoothstep(0.25, 0.65, orm.b) + drip_gloss * 0.40, 0.0, 0.88);
	CLEARCOAT_ROUGHNESS = mix(0.32, 0.09, drip_gloss);
	AO = clamp(orm.r, 0.28, 1.0);
	AO_LIGHT_AFFECT = 0.62;
}
