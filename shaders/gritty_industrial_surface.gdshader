shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural oscuro y desgastado con Parallax de 2 pasos para objetos y arquitectura urbana.
// surface_mode:
//   0 = Acero corrugado / Contenedores marítimos (nervaduras, óxido escurriendo, pintura desconchada)
//   1 = Madera gastada / Cajas de carga / Puertas viejas (vetas oscuras, tablones, manchas de mugre)
//   2 = Hierro fundido / Metal oxidado / Radiadores / Contenedores basura (óxido, aceite, martillado)
//   3 = Concreto industrial húmedo / Escaleras / Muelles (poros, juntas, manchas de aceite y humedad)

uniform int surface_mode = 0;
uniform vec3 base_color : source_color = vec3(0.16, 0.12, 0.10);
uniform vec3 wear_color : source_color = vec3(0.11, 0.055, 0.032);
uniform float uv_scale = 1.0;
uniform float rust_grime : hint_range(0.0, 1.0) = 0.62;
uniform float wetness : hint_range(0.0, 1.0) = 0.38;
uniform float base_roughness : hint_range(0.12, 0.96) = 0.62;
uniform float base_metallic : hint_range(0.0, 1.0) = 0.35;
uniform float parallax_depth : hint_range(0.0, 0.05) = 0.018;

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

float sample_h(vec2 uv) {
	if (surface_mode == 0) {
		// Acero corrugado vertical (contenedores marítimos / persianas)
		float rib = 0.5 + 0.5 * sin(uv.x * 26.0);
		float rib_shape = smoothstep(0.18, 0.82, rib);
		float seam_y = smoothstep(0.0, 0.04, fract(uv.y * 0.45)) * smoothstep(0.0, 0.04, 1.0 - fract(uv.y * 0.45));
		return (0.28 + rib_shape * 0.62) * (0.75 + 0.25 * seam_y);
	} else if (surface_mode == 1) {
		// Tablones de madera vieja (cajas / puertas)
		float plank = fract(uv.y * 3.2);
		float seam = smoothstep(0.0, 0.07, plank) * smoothstep(0.0, 0.07, 1.0 - plank);
		float grain = noise2d(vec2(uv.x * 3.5, uv.y * 24.0));
		return seam * (0.68 + grain * 0.32);
	} else if (surface_mode == 2) {
		// Hierro fundido / acero martillado con corrosión
		float pits = noise2d(uv * 11.0);
		float patches = noise2d(uv * 2.6 + vec2(3.1, 7.4));
		return 0.45 + pits * 0.30 + patches * 0.25;
	} else {
		// Concreto oscuro agrietado con juntas
		float grid_x = smoothstep(0.0, 0.025, fract(uv.x * 0.45)) * smoothstep(0.0, 0.025, 1.0 - fract(uv.x * 0.45));
		float grid_y = smoothstep(0.0, 0.025, fract(uv.y * 0.45)) * smoothstep(0.0, 0.025, 1.0 - fract(uv.y * 0.45));
		float grit = noise2d(uv * 10.5);
		return (0.55 + grit * 0.45) * (0.72 + 0.28 * grid_x * grid_y);
	}
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wn = abs(world_normal);
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 uv_raw;
	vec2 view_uv;
	float view_n;

	if (wn.y > 0.65) {
		uv_raw = world_pos.xz * uv_scale;
		view_uv = view_world.xz;
		view_n = max(0.30, abs(view_world.y));
	} else if (wn.x > 0.5) {
		uv_raw = world_pos.zy * uv_scale;
		view_uv = view_world.zy;
		view_n = max(0.30, abs(view_world.x));
	} else {
		uv_raw = world_pos.xy * uv_scale;
		view_uv = view_world.xy;
		view_n = max(0.30, abs(view_world.z));
	}

	// Parallax ligero de 2 pasos
	vec2 p_dir = (view_uv / view_n) * parallax_depth;
	float h0 = sample_h(uv_raw);
	vec2 uv1 = uv_raw - p_dir * (1.0 - h0) * 0.52;
	float h1 = sample_h(uv1);
	vec2 uv = uv_raw - p_dir * (1.0 - h1);

	float hc = sample_h(uv);
	float eps = 0.022;
	float hx = sample_h(uv + vec2(eps, 0.0));
	float hy = sample_h(uv + vec2(0.0, eps));
	vec2 n_xy = vec2(hc - hx, hc - hy) * 4.2;

	float macro_grime = noise2d(uv * 0.68 + vec2(5.2, 2.7));
	float streak = noise2d(vec2(uv.x * 3.8, uv.y * 0.55));
	float micro = noise2d(uv * 13.0);
	float wear_mask = clamp((macro_grime * 0.65 + streak * 0.55 - (1.0 - rust_grime)) * 2.1, 0.0, 1.0);
	float bottom_dirt = smoothstep(0.95, 0.0, fract(max(0.0, world_pos.y) / 3.6) * 3.6) * 0.35 * rust_grime;

	vec3 col = base_color * mix(0.72, 1.12, micro * 0.55 + hc * 0.45);
	col = mix(col, wear_color, clamp(wear_mask * 0.85, 0.0, 0.88));
	col *= (1.0 - bottom_dirt);
	col *= mix(1.0, 0.62, wetness * 0.65);

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);
	float rough = clamp(mix(base_roughness, min(0.95, base_roughness + 0.22), wear_mask) - wetness * 0.28 - fresnel * 0.08 * wetness, 0.14, 0.96);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = clamp(base_metallic * (1.0 - wear_mask * 0.65), 0.0, 0.92);
	SPECULAR = mix(0.42, 0.82, wetness);
	CLEARCOAT = wetness * (0.42 + fresnel * 0.32) * (1.0 - wear_mask * 0.5);
	CLEARCOAT_ROUGHNESS = mix(0.32, 0.12, wetness);
	AO = clamp(mix(0.48, 1.0, hc), 0.42, 1.0);
	AO_LIGHT_AFFECT = 0.50;

	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = (surface_mode == 0) ? 1.15 : 0.90;
}
