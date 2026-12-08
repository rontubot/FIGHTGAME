shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic_offset : hint_range(0.0, 0.035) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.0;
uniform float injury_severity : hint_range(0.0, 1.0) = 0.0;
uniform float heartbeat_pulse : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint_color : source_color = vec4(0.68, 0.04, 0.03, 1.0);
uniform float time_sec = 0.0;

void fragment() {
	if (blur_intensity <= 0.002 && vignette_strength <= 0.002 && injury_severity <= 0.002) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 from_center = uv - vec2(0.5);
		float dist = length(from_center);
		vec2 dir = dist > 0.0001 ? (from_center / dist) : vec2(0.0);

		float sway_amp = blur_intensity * 0.0068 + injury_severity * 0.0056 + heartbeat_pulse * injury_severity * 0.0052;
		vec2 dizzy_offset = vec2(
			sin(time_sec * 3.1) * 0.65 + sin(time_sec * 12.5) * 0.35,
			cos(time_sec * 2.4) * 0.65 + cos(time_sec * 10.2) * 0.35
		) * sway_amp;
		vec2 pulse_zoom = -from_center * (heartbeat_pulse * injury_severity * 0.028);
		vec2 uv_shifted = clamp(uv + dizzy_offset + pulse_zoom, vec2(0.001), vec2(0.999));

		// Desenfoque óptico intenso de 5 muestras (centro + 4 diagonales con mipmap LOD) para WebGL2 a 60 FPS
		float total_blur = clamp(blur_intensity + injury_severity * (0.28 + heartbeat_pulse * 0.32), 0.0, 0.96);
		float radius = total_blur * (0.0095 + dist * 0.022);
		float lod = total_blur * 3.15;

		vec3 acc = textureLod(screen_texture, uv_shifted, lod).rgb * 0.36;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.16;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.16;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, -radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.16;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius, -radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.16;

		// Separación cromática marcada en bordes y latidos
		float ca = (chromatic_offset + injury_severity * (0.0048 + heartbeat_pulse * 0.0125)) * (0.38 + dist * 1.45);
		if (ca > 0.0012) {
			float r_ch = textureLod(screen_texture, clamp(uv_shifted + dir * ca, vec2(0.001), vec2(0.999)), lod).r;
			float b_ch = textureLod(screen_texture, clamp(uv_shifted - dir * ca, vec2(0.001), vec2(0.999)), lod).b;
			acc = mix(acc, vec3(r_ch, acc.g, b_ch), 0.65);
		}

		// Desaturación noir intensa por pérdida de sangre
		float luma = dot(acc, vec3(0.299, 0.587, 0.114));
		float noir_luma = mix(luma, smoothstep(0.05, 0.95, luma), clamp(injury_severity * 0.50, 0.0, 0.50));
		float desat = clamp(injury_severity * 0.78 + heartbeat_pulse * injury_severity * 0.20, 0.0, 0.86);
		acc = mix(acc, vec3(noir_luma), desat);

		// Titileo / micro-desmayo sincronizado con latidos
		float micro_flicker = (0.5 + 0.5 * sin(time_sec * 27.0 + sin(time_sec * 9.3) * 2.4)) * injury_severity * injury_severity;
		float blackout_dip = clamp(heartbeat_pulse * injury_severity * 0.28 + micro_flicker * 0.14, 0.0, 0.40);
		acc *= (1.0 - blackout_dip * (0.30 + dist * 1.08));

		// Túnel sanguíneo y viñeta roja palpitante intensa
		float vig_inner = mix(0.29, 0.16, clamp(injury_severity * 0.68 + heartbeat_pulse * 0.32, 0.0, 1.0));
		float vig = smoothstep(vig_inner, 0.80, dist) * clamp(vignette_strength + injury_severity * (0.26 + heartbeat_pulse * 0.36), 0.0, 0.94);
		vec3 red_hit = mix(tint_color.rgb, vec3(0.18, 0.01, 0.01), blackout_dip * 0.55);
		vec3 final_rgb = mix(acc, mix(acc * 0.28, red_hit, 0.78), vig * 0.82);
		final_rgb += tint_color.rgb * (vignette_strength * 0.10 + heartbeat_pulse * injury_severity * 0.12);

		float injury_alpha = clamp(injury_severity * 0.86, 0.0, 0.86);
		float alpha = clamp(max(max(total_blur * 1.08, vig * 0.90), injury_alpha), 0.0, 0.92);
		COLOR = vec4(final_rgb, alpha);
	}
}
