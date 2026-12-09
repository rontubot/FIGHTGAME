shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Gota de agua redonda translúcida con brillo especular (elimina por completo los cuadros blancos en salpicaduras)
uniform vec4 drop_color : source_color = vec4(0.76, 0.92, 0.98, 0.78);
uniform float opacity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	// Billboard limpio hacia la cámara en Forward+ y WebGL2
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(INV_VIEW_MATRIX[0].xyz * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[1].xyz * length(MODEL_MATRIX[1].xyz), 0.0),
		vec4(INV_VIEW_MATRIX[2].xyz * length(MODEL_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	// Ligera forma de lágrima alargada verticalmente
	p.x *= 1.18;
	float d = length(p);
	float body = 1.0 - smoothstep(0.55, 0.98, d);
	float highlight = exp(-pow(length(p - vec2(-0.22, -0.24)) / 0.28, 2.0));
	float rim = smoothstep(0.35, 0.82, d) * body;

	vec3 col = drop_color.rgb * (0.75 + rim * 0.45) + vec3(0.45, 0.52, 0.56) * highlight;
	float a = clamp(body * drop_color.a * opacity, 0.0, 1.0);
	ALBEDO = col;
	ALPHA = a;
}
