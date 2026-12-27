shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, unshaded;

// Cono de luz volumétrico cinematográfico con calado profundo y desenfoque suave:
// - Bordes completamente difuminados por ángulo de vista (Fresnel) -> cero silueta poligonal dura.
// - Desvanecimiento vertical suave desde el foco hacia el suelo.
// - Neblina de lluvia sutil animada atravesando el haz de luz.
// - Atenuación automática por proximidad a la cámara para jamás cortar la pantalla al pasar debajo.
// - Compatible 100% con Forward+ (Desktop) y gl_compatibility (WebGL2) con costo mínimo.

uniform vec3 beam_color : source_color = vec3(0.85, 0.90, 1.0);
uniform float intensity : hint_range(0.0, 1.5) = 0.24;
uniform float edge_softness : hint_range(1.0, 6.0) = 3.2;
uniform float vertical_falloff : hint_range(0.8, 4.0) = 1.85;
uniform float mist_amount : hint_range(0.0, 0.8) = 0.26;
uniform float near_cam_fade_start : hint_range(0.5, 4.0) = 1.4;
uniform float near_cam_fade_end : hint_range(2.0, 8.0) = 4.4;

varying float v_cam_dist;
varying float v_height_t;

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

void vertex() {
	vec4 vp = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	v_cam_dist = length(vp.xyz);
	// En CylinderMesh el lateral ocupa solo la mitad de la textura: UV.y = 0 arriba (foco) y 0.5 abajo (suelo)
	v_height_t = UV.y * 2.0;
}

void fragment() {
	// 1. Calado y desenfoque radial extremo en los bordes del cono (dot(N, V)^edge_softness -> 0 exacto en la silueta)
	float ndotv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float edge_feather = pow(ndotv, edge_softness);

	// 2. Atenuación vertical natural: nace suavemente en la bombilla y se disuelve progresivamente antes del suelo
	float top_soft = smoothstep(0.0, 0.14, v_height_t);
	float bottom_soft = pow(clamp(1.0 - v_height_t, 0.0, 1.0), vertical_falloff);
	float vert_mask = top_soft * bottom_soft;

	// 3. Núcleo más denso cerca del foco + halo muy difuso en el cuerpo del haz
	float core_boost = 1.0 + exp(-v_height_t * 5.2) * 0.85;

	// 4. Micro-turbulencia atmosférica de lluvia y bruma cruzando el cono de luz
	float mist1 = noise2(vec2(UV.x * 5.0 + TIME * 0.06, v_height_t * 2.8 - TIME * 0.38));
	float mist2 = noise2(vec2(UV.x * 11.0 - TIME * 0.09, v_height_t * 5.5 - TIME * 0.62));
	float mist = mix(1.0 - mist_amount, 1.0 + mist_amount * 0.45, mist1 * 0.65 + mist2 * 0.35);

	// 5. Desvanecimiento suave al acercarse la cámara (nunca atraviesa la lente como un polígono)
	float cam_fade = smoothstep(near_cam_fade_start, near_cam_fade_end, v_cam_dist);

	float alpha = clamp(edge_feather * vert_mask * core_boost * mist * cam_fade * intensity, 0.0, 0.72);
	// En blend_add Godot ya multiplica ALBEDO * ALPHA; no multiplicar dos veces
	ALBEDO = beam_color;
	ALPHA = alpha;
}
