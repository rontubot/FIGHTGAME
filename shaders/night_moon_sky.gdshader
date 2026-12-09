shader_type sky;

// Cielo nocturno lluvioso con luna llena visible, halo atmosférico plateado y nubes de tormenta en movimiento.
// Compatible 100% con Forward+ (Vulkan) y gl_compatibility (WebGL2).

uniform vec3 moon_direction = vec3(0.10, 0.36, -0.927);
uniform vec3 zenith_color : source_color = vec3(0.014, 0.024, 0.046);
uniform vec3 horizon_color : source_color = vec3(0.055, 0.088, 0.138);
uniform vec3 moon_color : source_color = vec3(0.88, 0.93, 1.0);
uniform float moon_size : hint_range(0.01, 0.08) = 0.036;
uniform float cloud_speed : hint_range(0.0, 0.2) = 0.018;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.52;
	for (int i = 0; i < 4; i++) {
		v += a * noise2(p);
		p = p * 2.06 + vec2(17.3, 9.1);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 mdir = normalize(moon_direction);

	// 1. Gradiente atmosférico nocturno (horizonte urbano brumoso -> cenit azul medianoche)
	float up_t = clamp(dir.y, 0.0, 1.0);
	vec3 sky_col = mix(horizon_color, zenith_color, pow(up_t, 0.55));
	// Suelo por debajo del horizonte oscuro para reflejos limpios
	if (dir.y < 0.0) {
		sky_col = mix(horizon_color * 0.55, zenith_color * 0.45, clamp(-dir.y * 3.0, 0.0, 1.0));
	}

	// 2. Nubes de tormenta nocturnas proyectadas sobre la bóveda celeste
	float cloud_density = 0.0;
	if (dir.y > 0.02) {
		vec2 cloud_uv = dir.xz / (dir.y + 0.26) * 0.85;
		vec2 drift = vec2(TIME * cloud_speed, TIME * cloud_speed * 0.42);
		float n1 = fbm(cloud_uv + drift);
		float n2 = fbm(cloud_uv * 2.1 - drift * 0.65 + vec2(4.2, 8.7));
		cloud_density = smoothstep(0.36, 0.78, n1 * 0.68 + n2 * 0.32) * smoothstep(0.02, 0.20, dir.y);
	}

	// 3. Luna llena con textura sutil de cráteres y halo plateado difuso atravesando las nubes
	float m_dot = dot(dir, mdir);
	float m_ang = acos(clamp(m_dot, -1.0, 1.0));

	// Disco lunar nítido con mares/cráteres lunares visibles (sin quemarse en blanco plano)
	float moon_disc = 1.0 - smoothstep(moon_size * 0.88, moon_size * 1.03, m_ang);
	vec3 m_right = normalize(cross(vec3(0.0, 1.0, 0.0), mdir));
	vec3 m_up = cross(mdir, m_right);
	vec2 m_uv = vec2(dot(dir, m_right), dot(dir, m_up)) / max(0.001, moon_size);
	float maria = fbm(m_uv * 1.85 + vec2(1.9, 4.3));
	float micro = fbm(m_uv * 4.6 + vec2(7.2, 2.8));
	float limb = clamp(1.0 - dot(m_uv, m_uv) * 0.24, 0.68, 1.0);
	float crater_shade = mix(0.56, 1.04, smoothstep(0.24, 0.78, maria * 0.72 + micro * 0.28)) * limb;
	vec3 moon_surface = moon_color * crater_shade;

	// Doble halo atmosférico plateado (resplandor cercano + corona amplia en niebla de lluvia)
	float halo_tight = exp(-m_ang * 18.0) * 0.46;
	float halo_wide = exp(-m_ang * 3.8) * 0.22;
	float cloud_silver = cloud_density * exp(-m_ang * 2.8) * 0.38;

	// Las nubes oscurecen parcialmente el disco lunar y brillan con borde plateado alrededor
	float cloud_occlude = 1.0 - cloud_density * 0.58;
	vec3 cloud_col = mix(vec3(0.022, 0.032, 0.048), vec3(0.11, 0.16, 0.24), clamp(halo_wide * 2.5 + 0.18, 0.0, 1.0));
	sky_col = mix(sky_col, cloud_col, cloud_density * 0.76);

	sky_col += moon_color * (halo_tight * (0.45 + 0.55 * cloud_occlude) + halo_wide + cloud_silver);
	sky_col = mix(sky_col, moon_surface * 1.18, moon_disc * (0.42 + 0.58 * cloud_occlude));

	COLOR = sky_col;
}
