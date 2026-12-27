shader_type spatial;
render_mode depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Pelo y barba: recorte por alfa como antes, brillo apagado y la misma luz de borde que el cuerpo.
#include "res://shaders/lib/character_rim.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float normal_scale = 1.0;
uniform float base_roughness = 0.78;
uniform float base_specular = 0.34;
uniform float cutoff = 0.16;

void fragment() {
	vec4 t = texture(albedo_tex, UV) * albedo_color;
	ALBEDO = t.rgb;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	ROUGHNESS = base_roughness;
	SPECULAR = base_specular;
	EMISSION = character_rim(NORMAL, VIEW, INV_VIEW_MATRIX, 0.6) * 0.35;
}
