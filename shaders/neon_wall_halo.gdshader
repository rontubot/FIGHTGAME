shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Halo volumétrico suave detrás y alrededor de los tubos de neón (visible tanto en Forward+ como en WebGL2)
uniform vec3 halo_color : source_color = vec3(0.14, 1.0, 0.48);
uniform float intensity : hint_range(0.0, 2.0) = 0.72;
uniform float softness : hint_range(0.8, 4.0) = 2.1;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float d = length(p * vec2(0.92, 1.02));
	float glow = pow(clamp(1.0 - d, 0.0, 1.0), softness);
	float core = pow(clamp(1.0 - d * 1.55, 0.0, 1.0), 2.2) * 0.55;
	float a = clamp((glow + core) * intensity, 0.0, 1.0);
	ALBEDO = halo_color * a;
	ALPHA = a;
}
