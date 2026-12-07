shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural de pared de ladrillo nocturno mojado por lluvia con relieve y manchas de humedad.

uniform vec3 brick_color_a : source_color = vec3(0.16, 0.095, 0.08);
uniform vec3 brick_color_b : source_color = vec3(0.10, 0.068, 0.062);
uniform vec3 mortar_color : source_color = vec3(0.055, 0.058, 0.065);
uniform vec2 brick_scale = vec2(2.6, 5.4);
uniform float wetness : hint_range(0.0, 1.0) = 0.68;

varying vec3 world_pos;
varying vec3 world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// Proyección triplanar simple para no estirar ladrillos en ninguna pared
	vec2 uv_wall = (abs(world_normal.x) > 0.5) ? world_pos.zy : world_pos.xy;
	vec2 st = uv_wall * brick_scale;
	float row = floor(st.y);
	st.x += mod(row, 2.0) * 0.5;

	vec2 cell = floor(st);
	vec2 f = fract(st);

	// Bordes de mortero con leve irregularidad
	float rough_edge = (noise2d(uv_wall * 9.0) - 0.5) * 0.03;
	float mx = smoothstep(0.05 + rough_edge, 0.11 + rough_edge, f.x) * smoothstep(0.05 + rough_edge, 0.11 + rough_edge, 1.0 - f.x);
	float my = smoothstep(0.09 + rough_edge, 0.17 + rough_edge, f.y) * smoothstep(0.09 + rough_edge, 0.17 + rough_edge, 1.0 - f.y);
	float brick_mask = mx * my;

	float id_rand = hash21(cell);
	float grime = noise2d(uv_wall * 0.55);
	// Escurrimientos verticales de lluvia por la pared
	float rain_streak = noise2d(vec2(uv_wall.x * 3.8, uv_wall.y * 0.45 - TIME * 0.12));
	float wet_zone = clamp(wetness * 0.65 + rain_streak * 0.45 + smoothstep(1.8, 0.0, world_pos.y) * 0.35, 0.0, 1.0);

	vec3 b_col = mix(brick_color_a, brick_color_b, id_rand);
	b_col *= mix(0.68, 1.12, grime);
	vec3 col = mix(mortar_color, b_col, brick_mask);
	// Oscurecimiento realista por humedad
	col *= mix(1.0, 0.58, wet_zone);
	ALBEDO = col;

	ROUGHNESS = mix(0.82, 0.24, wet_zone * brick_mask);
	METALLIC = 0.03;
	SPECULAR = mix(0.35, 0.78, wet_zone);

	// Mapa de normales de ladrillo + microrelieve
	float bevel_x = smoothstep(0.05, 0.13, f.x) - smoothstep(0.87, 0.95, f.x);
	float bevel_y = smoothstep(0.09, 0.19, f.y) - smoothstep(0.81, 0.91, f.y);
	float bump = (noise2d(uv_wall * 18.0) - 0.5) * 0.35;
	vec2 n_xy = vec2((0.5 - f.x) * (1.0 - mx) * 1.4 + bump, (0.5 - f.y) * (1.0 - my) * 1.6 + bump);
	n_xy *= mix(1.0, 0.65, bevel_x * bevel_y);
	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 0.95;
}
