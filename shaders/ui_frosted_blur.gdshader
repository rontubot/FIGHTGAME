shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_lod : hint_range(0.0, 4.0) = 2.4;
uniform vec4 tint_color : source_color = vec4(0.02, 0.03, 0.045, 0.72);

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 bg = textureLod(screen_texture, uv, blur_lod).rgb * 0.40;
	bg += textureLod(screen_texture, clamp(uv + vec2(0.004, 0.003), vec2(0.001), vec2(0.999)), blur_lod).rgb * 0.15;
	bg += textureLod(screen_texture, clamp(uv - vec2(0.004, 0.003), vec2(0.001), vec2(0.999)), blur_lod).rgb * 0.15;
	bg += textureLod(screen_texture, clamp(uv + vec2(-0.004, 0.003), vec2(0.001), vec2(0.999)), blur_lod).rgb * 0.15;
	bg += textureLod(screen_texture, clamp(uv + vec2(0.004, -0.003), vec2(0.001), vec2(0.999)), blur_lod).rgb * 0.15;

	float vig = smoothstep(0.25, 0.95, length(uv - vec2(0.5)));
	vec3 final_col = mix(bg, tint_color.rgb, clamp(tint_color.a + vig * 0.18, 0.0, 0.94));
	COLOR = vec4(final_col, 1.0);
}
