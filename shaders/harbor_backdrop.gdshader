shader_type spatial;
// HarborBackdrop define FLAT_LIGHT en la web: cada luz con sombra volvería a dibujar la ciudad entera
#ifdef FLAT_LIGHT
render_mode unshaded, cull_back, fog_disabled, shadows_disabled;
#else
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
#endif

// Fondo del puerto: ciudad, muelles vecinos, grúas y barcos en mallas únicas, con las mismas técnicas que el resto del
// juego (texturas con relieve, rugosidad filtrada, humedad, óxido, cáusticas y luz real de luna, cielo y farolas cercanas).
// Las farolas lejanas y la bruma se calculan aquí: con luces reales no se podría pagar.
// UV en metros sobre cada cara, UV2 = (tipo de superficie, semilla), CUSTOM0 = (ancho y alto de la cara en metros, alturas de sombra de la fachada).

#include "res://shaders/lib/surface_common.gdshaderinc"
#include "res://shaders/lib/caustics.gdshaderinc"

uniform sampler2D metal_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D metal_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stone_orm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D plaster_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

uniform vec3 haze_color : source_color = vec3(0.115, 0.155, 0.225);
uniform float haze_density = 0.0040;
uniform float lamp_gain = 2.1;

varying vec3 wpos;
varying vec3 opos;
varying vec3 wnormal;
varying flat vec2 info;
varying flat vec2 dims;
varying vec2 occl; // alturas (m) hasta las que los vecinos tapan la luna y el cielo

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	opos = VERTEX;
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	info = UV2;
	dims = CUSTOM0.xy;
	occl = CUSTOM0.zw;
}

// Rótulos de las navieras: seis palabras de cinco letras en matriz de 3x5 (ATLAS, ORION, DELTA, NORTE, CORSA, TRIDE)
const int LETTERS[30] = int[30](11245, 29842, 4687, 11245, 25251, 31599, 15085, 29847, 31599, 15213, 15211, 29391, 4687, 29842, 11245, 15213, 31599, 15085, 29842, 29391, 29263, 31599, 15085, 25251, 11245, 29842, 15085, 29847, 15211, 29391);

vec3 window_tint(float h) {
	return h < 0.58 ? vec3(1.0, 0.66, 0.32) : (h < 0.86 ? vec3(0.86, 0.92, 1.0) : (h < 0.95 ? vec3(0.34, 0.80, 1.0) : vec3(1.0, 0.36, 0.45)));
}

// Rectángulo suave dentro de una celda: x = dentro (0..1), yz = pendiente del marco hacia dentro
vec3 inset(vec2 f, vec2 lo, vec2 hi, vec2 px) {
	vec2 w = px + 0.035;
	vec2 a = smoothstep(lo, lo + w, f);
	vec2 b = 1.0 - smoothstep(hi - w, hi, f);
	float m = a.x * a.y * b.x * b.y;
	vec2 slope = vec2(a.x * (1.0 - a.x) - b.x * (1.0 - b.x), a.y * (1.0 - a.y) - b.y * (1.0 - b.y)) * 4.0;
	float in_x = step(lo.x, f.x) * step(f.x, hi.x);
	float in_y = step(lo.y, f.y) * step(f.y, hi.y);
	return vec3(m, slope * vec2(in_y, in_x));
}

void fragment() {
	int kind = int(info.x + 0.5);
	float seed = info.y;
	vec3 paint = pow(max(COLOR.rgb, vec3(0.0)), vec3(2.2));
	vec3 gn = normalize(wnormal);
	vec2 uv = UV;
	float above = max(wpos.y + 1.75, 0.0);
	float px = max(length(dFdx(uv)), length(dFdy(uv))); // metros por píxel
	float close = 1.0 - smoothstep(0.03, 0.22, px);

	paint = pow(paint, vec3(0.86)) * 1.15;
	vec3 base = paint;
	vec3 tn = vec3(0.0, 0.0, 1.0);
	float n_var = 0.0;
	float rough = 0.6;
	float metal = 0.0;
	float ao = 1.0;
	float wear = 0.55; // cuánto óxido o desconche admite
	vec3 emit = vec3(0.0);
	vec2 shift = vec2(seed * 3.71, seed * 1.93);

	// Base tangente a partir de las propias UV: vale para cualquier cara, también las inclinadas
	vec3 dp1 = dFdx(wpos);
	vec3 dp2 = dFdy(wpos);
	vec2 du1 = dFdx(uv);
	vec2 du2 = dFdy(uv);
	vec3 p1 = cross(gn, dp1);
	vec3 p2 = cross(dp2, gn);
	vec3 T = p2 * du1.x + p1 * du2.x;
	vec3 B = p2 * du1.y + p1 * du2.y;
	float len = max(dot(T, T), dot(B, B));
	float inv = len > 1e-20 ? inversesqrt(len) : 0.0;

	if (kind == 1) {
		// --- Edificios: ladrillo, enfoscado, hormigón con ventanas corridas u oficinas de cristal
		float style = hash21(vec2(seed, 1.3)) * (dims.y < 16.0 ? 0.55 : 1.0);
		bool brick = style < 0.30;
		bool ribbon = style >= 0.50 && style < 0.70;
		bool glass = style >= 0.70;
		vec2 cell_size = brick ? vec2(3.2, 3.5) : (glass ? vec2(2.6, 3.7) : (ribbon ? vec2(5.0, 3.7) : vec2(2.7, 3.4)));
		cell_size.x = dims.x / max(round(dims.x / cell_size.x), 1.0); // vanos enteros: nunca una ventana cortada en la esquina
		vec2 g = uv / cell_size;
		vec2 cell = floor(g);
		vec2 f = fract(g);
		vec2 gpx = fwidth(g);
		float lod = smoothstep(0.35, 1.1, max(gpx.x, gpx.y));
		vec2 lo = glass ? vec2(0.05, 0.12) : (ribbon ? vec2(0.03, 0.36) : vec2(0.20, 0.26));
		vec2 hi = glass ? vec2(0.95, 0.94) : (ribbon ? vec2(0.97, 0.80) : vec2(0.80, 0.82));
		vec3 w = inset(f, lo, hi, gpx);
		w *= step(3.0, dims.x); // los machones de las esquinas no llevan ventanas
		float h = hash21(cell + vec2(seed * 17.0, gn.x * 7.0 + gn.z * 3.0));

		// Material: textura fina de cerca y la misma a gran escala, que es la que se aprecia desde el muelle
		vec2 q = uv + shift;
		vec3 big = texture(stone_albedo, q * 0.047).rgb / max(textureLod(stone_albedo, q, 9.0).rgb, vec3(0.01));
		float worn = pow(clamp(big.g, 0.3, 2.2), 1.8);
		float macro = sf_fbm(uv * 0.09 + shift);
		vec3 tint_b = mix(vec3(0.78, 0.86, 1.0), vec3(1.18, 1.0, 0.80), hash21(vec2(seed, 6.6))) * mix(0.65, 1.30, hash21(vec2(seed, 9.1)));
		vec3 brick_c = texture(brick_albedo, q * 0.42).rgb * 1.5;
		if (brick) {
			base = brick_c;
			tn = sf_sample_normal(brick_normal, q * 0.42, 1.2, n_var);
		} else if (glass) {
			base = vec3(0.13, 0.14, 0.155);
		} else {
			base = (ribbon ? texture(stone_albedo, q * 0.24).rgb * 1.15 : texture(plaster_albedo, q * 0.21).rgb * 0.30);
			tn = ribbon ? sf_sample_normal(stone_normal, q * 0.24, 1.4, n_var) : sf_sample_normal(plaster_normal, q * 0.21, 1.4, n_var);
			if (!ribbon) base = mix(base, brick_c * 0.8, smoothstep(0.60, 0.66, sf_fbm(uv * 0.17 + shift + 4.0))); // desconchones
		}
		base *= tint_b * worn * mix(0.55, 1.35, macro);
		// Cada planta y cada tramo tienen su propio tono
		float bay_n = ribbon ? 2.0 : 4.0;
		float bay_id = floor(g.x / bay_n);
		base *= mix(1.0, 0.80 + 0.40 * hash21(vec2(cell.y, seed)), 0.6) * (0.86 + 0.28 * hash21(vec2(bay_id, seed + 3.0)));

		// Salientes, en metros: forjado de cada planta, cornisa cada cinco, pilastras y balcones
		float floor_m = f.y * cell_size.y;
		bool major = mod(cell.y, 5.0) < 0.5;
		bool next_major = mod(cell.y + 1.0, 5.0) < 0.5;
		float balcony = (glass || ribbon) ? 0.0 : step(0.62, hash21(vec2(cell.x, seed * 3.1))) * step(1.0, cell.y) * step(3.0, dims.x);
		float bay_w = cell_size.x * bay_n;
		float bay_m = fract(g.x / bay_n) * bay_w;
		float pil_hw = glass ? 0.22 : 0.48;
		float edge_m = min(bay_m, bay_w - bay_m);
		float pilaster = 1.0 - smoothstep(pil_hw - px * 0.5, pil_hw + px * 0.5 + 0.02, edge_m);
		float ledge_h = (major ? 0.75 : 0.32) + balcony * 0.10;
		float ledge = 1.0 - smoothstep(ledge_h - px * 0.5, ledge_h + px * 0.5 + 0.02, floor_m);
		float rail = balcony * (1.0 - smoothstep(1.10 - px * 0.5, 1.12 + px * 0.5, floor_m)) * (1.0 - ledge);

		// Luz rasante de la luna sobre la bahía, en ejes de la fachada
		vec3 to_bay = normalize(vec3(-wpos.x, 0.0, -45.0 - wpos.z));
		vec3 moon = normalize(to_bay * 0.55 + vec3(0.10, 0.55, -0.75));
		vec3 tu = normalize(T);
		float facing = dot(moon, gn);
		float inv_z = 1.0 / max(facing, 0.22);
		float drop = max(moon.y, 0.0) * inv_z; // metros que baja la sombra por cada metro de saliente
		float side = dot(moon, tu) * inv_z;
		float soft = px * 0.6 + 0.06;
		float to_ledge = cell_size.y - floor_m;
		float sh = 1.0 - smoothstep(-soft, soft, to_ledge - drop * ((next_major ? 1.05 : 0.40) + balcony * 0.95));
		float to_pil = (side > 0.0 ? bay_w - bay_m : bay_m) - pil_hw;
		sh = max(sh, (1.0 - smoothstep(-soft, soft, to_pil - abs(side) * (glass ? 0.45 : 0.80))) * (1.0 - pilaster));
		// Hueco de la ventana: el dintel y la jamba le dan sombra
		float jamb = (side > 0.0 ? hi.x - f.x : f.x - lo.x) * cell_size.x;
		float reveal = max(1.0 - smoothstep(-soft, soft, (hi.y - f.y) * cell_size.y - drop * 0.45), 1.0 - smoothstep(-soft, soft, jamb - abs(side) * 0.45));
		sh = max(sh * (1.0 - ledge * 0.8), reveal * w.x);
		// Sombra que proyectan los edificios vecinos: por debajo de occl.x no llega la luna
		float cast = smoothstep(-0.8, 0.8, wpos.y - occl.x);
		float open_sky = mix(0.38, 1.0, smoothstep(-22.0, 6.0, wpos.y - occl.y));
		float moonlit = max(dot(normalize(tu * tn.x + vec3(0.0, tn.y, 0.0) + gn * max(tn.z, 0.3)), moon), 0.0) * (1.0 - sh) * cast;

		base *= 1.0 + 0.50 * max(ledge, pilaster) * (1.0 - lod);
		// Chorretones que nacen en cada cornisa
		float drip = smoothstep(0.42, 0.80, noise2d(vec2(uv.x * 1.3 + seed, uv.y * 0.07))) * (0.45 + 0.55 * smoothstep(0.0, 1.0, f.y));
		base *= 1.0 - 0.60 * drip * (glass ? 0.3 : 1.0);
		base = mix(base, base * 0.35 + vec3(0.010), rail * (0.55 + 0.45 * step(0.5, fract(uv.x * 3.5)) * close));
		ao = open_sky * mix(0.60, 1.0, smoothstep(0.0, 1.6, min(to_ledge, abs(to_pil) + 0.6)));

		vec3 pane = vec3(0.016, 0.022, 0.032);
		// El cristal refleja nubes y ciudad; cada hoja está girada un pelo y rompe la imagen
		vec2 tilt = (vec2(hash21(cell + 3.1), hash21(cell + 8.7)) - 0.5) * (1.0 - lod);
		float cloud = sf_fbm(uv * vec2(0.035, 0.022) + tilt * 0.9 + shift);
		vec3 mirror = mix(vec3(0.012, 0.018, 0.032), vec3(0.150, 0.190, 0.270), smoothstep(0.30, 0.72, cloud)) * (0.40 + 0.60 * smoothstep(0.0, 60.0, wpos.y));
		vec3 wall = base * (vec3(0.62, 0.78, 1.0) * moonlit * 1.45 + vec3(0.050, 0.068, 0.105) * ao * mix(0.65, 1.0, cast));
		wall += base * vec3(1.0, 0.56, 0.25) * exp(-max(wpos.y - 1.0, 0.0) / 8.0) * 1.1 * mix(0.55, 1.0, 1.0 - sh) * (0.45 + 0.55 * smoothstep(0.35, 0.65, noise2d(vec2(uv.x * 0.13 + seed, 1.0))));
		emit = mix(wall, pane + mirror * (glass ? 0.85 : 0.32) * (0.45 + 0.55 * (1.0 - reveal)) * open_sky * mix(0.32, 1.0, cast), w.x);

		// Ventanas encendidas: persiana a media altura, techo más claro y algún mueble a contraluz
		float floor_on = step(0.86, hash21(vec2(cell.y, seed * 5.0)));
		float density = 0.10 + 0.24 * hash21(vec2(seed, 8.8));
		float lit = max(step(1.0 - density, h), floor_on * step(0.45, h));
		float blind = smoothstep(0.02, -0.02, f.y - mix(0.45, 0.95, hash21(cell + 5.5)));
		float room = (0.55 + 0.6 * f.y) * mix(0.30, 1.0, blind) * (0.72 + 0.40 * noise2d(uv * 2.3 + shift));
		float on = mix(lit * w.x * room, density * 0.36, lod);
		vec3 tint = mix(window_tint(fract(h * 37.0 + hash21(vec2(seed, 2.2)) * 0.5)), vec3(0.95, 0.72, 0.46), lod);
		emit += tint * on * (0.35 + 0.80 * fract(h * 91.0)) * 0.95;
		emit += base * tint * lit * (1.0 - w.x) * 0.10; // resplandor sobre el marco

		// Bajos comerciales del paseo
		if (dims.y < 16.0 && uv.y < 3.4 && dims.x > 3.0) {
			float shop = hash21(vec2(bay_id, seed + 11.0));
			float open_s = step(0.45, shop) * smoothstep(0.55, 0.75, edge_m) * smoothstep(0.35, 0.55, uv.y) * smoothstep(2.75, 2.55, uv.y);
			float sign_s = step(0.45, shop) * smoothstep(0.55, 0.75, edge_m) * smoothstep(2.80, 2.90, uv.y) * smoothstep(3.35, 3.25, uv.y);
			emit = mix(emit, vec3(1.0, 0.74, 0.42) * (0.12 + 0.42 * noise2d(uv * 1.7 + shift)), open_s);
			emit += window_tint(fract(shop * 7.3)) * sign_s * 0.9;
		}
		rough = mix(0.80, 0.15, w.x);
		metal = 0.0;
		base = mix(base * 0.12, pane, w.x); // su luz ya va calculada arriba
		wear = 0.0;
	} else if (kind == 2) {
		// --- Contenedores y chapa grecada
		bool door = dims.x < 3.0;
		vec4 dim = vec4(dims, dims - uv);
		vec3 tex = texture(metal_albedo, uv * 0.36 + shift).rgb;
		float lum = dot(tex, vec3(0.35, 0.50, 0.15));
		base = paint * (0.45 + 4.6 * lum);
		tn = sf_sample_normal(metal_normal, uv * 0.36 + shift, 1.3, n_var);
		float phase = uv.x * (door ? 9.0 : 21.0);
		float rf = sf_wave_fade(phase);
		float s = sin(phase);
		float relief = smoothstep(-0.55, 0.55, s);
		tn.x -= cos(phase) * smoothstep(0.75, 0.25, abs(s)) * 1.15 * rf;
		n_var += 0.08 * (1.0 - rf);
		ao = mix(0.86, mix(0.62, 1.0, relief), rf);
		if (door) {
			// Dos hojas, barras de cierre y manillas
			float mid = abs(uv.x - dims.x * 0.5);
			float bars = min(abs(mid - 0.32), abs(mid - 0.82));
			float bar = smoothstep(0.045 + px, 0.03, bars);
			base = mix(base, vec3(0.16, 0.17, 0.18), bar * 0.8);
			ao *= 1.0 - 0.7 * smoothstep(0.03 + px, 0.0, mid) - 0.35 * smoothstep(0.10 + px, 0.04, bars) * (1.0 - bar);
		} else if (dims.x < 12.0) {
			// Rótulo de la naviera: una palabra de bloques, distinta en cada contenedor
			vec2 q = (uv - vec2(dims.x * 0.18, dims.y * 0.52)) / vec2(0.42, 0.62);
			if (hash21(vec2(seed, 4.4)) > 0.45 && q.x > 0.0 && q.x < 5.0 && q.y > 0.0 && q.y < 1.0) {
				vec2 lt = fract(q);
				int word = int(hash21(vec2(seed, 7.7)) * 5.999) * 5;
				ivec2 bit = ivec2(floor(vec2(lt.x * 4.0, lt.y * 5.0)));
				float on = bit.x > 2 ? 0.0 : float((LETTERS[word + int(q.x)] >> (bit.y * 3 + bit.x)) & 1);
				on *= 0.55 + 0.45 * smoothstep(0.30, 0.55, noise2d(uv * 7.0 + shift)); // pintura gastada
				base = mix(base, vec3(0.42, 0.42, 0.40), on * 0.75 * (1.0 - smoothstep(0.05, 0.25, px)));
			}
		}
		rough = 0.52;
		metal = 0.35;
		wear = 0.85;
	} else if (kind == 3 || kind == 6) {
		// --- Superestructuras: chapa pintada, ojos de buey con marco y chorretones
		vec2 g = uv / (kind == 6 ? vec2(0.95, 1.30) : vec2(2.2, 2.7));
		vec2 f = fract(g);
		vec2 gpx = fwidth(g);
		float lod = smoothstep(0.4, 1.2, max(gpx.x, gpx.y));
		float h = hash21(floor(g) + vec2(seed * 13.0, gn.x * 5.0));
		vec3 fr = inset(f, vec2(0.16, 0.30), vec2(0.84, 0.86), gpx);
		vec3 w = inset(f, vec2(0.23, 0.37), vec2(0.77, 0.79), gpx);
		base *= 0.70 + 1.9 * dot(texture(stone_albedo, uv * 0.30 + shift).rgb, vec3(0.33));
		tn = sf_sample_normal(stone_normal, uv * 0.30 + shift, 0.7, n_var);
		// Soldaduras, cinta de cada cubierta y abolladuras entre cuadernas
		float weld = smoothstep(0.03 + gpx.x, 0.0, min(f.x, 1.0 - f.x)) * (1.0 - lod);
		float deck = smoothstep(0.06 + gpx.y, 0.03, f.y) * (1.0 - lod);
		tn.xy += (fr.yz * 0.8 - w.yz * 1.1) * (1.0 - lod);
		tn.x += (noise2d(uv * 0.9 + shift) - 0.5) * 0.35;
		tn.y += (smoothstep(0.0, 0.03, f.y) - smoothstep(0.04, 0.09, f.y)) * (1.0 - lod);
		base *= 1.0 - 0.45 * weld;
		ao = (1.0 - 0.6 * deck) * (1.0 - 0.45 * smoothstep(0.62, 0.79, f.y) * w.x);
		float drip = smoothstep(0.45, 0.85, noise2d(vec2(uv.x * 3.1 + seed, uv.y * 0.30))) * smoothstep(0.45, 0.10, f.y + 0.05);
		base = mix(base, vec3(0.085, 0.034, 0.014), drip * 0.75);
		base = mix(base, vec3(0.015, 0.020, 0.026), w.x);
		rough = mix(0.50, 0.12, w.x);
		wear = 0.45 * (1.0 - w.x);
		// Parteluz, cortina y techo del camarote
		vec2 inw = (f - vec2(0.23, 0.37)) / vec2(0.54, 0.42);
		float bars = smoothstep(0.02 + gpx.x, 0.045 + gpx.x, abs(inw.x - 0.5));
		float curtain = 0.45 + 0.55 * smoothstep(0.10, 0.16, abs(inw.x - 0.5) * (0.6 + h)) * (0.75 + 0.25 * sin(inw.x * 60.0));
		w.x *= mix(1.0, bars * mix(1.0, curtain, step(0.5, fract(h * 13.0))) * (0.45 + 0.55 * inw.y), 1.0 - lod);
		emit = mix(vec3(1.0, 0.72, 0.38), vec3(0.85, 0.93, 1.0), step(0.75, h)) * mix(step(0.42, h) * w.x * (0.6 + 0.5 * f.y), 0.12, lod) * (kind == 6 ? 0.60 : 1.0);
	} else if (kind == 4) {
		emit = paint * 2.6;
		base = vec3(0.0);
		wear = 0.0;
	} else if (kind == 5) {
		// --- Roca y colinas
		vec2 q = vec2(wpos.x + wpos.z * 0.6, wpos.y + wpos.z * 0.8);
		vec3 orm = texture(stone_orm, q * 0.21).rgb;
		base *= 0.35 + 3.2 * texture(stone_albedo, q * 0.21).rgb * (0.4 + sf_fbm(q * 0.4));
		tn = sf_sample_normal(stone_normal, q * 0.21, 2.3, n_var);
		ao = orm.r;
		rough = 0.80;
		wear = 0.0;
		base = mix(base, vec3(0.012, 0.018, 0.010), smoothstep(2.2, 0.4, above) * 0.8); // verdín en la marea
	} else if (kind == 7) {
		// --- Cascos: planchas soldadas con abombado, óxido y verdín junto al agua
		vec2 q = vec2(opos.z + opos.x * 0.3, opos.y);
		vec2 cell = q / vec2(3.2, 1.15) + vec2(0.5 * step(1.0, mod(q.y / 1.15, 2.0)), 0.0);
		vec2 f = fract(cell);
		vec2 gpx = fwidth(q / vec2(3.2, 1.15));
		float fade = 1.0 - smoothstep(0.08, 0.35, max(gpx.x, gpx.y));
		vec2 to_edge = min(f, 1.0 - f) * vec2(3.2, 1.15);
		float seam = smoothstep(0.05 + px, 0.02, min(to_edge.x, to_edge.y)) * fade;
		vec3 tex = texture(stone_albedo, q * 0.22 + shift).rgb;
		base *= 0.40 + 4.2 * dot(tex, vec3(0.33));
		tn = sf_sample_normal(stone_normal, q * 0.22 + shift, 1.1, n_var);
		tn.xy += (f - 0.5) * vec2(0.34, 0.42) * fade; // cada plancha se hunde entre cuadernas
		tn.x += (noise2d(q * vec2(0.55, 0.9)) - 0.5) * 0.30;
		base *= 1.0 - 0.45 * seam;
		float run = smoothstep(0.50, 0.82, noise2d(vec2(q.x * 1.9, q.y * 0.22 + seed)));
		base = mix(base, vec3(0.105, 0.040, 0.015) * (0.6 + tex.r * 3.0), run * 0.70);
		base = mix(base, vec3(0.010, 0.017, 0.010), smoothstep(1.1, 0.2, above) * 0.85);
		rough = mix(0.46, 0.80, run);
		metal = 0.25 * (1.0 - run);
		wear = 0.6;
	} else {
		// --- Hormigón de los muelles y acero pintado de grúas y mástiles
		bool painted = max(paint.r, max(paint.g, paint.b)) - min(paint.r, min(paint.g, paint.b)) > 0.045 || min(dims.x, dims.y) < 1.4;
		vec3 orm = texture(stone_orm, uv * 0.28 + shift).rgb;
		vec3 tex = texture(stone_albedo, uv * 0.28 + shift).rgb;
		base *= painted ? vec3(0.55 + 2.9 * dot(tex, vec3(0.33))) : tex * 5.2 * (0.55 + 0.75 * sf_fbm(uv * 0.13 + shift));
		tn = sf_sample_normal(stone_normal, uv * 0.28 + shift, painted ? 0.8 : 1.6, n_var);
		ao = mix(1.0, orm.r, 0.8);
		rough = painted ? 0.48 : 0.72;
		metal = painted ? 0.35 : 0.0;
		wear = painted ? 0.80 : 0.0;
	}

	// Cantos: pintura saltada, arista redondeada que coge luz y suciedad acumulada junto a ellos
	if (kind != 4 && kind != 1 && kind != 5) {
		vec2 e2 = min(uv, dims - uv);
		float e = min(e2.x, e2.y);
		float bevel = smoothstep(0.07 + px, 0.0, e) * close;
		vec2 dir = e2.x < e2.y ? vec2(uv.x < dims.x * 0.5 ? -1.0 : 1.0, 0.0) : vec2(0.0, uv.y < dims.y * 0.5 ? -1.0 : 1.0);
		if (kind != 7) tn.xy += dir * bevel * 0.75;
		float grime = sf_fbm(uv * 0.55 + shift + 9.0);
		float fine = noise2d(uv * 6.0 + shift);
		float chips = smoothstep(0.30, 0.02, e + (fine - 0.5) * 0.22) * close * 0.55;
		float rust = clamp((grime * 0.75 + noise2d(vec2(uv.x * 2.6, uv.y * 0.42) + shift) * 0.50 - 0.62) * 2.6 + chips, 0.0, 1.0) * wear;
		vec3 rust_col = mix(vec3(0.120, 0.045, 0.016), vec3(0.045, 0.018, 0.009), fine);
		base = mix(base, rust_col, rust * 0.85);
		rough = mix(rough, 0.86, rust);
		metal *= 1.0 - rust;
		ao *= mix(1.0, 0.72, smoothstep(0.55, 0.12, e) * (1.0 - bevel) * close);
	}
	tn = normalize(vec3(tn.xy + sf_detail_slope(uv, 60.0) * 0.22, tn.z));

	vec3 nw = normalize(T * inv * tn.x + B * inv * tn.y + gn * max(tn.z, 0.25));

	// Lluvia: las caras hacia arriba encharcan y las paredes chorrean
	float up = smoothstep(0.55, 0.95, gn.y);
	float pool = up * smoothstep(0.46, 0.62, sf_fbm(wpos.xz * 0.16 + 3.0));
	nw = normalize(mix(nw, gn, pool * 0.92));
	base *= mix(1.0, 0.62, max(pool, 0.45));
	rough = mix(rough - 0.12, 0.07, pool);
	if (kind != 1) {
		ao *= mix(0.55, 1.0, smoothstep(0.0, 1.6, abs(wpos.y) + up * 2.0)); // contacto con el suelo del muelle
	}

	// Farola imaginaria cada 26 m: da volumen con la normal ya perturbada y brillo sobre lo mojado
	vec3 view_w = normalize(CAMERA_POSITION_WORLD - wpos);
	if (kind != 4 && kind != 1 && above < 34.0) {
		vec3 lamp = vec3((floor(wpos.x / 26.0) + 0.5) * 26.0, 13.0, (floor(wpos.z / 26.0) + 0.5) * 26.0);
		vec3 L = lamp - wpos;
		float flat_d = length(L.xz);
		float ld = length(L);
		L /= ld;
		float on = smoothstep(13.0, 5.0, flat_d) * 0.75 + 0.25;
		float fall = on / (1.0 + ld * ld * 0.018);
		float cold = step(0.6, hash21(floor(wpos.xz / 26.0)));
		vec3 lc = mix(vec3(1.0, 0.62, 0.30), vec3(0.60, 0.80, 1.0), cold) * lamp_gain;
		float diff = max(dot(nw, L) * 0.85 + 0.15, 0.0);
		float spec = pow(max(dot(nw, normalize(L + view_w)), 0.0), mix(120.0, 14.0, clamp(rough, 0.0, 1.0))) * (1.0 - rough);
		emit += (base * diff * 1.55 + spec * 0.16) * ao * fall * lc;
	}
	emit += (base + 0.03) * sf_caustics(wpos, gn, vec2(uv.x, wpos.y)) * step(gn.y, 0.5) * ao;

	ALBEDO = base;
	METALLIC = metal;
	SPECULAR = 0.55;
	ROUGHNESS = sf_filter_roughness(clamp(rough, 0.06, 0.95), nw, n_var);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;

	// Bruma propia: la niebla del escenario está pensada para 40 m y taparía la bahía entera
	float d = distance(CAMERA_POSITION_WORLD, wpos);
	float thick = haze_density * (kind == 1 ? 0.50 : 1.0); // con toda la bruma la ciudad pierde el relieve
	EMISSION = emit * exp(d * 0.0022);
	vec3 haze_c = haze_color * mix(vec3(1.0), vec3(1.30, 1.12, 0.95), exp(-above / 28.0));
#ifdef FLAT_LIGHT
	vec3 sky = mix(vec3(0.055, 0.075, 0.110), vec3(0.13, 0.18, 0.27), nw.y * 0.5 + 0.5);
	sky += vec3(0.23, 0.29, 0.37) * max(dot(nw, normalize(vec3(0.12, 0.68, -0.976))), 0.0);
	ALBEDO = mix(base * sky * ao * 2.4, haze_c * 0.32, 1.0 - exp(-d * thick)) + emit;
#else
	FOG = vec4(haze_c * 0.42, 1.0 - exp(-d * thick));
#endif
}
