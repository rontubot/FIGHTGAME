class_name PlazaAtmosphereBuilder
extends Node3D
## Construye el Stage 0 ("La Plaza", tutorial): plaza de barrio de noche, casi a oscuras.
## - Monumento central macizo y puestos de mercadillo recogidos (mesas y cajas) repartidos alrededor:
##   desde cualquier punto de la plaza hay algo a menos de ~3 m contra lo que estampar a un rival con [E].
## - Setos y muretes cierran el paso al jugador; los rivales entran por cuatro bocacalles a oscuras (`get_entries()`).

const HALF_X: float = 9.0
const NORTH_Z: float = -9.0
const SOUTH_Z: float = 16.0
const GAP_W: float = 3.0
const FACADE_DIST: float = 11.0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Material -> Array[Transform3D]: piezas decorativas agrupadas para dibujarlas en una sola llamada por material
var _boxes: Dictionary = {}
var _rods: Array[Transform3D] = []
var _entries: Array[Vector3] = []
var _gate_marks: Array[Node3D] = []
var _flicker_light: OmniLight3D = null
var _flicker_mat: StandardMaterial3D = null
var _flicker_t: float = 0.0
var _is_low_perf: bool = false

var _mat_stone: Material = null
var _mat_stone_dark: Material = null
var _mat_plaster: Material = null
var _mat_brick: Material = null
var _mat_wood: Material = null
var _mat_iron: StandardMaterial3D = null
var _mat_joint: StandardMaterial3D = null
var _mat_hedge: StandardMaterial3D = null
var _mat_bark: StandardMaterial3D = null


func _ready() -> void:
	_is_low_perf = SettingsManager != null and SettingsManager.is_low_perf_mode()
	_rng.seed = 1871
	_mat_stone = _pbr("dock_concrete", Color(0.50, 0.49, 0.48), 0.42)
	_mat_stone_dark = _pbr("dock_concrete", Color(0.30, 0.30, 0.32), 0.55)
	_mat_plaster = _pbr("tenement_plaster", Color(0.36, 0.33, 0.32), 0.22)
	_mat_brick = _pbr("brick", Color(0.44, 0.36, 0.34), 0.30)
	_mat_wood = _pbr("hallway_wood", Color(0.42, 0.34, 0.28), 0.70)
	_mat_iron = _flat(Color(0.055, 0.060, 0.065), 0.48, 0.65)
	_mat_joint = _flat(Color(0.045, 0.045, 0.05), 0.95, 0.0)
	_mat_hedge = _flat(Color(0.030, 0.052, 0.030), 0.95, 0.0)
	_mat_bark = _flat(Color(0.075, 0.062, 0.052), 0.95, 0.0)

	_build_ground()
	_build_monument()
	_build_market()
	_build_border()
	_build_facades()
	_build_trees()
	_build_lamps()
	_flush()
	SoundManager.start_hallway_ambience(Vector3(-6.6, 4.0, 9.5))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	# Una farola medio fundida
	_flicker_t -= delta
	if _flicker_t <= 0.0 and _flicker_light != null:
		var on: bool = _rng.randf() < 0.62
		_flicker_t = _rng.randf_range(0.6, 3.2) if on else _rng.randf_range(0.04, 0.16)
		_flicker_light.light_energy = 2.6 if on else 0.25
		_flicker_mat.emission_energy_multiplier = 3.4 if on else 0.3


## Bocacalles por las que entra la gente (norte-este, oeste, este y sur).
func get_entries() -> Array[Vector3]:
	return _entries


## Punto ya dentro de la plaza, justo pasada la bocacalle más cercana a `pos`.
func get_gate_mark(pos: Vector3) -> Node3D:
	var best: Node3D = _gate_marks[0]
	for m: Node3D in _gate_marks:
		if m.global_position.distance_squared_to(pos) < best.global_position.distance_squared_to(pos):
			best = m
	return best


func is_inside(pos: Vector3) -> bool:
	return absf(pos.x) < HALF_X - 0.6 and pos.z > NORTH_Z + 0.6 and pos.z < SOUTH_Z - 0.6


func _build_ground() -> void:
	_collider("Suelo", Vector3(0.0, -0.5, 3.5), Vector3(70.0, 1.0, 70.0), 1, [])
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(70.0, 70.0)
	pm.material = _mat_stone_dark
	mi.mesh = pm
	mi.position.z = 3.5
	add_child(mi)

	# Losas: juntas finas a matajunta solo donde se camina
	var x0: float = -HALF_X
	var row: int = 0
	var z: float = NORTH_Z
	while z <= SOUTH_Z + 0.01:
		_box(Vector3(0.0, 0.0015, z), Vector3(HALF_X * 2.0, 0.003, 0.022), _mat_joint)
		var x: float = x0 + (0.65 if row % 2 == 0 else 0.0)
		while x < HALF_X and z < SOUTH_Z - 0.1:
			_box(Vector3(x, 0.0015, z + 0.5), Vector3(0.022, 0.003, 1.0), _mat_joint)
			x += 1.3
		z += 1.0
		row += 1
	# Cenefa clara alrededor del monumento
	for k: int in range(16):
		var a: float = TAU * float(k) / 16.0
		_boxes_add(_mat_stone, Transform3D(Basis(Vector3.UP, a).scaled_local(Vector3(1.02, 0.008, 0.34)), Vector3(sin(a) * 2.5, 0.002, cos(a) * 2.5)))


func _build_monument() -> void:
	# Pedestal octogonal: dos cajas giradas 45º bastan como colisión
	for k: int in range(2):
		var body: StaticBody3D = _collider("Monumento_%d" % k, Vector3(0.0, 1.0, 0.0), Vector3(2.3, 2.0, 2.3), 1, [&"env_wall", &"env_no_climb"])
		body.rotation.y = float(k) * PI / 4.0
	for tier: Array in [[1.32, 0.22, 0.11], [1.16, 1.55, 0.99], [1.28, 0.20, 1.86]]:
		_prism(Vector3(0.0, tier[2], 0.0), tier[0], tier[0], tier[1], 8, _mat_stone)
	# Obelisco y remate
	_prism(Vector3(0.0, 4.75, 0.0), 0.34, 0.62, 5.6, 4, _mat_stone)
	_prism(Vector3(0.0, 7.85, 0.0), 0.0, 0.34, 0.6, 4, _mat_iron)
	_box(Vector3(0.0, 1.05, 1.10), Vector3(0.95, 0.60, 0.05), _mat_iron)
	var plaque: Label3D = Label3D.new()
	plaque.text = "A LOS QUE\nSIGUIERON EN PIE"
	plaque.font_size = 64
	plaque.pixel_size = 0.0016
	plaque.outline_size = 0
	plaque.modulate = Color(0.62, 0.52, 0.34)
	plaque.shaded = true
	plaque.position = Vector3(0.0, 1.05, 1.13)
	add_child(plaque)


## Mesas y cajas del mercadillo: `InteractiveObstacle` las convierte en objetos que se deslizan y se rompen.
func _build_market() -> void:
	for t: Array in [
		[3.3, 7.4, 0.12], [-3.4, 5.2, -0.2], [4.9, 1.2, 1.45], [-4.9, -0.6, 1.62], [0.9, -5.7, 0.05], [-3.7, 10.6, 0.15],
	]:
		_obstacle("PuestoTable", Vector3(t[0], 0.44, t[1]), Vector3(1.7, 0.88, 0.85), t[2])
	for c: Array in [
		[5.6, 4.6, 0.3], [-6.4, 4.9, 0.7], [3.9, 11.4, -0.25], [-3.3, -4.2, 0.4], [4.6, -3.0, 0.15],
	]:
		_obstacle("CajaCrate", Vector3(c[0], 0.45, c[1]), Vector3(1.05, 0.90, 1.05), c[2])
	# Toldos recogidos junto al borde: cuatro palos y la lona atada arriba
	for p: Array in [[-7.4, 6.6], [7.5, 8.6], [7.4, -3.4]]:
		for sx: float in [-0.95, 0.95]:
			for sz: float in [-0.7, 0.7]:
				_box(Vector3(p[0] + sx * 0.6, 1.15, p[1] + sz), Vector3(0.05, 2.3, 0.05), _mat_iron)
		_box(Vector3(p[0], 2.32, p[1]), Vector3(1.3, 0.16, 1.7), _flat(Color(0.20, 0.055, 0.05), 0.9, 0.0))
		_collider("Toldo", Vector3(p[0], 1.1, p[1]), Vector3(1.25, 2.2, 1.55), 1, [&"env_wall", &"env_no_climb"])
		_box(Vector3(p[0], 0.40, p[1]), Vector3(1.1, 0.80, 1.4), _mat_wood)


func _build_border() -> void:
	_entries = [
		Vector3(5.4, 0.05, NORTH_Z - 4.5),
		Vector3(-HALF_X - 4.5, 0.05, 2.0),
		Vector3(HALF_X + 4.5, 0.05, 6.2),
		Vector3(0.0, 0.05, SOUTH_Z + 4.5),
	]
	for p: Vector3 in [Vector3(5.4, 0, NORTH_Z + 2.2), Vector3(-HALF_X + 2.2, 0, 2.0), Vector3(HALF_X - 2.2, 0, 6.2), Vector3(0, 0, SOUTH_Z - 2.2)]:
		var mark: Marker3D = Marker3D.new()
		mark.position = p
		add_child(mark)
		_gate_marks.append(mark)
	_border_run(Vector3(-HALF_X, 0, NORTH_Z), Vector3(HALF_X, 0, NORTH_Z), Vector3(5.4, 0, NORTH_Z))
	_border_run(Vector3(-HALF_X, 0, SOUTH_Z), Vector3(HALF_X, 0, SOUTH_Z), Vector3(0.0, 0, SOUTH_Z))
	_border_run(Vector3(-HALF_X, 0, NORTH_Z), Vector3(-HALF_X, 0, SOUTH_Z), Vector3(-HALF_X, 0, 2.0))
	_border_run(Vector3(HALF_X, 0, NORTH_Z), Vector3(HALF_X, 0, SOUTH_Z), Vector3(HALF_X, 0, 6.2))
	# Bancos de espaldas al seto
	for b: Array in [[-8.0, 9.0, PI * 0.5], [-8.0, -4.6, PI * 0.5], [8.0, 0.6, -PI * 0.5], [8.0, 12.6, -PI * 0.5], [-3.6, 15.0, 0.0], [-2.6, -8.0, PI]]:
		_bench(Vector3(b[0], 0.0, b[1]), b[2])


## Murete con seto entre dos puntos dejando libre la bocacalle `gap`; ahí solo hay una barrera para el jugador (capa 7).
func _border_run(a: Vector3, b: Vector3, gap: Vector3) -> void:
	var dir: Vector3 = (b - a).normalized()
	for seg: Array in [[a, gap - dir * GAP_W * 0.5], [gap + dir * GAP_W * 0.5, b]]:
		var p0: Vector3 = seg[0]
		var p1: Vector3 = seg[1]
		var length: float = p0.distance_to(p1)
		var mid: Vector3 = (p0 + p1) * 0.5
		var along_x: bool = absf(dir.x) > 0.5
		var full: Vector3 = Vector3(length, 1.0, 0.7) if along_x else Vector3(0.7, 1.0, length)
		_box(mid + Vector3(0.0, 0.25, 0.0), full * Vector3(1.0, 0.5, 1.0), _mat_stone)
		_box(mid + Vector3(0.0, 0.85, 0.0), full * (Vector3(1.0, 0.72, 0.72) if along_x else Vector3(0.72, 0.72, 1.0)), _mat_hedge)
		# Hojas sueltas que rompen el borde recto del seto
		var n: int = int(length * (3.0 if _is_low_perf else 6.0))
		for i: int in range(n):
			var p: Vector3 = p0.lerp(p1, _rng.randf()) + Vector3(_rng.randf_range(-0.27, 0.27), _rng.randf_range(0.75, 1.27), _rng.randf_range(-0.27, 0.27))
			var s: float = _rng.randf_range(0.14, 0.30)
			_boxes_add(_mat_hedge, Transform3D(Basis.from_euler(Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0.0)).scaled_local(Vector3(s, s, s)), p))
		_collider("Seto", mid + Vector3(0.0, 1.3, 0.0), Vector3(full.x, 2.6, full.z), 1, [&"env_wall", &"env_no_climb"])
	var gap_size: Vector3 = Vector3(GAP_W, 3.0, 0.2) if absf(dir.x) > 0.5 else Vector3(0.2, 3.0, GAP_W)
	_collider("Bocacalle", gap + Vector3(0.0, 1.5, 0.0), gap_size, 64, [&"env_boundary", &"env_no_climb"])


func _bench(pos: Vector3, yaw: float) -> void:
	var xf: Transform3D = Transform3D(Basis(Vector3.UP, yaw), pos)
	for i: int in range(3):
		_boxes_add(_mat_wood, xf * Transform3D(Basis().scaled(Vector3(1.7, 0.045, 0.12)), Vector3(0.0, 0.46, -0.15 + float(i) * 0.15)))
	for i: int in range(2):
		_boxes_add(_mat_wood, xf * Transform3D(Basis().scaled(Vector3(1.7, 0.12, 0.04)), Vector3(0.0, 0.68 + float(i) * 0.18, 0.26)))
	for sx: float in [-0.7, 0.7]:
		_boxes_add(_mat_iron, xf * Transform3D(Basis().scaled(Vector3(0.06, 0.46, 0.44)), Vector3(sx, 0.23, 0.0)))
		_boxes_add(_mat_iron, xf * Transform3D(Basis().scaled(Vector3(0.06, 0.52, 0.05)), Vector3(sx, 0.70, 0.29)))
	var body: StaticBody3D = _collider("BancoMetal", pos + Vector3(0.0, 0.45, 0.0), Vector3(1.75, 0.90, 0.60), 1, [&"env_wall", &"env_no_climb"])
	body.rotation.y = yaw


## Edificios oscuros alrededor, con soportales y alguna ventana encendida.
func _build_facades() -> void:
	var lit: StandardMaterial3D = _flat(Color(0.12, 0.08, 0.04), 0.6, 0.0)
	lit.emission_enabled = true
	lit.emission = Color(1.0, 0.66, 0.30)
	lit.emission_energy_multiplier = 0.85
	var glass: StandardMaterial3D = _flat(Color(0.012, 0.015, 0.020), 0.25, 0.2)
	var cz: float = (NORTH_Z + SOUTH_Z) * 0.5
	var half_z: float = (SOUTH_Z - NORTH_Z) * 0.5
	for side: Array in [[0.0, half_z + FACADE_DIST], [PI, half_z + FACADE_DIST], [PI * 0.5, HALF_X + FACADE_DIST], [-PI * 0.5, HALF_X + FACADE_DIST]]:
		var xf: Transform3D = Transform3D(Basis(Vector3.UP, side[0]), Vector3(0.0, 0.0, cz))
		var d: float = side[1]
		var x: float = -27.0
		while x < 27.0:
			var w: float = _rng.randf_range(7.0, 11.0)
			var h: float = _rng.randf_range(9.0, 15.0)
			var mat: Material = _mat_plaster if _rng.randf() < 0.6 else _mat_brick
			var c: float = x + w * 0.5
			_boxes_add(mat, xf * Transform3D(Basis().scaled(Vector3(w - 0.05, h, 4.0)), Vector3(c, h * 0.5, d + 2.0)))
			_boxes_add(_mat_stone_dark, xf * Transform3D(Basis().scaled(Vector3(w + 0.2, 0.35, 0.5)), Vector3(c, h, d - 0.1)))
			_boxes_add(_mat_stone_dark, xf * Transform3D(Basis().scaled(Vector3(w, 0.22, 0.3)), Vector3(c, 3.6, d - 0.1)))
			var cols: int = int(w / 2.1)
			for i: int in range(cols):
				var wx: float = x + (float(i) + 0.5) * w / float(cols)
				_boxes_add(glass, xf * Transform3D(Basis().scaled(Vector3(1.35, 2.7, 0.06)), Vector3(wx, 1.4, d - 0.02)))
				var wy: float = 5.0
				while wy < h - 1.2:
					var on: bool = _rng.randf() < 0.055
					_boxes_add(lit if on else glass, xf * Transform3D(Basis().scaled(Vector3(0.95, 1.55, 0.06)), Vector3(wx, wy, d - 0.02)))
					_boxes_add(_mat_stone_dark, xf * Transform3D(Basis().scaled(Vector3(1.25, 0.10, 0.24)), Vector3(wx, wy - 0.85, d - 0.1)))
					wy += 3.0
			x += w


func _build_trees() -> void:
	for p: Vector3 in [Vector3(-11.4, 0, 12.6), Vector3(11.6, 0, 1.4), Vector3(-11.6, 0, -4.4), Vector3(11.3, 0, 13.4), Vector3(-3.4, 0, -12.0), Vector3(6.4, 0, 19.0)]:
		_branch(p, Vector3.UP.rotated(Vector3.FORWARD, _rng.randf_range(-0.06, 0.06)), _rng.randf_range(2.3, 2.9), 0.17, 5 if not _is_low_perf else 4)


func _branch(from: Vector3, dir: Vector3, length: float, radius: float, depth: int) -> void:
	var to: Vector3 = from + dir * length
	var side: Vector3 = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.UP).normalized()
	_rods.append(Transform3D(Basis(side * radius, dir * length, side.cross(dir) * radius), (from + to) * 0.5))
	if depth <= 0:
		return
	for i: int in range(3 if depth > 2 else 2):
		var nd: Vector3 = dir.rotated(side, _rng.randf_range(0.35, 0.75)).rotated(dir, TAU * float(i) / 3.0 + _rng.randf() * 1.2)
		nd = (nd + Vector3.UP * 0.12).normalized()
		_branch(to, nd, length * _rng.randf_range(0.58, 0.76), radius * 0.60, depth - 1)


func _build_lamps() -> void:
	# Solo unas pocas farolas funcionan: islas de luz cálida en una plaza a oscuras
	var lamps: Array = [
		[Vector3(-6.6, 0, 9.5), true, true], [Vector3(6.4, 0, 3.0), true, false],
		[Vector3(-6.4, 0, -3.0), false, false], [Vector3(6.2, 0, 14.0), false, false], [Vector3(2.6, 0, -8.0), true, false],
	]
	for i: int in range(lamps.size()):
		var pos: Vector3 = lamps[i][0]
		var works: bool = lamps[i][1]
		_prism(pos + Vector3(0.0, 0.25, 0.0), 0.12, 0.20, 0.5, 8, _mat_iron)
		_prism(pos + Vector3(0.0, 2.0, 0.0), 0.045, 0.065, 3.6, 8, _mat_iron)
		_prism(pos + Vector3(0.0, 4.36, 0.0), 0.05, 0.26, 0.22, 6, _mat_iron)
		_collider("Farola", pos + Vector3(0.0, 1.5, 0.0), Vector3(0.28, 3.0, 0.28), 1, [&"env_wall", &"env_no_climb"])
		var globe: StandardMaterial3D = _flat(Color(0.10, 0.09, 0.08), 0.35, 0.0)
		_prism(pos + Vector3(0.0, 4.04, 0.0), 0.20, 0.13, 0.42, 6, globe)
		if not works and i != 2:
			continue
		globe.emission_enabled = true
		globe.emission = Color(1.0, 0.72, 0.40)
		globe.emission_energy_multiplier = 3.4
		var omni: OmniLight3D = OmniLight3D.new()
		omni.position = pos + Vector3(0.0, 3.7, 0.0)
		omni.light_color = Color(1.0, 0.70, 0.40)
		omni.light_energy = 2.6
		omni.omni_range = 8.5
		omni.omni_attenuation = 1.3
		omni.light_volumetric_fog_energy = 0.25
		add_child(omni)
		if i == 2:
			_flicker_light = omni
			_flicker_mat = globe
			continue
		var sp: SpotLight3D = SpotLight3D.new()
		sp.position = pos + Vector3(0.0, 4.0, 0.0)
		sp.light_color = Color(1.0, 0.74, 0.46)
		sp.light_energy = 11.0
		sp.spot_range = 13.0
		sp.spot_angle = 62.0
		sp.spot_attenuation = 1.0
		sp.shadow_enabled = not _is_low_perf or lamps[i][2]
		sp.light_volumetric_fog_energy = 0.05
		add_child(sp)
		var aim: Vector3 = Vector3(pos.x * 0.45, 0.0, lerpf(pos.z, 3.0, 0.35))
		sp.look_at(aim, Vector3.UP)
		FogBeam.add(self, sp.position, pos + Vector3(-signf(pos.x) * 0.6, 0.0, 0.0), 34.0, sp.light_color, 9.0)

	# Luna: contraluz azul muy tenue que separa a las figuras del fondo
	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.light_color = Color(0.52, 0.64, 0.95)
	moon.light_energy = 0.55
	moon.light_volumetric_fog_energy = 0.2
	moon.shadow_enabled = false
	add_child(moon)
	moon.look_at_from_position(Vector3(5.0, 12.0, -16.0), Vector3(0.0, 0.0, 4.0), Vector3.UP)


## --- Piezas -------------------------------------------------------------------------------------

func _obstacle(node_name: String, pos: Vector3, size: Vector3, yaw: float) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"env_low_obstacle")
	body.set_meta(&"env_vault_height", size.y)
	body.set_meta(&"env_structure_bonus", 24.0)
	body.position = pos
	body.rotation.y = yaw
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	bm.material = _mat_wood
	mi.mesh = bm
	body.add_child(mi)
	add_child(body, true)


func _collider(node_name: String, pos: Vector3, size: Vector3, layer: int, groups: Array) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.collision_layer = layer
	body.collision_mask = 0
	for g: StringName in groups:
		body.add_to_group(g)
	body.set_meta(&"env_damage_bonus", 9.0)
	body.set_meta(&"env_structure_bonus", 28.0)
	body.position = pos
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	add_child(body, true)
	return body


func _prism(pos: Vector3, top_r: float, bottom_r: float, height: float, sides: int, mat: Material) -> void:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Caras planas: la piedra se proyecta según la normal y en una normal suavizada saldría rayada
	st.set_smooth_group(-1)
	for i: int in range(sides):
		var a0: float = TAU * (float(i) + 0.5) / float(sides)
		var a1: float = TAU * (float(i) + 1.5) / float(sides)
		var d0: Vector3 = Vector3(sin(a0), 0.0, cos(a0))
		var d1: Vector3 = Vector3(sin(a1), 0.0, cos(a1))
		var lo: Vector3 = Vector3(0.0, -height * 0.5, 0.0)
		var hi: Vector3 = Vector3(0.0, height * 0.5, 0.0)
		for v: Vector3 in [
			lo + d0 * bottom_r, hi + d0 * top_r, hi + d1 * top_r,
			lo + d0 * bottom_r, hi + d1 * top_r, lo + d1 * bottom_r,
			hi, hi + d1 * top_r, hi + d0 * top_r,
		]:
			st.add_vertex(v)
	st.generate_normals()
	st.set_material(mat)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.position = pos
	add_child(mi)


func _box(pos: Vector3, size: Vector3, mat: Material) -> void:
	_boxes_add(mat, Transform3D(Basis().scaled(size), pos))


func _boxes_add(mat: Material, xf: Transform3D) -> void:
	if not _boxes.has(mat):
		_boxes[mat] = []
	(_boxes[mat] as Array).append(xf)


func _flush() -> void:
	for mat_v: Variant in _boxes.keys():
		var bm: BoxMesh = BoxMesh.new()
		bm.material = mat_v as Material
		_multi(bm, _boxes[mat_v] as Array)
	_boxes.clear()
	var rod: CylinderMesh = CylinderMesh.new()
	rod.top_radius = 0.62
	rod.bottom_radius = 1.0
	rod.height = 1.0
	rod.radial_segments = 5
	rod.rings = 0
	rod.material = _mat_bark
	_multi(rod, _rods)
	_rods.clear()


func _multi(mesh: Mesh, list: Array) -> void:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i: int in range(list.size()):
		mm.set_instance_transform(i, list[i] as Transform3D)
	var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)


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
