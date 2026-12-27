class_name CageAtmosphereBuilder
extends Node3D
## Construye el Stage 5 ("La Jaula"): octógono de malla ciclónica en un solar entre naves, de noche.
## - 4 portones (uno por punto cardinal) con túnel oscuro detrás: por ahí entra la gente sin aparecer de la nada.
## - 8 tramos de gradas alrededor. `get_crowd_slots()` entrega el sitio de cada espectador a `ArenaCrowd`.
## - El jugador no puede salir por los portones (capa 7 = PlayerBlocker); los rivales sí los cruzan.

const APOTHEM: float = 7.8
const FENCE_H: float = 3.5
const GATE_W: float = 1.25
const GATE_H: float = 2.30
const TUNNEL_W: float = 2.5
const TUNNEL_H: float = 2.75
const TUNNEL_LEN: float = 7.0
const STAND_START: float = 9.7
const ROW_DEPTH: float = 0.86
const ROW_RISE: float = 0.44
const ROW_BASE: float = 0.55
const ROWS: int = 5
const WALL_DIST: float = 17.5

var _is_low_perf: bool = false
var _gates: Array[InteractiveDoor] = []
var _gate_lamps: Array[OmniLight3D] = []
var _gate_bulbs: Array[StandardMaterial3D] = []
var _gate_flash: Array[float] = []
var _slots: Array[Transform3D] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Material -> Array[Transform3D]: cajas decorativas agrupadas para dibujarlas en una sola llamada por material
var _boxes: Dictionary = {}

var _mat_concrete: Material = null
var _mat_steel: StandardMaterial3D = null
var _mat_dark: StandardMaterial3D = null
var _mat_brick: Material = null
var _mat_plank: Material = null


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_rng.seed = 5150
	_mat_concrete = _pbr("dock_concrete", Color(0.52, 0.52, 0.54), 0.35)
	_mat_brick = _pbr("brick", Color(0.78, 0.66, 0.62), 0.30)
	_mat_plank = _pbr("hallway_wood", Color(0.50, 0.42, 0.36), 0.55)
	_mat_steel = _flat(Color(0.30, 0.32, 0.35), 0.42, 0.75)
	_mat_dark = _flat(Color(0.05, 0.05, 0.06), 0.85, 0.0)

	_build_ground()
	for k: int in range(8):
		_build_side(k)
	_build_surroundings()
	_build_lights()
	_flush_boxes()
	SoundManager.start_hallway_ambience(Vector3(0.0, 6.5, 0.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	# Farol de cada portón: rojo en reposo; se enciende en blanco cálido cuando alguien está entrando
	for i: int in range(_gate_lamps.size()):
		_gate_flash[i] = maxf(0.0, _gate_flash[i] - delta * 0.55)
		var w: float = clampf(_gate_flash[i], 0.0, 1.0)
		var col: Color = Color(1.0, 0.13, 0.08).lerp(Color(1.0, 0.86, 0.62), w)
		_gate_lamps[i].light_color = col
		_gate_lamps[i].light_energy = lerpf(0.9, 3.4, w)
		_gate_bulbs[i].emission = col
		_gate_bulbs[i].emission_energy_multiplier = lerpf(1.6, 5.0, w)


func get_gates() -> Array[InteractiveDoor]:
	return _gates


func get_crowd_slots() -> Array[Transform3D]:
	return _slots


## Avisa con luz de que por el portón `index` va a entrar alguien.
func flash_gate(index: int) -> void:
	if index >= 0 and index < _gate_flash.size():
		_gate_flash[index] = 1.7


func _build_ground() -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Suelo"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(60.0, 1.0, 60.0)
	col.shape = sh
	col.position.y = -0.5
	body.add_child(col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(60.0, 60.0)
	pm.material = _pbr("asphalt", Color(0.50, 0.50, 0.53), 0.34)
	mi.mesh = pm
	body.add_child(mi)

	# Octógono pintado a mano sobre el asfalto
	var paint: StandardMaterial3D = _flat(Color(0.50, 0.44, 0.30), 0.9, 0.0)
	var r: float = APOTHEM - 1.5
	var w: float = 2.0 * r * tan(PI / 8.0)
	for k: int in range(8):
		_box(_side_basis(k), Vector3(0.0, 0.004, r), Vector3(w + 0.04, 0.008, 0.10), paint)


func _side_basis(k: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, float(k) * PI / 4.0), Vector3.ZERO)


func _build_side(k: int) -> void:
	var xf: Transform3D = _side_basis(k)
	var side_w: float = 2.0 * APOTHEM * tan(PI / 8.0)
	var has_gate: bool = (k % 2 == 0)

	if has_gate:
		var hole: float = GATE_W + 0.18
		var part_w: float = (side_w - hole) * 0.5
		for s: float in [-1.0, 1.0]:
			_fence(xf, Vector3(s * (hole + part_w) * 0.5, FENCE_H * 0.5, APOTHEM), Vector2(part_w, FENCE_H))
			_box(xf, Vector3(s * (hole * 0.5 + 0.03), FENCE_H * 0.5, APOTHEM), Vector3(0.09, FENCE_H, 0.09), _mat_steel)
		var top_h: float = FENCE_H - GATE_H - 0.12
		_fence(xf, Vector3(0.0, FENCE_H - top_h * 0.5, APOTHEM), Vector2(hole, top_h))
		_build_gate_and_tunnel(xf, k)
	else:
		_fence(xf, Vector3(0.0, FENCE_H * 0.5, APOTHEM), Vector2(side_w, FENCE_H))
		_box(xf, Vector3(0.0, FENCE_H * 0.5, APOTHEM), Vector3(0.06, FENCE_H, 0.06), _mat_steel)

	# Marco de tubo: esquina, largueros y zócalo de hormigón
	_box(xf, Vector3(side_w * 0.5, FENCE_H * 0.5 + 0.1, APOTHEM), Vector3(0.15, FENCE_H + 0.2, 0.15), _mat_steel)
	_box(xf, Vector3(0.0, FENCE_H, APOTHEM), Vector3(side_w, 0.08, 0.08), _mat_steel)
	for s: float in [-1.0, 1.0]:
		var rail_w: float = (side_w - (GATE_W + 0.2 if has_gate else 0.0)) * 0.5
		_box(xf, Vector3(s * (side_w - rail_w) * 0.5, 0.09, APOTHEM), Vector3(rail_w, 0.18, 0.16), _mat_concrete)
		_box(xf, Vector3(s * (side_w - rail_w) * 0.5, 1.75, APOTHEM), Vector3(rail_w, 0.05, 0.05), _mat_steel)

	_build_stand(xf, has_gate)


func _build_gate_and_tunnel(xf: Transform3D, k: int) -> void:
	var gate: InteractiveDoor = InteractiveDoor.new()
	gate.name = "Porton_%d" % (k / 2)
	gate.door_width = GATE_W
	gate.door_height = GATE_H
	# Abre hacia dentro de la jaula para no barrer a quien espera en el túnel
	gate.swing_sign = 1.0
	gate.door_color = Color(0.20, 0.22, 0.25, 1.0)
	gate.frame_color = Color(0.14, 0.15, 0.17, 1.0)
	gate.transform = xf * Transform3D(Basis(), Vector3(0.0, 0.0, APOTHEM))
	add_child(gate)
	_gates.append(gate)

	# Barrera solo para el jugador (capa 7): los rivales pasan, él no se escapa
	_collider(xf, Vector3(0.0, 1.75, APOTHEM + 0.18), Vector3(GATE_W + 0.4, 3.5, 0.12), 64, [&"env_boundary", &"env_no_climb"])

	var mid: float = APOTHEM + TUNNEL_LEN * 0.5 + 0.1
	for s: float in [-1.0, 1.0]:
		var wall_p: Vector3 = Vector3(s * (TUNNEL_W * 0.5 + 0.1), TUNNEL_H * 0.5, mid)
		_collider(xf, wall_p, Vector3(0.2, TUNNEL_H, TUNNEL_LEN), 1, [&"env_wall", &"env_no_climb"])
		_box(xf, wall_p, Vector3(0.2, TUNNEL_H, TUNNEL_LEN), _mat_concrete)
		# Cierre entre la malla y el túnel para que no se vea el hueco
		var gap: float = (TUNNEL_W - GATE_W) * 0.5
		_collider(xf, Vector3(s * (GATE_W * 0.5 + gap * 0.5 + 0.08), TUNNEL_H * 0.5, APOTHEM + 0.22), Vector3(gap, TUNNEL_H, 0.12), 1, [&"env_wall", &"env_no_climb"])
		_box(xf, Vector3(s * (GATE_W * 0.5 + gap * 0.5 + 0.08), TUNNEL_H * 0.5, APOTHEM + 0.22), Vector3(gap, TUNNEL_H, 0.12), _mat_dark)
	_box(xf, Vector3(0.0, TUNNEL_H + 0.08, mid), Vector3(TUNNEL_W + 0.4, 0.16, TUNNEL_LEN), _mat_concrete)
	_collider(xf, Vector3(0.0, TUNNEL_H * 0.5, APOTHEM + TUNNEL_LEN + 0.2), Vector3(TUNNEL_W + 0.4, TUNNEL_H, 0.2), 1, [&"env_wall", &"env_no_climb"])
	_box(xf, Vector3(0.0, TUNNEL_H * 0.5, APOTHEM + TUNNEL_LEN + 0.2), Vector3(TUNNEL_W + 0.4, TUNNEL_H, 0.2), _mat_dark)

	var bulb_mat: StandardMaterial3D = _flat(Color(0.1, 0.02, 0.02), 0.4, 0.0)
	bulb_mat.emission_enabled = true
	_gate_bulbs.append(bulb_mat)
	_box(xf, Vector3(0.0, GATE_H + 0.24, APOTHEM - 0.10), Vector3(0.34, 0.11, 0.10), bulb_mat)
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.position = xf * Vector3(0.0, GATE_H + 0.15, APOTHEM - 0.55)
	lamp.omni_range = 4.6
	lamp.omni_attenuation = 1.4
	add_child(lamp)
	_gate_lamps.append(lamp)
	_gate_flash.append(0.0)


func _build_stand(xf: Transform3D, has_gate: bool) -> void:
	var hole: float = TUNNEL_W + 0.4 if has_gate else 0.0
	# Valla baja que separa al público de la jaula
	var front_w: float = 2.0 * (STAND_START - 0.35) * tan(PI / 8.0)
	for s: float in [-1.0, 1.0]:
		var bw: float = (front_w - hole) * 0.5
		_box(xf, Vector3(s * (hole + bw) * 0.5, 0.55, STAND_START - 0.35), Vector3(bw, 1.1, 0.08), _mat_dark)
		_box(xf, Vector3(s * (hole + bw) * 0.5, 1.12, STAND_START - 0.35), Vector3(bw, 0.06, 0.12), _mat_steel)

	for i: int in range(ROWS):
		var z0: float = STAND_START + float(i) * ROW_DEPTH
		var top: float = ROW_BASE + float(i) * ROW_RISE
		var w: float = 2.0 * (z0 + ROW_DEPTH * 0.5) * tan(PI / 8.0)
		var bw: float = (w - hole) * 0.5
		for s: float in [-1.0, 1.0]:
			var cx: float = s * (hole + bw) * 0.5
			_box(xf, Vector3(cx, top * 0.5, z0 + ROW_DEPTH * 0.5), Vector3(bw, top, ROW_DEPTH), _mat_concrete)
			_box(xf, Vector3(cx, top + 0.02, z0 + ROW_DEPTH * 0.40), Vector3(bw, 0.04, ROW_DEPTH * 0.6), _mat_plank)
			_seat_row(xf, cx, bw, top + 0.04, z0 + ROW_DEPTH * 0.5)

	# La gente también se sube encima del túnel, justo sobre el portón
	if has_gate:
		for i: int in range(4):
			var z: float = STAND_START - 0.3 + float(i) * 0.95
			_seat_row(xf, 0.0, TUNNEL_W + 0.3, TUNNEL_H + 0.16, z)
		_box(xf, Vector3(0.0, TUNNEL_H + 1.05, STAND_START - 0.75), Vector3(TUNNEL_W + 0.4, 0.06, 0.06), _mat_steel)


func _seat_row(xf: Transform3D, cx: float, width: float, y: float, z: float) -> void:
	var count: int = int(floorf(width / 0.68))
	for i: int in range(count):
		if _rng.randf() < 0.10:
			continue
		var x: float = cx - width * 0.5 + (float(i) + 0.5) * width / float(count) + _rng.randf_range(-0.09, 0.09)
		var face: Basis = Basis(Vector3.UP, PI + _rng.randf_range(-0.22, 0.22))
		var sc: float = _rng.randf_range(0.93, 1.06)
		_slots.append(xf * Transform3D(face.scaled(Vector3(sc, sc, sc)), Vector3(x, y, z + _rng.randf_range(-0.10, 0.10))))


func _build_surroundings() -> void:
	# Naves de ladrillo que encierran el solar
	for k: int in range(4):
		var xf: Transform3D = _side_basis(k * 2)
		_box(xf, Vector3(0.0, 5.5, WALL_DIST), Vector3(WALL_DIST * 2.0 + 1.0, 11.0, 0.6), _mat_brick)
		_box(xf, Vector3(0.0, 11.1, WALL_DIST - 0.1), Vector3(WALL_DIST * 2.0 + 1.0, 0.25, 0.9), _mat_concrete)
		for i: int in range(6):
			var x: float = -12.5 + float(i) * 5.0
			_box(xf, Vector3(x, 6.6, WALL_DIST - 0.32), Vector3(1.7, 1.5, 0.08), _mat_dark)

	# Rótulo pintado y neón
	var sign_lbl: Label3D = Label3D.new()
	sign_lbl.text = "LA JAULA"
	sign_lbl.font_size = 220
	sign_lbl.outline_size = 0
	sign_lbl.pixel_size = 0.0105
	sign_lbl.modulate = Color(2.6, 0.42, 0.26)
	sign_lbl.position = Vector3(0.0, 9.1, -(WALL_DIST - 0.42))
	add_child(sign_lbl)
	var tag: Label3D = Label3D.new()
	tag.text = "AQUÍ NADIE GANA · SOLO DURA"
	tag.font_size = 90
	tag.outline_size = 0
	tag.pixel_size = 0.0085
	tag.modulate = Color(0.95, 0.84, 0.62)
	tag.position = Vector3(0.0, 7.55, -(WALL_DIST - 0.42))
	add_child(tag)
	var sign_light: OmniLight3D = OmniLight3D.new()
	sign_light.position = Vector3(0.0, 8.6, -(WALL_DIST - 1.8))
	sign_light.light_color = Color(1.0, 0.26, 0.16)
	sign_light.light_energy = 2.4
	sign_light.omni_range = 9.0
	add_child(sign_light)

	# Guirnaldas de bombillas desde lo alto de la jaula hasta las naves
	var warm: StandardMaterial3D = _flat(Color(0.3, 0.2, 0.1), 0.4, 0.0)
	warm.emission_enabled = true
	warm.emission = Color(1.0, 0.70, 0.36)
	warm.emission_energy_multiplier = 3.2
	for k: int in range(8):
		var xf: Transform3D = Transform3D(Basis(Vector3.UP, (float(k) + 0.5) * PI / 4.0), Vector3.ZERO)
		for i: int in range(11):
			var u: float = float(i) / 10.0
			var y: float = lerpf(FENCE_H + 1.9, 7.6, u) - sin(u * PI) * 0.9
			_box(xf, Vector3(0.0, y, lerpf(8.5, 17.0, u)), Vector3(0.075, 0.10, 0.075), warm)


func _build_lights() -> void:
	# Cuatro focos sobre mástiles cruzando la jaula; solo dos proyectan sombra para no ahogar la GPU
	for k: int in range(4):
		var a: float = (float(k) + 0.5) * PI * 0.5
		var dir: Vector3 = Vector3(sin(a), 0.0, cos(a))
		var p: Vector3 = dir * 8.35 + Vector3(0.0, 8.15, 0.0)
		var xf: Transform3D = Transform3D(Basis(Vector3.UP, a), Vector3.ZERO)
		_box(xf, Vector3(0.0, 4.2, 8.85), Vector3(0.18, 8.4, 0.18), _mat_steel)
		var glow: StandardMaterial3D = _flat(Color(1, 1, 1), 0.3, 0.0)
		glow.emission_enabled = true
		glow.emission = Color(1.0, 0.93, 0.80)
		glow.emission_energy_multiplier = 6.0
		_box(xf, Vector3(0.0, 8.45, 8.65), Vector3(1.3, 0.36, 0.14), glow)
		var sp: SpotLight3D = SpotLight3D.new()
		sp.position = p
		sp.light_color = Color(1.0, 0.92, 0.78) if k % 2 == 0 else Color(0.80, 0.90, 1.0)
		sp.light_energy = 30.0 if k % 2 == 0 else 19.0
		sp.spot_range = 21.0
		sp.spot_angle = 47.0
		sp.spot_attenuation = 0.9
		sp.shadow_enabled = (k % 2 == 0) and not (_is_low_perf and k > 0)
		sp.shadow_blur = 1.0
		sp.light_size = 0.0 # sin penumbra variable: costaba 1 ms, que aquí paga la niebla
		sp.light_volumetric_fog_energy = 0.015 # la niebla la dibuja el haz de abajo; el foco entero la volvería lechosa
		add_child(sp)
		sp.look_at(Vector3(-dir.x * 1.5, 0.0, -dir.z * 1.5), Vector3.UP)
		FogBeam.add(self, p, Vector3(-dir.x * 1.5, 0.0, -dir.z * 1.5), 11.0, sp.light_color, 60.0)
		# Relleno cálido sobre las gradas: el público se lee sin robar protagonismo a la pelea
		var fill: OmniLight3D = OmniLight3D.new()
		fill.position = dir * 11.5 + Vector3(0.0, 5.6, 0.0)
		fill.light_color = Color(1.0, 0.72, 0.46)
		fill.light_energy = 5.0
		fill.light_volumetric_fog_energy = 0.05
		fill.omni_range = 13.0
		add_child(fill)


## --- Piezas -------------------------------------------------------------------------------------

func _fence(xf: Transform3D, pos: Vector3, size: Vector2) -> void:
	_collider(xf, pos, Vector3(size.x, size.y, 0.10), 1, [&"env_wall", &"env_no_climb"], 7.0, 24.0)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var qm: QuadMesh = QuadMesh.new()
	qm.size = size
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = load("res://shaders/chainlink_fence.gdshader") as Shader
	qm.material = sm
	mi.mesh = qm
	mi.transform = xf * Transform3D(Basis(), pos)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _collider(xf: Transform3D, pos: Vector3, size: Vector3, layer: int, groups: Array[StringName], hp_bonus: float = 10.0, st_bonus: float = 30.0) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	for g: StringName in groups:
		body.add_to_group(g)
	body.set_meta(&"env_damage_bonus", hp_bonus)
	body.set_meta(&"env_structure_bonus", st_bonus)
	body.transform = xf * Transform3D(Basis(), pos)
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	add_child(body)


func _box(xf: Transform3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	if not _boxes.has(mat):
		_boxes[mat] = []
	(_boxes[mat] as Array).append(xf * Transform3D(Basis().scaled(size), pos))


func _flush_boxes() -> void:
	for mat_v: Variant in _boxes.keys():
		var list: Array = _boxes[mat_v] as Array
		var bm: BoxMesh = BoxMesh.new()
		bm.material = mat_v as Material
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = bm
		mm.instance_count = list.size()
		for i: int in range(list.size()):
			mm.set_instance_transform(i, list[i] as Transform3D)
		var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
		node.multimesh = mm
		add_child(node)
	_boxes.clear()


func _flat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m


func _pbr(prefix: String, tint: Color, uv_scale: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load("res://shaders/dry_surface.gdshader") as Shader
	m.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/%s_albedo.jpg" % prefix))
	m.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/%s_normal.png" % prefix))
	m.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/%s_orm.png" % prefix))
	m.set_shader_parameter(&"tint", tint)
	m.set_shader_parameter(&"uv_scale", uv_scale)
	return m
