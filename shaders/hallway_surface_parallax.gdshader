shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR fotorealista para interiores (Stage 2 Pasillos Daredevil):
// - Texturas PBR 1024x1024 (Albedo + Normal + ORM [R=AO, G=Roughness, B=Height]) + filtrado anisotrópico.
// - surface_mode: 0 = Piso de tablones de roble gastados | 1 = Yeso envejecido con grietas | 2 = Zócalo de madera acanalada.
// - Parallax Occlusion Mapping (POM) de 3 pasos + base tangente triplanar analítica exacta.

uniform int surface_mode = 0;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = true;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.35;

uniform vec3 base_color_a : source_color = vec3(0.82, 0.78, 0.72);
uniform vec3 base_color_b : source_color = vec3(0.55, 0.50, 0.44);
uniform float uv_scale = 0.60;
uniform float parallax_strength : hint_range(0.0, 0.06) = 0.022;
uniform float base_roughness : hint_range(0.08, 0.96) = 0.48;
uniform float reflection_strength : hint_range(0.0, 1.0) = 0.55;

varying vec3 world_pos;
varying vec3 world_normal;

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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n_w = normalize(world_normal);
	vec3 wn = abs(n_w);

	vec2 uv_world_m;
	vec3 T_w;
	vec3 B_w;

	if (wn.y > 0.65) {
		// Piso / techo: las tablas corren a lo largo del pasillo (eje Z -> V)
		uv_world_m = vec2(world_pos.x, world_pos.z);
		T_w = vec3(1.0, 0.0, 0.0);
		B_w = vec3(0.0, 0.0, 1.0);
	} else if (wn.x > 0.5) {
		uv_world_m = vec2(world_pos.z * sign(n_w.x), -world_pos.y);
		T_w = vec3(0.0, 0.0, sign(n_w.x));
		B_w = vec3(0.0, -1.0, 0.0);
	} else {
		uv_world_m = vec2(world_pos.x * sign(n_w.z), -world_pos.y);
		T_w = vec3(sign(n_w.z), 0.0, 0.0);
		B_w = vec3(0.0, -1.0, 0.0);
	}

	vec2 uv_base = uv_world_m * uv_scale;

	// Parallax Occlusion Mapping de 3 pasos en la base tangente exacta
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float v_dot_n = max(0.30, abs(dot(view_world, n_w)));
	vec2 p_dir = vec2(dot(view_world, T_w), dot(view_world, B_w)) / v_dot_n * parallax_strength * uv_scale;

	vec2 uv = uv_base;
	if (use_textures && parallax_strength > 0.001) {
		float h0 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h0) * 0.42;
		float h1 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h1) * 0.74;
		float h2 = texture(orm_tex, uv).b;
		uv = uv_base - p_dir * (1.0 - h2);
	}

	vec3 tex_col = vec3(0.28, 0.25, 0.20);
	vec3 orm = vec3(0.85, base_roughness, 0.5);
	vec3 tn = vec3(0.0, 0.0, 1.0);

	if (use_textures) {
		tex_col = texture(albedo_tex, uv).rgb;
		orm = texture(orm_tex, uv).rgb;
		vec2 n_xy = texture(normal_tex, uv).xy * 2.0 - 1.0;
		n_xy *= normal_strength;
		tn = normalize(vec3(n_xy, sqrt(max(0.05, 1.0 - clamp(dot(n_xy, n_xy), 0.0, 0.95)))));
	}

	// Normal final en espacio vista
	vec3 final_wn = normalize(T_w * tn.x + B_w * tn.y + n_w * tn.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);

	float grime = noise2d(uv_world_m * 0.36 + vec2(11.3, 5.1));
	float stain = noise2d(vec2(uv_world_m.x * 0.62, uv_world_m.y * 0.28));
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);

	vec3 tint = mix(base_color_b, base_color_a, 0.55 + (grime - 0.5) * 0.45);
	vec3 col = tex_col * tint;
	float rough = clamp(mix(base_roughness, orm.g, 0.68), 0.14, 0.96);
	float spec = 0.50;
	float cc = 0.0;
	float cc_rough = 0.34;

	if (surface_mode == 0) {
		// Piso de tablones de madera envejecida: desgaste pulido en el centro del pasillo + reflejos Fresnel naturales
		float wear_path = smoothstep(2.1, 0.25, abs(world_pos.x)) * 0.16;
		float scuff = noise2d(uv_world_m * 1.4);
		col *= mix(0.82, 1.08, grime);
		rough = clamp(orm.g * 0.76 - wear_path + (scuff - 0.5) * 0.16, 0.18, 0.88);
		spec = mix(0.48, 0.86, reflection_strength * (0.55 + fresnel * 0.6));
		cc = reflection_strength * (0.28 + fresnel * 0.38) * smoothstep(0.20, 0.70, orm.b);
		cc_rough = mix(0.32, 0.14, wear_path * 4.0 + fresnel * 0.35);
	} else if (surface_mode == 2) {
		// Zócalo de madera acanalada oscura con barniz satinado viejo y suciedad inferior
		float base_dirt = smoothstep(0.55, 0.0, fract(max(0.0, world_pos.y) / 3.6) * 3.6) * 0.24;
		col *= (1.0 - base_dirt);
		rough = clamp(orm.g * 0.88, 0.34, 0.88);
		spec = 0.54;
		cc = reflection_strength * 0.20 * orm.b;
		cc_rough = 0.36;
	} else {
		// Pared de yeso envejecido: manchas de humedad, moho sutil cerca del techo/zócalo y tacto mate realista
		float mold = smoothstep(0.58, 0.90, noise2d(uv_world_m * 1.1 + vec2(3.4, 8.1)));
		float height_grad = smoothstep(0.0, 2.8, fract(max(0.0, world_pos.y) / 3.6) * 3.6);
		col *= mix(0.80, 1.08, stain);
		col *= mix(1.0, 0.72, mold * 0.65);
		col *= mix(0.80, 1.04, height_grad);
		rough = clamp(max(0.62, orm.g * 1.04) - stain * 0.08, 0.56, 0.96);
		spec = 0.34;
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.02;
	SPECULAR = spec;
	CLEARCOAT = cc;
	CLEARCOAT_ROUGHNESS = cc_rough;
	AO = clamp(orm.r, 0.30, 1.0);
	AO_LIGHT_AFFECT = 0.60;
}
