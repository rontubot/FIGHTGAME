// Cáusticas: la luz que el agua en movimiento devuelve a cascos, pilotes y muros.
// Requiere surface_common.gdshaderinc. Con caustic_strength = 0 no cuestan nada.

uniform float caustic_strength : hint_range(0.0, 16.0) = 0.0;
uniform vec3 caustic_color : source_color = vec3(0.52, 0.74, 0.92);
uniform float caustic_level = 0.0;  // altura del agua (m)
uniform float caustic_reach = 2.0;  // hasta dónde sube la luz (m)
uniform float caustic_puddles : hint_range(0.0, 1.0) = 0.0;  // 0 = agua abierta; si no, puddle_coverage del suelo

// Red de líneas finas que se cruzan y se deforman (0..1). `p` en metros
float sf_caustic_net(vec2 p, float t) {
	// Deformación lenta y amplia: sin ella se nota que el dibujo se repite cada 2 m
	vec2 k = p * 3.0 + 2.6 * vec2(noise2d(p * 0.55 + t * 0.06), noise2d(p * 0.55 + vec2(31.7, 12.3) - t * 0.05));
	float fade = 1.0 - smoothstep(0.25, 1.1, max(length(dFdx(k)), length(dFdy(k))));
	vec2 q = mod(k, TAU) - 250.0;
	vec2 i = q;
	float c = 1.0;
	for (int n = 0; n < 4; n++) {
		float tt = t * (1.0 - 3.5 / float(n + 1));
		i = q + vec2(cos(tt - i.x) + sin(tt + i.y), sin(tt - i.y) + cos(tt + i.x));
		c += 1.0 / length(vec2(q.x / (sin(i.x + tt) / 0.005), q.y / (cos(i.y + tt) / 0.005)));
	}
	c = clamp(pow(abs(1.17 - pow(c / 4.0, 1.4)), 8.0), 0.0, 1.0);
	c = smoothstep(0.10, 0.85, c);
	return mix(0.10, c, fade); // de lejos queda su brillo medio, sin parpadeo
}

// Luz que se suma a una pared. `uv_m`: coordenadas de la pared en metros
vec3 sf_caustics(vec3 wp, vec3 n, vec2 uv_m) {
	float h = wp.y - caustic_level;
	if (caustic_strength <= 0.0 || h < 0.0 || h > caustic_reach) {
		return vec3(0.0);
	}
	float fade = 1.0 - h / caustic_reach;
	fade *= fade;
	if (caustic_puddles > 0.0) {
		// El mismo ruido que coloca los charcos en wet_asphalt_puddles, medido al pie de la pared
		vec2 foot = (wp.xz + n.xz * 1.3) * 0.28 + vec2(1.4, -2.6);
		float puddle = 0.64 * noise2d(foot) + 0.36 * noise2d(foot * 2.13 + vec2(13.7, 7.3));
		fade *= smoothstep(-0.14, 0.06, puddle - (1.0 - caustic_puddles));
	}
	if (fade <= 0.01) {
		return vec3(0.0);
	}
	return caustic_color * caustic_strength * fade * sf_caustic_net(uv_m * vec2(1.0, 1.5), TIME * 0.7);
}
