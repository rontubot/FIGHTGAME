shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Estela de gota de lluvia cinematográfica con desvanecimiento vertical y núcleo especular suave.
// Ultraligera (100% compatible con WebGL2 y Forward+).

uniform vec4 streak_color : source_color = vec4(0.74, 0.86, 0.96, 0.36);
uniform float tilt_x : hint_range(-0.4, 0.4) = 0.09;

void vertex() {
	// Billboard alineado verticalmente hacia cámara (FIXED_Y) con ligera inclinación coherente al viento
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 obj_pos = MODEL_MATRIX[3].xyz;
	vec3 to_cam = cam_pos - obj_pos;
	to_cam.y = 0.0;
	float len_sq = dot(to_cam, to_cam);
	vec3 z_axis = (len_sq > 0.0001) ? normalize(to_cam) : vec3(0.0, 0.0, 1.0);
	vec3 y_axis = normalize(vec3(tilt_x, 1.0, tilt_x * 0.45));
	vec3 x_axis = normalize(cross(y_axis, z_axis));
	z_axis = normalize(cross(x_axis, y_axis));

	vec3 scale_v = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	mat4 bb_model = mat4(
		vec4(x_axis * scale_v.x, 0.0),
		vec4(y_axis * scale_v.y, 0.0),
		vec4(z_axis * scale_v.z, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb_model;
}

void fragment() {
	// Perfil suave de gota: núcleo brillante abajo y estela fina difuminada hacia arriba
	float dx = abs(UV.x - 0.5) * 2.0;
	float width_mask = smoothstep(1.0, 0.12, dx);
	float vert_fade = smoothstep(0.0, 0.18, UV.y) * smoothstep(1.0, 0.22, UV.y);
	float head_boost = smoothstep(0.55, 0.92, UV.y) * 0.45;
	float alpha = width_mask * vert_fade * streak_color.a;
	ALBEDO = streak_color.rgb * (1.0 + head_boost);
	ALPHA = alpha;
}
