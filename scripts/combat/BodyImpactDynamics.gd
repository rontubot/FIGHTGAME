class_name BodyImpactDynamics
extends RefCounted
## Dinámica corporal reactiva: convierte un impulso físico (N·s) aplicado en un PUNTO REAL del cuerpo
## en velocidad angular de cada articulación, según brazo de palanca e inercia del segmento.
##
## No contiene poses. Cada articulación guarda una desviación `q` (vector de rotación, rad) respecto a la pose
## muscular que calcula `ProceduralStickmanAnimator`, y un "tono muscular" global decide cuánta fuerza hay para volver:
## - Golpe en un lado de la mandíbula -> la cabeza gira hacia el otro lado; en la frente -> latigazo hacia atrás.
## - Golpe al cuerpo -> cede el tronco, y la cabeza y los brazos se quedan atrás por inercia.
## - Golpe a la guardia -> ceden primero codo y hombro, y solo el resto llega al tronco.
## - Tras un golpe fuerte el tono baja: el cuerpo tarda más en recomponerse y el siguiente golpe lo mueve más.

const CHAIN_PARENT: Dictionary = {
	&"head": &"neck",
	&"neck": &"chest",
	&"elbow_l": &"shoulder_l",
	&"shoulder_l": &"clavicle_l",
	&"clavicle_l": &"chest",
	&"elbow_r": &"shoulder_r",
	&"shoulder_r": &"clavicle_r",
	&"clavicle_r": &"chest",
	&"chest": &"waist",
	&"waist": &"pelvis",
	&"pelvis": &"",
}

## inertia: kg·m² del segmento y todo lo que cuelga de él · freq: rad/s con tono pleno · zeta: amortiguación · limit: grados
const JOINT_SPECS: Dictionary = {
	&"pelvis": {"inertia": 8.0, "freq": 9.0, "zeta": 0.80, "limit": 14.0},
	&"waist": {"inertia": 1.05, "freq": 5.2, "zeta": 0.66, "limit": 40.0},
	&"chest": {"inertia": 0.66, "freq": 5.8, "zeta": 0.62, "limit": 34.0},
	&"neck": {"inertia": 0.22, "freq": 12.5, "zeta": 0.60, "limit": 28.0},
	&"head": {"inertia": 0.12, "freq": 13.0, "zeta": 0.55, "limit": 40.0},
	&"clavicle_l": {"inertia": 1.1, "freq": 15.0, "zeta": 0.75, "limit": 12.0},
	&"shoulder_l": {"inertia": 0.34, "freq": 8.0, "zeta": 0.58, "limit": 62.0},
	&"elbow_l": {"inertia": 0.12, "freq": 9.5, "zeta": 0.58, "limit": 58.0},
	&"clavicle_r": {"inertia": 1.1, "freq": 15.0, "zeta": 0.75, "limit": 12.0},
	&"shoulder_r": {"inertia": 0.34, "freq": 8.0, "zeta": 0.58, "limit": 62.0},
	&"elbow_r": {"inertia": 0.12, "freq": 9.5, "zeta": 0.58, "limit": 58.0},
}

const ORDER: Array[StringName] = [
	&"pelvis", &"waist", &"chest", &"neck", &"head",
	&"clavicle_l", &"shoulder_l", &"elbow_l", &"clavicle_r", &"shoulder_r", &"elbow_r",
]
## Parte del impulso que sobrevive al pasar a la articulación inferior (el resto lo absorbe el tejido).
const CHAIN_TRANSMISSION: float = 0.82
const MAX_JOINT_SPEED: float = 20.0
const MIN_TONE: float = 0.24

var tone: float = 1.0

var _root: Node3D = null
var _nodes: Dictionary = {}
var _q: Dictionary = {}
var _w: Dictionary = {}
var _clean: Dictionary = {}
var _applied: bool = false
var _tone_hold: float = 0.0


func setup(root: Node3D, joint_nodes: Dictionary) -> void:
	_root = root
	_nodes.clear()
	for key: StringName in ORDER:
		var node: Node3D = joint_nodes.get(key, null) as Node3D
		if node == null:
			continue
		_nodes[key] = node
		_q[key] = Vector3.ZERO
		_w[key] = Vector3.ZERO


func reset() -> void:
	restore()
	for key: StringName in _nodes.keys():
		_q[key] = Vector3.ZERO
		_w[key] = Vector3.ZERO
	tone = 1.0
	_tone_hold = 0.0


## Segmento articulado que recibe el impacto, según la zona dañada y la altura real del contacto.
func resolve_segment(part: CombatEnums.BodyPart, world_point: Vector3) -> StringName:
	match part:
		CombatEnums.BodyPart.HEAD:
			return &"head"
		CombatEnums.BodyPart.LEFT_ARM:
			return _nearest([&"elbow_l", &"shoulder_l"], world_point)
		CombatEnums.BodyPart.RIGHT_ARM:
			return _nearest([&"elbow_r", &"shoulder_r"], world_point)
		CombatEnums.BodyPart.LEGS:
			return &"pelvis"
	var chest_n: Node3D = _nodes.get(&"chest", null) as Node3D
	if chest_n != null and world_point.y < chest_n.global_position.y:
		return &"waist"
	return &"chest"


func _nearest(keys: Array[StringName], world_point: Vector3) -> StringName:
	var best: StringName = keys[0]
	var best_d: float = INF
	for key: StringName in keys:
		var node: Node3D = _nodes.get(key, null) as Node3D
		if node != null:
			var d: float = node.global_position.distance_squared_to(world_point)
			if d < best_d:
				best_d = d
				best = key
	return best


## Impulso real en un punto del mundo: recorre la cadena desde el segmento golpeado hasta la cadera.
func apply_impulse(segment: StringName, world_point: Vector3, world_impulse: Vector3, tone_loss: float) -> void:
	if _root == null or not _nodes.has(segment):
		return
	var to_root: Basis = _root.global_transform.basis.orthonormalized().inverse()
	var share: float = 1.0
	var trunk_kick: Vector3 = Vector3.ZERO
	var key: StringName = segment
	while key != &"":
		var node: Node3D = _nodes.get(key, null) as Node3D
		if node == null:
			break
		var lever: Vector3 = to_root * (world_point - node.global_position)
		if key == &"head" or key == &"neck":
			# El cráneo pivota sobre la base del cuello: un golpe a la cara siempre tiene palanca vertical
			lever.y = maxf(lever.y, 0.10 if key == &"head" else 0.16)
		elif segment == &"waist" or segment == &"chest":
			# Golpe al cuerpo: entra por debajo del centro de masa del tronco, así que el vientre se va atrás y los hombros caen adelante
			if key == &"waist":
				lever.y -= 0.42
			elif key == &"chest":
				lever.y -= 0.30
		var spec: Dictionary = JOINT_SPECS[key] as Dictionary
		# Sin tono el músculo no comparte la carga: el mismo golpe acelera más la articulación
		var kick: Vector3 = lever.cross(to_root * world_impulse) * (share / float(spec["inertia"])) * lerpf(1.35, 1.0, tone)
		_add_velocity(key, kick)
		if key == &"chest" or key == &"waist":
			trunk_kick += kick
		share *= CHAIN_TRANSMISSION
		key = CHAIN_PARENT[key] as StringName

	# Inercia: lo que cuelga del tronco intenta quedarse donde estaba y gira al revés respecto a él
	if segment != &"head":
		_add_velocity(&"neck", -trunk_kick * 0.45)
		_add_velocity(&"head", -trunk_kick * 0.55)
	# El hombro sale despedido con el tronco y la mano se queda: el brazo se levanta y se abre como un látigo suelto
	var fling: float = trunk_kick.length()
	_add_velocity(&"shoulder_l", trunk_kick * 0.45 + Vector3(0.0, 0.0, -fling * 0.50))
	_add_velocity(&"shoulder_r", trunk_kick * 0.45 + Vector3(0.0, 0.0, fling * 0.50))
	_add_velocity(&"elbow_l", Vector3(-fling * 0.70, 0.0, 0.0))
	_add_velocity(&"elbow_r", Vector3(-fling * 0.70, 0.0, 0.0))

	tone = maxf(MIN_TONE, tone - tone_loss)
	_tone_hold = maxf(_tone_hold, 0.05 + tone_loss * 0.22)


## Aceleración del cuerpo (arrancar, frenar, chocar): el tronco y los brazos se retrasan respecto a los pies.
func apply_root_acceleration(local_accel: Vector3, dt: float) -> void:
	var a: Vector3 = Vector3(local_accel.x, 0.0, local_accel.z).limit_length(12.0)
	if a.length_squared() < 0.09:
		return
	var tip: Vector3 = Vector3.UP.cross(-a) * dt
	_add_velocity(&"waist", tip * 0.29)
	_add_velocity(&"chest", tip * 0.25)
	_add_velocity(&"neck", tip * 0.22)
	_add_velocity(&"shoulder_l", -tip * 0.80)
	_add_velocity(&"shoulder_r", -tip * 0.80)


func _add_velocity(key: StringName, root_space_kick: Vector3) -> void:
	var node: Node3D = _nodes.get(key, null) as Node3D
	if node == null:
		return
	var parent: Node3D = node.get_parent() as Node3D
	var local_kick: Vector3 = root_space_kick
	if parent != null and parent != _root:
		var rel: Basis = _root.global_transform.basis.orthonormalized().inverse() * parent.global_transform.basis.orthonormalized()
		local_kick = rel.inverse() * root_space_kick
	if key == &"elbow_l" or key == &"elbow_r":
		local_kick = Vector3(local_kick.x, 0.0, 0.0) # El codo es una bisagra
	_w[key] = ((_w[key] as Vector3) + local_kick).limit_length(MAX_JOINT_SPEED)


## Devuelve las articulaciones a su pose muscular limpia antes de integrar los resortes del animador.
func restore() -> void:
	if not _applied:
		return
	for key: StringName in _clean.keys():
		(_nodes[key] as Node3D).rotation = _clean[key] as Vector3
	_clean.clear()
	_applied = false


## Integra la desviación física y la suma a la pose muscular recién calculada.
func step_and_apply(dt: float) -> void:
	if _tone_hold > 0.0:
		_tone_hold = maxf(0.0, _tone_hold - dt)
	else:
		tone = move_toward(tone, 1.0, 1.35 * dt)

	var sub: float = dt * 0.5
	for key: StringName in _nodes.keys():
		var q: Vector3 = _q[key] as Vector3
		var w: Vector3 = _w[key] as Vector3
		if q.length_squared() < 0.000001 and w.length_squared() < 0.0001:
			_q[key] = Vector3.ZERO
			_w[key] = Vector3.ZERO
			continue
		var spec: Dictionary = JOINT_SPECS[key] as Dictionary
		var freq: float = float(spec["freq"]) * sqrt(tone)
		var damp: float = 2.0 * float(spec["zeta"]) * freq
		var limit: float = deg_to_rad(float(spec["limit"]))
		for _i: int in range(2):
			# El tejido se endurece cerca del tope anatómico (sin choque seco contra el límite)
			var strain: float = clampf(q.length() / limit, 0.0, 1.0)
			var k: float = freq * freq * (1.0 + 2.5 * strain * strain)
			w += (-q * k - w * damp) * sub
			q += w * sub
			var ang: float = q.length()
			if ang > limit:
				var n: Vector3 = q / ang
				q = n * limit
				var outward: float = w.dot(n)
				if outward > 0.0:
					w -= n * outward
		_q[key] = q
		_w[key] = w

		var node: Node3D = _nodes[key] as Node3D
		_clean[key] = node.rotation
		var angle: float = q.length()
		if angle > 0.0005:
			node.rotation = (Basis(q / angle, angle) * Basis.from_euler(node.rotation)).get_euler()
			if key == &"elbow_l" or key == &"elbow_r":
				node.rotation.x = clampf(node.rotation.x, deg_to_rad(4.0), deg_to_rad(148.0))
	_applied = true
