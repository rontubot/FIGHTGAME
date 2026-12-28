shader_type canvas_item;
render_mode unshaded;
// Letra de tubo de neón. El atlas guarda la distancia al centro del vidrio (0..0.5 alturas de mayúscula).
// El color de vértice trae el tono: claro = encendido, gris oscuro = tubo apagado.

uniform bool halo = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float d = texture(TEXTURE, UV).r * 0.5;
	float px = max(fwidth(d), 0.0005);
	float heat = smoothstep(0.50, 0.95, max(tint.r, max(tint.g, tint.b)));
	if (halo) {
		float g = 0.62 * exp(-d * 13.0) + 0.30 * exp(-d * 5.0);
		COLOR = vec4(tint.rgb, g * smoothstep(0.5, 0.16, d) * heat * tint.a);
	} else {
		float r = max(0.058, px * 0.85);
		float body = 1.0 - smoothstep(r - px * 0.6, r + px * 0.6, d);
		float core = 1.0 - smoothstep(r * 0.10, r * 0.95, d);
		vec3 hot = mix(tint.rgb, vec3(1.0), 0.82);
		vec3 glass = tint.rgb * (0.72 + 0.50 * core);
		COLOR = vec4(mix(glass, mix(tint.rgb, hot, core), heat), body * tint.a);
	}
}
