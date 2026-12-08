shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

uniform float normal_push = 0.0016;
uniform vec3 body_up = vec3(0.0, 1.0, 0.0);

// Zonas corporales generales (xyz = posicion mundial del hueso, w = dano 0..1)
uniform vec4 zone_head = vec4(0.0);
uniform vec4 zone_torso = vec4(0.0);
uniform vec4 zone_larm = vec4(0.0);
uniform vec4 zone_rarm = vec4(0.0);
uniform vec4 zone_lhand = vec4(0.0);
uniform vec4 zone_rhand = vec4(0.0);

// 6 impactos exactos anclados a huesos reales (xyz = punto mundial del golpe, w = severidad 0..1)
uniform vec4 mark_0 = vec4(0.0);
uniform vec4 mark_1 = vec4(0.0);
uniform vec4 mark_2 = vec4(0.0);
uniform vec4 mark_3 = vec4(0.0);
uniform vec4 mark_4 = vec4(0.0);
uniform vec4 mark_5 = vec4(0.0);

varying vec3 v_world_pos;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

// Evalua un impacto puntual: x = hematoma/moreton, y = corte sangrante + hilo de sangre por gravedad
vec2 eval_hit_mark(vec3 wp, vec4 m, float n_coarse, float n_fine) {
	if (m.w <= 0.02) {
		return vec2(0.0);
	}
	vec3 rel = wp - m.xyz;
	float dist = length(rel);
	float rad = mix(0.068, 0.135, m.w);
	float noisy_d = dist + (n_coarse - 0.5) * 0.048 + (n_fine - 0.5) * 0.020;

	// Moreton exterior (purpura-rojizo difuso)
	float bruise = smoothstep(rad, rad * 0.25, noisy_d) * m.w * 0.86;

	// Corte/raspadura central con sangre fresca brillante
	float cut_rad = rad * 0.54;
	float blood = smoothstep(cut_rad, cut_rad * 0.16, noisy_d) * smoothstep(0.18, 0.85, m.w);

	// Hilo organico de sangre escurriendo hacia abajo por gravedad desde el impacto
	float down_dist = dot(-rel, body_up);
	if (down_dist > 0.0 && down_dist < 0.24 * m.w) {
		vec3 perp = rel + body_up * down_dist;
		float lat = length(perp);
		float streak_w = mix(0.022, 0.007, down_dist / max(0.04, 0.24 * m.w));
		float wobble = (n_fine - 0.5) * 0.014;
		float drip = smoothstep(streak_w, streak_w * 0.22, abs(lat + wobble)) * smoothstep(0.24 * m.w, 0.02, down_dist);
		blood = max(blood, drip * smoothstep(0.28, 0.90, m.w) * 0.92);
	}
	return vec2(bruise, blood);
}

// Evalua desgaste/hematomas progresivos por zona corporal
vec2 eval_zone_wear(vec3 wp, vec4 z, float base_rad, float n_coarse, float n_fine) {
	if (z.w <= 0.05) {
		return vec2(0.0);
	}
	float dist = length(wp - z.xyz);
	float noisy_d = dist + (n_coarse - 0.5) * 0.075;
	float mask = smoothstep(base_rad, base_rad * 0.18, noisy_d) * z.w;
	float bruise = mask * smoothstep(0.32, 0.78, n_coarse) * 0.72;
	float blood = mask * smoothstep(0.56, 0.86, n_fine) * smoothstep(0.30, 0.95, z.w) * 0.75;
	return vec2(bruise, blood);
}

void vertex() {
	VERTEX += NORMAL * normal_push;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n_coarse = noise3(v_world_pos * 19.0);
	float n_fine = noise3(v_world_pos * 46.0);

	vec2 acc = vec2(0.0);
	acc = max(acc, eval_hit_mark(v_world_pos, mark_0, n_coarse, n_fine));
	acc = max(acc, eval_hit_mark(v_world_pos, mark_1, n_coarse, n_fine));
	acc = max(acc, eval_hit_mark(v_world_pos, mark_2, n_coarse, n_fine));
	acc = max(acc, eval_hit_mark(v_world_pos, mark_3, n_coarse, n_fine));
	acc = max(acc, eval_hit_mark(v_world_pos, mark_4, n_coarse, n_fine));
	acc = max(acc, eval_hit_mark(v_world_pos, mark_5, n_coarse, n_fine));

	acc = max(acc, eval_zone_wear(v_world_pos, zone_head, 0.18, n_coarse, n_fine));
	acc = max(acc, eval_zone_wear(v_world_pos, zone_torso, 0.28, n_coarse, n_fine));
	acc = max(acc, eval_zone_wear(v_world_pos, zone_larm, 0.18, n_coarse, n_fine));
	acc = max(acc, eval_zone_wear(v_world_pos, zone_rarm, 0.18, n_coarse, n_fine));

	// Nudillos ensangrentados en las manos tras intercambios duros
	if (zone_lhand.w > 0.05) {
		float dl = length(v_world_pos - zone_lhand.xyz) + (n_fine - 0.5) * 0.025;
		float kl = smoothstep(0.11, 0.025, dl) * zone_lhand.w * 0.88;
		acc.y = max(acc.y, kl);
	}
	if (zone_rhand.w > 0.05) {
		float dr = length(v_world_pos - zone_rhand.xyz) + (n_fine - 0.5) * 0.025;
		float kr = smoothstep(0.11, 0.025, dr) * zone_rhand.w * 0.88;
		acc.y = max(acc.y, kr);
	}

	float bruise_w = clamp(acc.x, 0.0, 1.0);
	float blood_w = clamp(acc.y, 0.0, 1.0);
	float total_alpha = clamp(max(bruise_w * 0.72, blood_w * 0.92), 0.0, 0.94);

	if (total_alpha < 0.015) {
		discard;
	}

	// Paleta realista: moretones purpura-vino oscuro vs sangre fresca carmesi humeda
	vec3 bruise_col = mix(vec3(0.20, 0.045, 0.095), vec3(0.32, 0.055, 0.055), n_coarse);
	vec3 blood_col = mix(vec3(0.24, 0.008, 0.009), vec3(0.46, 0.015, 0.014), n_fine);
	float blood_mix = clamp(blood_w / max(0.001, blood_w + bruise_w * 0.45), 0.0, 1.0);

	ALBEDO = mix(bruise_col, blood_col, blood_mix);
	ROUGHNESS = mix(0.66, 0.13, blood_mix);
	SPECULAR = mix(0.28, 0.88, blood_mix);
	METALLIC = 0.02;
	ALPHA = total_alpha;
}
