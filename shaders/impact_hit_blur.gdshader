shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic_offset : hint_range(0.0, 0.035) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.0;
uniform float injury_severity : hint_range(0.0, 1.0) = 0.0;
uniform float heartbeat_pulse : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint_color : source_color = vec4(0.68, 0.04, 0.03, 1.0);
uniform float time_sec = 0.0;
uniform vec2 motion_blur_vec = vec2(0.0, 0.0);
uniform float motion_blur_radial : hint_range(0.0, 1.0) = 0.0;
uniform float motion_blur_strength : hint_range(0.0, 1.0) = 0.0;
uniform float lucidity_focus : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	bool has_impact_fx = (blur_intensity > 0.002 || vignette_strength > 0.002 || injury_severity > 0.002 || lucidity_focus > 0.002);
	bool has_motion_fx = (motion_blur_strength > 0.002);
	if (!has_impact_fx && !has_motion_fx) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 from_center = uv - vec2(0.5);
		float dist = length(from_center);
		vec2 dir = dist > 0.0001 ? (from_center / dist) : vec2(0.0);

		// Vector de desenfoque de movimiento por píxel (sutil en el centro para mantener nitidez del luchador y más marcado en bordes/esquives/inspiración)
		float edge_mask = smoothstep(0.14, 0.72, dist);
		float lucid_mb_boost = lucidity_focus * edge_mask * 0.0085;
		vec2 pixel_mb = motion_blur_vec * mix(0.32, 1.0, edge_mask) + dir * (motion_blur_radial * edge_mask * 0.0135 + lucid_mb_boost);
		float mb_len = length(pixel_mb);
		if (mb_len > 0.024) {
			pixel_mb = (pixel_mb / mb_len) * 0.024;
		}

		if (!has_impact_fx) {
			// Ruta rápida dedicada para Motion Blur cinematográfico puro (5 muestras nítidas direccionales + acento cromático sutil en esquives)
			vec3 mb_acc = textureLod(screen_texture, uv, 0.0).rgb * 0.28;
			mb_acc += textureLod(screen_texture, clamp(uv + pixel_mb * 0.5, vec2(0.001), vec2(0.999)), 0.0).rgb * 0.22;
			mb_acc += textureLod(screen_texture, clamp(uv - pixel_mb * 0.5, vec2(0.001), vec2(0.999)), 0.0).rgb * 0.22;
			mb_acc += textureLod(screen_texture, clamp(uv + pixel_mb, vec2(0.001), vec2(0.999)), 0.0).rgb * 0.14;
			mb_acc += textureLod(screen_texture, clamp(uv - pixel_mb, vec2(0.001), vec2(0.999)), 0.0).rgb * 0.14;

			float mb_ca = motion_blur_strength * edge_mask * 0.0022;
			if (mb_ca > 0.0004) {
				float r_m = textureLod(screen_texture, clamp(uv + dir * mb_ca, vec2(0.001), vec2(0.999)), 0.0).r;
				float b_m = textureLod(screen_texture, clamp(uv - dir * mb_ca, vec2(0.001), vec2(0.999)), 0.0).b;
				mb_acc = mix(mb_acc, vec3(r_m, mb_acc.g, b_m), 0.32);
			}
			COLOR = vec4(mb_acc, smoothstep(0.002, 0.06, motion_blur_strength));
		} else {
			float lucid_damp = 1.0 - lucidity_focus * 0.90;
			float eff_injury = injury_severity * lucid_damp;
			float eff_blur_in = blur_intensity * lucid_damp;
			float eff_vig_in = vignette_strength * lucid_damp;

			float sway_amp = eff_blur_in * 0.0068 + eff_injury * 0.0056 + heartbeat_pulse * eff_injury * 0.0052;
			vec2 dizzy_offset = vec2(
				sin(time_sec * 3.1) * 0.65 + sin(time_sec * 12.5) * 0.35,
				cos(time_sec * 2.4) * 0.65 + cos(time_sec * 10.2) * 0.35
			) * sway_amp;
			vec2 pulse_zoom = -from_center * (heartbeat_pulse * eff_injury * 0.028);
			vec2 uv_shifted = clamp(uv + dizzy_offset + pulse_zoom, vec2(0.001), vec2(0.999));

			// Desenfoque óptico intenso + mezcla direccional de movimiento en una sola pasada WebGL2
			float total_blur = clamp(eff_blur_in + eff_injury * (0.28 + heartbeat_pulse * 0.32), 0.0, 0.96);
			float radius = total_blur * (0.0095 + dist * 0.022);
			float lod = total_blur * 3.15;

			vec3 acc = textureLod(screen_texture, uv_shifted, lod).rgb * 0.32;
			acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, radius) + pixel_mb * 0.75, vec2(0.001), vec2(0.999)), lod).rgb * 0.17;
			acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius, radius) - pixel_mb * 0.75, vec2(0.001), vec2(0.999)), lod).rgb * 0.17;
			acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, -radius) + pixel_mb * 0.45, vec2(0.001), vec2(0.999)), lod).rgb * 0.17;
			acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius, -radius) - pixel_mb * 0.45, vec2(0.001), vec2(0.999)), lod).rgb * 0.17;

			// Separación cromática marcada en bordes, latidos y esquives
			float ca = (chromatic_offset * lucid_damp + eff_injury * (0.0048 + heartbeat_pulse * 0.0125) + motion_blur_strength * 0.0016) * (0.38 + dist * 1.45);
			if (ca > 0.0012) {
				float r_ch = textureLod(screen_texture, clamp(uv_shifted + dir * ca, vec2(0.001), vec2(0.999)), lod).r;
				float b_ch = textureLod(screen_texture, clamp(uv_shifted - dir * ca, vec2(0.001), vec2(0.999)), lod).b;
				acc = mix(acc, vec3(r_ch, acc.g, b_ch), 0.65);
			}

			// Desaturación noir intensa por pérdida de sangre (se despeja en Momento de Lucidez)
			float luma = dot(acc, vec3(0.299, 0.587, 0.114));
			float noir_luma = mix(luma, smoothstep(0.05, 0.95, luma), clamp(eff_injury * 0.50, 0.0, 0.50));
			float desat = clamp(eff_injury * 0.78 + heartbeat_pulse * eff_injury * 0.20, 0.0, 0.86);
			acc = mix(acc, vec3(noir_luma), desat);

			// Estado de Inspiración / Lucidez: colores notablemente aclarados/luminosos, aireado y desenfoque de movimiento leve
			if (lucidity_focus > 0.002) {
				// Mezcla suave direccional/radial de movimiento inspirado (centro nítido, periferia cinética)
				vec3 mb_s1 = textureLod(screen_texture, clamp(uv_shifted + pixel_mb * 0.72, vec2(0.001), vec2(0.999)), 0.45 * lucidity_focus).rgb;
				vec3 mb_s2 = textureLod(screen_texture, clamp(uv_shifted - pixel_mb * 0.72, vec2(0.001), vec2(0.999)), 0.45 * lucidity_focus).rgb;
				vec3 kinetic_col = acc * 0.54 + (mb_s1 + mb_s2) * 0.23;
				acc = mix(acc, kinetic_col, lucidity_focus * mix(0.28, 0.82, edge_mask));

				// Aclarado luminoso de colores (sombras levantadas + tono claro/etéreo + brillo limpio)
				float breathe = 0.92 + 0.08 * sin(time_sec * 4.2);
				float lw = lucidity_focus * breathe;
				vec3 lifted = acc * (1.0 + lw * 0.20) + vec3(0.055, 0.070, 0.082) * lw;
				// Tinte sutil aclarado hacia tonos pastel-celeste/marfil para sensación inmediata de inspiración
				float luma_l = dot(lifted, vec3(0.299, 0.587, 0.114));
				vec3 pastel_lift = mix(vec3(luma_l), lifted, 1.08) * vec3(1.01, 1.05, 1.09) + vec3(0.035, 0.048, 0.055) * lw;
				acc = clamp(mix(acc, pastel_lift, lw * 0.85), vec3(0.0), vec3(1.0));

				// Halo luminoso suave en bordes (en lugar de viñeta oscura)
				float focus_rim = smoothstep(0.30, 0.86, dist) * lw;
				vec3 aura_tint = vec3(0.74, 0.91, 1.0);
				acc = mix(acc, clamp(acc * 0.82 + aura_tint * 0.36, vec3(0.0), vec3(1.0)), focus_rim * 0.48);
			}

			// Titileo / micro-desmayo sincronizado con latidos
			float micro_flicker = (0.5 + 0.5 * sin(time_sec * 27.0 + sin(time_sec * 9.3) * 2.4)) * eff_injury * eff_injury;
			float blackout_dip = clamp(heartbeat_pulse * eff_injury * 0.28 + micro_flicker * 0.14, 0.0, 0.40);
			acc *= (1.0 - blackout_dip * (0.30 + dist * 1.08));

			// Túnel sanguíneo y viñeta roja palpitante intensa
			float vig_inner = mix(0.29, 0.16, clamp(eff_injury * 0.68 + heartbeat_pulse * 0.32, 0.0, 1.0));
			float vig = smoothstep(vig_inner, 0.80, dist) * clamp(eff_vig_in + eff_injury * (0.26 + heartbeat_pulse * 0.36), 0.0, 0.94);
			vec3 red_hit = mix(tint_color.rgb, vec3(0.18, 0.01, 0.01), blackout_dip * 0.55);
			vec3 final_rgb = mix(acc, mix(acc * 0.28, red_hit, 0.78), vig * 0.82);
			final_rgb += tint_color.rgb * (eff_vig_in * 0.10 + heartbeat_pulse * eff_injury * 0.12);

			float injury_alpha = clamp(eff_injury * 0.86, 0.0, 0.86);
			float mb_alpha = smoothstep(0.002, 0.08, motion_blur_strength) * 0.94;
			float lucid_alpha = clamp(lucidity_focus * 0.95, 0.0, 0.95);
			float alpha = clamp(max(max(max(max(total_blur * 1.08, vig * 0.90), injury_alpha), mb_alpha), lucid_alpha), 0.0, 0.96);
			COLOR = vec4(final_rgb, alpha);
		}
	}
}
