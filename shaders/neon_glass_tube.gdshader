shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Shader físico de tubo de vidrio neón real:
// - Encendido: núcleo central blanco incandescente (N·V alto) y borde del tubo saturado en verde/blanco neón (efecto Fresnel real).
// - Apagado / fallando: se revela el tubo de vidrio oscuro mojado con reflejo especular nítido de la lluvia y chisporroteo tenue.
uniform vec3 neon_color : source_color = vec3(0.14, 1.0, 0.46);
uniform vec3 core_color : source_color = vec3(0.95, 1.0, 0.96);
uniform vec3 glass_off_color : source_color = vec3(0.08, 0.14, 0.11);
uniform float power : hint_range(0.0, 1.5) = 1.0;
uniform float emission_strength : hint_range(0.0, 10.0) = 4.6;
uniform float plasma_flicker = 0.0;

void fragment() {
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	// Núcleo incandescente más brillante en el centro cilíndrico del tubo y halo saturado en el contorno de vidrio
	float core_mask = pow(ndv, 1.65);
	float rim_mask = pow(1.0 - ndv, 2.2);

	float p = clamp(power, 0.0, 1.45);
	float on_curve = smoothstep(0.02, 0.95, p);

	// Variación sutil de plasma gaseoso a lo largo del tubo cuando el balasto está inestable
	float gas_ripple = 1.0 + sin(TIME * 48.0 + UV.x * 16.0) * 0.08 * plasma_flicker;

	vec3 lit_tube = mix(neon_color, core_color, core_mask * 0.34);
	// Cuando el neón está apagado o en caída de voltaje se ve vidrio mojado oscuro con leve residuo fosforescente
	vec3 off_tube = glass_off_color + neon_color * (0.04 + rim_mask * 0.07);

	ALBEDO = mix(off_tube, lit_tube, on_curve);
	ROUGHNESS = mix(0.09, 0.16, on_curve);
	METALLIC = 0.05;
	SPECULAR = 0.92;

	vec3 em_col = mix(neon_color * 1.15, core_color, core_mask * 0.30);
	EMISSION = em_col * (p * emission_strength * gas_ripple);
}
