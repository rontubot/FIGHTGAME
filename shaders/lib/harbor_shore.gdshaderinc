// Orilla de la ciudad que rodea la bahía: la misma elipse que usa HarborBackdrop.gd para levantar los edificios.
// Da la luz que cada punto del agua recoge de la orilla, sin necesidad de reflejar los edificios.

const vec2 SHORE_CENTER = vec2(0.0, -45.0);
const vec2 SHORE_RADIUS = vec2(200.0, 260.0);

// Altura relativa de la ciudad según el ángulo (0 = este, PI/2 = sur). Al norte se abre la bocana.
float shore_profile(float a) {
	float north = abs(atan(sin(a + 1.5708), cos(a + 1.5708)));
	float mouth = smoothstep(0.30, 0.62, north);
	float east = exp(-pow(atan(sin(a + 0.28), cos(a + 0.28)) / 0.42, 2.0));
	float west = exp(-pow(atan(sin(a - 3.55), cos(a - 3.55)) / 0.50, 2.0));
	return mouth * (0.30 + 0.70 * max(east, west * 0.85));
}

vec3 shore_light(float a) {
	float u = (a / 6.28318 + 0.5) * 340.0;
	float cell = floor(u);
	float f = fract(u);
	float h = hash21(vec2(cell, 3.7));
	float line = smoothstep(0.0, 0.35, f) * smoothstep(1.0, 0.65, f) * smoothstep(0.35, 0.95, h);
	float h2 = hash21(vec2(cell, 9.1));
	vec3 tint = h2 < 0.62 ? vec3(1.0, 0.60, 0.26) : (h2 < 0.84 ? vec3(0.62, 0.82, 1.0) : (h2 < 0.93 ? vec3(0.15, 0.85, 1.0) : vec3(1.0, 0.18, 0.38)));
	return (tint * line * 1.5 + vec3(0.20, 0.14, 0.10)) * shore_profile(a);
}

// Reflejo alargado de la orilla en el agua
vec3 shore_reflection(vec3 wpos, vec3 cam, float t) {
	vec2 to = wpos.xz - cam.xz;
	float dist = length(to);
	vec2 dir = to / max(dist, 0.001);
	float n = noise2d(wpos.xz * 0.35 + vec2(t * 0.5, -t * 0.3)) - 0.5;
	dir = normalize(dir + vec2(-dir.y, dir.x) * n * 0.035);
	vec2 p = (wpos.xz - SHORE_CENTER) / SHORE_RADIUS;
	vec2 d = dir / SHORE_RADIUS;
	float A = dot(d, d);
	float B = dot(p, d);
	float disc = B * B - A * (dot(p, p) - 1.0);
	if (disc <= 0.0) return vec3(0.0);
	float k = (-B + sqrt(disc)) / A;
	if (k <= 0.0) return vec3(0.0);
	vec2 hit = p + d * k;
	// Ondas cruzadas a la mirada: cortan el reflejo en destellos
	float along = dot(wpos.xz, dir);
	float across = dot(wpos.xz, vec2(-dir.y, dir.x));
	float px = fwidth(along) * 1.1;
	float glint = mix(smoothstep(0.42, 0.78, noise2d(vec2(along * 1.1 + t * 1.1, across * 0.30))), 0.32, smoothstep(0.4, 1.3, px));
	float height = max(cam.y - wpos.y, 0.5);
	float reach = smoothstep(2.0, 26.0, dist / height * 1.6);
	return shore_light(atan(hit.y, hit.x)) * glint * reach;
}

const vec3 WATER_HAZE = vec3(0.0125, 0.0208, 0.0415);
const vec2 MOON_FLAT = vec2(0.1220, -0.9925);

// Agua de la bahía hasta el horizonte: noche, estela de la luna y luces de la orilla
vec3 bay_water(vec3 wpos, vec3 cam, float t) {
	vec3 v = wpos - cam;
	float d = max(length(v), 0.01);
	vec2 dir = normalize(v.xz + vec2(0.0001));
	float px = fwidth(wpos.x) + fwidth(wpos.z);
	float n = mix(sf_fbm(wpos.xz * 0.22 + vec2(t * 0.25, -t * 0.18)), 0.5, smoothstep(1.5, 9.0, px));
	float graze = pow(1.0 - clamp(-v.y / d, 0.0, 1.0), 5.0);
	vec3 col = mix(vec3(0.0016, 0.0038, 0.0068), WATER_HAZE * 0.8, graze * 0.55) * (0.70 + 0.60 * n);
	float moon = pow(max(dot(dir, MOON_FLAT), 0.0), 260.0);
	float spark = mix(smoothstep(0.50, 0.80, noise2d(wpos.xz * vec2(0.55, 1.3) + vec2(t * 0.7, t * 0.9))), 0.30, smoothstep(0.8, 3.0, px));
	col += vec3(0.42, 0.50, 0.62) * moon * spark * 0.35;
	col += shore_reflection(wpos, cam, t) * 0.30;
	return mix(col, WATER_HAZE, 1.0 - exp(-d * 0.0032));
}

// Barcos, cascos y muelles reflejados en la bahía. Requiere planar_reflection.gdshaderinc.
// Las olas estiran la imagen hacia quien mira y la rompen más cuanto más lejos está el agua
vec3 bay_mirror(vec3 wpos, vec3 cam, vec2 screen_uv, float t) {
	float d = distance(wpos, cam);
	float near = 1.0 - smoothstep(60.0, 190.0, d);
	vec2 p = wpos.xz;
	float a = noise2d(p * 0.60 + vec2(t * 0.55, -t * 0.40)) - 0.5;
	float b = noise2d(p * 1.70 + vec2(-t * 0.80, t * 0.65)) - 0.5;
	vec2 uv = vec2(1.0 - screen_uv.x, screen_uv.y) + vec2(a * 0.010 + b * 0.006, a * 0.055 + b * 0.030) * mix(0.35, 1.0, near);
	vec3 c = vec3(0.0);
	for (int i = 0; i < 4; i++) {
		c += min(textureLod(planar_tex, uv + vec2(b * 0.004, (float(i) - 1.5) * 0.011), 0.0).rgb, vec3(3.0));
	}
	float graze = pow(1.0 - clamp((cam.y - wpos.y) / d, 0.0, 1.0), 3.0);
	return c * 0.25 * mix(0.16, 0.62, graze);
}
