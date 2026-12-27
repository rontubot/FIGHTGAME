shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Público de las gradas (MultiMesh). Sin clips de animación: cada persona es un cuerpo que salta y levanta los
// brazos según la emoción real del combate (`excitement`), con su propio ritmo, retraso y aguante.
// CUSTOM0.xyz = desplazamiento de cada vértice desde la postura tranquila hasta la de celebración.
// INSTANCE_CUSTOM = (fase, energía propia, retraso, tono de ropa)

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform float excitement : hint_range(0.0, 1.4) = 0.15;
uniform float crowd_time = 0.0;

varying vec3 v_tint;

void vertex() {
	float phase = INSTANCE_CUSTOM.x * 6.2831;
	float energy = mix(0.55, 1.25, INSTANCE_CUSTOM.y);
	float drive = clamp(excitement * energy - INSTANCE_CUSTOM.z * 0.35, 0.0, 1.3);

	// Brazos: suben con la emoción y tiemblan al ritmo de cada uno
	float pump = 0.5 + 0.5 * sin(crowd_time * (5.2 + INSTANCE_CUSTOM.y * 3.4) + phase);
	float arms = smoothstep(0.22, 0.85, drive) * mix(0.62, 1.0, pump);
	arms = max(arms, smoothstep(0.10, 0.45, drive) * 0.16 * pump);
	VERTEX += CUSTOM0.xyz * arms;

	// Salto balístico (parábola): subir, flotar y caer, con las rodillas absorbiendo el aterrizaje
	float cyc = fract(crowd_time * (1.55 + INSTANCE_CUSTOM.x * 0.45) + INSTANCE_CUSTOM.z * 3.0);
	float hop = 4.0 * cyc * (1.0 - cyc);
	float jump = smoothstep(0.50, 1.0, drive) * 0.24;
	float h = clamp(VERTEX.y / 1.75, 0.0, 1.1);
	VERTEX.y += hop * jump - (1.0 - hop) * jump * 0.35 * h;

	// Balanceo del peso: los pies quedan clavados y la cabeza es la que más se mueve
	float sway = h * h * mix(0.022, 0.075, clamp(drive, 0.0, 1.0));
	VERTEX.x += sin(crowd_time * 1.25 + phase) * sway;
	VERTEX.z += sin(crowd_time * 1.75 + phase * 1.7) * sway * 0.8 + h * h * drive * 0.10;

	float t = INSTANCE_CUSTOM.w;
	v_tint = mix(vec3(0.62, 0.66, 0.78), vec3(1.10, 0.92, 0.78), t) * mix(0.70, 1.12, fract(t * 7.31));
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	ALBEDO = tex.rgb * v_tint;
	ROUGHNESS = 0.86;
	SPECULAR = 0.25;
}
