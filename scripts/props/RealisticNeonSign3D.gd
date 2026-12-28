class_name RealisticNeonSign3D
extends Node3D
## Cartel de neón tubular 3D realista con tubos de vidrio huecos (contorno), soportes metálicos,
## cables eléctricos colgantes en catenaria, halo volumétrico, luz 3D dinámica y fallos de balasto realistas.
## Por defecto construye el emblema oficial `THE LAST / MAN / STANDING` fiel a la referencia visual.

## Un tubo acaba de cebarse de golpe (encendido inicial o fallo de balasto).
signal tube_sparked(world_pos: Vector3)

@export var enable_audio_buzz: bool = true
@export var cast_real_light: bool = true
@export var light_energy_base: float = 5.6
@export var light_range: float = 9.5
@export var play_startup_ignition: bool = true
## Segundos entre fallos de tubos sueltos (mínimo, máximo)
@export var fault_interval: Vector2 = Vector2(1.65, 3.95)

const TUBE_SHADER_PATH: String = "res://shaders/neon_glass_tube.gdshader"
const HALO_SHADER_PATH: String = "res://shaders/neon_wall_halo.gdshader"

const NEON_GREEN: Color = Color(0.03, 1.0, 0.36, 1.0)
const NEON_GREEN_CORE: Color = Color(0.68, 1.0, 0.80, 1.0)
const NEON_WHITE: Color = Color(0.62, 1.0, 0.80, 1.0)
const NEON_WHITE_CORE: Color = Color(0.95, 1.0, 0.97, 1.0)

var _tube_shader: Shader = null
var _halo_shader: Shader = null
var _cable_mat: StandardMaterial3D = null
var _clip_mat: StandardMaterial3D = null

## Cada entrada representa una letra/tubo independiente con su propio material, estado de balasto y temporizador de fallo
var _letters: Array[Dictionary] = []
var _halo_mats: Array[ShaderMaterial] = []
var _main_light: OmniLight3D = null
var _wall_bounce_light: OmniLight3D = null

var _time: float = 0.0
var _global_dip_timer: float = 0.0
var _global_dip_duration: float = 0.0
var _next_global_dip: float = 6.8
var _next_letter_fault: float = 1.9
var _buzz_cooldown: float = 0.0
var _current_total_power: float = 0.0


func _ready() -> void:
	_tube_shader = load(TUBE_SHADER_PATH) as Shader
	_halo_shader = load(HALO_SHADER_PATH) as Shader

	_cable_mat = StandardMaterial3D.new()
	_cable_mat.albedo_color = Color(0.035, 0.04, 0.042, 1.0)
	_cable_mat.roughness = 0.42
	_cable_mat.metallic = 0.15

	_clip_mat = StandardMaterial3D.new()
	_clip_mat.albedo_color = Color(0.16, 0.18, 0.19, 1.0)
	_clip_mat.roughness = 0.34
	_clip_mat.metallic = 0.82

	_build_the_last_man_standing_sign()
	_build_lights_and_halos()

	if not play_startup_ignition:
		for entry: Dictionary in _letters:
			entry["startup_done"] = true
			entry["power"] = 1.0
		_apply_visual_powers(1.0)


## Sin más fallos ni caídas de tensión; los que estén en marcha terminan.
func hold_steady() -> void:
	_next_letter_fault = INF
	_next_global_dip = INF


func is_steady() -> bool:
	for entry: Dictionary in _letters:
		if not bool(entry["startup_done"]) or float(entry["fault_dur"]) > 0.0:
			return false
	return _global_dip_duration <= 0.0


func get_current_power() -> float:
	return _current_total_power


func _process(delta: float) -> void:
	_time += delta
	if _buzz_cooldown > 0.0:
		_buzz_cooldown = maxf(0.0, _buzz_cooldown - delta)

	# 1. Micro-caída ocasional de tensión general en el transformador (lluvia mojando el circuito)
	var global_mult: float = 1.0
	if _time > 2.2:
		if _global_dip_duration > 0.0:
			_global_dip_timer += delta
			var u: float = _global_dip_timer / _global_dip_duration
			if u >= 1.0:
				_global_dip_duration = 0.0
			else:
				var sput: float = absf(sin(_time * 74.0 + sin(_time * 29.0) * 1.8))
				global_mult = clampf(0.32 + sput * 0.68, 0.24, 1.08)
		elif _time >= _next_global_dip:
			_global_dip_duration = randf_range(0.28, 0.56)
			_global_dip_timer = 0.0
			_next_global_dip = _time + randf_range(7.5, 14.5)
			_try_play_buzz()

	# 2. Disparar fallos realistas en tubos individuales (letras que titilan, se apagan y vuelven a encender chisporroteando)
	if _time > 1.8 and _time >= _next_letter_fault and not _letters.is_empty():
		_next_letter_fault = _time + randf_range(fault_interval.x, fault_interval.y)
		_trigger_random_tube_fault()

	var weighted_sum: float = 0.0
	var weight_total: float = 0.0

	for entry: Dictionary in _letters:
		var power: float = 1.0
		var plasma: float = 0.0

		if not bool(entry["startup_done"]):
			var delay: float = float(entry["startup_delay"])
			var ign_t: float = _time - delay
			if ign_t < 0.0:
				power = 0.0
			elif ign_t < 0.58:
				# Secuencia de cebado eléctrico real: 2-3 chispazos rápidos antes de estabilizar el gas
				var phase: float = ign_t / 0.58
				var seed_f: float = float(entry["seed"])
				var pulse_a: float = 1.0 if (phase > 0.08 and phase < 0.22) else 0.0
				var pulse_b: float = 1.0 if (phase > 0.36 and phase < 0.54) else 0.0
				var pulse_c: float = 1.0 if phase > 0.68 else 0.0
				var raw_p: float = maxf(maxf(pulse_a * 0.72, pulse_b * 0.92), pulse_c * (1.08 if phase < 0.84 else 1.0))
				power = raw_p * (0.85 + 0.15 * sin(_time * 62.0 + seed_f))
				plasma = 1.0
				if phase > 0.08 and phase < 0.14 and bool(entry["is_hero"]):
					_try_play_buzz()
			else:
				entry["startup_done"] = true
				power = 1.0
		else:
			var fault_dur: float = float(entry["fault_dur"])
			if fault_dur > 0.0:
				var ft: float = float(entry["fault_t"]) + delta
				entry["fault_t"] = ft
				var fu: float = ft / fault_dur
				if fu >= 1.0:
					entry["fault_dur"] = 0.0
					entry["fault_t"] = 0.0
					power = 1.0
				else:
					var ftype: int = int(entry["fault_type"])
					var seed_v: float = float(entry["seed"])
					plasma = 1.0
					if ftype == 0:
						# Parpadeo rápido de balasto flojo (corte seco -> chispazo -> recuperación brillante)
						if fu < 0.14:
							power = 0.06
						elif fu < 0.26:
							power = 0.94
						elif fu < 0.46:
							power = 0.02
						elif fu < 0.62:
							power = 0.38 + 0.34 * absf(sin(_time * 92.0 + seed_v))
						elif fu < 0.78:
							power = 0.05
						else:
							power = lerpf(1.18, 1.0, (fu - 0.78) / 0.22)
					else:
						# Apagón completo del tubo de vidrio por ~0.6s y re-ignición tartamudeante
						if fu < 0.10:
							power = 0.18 * absf(sin(_time * 88.0 + seed_v))
						elif fu < 0.56:
							power = 0.0 # Tubo de vidrio oscuro mojado visible
						elif fu < 0.70:
							power = 0.75 if fmod(fu * 28.0, 1.0) > 0.45 else 0.04
						elif fu < 0.84:
							power = 0.06
						else:
							power = lerpf(1.22, 1.0, (fu - 0.84) / 0.16)
			else:
				# Zumbido sutil de red eléctrica 60 Hz imperceptible pero vivo
				var hum: float = sin(_time * 23.0 + float(entry["seed"])) * 0.022
				power = 1.0 + hum

		power = clampf(power * global_mult, 0.0, 1.35)
		if plasma > 0.0 and power > 0.6 and float(entry["power"]) < 0.25:
			tube_sparked.emit((entry["mesh"] as Node3D).to_global(entry["center"]))
		entry["power"] = power
		var smat: ShaderMaterial = entry["mat"] as ShaderMaterial
		if smat != null:
			smat.set_shader_parameter(&"power", power)
			smat.set_shader_parameter(&"plasma_flicker", plasma)

		var w: float = float(entry["light_weight"])
		weighted_sum += power * w
		weight_total += w

	var avg_power: float = weighted_sum / maxf(0.001, weight_total)
	_current_total_power = avg_power
	_apply_visual_powers(avg_power)


func _trigger_random_tube_fault() -> void:
	# Priorizar tubos protagonistas (especialmente N de MAN, T inicial/final y S de STANDING) como un neón callejero real
	var candidates: Array[int] = []
	for i: int in range(_letters.size()):
		if float(_letters[i]["fault_dur"]) <= 0.0 and bool(_letters[i]["startup_done"]):
			candidates.append(i)
	if candidates.is_empty():
		return

	var chosen_idx: int = candidates[randi() % candidates.size()]
	# 45% de probabilidad de que falle alguna letra de la palabra central `MAN` para que se note dramáticamente
	if randf() < 0.45:
		var hero_cands: Array[int] = []
		for idx: int in candidates:
			if bool(_letters[idx]["is_hero"]):
				hero_cands.append(idx)
		if not hero_cands.is_empty():
			chosen_idx = hero_cands[randi() % hero_cands.size()]

	var entry: Dictionary = _letters[chosen_idx]
	var ftype: int = 1 if randf() < 0.42 else 0
	entry["fault_type"] = ftype
	entry["fault_t"] = 0.0
	entry["fault_dur"] = randf_range(0.75, 1.45) if ftype == 1 else randf_range(0.36, 0.72)
	_try_play_buzz()


func _try_play_buzz() -> void:
	if not enable_audio_buzz or _buzz_cooldown > 0.0 or SoundManager == null:
		return
	_buzz_cooldown = 0.65
	SoundManager.trigger_neon_flicker_buzz(global_position)


func _apply_visual_powers(avg_power: float) -> void:
	var p_clamped: float = clampf(avg_power, 0.0, 1.35)
	if _main_light != null:
		_main_light.light_energy = light_energy_base * p_clamped
	if _wall_bounce_light != null:
		_wall_bounce_light.light_energy = (light_energy_base * 0.24) * p_clamped
	for i: int in range(_halo_mats.size()):
		var hm: ShaderMaterial = _halo_mats[i]
		if hm != null:
			var base_i: float = 0.46 if i == 1 else 0.24
			hm.set_shader_parameter(&"intensity", base_i * p_clamped)


func _build_the_last_man_standing_sign() -> void:
	# Layout fiel a la imagen de referencia con espaciado generoso y tubos finos ultra-legibles:
	# Fila 1: THE LAST  -> T verde, HE LAS blanco-menta, T verde
	# Fila 2: MAN       -> M, A, N verde neón esmeralda vibrante protagonista
	# Fila 3: STANDING  -> S verde, TANDING blanco-menta
	var row_specs: Array[Dictionary] = [
		{
			"text": "THE LAST",
			"y_center": 0.96,
			"height": 0.44,
			"target_width": 2.94,
			"radius": 0.0115,
			"is_hero": false,
			"green_indices": [0, 6, 7],
			"base_delay": 0.20,
		},
		{
			"text": "MAN",
			"y_center": 0.00,
			"height": 1.08,
			"target_width": 2.86,
			"radius": 0.0165,
			"is_hero": true,
			"green_indices": [0, 1, 2],
			"base_delay": 0.44,
		},
		{
			"text": "STANDING",
			"y_center": -0.94,
			"height": 0.42,
			"target_width": 2.94,
			"radius": 0.0110,
			"is_hero": false,
			"green_indices": [0],
			"base_delay": 0.72,
		},
	]

	# Bastidor de hierro oscuro muy discreto detrás de los tubos (da contraste oscuro real y sujeción física al ladrillo)
	var rack_mat: StandardMaterial3D = StandardMaterial3D.new()
	rack_mat.albedo_color = Color(0.025, 0.030, 0.032, 1.0)
	rack_mat.roughness = 0.55
	rack_mat.metallic = 0.78
	for ry: float in [0.96, 0.26, -0.26, -0.94]:
		var bar: MeshInstance3D = MeshInstance3D.new()
		var bmesh: BoxMesh = BoxMesh.new()
		bmesh.size = Vector3(3.04, 0.036, 0.024)
		bmesh.material = rack_mat
		bar.mesh = bmesh
		bar.position = Vector3(0.0, ry, 0.018)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bar)
	for rx: float in [-1.42, 1.42]:
		var vbar: MeshInstance3D = MeshInstance3D.new()
		var vmesh: BoxMesh = BoxMesh.new()
		vmesh.size = Vector3(0.042, 2.16, 0.030)
		vmesh.material = rack_mat
		vbar.mesh = vmesh
		vbar.position = Vector3(rx, 0.0, 0.012)
		vbar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(vbar)

	var all_anchors: Array[Array] = []
	for r_idx: int in range(row_specs.size()):
		var spec: Dictionary = row_specs[r_idx]
		var txt: String = str(spec["text"])
		var h: float = float(spec["height"])
		var target_w: float = float(spec["target_width"])
		var rad: float = float(spec["radius"])
		var yc: float = float(spec["y_center"])
		var is_hero: bool = bool(spec["is_hero"])
		var green_indices: Array = spec["green_indices"] as Array
		var base_delay: float = float(spec["base_delay"])

		# Espaciado generoso entre letras para lectura nítida incluso en perspectiva diagonal
		var glyph_rel_widths: Array[float] = []
		var total_units: float = 0.0
		var gap_u: float = 0.28 if not is_hero else 0.24
		for ci: int in range(txt.length()):
			var ch: String = txt.substr(ci, 1)
			var gw: float = _get_glyph_aspect(ch)
			glyph_rel_widths.append(gw)
			total_units += gw
			if ci < txt.length() - 1:
				total_units += gap_u

		var unit_x: float = target_w / maxf(0.1, total_units)
		var cursor_x: float = -target_w * 0.5
		var row_anchors: Array[Vector3] = []

		for ci: int in range(txt.length()):
			var ch: String = txt.substr(ci, 1)
			var gw: float = glyph_rel_widths[ci] * unit_x
			if ch != " ":
				var loops: Array[PackedVector2Array] = _get_glyph_outline_loops(ch)
				var is_green: bool = green_indices.has(ci)
				var col_main: Color = NEON_GREEN if is_green else NEON_WHITE
				var col_core: Color = NEON_GREEN_CORE if is_green else NEON_WHITE_CORE
				var em_str: float = 2.45 if is_hero else (2.20 if is_green else 1.95)

				var tube_mat: ShaderMaterial = ShaderMaterial.new()
				if _tube_shader != null:
					tube_mat.shader = _tube_shader
					tube_mat.set_shader_parameter(&"neon_color", col_main)
					tube_mat.set_shader_parameter(&"core_color", col_core)
					tube_mat.set_shader_parameter(&"glass_off_color", Color(0.06, 0.11, 0.08, 1.0) if is_green else Color(0.10, 0.12, 0.11, 1.0))
					tube_mat.set_shader_parameter(&"power", 0.0 if play_startup_ignition else 1.0)
					tube_mat.set_shader_parameter(&"emission_strength", em_str)
					tube_mat.set_shader_parameter(&"plasma_flicker", 0.0)

				var x0: float = cursor_x
				var y0: float = yc - h * 0.5
				var z_tube: float = 0.095
				var letter_mesh: ArrayMesh = _build_glyph_tube_mesh(loops, x0, y0, gw, h, z_tube, rad)
				var mi: MeshInstance3D = MeshInstance3D.new()
				mi.name = "NeonGlyph_%d_%s_%d" % [r_idx, ch, ci]
				mi.mesh = letter_mesh
				mi.material_override = tube_mat
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)

				# Pequeños soportes metálicos (standoffs) fijando el tubo de vidrio a la pared de ladrillo
				_add_standoff_clip(Vector3(x0 + gw * 0.26, yc + h * 0.28, z_tube * 0.5), z_tube)
				_add_standoff_clip(Vector3(x0 + gw * 0.74, yc - h * 0.28, z_tube * 0.5), z_tube)

				var anchor_pt: Vector3 = Vector3(x0 + gw * 0.5, yc, z_tube - 0.025)
				row_anchors.append(anchor_pt)

				_letters.append({
					"mesh": mi,
					"mat": tube_mat,
					"center": anchor_pt,
					"is_hero": is_hero,
					"light_weight": 2.4 if is_hero else 0.75,
					"startup_delay": base_delay + float(ci) * (0.09 if is_hero else 0.045) + randf_range(0.0, 0.06),
					"startup_done": not play_startup_ignition,
					"fault_dur": 0.0,
					"fault_t": 0.0,
					"fault_type": 0,
					"seed": randf_range(0.0, TAU),
					"power": 0.0 if play_startup_ignition else 1.0,
				})
			cursor_x += gw + gap_u * unit_x
		all_anchors.append(row_anchors)

	# 3. Cables negros de alimentación en catenaria conectando tubos y bordes del cartel (fiel a la imagen de referencia)
	var cable_mesh: ArrayMesh = _build_power_cables_mesh(all_anchors)
	var cables_mi: MeshInstance3D = MeshInstance3D.new()
	cables_mi.name = "NeonPowerCables"
	cables_mi.mesh = cable_mesh
	cables_mi.material_override = _cable_mat
	cables_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cables_mi)


func _build_lights_and_halos() -> void:
	# Halos aditivos suaves detrás de cada fila para atmósfera húmeda en Forward+ y WebGL2
	var halo_rows: Array[Dictionary] = [
		{"y": 0.90, "size": Vector2(3.10, 0.92), "col": Color(0.28, 1.0, 0.58, 1.0)},
		{"y": 0.00, "size": Vector2(3.35, 1.75), "col": Color(0.14, 1.0, 0.45, 1.0)},
		{"y": -0.88, "size": Vector2(3.10, 0.90), "col": Color(0.32, 1.0, 0.62, 1.0)},
	]
	for hr: Dictionary in halo_rows:
		var qm: QuadMesh = QuadMesh.new()
		qm.size = hr["size"] as Vector2
		var hm: ShaderMaterial = ShaderMaterial.new()
		if _halo_shader != null:
			hm.shader = _halo_shader
			hm.set_shader_parameter(&"halo_color", hr["col"] as Color)
			hm.set_shader_parameter(&"intensity", 0.0 if play_startup_ignition else 0.55)
			hm.set_shader_parameter(&"softness", 2.2)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "NeonHaloQuad"
		mi.mesh = qm
		mi.material_override = hm
		mi.position = Vector3(0.0, float(hr["y"]), 0.025)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_halo_mats.append(hm)

	if not cast_real_light:
		return

	# Luz única localizada proyectada hacia la persiana y charcos (sin quemar la pared detrás del texto)
	_main_light = OmniLight3D.new()
	_main_light.name = "NeonMainSpillLight"
	_main_light.position = Vector3(0.0, -0.35, 1.35)
	_main_light.light_color = Color(0.14, 0.96, 0.44, 1.0)
	_main_light.light_energy = 0.0 if play_startup_ignition else light_energy_base
	_main_light.omni_range = light_range
	_main_light.omni_attenuation = 1.85
	_main_light.shadow_enabled = false
	add_child(_main_light)


func _add_standoff_clip(pos: Vector3, length_z: float) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.011
	cm.bottom_radius = 0.014
	cm.height = length_z
	cm.radial_segments = 6
	cm.material = _clip_mat
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_power_cables_mesh(all_anchors: Array[Array]) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Conectar pares de letras con arcos suaves colgantes detrás de los tubos (z = 0.045)
	for row_var: Variant in all_anchors:
		var row: Array = row_var as Array
		for i: int in range(row.size() - 1):
			if (i % 2) == 0 or row.size() <= 4:
				var a: Vector3 = row[i] as Vector3
				var b: Vector3 = row[i + 1] as Vector3
				var sag: float = clampf(a.distance_to(b) * 0.34, 0.08, 0.36)
				_append_catenary_cable(st, Vector3(a.x, a.y - 0.06, 0.045), Vector3(b.x, b.y - 0.06, 0.045), sag, 0.0085)

	# Cables exteriores característicos cayendo a los costados de `MAN` (fiel al logo de referencia)
	_append_catenary_cable(st, Vector3(-1.24, 0.72, 0.042), Vector3(-1.38, 0.02, 0.036), 0.12, 0.009)
	_append_catenary_cable(st, Vector3(-1.26, -0.06, 0.042), Vector3(-1.22, -0.82, 0.036), 0.24, 0.009)
	_append_catenary_cable(st, Vector3(1.24, 0.76, 0.042), Vector3(1.36, 0.06, 0.036), 0.14, 0.009)
	_append_catenary_cable(st, Vector3(1.26, -0.04, 0.042), Vector3(1.22, -0.82, 0.036), 0.26, 0.009)
	_append_catenary_cable(st, Vector3(-0.24, 0.36, 0.042), Vector3(0.42, -0.52, 0.038), 0.22, 0.0085)

	st.generate_normals()
	return st.commit()


func _append_catenary_cable(st: SurfaceTool, p0: Vector3, p1: Vector3, sag: float, radius: float) -> void:
	var pts: PackedVector3Array = PackedVector3Array()
	var segs: int = 10
	for i: int in range(segs + 1):
		var t: float = float(i) / float(segs)
		var pt: Vector3 = p0.lerp(p1, t)
		pt.y -= sin(t * PI) * sag
		pt.z -= sin(t * PI) * 0.018
		pts.append(pt)
	_sweep_tube_polyline(st, pts, false, radius, 6)


func _build_glyph_tube_mesh(
	loops: Array[PackedVector2Array],
	x0: float,
	y0: float,
	w: float,
	h: float,
	z_pos: float,
	radius: float
) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for loop_2d: PackedVector2Array in loops:
		var smooth_2d: PackedVector2Array = _round_closed_polygon(loop_2d, 0.045)
		var pts_3d: PackedVector3Array = PackedVector3Array()
		for p2: Vector2 in smooth_2d:
			pts_3d.append(Vector3(x0 + p2.x * w, y0 + p2.y * h, z_pos))
		_sweep_tube_polyline(st, pts_3d, true, radius, 8)

	st.generate_normals()
	return st.commit()


## Redondea cada esquina de un polígono cerrado para simular vidrio de neón doblado a mano con soplete.
func _round_closed_polygon(poly: PackedVector2Array, corner_cut: float) -> PackedVector2Array:
	var n: int = poly.size()
	if n < 3:
		return poly
	var out: PackedVector2Array = PackedVector2Array()
	for i: int in range(n):
		var prev_p: Vector2 = poly[(i - 1 + n) % n]
		var cur_p: Vector2 = poly[i]
		var next_p: Vector2 = poly[(i + 1) % n]
		var d_prev: Vector2 = prev_p - cur_p
		var d_next: Vector2 = next_p - cur_p
		var l_prev: float = d_prev.length()
		var l_next: float = d_next.length()
		if l_prev < 0.001 or l_next < 0.001:
			continue
		var c1: float = minf(corner_cut, l_prev * 0.36)
		var c2: float = minf(corner_cut, l_next * 0.36)
		var p_in: Vector2 = cur_p + (d_prev / l_prev) * c1
		var p_out: Vector2 = cur_p + (d_next / l_next) * c2
		var p_mid: Vector2 = p_in.lerp(cur_p, 0.5).lerp(cur_p.lerp(p_out, 0.5), 0.5)
		out.append(p_in)
		out.append(p_mid)
		out.append(p_out)
	return out


func _sweep_tube_polyline(st: SurfaceTool, pts: PackedVector3Array, closed: bool, radius: float, sides: int) -> void:
	var count: int = pts.size()
	if count < 2:
		return

	var rings: Array[PackedVector3Array] = []
	var u_coords: PackedFloat32Array = PackedFloat32Array()
	var acc_len: float = 0.0

	for i: int in range(count):
		var p_cur: Vector3 = pts[i]
		var p_prev: Vector3 = pts[(i - 1 + count) % count] if closed else pts[maxi(0, i - 1)]
		var p_next: Vector3 = pts[(i + 1) % count] if closed else pts[mini(count - 1, i + 1)]
		if i > 0:
			acc_len += pts[i - 1].distance_to(p_cur)
		u_coords.append(acc_len)

		var t1: Vector3 = (p_cur - p_prev)
		var t2: Vector3 = (p_next - p_cur)
		var tang: Vector3 = Vector3.RIGHT
		if t1.length_squared() > 0.000001 and t2.length_squared() > 0.000001:
			tang = (t1.normalized() + t2.normalized())
			if tang.length_squared() < 0.0001:
				tang = t2.normalized()
			else:
				tang = tang.normalized()
		elif t2.length_squared() > 0.000001:
			tang = t2.normalized()
		elif t1.length_squared() > 0.000001:
			tang = t1.normalized()

		# Frame paralelo limpio sobre el plano XY del cartel (Z apunta hacia afuera de la pared)
		var ref_z: Vector3 = Vector3(0.0, 0.0, 1.0)
		var side_n: Vector3 = tang.cross(ref_z)
		if side_n.length_squared() < 0.0001:
			side_n = tang.cross(Vector3.UP)
		side_n = side_n.normalized()
		var out_n: Vector3 = side_n.cross(tang).normalized()

		var ring: PackedVector3Array = PackedVector3Array()
		for s: int in range(sides):
			var ang: float = (float(s) / float(sides)) * TAU
			var offset: Vector3 = (side_n * cos(ang) + out_n * sin(ang)) * radius
			ring.append(p_cur + offset)
		rings.append(ring)

	var seg_count: int = count if closed else (count - 1)
	for i: int in range(seg_count):
		var ni: int = (i + 1) % count
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[ni]
		var u0: float = u_coords[i]
		var u1: float = u_coords[ni] if ni > i else (acc_len + pts[i].distance_to(pts[0]))
		for s: int in range(sides):
			var ns: int = (s + 1) % sides
			var v00: Vector3 = r0[s]
			var v01: Vector3 = r0[ns]
			var v10: Vector3 = r1[s]
			var v11: Vector3 = r1[ns]
			var v_s0: float = float(s) / float(sides)
			var v_s1: float = float(s + 1) / float(sides)

			st.set_uv(Vector2(u0, v_s0))
			st.add_vertex(v00)
			st.set_uv(Vector2(u1, v_s0))
			st.add_vertex(v10)
			st.set_uv(Vector2(u1, v_s1))
			st.add_vertex(v11)

			st.set_uv(Vector2(u0, v_s0))
			st.add_vertex(v00)
			st.set_uv(Vector2(u1, v_s1))
			st.add_vertex(v11)
			st.set_uv(Vector2(u0, v_s1))
			st.add_vertex(v01)


func _get_glyph_aspect(ch: String) -> float:
	match ch:
		" ":
			return 0.42
		"I":
			return 0.36
		"M":
			return 1.06
		"A", "N", "G", "D":
			return 0.88
		_:
			return 0.78


## Contornos cerrados de precisión tipográfica para tubos de neón huecos (`T, H, E, L, A, S, M, N, D, I, G`).
func _get_glyph_outline_loops(ch: String) -> Array[PackedVector2Array]:
	match ch:
		"T":
			return [PackedVector2Array([
				Vector2(0.02, 1.00), Vector2(0.98, 1.00), Vector2(0.98, 0.79),
				Vector2(0.62, 0.79), Vector2(0.62, 0.00), Vector2(0.38, 0.00),
				Vector2(0.38, 0.79), Vector2(0.02, 0.79),
			])]
		"H":
			return [PackedVector2Array([
				Vector2(0.06, 1.00), Vector2(0.30, 1.00), Vector2(0.30, 0.61),
				Vector2(0.70, 0.61), Vector2(0.70, 1.00), Vector2(0.94, 1.00),
				Vector2(0.94, 0.00), Vector2(0.70, 0.00), Vector2(0.70, 0.39),
				Vector2(0.30, 0.39), Vector2(0.30, 0.00), Vector2(0.06, 0.00),
			])]
		"E":
			return [PackedVector2Array([
				Vector2(0.08, 1.00), Vector2(0.94, 1.00), Vector2(0.94, 0.79),
				Vector2(0.32, 0.79), Vector2(0.32, 0.60), Vector2(0.82, 0.60),
				Vector2(0.82, 0.40), Vector2(0.32, 0.40), Vector2(0.32, 0.21),
				Vector2(0.94, 0.21), Vector2(0.94, 0.00), Vector2(0.08, 0.00),
			])]
		"L":
			return [PackedVector2Array([
				Vector2(0.10, 1.00), Vector2(0.34, 1.00), Vector2(0.34, 0.21),
				Vector2(0.94, 0.21), Vector2(0.94, 0.00), Vector2(0.10, 0.00),
			])]
		"A":
			return [
				PackedVector2Array([
					Vector2(0.37, 1.00), Vector2(0.63, 1.00), Vector2(0.98, 0.00),
					Vector2(0.74, 0.00), Vector2(0.66, 0.23), Vector2(0.34, 0.23),
					Vector2(0.26, 0.00), Vector2(0.02, 0.00),
				]),
				PackedVector2Array([
					Vector2(0.50, 0.74), Vector2(0.60, 0.42), Vector2(0.40, 0.42),
				]),
			]
		"S":
			return [PackedVector2Array([
				Vector2(0.89, 0.78), Vector2(0.68, 0.78), Vector2(0.64, 0.83),
				Vector2(0.36, 0.83), Vector2(0.28, 0.76), Vector2(0.28, 0.68),
				Vector2(0.36, 0.62), Vector2(0.73, 0.56), Vector2(0.93, 0.42),
				Vector2(0.93, 0.17), Vector2(0.74, 0.00), Vector2(0.25, 0.00),
				Vector2(0.07, 0.16), Vector2(0.07, 0.26), Vector2(0.29, 0.26),
				Vector2(0.34, 0.19), Vector2(0.66, 0.19), Vector2(0.72, 0.25),
				Vector2(0.72, 0.34), Vector2(0.64, 0.40), Vector2(0.27, 0.45),
				Vector2(0.08, 0.59), Vector2(0.08, 0.83), Vector2(0.27, 1.00),
				Vector2(0.74, 1.00), Vector2(0.89, 0.87),
			])]
		"M":
			return [PackedVector2Array([
				Vector2(0.03, 0.00), Vector2(0.03, 1.00), Vector2(0.28, 1.00),
				Vector2(0.50, 0.47), Vector2(0.72, 1.00), Vector2(0.97, 1.00),
				Vector2(0.97, 0.00), Vector2(0.75, 0.00), Vector2(0.75, 0.56),
				Vector2(0.58, 0.16), Vector2(0.42, 0.16), Vector2(0.25, 0.56),
				Vector2(0.25, 0.00),
			])]
		"N":
			return [PackedVector2Array([
				Vector2(0.06, 0.00), Vector2(0.06, 1.00), Vector2(0.30, 1.00),
				Vector2(0.70, 0.37), Vector2(0.70, 1.00), Vector2(0.94, 1.00),
				Vector2(0.94, 0.00), Vector2(0.70, 0.00), Vector2(0.30, 0.63),
				Vector2(0.30, 0.00),
			])]
		"D":
			return [
				PackedVector2Array([
					Vector2(0.07, 0.00), Vector2(0.07, 1.00), Vector2(0.62, 1.00),
					Vector2(0.86, 0.85), Vector2(0.95, 0.64), Vector2(0.95, 0.36),
					Vector2(0.86, 0.15), Vector2(0.62, 0.00),
				]),
				PackedVector2Array([
					Vector2(0.30, 0.21), Vector2(0.30, 0.79), Vector2(0.56, 0.79),
					Vector2(0.70, 0.66), Vector2(0.73, 0.50), Vector2(0.70, 0.34),
					Vector2(0.56, 0.21),
				]),
			]
		"I":
			return [PackedVector2Array([
				Vector2(0.22, 0.00), Vector2(0.22, 1.00), Vector2(0.78, 1.00), Vector2(0.78, 0.00),
			])]
		"G":
			return [PackedVector2Array([
				Vector2(0.89, 0.74), Vector2(0.68, 0.74), Vector2(0.62, 0.81),
				Vector2(0.38, 0.81), Vector2(0.27, 0.68), Vector2(0.27, 0.32),
				Vector2(0.38, 0.19), Vector2(0.64, 0.19), Vector2(0.72, 0.29),
				Vector2(0.72, 0.39), Vector2(0.50, 0.39), Vector2(0.50, 0.57),
				Vector2(0.94, 0.57), Vector2(0.94, 0.14), Vector2(0.74, 0.00),
				Vector2(0.27, 0.00), Vector2(0.07, 0.20), Vector2(0.07, 0.80),
				Vector2(0.27, 1.00), Vector2(0.73, 1.00), Vector2(0.89, 0.86),
			])]
		_:
			return [PackedVector2Array([
				Vector2(0.15, 0.00), Vector2(0.15, 1.00), Vector2(0.85, 1.00), Vector2(0.85, 0.00),
			])]
