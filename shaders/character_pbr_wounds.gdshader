shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/lib/surface_common.gdshaderinc"
#include "res://shaders/lib/character_rim.gdshaderinc"

// Shader PBR unificado de personaje (1 sola pasada, cero next_pass flotante, cero deslizamiento):
// - Conserva el Albedo, Normal, Roughness y Metallic originales del modelo (.glb).
// - Todas las heridas, moretones, chorreos y manchas empapadas en tela se evalúan en
//   COORDENADAS INMUTABLES DE POSE DE REPOSO (horneadas en COLOR.rgb) + UV de la tela,
//   por lo que quedan 100% soldadas a cada triángulo de piel y ropa sin moverse jamás respecto al modelo.
// - Diferencia piel expuesta (COLOR.a = 0) de ropa de manga larga/pantalón (COLOR.a = 1) para simular
//   absorción capilar y tela oscurecida/empapada de sangre húmeda respetando pliegues y costuras.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = true;
uniform vec4 albedo_color : source_color = vec4(1.0);

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_tex = true;
uniform float normal_scale = 1.0;

uniform sampler2D roughness_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_roughness_tex = true;
uniform vec4 roughness_channel_mask = vec4(0.0, 1.0, 0.0, 0.0);

uniform sampler2D metallic_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_metallic_tex = false;
uniform vec4 metallic_channel_mask = vec4(0.0, 0.0, 1.0, 0.0);

uniform float base_roughness = 0.72;
uniform float base_metallic = 0.0;
uniform float base_specular = 0.44;
uniform float rain_wetness = 0.0;

// Tipo de superficie: 1 = piel, 0 = tela/cuero/calzado, -1 = malla única (se decide por el tono de la textura)
uniform float skin_mode = -1.0;
uniform vec2 cloth_roughness = vec2(0.72, 0.95);
uniform float weave_strength = 0.5;
uniform float sss_strength : hint_range(0.0, 2.0) = 0.38;

// Caja de pose de reposo en metros (Y-up) para decodificar COLOR.rgb con máxima precisión
uniform vec3 rest_bounds_min = vec3(-0.95, -0.05, -0.30);
uniform vec3 rest_bounds_size = vec3(1.90, 1.90, 0.60);

// Zonas corporales en espacio de pose de reposo (xyz = centro del hueso en reposo, w = daño/sangre 0..1)
uniform vec4 zone_head = vec4(0.0);
uniform vec4 zone_torso = vec4(0.0);
uniform vec4 zone_larm = vec4(0.0);
uniform vec4 zone_rarm = vec4(0.0);
uniform vec4 zone_lhand = vec4(0.0);
uniform vec4 zone_rhand = vec4(0.0);
uniform vec4 zone_legs = vec4(0.0);

// 8 impactos exactos anclados en pose de reposo (xyz = punto exacto de impacto en reposo, w = severidad 0..1)
uniform vec4 mark_0 = vec4(0.0);
uniform vec4 mark_1 = vec4(0.0);
uniform vec4 mark_2 = vec4(0.0);
uniform vec4 mark_3 = vec4(0.0);
uniform vec4 mark_4 = vec4(0.0);
uniform vec4 mark_5 = vec4(0.0);
uniform vec4 mark_6 = vec4(0.0);
uniform vec4 mark_7 = vec4(0.0);

varying vec3 v_rest_pos;
varying float v_is_cloth;

// Tono de piel (de claro a oscuro): rojo > verde > azul con saturación moderada. Descarta telas grises, rojas y frías
float skin_tone(vec3 c) {
	float gr = c.g / max(c.r, 0.001);
	float bg = c.b / max(c.g, 0.001);
	return smoothstep(0.26, 0.36, gr) * (1.0 - smoothstep(0.80, 0.90, gr)) * smoothstep(0.22, 0.34, bg)
		* (1.0 - smoothstep(0.88, 0.97, bg)) * smoothstep(0.02, 0.05, c.r);
}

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

// Evalúa un impacto exacto en pose de reposo:
// x = hematoma (piel) o halo capilar húmedo (tela), y = sangre fresca (piel) o núcleo empapado (tela)
vec2 eval_hit_mark(vec3 rp, vec4 m, float is_cloth, float n_coarse, float n_fine, float n_weave) {
	if (m.w <= 0.02) {
		return vec2(0.0);
	}
	vec3 rel = rp - m.xyz;
	float dist = length(rel);

	if (is_cloth > 0.45) {
		// En ropa de manga larga/pantalón la sangre se extiende por absorción capilar siguiendo el tejido
		float wick_rad = mix(0.135, 0.275, m.w);
		float soak_rad = wick_rad * 0.62;
		float edge_warp = (n_coarse - 0.5) * 0.095 + (n_fine - 0.5) * 0.042 + (n_weave - 0.5) * 0.022;
		float noisy_d = dist + edge_warp;

		float wick = smoothstep(wick_rad, wick_rad * 0.28, noisy_d) * m.w * 0.94;
		float soak = smoothstep(soak_rad, soak_rad * 0.16, noisy_d) * smoothstep(0.14, 0.80, m.w);

		// Escurrimiento y empapado por gravedad: hacia -Y en torso/espalda/pantalón, y a lo largo de la manga hacia la muñeca
		bool on_sleeve = abs(m.x) >= 0.22 && m.y > 1.04;
		if (on_sleeve) {
			float sx = sign(m.x);
			float along = (rp.x - m.x) * sx; // hacia el puño de la manga
			float max_run = 0.28 * m.w;
			if (along > -0.05 && along < max_run) {
				float radial = length(vec2(rp.y - m.y, rp.z - m.z));
				float sleeve_w = mix(0.105, 0.055, clamp(along / max(0.06, max_run), 0.0, 1.0));
				float run_m = smoothstep(sleeve_w, sleeve_w * 0.22, radial + (n_fine - 0.5) * 0.032)
					* smoothstep(max_run, 0.02, along) * smoothstep(-0.05, 0.02, along);
				wick = max(wick, run_m * m.w * 0.88);
				soak = max(soak, run_m * smoothstep(0.24, 0.85, m.w) * 0.82);
			}
		} else {
			float down_dist = m.y - rp.y;
			float max_drop = 0.34 * m.w;
			if (down_dist > 0.0 && down_dist < max_drop) {
				float lat = length(vec2(rp.x - m.x, rp.z - m.z));
				float drop_w = mix(0.088, 0.028, down_dist / max(0.06, max_drop));
				float wobble = (n_coarse - 0.5) * 0.040 + (n_fine - 0.5) * 0.018;
				float run_m = smoothstep(drop_w, drop_w * 0.20, lat + wobble) * smoothstep(max_drop, 0.02, down_dist);
				wick = max(wick, run_m * m.w * 0.90);
				soak = max(soak, run_m * smoothstep(0.25, 0.86, m.w) * 0.86);
			}
		}
		return vec2(wick, soak);
	} else {
		// En piel expuesta (rostro, cuello, manos): moretón violáceo + corte sangrante + hilo fino de sangre
		float rad = mix(0.055, 0.115, m.w);
		float noisy_d = dist + (n_coarse - 0.5) * 0.038 + (n_fine - 0.5) * 0.016;
		float bruise = smoothstep(rad, rad * 0.22, noisy_d) * m.w * 0.84;
		float cut_rad = rad * 0.52;
		float blood = smoothstep(cut_rad, cut_rad * 0.15, noisy_d) * smoothstep(0.18, 0.85, m.w);

		float down_dist = m.y - rp.y;
		float max_drip = 0.20 * m.w;
		if (down_dist > 0.0 && down_dist < max_drip) {
			float lat = length(vec2(rp.x - m.x, rp.z - m.z));
			float streak_w = mix(0.016, 0.005, down_dist / max(0.04, max_drip));
			float wobble = (n_fine - 0.5) * 0.012;
			float drip = smoothstep(streak_w, streak_w * 0.20, abs(lat + wobble)) * smoothstep(max_drip, 0.015, down_dist);
			blood = max(blood, drip * smoothstep(0.26, 0.88, m.w) * 0.92);
		}
		return vec2(bruise, blood);
	}
}

// Evalúa desgaste/empapado progresivo por zona corporal en pose de reposo
vec2 eval_zone_wear(vec3 rp, vec4 z, float base_rad, float is_cloth, float n_coarse, float n_fine, float n_weave) {
	if (z.w <= 0.05) {
		return vec2(0.0);
	}
	float rad = is_cloth > 0.45 ? base_rad * 1.48 : base_rad;
	float dist = length(rp - z.xyz);
	float noisy_d = dist + (n_coarse - 0.5) * (is_cloth > 0.45 ? 0.12 : 0.065) + (n_weave - 0.5) * 0.025;
	float mask = smoothstep(rad, rad * 0.18, noisy_d) * z.w;
	if (is_cloth > 0.45) {
		float wick = mask * smoothstep(0.24, 0.72, n_coarse * 0.75 + n_weave * 0.25) * 0.92;
		float soak = mask * smoothstep(0.36, 0.78, n_coarse * 0.55 + n_fine * 0.45) * smoothstep(0.18, 0.90, z.w) * 0.94;
		return vec2(wick, soak);
	}
	float bruise = mask * smoothstep(0.30, 0.76, n_coarse) * 0.72;
	float blood = mask * smoothstep(0.54, 0.84, n_fine) * smoothstep(0.28, 0.94, z.w) * 0.76;
	return vec2(bruise, blood);
}

void vertex() {
	// Cero desplazamiento de VERTEX/NORMAL: 100% soldado al esqueleto y malla real del personaje
	v_rest_pos = rest_bounds_min + COLOR.rgb * rest_bounds_size;
	v_is_cloth = COLOR.a;
}

void fragment() {
	// 1. Muestreo fiel del material PBR original del personaje (hoodie, pantalones, piel, tenis)
	vec3 base_albedo = albedo_color.rgb;
	if (use_albedo_tex) {
		base_albedo *= texture(albedo_tex, UV).rgb;
	}

	float rough = base_roughness;
	if (use_roughness_tex) {
		rough *= dot(texture(roughness_tex, UV), roughness_channel_mask);
	}
	float skin = skin_mode < 0.0 ? skin_tone(base_albedo) : skin_mode;
	float wn_y = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	float soaked = rain_wetness * smoothstep(-0.1, 0.75, wn_y);
	// Tela y cuero: mate, con variación de uso. Piel: satinada, sin llegar nunca a espejo
	float wear = noise2d(UV * 21.0) - 0.5;
	float cloth_r = clamp(mix(cloth_roughness.x, cloth_roughness.y, rough) + wear * 0.10, cloth_roughness.x * 0.9, 0.97);
	float skin_r = clamp(mix(0.42, 0.66, rough) + wear * 0.08, 0.40, 0.68);
	rough = mix(cloth_r, skin_r, skin);
	// La lluvia cala hombros y cabeza: oscurece y alisa un poco la tela, sin barniz
	rough = mix(rough, rough * mix(0.74, 0.80, skin), soaked);
	base_albedo *= 1.0 - 0.22 * soaked * (1.0 - skin);

	float metal = base_metallic;
	if (use_metallic_tex) {
		metal *= dot(texture(metallic_tex, UV), metallic_channel_mask);
	}

	float normal_var = 0.0;
	vec3 tn = vec3(0.0, 0.0, 1.0);
	if (use_normal_tex) {
		tn = sf_sample_normal(normal_tex, UV, normal_scale, normal_var);
	}
	// Trama del tejido y poros: solo de cerca (UV de personaje: 1 unidad ronda los 2 m)
	vec2 micro = mix(sf_detail_slope(UV * vec2(1.0, 0.7), 900.0) * weave_strength, sf_detail_slope(UV, 1300.0) * 0.22, skin);
	NORMAL_MAP = normalize(vec3(tn.xy + micro, tn.z)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	float spec = mix(base_specular * 0.5, base_specular, skin); // el algodón apenas refleja
	float cc = 0.0; // barniz solo en sangre fresca: en la tela parecía látex
	float cc_rough = 0.42;

	// Salida rápida cuando el personaje está completamente ileso
	float any_dmg = zone_head.w + zone_torso.w + zone_larm.w + zone_rarm.w + zone_lhand.w + zone_rhand.w + zone_legs.w
		+ mark_0.w + mark_1.w + mark_2.w + mark_3.w + mark_4.w + mark_5.w + mark_6.w + mark_7.w;

	if (any_dmg > 0.01) {
		// En mallas únicas el cuello de la prenda también es tela aunque quede por encima del corte por altura
		float is_cloth = v_is_cloth;
		if (skin_mode < 0.0 && v_rest_pos.y < zone_head.y - 0.03 && skin < 0.1) {
			is_cloth = 1.0;
		}
		// Ruido 3D en espacio INMUTABLE de pose de reposo + grano textil UV (jamás se desliza al caminar/pelear)
		float n_coarse = noise3(v_rest_pos * 14.5);
		float n_fine = noise3(v_rest_pos * 36.0);
		float n_weave = noise2d(UV * 210.0);

		vec2 acc = vec2(0.0);
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_0, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_1, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_2, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_3, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_4, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_5, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_6, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_hit_mark(v_rest_pos, mark_7, is_cloth, n_coarse, n_fine, n_weave));

		acc = max(acc, eval_zone_wear(v_rest_pos, zone_head, 0.17, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_zone_wear(v_rest_pos, zone_torso, 0.27, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_zone_wear(v_rest_pos, zone_larm, 0.21, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_zone_wear(v_rest_pos, zone_rarm, 0.21, is_cloth, n_coarse, n_fine, n_weave));
		acc = max(acc, eval_zone_wear(v_rest_pos, zone_legs, 0.26, is_cloth, n_coarse, n_fine, n_weave));

		// Sangre escurriendo desde la cabeza/rostro hacia el cuello y pecho del buzo de manga larga
		if (is_cloth > 0.45 && zone_head.w > 0.18) {
			vec3 collar_origin = vec3(zone_head.x, zone_head.y - 0.14, zone_head.z + 0.08);
			float down_c = collar_origin.y - v_rest_pos.y;
			float max_c = 0.42 * zone_head.w;
			if (down_c > -0.04 && down_c < max_c) {
				float lat_c = length(vec2(v_rest_pos.x - collar_origin.x, (v_rest_pos.z - collar_origin.z) * 0.85));
				float cw = mix(0.16, 0.09, clamp(down_c / max(0.08, max_c), 0.0, 1.0));
				float collar_m = smoothstep(cw, cw * 0.20, lat_c + (n_coarse - 0.5) * 0.065)
					* smoothstep(max_c, 0.02, down_c) * smoothstep(-0.04, 0.02, down_c) * zone_head.w;
				acc.x = max(acc.x, collar_m * 0.92);
				acc.y = max(acc.y, collar_m * smoothstep(0.28, 0.82, n_coarse * 0.6 + n_fine * 0.4) * 0.88);
			}
		}

		// Nudillos ensangrentados en piel + empapado subiendo por los puños de las mangas largas
		if (zone_lhand.w > 0.05) {
			float dl = length(v_rest_pos - zone_lhand.xyz) + (n_fine - 0.5) * 0.032;
			if (is_cloth > 0.45) {
				float cuff_l = smoothstep(0.24, 0.05, dl) * zone_lhand.w;
				acc.x = max(acc.x, cuff_l * 0.88);
				acc.y = max(acc.y, cuff_l * smoothstep(0.30, 0.78, n_coarse) * 0.82);
			} else {
				float kl = smoothstep(0.115, 0.025, dl) * zone_lhand.w * 0.90;
				acc.y = max(acc.y, kl);
			}
		}
		if (zone_rhand.w > 0.05) {
			float dr = length(v_rest_pos - zone_rhand.xyz) + (n_fine - 0.5) * 0.032;
			if (is_cloth > 0.45) {
				float cuff_r = smoothstep(0.24, 0.05, dr) * zone_rhand.w;
				acc.x = max(acc.x, cuff_r * 0.88);
				acc.y = max(acc.y, cuff_r * smoothstep(0.30, 0.78, n_coarse) * 0.82);
			} else {
				float kr = smoothstep(0.115, 0.025, dr) * zone_rhand.w * 0.90;
				acc.y = max(acc.y, kr);
			}
		}

		if (is_cloth > 0.45) {
			// ROPA EMPAPADA DE SANGRE: absorción capilar irregular en tela de algodón/buzo + oscurecimiento profundo + humedad realista (sin aspecto plástico)
			float blotch = smoothstep(0.18, 0.82, n_coarse * 0.62 + n_fine * 0.24 + n_weave * 0.14);
			float wick_w = clamp(acc.x * mix(0.68, 1.12, blotch), 0.0, 1.0);
			float soak_w = clamp(acc.y * mix(0.58, 1.15, blotch), 0.0, 1.0);
			float wet_total = clamp(max(wick_w * 0.72, soak_w), 0.0, 1.0);

			// La tela empapada absorbe luz (oscurece el tejido original) y se tiñe de sangre venosa/arterial profunda
			vec3 damped_cloth = base_albedo * mix(vec3(1.0), vec3(0.32, 0.055, 0.058), wick_w * 0.92);
			vec3 dried_rim_col = mix(vec3(0.10, 0.009, 0.011), vec3(0.18, 0.013, 0.015), n_weave);
			vec3 drenched_col = mix(vec3(0.18, 0.006, 0.007), vec3(0.32, 0.011, 0.012), n_fine * 0.72 + n_weave * 0.28);

			vec3 cloth_with_wick = mix(damped_cloth, mix(damped_cloth * 0.56, dried_rim_col, 0.60), wick_w * 0.74);
			base_albedo = mix(cloth_with_wick, mix(base_albedo * vec3(0.16, 0.010, 0.010), drenched_col, 0.80), soak_w * 0.92);

			// Brillo húmedo textil controlado (tela saturada de sangre, nunca látex)
			rough = mix(rough, mix(0.48, 0.28, soak_w), wet_total);
			spec = mix(spec, 0.58, wet_total);
			cc = max(cc, wet_total * 0.26);
			cc_rough = mix(cc_rough, 0.28, soak_w);
		} else {
			// PIEL EXPUESTA: moretones integrados al tono de piel + cortes sangrantes húmedos
			float bruise_w = clamp(acc.x, 0.0, 1.0);
			float blood_w = clamp(acc.y, 0.0, 1.0);

			vec3 bruise_tint = mix(vec3(0.24, 0.06, 0.13), vec3(0.36, 0.07, 0.07), n_coarse);
			vec3 bruised_skin = mix(base_albedo, base_albedo * vec3(0.48, 0.24, 0.34) + bruise_tint * 0.38, bruise_w * 0.82);

			vec3 fresh_blood = mix(vec3(0.22, 0.007, 0.008), vec3(0.42, 0.014, 0.014), n_fine);
			base_albedo = mix(bruised_skin, fresh_blood, blood_w * 0.92);

			rough = mix(rough, 0.18, blood_w * 0.90);
			spec = mix(spec, 0.78, blood_w * 0.88);
			cc = max(cc, blood_w * 0.48);
			cc_rough = mix(cc_rough, 0.18, blood_w);
		}
	}

	ALBEDO = base_albedo;
	ROUGHNESS = sf_filter_roughness(clamp(rough, 0.10, 0.96), NORMAL, normal_var);
	METALLIC = clamp(metal, 0.0, 1.0);
	SPECULAR = spec;
	CLEARCOAT = cc;
	CLEARCOAT_ROUGHNESS = cc_rough;
	EMISSION = character_rim(NORMAL, VIEW, INV_VIEW_MATRIX, 1.0 - skin) * (1.0 - clamp(cc * 1.6, 0.0, 0.8));
	// Dispersión subsuperficial: la luz que entra por el otro lado sale rojiza y ablanda la sombra de la piel.
	// SSS_STRENGTH da un resultado parecido, pero su pasada a pantalla completa costaba de 1 a 2,5 ms
	BACKLIGHT = vec3(0.30, 0.075, 0.035) * (skin * sss_strength) * (0.35 + 0.65 * clamp(base_albedo.r * 1.6, 0.0, 1.0));
}
