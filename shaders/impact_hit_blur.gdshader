shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float chromatic_offset : hint_range(0.0, 0.025) = 0.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint_color : source_color = vec4(0.65, 0.06, 0.05, 1.0);
uniform float time_sec = 0.0;

void fragment() {
	if (blur_intensity <= 0.002 && vignette_strength <= 0.002) {
		COLOR = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		vec2 uv = SCREEN_UV;
		vec2 from_center = uv - vec2(0.5);
		float dist = length(from_center);

		// Ligero mareo/oscilación de conmoción cerebral al recibir golpes fuertes
		float wobble = blur_intensity * 0.0045;
		vec2 dir = dist > 0.0001 ? (from_center / dist) : vec2(0.0);
		vec2 uv_shifted = clamp(uv + vec2(sin(time_sec * 16.0), cos(time_sec * 13.0)) * wobble, vec2(0.001), vec2(0.999));

		// Muestreo radial + mipmap LOD (rápido en GPU gama media, borrosidad cinematográfica suave)
		float radius = blur_intensity * (0.006 + dist * 0.014);
		float lod = blur_intensity * 2.4;

		vec3 acc = textureLod(screen_texture, uv_shifted, lod).rgb * 0.24;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius, 0.0), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted - vec2(radius, 0.0), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(0.0, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted - vec2(0.0, radius), vec2(0.001), vec2(0.999)), lod).rgb * 0.10;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius * 0.72, radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.09;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius * 0.72, radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.09;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(radius * 0.72, -radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.09;
		acc += textureLod(screen_texture, clamp(uv_shifted + vec2(-radius * 0.72, -radius * 0.72), vec2(0.001), vec2(0.999)), lod).rgb * 0.09;

		// Ligera separación cromática en los bordes por impacto en la cabeza
		float ca = chromatic_offset * (0.4 + dist * 1.3);
		if (ca > 0.0005) {
			float r_ch = textureLod(screen_texture, clamp(uv_shifted + dir * ca, vec2(0.001), vec2(0.999)), lod).r;
			float b_ch = textureLod(screen_texture, clamp(uv_shifted - dir * ca, vec2(0.001), vec2(0.999)), lod).b;
			acc = mix(acc, vec3(r_ch, acc.g, b_ch), 0.55);
		}

		// Viñeta roja/sanguinolenta periférica realista al recibir golpes
		float vig = smoothstep(0.24, 0.90, dist) * vignette_strength;
		vec3 red_hit = vec3(0.72, 0.05, 0.04);
		vec3 final_rgb = mix(acc, mix(acc * 0.45, red_hit, 0.68), vig * 0.84);
		final_rgb += red_hit * (vignette_strength * 0.12);
		float alpha = clamp(max(blur_intensity * 1.15, vig * 0.92), 0.0, 0.96);
		COLOR = vec4(final_rgb, alpha);
	}
}
