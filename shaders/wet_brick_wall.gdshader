shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader PBR procedural de pared de ladrillo nocturno con Parallax Occlusion de 2 pasos,
// oclusión en mortero y regueros animados de lluvia con reflejo especular.
// Optimizado para WebGL2 (gl_compatibility) y escritorio Forward+.

uniform vec3 brick_color_a : source_color = vec3(0.16, 0.095, 0.08);
uniform vec3 brick_color_b : source_color = vec3(0.10, 0.068, 0.062);
uniform vec3 mortar_color : source_color = vec3(0.050, 0.054, 0.060);
uniform vec2 brick_scale = vec2(2.6, 5.4);
uniform float wetness : hint_range(0.0, 1.0) = 0.68;
uniform float parallax_depth : hint_range(0.0, 0.06) = 0.028;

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

float brick_height(vec2 uv_wall) {
	vec2 st = uv_wall * brick_scale;
	float row = floor(st.y);
	st.x += mod(row, 2.0) * 0.5;
	vec2 cell = floor(st);
	vec2 f = fract(st);
	float mx = smoothstep(0.045, 0.115, f.x) * smoothstep(0.045, 0.115, 1.0 - f.x);
	float my = smoothstep(0.085, 0.175, f.y) * smoothstep(0.085, 0.175, 1.0 - f.y);
	float mask = mx * my;
	float brick_var = 0.84 + hash21(cell) * 0.16;
	return mask * brick_var;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	bool is_x_wall = abs(world_normal.x) > 0.5;
	vec2 uv_raw = is_x_wall ? world_pos.zy : world_pos.xy;

	// Parallax Occlusion ligero de 2 pasos proyectado sobre el plano real del muro
	vec3 view_world = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec2 view_uv = is_x_wall ? view_world.zy : view_world.xy;
	float view_n = max(0.30, is_x_wall ? abs(view_world.x) : abs(view_world.z));
	vec2 p_dir = (view_uv / view_n) * parallax_depth;

	float h0 = brick_height(uv_raw);
	vec2 uv1 = uv_raw - p_dir * (1.0 - h0) * 0.55;
	float h1 = brick_height(uv1);
	vec2 uv_wall = uv_raw - p_dir * (1.0 - h1);

	vec2 st = uv_wall * brick_scale;
	float row = floor(st.y);
	st.x += mod(row, 2.0) * 0.5;
	vec2 cell = floor(st);
	vec2 f = fract(st);

	float mx = smoothstep(0.045, 0.115, f.x) * smoothstep(0.045, 0.115, 1.0 - f.x);
	float my = smoothstep(0.085, 0.175, f.y) * smoothstep(0.085, 0.175, 1.0 - f.y);
	float brick_mask = mx * my;

	float id_rand = hash21(cell);
	float grime = noise2d(uv_wall * 0.55);
	float micro = noise2d(uv_wall * 9.0);
	float rain_streak = noise2d(vec2(uv_wall.x * 4.4, uv_wall.y * 0.42 - TIME * 0.18));
	float drip_gloss = smoothstep(0.54, 0.86, rain_streak) * wetness;
	float wet_zone = clamp(wetness * 0.62 + drip_gloss * 0.52 + smoothstep(1.9, 0.0, world_pos.y) * 0.34 * wetness, 0.0, 1.0);

	vec3 b_col = mix(brick_color_a, brick_color_b, id_rand);
	b_col *= mix(0.68, 1.14, grime * 0.72 + micro * 0.28);
	vec3 col = mix(mortar_color, b_col, brick_mask);
	col *= mix(1.0, 0.56, wet_zone);
	ALBEDO = col;

	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.6);
	ROUGHNESS = clamp(mix(0.84, 0.18, wet_zone * brick_mask) - drip_gloss * 0.12 - fresnel * 0.08 * wetness, 0.12, 0.92);
	METALLIC = 0.03;
	SPECULAR = mix(0.36, 0.84, wet_zone);
	CLEARCOAT = clamp(wet_zone * 0.48 * brick_mask + drip_gloss * 0.42, 0.0, 0.88);
	CLEARCOAT_ROUGHNESS = mix(0.32, 0.08, drip_gloss);
	AO = clamp(mix(0.46, 1.0, brick_mask), 0.42, 1.0);
	AO_LIGHT_AFFECT = 0.50;

	// Normales biseladas de ladrillo + micro-porosidad + relieve de gotas escurriendo
	float bump = (micro - 0.5) * 0.30 + (fract(id_rand * 17.3) - 0.5) * 0.16;
	vec2 n_xy = vec2(
		(0.5 - f.x) * (1.0 - mx) * 1.65 + bump,
		(0.5 - f.y) * (1.0 - my) * 1.85 + bump - drip_gloss * 0.16
	);
	NORMAL_MAP = vec3(clamp(n_xy.x * 0.5 + 0.5, 0.0, 1.0), clamp(n_xy.y * 0.5 + 0.5, 0.0, 1.0), 1.0);
	NORMAL_MAP_DEPTH = 1.05;
}
