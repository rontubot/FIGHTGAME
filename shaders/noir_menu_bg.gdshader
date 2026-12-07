shader_type canvas_item;

uniform vec4 accent_color : source_color = vec4(0.18, 0.92, 0.48, 1.0);
uniform vec4 secondary_color : source_color = vec4(0.10, 0.24, 0.36, 1.0);
uniform float time_sec = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = UV;

	// Gradiente urbano nocturno profundo (esquinas oscuras, reflejo atmosférico sutil)
	vec3 base_top = vec3(0.022, 0.028, 0.038);
	vec3 base_bot = vec3(0.012, 0.016, 0.022);
	vec3 col = mix(base_top, base_bot, uv.y);

	// Dos focos atmosféricos desenfocados (neón BirraVerde / ámbar Daredevil según Stage elegido)
	vec2 glow1_pos = vec2(0.18 + sin(time_sec * 0.22) * 0.04, 0.28 + cos(time_sec * 0.18) * 0.03);
	float d1 = length((uv - glow1_pos) * vec2(1.45, 1.0));
	float glow1 = exp(-d1 * 2.8) * (0.28 + 0.03 * sin(time_sec * 3.2));

	vec2 glow2_pos = vec2(0.84 + cos(time_sec * 0.19) * 0.03, 0.72 + sin(time_sec * 0.25) * 0.04);
	float d2 = length((uv - glow2_pos) * vec2(1.3, 1.0));
	float glow2 = exp(-d2 * 2.4) * 0.22;

	col += accent_color.rgb * glow1;
	col += secondary_color.rgb * glow2;

	// Reflejo sutil húmedo horizontal en la parte baja (efecto asfalto mojado)
	float floor_band = smoothstep(0.68, 1.0, uv.y);
	float ripple = sin(uv.x * 38.0 + time_sec * 1.4) * 0.5 + 0.5;
	col += accent_color.rgb * floor_band * ripple * 0.045;

	// Lluvia diagonal fina y estilizada en 2 planos de profundidad
	vec2 rain_uv1 = vec2(uv.x * 46.0 + uv.y * 5.5, uv.y * 14.0 - time_sec * 4.4);
	vec2 id1 = floor(rain_uv1);
	vec2 f1 = fract(rain_uv1);
	float r1 = hash21(id1);
	float streak1 = step(0.86, r1) * smoothstep(0.08, 0.0, abs(f1.x - 0.5)) * smoothstep(0.0, 0.35, f1.y) * smoothstep(1.0, 0.55, f1.y);

	vec2 rain_uv2 = vec2(uv.x * 78.0 + uv.y * 7.0, uv.y * 22.0 - time_sec * 6.2);
	vec2 id2 = floor(rain_uv2);
	vec2 f2 = fract(rain_uv2);
	float r2 = hash21(id2 + 19.3);
	float streak2 = step(0.89, r2) * smoothstep(0.09, 0.0, abs(f2.x - 0.5)) * smoothstep(0.0, 0.4, f2.y) * smoothstep(1.0, 0.6, f2.y);

	col += mix(vec3(0.75, 0.86, 0.92), accent_color.rgb, 0.35) * (streak1 * 0.14 + streak2 * 0.08);

	// Líneas de escaneo táctico ultra-sutiles + grano cinematográfico ligero
	float scan = sin(uv.y * 420.0) * 0.008;
	float grain = (hash21(uv * 512.0 + fract(time_sec)) - 0.5) * 0.022;
	col += vec3(scan + grain);

	// Viñeta profunda cinematográfica
	float vig = smoothstep(0.32, 1.05, length((uv - 0.5) * vec2(1.25, 1.05)));
	col *= (1.0 - vig * 0.62);

	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
