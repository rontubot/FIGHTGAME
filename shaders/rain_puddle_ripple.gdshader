shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Onda circular concéntrica real de gota de lluvia impactando contra charcos, mesas, cajas y superficies mojadas.
uniform vec3 ripple_color : source_color = vec3(0.76, 0.94, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.25;
uniform float alpha_scale : hint_range(0.0, 2.0) = 1.15;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float d = length(p);
	float t = clamp(progress, 0.0, 1.0);

	// Onda principal expandiéndose + segunda onda interior + corona brillante del impacto inicial de la gota
	float r1 = mix(0.10, 0.92, sqrt(t));
	float r2 = mix(0.03, 0.64, t);
	float w1 = mix(0.13, 0.062, t);
	float w2 = mix(0.095, 0.045, t);

	float ring1 = exp(-pow((d - r1) / w1, 2.0));
	float ring2 = exp(-pow((d - r2) / w2, 2.0)) * 0.62 * smoothstep(0.08, 0.32, t);
	float splash_core = exp(-pow(d / 0.16, 2.0)) * (1.0 - smoothstep(0.0, 0.30, t)) * 1.15;

	float fade = smoothstep(0.0, 0.06, t) * pow(1.0 - t, 1.18);
	float edge_clip = 1.0 - smoothstep(0.88, 1.0, d);
	float a = clamp((ring1 + ring2 + splash_core) * fade * edge_clip * alpha_scale, 0.0, 1.0);

	ALBEDO = (ripple_color + vec3(0.20) * splash_core) * a;
	ALPHA = a;
}
