shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Sombra de contacto suave bajo pies y cuerpos ragdoll (ancla visualmente al suelo en Forward+ y WebGL2).

uniform float opacity : hint_range(0.0, 1.0) = 0.52;
uniform vec3 shadow_tint : source_color = vec3(0.015, 0.018, 0.025);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r2 = dot(p, p);
	if (r2 >= 1.0) {
		discard;
	}
	float core = exp(-r2 * 3.8);
	float edge = smoothstep(1.0, 0.15, sqrt(r2));
	float alpha = clamp(core * 0.65 + edge * 0.35, 0.0, 1.0) * opacity;
	ALBEDO = shadow_tint;
	ALPHA = alpha;
}
