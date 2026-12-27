shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Malla ciclónica procedural: rombos de alambre galvanizado, nítidos de cerca y sin parpadeo de lejos.
uniform vec3 wire_color : source_color = vec3(0.52, 0.55, 0.58);
uniform float cell = 0.085;
uniform float wire = 0.075;
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

float line(float v, out float slope) {
	float w = fwidth(v);
	float d = abs(fract(v) - 0.5);
	slope = clamp((fract(v) - 0.5) / wire, -1.0, 1.0);
	float near_line = 1.0 - smoothstep(wire - w * 0.5, wire + w, d);
	return mix(near_line, wire * 1.5, smoothstep(0.30, 0.85, w));
}

void fragment() {
	vec2 p = lp.xy / cell;
	float s1;
	float s2;
	float a = line(p.x + p.y, s1);
	float b = line(p.x - p.y, s2);
	float cover = max(a, b);
	float rust = fract(sin(dot(floor(lp.xy * 14.0), vec2(12.98, 78.23))) * 43758.5);
	ALBEDO = mix(wire_color, vec3(0.26, 0.15, 0.09), step(0.86, rust) * 0.55);
	METALLIC = 0.55;
	ROUGHNESS = 0.45;
	NORMAL = normalize(NORMAL + (a > b ? s1 : s2) * 0.6 * TANGENT);
	ALPHA = cover * 0.88;
}
