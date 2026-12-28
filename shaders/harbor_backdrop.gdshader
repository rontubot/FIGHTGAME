shader_type spatial;
render_mode unshaded, cull_back, fog_disabled, shadows_disabled;

// Decorado lejano del puerto: ciudad, muelles, grúas y barcos en mallas únicas. Sin luces reales: luna, resplandor
// del puerto y bruma se calculan aquí. UV en metros; UV2.x = tipo de superficie, UV2.y = semilla.

#include "res://shaders/lib/surface_common.gdshaderinc"

uniform vec3 haze_color : source_color = vec3(0.115, 0.155, 0.225);
uniform float haze_density = 0.0040;
uniform vec3 moon_dir = vec3(0.12, 0.18, -0.976);
uniform float glow_gain = 1.0;

varying vec3 wpos;
varying vec3 wnormal;
varying flat vec2 info;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	info = UV2;
}

vec3 window_tint(float h) {
	return h < 0.58 ? vec3(1.0, 0.66, 0.32) : (h < 0.86 ? vec3(0.86, 0.92, 1.0) : (h < 0.95 ? vec3(0.34, 0.80, 1.0) : vec3(1.0, 0.36, 0.45)));
}

void fragment() {
	int kind = int(info.x + 0.5);
	float seed = info.y;
	vec3 base = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	// De noche los colores se apagan
	base = mix(vec3(dot(base, vec3(0.30, 0.55, 0.15))), base, kind == 4 ? 1.0 : 0.62);
	vec3 emit = vec3(0.0);
	vec3 n = normalize(wnormal);
	float above = max(wpos.y + 1.75, 0.0);

	if (kind == 1) {
		float style = hash21(vec2(seed, 1.3));
		vec2 cell_size = style < 0.4 ? vec2(3.4, 3.6) : (style < 0.75 ? vec2(2.3, 3.3) : vec2(5.2, 3.8));
		vec2 g = UV / cell_size;
		vec2 cell = floor(g);
		vec2 f = fract(g);
		vec2 px = fwidth(g);
		float lod = smoothstep(0.35, 1.1, max(px.x, px.y));
		float h = hash21(cell + vec2(seed * 17.0, n.x * 7.0 + n.z * 3.0));
		float floor_on = step(0.86, hash21(vec2(cell.y, seed * 5.0)));
		float density = 0.10 + 0.30 * hash21(vec2(seed, 8.8));
		float lit = max(step(1.0 - density, h), floor_on * step(0.35, h));
		float shape = smoothstep(0.14, 0.14 + px.x + 0.02, f.x) * smoothstep(0.86, 0.86 - px.x - 0.02, f.x)
			* smoothstep(0.24, 0.24 + px.y + 0.02, f.y) * smoothstep(0.80, 0.80 - px.y - 0.02, f.y);
		float on = mix(lit * shape, density * 0.40, lod);
		vec3 tint = mix(window_tint(fract(h * 37.0 + hash21(vec2(seed, 2.2)) * 0.5)), vec3(0.95, 0.72, 0.46), lod);
		emit = tint * on * (0.35 + 0.75 * fract(h * 91.0)) * 0.85;
		emit += vec3(1.0, 0.56, 0.25) * exp(-UV.y / 9.0) * 0.10;
	} else if (kind == 2) {
		float rib = sin(UV.x * 21.0);
		float fade = sf_wave_fade(UV.x * 21.0);
		base *= mix(0.86, 0.72 + 0.28 * smoothstep(-0.6, 0.6, rib), fade);
		base *= 0.75 + 0.45 * sf_fbm(UV * 0.6 + seed);
	} else if (kind == 3 || kind == 6) {
		vec2 g = UV / (kind == 6 ? vec2(0.95, 1.30) : vec2(2.2, 2.7));
		vec2 f = fract(g);
		vec2 px = fwidth(g);
		float h = hash21(floor(g) + vec2(seed * 13.0, n.x * 5.0));
		float shape = smoothstep(0.22, 0.24 + px.x, f.x) * smoothstep(0.78, 0.76 - px.x, f.x) * smoothstep(0.38, 0.40 + px.y, f.y) * smoothstep(0.78, 0.76 - px.y, f.y);
		float lod = smoothstep(0.4, 1.2, max(px.x, px.y));
		// Junta de cada cubierta, marco de las ventanas y chorretones
		float near_px = 1.0 - smoothstep(0.08, 0.30, max(px.x, px.y));
		float deck = smoothstep(0.05 + px.y, 0.03, f.y) * near_px;
		float frame = smoothstep(0.15, 0.17, f.x) * smoothstep(0.85, 0.83, f.x) * smoothstep(0.31, 0.33, f.y) * smoothstep(0.85, 0.83, f.y) * near_px;
		float drip = smoothstep(0.55, 0.85, noise2d(vec2(UV.x * 3.1 + seed, UV.y * 0.30)));
		base *= (1.0 - 0.65 * deck) * (1.0 - 0.75 * frame) * (0.72 + 0.35 * sf_fbm(UV * 0.7 + seed));
		base = mix(base, vec3(0.060, 0.028, 0.014), drip * 0.50);
		emit = mix(vec3(1.0, 0.72, 0.38), vec3(0.85, 0.93, 1.0), step(0.75, h)) * mix(step(0.42, h) * shape, 0.12, lod) * (kind == 6 ? 0.55 : 1.0);
	} else if (kind == 4) {
		emit = base * 2.6;
		base = vec3(0.0);
	} else if (kind == 5) {
		base *= 0.55 + 0.8 * sf_fbm(wpos.xz * 0.9 + wpos.y);
	} else if (kind == 7) {
		// Casco: chapas soldadas, chorretones y suciedad junto al agua
		vec2 plate = abs(fract(vec2(wpos.x + wpos.z, wpos.y) / vec2(3.2, 1.1)) - 0.5);
		vec2 pw = fwidth(vec2(wpos.x + wpos.z, wpos.y) / vec2(3.2, 1.1));
		float seam = max(smoothstep(0.485 - pw.x, 0.5, plate.x), smoothstep(0.47 - pw.y, 0.5, plate.y)) * (1.0 - smoothstep(0.1, 0.4, max(pw.x, pw.y)));
		float rust = smoothstep(0.52, 0.80, noise2d(vec2((wpos.x + wpos.z) * 1.7, wpos.y * 0.35 + seed)));
		base = mix(base, vec3(0.045, 0.020, 0.010), rust * 0.6) * (1.0 - seam * 0.45);
		base *= mix(0.45, 1.0, smoothstep(0.0, 1.4, above)) * (0.75 + 0.45 * sf_fbm(UV * 0.8));
	} else {
		base *= 0.80 + 0.35 * sf_fbm(UV * 0.35 + seed);
	}

	vec3 light = mix(vec3(0.055, 0.075, 0.110), vec3(0.13, 0.18, 0.27), n.y * 0.5 + 0.5);
	light += vec3(0.42, 0.52, 0.68) * max(dot(n, normalize(moon_dir + vec3(0.0, 0.5, 0.0))), 0.0) * 0.55;
	// Farolas del puerto: cálidas, a ras de suelo y en manchas
	float pools = 0.35 + 0.65 * smoothstep(0.35, 0.75, noise2d(wpos.xz * 0.055 + 4.0));
	light += vec3(1.0, 0.62, 0.30) * exp(-above / 9.0) * pools * 0.24 * (0.6 + 0.4 * abs(n.x));

	float d = distance(CAMERA_POSITION_WORLD, wpos);
	float haze = 1.0 - exp(-d * haze_density);
	// La bruma se queda abajo, iluminada por la ciudad
	vec3 haze_c = haze_color * mix(vec3(1.0), vec3(1.30, 1.12, 0.95), exp(-above / 28.0));
	ALBEDO = mix(base * light, haze_c * 0.42, haze) + emit * exp(-d * 0.0016) * glow_gain;
}
