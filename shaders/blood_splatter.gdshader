shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform float seed = 1.0;
uniform float spread = 1.0;
uniform float opacity = 0.90;
uniform float is_puddle = 0.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv = (UV - vec2(0.5)) * 2.0;
	float r = length(uv);
	float ang = atan(uv.y, uv.x);

	float n1 = noise2(uv * 3.8 + vec2(seed * 1.7, seed * 3.1));
	float n2 = noise2(uv * 9.5 + vec2(seed * 5.3, seed * 2.2));
	float rays = sin(ang * (5.0 + floor(fract(seed * 0.37) * 4.0)) + seed * 4.0) * 0.14
		+ cos(ang * 9.0 - seed * 2.3) * 0.08;

	// Charco mas redondeado vs salpicadura mas estrellada con gotas satelites
	float edge_jitter = mix(rays + (n1 - 0.5) * 0.36 + (n2 - 0.5) * 0.18, (n1 - 0.5) * 0.24 + (n2 - 0.5) * 0.09, is_puddle);
	float eff_r = (r / max(0.05, spread)) + edge_jitter;
	float core = smoothstep(0.68, 0.42, eff_r);

	// Gotas pequenas alrededor de la salpicadura principal
	float drop_n = noise2(uv * 11.0 + vec2(seed * 7.1, seed * 4.9));
	float droplets = smoothstep(0.76, 0.85, drop_n) * smoothstep(0.98, 0.50, r) * (1.0 - is_puddle * 0.72);

	float mask = clamp(max(core, droplets), 0.0, 1.0) * opacity;
	if (mask < 0.03) {
		discard;
	}

	// Centro mas denso/oscuro, bordes carmesi mas vivos, acabado humedo brillante
	vec3 dark_core = vec3(0.14, 0.005, 0.007);
	vec3 bright_edge = vec3(0.38, 0.012, 0.014);
	ALBEDO = mix(bright_edge, dark_core, smoothstep(0.55, 0.08, eff_r) * 0.82);
	ROUGHNESS = mix(0.24, 0.08, core);
	SPECULAR = 0.92;
	METALLIC = 0.02;
	ALPHA = mask;
}
