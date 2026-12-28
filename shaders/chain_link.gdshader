shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx, shadows_disabled;

// Malla de alambre en rombos. De lejos se funde en un velo tenue en vez de parpadear. UV en metros.

void fragment() {
	vec2 p = vec2(UV.x + UV.y, UV.x - UV.y) / 0.085;
	vec2 px = fwidth(p);
	vec2 d = abs(fract(p) - 0.5);
	vec2 wire = smoothstep(vec2(0.44) - px, vec2(0.46), d);
	float lod = smoothstep(0.30, 0.90, max(px.x, px.y));
	ALPHA = mix(max(wire.x, wire.y), 0.16, lod);
	ALBEDO = vec3(0.30, 0.32, 0.34);
	METALLIC = 0.6;
	ROUGHNESS = 0.5;
}
