// Reflexión planar: lee la imagen de la cámara espejada que mantiene PlanarReflection.gd.
// Sin ese nodo (web, calidades bajas) planar_amount vale 0 y manda la sonda de reflexión.
// Requiere surface_common.gdshaderinc.

uniform sampler2D planar_tex : filter_linear, repeat_disable, hint_default_black;
uniform float planar_amount : hint_range(0.0, 1.0) = 0.0;
// El agua real refleja muy poco de frente; de noche hace falta exagerarlo para leer las siluetas
uniform float planar_gain : hint_range(1.0, 8.0) = 3.2;

vec3 pr_tap(vec2 uv) {
	// El tope evita que un neón muy intenso queme el charco
	vec3 c = clamp(textureLod(planar_tex, uv, 0.0).rgb, 0.0, 64.0) * planar_gain;
	return c / (1.0 + max(c.r, max(c.g, c.b)) * 0.06);
}

// `slope`: inclinación del agua en el mundo (xz). `blur`: 0 espejo, 1 suelo solo húmedo
vec3 pr_reflect(vec2 screen_uv, vec2 slope, float blur) {
	vec2 uv = vec2(1.0 - screen_uv.x, screen_uv.y) + slope * vec2(0.06, 0.10);
	if (blur < 0.04) {
		return pr_tap(uv);
	}
	// A ras de suelo la rugosidad estira el reflejo en vertical, como la luz en una calle mojada.
	// El desfase por píxel convierte las copias en una mancha continua
	float j = hash21(floor(screen_uv * vec2(textureSize(planar_tex, 0)) * 2.0)) - 0.5;
	vec2 s = vec2(0.010, 0.060) * blur;
	vec3 c = vec3(0.0);
	for (int i = 0; i < 6; i++) {
		float k = (float(i) + 0.5 + j) / 3.0 - 1.0;
		c += pr_tap(uv + s * vec2(sin(k * 9.0), k)) * (1.0 - 0.6 * abs(k));
	}
	return c / 4.2;
}
