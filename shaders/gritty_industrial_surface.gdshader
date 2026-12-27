shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR fotorealista oscuro y desgastado con textura opcional + Parallax y base tangente triplanar exacta.
// surface_mode:
//   0 = Acero corrugado / Contenedores marítimos (nervaduras nítidas, óxido escurriendo, metal real)
//   1 = Madera gastada / Cajas de carga / Puertas viejas (textura PBR real de madera + suciedad)
//   2 = Hierro fundido / Metal oxidado / Radiadores / Contenedores basura (corrosión y aceite)
//   3 = Concreto industrial húmedo / Escaleras / Muelles / Pilares (textura PBR real de concreto)

#include "res://shaders/lib/surface_common.gdshaderinc"
#include "res://shaders/lib/caustics.gdshaderinc"

uniform int surface_mode = 0;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_textures = false;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.35;

uniform vec3 base_color : source_color = vec3(0.45, 0.42, 0.40);
uniform vec3 wear_color : source_color = vec3(0.18, 0.09, 0.05);
uniform float uv_scale = 0.55;
uniform float rust_grime : hint_range(0.0, 1.0) = 0.62;
uniform float wetness : hint_range(0.0, 1.0) = 0.38;
uniform float base_roughness : hint_range(0.12, 0.96) = 0.62;
uniform float base_metallic : hint_range(0.0, 1.0) = 0.35;
uniform float parallax_depth : hint_range(0.0, 0.05) = 0.018;

varying vec3 world_pos;
varying vec3 world_normal;

float sample_proc_h(vec2 uv) {
	if (surface_mode == 0) {
		float rib = 0.5 + 0.5 * sin(uv.x * 26.0);
		float rib_shape = smoothstep(0.16, 0.84, rib);
		float seam_y = smoothstep(0.0, 0.04, fract(uv.y * 0.45)) * smoothstep(0.0, 0.04, 1.0 - fract(uv.y * 0.45));
		return (0.24 + rib_shape * 0.66) * (0.76 + 0.24 * seam_y);
	} else if (surface_mode == 1) {
		float plank = fract(uv.y * 3.2);
		float seam = smoothstep(0.0, 0.07, plank) * smoothstep(0.0, 0.07, 1.0 - plank);
		float grain = noise2d(vec2(uv.x * 3.5, uv.y * 24.0));
		return seam * (0.68 + grain * 0.32);
	} else if (surface_mode == 2) {
		float pits = noise2d(uv * 14.0);
		float patches = noise2d(uv * 3.1 + vec2(3.1, 7.4));
		return 0.44 + pits * 0.32 + patches * 0.24;
	} else {
		float grid_x = smoothstep(0.0, 0.025, fract(uv.x * 0.45)) * smoothstep(0.0, 0.025, 1.0 - fract(uv.x * 0.45));
		float grid_y = smoothstep(0.0, 0.025, fract(uv.y * 0.45)) * smoothstep(0.0, 0.025, 1.0 - fract(uv.y * 0.45));
		float grit = noise2d(uv * 14.5);
		return (0.55 + grit * 0.45) * (0.74 + 0.26 * grid_x * grid_y);
	}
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

	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float v_dot_n = max(0.30, abs(dot(view_world, n_w)));
	vec2 p_dir = vec2(dot(view_world, T_w), dot(view_world, B_w)) / v_dot_n * parallax_depth * uv_scale * sf_parallax_fade(orm_tex, uv_base);

	vec2 uv = uv_base;
	vec3 tex_col = vec3(1.0);
	vec3 orm = vec3(0.85, base_roughness, 0.5);
	vec3 tn = vec3(0.0, 0.0, 1.0);
	float n_var = 0.0;

	if (use_textures) {
		if (parallax_depth > 0.001) {
			float h0 = texture(orm_tex, uv).b;
			uv = uv_base - p_dir * (1.0 - h0) * 0.45;
			float h1 = texture(orm_tex, uv).b;
			uv = uv_base - p_dir * (1.0 - h1);
		}
		tex_col = texture(albedo_tex, uv).rgb;
		orm = texture(orm_tex, uv).rgb;
		tn = sf_sample_normal(normal_tex, uv, normal_strength, n_var);
	} else {
		float h0 = sample_proc_h(uv_base);
		uv = uv_base - p_dir * (1.0 - h0);
		float hc = sample_proc_h(uv);
		float eps = 0.018;
		float hx = sample_proc_h(uv + vec2(eps, 0.0));
		float hy = sample_proc_h(uv + vec2(0.0, eps));
		float proc_fade = sf_wave_fade(max(length(dFdx(uv)), length(dFdy(uv))) * 26.0);
		vec2 n_xy = vec2(hc - hx, hc - hy) * 4.4 * proc_fade;
		n_var = 0.08 * (1.0 - proc_fade);
		tn = normalize(vec3(n_xy, 1.0));
		orm = vec3(clamp(0.48 + hc * 0.52, 0.40, 1.0), base_roughness, hc);
	}

	// Si es contenedor corrugado (mode 0) CON textura PBR de detalle encima, sumar nervaduras metálicas
	if (surface_mode == 0 && use_textures) {
		float rib_phase = uv_world_m.x * 22.0;
		float rib_fade = sf_wave_fade(rib_phase);
		float rib_h = mix(0.5, smoothstep(0.18, 0.82, 0.5 + 0.5 * sin(rib_phase)), rib_fade);
		float rib_dx = -cos(rib_phase) * 0.72 * rib_fade;
		n_var += 0.10 * (1.0 - rib_fade);
		tn = normalize(vec3(tn.x + rib_dx, tn.y, tn.z));
		orm.r *= mix(0.68, 1.0, rib_h);
	}

	tn = normalize(vec3(tn.xy + sf_detail_slope(uv_world_m, 130.0) * 0.28, tn.z));
	vec3 final_wn = normalize(T_w * tn.x + B_w * tn.y + n_w * tn.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);

	float macro_grime = sf_fbm(uv_world_m * 0.52 + vec2(5.2, 2.7));
	float streak = noise2d(vec2(uv_world_m.x * 3.2, uv_world_m.y * 0.48));
	float wear_mask = clamp((macro_grime * 0.65 + streak * 0.55 - (1.0 - rust_grime)) * 1.9, 0.0, 1.0);
	float bottom_dirt = smoothstep(0.95, 0.0, fract(max(0.0, world_pos.y) / 3.6) * 3.6) * 0.30 * rust_grime;

	vec3 col = use_textures ? (tex_col * base_color * mix(0.84, 1.12, macro_grime)) : (base_color * mix(0.75, 1.12, orm.b));
	col = mix(col, wear_color, clamp(wear_mask * 0.68, 0.0, 0.75));
	col *= (1.0 - bottom_dirt);
	col *= mix(1.0, 0.68, wetness * 0.55);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);
	float r_src = use_textures ? mix(base_roughness, orm.g, 0.65) : base_roughness;
	float rough = clamp(mix(r_src, min(0.95, r_src + 0.18), wear_mask) - wetness * 0.26 - fresnel * 0.08 * wetness, 0.14, 0.96);

	ALBEDO = col;
	rough = clamp(rough + (sf_fbm(uv_world_m * 1.9 + vec2(8.6, 3.3)) - 0.5) * 0.20, 0.14, 0.96);
	ROUGHNESS = sf_filter_roughness(rough, final_wn, n_var);
	METALLIC = clamp(base_metallic * (1.0 - wear_mask * 0.58), 0.0, 0.92);
	SPECULAR = mix(0.44, 1.0, wetness);
	// Sin CLEARCOAT: el motor le da un brillo casi de espejo que no se puede filtrar y parpadea sobre el relieve
	AO = clamp(orm.r, 0.32, 1.0);
	AO_LIGHT_AFFECT = 0.55;
	EMISSION = (ALBEDO + 0.05) * sf_caustics(world_pos, n_w, uv_world_m); // + película de agua
}
