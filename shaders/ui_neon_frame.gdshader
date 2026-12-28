shader_type canvas_item;
render_mode unshaded;
// Marco de tubo de neón alrededor de un panel: vidrio con núcleo claro, halo, y el hueco entre electrodos abajo a la derecha.

uniform vec2 box_size = vec2(200.0, 80.0);
uniform float halo_px = 26.0;
uniform float radius = 10.0;
uniform float tube_px = 1.7;
uniform vec4 accent : source_color = vec4(0.2, 1.0, 0.5, 1.0);
uniform vec4 fill : source_color = vec4(0.02, 0.03, 0.04, 0.8);
uniform float power = 1.0;
uniform float gap_px = 16.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = UV * (box_size + 2.0 * halo_px) - halo_px - box_size * 0.5;
	vec2 q = abs(p) - box_size * 0.5 + radius;
	float sd = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
	float d = abs(sd);
	float px = max(fwidth(sd), 0.001);

	// Hueco entre los dos electrodos
	float gap = 1e3;
	if (gap_px > 0.0 && p.y > box_size.y * 0.25) {
		gap = abs(p.x - (box_size.x * 0.5 - radius - 34.0)) - gap_px * 0.5;
	}
	float glass = smoothstep(-px, px, gap);
	float cap = glass * (1.0 - smoothstep(5.0 - px, 5.0 + px, gap));

	float inside = 1.0 - smoothstep(-px, px, sd);
	float body = (1.0 - smoothstep(tube_px - px * 0.6, tube_px + px * 0.6, d)) * glass;
	float core = 1.0 - smoothstep(0.0, tube_px, d);
	float reach = clamp(gap * 0.06 + 0.7, 0.15, 1.0);
	float halo = (0.40 * exp(-d * 0.26) + 0.20 * exp(-d * 0.085)) * smoothstep(halo_px, halo_px * 0.3, d) * reach;

	vec3 dead = vec3(0.17, 0.21, 0.21) * (0.8 + 0.6 * core);
	vec3 live = mix(accent.rgb, mix(accent.rgb, vec3(1.0), 0.80), core);
	vec3 tube = mix(mix(dead, live, clamp(power, 0.0, 1.0)), vec3(0.035), cap);

	vec4 col = vec4(fill.rgb, fill.a * inside);
	float ha = halo * power;
	col = vec4(mix(col.rgb, accent.rgb, ha / max(ha + col.a * (1.0 - ha), 0.0001)), ha + col.a * (1.0 - ha));
	col = vec4(mix(col.rgb, tube, body), body + col.a * (1.0 - body));
	COLOR = vec4(col.rgb, col.a * tint.a);
}
