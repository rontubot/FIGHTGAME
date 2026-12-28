class_name HarborBackdrop
extends Node3D
## Todo lo que se ve más allá del muelle: ciudad rodeando la bahía, puente, muelles vecinos con grúas, faro, boyas
## y barcos que navegan en un circuito cerrado. Solo decorado: no tiene colisiones ni luces reales.
## Cada sector es una malla única (HarborMesh) y todas las luces lejanas van en MultiMesh, así que cuesta pocos dibujos.

const BACKDROP_LAYER: int = 1 << 17
const WATER_Y: float = -1.75
## La misma orilla que `shaders/lib/harbor_shore.gdshaderinc`, para que los reflejos caigan bajo los edificios
const SHORE_CENTER: Vector2 = Vector2(0.0, -45.0)
const SHORE_RADIUS: Vector2 = Vector2(200.0, 260.0)
const SHIP_SPEED: float = 4.6
const HORN_EVERY: Vector2 = Vector2(24.0, 46.0)

const WARM: Color = Color(1.0, 0.66, 0.30)
const COLD: Color = Color(0.70, 0.88, 1.0)
const RED: Color = Color(1.0, 0.10, 0.06)
const GREEN: Color = Color(0.10, 1.0, 0.40)
const CONTAINERS: Array[Color] = [Color(0.55, 0.16, 0.13), Color(0.14, 0.30, 0.50), Color(0.15, 0.36, 0.24), Color(0.48, 0.27, 0.13), Color(0.46, 0.46, 0.44), Color(0.60, 0.42, 0.12)]

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _mat: ShaderMaterial = null
var _light_mat: ShaderMaterial = null
## Luces fijas pendientes de volcar: [posición, color, tamaño, destellos/s, fase]
var _lights: Array[Array] = []
var _lane: Curve3D = null
var _ships: Array[Node3D] = []
var _ship_at: PackedFloat32Array = PackedFloat32Array()
var _floating: Array[Node3D] = []
var _beam: Node3D = null
## Volúmenes de la ciudad: [transformación, tamaño, color, semilla, sector]. Se conocen todos antes de construir ninguno,
## porque cada fachada necesita saber qué vecinos le dan sombra
var _towers: Array[Array] = []
## Vecinos de la torre que se está construyendo
var _near: Array[Array] = []
var _heli: Node3D = null
var _horn: AudioStreamPlayer3D = null
var _horn_left: float = 9.0
var _time: float = 0.0


func _ready() -> void:
	_rng.seed = 40417
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/harbor_backdrop.gdshader") as Shader
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		var flat_shader: Shader = Shader.new()
		flat_shader.code = _mat.shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define FLAT_LIGHT")
		_mat.shader = flat_shader
		_skip_real_lights.call_deferred()
	for slot: Array in [["metal", "dumpster"], ["stone", "dock_concrete"], ["brick", "brick"], ["plaster", "tenement_plaster"]]:
		_mat.set_shader_parameter(slot[0] + "_albedo", load("res://assets/textures/pbr/%s_albedo.jpg" % slot[1]))
		_mat.set_shader_parameter(slot[0] + "_normal", load("res://assets/textures/pbr/%s_normal.png" % slot[1]))
	_mat.set_shader_parameter(&"stone_orm", load("res://assets/textures/pbr/dock_concrete_orm.png"))
	_mat.set_shader_parameter(&"caustic_strength", 2.6)
	_mat.set_shader_parameter(&"caustic_level", WATER_Y)
	_mat.set_shader_parameter(&"caustic_reach", 3.2)
	_light_mat = ShaderMaterial.new()
	_light_mat.shader = load("res://shaders/harbor_light.gdshader") as Shader
	_build_water()
	_build_city()
	_build_bridge()
	_build_port_land()
	_build_west_pier()
	_build_east_pier()
	_build_lighthouse()
	_build_buoys()
	_build_mist()
	commit_lights(self, _lights, "HarborLights")
	_lights = []
	_build_lane()
	_build_ships()
	_build_moored_boats()
	_build_helicopter()
	_horn = AudioStreamPlayer3D.new()
	_horn.name = "ShipHorn"
	_horn.unit_size = 60.0
	_horn.max_distance = 420.0
	_horn.attenuation_filter_cutoff_hz = 2400.0
	_horn.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	add_child(_horn)


func _process(delta: float) -> void:
	_time += delta
	var total: float = _lane.get_baked_length()
	for i: int in _ships.size():
		_ship_at[i] = fmod(_ship_at[i] + SHIP_SPEED * delta, total)
		_place_ship(i)
	for i: int in _floating.size():
		var f: Node3D = _floating[i]
		var ph: float = _time * 0.9 + float(i) * 1.7
		f.position.y = WATER_Y + sin(ph) * 0.07
		f.rotation.x = sin(ph * 0.83) * 0.022
		f.rotation.z = sin(ph * 0.71 + 1.0) * 0.040
	if _beam != null:
		_beam.rotation.y = _time * 0.55
	if _heli != null:
		var a: float = _time * 0.045
		_heli.position = Vector3(cos(a) * 150.0, 62.0 + sin(a * 3.0) * 8.0, -70.0 + sin(a) * 170.0)
	_horn_left -= delta
	if _horn_left <= 0.0:
		_horn_left = _rng.randf_range(HORN_EVERY.x, HORN_EVERY.y)
		_blow_horn()


# --- Agua, ciudad y puente -----------------------------------------------------------------------

func _build_water() -> void:
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(1500.0, 1500.0)
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load("res://shaders/harbor_far_water.gdshader") as Shader
	plane.material = m
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = "BayWater"
	node.mesh = plane
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = Vector3(0.0, WATER_Y - 0.08, -45.0)
	add_child(node)


func _angle_from(a: float, center: float) -> float:
	return absf(wrapf(a - center, -PI, PI))


## Altura relativa de la ciudad en cada ángulo (0 = este, PI/2 = sur). Igual que `shore_profile` del shader.
func _profile(a: float) -> float:
	var mouth: float = smoothstep(0.30, 0.62, _angle_from(a, -PI * 0.5))
	var east: float = exp(-pow(_angle_from(a, -0.28) / 0.42, 2.0))
	var west: float = exp(-pow(_angle_from(a, 3.55) / 0.50, 2.0))
	return mouth * (0.30 + 0.70 * maxf(east, west * 0.85))


func _shore_point(a: float, scale_r: float) -> Vector3:
	return Vector3(SHORE_CENTER.x + cos(a) * SHORE_RADIUS.x * scale_r, WATER_Y, SHORE_CENTER.y + sin(a) * SHORE_RADIUS.y * scale_r)


func _build_city() -> void:
	# Cuatro sectores para que la cámara descarte los que no mira
	var sectors: Array[HarborMesh] = [HarborMesh.new(), HarborMesh.new(), HarborMesh.new(), HarborMesh.new()]
	var layers: Array[Array] = [ # [cuántos, radio, alto mín, alto máx, ancho]
		[120, 1.03, 6.0, 15.0, 13.0], [130, 1.14, 14.0, 62.0, 15.0], [96, 1.30, 26.0, 135.0, 20.0]]
	for li: int in layers.size():
		var l: Array = layers[li]
		var count: int = int(l[0])
		for i: int in count:
			var a: float = TAU * (float(i) + _rng.randf_range(-0.25, 0.25)) / float(count)
			var p: float = _profile(a)
			if p < 0.05:
				continue
			var tall: float = pow(_rng.randf(), 1.7)
			var h: float = lerpf(float(l[2]), float(l[3]) * p, tall) if li > 0 else _rng.randf_range(float(l[2]), float(l[3]))
			h = maxf(h, 5.0)
			var w: float = float(l[4]) * _rng.randf_range(0.65, 1.25)
			var pos: Vector3 = _shore_point(a, float(l[1]) + _rng.randf_range(-0.03, 0.03))
			var yaw: float = -a + PI * 0.5 + _rng.randf_range(-0.12, 0.12)
			var tone: float = _rng.randf_range(0.20, 0.36)
			var col: Color = Color(tone * 0.92, tone, tone * 1.18)
			var sd: float = _rng.randf_range(1.0, 90.0)
			var hm: HarborMesh = sectors[int(floorf(wrapf(a, 0.0, TAU) / (PI * 0.5))) % 4]
			var top: float = pos.y + 2.0 + h
			var sector: int = sectors.find(hm)
			var turn: Basis = Basis(Vector3.UP, yaw)
			_towers.append([Transform3D(turn, pos + Vector3(0.0, 2.0 + h * 0.5, 0.0)), Vector3(w, h, w * 0.8), col, sd, sector])
			if li > 0 and h > 24.0 and _rng.randf() < 0.70:
				# Basamento más ancho y un ala lateral: los volúmenes se dan sombra entre sí
				var ph: float = h * _rng.randf_range(0.14, 0.30)
				_towers.append([Transform3D(turn, pos + Vector3(0.0, 2.0 + ph * 0.5, 0.0)), Vector3(w * 1.28, ph, w * 1.12), col, sd + 5.0, sector])
				var wh: float = h * _rng.randf_range(0.45, 0.80)
				var off: float = w * 0.5 * (1.0 if _rng.randf() < 0.5 else -1.0)
				_towers.append([Transform3D(turn, pos + turn * Vector3(off, 2.0 + wh * 0.5, 0.0)), Vector3(w * 0.42, wh, w * 0.98), col, sd, sector])
			elif li > 0 and _rng.randf() < 0.5:
				# Machones en las esquinas
				for cx: float in [-0.5, 0.5]:
					for cz: float in [-0.4, 0.4]:
						_towers.append([Transform3D(turn, pos + turn * Vector3(cx * w, 2.4 + h * 0.5, cz * w)), Vector3(1.7, h + 0.8, 1.7), col, sd, sector])
			_roof_clutter(hm, Vector3(pos.x, top, pos.z), w, yaw, li)
			if li > 0 and h > 34.0:
				# Remate escalonado y antena con baliza
				var ch: float = h * _rng.randf_range(0.08, 0.20)
				_towers.append([Transform3D(turn, Vector3(pos.x, top + ch * 0.5, pos.z)), Vector3(w * 0.62, ch, w * 0.5), col, sd + 3.0, sector])
				var ant: float = h * _rng.randf_range(0.10, 0.26)
				hm.box_at(Vector3(pos.x, top + ch + ant * 0.5, pos.z), Vector3(0.7, ant, 0.7), Color(0.2, 0.2, 0.22), HarborMesh.Kind.PLAIN, 0.0, yaw)
				_light(Vector3(pos.x, top + ch + ant, pos.z), RED, 2.6, 0.45, _rng.randf())
				if _rng.randf() < 0.55:
					# Franja de neón en la azotea
					var neon: Color = [Color(0.10, 0.75, 0.95), Color(0.95, 0.12, 0.35), Color(1.0, 0.55, 0.14)][_rng.randi() % 3]
					hm.box_at(Vector3(pos.x, top - 1.2, pos.z), Vector3(w * 1.02, 0.9, w * 0.82), neon, HarborMesh.Kind.GLOW, 0.0, yaw)
			elif li == 0 and i % 2 == 0:
				_light(_shore_point(a, 0.985) + Vector3(0.0, 7.0, 0.0), WARM if _rng.randf() < 0.7 else COLD, 2.2)
	var middle: Vector3 = Vector3(SHORE_CENTER.x, 0.0, SHORE_CENTER.y)
	# Datos de cada volumen preparados una vez: [inversa, medio tamaño, altura del techo]
	var spots: PackedVector2Array = PackedVector2Array()
	var blocks: Array[Array] = []
	for tw: Array in _towers:
		var bxf: Transform3D = tw[0]
		var bsize: Vector3 = tw[1]
		spots.append(Vector2(bxf.origin.x, bxf.origin.z) if bsize.x > 2.0 else Vector2.INF) # los machones no cuentan
		blocks.append([bxf.affine_inverse(), bsize * 0.5, bxf.origin.y + bsize.y * 0.5])
	for ti: int in _towers.size():
		var tw: Array = _towers[ti]
		var txf: Transform3D = tw[0]
		var here: Vector2 = Vector2(txf.origin.x, txf.origin.z)
		_near.clear()
		for k: int in spots.size():
			if k != ti and here.distance_squared_to(spots[k]) < 3600.0:
				_near.append(blocks[k])
		sectors[int(tw[4])].tower(txf, tw[1], tw[2], float(tw[3]), middle, _tower_shade)
	# Malecón continuo: ningún edificio nace directamente del agua
	var steps: int = 96
	for i: int in steps:
		var a0: float = TAU * float(i) / float(steps)
		var a1: float = TAU * float(i + 1) / float(steps)
		if _profile((a0 + a1) * 0.5) < 0.02:
			continue
		var p0: Vector3 = _shore_point(a0, 0.975)
		var p1: Vector3 = _shore_point(a1, 0.975)
		var b0: Vector3 = _shore_point(a0, 1.42)
		var b1: Vector3 = _shore_point(a1, 1.42)
		var up: Vector3 = Vector3.UP * 2.4
		var hm: HarborMesh = sectors[int(floorf(a0 / (PI * 0.5))) % 4]
		hm.quad(p0 + Vector3.DOWN, p1 + Vector3.DOWN, p1 + up, p0 + up, -Vector3(cos(a0), 0.0, sin(a0)), Color(0.26, 0.27, 0.29))
		hm.quad(p0 + up, p1 + up, b1 + up, b0 + up, Vector3.UP, Color(0.16, 0.17, 0.19))
	# Colinas detrás de la bocana: el horizonte del norte tampoco queda vacío
	for i: int in 26:
		var a: float = -PI * 0.5 + lerpf(-0.75, 0.75, float(i) / 25.0)
		var base: Vector3 = _shore_point(a, 1.95)
		sectors[3 if a > -PI * 0.5 else 2].cylinder(base, _rng.randf_range(48.0, 74.0), 6.0, _rng.randf_range(16.0, 44.0), 7, Color(0.13, 0.16, 0.19), HarborMesh.Kind.ROCK)
		if i % 2 == 0:
			_light(_shore_point(a, 1.72) + Vector3(0.0, _rng.randf_range(5.0, 14.0), 0.0), WARM, 2.4)
	for i: int in 4:
		sectors[i].commit(self, "City_%d" % i, _mat)


## Alturas por debajo de las cuales los vecinos tapan la luna (x) y el cielo de enfrente (y) en esa columna de fachada.
## La dirección de la luna es la misma que calcula `harbor_backdrop.gdshader`.
func _tower_shade(p: Vector3, out: Vector3) -> Vector2:
	var to_bay: Vector3 = Vector3(SHORE_CENTER.x - p.x, 0.0, SHORE_CENTER.y - p.z).normalized()
	var moon: Vector3 = to_bay * 0.55 + Vector3(0.10, 0.55, -0.75)
	return Vector2(_shade_height(p, moon), _shade_height(p, out + Vector3.UP * 0.7))


func _shade_height(p: Vector3, dir: Vector3) -> float:
	var highest: float = -1000.0
	for n: Array in _near:
		if float(n[2]) <= highest:
			continue
		var inv: Transform3D = n[0]
		var half: Vector3 = n[1]
		var o: Vector3 = inv * p
		var d: Vector3 = inv.basis * dir
		var dx: float = d.x if absf(d.x) > 0.0001 else 0.0001
		var dz: float = d.z if absf(d.z) > 0.0001 else 0.0001
		var tx0: float = (-half.x * signf(dx) - o.x) / dx
		var tx1: float = (half.x * signf(dx) - o.x) / dx
		var tz0: float = (-half.z * signf(dz) - o.z) / dz
		var tz1: float = (half.z * signf(dz) - o.z) / dz
		var enter: float = maxf(tx0, tz0)
		if enter > 0.0 and enter < minf(tx1, tz1):
			highest = maxf(highest, float(n[2]) - enter * dir.y)
	return highest


## Cornisa, casetas, depósitos y máquinas: rompen la silueta de caja de cada azotea.
func _roof_clutter(hm: HarborMesh, top: Vector3, w: float, yaw: float, layer: int) -> void:
	var b: Basis = Basis(Vector3.UP, yaw)
	var grey: Color = Color(0.30, 0.31, 0.33)
	hm.box_at(top + Vector3(0.0, 0.25, 0.0), Vector3(w * 1.05, 0.9, w * 0.85), grey, HarborMesh.Kind.PLAIN, 0.0, yaw)
	for k: int in _rng.randi_range(1, 3):
		var off: Vector3 = b * Vector3(_rng.randf_range(-0.36, 0.36) * w, 0.0, _rng.randf_range(-0.28, 0.28) * w)
		var s: Vector3 = Vector3(_rng.randf_range(1.6, 4.0), _rng.randf_range(1.4, 3.2), _rng.randf_range(1.6, 3.4))
		hm.box_at(top + off + Vector3(0.0, 0.7 + s.y * 0.5, 0.0), s, grey, HarborMesh.Kind.PLAIN, float(k), yaw)
	if layer == 1 and _rng.randf() < 0.35:
		var at: Vector3 = top + b * Vector3(w * 0.25, 0.0, -w * 0.2)
		for x: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				hm.beam(at + Vector3(x, 0.4, z), at + Vector3(x, 3.4, z), 0.25, grey)
		hm.cylinder(at + Vector3(0.0, 3.4, 0.0), 1.7, 1.7, 3.0, 10, Color(0.36, 0.26, 0.18))
		hm.cylinder(at + Vector3(0.0, 6.4, 0.0), 1.9, 0.1, 1.3, 10, grey)


## Web: el fondo vive en su propia capa y las lámparas del muelle no lo tocan. Si no, cada luz con sombra lo repinta entero.
func _skip_real_lights() -> void:
	for g: GeometryInstance3D in find_children("*", "GeometryInstance3D", true, false):
		g.layers = BACKDROP_LAYER
	for l: Light3D in get_parent().find_children("*", "Light3D", true, false):
		l.light_cull_mask &= ~BACKDROP_LAYER


## Dos anillos de niebla baja entre los barcos y la ciudad.
func _build_mist() -> void:
	for ring: Array in [[0.93, 26.0, 0.62, 1.0], [0.70, 11.0, 0.42, -1.6]]:
		var hm: HarborMesh = HarborMesh.new()
		var steps: int = 64
		var run: float = 0.0
		for i: int in steps:
			var p0: Vector3 = _shore_point(TAU * float(i) / float(steps), float(ring[0])) + Vector3.UP * 0.2
			var p1: Vector3 = _shore_point(TAU * float(i + 1) / float(steps), float(ring[0])) + Vector3.UP * 0.2
			var up: Vector3 = Vector3.UP * float(ring[1])
			var first: int = hm._v.size()
			hm.quad(p0, p1, p1 + up, p0 + up, Vector3(-p0.x, 0.0, SHORE_CENTER.y - p0.z), Color.WHITE)
			for k: int in range(first, hm._v.size()):
				hm._uv[k] = Vector2(run + hm._uv[k].x, hm._uv[k].y / float(ring[1]))
			run += p0.distance_to(p1)
		var m: ShaderMaterial = ShaderMaterial.new()
		m.shader = load("res://shaders/harbor_mist.gdshader") as Shader
		m.set_shader_parameter(&"density", float(ring[2]))
		m.set_shader_parameter(&"drift", float(ring[3]))
		hm.commit(self, "Mist", m)


func _build_bridge() -> void:
	var hm: HarborMesh = HarborMesh.new()
	var z: float = -292.0
	var deck: float = 24.0
	var steel: Color = Color(0.34, 0.38, 0.44)
	hm.box_at(Vector3(0.0, deck, z), Vector3(430.0, 2.2, 10.0), steel)
	for tx: float in [-78.0, 78.0]:
		for oz: float in [-4.6, 4.6]:
			hm.box_at(Vector3(tx, 33.0, z + oz), Vector3(3.4, 72.0, 2.6), steel)
		for y: float in [38.0, 53.0, 67.0]:
			hm.box_at(Vector3(tx, y, z), Vector3(2.6, 2.4, 9.0), steel)
		hm.box_at(Vector3(tx, 0.0, z), Vector3(12.0, 5.0, 20.0), Color(0.30, 0.31, 0.33), HarborMesh.Kind.ROCK)
		_light(Vector3(tx, 70.0, z), RED, 3.2, 0.5, 0.0)
		_light(Vector3(tx, 46.0, z + 6.0), COLD, 4.4)
	for tx: float in [-170.0, 170.0]:
		hm.box_at(Vector3(tx, 10.0, z), Vector3(5.0, 28.0, 8.0), steel)
	# Cable principal en parábola entre torres y tirantes, con su hilera de luces
	var prev: Vector3 = Vector3.ZERO
	for i: int in 61:
		var x: float = lerpf(-205.0, 205.0, float(i) / 60.0)
		var y: float = deck + 4.0 + 40.0 * pow(absf(x) / 78.0, 2.0)
		if absf(x) > 78.0:
			y = lerpf(deck + 44.0, deck + 2.0, (absf(x) - 78.0) / 127.0)
		var p: Vector3 = Vector3(x, y, z)
		if i > 0:
			hm.beam(prev, p, 0.9, steel)
		hm.beam(p, Vector3(x, deck, z), 0.28, steel)
		if i % 2 == 0:
			_light(p, Color(0.45, 0.80, 1.0), 1.7)
		if i % 3 == 0:
			_light(Vector3(x, deck + 2.4, z + 5.0), WARM, 1.9)
		prev = p
	hm.commit(self, "BayBridge", _mat)


# --- Tierra y muelles vecinos --------------------------------------------------------------------

## Terminal detrás de la explanada: suelo, patio de contenedores, naves y grúas que asoman sobre los muros.
func _build_port_land() -> void:
	var hm: HarborMesh = HarborMesh.new()
	var ground: Color = Color(0.20, 0.21, 0.23)
	hm.box_at(Vector3(-18.4, -1.3, 2.2), Vector3(21.0, 2.5, 32.4), ground)
	hm.box_at(Vector3(18.4, -1.3, 2.2), Vector3(21.0, 2.5, 32.4), ground)
	hm.box_at(Vector3(0.0, -1.3, 62.4), Vector3(150.0, 2.5, 88.0), ground)
	for side: float in [-1.0, 1.0]:
		for row: int in 3:
			_container_block(hm, Vector3(side * (11.6 + float(row) * 5.6), 0.0, 2.0), 2, 4 + row, 0.0, 2 if row == 0 else 3)
		_light_mast(hm, Vector3(side * 9.4, 0.0, 17.0), 13.0, WARM)
		_light_mast(hm, Vector3(side * 26.0, 0.0, -10.0), 15.0, COLD)
	# Naves del puerto al sur, cerrando la vista de la entrada
	for i: int in 5:
		var x: float = -46.0 + float(i) * 23.0
		var h: float = 9.0 + float((i * 7) % 4) * 1.6
		hm.box_at(Vector3(x, h * 0.5, 47.0), Vector3(21.0, h, 22.0), Color(0.30, 0.32, 0.35), HarborMesh.Kind.CORRUGATED, float(i))
		# Tejado a dos aguas, portón iluminado y ventanas altas
		for s: float in [-1.0, 1.0]:
			hm.quad(Vector3(x + s * 10.8, h, 36.0), Vector3(x + s * 10.8, h, 58.0), Vector3(x, h + 3.2, 58.0), Vector3(x, h + 3.2, 36.0), Vector3(s * 0.3, 1.0, 0.0), Color(0.22, 0.24, 0.27))
		hm.quad(Vector3(x - 10.5, h, 36.0), Vector3(x + 10.5, h, 36.0), Vector3(x, h + 3.2, 36.0), Vector3(x, h + 3.2, 36.0), Vector3.FORWARD, Color(0.28, 0.30, 0.33))
		hm.box_at(Vector3(x, h * 0.72, 35.95), Vector3(14.0, 0.9, 0.12), Color(0.72, 0.52, 0.28), HarborMesh.Kind.GLOW)
		_light(Vector3(x, h + 0.4, 35.0), WARM, 1.6)
	for x: float in [-30.0, -10.0, 12.0, 34.0]:
		_light_mast(hm, Vector3(x, 0.0, 29.0), 11.0, WARM)
	_gantry(hm, Vector3(-31.0, 0.0, 26.0), PI * 0.5, Color(0.62, 0.44, 0.12))
	_gantry(hm, Vector3(32.0, 0.0, 30.0), -PI * 0.5, Color(0.20, 0.34, 0.50))
	# Silos y depósitos
	for i: int in 4:
		hm.cylinder(Vector3(52.0 + float(i % 2) * 9.0, 0.0, 26.0 + floorf(float(i) / 2.0) * 10.0), 4.0, 4.0, 15.0, 14, Color(0.42, 0.44, 0.46))
	hm.commit(self, "PortLand", _mat)


func _build_west_pier() -> void:
	var hm: HarborMesh = HarborMesh.new()
	_quay(hm, -60.0, -36.0, 60.0, -46.0)
	for k: int in 4:
		_container_block(hm, Vector3(-52.0, 0.0, 34.0 - float(k) * 21.0), 3, 2, 0.0, 4)
	_gantry(hm, Vector3(-41.0, 0.0, 8.0), PI * 0.5, Color(0.66, 0.46, 0.12))
	_gantry(hm, Vector3(-41.0, 0.0, -31.0), PI * 0.5, Color(0.66, 0.46, 0.12))
	for z: float in [20.0, -10.0, -43.0]:
		_light_mast(hm, Vector3(-37.5, 0.0, z), 12.0, WARM)
	hm.commit(self, "WestPier", _mat)
	# Carguero atracado y descargando
	var ship: Node3D = _make_ship(&"bulk", 66.0, 11.0, false)
	ship.position = Vector3(-29.0, 0.0, -2.0)
	add_child(ship)


func _build_east_pier() -> void:
	var hm: HarborMesh = HarborMesh.new()
	_quay(hm, 36.0, 62.0, 60.0, -14.0)
	for k: int in 3:
		_container_block(hm, Vector3(52.0, 0.0, 34.0 - float(k) * 20.0), 3, 2, 0.0, 4)
	_gantry(hm, Vector3(41.0, 0.0, 4.0), -PI * 0.5, Color(0.55, 0.16, 0.12))
	for z: float in [16.0, -11.0]:
		_light_mast(hm, Vector3(37.5, 0.0, z), 12.0, COLD)
	# Lonja de pescadores en la punta
	hm.box_at(Vector3(46.0, 2.6, -8.0), Vector3(12.0, 5.2, 8.0), Color(0.36, 0.30, 0.26), HarborMesh.Kind.CORRUGATED, 5.0)
	hm.box_at(Vector3(46.0, 3.2, -12.06), Vector3(9.0, 1.1, 0.1), Color(0.85, 0.55, 0.25), HarborMesh.Kind.GLOW)
	hm.box_at(Vector3(46.0, 5.9, -12.0), Vector3(7.0, 0.8, 0.2), Color(0.95, 0.12, 0.30), HarborMesh.Kind.GLOW)
	hm.commit(self, "EastPier", _mat)


func _quay(hm: HarborMesh, x0: float, x1: float, z0: float, z1: float) -> void:
	var c: Vector3 = Vector3((x0 + x1) * 0.5, -0.45, (z0 + z1) * 0.5)
	hm.box_at(c, Vector3(x1 - x0, 0.9, z0 - z1), Color(0.33, 0.34, 0.36))
	hm.box_at(c + Vector3(0.0, -0.9, 0.0), Vector3(x1 - x0 - 2.0, 1.2, z0 - z1 - 2.0), Color(0.10, 0.11, 0.12))
	var z: float = z1 + 1.0
	while z < z0:
		for x: float in [x0 + 0.4, x1 - 0.4]:
			hm.box_at(Vector3(x, -1.3, z), Vector3(0.7, 2.6, 0.7), Color(0.20, 0.17, 0.14))
			hm.box_at(Vector3(x, 0.25, z), Vector3(0.4, 0.5, 0.4), Color(0.55, 0.45, 0.12))
		z += 5.0


func _container_block(hm: HarborMesh, center: Vector3, cols: int, rows: int, yaw: float, max_levels: int) -> void:
	for ix: int in cols:
		for iz: int in rows:
			var levels: int = _rng.randi_range(maxi(1, max_levels - 2), max_levels)
			for iy: int in levels:
				var off: Vector3 = Vector3((float(ix) - float(cols - 1) * 0.5) * 2.62, 1.3 + float(iy) * 2.62, (float(iz) - float(rows - 1) * 0.5) * 6.6)
				hm.box_at(center + Basis(Vector3.UP, yaw) * off, Vector3(2.44, 2.58, 6.1), CONTAINERS[_rng.randi() % CONTAINERS.size()], HarborMesh.Kind.CORRUGATED, _rng.randf_range(0.0, 50.0), yaw)


func _light_mast(hm: HarborMesh, pos: Vector3, h: float, col: Color) -> void:
	hm.cylinder(pos, 0.22, 0.12, h, 6, Color(0.22, 0.23, 0.25))
	hm.box_at(pos + Vector3(0.0, h, 0.0), Vector3(1.9, 0.22, 0.6), Color(0.25, 0.26, 0.28))
	for s: float in [-0.7, 0.7]:
		_light(pos + Vector3(s, h - 0.15, 0.0), col, 1.5)


## Grúa pórtico de muelle. Sin girar, la pluma apunta a -Z.
func _gantry(hm: HarborMesh, pos: Vector3, yaw: float, col: Color) -> void:
	var b: Basis = Basis(Vector3.UP, yaw)
	var at: Callable = func(p: Vector3) -> Vector3: return pos + b * p
	for x: float in [-7.0, 7.0]:
		for z: float in [-5.0, 5.0]:
			hm.beam(at.call(Vector3(x, 0.0, z)), at.call(Vector3(x, 27.0, z)), 1.0, col)
			hm.box(Transform3D(b, at.call(Vector3(x, 0.6, z))), Vector3(3.0, 1.2, 1.4), Color(0.16, 0.16, 0.17))
		hm.beam(at.call(Vector3(x, 10.0, -5.0)), at.call(Vector3(x, 10.0, 5.0)), 0.8, col)
		hm.beam(at.call(Vector3(x, 10.0, -5.0)), at.call(Vector3(x, 27.0, 5.0)), 0.45, col)
	for z: float in [-5.0, 5.0]:
		hm.beam(at.call(Vector3(-7.0, 27.0, z)), at.call(Vector3(7.0, 27.0, z)), 1.0, col)
		hm.beam(at.call(Vector3(-7.0, 13.0, z)), at.call(Vector3(7.0, 13.0, z)), 0.7, col)
	for x: float in [-1.8, 1.8]:
		hm.beam(at.call(Vector3(x, 28.2, 15.0)), at.call(Vector3(x, 28.2, -31.0)), 0.8, col)
		hm.beam(at.call(Vector3(x, 28.0, -5.0)), at.call(Vector3(0.0, 41.0, -2.0)), 0.7, col)
		hm.beam(at.call(Vector3(0.0, 41.0, -2.0)), at.call(Vector3(x, 28.6, -28.0)), 0.3, col)
		hm.beam(at.call(Vector3(0.0, 41.0, -2.0)), at.call(Vector3(x, 28.6, -15.0)), 0.3, col)
		hm.beam(at.call(Vector3(0.0, 41.0, -2.0)), at.call(Vector3(x, 28.6, 14.0)), 0.3, col)
	hm.box(Transform3D(b, at.call(Vector3(0.0, 30.2, 10.0))), Vector3(6.0, 3.6, 7.0), col, HarborMesh.Kind.CORRUGATED)
	hm.box(Transform3D(b, at.call(Vector3(0.0, 26.0, -13.0))), Vector3(2.4, 2.4, 2.6), Color(0.45, 0.46, 0.48), HarborMesh.Kind.CABIN, 3.0)
	# Contenedor colgando de los cables
	for x: float in [-1.0, 1.0]:
		hm.beam(at.call(Vector3(x, 27.6, -17.0)), at.call(Vector3(x, 14.6, -17.0)), 0.12, Color(0.1, 0.1, 0.1))
	hm.box(Transform3D(b, at.call(Vector3(0.0, 13.2, -17.0))), Vector3(6.1, 2.6, 2.44), CONTAINERS[_rng.randi() % 4], HarborMesh.Kind.CORRUGATED, 4.0)
	_light(at.call(Vector3(0.0, 41.4, -2.0)), RED, 2.2, 0.55, _rng.randf())
	_light(at.call(Vector3(0.0, 28.6, -31.0)), RED, 1.8, 0.55, _rng.randf())
	for z: float in [-24.0, -9.0, 6.0]:
		_light(at.call(Vector3(0.0, 27.4, z)), COLD if z < 0.0 else WARM, 2.0)


func _build_lighthouse() -> void:
	var hm: HarborMesh = HarborMesh.new()
	var rock: Color = Color(0.24, 0.25, 0.26)
	# Escollera de bloques sueltos
	for i: int in 44:
		var k: float = float(i) / 43.0
		var p: Vector3 = Vector3(lerpf(-40.0, 30.0, k), WATER_Y + 0.3, -156.0 + sin(k * PI) * 7.0)
		var s: float = _rng.randf_range(2.4, 4.0)
		var bas: Basis = Basis.from_euler(Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf() * TAU, _rng.randf_range(-0.5, 0.5)))
		hm.box(Transform3D(bas, p + Vector3(0.0, 0.0, _rng.randf_range(-1.2, 1.2))), Vector3(s, s * 0.8, s), rock, HarborMesh.Kind.ROCK)
	hm.cylinder(Vector3(34.0, WATER_Y - 0.5, -156.0), 9.0, 6.5, 3.4, 9, rock, HarborMesh.Kind.ROCK)
	var base: Vector3 = Vector3(34.0, 1.1, -156.0)
	for i: int in 5:
		hm.cylinder(base + Vector3(0.0, float(i) * 3.6, 0.0), 2.3 - float(i) * 0.2, 2.1 - float(i) * 0.2, 3.6, 12, Color(0.62, 0.60, 0.56) if i % 2 == 0 else Color(0.52, 0.12, 0.10))
	hm.cylinder(base + Vector3(0.0, 18.0, 0.0), 2.1, 2.1, 0.4, 12, Color(0.18, 0.18, 0.2))
	hm.cylinder(base + Vector3(0.0, 18.4, 0.0), 1.0, 1.0, 1.9, 8, Color(1.0, 0.82, 0.48), HarborMesh.Kind.GLOW)
	hm.cylinder(base + Vector3(0.0, 20.3, 0.0), 1.5, 0.1, 1.5, 10, Color(0.42, 0.10, 0.09))
	hm.commit(self, "Lighthouse", _mat)
	_light(base + Vector3(0.0, 19.4, 0.0), Color(1.0, 0.88, 0.62), 7.0)
	_light(Vector3(-41.0, 4.0, -156.0), GREEN, 1.8, 0.33, 0.2)
	_beam = Node3D.new()
	_beam.name = "LighthouseBeam"
	_beam.position = base + Vector3(0.0, 19.4, 0.0)
	add_child(_beam)
	var beam_mat: ShaderMaterial = ShaderMaterial.new()
	beam_mat.shader = load("res://shaders/harbor_beam.gdshader") as Shader
	var bm: HarborMesh = HarborMesh.new()
	for way: float in [-1.0, 1.0]:
		for w: Vector3 in [Vector3.UP, Vector3.FORWARD]:
			bm.quad(w * -0.7, Vector3(way * 120.0, 0.0, 0.0) + w * -8.0, Vector3(way * 120.0, 0.0, 0.0) + w * 8.0, w * 0.7, Vector3.UP.cross(w) if w != Vector3.UP else Vector3.BACK, Color.WHITE)
	# UV propias: a lo largo del haz y a lo ancho
	for i: int in bm._v.size():
		bm._uv[i] = Vector2(absf(bm._v[i].x) / 120.0, 1.0 if bm._v[i].y + bm._v[i].z < 0.0 else 0.0)
	bm.commit(_beam, "Beam", beam_mat)


func _build_buoys() -> void:
	var hm: HarborMesh = HarborMesh.new()
	var spots: Array[Vector2] = [Vector2(58, -36), Vector2(-54, -66), Vector2(56, -92), Vector2(-56, -118), Vector2(24, -40), Vector2(-22, -74), Vector2(22, -84), Vector2(-20, -122)]
	for i: int in spots.size():
		var p: Vector3 = Vector3(spots[i].x, WATER_Y, spots[i].y)
		var col: Color = Color(0.55, 0.10, 0.08) if i % 2 == 0 else Color(0.08, 0.40, 0.20)
		hm.cylinder(p + Vector3(0.0, -0.3, 0.0), 0.95, 0.95, 0.9, 10, col)
		hm.cylinder(p + Vector3(0.0, 0.6, 0.0), 0.65, 0.18, 2.0, 6, col)
		_light(p + Vector3(0.0, 2.9, 0.0), RED if i % 2 == 0 else GREEN, 1.1, 0.4, _rng.randf())
	hm.commit(self, "Buoys", _mat)


# --- Barcos --------------------------------------------------------------------------------------

## Circuito cerrado: suben por un carril, rodean el espigón y bajan por el otro. Nadie aparece ni desaparece.
func _build_lane() -> void:
	var pts: Array[Vector2] = [Vector2(-82, 40), Vector2(-82, -60), Vector2(-76, -150), Vector2(-40, -205), Vector2(20, -215), Vector2(66, -190),
		Vector2(78, -130), Vector2(74, -60), Vector2(76, 30), Vector2(94, 66), Vector2(116, 36), Vector2(120, -60), Vector2(116, -160),
		Vector2(70, -236), Vector2(0, -258), Vector2(-74, -234), Vector2(-118, -160), Vector2(-122, -60), Vector2(-118, 36), Vector2(-100, 64)]
	_lane = Curve3D.new()
	_lane.bake_interval = 2.0
	for i: int in pts.size() + 1:
		var p: Vector2 = pts[i % pts.size()]
		var t: Vector2 = (pts[(i + 1) % pts.size()] - pts[(i - 1 + pts.size()) % pts.size()]) / 6.0
		_lane.add_point(Vector3(p.x, 0.0, p.y), Vector3(-t.x, 0.0, -t.y), Vector3(t.x, 0.0, t.y))


func _build_ships() -> void:
	var fleet: Array[Array] = [[&"container", 78.0, 12.5], [&"tug", 19.0, 6.0], [&"ferry", 58.0, 12.0], [&"trawler", 23.0, 6.0], [&"tanker", 74.0, 12.5], [&"patrol", 21.0, 5.0], [&"container", 66.0, 11.0], [&"trawler", 21.0, 5.6]]
	var total: float = _lane.get_baked_length()
	for i: int in fleet.size():
		var ship: Node3D = _make_ship(fleet[i][0] as StringName, float(fleet[i][1]), float(fleet[i][2]), true)
		add_child(ship)
		_ships.append(ship)
		# Desfase para que al empezar ya haya uno cruzando frente al muelle por cada lado
		_ship_at.append(fmod(total * float(i) / float(fleet.size()) + 78.0, total))
		_place_ship(i)


func _place_ship(i: int) -> void:
	var here: Vector3 = _lane.sample_baked(_ship_at[i])
	var total: float = _lane.get_baked_length()
	var ahead: Vector3 = _lane.sample_baked(fmod(_ship_at[i] + 9.0, total))
	var behind: Vector3 = _lane.sample_baked(fmod(_ship_at[i] - 9.0 + total, total))
	var dir: Vector3 = (ahead - behind).normalized()
	var ship: Node3D = _ships[i]
	var ph: float = _time * 0.55 + float(i) * 2.1
	ship.basis = Basis.looking_at(dir, Vector3.UP) * Basis.from_euler(Vector3(sin(ph) * 0.006, 0.0, sin(ph * 0.8) * 0.012))
	ship.position = here


## Barco con la proa hacia -Z y la línea de flotación en WATER_Y.
func _make_ship(type: StringName, length: float, width: float, sailing: bool) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = "Ship_%s_%d" % [type, get_child_count()]
	var hm: HarborMesh = HarborMesh.new()
	var lights: Array[Array] = []
	var half: float = length * 0.5
	var y: float = WATER_Y
	match type:
		&"container":
			hm.hull(length, width, y - 0.6, 7.2, Color(0.13, 0.17, 0.24), Color(0.40, 0.11, 0.09), 2.2)
			y += 5.9
			var bays: int = int((length * 0.62) / 7.0)
			for b: int in bays:
				var z: float = half * 0.52 - float(b) * 7.0
				for ix: int in int(width / 2.7):
					var lv: int = _rng.randi_range(2, 4)
					for iy: int in lv:
						hm.box_at(Vector3((float(ix) - (floorf(width / 2.7) - 1.0) * 0.5) * 2.55, y + 1.3 + float(iy) * 2.6, z), Vector3(2.44, 2.55, 6.1), CONTAINERS[_rng.randi() % CONTAINERS.size()], HarborMesh.Kind.CORRUGATED, _rng.randf() * 40.0)
			_bridge_tower(hm, lights, Vector3(0.0, y, half * 0.78), Vector3(width * 0.86, 15.0, length * 0.11), Color(0.62, 0.63, 0.62))
			hm.box_at(Vector3(0.0, y + 9.0, half * 0.92), Vector3(3.0, 18.0, 3.4), Color(0.45, 0.13, 0.10))
		&"tanker", &"bulk":
			hm.hull(length, width, y - 0.6, 6.4, Color(0.20, 0.13, 0.11) if type == &"tanker" else Color(0.14, 0.24, 0.20), Color(0.36, 0.10, 0.08), 2.0)
			y += 5.2
			for k: int in 5:
				var z: float = half * 0.40 - float(k) * length * 0.125
				if type == &"tanker":
					hm.cylinder(Vector3(0.0, y, z), width * 0.22, width * 0.22, 1.6, 10, Color(0.36, 0.38, 0.38))
				else:
					hm.box_at(Vector3(0.0, y + 0.8, z), Vector3(width * 0.66, 1.6, length * 0.10), Color(0.34, 0.36, 0.34))
					if k % 2 == 1:
						hm.beam(Vector3(0.0, y, z + 4.0), Vector3(0.0, y + 11.0, z + 4.0), 0.9, Color(0.62, 0.50, 0.18))
						hm.beam(Vector3(0.0, y + 9.0, z + 4.0), Vector3(1.5, y + 14.0, z - 6.0), 0.5, Color(0.62, 0.50, 0.18))
			if type == &"tanker":
				for x: float in [-1.2, 0.0, 1.2]:
					hm.beam(Vector3(x, y + 1.0, half * 0.5), Vector3(x, y + 1.0, -half * 0.6), 0.35, Color(0.50, 0.42, 0.28))
			_bridge_tower(hm, lights, Vector3(0.0, y, half * 0.76), Vector3(width * 0.84, 11.5, length * 0.13), Color(0.60, 0.61, 0.58))
			hm.box_at(Vector3(0.0, y + 7.5, half * 0.92), Vector3(2.6, 15.0, 3.0), Color(0.18, 0.22, 0.30))
			for k: int in 4:
				lights.append([Vector3(0.0, y + 5.0, half * 0.45 - float(k) * length * 0.2), WARM, 1.3, 0.0, 0.0])
		&"ferry":
			hm.hull(length, width, y - 0.6, 5.0, Color(0.58, 0.60, 0.62), Color(0.10, 0.18, 0.34), 1.9)
			y += 4.0
			for d: int in 4:
				hm.box_at(Vector3(0.0, y + 1.4 + float(d) * 2.8, 2.0 + float(d) * 1.6), Vector3(width * (0.92 - float(d) * 0.07), 2.7, length * (0.74 - float(d) * 0.10)), Color(0.66, 0.67, 0.68), HarborMesh.Kind.CABIN, float(d) + 2.0)
			hm.box_at(Vector3(0.0, y + 13.5, half * 0.36), Vector3(3.2, 5.5, 5.0), Color(0.10, 0.22, 0.44))
			for k: int in 9:
				lights.append([Vector3(0.0, y + 12.6 - absf(float(k) - 4.0) * 0.8, -half * 0.55 + float(k) * length * 0.13), WARM, 0.9, 0.0, 0.0])
		&"tug", &"trawler", &"patrol":
			var paint: Color = Color(0.46, 0.15, 0.10) if type == &"tug" else (Color(0.12, 0.26, 0.38) if type == &"trawler" else Color(0.34, 0.38, 0.42))
			hm.hull(length, width, y - 0.5, 3.0, paint, Color(0.10, 0.10, 0.11), 0.9)
			y += 2.2
			hm.box_at(Vector3(0.0, y + 1.3, -length * 0.08), Vector3(width * 0.62, 2.6, length * 0.30), Color(0.40, 0.39, 0.36), HarborMesh.Kind.SMALL_CABIN, 7.0)
			hm.box_at(Vector3(0.0, y + 3.6, -length * 0.12), Vector3(width * 0.48, 2.0, length * 0.16), Color(0.40, 0.39, 0.36), HarborMesh.Kind.SMALL_CABIN, 9.0)
			# Techos volados, franja de color, barandilla de cubierta y chimenea
			hm.box_at(Vector3(0.0, y + 2.65, -length * 0.08), Vector3(width * 0.70, 0.14, length * 0.33), paint)
			hm.box_at(Vector3(0.0, y + 4.65, -length * 0.12), Vector3(width * 0.60, 0.14, length * 0.20), paint)
			hm.box_at(Vector3(0.0, y + 0.35, -length * 0.08), Vector3(width * 0.635, 0.45, length * 0.305), paint)
			hm.cylinder(Vector3(0.0, y + 2.7, length * 0.03), 0.32, 0.28, 1.7, 9, Color(0.16, 0.16, 0.17))
			for side: float in [-1.0, 1.0]:
				hm.beam(Vector3(side * width * 0.44, y + 0.95, length * 0.44), Vector3(side * width * 0.46, y + 0.95, -length * 0.22), 0.06, Color(0.5, 0.5, 0.48))
				for k: int in 6:
					var pz: float = lerpf(length * 0.44, -length * 0.22, float(k) / 5.0)
					hm.beam(Vector3(side * width * 0.45, y, pz), Vector3(side * width * 0.45, y + 0.95, pz), 0.05, Color(0.5, 0.5, 0.48))
				hm.ring(Vector3(side * width * 0.325, y + 1.6, -length * 0.20), Vector3.RIGHT * side, 0.30, 0.10, 10, Color(0.60, 0.20, 0.08))
			hm.beam(Vector3(0.0, y + 4.4, -length * 0.06), Vector3(0.0, y + 9.0, -length * 0.06), 0.22, Color(0.3, 0.3, 0.32))
			if type == &"trawler":
				hm.beam(Vector3(0.0, y, length * 0.18), Vector3(0.0, y + 7.0, length * 0.18), 0.28, Color(0.42, 0.34, 0.20))
				for s: float in [-1.0, 1.0]:
					hm.beam(Vector3(0.0, y + 2.0, length * 0.18), Vector3(s * 4.6, y + 7.4, length * 0.30), 0.18, Color(0.42, 0.34, 0.20))
			if type == &"patrol":
				lights.append([Vector3(-0.9, y + 5.2, -length * 0.12), Color(0.12, 0.35, 1.0), 2.4, 1.7, 0.0])
				lights.append([Vector3(0.9, y + 5.2, -length * 0.12), Color(0.12, 0.35, 1.0), 2.4, 1.7, 0.5])
			lights.append([Vector3(0.0, y + 3.4, length * 0.22), WARM, 1.5, 0.0, 0.0])
			lights.append([Vector3(0.0, y + 9.0, -length * 0.06), Color.WHITE, 1.2, 0.0, 0.0])
	# Luces de navegación reglamentarias: roja a babor, verde a estribor, blancas en palo y popa
	var nav_y: float = WATER_Y + (8.5 if length > 40.0 else 4.6)
	lights.append([Vector3(-width * 0.46, nav_y, -length * 0.18), RED, 1.4, 0.0, 0.0])
	lights.append([Vector3(width * 0.46, nav_y, -length * 0.18), GREEN, 1.4, 0.0, 0.0])
	lights.append([Vector3(0.0, nav_y - 1.5, half * 0.99), Color.WHITE, 1.2, 0.0, 0.0])
	if length > 40.0:
		hm.beam(Vector3(0.0, nav_y - 3.0, -half * 0.78), Vector3(0.0, nav_y + 5.0, -half * 0.78), 0.35, Color(0.5, 0.5, 0.5))
		lights.append([Vector3(0.0, nav_y + 5.0, -half * 0.78), Color.WHITE, 1.7, 0.0, 0.0])
	hm.commit(root, "Hull", _mat)
	commit_lights(root, lights, "Lights")
	if sailing:
		var wake: MeshInstance3D = MeshInstance3D.new()
		var pm: PlaneMesh = PlaneMesh.new()
		pm.size = Vector2(width * 3.6, length * 2.0)
		var wm: ShaderMaterial = ShaderMaterial.new()
		wm.shader = load("res://shaders/harbor_wake.gdshader") as Shader
		pm.material = wm
		wake.name = "Wake"
		wake.mesh = pm
		wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wake.position = Vector3(0.0, WATER_Y + 0.05, length * 0.52)
		root.add_child(wake)
	return root


func _bridge_tower(hm: HarborMesh, lights: Array[Array], pos: Vector3, size: Vector3, col: Color) -> void:
	hm.box_at(pos + Vector3(0.0, size.y * 0.5, 0.0), size, col, HarborMesh.Kind.CABIN, _rng.randf_range(1.0, 30.0))
	hm.box_at(pos + Vector3(0.0, size.y + 1.0, -0.6), Vector3(size.x * 1.22, 2.0, size.z * 0.6), col)
	hm.box_at(pos + Vector3(0.0, size.y + 1.2, -0.6 - size.z * 0.3), Vector3(size.x * 1.10, 0.9, 0.12), Color(0.55, 0.66, 0.50), HarborMesh.Kind.GLOW)
	hm.beam(pos + Vector3(0.0, size.y + 2.0, 0.0), pos + Vector3(0.0, size.y + 7.0, 0.0), 0.4, Color(0.5, 0.5, 0.5))
	lights.append([pos + Vector3(0.0, size.y + 7.0, 0.0), Color.WHITE, 1.8, 0.0, 0.0])
	for s: float in [-1.0, 1.0]:
		lights.append([pos + Vector3(s * size.x * 0.45, size.y * 0.45, -size.z * 0.55), WARM, 1.5, 0.0, 0.0])


## Barcas amarradas junto al muelle: lo más cercano al agua que ve el jugador al asomarse.
func _build_moored_boats() -> void:
	var spots: Array[Array] = [[&"trawler", 13.0, 3.8, Vector3(9.6, 0.0, -24.0), 0.0], [&"boat", 5.4, 1.9, Vector3(8.4, 0.0, -35.2), 0.12], [&"boat", 4.8, 1.8, Vector3(-8.8, 0.0, -34.5), PI + 0.1],
		[&"tug", 15.0, 5.0, Vector3(-13.6, 0.0, -56.0), PI], [&"boat", 5.0, 1.8, Vector3(-11.8, 0.0, -20.0), 0.3]]
	for s: Array in spots:
		var node: Node3D = Node3D.new()
		var length: float = float(s[1])
		var width: float = float(s[2])
		if s[0] == &"boat":
			var hm: HarborMesh = HarborMesh.new()
			hm.hull(length, width, -0.25, 0.95, Color(0.42, 0.30, 0.18), Color(0.14, 0.22, 0.24), 0.35)
			for k: float in [-0.12, 0.16]:
				hm.box_at(Vector3(0.0, 0.62, length * k), Vector3(width * 0.92, 0.07, 0.34), Color(0.46, 0.34, 0.22))
			hm.beam(Vector3(-0.5, 0.75, length * 0.3), Vector3(0.6, 0.78, -length * 0.2), 0.07, Color(0.50, 0.40, 0.26))
			hm.commit(node, "Hull", _mat)
		else:
			var ship: Node3D = _make_ship(s[0] as StringName, length, width, false)
			ship.position.y = -WATER_Y
			node.add_child(ship)
		var at: Vector3 = s[3] as Vector3
		node.name = "Moored_%d" % _floating.size()
		node.position = Vector3(at.x, WATER_Y, at.z)
		node.rotation.y = float(s[4])
		add_child(node)
		_floating.append(node)


func _build_helicopter() -> void:
	_heli = Node3D.new()
	_heli.name = "Helicopter"
	add_child(_heli)
	commit_lights(_heli, [[Vector3.ZERO, RED, 2.0, 0.9, 0.0], [Vector3(2.5, 0.4, 0.0), Color.WHITE, 1.8, 1.3, 0.4], [Vector3(-2.5, 0.0, 0.0), GREEN, 1.4, 0.0, 0.0]], "Lights", false)


func _blow_horn() -> void:
	if _horn == null or _ships.is_empty() or SoundManager == null:
		return
	var big: Array[Node3D] = []
	for i: int in [0, 2, 4, 6]:
		big.append(_ships[i])
	_horn.position = big[_rng.randi() % big.size()].position + Vector3(0.0, 10.0, 0.0)
	_horn.pitch_scale = _rng.randf_range(0.82, 1.12)
	_horn.stream = SoundManager.get_stream(&"ship_horn")
	if _horn.stream != null:
		_horn.volume_db = SoundManager.get_volume_db(&"ship_horn")
		_horn.play()


# --- Luces ---------------------------------------------------------------------------------------

func _light(pos: Vector3, col: Color, size: float, blink: float = 0.0, phase: float = 0.0) -> void:
	_lights.append([pos, col, size, blink, phase])


## Un MultiMesh con cada luz y, debajo, su reflejo alargado sobre el agua.
func commit_lights(parent: Node3D, list: Array[Array], node_name: String, on_water: bool = true) -> void:
	var quad: QuadMesh = QuadMesh.new()
	quad.material = _light_mat
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = list.size() * (2 if on_water else 1)
	var box: AABB = AABB(list[0][0] as Vector3, Vector3.ZERO)
	for i: int in mm.instance_count:
		var l: Array = list[i % list.size()]
		var streak: float = 1.0 if i >= list.size() else 0.0
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, l[0] as Vector3))
		mm.set_instance_color(i, l[1] as Color)
		mm.set_instance_custom_data(i, Color(float(l[2]), float(l[3]), float(l[4]), streak))
		box = box.expand(l[0] as Vector3)
	var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Los reflejos llegan hasta los pies de quien mira: la caja cubre toda la bahía
	node.custom_aabb = box.grow(260.0 if on_water else 6.0)
	parent.add_child(node)
