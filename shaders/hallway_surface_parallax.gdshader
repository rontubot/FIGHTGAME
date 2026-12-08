shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural con Parallax de 2 pasos y reflejos realistas para interiores (Stage 2 Pasillos).
// surface_mode: 0 = Piso de madera/linóleo gastado con reflejos | 1 = Yeso envejecido con humedad | 2 = Zócalo de madera acanalada.
// Optimizado para 60 FPS en WebGL2 (gl_compatibility) y escritorio Forward+.

uniform int surface_mode = 0;
uniform vec3 base_color_a : source_color = vec3(0.16, 0.12, 0.09);
uniform vec3 base_color_b : source_color = vec3(0.10, 0.08, 0.06);
uniform float uv_scale = 1.0;
uniform float parallax_strength : hint_range(0.0, 0.06) = 0.022;
uniform float base_roughness : hint_range(0.08, 0.96) = 0.42;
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

// Altura procedural rápida según el modo arquitectónico (0..1)
float sample_surface_height(vec2 uv) {
	if (surface_mode == 0) {
		// Tablas / losas estrechas de pasillo con biseles suaves
		vec2 st = uv * vec2(4.2, 0.85);
		float col_id = floor(st.x);
		st.y += mod(col_id, 2.0) * 0.43 + hash21(vec2(col_id, 3.1)) * 0.35;
		vec2 f = fract(st);
		float gx = smoothstep(0.0, 0.06, f.x) * smoothstep(0.0, 0.06, 1.0 - f.x);
		float gy = smoothstep(0.0, 0.025, f.y) * smoothstep(0.0, 0.025, 1.0 - f.y);
		float grain = noise2d(vec2(uv.x * 22.0, uv.y * 2.8)) * 0.18;
		return gx * gy * (0.82 + grain);
	} else if (surface_mode == 2) {
		// Zócalo con molduras verticales acanaladas (wainscoting)
		float px = fract(uv.x * 2.2);
		float py = fract(uv.y * 0.85);
		float groove_x = smoothstep(0.04, 0.12, px) * smoothstep(0.04, 0.12, 1.0 - px);
		float trim_y = smoothstep(0.05, 0.13, py) * smoothstep(0.05, 0.13, 1.0 - py);
		float bevel = smoothstep(0.14, 0.22, px) * smoothstep(0.14, 0.22, 1.0 - px);
		return 0.35 + groove_x * trim_y * 0.42 + bevel * trim_y * 0.23;
	} else {
		// Yeso antiguo con micro-relieve y vetas sutiles
		float n1 = noise2d(uv * 2.4);
		float n2 = noise2d(uv * 8.5 + vec2(4.7, 9.2));
		return n1 * 0.65 + n2 * 0.35;
	}
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Proyección triplanar limpia + vector de vista en mundo para Parallax de 2 pasos
	vec3 wn = abs(world_normal);
	vec2 uv_raw;
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 view_uv;
	float view_n;

	if (wn.y > 0.65) {
		uv_raw = world_pos.xz * uv_scale;
		view_uv = view_world.xz;
		view_n = max(0.28, abs(view_world.y));
	} else if (wn.x > 0.5) {
		uv_raw = world_pos.zy * uv_scale;
		view_uv = view_world.zy;
		view_n = max(0.28, abs(view_world.x));
	} else {
		uv_raw = world_pos.xy * uv_scale;
		view_uv = view_world.xy;
		view_n = max(0.28, abs(view_world.z));
	}

	// Parallax Occlusion ligero de 2 pasos (relieve táctil real al girar la cámara)
	vec2 p_dir = (view_uv / view_n) * parallax_strength;
	float h0 = sample_surface_height(uv_raw);
	vec2 uv_p1 = uv_raw - p_dir * (1.0 - h0) * 0.55;
	float h1 = sample_surface_height(uv_p1);
	vec2 uv = uv_raw - p_dir * (1.0 - h1);

	float h_c = sample_surface_height(uv);
	float eps = (surface_mode == 1) ? 0.045 : 0.018;
	float h_x = sample_surface_height(uv + vec2(eps, 0.0));
	float h_y = sample_surface_height(uv + vec2(0.0, eps));
	vec2 n_xy = vec2(h_c - h_x, h_c - h_y) * ((surface_mode == 1) ? 2.6 : 4.2);

	float grime = noise2d(uv * 0.42 + vec2(11.3, 5.1));
	float micro = noise2d(uv * 6.5);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);

	vec3 col = mix(base_color_b, base_color_a, clamp(h_c * 0.72 + micro * 0.28, 0.0, 1.0));
	float rough = base_roughness;
	float spec = 0.52;
	float cc = 0.0;
	float cc_rough = 0.35;

	if (surface_mode == 0) {
		// Piso de corredor: tablas diferenciadas, desgaste central más pulido y reflejos realistas por ángulo Fresnel
		float plank_id = hash21(floor(uv * vec2(4.2, 0.85)));
		col = mix(base_color_b, base_color_a, plank_id * 0.65 + 0.25);
		col *= mix(0.76, 1.10, grime);
		col *= mix(0.55, 1.0, smoothstep(0.15, 0.65, h_c)); // AO en ranuras
		// Centro del pasillo ligeramente más pulido por el paso constante; bordes más polvorientos
		float wear_path = smoothstep(2.2, 0.25, abs(world_pos.x)) * 0.16;
		float scuff = noise2d(uv * 1.9);
		rough = clamp(base_roughness - wear_path + (scuff - 0.5) * 0.22 + (1.0 - h_c) * 0.25, 0.14, 0.85);
		spec = mix(0.50, 0.88, reflection_strength * (0.6 + fresnel * 0.6));
		cc = reflection_strength * (0.34 + fresnel * 0.42) * smoothstep(0.25, 0.75, h_c);
		cc_rough = mix(0.28, 0.12, wear_path * 4.0 + fresnel * 0.4);
	} else if (surface_mode == 2) {
		// Zócalo de madera oscura con vetas y barniz satinado
		float wood_grain = noise2d(vec2(uv.x * 16.0, uv.y * 2.5));
		col = mix(base_color_b, base_color_a, 0.45 + wood_grain * 0.45);
		col *= mix(0.68, 1.06, h_c);
		col *= mix(0.84, 1.04, grime);
		rough = clamp(base_roughness + (1.0 - wood_grain) * 0.14, 0.34, 0.82);
		spec = 0.56;
		cc = reflection_strength * 0.22 * h_c;
		cc_rough = 0.36;
	} else {
		// Pared de yeso envejecido oscuro y opresivo: humedad filtrada, manchas oscuras y tacto rugoso real
		float stain = noise2d(vec2(uv.x * 0.75, uv.y * 0.32));
		float mold = smoothstep(0.56, 0.88, noise2d(uv * 1.45 + vec2(3.4, 8.1)));
		float height_grad = smoothstep(0.0, 3.0, fract(world_pos.y / 3.6) * 3.6);
		col = mix(base_color_b, base_color_a, 0.46 + (grime - 0.5) * 0.55);
		col *= mix(0.72, 1.04, stain);
		col *= mix(1.0, 0.64, mold * 0.72);
		col *= mix(0.74, 1.02, height_grad);
		rough = clamp(base_roughness + (micro - 0.5) * 0.14 - stain * 0.10, 0.52, 0.95);
		spec = 0.36;
	}

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = 0.02;
	SPECULAR = spec;
	CLEARCOAT = cc;
	CLEARCOAT_ROUGHNESS = cc_rough;
	AO = clamp(mix(0.62, 1.0, h_c), 0.5, 1.0);
	AO_LIGHT_AFFECT = 0.45;

	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = (surface_mode == 1) ? 0.58 : 0.95;
}
