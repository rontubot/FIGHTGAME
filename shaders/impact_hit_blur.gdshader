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

		// Mareo continuo y oscilación de mira al estar herido o conmocionado
		float sway_amp = blur_intensity * 0.0055 + injury_severity * 0.0045 + heartbeat_pulse * injury_severity * 0.0042;
		vec2 dizzy_offset = vec2(
			sin(time_sec * 3.1) * 0.65 + sin(time_sec * 12.5) * 0.35,
			cos(time_sec * 2.4) * 0.65 + cos(time_sec * 10.2) * 0.35
		) * sway_amp;
		// Micro-contracción de cámara en cada latido cardíaco
		vec2 pulse_zoom = -from_center * (heartbeat_pulse * injury_severity * 0.022);
		vec2 uv_shifted = clamp(uv + dizzy_offset + pulse_zoom, vec2(0.001), vec2(0.999));

		// Desenfoque intenso radial + direccional (la mira se nubla de verdad al recibir daño / herida grave)
		float total_blur = clamp(blur_intensity + injury_severity * (0.20 + heartbeat_pulse * 0.34), 0.0, 1.0);
		float radius = total_blur * (0.0075 + dist * 0.019);
		float lod = total_blur * 2.9;

		vec3 acc = textureLod(screen_texture, uv_shifted, lod).rgb * 0.22;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, 0.0), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted - vec2(radius, 0.0), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(0.0, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted - vec2(0.0, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius * 0.72, radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.095;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius * 0.72, radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.095;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius * 0.72, -radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.095;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius * 0.72, -radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.095;

		// Visión doble sutil cuando la herida es severa (sensación de vértigo / pérdida de foco)
		float dbl_w = clamp((injury_severity - 0.28) * 0.55 + heartbeat_pulse * injury_severity * 0.28, 0.0, 0.42);
		if (dbl_w > 0.02) {
			vec2 ghost_off = vec2(cos(time_sec * 2.2), sin(time_sec * 1.7)) * (0.010 * injury_severity + 0.008 * heartbeat_pulse);
			vec3 ghost = textureLod(screen_texture, clamp(uv_shifted + ghost_off, vec2(0.001), vec2(0.999)), lod * 0.85).rgb;
			acc = mix(acc, ghost, dbl_w);
		}

		// Separación cromática fuerte en los bordes y en cada latido
		float ca = (chromatic_offset + injury_severity * (0.003 + heartbeat_pulse * 0.011)) * (0.35 + dist * 1.45);
		if (ca > 0.0005) {
			float r_ch = textureLod(screen_texture, clamp(uv_shifted + dir * ca, vec2(0.001), vec2(0.999)), lod).r;
			float b_ch = textureLod(screen_texture, clamp(uv_shifted - dir * ca, vec2(0.001), vec2(0.999)), lod).b;
			acc = mix(acc, vec3(r_ch, acc.g, b_ch), 0.64);
		}

		// Desaturación progresiva a blanco y negro (estilo noir) por pérdida de sangre + pulso cardíaco
		float luma = dot(acc, vec3(0.299, 0.587, 0.114));
		float noir_luma = mix(luma, smoothstep(0.05, 0.95, luma), clamp(injury_severity * 0.52, 0.0, 0.52));
		float desat = clamp(injury_severity * 0.88 + heartbeat_pulse * injury_severity * 0.24, 0.0, 0.95);
		acc = mix(acc, vec3(noir_luma), desat);

		// Titileo intenso / micro-desmayo sincronizado con latidos y estrés crítico
		float micro_flicker = (0.5 + 0.5 * sin(time_sec * 27.0 + sin(time_sec * 9.3) * 2.4)) * injury_severity * injury_severity;
		float blackout_dip = clamp(heartbeat_pulse * injury_severity * 0.34 + micro_flicker * 0.18, 0.0, 0.48);
		acc *= (1.0 - blackout_dip * (0.35 + dist * 1.15));

		// Túnel sanguíneo y viñeta roja palpitante que contrasta sobre el blanco y negro
		float vig_inner = mix(0.26, 0.11, clamp(injury_severity * 0.65 + heartbeat_pulse * 0.35, 0.0, 1.0));
		float vig = smoothstep(vig_inner, 0.82, dist) * clamp(vignette_strength + injury_severity * (0.28 + heartbeat_pulse * 0.55), 0.0, 1.0);
		vec3 red_hit = mix(tint_color.rgb, vec3(0.18, 0.01, 0.01), blackout_dip * 0.65);
		vec3 final_rgb = mix(acc, mix(acc * 0.26, red_hit, 0.78), vig * 0.90);
		final_rgb += tint_color.rgb * (vignette_strength * 0.12 + heartbeat_pulse * injury_severity * 0.15);

		float injury_alpha = clamp(injury_severity * 1.18, 0.0, 0.96);
		float alpha = clamp(max(max(total_blur * 1.18, vig * 0.96), injury_alpha), 0.0, 0.97);
		COLOR = vec4(final_rgb, alpha);
	}
}
