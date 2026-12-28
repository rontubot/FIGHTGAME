shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// Haz del faro: dos láminas cruzadas. UV.x recorre el haz desde la linterna y UV.y lo ancho.
uniform vec3 tint : source_color = vec3(1.0, 0.92, 0.74);

void fragment() {
	// Una lámina vista de canto sería una raya brillante: se apaga
	float facing = smoothstep(0.02, 0.25, abs(dot(normalize(NORMAL), normalize(VIEW))));
	float side = 1.0 - abs(UV.y * 2.0 - 1.0);
	ALBEDO = tint * side * side * pow(clamp(1.0 - UV.x, 0.0, 1.0), 1.8) * 0.20 * facing;
}
