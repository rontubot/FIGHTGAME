class_name StageIntro
extends Node
## Entrada de escenario: cámara quieta en un punto, el protagonista entra andando desde un lado (o desde detrás de la
## cámara si el sitio es estrecho) y, al llegar a su marca, la cámara se acomoda a su espalda.
## Busca sola un camino despejado alrededor del punto de aparición; si no lo hay, no hace nada.
## Cualquier tecla o clic la salta, y recibir un golpe también.

## El protagonista está llegando y la cámara empieza a acomodarse.
signal settling
signal finished

const WALK_SPEED: float = 1.8
const CAMERA_BACK: float = 2.9
const CORRIDOR_BACK: float = 3.5
const CAMERA_HEIGHT: float = 1.42
const SETTLE_TIME: float = 0.95
const SETTLE_DISTANCE: float = 0.95

var is_playing: bool = false
## Si es true, al terminar no devuelve el control: lo hará quien lleve el guion (tutorial).
var keep_control: bool = false

var _player: PlayerController = null
var _cam: Camera3D = null
var _mark: Vector3 = Vector3.ZERO
var _forward: Vector3 = Vector3.FORWARD
var _walking: bool = false
var _settle: float = -1.0
var _settle_time: float = SETTLE_TIME
var _from: Transform3D = Transform3D.IDENTITY
var _walk_left: float = 5.0
var _hidden_layers: Array[CanvasLayer] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


## Llamar una vez con el escenario montado. `player` debe estar ya en su punto de aparición.
func begin(player: PlayerController) -> void:
	_player = player
	is_playing = true
	_player.input_blocked_by_ui = true
	_player.scripted_control = true
	_mark = _player.global_position
	_forward = Vector3.FORWARD.rotated(Vector3.UP, _player.camera_pivot.global_rotation.y)
	# Los decorados crean sus colisiones al cargar: esperar a que la física las conozca
	await get_tree().physics_frame
	await get_tree().physics_frame
	if not _find_path():
		_finish()
		return
	for layer: Node in owner_scene().find_children("*", "CanvasLayer", true, false):
		if (layer is CombatHUD or layer is SurvivalHUD) and (layer as CanvasLayer).visible:
			(layer as CanvasLayer).visible = false
			_hidden_layers.append(layer as CanvasLayer)
	_player.combat_component.hit_received.connect(_on_player_hit)
	while SceneTransitionLoader != null and SceneTransitionLoader.is_loading():
		await get_tree().process_frame
	if is_playing:
		_walking = true


func owner_scene() -> Node:
	return get_tree().current_scene if get_tree().current_scene != null else get_tree().root


## Pasa directamente a acomodar la cámara, rápido.
func skip() -> void:
	if _walking and _settle < 0.0:
		_start_settle(0.35)


func _unhandled_input(event: InputEvent) -> void:
	if not _walking or event.is_echo() or event.is_action(&"ui_cancel"):
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) and event.is_pressed():
		get_viewport().set_input_as_handled()
		skip()


func _physics_process(delta: float) -> void:
	if not _walking:
		return
	_walk_left -= delta
	var to: Vector3 = _mark - _player.global_position
	to.y = 0.0
	var dist: float = to.length()
	if _settle < 0.0 and (dist < SETTLE_DISTANCE or _walk_left <= 0.0):
		_start_settle(SETTLE_TIME)
	if _settle < 0.0:
		_player.scripted_facing = to
		_player.scripted_walk_velocity = to / dist * WALK_SPEED
	else:
		# Últimos pasos: termina de llegar mientras se gira hacia el frente
		_player.scripted_facing = _forward
		_player.scripted_walk_velocity = to / dist * minf(WALK_SPEED, dist * 2.6) if dist > 0.12 and _settle_time > 0.5 else Vector3.ZERO


func _process(delta: float) -> void:
	if _settle < 0.0 or _cam == null:
		return
	_settle += delta / _settle_time
	var target: Camera3D = _player.camera_3d
	var w: float = smoothstep(0.0, 1.0, minf(_settle, 1.0))
	_cam.global_transform = _from.interpolate_with(target.global_transform, w)
	_cam.fov = lerpf(_cam.fov, target.fov, w)
	if _settle >= 1.0:
		_finish()


func _start_settle(seconds: float) -> void:
	_settle = 0.0
	_settle_time = seconds
	_from = _cam.global_transform
	for layer: CanvasLayer in _hidden_layers:
		if is_instance_valid(layer):
			layer.visible = true
	_hidden_layers.clear()
	settling.emit()


func _finish() -> void:
	if not is_playing:
		return
	is_playing = false
	_walking = false
	_settle = -1.0
	_player.scripted_facing = Vector3.ZERO
	_player.scripted_walk_velocity = Vector3.ZERO
	if _cam != null:
		_player.camera_3d.make_current()
		_cam.queue_free()
		_cam = null
	if _player.combat_component.hit_received.is_connected(_on_player_hit):
		_player.combat_component.hit_received.disconnect(_on_player_hit)
	if not keep_control:
		_player.scripted_control = false
		_player.input_blocked_by_ui = false
	finished.emit()


func _on_player_hit(_a: Node3D, _d: AttackData, _hp: float, _st: float, _b: bool) -> void:
	skip()


## Elige de dónde entra y dónde se planta la cámara; coloca a los dos. False si no hay sitio.
func _find_path() -> bool:
	var right: Vector3 = _forward.cross(Vector3.UP).normalized()
	var back: Vector3 = -_forward
	var spawn: Vector3 = _mark
	# [marca, inicio, cámara]. Primero de costado; si hay pared detrás, con la marca algo más adelante
	var options: Array = []
	for advance: float in [0.0, 1.3]:
		for side: float in [-1.0, 1.0]:
			var mark: Vector3 = spawn + _forward * advance
			options.append([mark, mark + right * side * 4.1 + back * 0.2, mark + back * CAMERA_BACK - right * side * 0.35])
	# Pasillos: sale pegado a una pared, junto a la cámara, y cruza el plano hasta el centro
	for advance: float in [0.0, 1.4, 2.0, 2.6]:
		for side: float in [-1.0, 1.0]:
			var mark: Vector3 = spawn + _forward * advance
			options.append([mark, mark + right * side * 1.15 + back * CORRIDOR_BACK, mark + back * CORRIDOR_BACK - right * side * 0.85])
	for opt: Array in options:
		_mark = opt[0]
		var start: Vector3 = opt[1]
		var eye: Vector3 = (opt[2] as Vector3) + Vector3(0.0, CAMERA_HEIGHT, 0.0)
		if not _is_walkable(start) or not _is_clear(_mark + Vector3(0.0, CAMERA_HEIGHT, 0.0), eye):
			continue
		_player.global_position = start
		_player.velocity = Vector3.ZERO
		var dir: Vector3 = _mark - start
		dir.y = 0.0
		_player.scripted_facing = dir
		if _player.visual_root != null:
			_player.visual_root.global_rotation.y = atan2(-dir.x, -dir.z)
		_cam = Camera3D.new()
		_cam.fov = 58.0
		_cam.near = _player.camera_3d.near
		_cam.far = _player.camera_3d.far
		_cam.cull_mask = _player.camera_3d.cull_mask
		add_child(_cam)
		_cam.look_at_from_position(eye, _mark + _forward * 4.0 + Vector3(0.0, 1.15, 0.0), Vector3.UP)
		_cam.make_current()
		return true
	_mark = spawn
	return false


## Hay hueco para el cuerpo en todo el trayecto y suelo a la misma altura.
func _is_walkable(start: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.38
	capsule.height = 1.5
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = 1 | 4 | 8 | 64
	q.exclude = [_player.get_rid()]
	q.transform = Transform3D(Basis.IDENTITY, start + Vector3(0.0, 1.0, 0.0))
	if not space.intersect_shape(q, 1).is_empty():
		return false
	q.motion = _mark - start
	if space.cast_motion(q)[0] < 0.999:
		return false
	for i: int in range(6):
		var p: Vector3 = start.lerp(_mark, float(i) / 5.0)
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3(0.0, 0.5, 0.0), p + Vector3(0.0, -0.3, 0.0), 1 | 128)
		ray.exclude = [_player.get_rid()]
		if space.intersect_ray(ray).is_empty():
			return false
	return true


func _is_clear(from: Vector3, to: Vector3) -> bool:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to + (to - from).normalized() * 0.3, 1)
	ray.exclude = [_player.get_rid()]
	return _player.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
