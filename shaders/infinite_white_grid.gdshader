shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Piso blanco infinito cuadriculado estilo cuarto de entrenamiento / editor de escenarios.
// Usa coordenadas de mundo (`world_pos.xz`) y derivadas `fwidth` para líneas nítidas sin aliasing
// y desvanecimiento limpio al horizonte blanco infinito (ultra ligero en WebGL2 y Forward+).

#include "res://shaders/lib/surface_common.gdshaderinc"

uniform vec3 base_color : source_color = vec3(0.955, 0.962, 0.974);
uniform vec3 minor_line_color : source_color = vec3(0.80, 0.83, 0.87);
uniform vec3 major_line_color : source_color = vec3(0.60, 0.65, 0.72);
uniform vec3 origin_axis_color : source_color = vec3(0.24, 0.68, 0.84);
uniform float minor_spacing = 1.0;
uniform float major_spacing = 5.0;
uniform float fade_start = 42.0;
uniform float fade_end = 105.0;

varying vec3 world_pos;

float grid_line(vec2 coord, float spacing, float thickness) {
	vec2 p = coord / spacing;
	vec2 grid = abs(fract(p - 0.5) - 0.5) / max(fwidth(p), vec2(0.0008));
	float d = min(grid.x, grid.y);
	return 1.0 - clamp((d - thickness) * 1.15, 0.0, 1.0);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = world_pos.xz;
	float cam_dist = length((INV_VIEW_MATRIX[3].xyz - world_pos).xz);
	float dist_fade = 1.0 - smoothstep(fade_start, fade_end, cam_dist);

	float minor_g = grid_line(wp, minor_spacing, 0.45) * 0.68;
	float major_g = grid_line(wp, major_spacing, 0.85);

	// Sutil cruz central en el origen (0, 0) como referencia espacial del editor
	vec2 ax = abs(wp) / max(fwidth(wp), vec2(0.001));
	float origin_line = (1.0 - clamp((min(ax.x, ax.y) - 1.1) * 1.1, 0.0, 1.0)) * (1.0 - smoothstep(8.0, 26.0, length(wp)));

	vec3 col = base_color;
	col = mix(col, minor_line_color, minor_g * dist_fade);
	col = mix(col, major_line_color, major_g * dist_fade);
	col = mix(col, origin_axis_color, origin_line * 0.55 * dist_fade);

	// Desgaste muy leve para que el suelo no parezca plástico liso; se apaga con la distancia
	float wear = (sf_fbm(wp * 0.7) - 0.5) * dist_fade;
	ALBEDO = col * (1.0 + wear * 0.12);
	ROUGHNESS = 0.72 + wear * 0.30;
	METALLIC = 0.0;
	SPECULAR = 0.25;
}
