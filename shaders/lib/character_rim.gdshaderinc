// Luz de borde de los personajes. HumanoidSkeletonDriver la tiñe con la luz dominante que les llega en cada momento.

uniform vec3 rim_color = vec3(0.55, 0.65, 0.80);
uniform vec3 rim_dir = vec3(0.0, 1.0, 0.0); // hacia la luz, en espacio de mundo
uniform float rim_strength : hint_range(0.0, 2.0) = 0.30;

// `n` y `v` en espacio de vista. `width`: 0 = filo estrecho (piel), 1 = pelusa ancha (tela)
vec3 character_rim(vec3 n, vec3 v, mat4 inv_view, float width) {
	float f = 1.0 - clamp(abs(dot(n, v)), 0.0, 1.0);
	float edge = pow(f, mix(4.4, 3.4, width));
	vec3 wn = normalize((inv_view * vec4(n, 0.0)).xyz);
	// Solo por el lado de la luz (rodear toda la silueta parece un dibujo) y casi nula en lo que mira al suelo
	float facing = mix(0.08, 1.0, smoothstep(-0.2, 0.9, dot(wn, rim_dir)));
	return rim_color * (edge * facing * smoothstep(-0.95, 0.15, wn.y) * rim_strength);
}
