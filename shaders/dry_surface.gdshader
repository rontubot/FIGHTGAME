shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Superficie seca con textura PBR (Albedo + Normal + ORM) proyectada en coordenadas de mundo.
// La base tangente sale de la normal real, así que vale para muros girados en cualquier ángulo (La Jaula).

#include "res://shaders/lib/surface_common.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(0.5);
uniform float uv_scale = 0.35;
uniform float normal_strength : hint_range(0.0, 2.5) = 1.0;
uniform float roughness_scale : hint_range(0.0, 1.5) = 1.0;
uniform float grime : hint_range(0.0, 1.0) = 0.5;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n_w = normalize(world_normal);
	bool flat_face = abs(n_w.y) > 0.65;
	vec3 T_w = flat_face ? vec3(1.0, 0.0, 0.0) : normalize(cross(vec3(0.0, 1.0, 0.0), n_w));
	vec3 B_w = flat_face ? vec3(0.0, 0.0, 1.0) : vec3(0.0, -1.0, 0.0);
	vec2 wm = vec2(dot(world_pos, T_w), dot(world_pos, B_w));
	vec2 uv = wm * uv_scale;

	float n_var;
	vec3 tn = sf_sample_normal(normal_tex, uv, normal_strength, n_var);
	vec3 orm = texture(orm_tex, uv).rgb;
	tn = normalize(vec3(tn.xy + sf_detail_slope(wm, 130.0) * 0.30, tn.z));
	vec3 wn = normalize(T_w * tn.x + B_w * tn.y + n_w * tn.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	float macro = sf_fbm(wm * 0.31 + vec2(3.7, 8.2));
	float stain = smoothstep(0.52, 0.74, sf_fbm(wm * 0.85 + vec2(21.4, 2.9))) * grime;
	ALBEDO = texture(albedo_tex, uv).rgb * tint * mix(1.0 - 0.30 * grime, 1.0 + 0.24 * grime, macro) * (1.0 - 0.28 * stain);
	float rough = orm.g * roughness_scale + (macro - 0.5) * 0.18 - stain * 0.14;
	ROUGHNESS = sf_filter_roughness(clamp(rough, 0.30, 0.97), wn, n_var);
	METALLIC = 0.0;
	SPECULAR = 0.5;
	AO = clamp(orm.r, 0.35, 1.0);
	AO_LIGHT_AFFECT = 0.4;
}
