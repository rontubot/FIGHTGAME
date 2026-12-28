class_name DocksDressing
extends Node3D
## Relleno y cierres visibles del muelle: barandas por las que se ve el mar, vallas con espino, segundas alturas de
## contenedores, verja de entrada, proa del barco, botes y enseres portuarios. Las colisiones de los bordes siguen
## siendo las de DocksAtmosphereBuilder; aquí solo colisionan los enseres del suelo, siempre pegados a un borde.

const DECK_Y: float = 2.40
const BRIDGE_Y: float = 5.40
## Bordes macizos cuyo aspecto se cambia por una baranda abierta: [nodo, altura del suelo, zócalo, alto total]
const OPEN_RAILS: Array[Array] = [
	["DocksArchitecture/Pier_EastRailing", 0.0, 0.30, 1.24], ["DocksArchitecture/Pier_NorthRail_W", 0.0, 0.30, 1.30], ["DocksArchitecture/Pier_NorthRail_E", 0.0, 0.30, 1.30],
	["CargoShip_SS_Nocturno/Deck_WestBulwark", DECK_Y, 0.62, 1.36], ["CargoShip_SS_Nocturno/Deck_EastBulwark", DECK_Y, 0.62, 1.36],
	["CargoShip_SS_Nocturno/Deck_SouthBulwark_W", DECK_Y, 0.62, 1.36], ["CargoShip_SS_Nocturno/Deck_SouthBulwark_E", DECK_Y, 0.62, 1.36],
	["CargoShip_SS_Nocturno/Bridge_Rail_W", BRIDGE_Y, 0.22, 1.30], ["CargoShip_SS_Nocturno/Bridge_Rail_E", BRIDGE_Y, 0.22, 1.30],
	["CargoShip_SS_Nocturno/Bridge_Rail_SW", BRIDGE_Y, 0.22, 1.30], ["CargoShip_SS_Nocturno/Bridge_Rail_SE", BRIDGE_Y, 0.22, 1.30]]

var _mats: Dictionary[StringName, Material] = {}
var _meshes: Dictionary[StringName, HarborMesh] = {}
var _lights: Array[Array] = []
var _shadow: HarborMesh = HarborMesh.new()


## `mats`: steel, rust, red, blue, green, wood, cabin, hull, yellow, rubber, white, window.
func build(stage: Node3D, mats: Dictionary[StringName, Material], backdrop: HarborBackdrop) -> void:
	_mats = mats
	_open_rails(stage)
	_yard_walls()
	_entrance_gate()
	_pier_edges()
	_ship_body(stage)
	_props()
	_string_lights()
	for key: StringName in _meshes:
		_meshes[key].commit(self, "Dressing_%s" % key, _mats[key])
	backdrop.commit_lights(self, _lights, "DressingLights")
	# Sombras con cajas sencillas: las mallas de detalle tienen demasiados triángulos para repetirlas en cada farola
	var proxy: MeshInstance3D = _shadow.commit(self, "ShadowProxies", _mats[&"steel"], true)
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	_meshes.clear()


func _m(key: StringName) -> HarborMesh:
	if not _meshes.has(key):
		_meshes[key] = HarborMesh.new()
	return _meshes[key]


func _light(pos: Vector3, col: Color, size: float, blink: float = 0.0, phase: float = 0.0) -> void:
	_lights.append([pos, col, size, blink, phase])


# --- Bordes --------------------------------------------------------------------------------------

func _open_rails(stage: Node3D) -> void:
	for r: Array in OPEN_RAILS:
		var body: Node3D = stage.get_node(NodePath(r[0] as String)) as Node3D
		var mesh: MeshInstance3D = body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var size: Vector3 = (mesh.mesh as BoxMesh).size
		mesh.visible = false
		var along: Vector3 = Vector3.BACK if size.z > size.x else Vector3.RIGHT
		var half: float = maxf(size.x, size.z) * 0.5
		var c: Vector3 = Vector3(body.position.x, float(r[1]), body.position.z)
		_rail(c - along * half, c + along * half, float(r[2]), float(r[3]))


## Baranda con zócalo macizo, postes y tres barras.
func _rail(a: Vector3, b: Vector3, kerb: float, height: float) -> void:
	var hm: HarborMesh = _m(&"steel")
	var len_m: float = a.distance_to(b)
	var dir: Vector3 = (b - a) / len_m
	var yaw: float = atan2(dir.x, dir.z)
	hm.box_at((a + b) * 0.5 + Vector3.UP * kerb * 0.5, Vector3(0.24, kerb, len_m), Color.WHITE, 0, 0.0, yaw)
	var posts: int = maxi(1, roundi(len_m / 1.75))
	_shadow.box_at((a + b) * 0.5 + Vector3.UP * kerb * 0.5, Vector3(0.24, kerb, len_m), Color.WHITE, 0, 0.0, yaw)
	_shadow.beam(a + Vector3.UP * (height - 0.03), b + Vector3.UP * (height - 0.03), 0.085, Color.WHITE)
	for i: int in posts + 1:
		var p: Vector3 = a.lerp(b, float(i) / float(posts))
		hm.box_at(p + Vector3.UP * height * 0.5, Vector3(0.09, height, 0.09), Color.WHITE)
	for k: float in [1.0, 0.72, 0.44]:
		var y: float = kerb + (height - kerb) * k - 0.03
		if y > kerb + 0.08:
			hm.beam(a + Vector3.UP * y, b + Vector3.UP * y, 0.085 if k == 1.0 else 0.05, Color.WHITE)


## Valla de malla con tres hilos de espino inclinados hacia dentro.
func _fence(a: Vector3, b: Vector3, height: float, inward: Vector3) -> void:
	var hm: HarborMesh = _m(&"steel")
	var len_m: float = a.distance_to(b)
	var posts: int = maxi(1, roundi(len_m / 2.4))
	for i: int in posts + 1:
		var p: Vector3 = a.lerp(b, float(i) / float(posts))
		hm.beam(p, p + Vector3.UP * height, 0.08, Color.WHITE)
		hm.beam(p + Vector3.UP * height, p + Vector3.UP * (height + 0.34) + inward * 0.30, 0.05, Color.WHITE)
	hm.beam(a + Vector3.UP * height, b + Vector3.UP * height, 0.05, Color.WHITE)
	hm.beam(a + Vector3.UP * 0.06, b + Vector3.UP * 0.06, 0.05, Color.WHITE)
	for k: int in 3:
		var off: Vector3 = Vector3.UP * (height + 0.12 + float(k) * 0.11) + inward * (0.10 + float(k) * 0.10)
		hm.beam(a + off, b + off, 0.018, Color.WHITE)
	_m(&"mesh").quad(a, b, b + Vector3.UP * height, a + Vector3.UP * height, inward, Color.WHITE)


func _yard_walls() -> void:
	# Segundas y terceras alturas sobre los contenedores perimetrales; entre ellas, valla: se ve el puerto pero no se pasa
	var stacks: Array[Array] = [ # [x, z, largo, nivel, material]
		[-7.0, 2.0, 5.9, 1, &"green"], [-7.1, 10.2, 6.0, 2, &"blue"], [-7.0, -11.2, 5.8, 1, &"rust"],
		[7.0, 14.6, 6.0, 1, &"rust"], [7.1, -1.2, 6.0, 2, &"blue"], [7.0, -11.0, 5.8, 1, &"red"]]
	for s: Array in stacks:
		_shadow.box_at(Vector3(float(s[0]), 2.8 + 1.31 + float(int(s[3]) - 1) * 2.62, float(s[1])), Vector3(2.4, 2.58, float(s[2])), Color.WHITE)
		_m(s[4] as StringName).box_at(Vector3(float(s[0]), 2.8 + 1.31 + float(int(s[3]) - 1) * 2.62, float(s[1])), Vector3(2.4, 2.58, float(s[2])), Color.WHITE)
	_fence(Vector3(-5.95, 2.8, -8.2), Vector3(-5.95, 2.8, -1.1), 1.7, Vector3.RIGHT)
	_fence(Vector3(-5.95, 2.8, 14.9), Vector3(-5.95, 2.8, 18.0), 1.7, Vector3.RIGHT)
	_fence(Vector3(5.95, 2.8, 3.2), Vector3(5.95, 2.8, 11.5), 1.7, Vector3.LEFT)
	_fence(Vector3(5.95, 2.8, -8.0), Vector3(5.95, 2.8, -6.1), 1.7, Vector3.LEFT)
	# Escalón entre la explanada y el muelle
	for side: float in [-1.0, 1.0]:
		_fence(Vector3(side * 5.85, 1.04, -14.0), Vector3(side * 7.85, 1.04, -14.0), 2.2, Vector3.BACK)
	# Fila interior sobre los contenedores del muelle oeste
	_m(&"rust").box_at(Vector3(-6.4, 4.11, -17.4), Vector3(2.3, 2.58, 5.9), Color.WHITE)
	_m(&"green").box_at(Vector3(-6.3, 4.11, -37.0), Vector3(2.3, 2.58, 5.9), Color.WHITE)
	_fence(Vector3(-5.2, 2.8, -34.0), Vector3(-5.2, 2.8, -30.5), 1.7, Vector3.RIGHT)


func _entrance_gate() -> void:
	# Verja corredera cerrada delante del muro sur, con espino, focos y cartel
	var steel: HarborMesh = _m(&"steel")
	var z: float = 17.93
	for x: float in [-5.4, 0.0, 5.4]:
		steel.box_at(Vector3(x, 2.1, z), Vector3(0.32, 4.2, 0.22), Color.WHITE)
	for y: float in [0.25, 1.6, 3.05]:
		steel.beam(Vector3(-5.4, y, z), Vector3(5.4, y, z), 0.12, Color.WHITE)
	var bars: int = 40
	for i: int in bars + 1:
		var x: float = lerpf(-5.3, 5.3, float(i) / float(bars))
		steel.box_at(Vector3(x, 1.65, z), Vector3(0.05, 2.8, 0.05), Color.WHITE)
	_fence(Vector3(-7.7, 3.2, 18.2), Vector3(7.7, 3.2, 18.2), 1.3, Vector3.FORWARD)
	for i: int in 9:
		_m(&"yellow" if i % 2 == 0 else &"rubber").box_at(Vector3(-2.4 + float(i) * 0.6, 0.72, z - 0.09), Vector3(0.6, 0.34, 0.05), Color.WHITE)
	_sign("TERMINAL 04", Vector3(0.0, 3.62, z - 0.18), 180.0, 64, Color(1.0, 0.74, 0.34))
	_sign("ACCESO CERRADO", Vector3(0.0, 2.36, z - 0.12), 180.0, 30, Color(1.0, 0.30, 0.24))
	for x: float in [-5.4, 5.4]:
		_light(Vector3(x, 4.35, z - 0.1), HarborBackdrop.RED, 0.5, 0.6, 0.0 if x < 0.0 else 0.5)
	var lamp: OmniLight3D = OmniLight3D.new()
	lamp.name = "GateLight"
	lamp.position = Vector3(0.0, 4.0, 16.4)
	lamp.light_color = Color(1.0, 0.72, 0.40)
	lamp.light_energy = 1.7
	lamp.omni_range = 7.0
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 20.0
	lamp.distance_fade_length = 6.0
	add_child(lamp)


func _sign(text: String, pos: Vector3, yaw_deg: float, size: int, col: Color) -> void:
	var l: Label3D = Label3D.new()
	l.text = text
	l.font_size = size
	l.outline_size = 8
	l.modulate = col
	l.outline_modulate = Color(0.05, 0.03, 0.02)
	l.position = pos
	l.rotation_degrees.y = yaw_deg
	add_child(l)


func _pier_edges() -> void:
	# Defensas de neumático, escalas y cabos por fuera del muelle, a la altura del agua
	for i: int in 9:
		_m(&"rubber").ring(Vector3(6.24, -0.62, -15.6 - float(i) * 2.9), Vector3.RIGHT, 0.36, 0.19, 10, Color.WHITE)
	for z: float in [-20.5, -33.4]:
		for x: float in [-0.22, 0.22]:
			_m(&"steel").beam(Vector3(6.2, 0.9, z + x), Vector3(6.2, -1.9, z + x), 0.06, Color.WHITE)
		for k: int in 8:
			_m(&"steel").beam(Vector3(6.2, 0.6 - float(k) * 0.32, z - 0.22), Vector3(6.2, 0.6 - float(k) * 0.32, z + 0.22), 0.04, Color.WHITE)
	_rope(Vector3(5.85, 1.0, -19.2), Vector3(8.8, -0.3, -18.6), 0.5)
	_rope(Vector3(5.85, 1.0, -29.8), Vector3(8.6, -0.2, -29.4), 0.5)
	_rope(Vector3(5.85, 1.0, -34.2), Vector3(7.9, -1.0, -33.2), 0.35)
	# Amarras del barco grande al muelle
	for side: float in [-1.0, 1.0]:
		_rope(Vector3(side * 5.0, 0.6, -40.2), Vector3(side * 6.2, 2.6, -47.8), 0.9)
		_rope(Vector3(side * 3.0, 0.6, -40.2), Vector3(side * 6.0, 2.6, -47.8), 1.2)


func _rope(a: Vector3, b: Vector3, sag: float) -> void:
	var prev: Vector3 = a
	for i: int in range(1, 9):
		var k: float = float(i) / 8.0
		var p: Vector3 = a.lerp(b, k) + Vector3.DOWN * sag * 4.0 * k * (1.0 - k)
		_m(&"wood").beam(prev, p, 0.07, Color.WHITE)
		prev = p


# --- Barco propio --------------------------------------------------------------------------------

func _ship_body(stage: Node3D) -> void:
	(stage.get_node("CargoShip_SS_Nocturno/Hull_BowTaper") as Node3D).visible = false
	# Proa de verdad, con arrufo, que prolonga el casco recto
	_m(&"hull").hull(62.0, 13.5, -2.0, 4.25, Color.WHITE, Color.WHITE, 0.2, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -91.4)))
	var steel: HarborMesh = _m(&"steel")
	steel.beam(Vector3(0.0, 2.4, -117.0), Vector3(0.0, 9.5, -117.0), 0.26, Color.WHITE)
	_light(Vector3(0.0, 9.6, -117.0), Color.WHITE, 1.1)
	for side: float in [-1.0, 1.0]:
		# Camarotes a los lados del corredor y bajo el puente: antes eran huecos abiertos al mar
		_m(&"cabin").box_at(Vector3(side * 4.4, 3.84, -81.4), Vector3(4.0, 2.84, 10.4), Color.WHITE)
		for i: int in 4:
			_m(&"window").box_at(Vector3(side * 6.42, 4.1, -77.8 - float(i) * 2.4), Vector3(0.05, 0.62, 0.62), Color.WHITE)
		# Botes salvavidas en sus pescantes
		_m(&"orange").hull(5.6, 1.7, 5.7, 1.0, Color.WHITE, Color.WHITE, 0.3, Transform3D(Basis.IDENTITY, Vector3(side * 5.2, 0.0, -81.2)))
		_m(&"white").box_at(Vector3(side * 5.2, 6.75, -81.0), Vector3(1.3, 0.35, 4.0), Color.WHITE)
		for z: float in [-79.6, -82.8]:
			steel.beam(Vector3(side * 6.1, 5.4, z), Vector3(side * 6.1, 7.9, z), 0.14, Color.WHITE)
			steel.beam(Vector3(side * 6.1, 7.9, z), Vector3(side * 5.0, 8.2, z), 0.12, Color.WHITE)
			steel.beam(Vector3(side * 5.2, 8.1, z), Vector3(side * 5.2, 6.8, z), 0.04, Color.WHITE)
		_rail(Vector3(side * 6.35, BRIDGE_Y, -76.2), Vector3(side * 6.35, BRIDGE_Y, -86.4), 0.1, 1.1)
		# Costados y techo de la timonera
		_m(&"cabin").box_at(Vector3(side * 6.1, BRIDGE_Y + 2.0, -104.1), Vector3(0.24, 4.0, 3.3), Color.WHITE)
		_light(Vector3(side * 6.6, BRIDGE_Y + 3.4, -103.0), HarborBackdrop.RED if side < 0.0 else HarborBackdrop.GREEN, 0.7)
	_m(&"cabin").box_at(Vector3(0.0, 3.8, -96.6), Vector3(12.9, 2.8, 19.2), Color.WHITE)
	_m(&"cabin").box_at(Vector3(0.0, BRIDGE_Y + 4.12, -104.1), Vector3(12.9, 0.26, 4.0), Color.WHITE)
	# Mamparo sobre el hueco de la escalera: cierra el paso al techo del corredor
	_m(&"cabin").box_at(Vector3(0.0, BRIDGE_Y + 1.05, -79.9), Vector3(4.3, 2.5, 0.2), Color.WHITE)
	_m(&"window").box_at(Vector3(0.0, BRIDGE_Y + 1.35, -80.02), Vector3(1.4, 0.5, 0.05), Color.WHITE)
	# Chimenea detrás de la timonera, con su banda roja
	_m(&"hull").box_at(Vector3(0.0, 8.0, -108.6), Vector3(3.2, 7.2, 3.6), Color.WHITE)
	_m(&"red").box_at(Vector3(0.0, 10.4, -108.6), Vector3(3.26, 1.1, 3.66), Color.WHITE)
	for x: float in [-3.6, 3.6]:
		steel.beam(Vector3(x, 9.6, -103.4), Vector3(x, 13.0, -103.4), 0.06, Color.WHITE)


# --- Enseres -------------------------------------------------------------------------------------

func _props() -> void:
	# Explanada
	_drums(Vector3(-5.05, 0.0, 1.2), 3)
	_reel(Vector3(5.0, 0.0, -7.2), 0.55)
	_pallets(Vector3(-4.95, 0.0, 14.6), 5)
	_drums(Vector3(5.05, 0.0, 13.8), 2)
	# Muelle
	for z: float in [-15.6, -22.0, -30.6, -38.6]:
		_bollard(Vector3(5.28, 0.0, z))
	_traps(Vector3(5.05, 0.0, -34.6))
	_drums(Vector3(-4.45, 0.0, -38.6), 3)
	_reel(Vector3(-4.35, 0.0, -15.6), 0.55)
	# Cubierta
	for side: float in [-1.0, 1.0]:
		_winch(Vector3(side * 5.45, DECK_Y, -49.3))
		_vent(Vector3(side * 5.75, DECK_Y, -59.6))
		_vent(Vector3(side * 5.75, DECK_Y, -73.6))
		_vent(Vector3(side * 5.35, BRIDGE_Y, -88.2))
	_traps(Vector3(5.6, DECK_Y, -66.8))
	_lifebuoys()


## Colisión de un enser del suelo; el dibujo va aparte, unido al del resto.
func _solid(node_name: String, pos: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"env_wall") # `env_low_obstacle` lo convertiría en una caja rompible
	body.add_to_group(&"env_no_climb")
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = size
	col.shape = sh
	body.add_child(col)
	add_child(body)
	body.position = pos + Vector3.UP * size.y * 0.5
	_shadow.box_at(body.position, size * Vector3(0.92, 1.0, 0.92), Color.WHITE)


func _drums(pos: Vector3, count: int) -> void:
	for i: int in count:
		var p: Vector3 = pos + Vector3(0.0, 0.0, (float(i) - float(count - 1) * 0.5) * 0.66)
		var key: StringName = [&"blue", &"rust", &"red"][i % 3]
		_m(key).cylinder(p, 0.29, 0.29, 0.88, 12, Color.WHITE)
		for y: float in [0.28, 0.58]:
			_m(key).cylinder(p + Vector3.UP * y, 0.305, 0.305, 0.03, 12, Color.WHITE)
	_solid("Drums", pos, Vector3(0.6, 0.9, 0.66 * float(count)))


func _reel(pos: Vector3, r: float) -> void:
	for x: float in [-0.32, 0.32]:
		var wheel: HarborMesh = _m(&"wood")
		for i: int in 14:
			var a0: float = TAU * float(i) / 14.0
			var a1: float = TAU * float(i + 1) / 14.0
			var c: Vector3 = pos + Vector3(x, r, 0.0)
			var p0: Vector3 = c + Vector3(0.0, sin(a0), cos(a0)) * r
			var p1: Vector3 = c + Vector3(0.0, sin(a1), cos(a1)) * r
			for s: float in [-0.04, 0.04]:
				var o: Vector3 = Vector3(s, 0.0, 0.0)
				wheel.quad(c + o, p0 + o, p1 + o, c + o, Vector3(s, 0.0, 0.0), Color.WHITE)
			wheel.quad(p0 - Vector3(0.04, 0, 0), p0 + Vector3(0.04, 0, 0), p1 + Vector3(0.04, 0, 0), p1 - Vector3(0.04, 0, 0), p0 - c, Color.WHITE)
	for k: int in 5:
		_m(&"rubber").ring(pos + Vector3(-0.22 + float(k) * 0.11, r, 0.0), Vector3.RIGHT, r * 0.62, 0.11, 12, Color.WHITE)
	_solid("CableReel", pos, Vector3(0.75, r * 2.0, r * 2.0))


func _pallets(pos: Vector3, count: int) -> void:
	for i: int in count:
		var y: float = float(i) * 0.15
		for k: int in 5:
			_m(&"wood").box_at(pos + Vector3(-0.46 + float(k) * 0.23, y + 0.125, 0.0), Vector3(0.17, 0.025, 1.15), Color.WHITE)
		for z: float in [-0.5, 0.0, 0.5]:
			_m(&"wood").box_at(pos + Vector3(0.0, y + 0.06, z), Vector3(1.09, 0.10, 0.09), Color.WHITE)
	_solid("Pallets", pos, Vector3(1.1, float(count) * 0.15, 1.15))


func _bollard(pos: Vector3) -> void:
	var hm: HarborMesh = _m(&"steel")
	hm.cylinder(pos, 0.24, 0.20, 0.06, 12, Color.WHITE)
	hm.cylinder(pos + Vector3.UP * 0.06, 0.13, 0.13, 0.34, 12, Color.WHITE)
	hm.cylinder(pos + Vector3.UP * 0.40, 0.21, 0.17, 0.11, 12, Color.WHITE)
	for k: int in 3:
		_m(&"wood").ring(pos + Vector3.UP * (0.12 + float(k) * 0.07), Vector3.UP, 0.17, 0.06, 10, Color.WHITE)
	_solid("Bollard", pos, Vector3(0.42, 0.51, 0.42))


## Nasas de pesca apiladas.
func _traps(pos: Vector3) -> void:
	for i: int in 3:
		var c: Vector3 = pos + Vector3(0.0, 0.20 + float(i / 2) * 0.40, -0.42 + float(i % 2) * 0.84 + (0.42 if i == 2 else 0.0))
		for x: float in [-0.28, 0.28]:
			for k: int in 5:
				_m(&"wood").box_at(c + Vector3(x, -0.18 + float(k) * 0.09, 0.0), Vector3(0.02, 0.025, 0.76), Color.WHITE)
		for k: int in 5:
			_m(&"wood").box_at(c + Vector3(-0.28 + float(k) * 0.14, 0.19, 0.0), Vector3(0.03, 0.02, 0.76), Color.WHITE)
		for z: float in [-0.37, 0.0, 0.37]:
			_m(&"rust").box_at(c + Vector3(0.0, 0.0, z), Vector3(0.58, 0.38, 0.03), Color.WHITE)
	_solid("FishTraps", pos, Vector3(0.62, 0.8, 1.6))


func _winch(pos: Vector3) -> void:
	_m(&"steel").box_at(pos + Vector3.UP * 0.12, Vector3(1.0, 0.24, 0.9), Color.WHITE)
	for x: float in [-0.42, 0.42]:
		_m(&"yellow").box_at(pos + Vector3(x, 0.55, 0.0), Vector3(0.10, 0.75, 0.6), Color.WHITE)
	for k: int in 6:
		_m(&"wood").ring(pos + Vector3(-0.30 + float(k) * 0.12, 0.58, 0.0), Vector3.RIGHT, 0.22, 0.12, 10, Color.WHITE)
	_solid("Winch", pos, Vector3(1.05, 0.95, 0.9))


func _vent(pos: Vector3) -> void:
	_m(&"white").cylinder(pos, 0.16, 0.16, 0.95, 10, Color.WHITE)
	_m(&"white").cylinder(pos + Vector3.UP * 0.95, 0.30, 0.12, 0.22, 12, Color.WHITE)
	_solid("Vent", pos, Vector3(0.36, 1.15, 0.36))


func _lifebuoys() -> void:
	for spot: Array in [[Vector3(5.70, 0.86, -25.2), Vector3.LEFT], [Vector3(6.28, DECK_Y + 0.98, -55.4), Vector3.LEFT], [Vector3(-6.28, DECK_Y + 0.98, -63.0), Vector3.RIGHT], [Vector3(-5.82, BRIDGE_Y + 0.84, -91.0), Vector3.RIGHT], [Vector3(5.82, BRIDGE_Y + 0.84, -94.6), Vector3.LEFT]]:
		_m(&"orange").ring(spot[0] as Vector3, spot[1] as Vector3, 0.27, 0.11, 14, Color.WHITE)
		# Cuatro bandas blancas
		for k: int in 4:
			var a: float = PI * 0.25 + PI * 0.5 * float(k)
			var side: Vector3 = (spot[1] as Vector3).cross(Vector3.UP)
			var r: Vector3 = side * cos(a) + Vector3.UP * sin(a)
			var t: Vector3 = -side * sin(a) + Vector3.UP * cos(a)
			_m(&"white").beam((spot[0] as Vector3) + r * 0.27 - t * 0.05, (spot[0] as Vector3) + r * 0.27 + t * 0.05, 0.125, Color.WHITE)


## Guirnaldas de bombillas: marcan los pasillos y rompen el negro del cielo.
func _string_lights() -> void:
	var runs: Array[Array] = [
		[Vector3(-5.9, 4.6, 14.0), Vector3(5.2, 5.9, 11.5)], [Vector3(-5.9, 5.3, 4.6), Vector3(5.9, 5.3, 2.4)], [Vector3(-5.0, 5.9, -3.5), Vector3(5.9, 5.2, -5.0)],
		[Vector3(4.8, 5.9, -18.5), Vector3(4.6, 5.9, -37.0)], [Vector3(4.8, 5.9, -18.5), Vector3(-5.4, 5.2, -20.0)], [Vector3(4.6, 5.9, -37.0), Vector3(-5.3, 5.2, -34.2)],
		[Vector3(-6.4, DECK_Y + 3.4, -48.4), Vector3(6.4, DECK_Y + 3.4, -48.4)], [Vector3(6.35, DECK_Y + 3.4, -48.4), Vector3(6.35, DECK_Y + 4.0, -75.8)],
		[Vector3(-5.95, BRIDGE_Y + 3.2, -86.8), Vector3(-5.95, BRIDGE_Y + 3.6, -102.2)], [Vector3(5.95, BRIDGE_Y + 3.2, -86.8), Vector3(5.95, BRIDGE_Y + 3.6, -102.2)]]
	for r: Array in runs:
		var a: Vector3 = r[0] as Vector3
		var b: Vector3 = r[1] as Vector3
		var n: int = maxi(6, roundi(a.distance_to(b) / 1.15))
		var prev: Vector3 = a
		for i: int in range(1, n + 1):
			var k: float = float(i) / float(n)
			var p: Vector3 = a.lerp(b, k) + Vector3.DOWN * a.distance_to(b) * 0.05 * 4.0 * k * (1.0 - k)
			_m(&"rubber").beam(prev, p, 0.018, Color.WHITE)
			if i < n:
				_light(p + Vector3.DOWN * 0.08, Color(1.0, 0.70, 0.34), 0.42)
			prev = p
	# Mástiles que sostienen las guirnaldas del barco
	for x: float in [-6.4, 6.4]:
		_m(&"steel").beam(Vector3(x, DECK_Y, -48.4), Vector3(x, DECK_Y + 3.5, -48.4), 0.09, Color.WHITE)
	_m(&"steel").beam(Vector3(6.38, DECK_Y, -75.8), Vector3(6.38, DECK_Y + 4.1, -75.8), 0.09, Color.WHITE)
	for x: float in [-5.95, 5.95]:
		_m(&"steel").beam(Vector3(x, BRIDGE_Y, -86.8), Vector3(x, BRIDGE_Y + 3.3, -86.8), 0.09, Color.WHITE)
