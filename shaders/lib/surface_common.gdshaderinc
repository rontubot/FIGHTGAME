// Biblioteca común de superficies: ruido procedural, normales filtradas y rugosidad sin destellos.
// Compatible con Forward+ y gl_compatibility (WebGL2).

// --- Ruido -------------------------------------------------------------------

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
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

// Tres capas giradas entre sí para que no se alineen con la cuadrícula ni con la textura (0..1)
float sf_fbm(vec2 p) {
	const mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	float n = 0.54 * noise2d(p);
	p = rot * p * 2.07 + vec2(17.3, 9.1);
	n += 0.29 * noise2d(p);
	p = rot * p * 2.11 + vec2(5.7, 23.9);
	return n + 0.17 * noise2d(p);
}

// --- Normales ----------------------------------------------------------------

// 1 cuando una onda (fase en radianes) se ve con detalle, 0 cuando ya no cabe en un píxel
float sf_wave_fade(float phase) {
	return 1.0 - smoothstep(0.7, 2.4, fwidth(phase));
}

// El paralaje se retira cuando su relieve baja del píxel: de lejos solo añade ruido
float sf_parallax_fade(sampler2D tex, vec2 uv) {
	vec2 texels = uv * vec2(textureSize(tex, 0));
	return 1.0 - smoothstep(0.8, 2.6, sqrt(length(dFdx(texels)) * length(dFdy(texels))));
}

// Normal tangente del mapa. `variance` devuelve el relieve que las mipmaps han promediado y ya no se ve
vec3 sf_sample_normal(sampler2D tex, vec2 uv, float strength, out float variance) {
	vec2 texels = uv * vec2(textureSize(tex, 0));
	float footprint = sqrt(max(length(dFdx(texels)) * length(dFdy(texels)), 0.0001));
	float lost = clamp(1.0 - 1.0 / max(footprint, 1.0), 0.0, 1.0);
	vec2 n = (texture(tex, uv).xy * 2.0 - 1.0) * strength;
	variance = strength * strength * (0.0015 + 0.05 * lost);
	return normalize(vec3(n, sqrt(max(0.05, 1.0 - clamp(dot(n, n), 0.0, 0.95)))));
}

// Grano fino que solo existe de cerca; se apaga antes de poder parpadear. `p` en metros
vec2 sf_detail_slope(vec2 p, float freq) {
	vec2 q = p * freq;
	float px = max(length(dFdx(q)), length(dFdy(q)));
	float fade = 1.0 - smoothstep(0.18, 0.55, px);
	if (fade <= 0.0) {
		return vec2(0.0);
	}
	float c = noise2d(q);
	return vec2(c - noise2d(q + vec2(0.5, 0.0)), c - noise2d(q + vec2(0.0, 0.5))) * fade;
}

// --- Rugosidad ---------------------------------------------------------------

// Convierte en rugosidad el relieve más fino que un píxel: el brillo se reparte en vez de parpadear.
// `variance` llega de sf_sample_normal; el resto se mide en pantalla sobre la normal final
float sf_filter_roughness(float roughness, vec3 world_n, float variance) {
	vec3 dx = dFdx(world_n);
	vec3 dy = dFdy(world_n);
	float screen_var = min(0.6 * (dot(dx, dx) + dot(dy, dy)), 0.20);
	float a = roughness * roughness;
	return clamp(sqrt(sqrt(a * a + variance + screen_var)), 0.0, 1.0);
}
