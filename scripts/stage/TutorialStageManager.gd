class_name TutorialStageManager
extends StageFlowManager
## Guion del tutorial ("La Plaza"). Una sola corrutina (`_run`) lleva las lecciones en orden:
## esquive -> combo de K.O. -> contra con el entorno -> barras -> remate que cura -> dash -> práctica -> pelea final.
##
## Los momentos clave congelan el juego con `get_tree().paused` (este nodo y el panel siguen vivos) y solo
## continúan al pulsar la tecla que se enseña. Todas las esperas usan la señal propia `_tick`: si la escena se
## descarga a mitad de una lección, la corrutina desaparece con el nodo.

signal _tick(delta: float)
signal _physics_tick

const STATS: Dictionary = {
	&"rusher": "res://resources/stats_enemy_rusher.tres",
	&"brawler": "res://resources/stats_enemy_brawler.tres",
}
const GATED: Array[StringName] = [
	&"attack_light", &"attack_heavy", &"interact_pickup", &"dodge", &"dodge_duck", &"sprint", &"takedown", &"throw_weapon",
]
## Segundos antes del impacto en los que se congela la imagen: el puño ya viene, pero aún se puede esquivar
const FREEZE_BEFORE_HIT: float = 0.04
const STRIKE_DISTANCE: float = 1.15
## Junto al monumento, a la luz de una farola: a la vista desde la cámara de entrada
const FIRST_RIVAL_POS: Vector3 = Vector3(3.2, 0.05, 2.4)

@export var plaza_path: NodePath
@export var overlay_path: NodePath

## Lección en curso (la usan las pruebas automáticas)
var lesson: StringName = &"intro"

var _plaza: PlazaAtmosphereBuilder = null
var _overlay: TutorialOverlay = null
var _pc: CombatComponent = null
var _allowed: Array[StringName] = []
var _frozen: bool = false
var _wanted: StringName = &""
var _wanted_pressed: bool = false
var _camera_target: Node3D = null
var _dodges: int = 0
var _dashes: int = 0
var _last_tap_dodge_msec: int = -9999
## Lección de mantener ESPACIO: direcciones ya probadas (W, A, S, D) y si ya ha esquivado un golpe así
var _leaned: Array[bool] = [false, false, false, false]
var _lean_evaded: bool = false
var _hold_blocked: bool = false
var _combo_step: int = 0
var _combo_idle: float = 0.0
## Rivales de camino a la plaza (o que se han salido por una bocacalle): rival -> {speed, fight}
var _incoming: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -100
	_plaza = get_node_or_null(plaza_path) as PlazaAtmosphereBuilder
	_overlay = get_node_or_null(overlay_path) as TutorialOverlay
	super()
	if _player == null or _plaza == null or _overlay == null:
		push_error("TutorialStageManager: faltan nodos de la escena.")
		return
	_pc = _player.combat_component
	_pc.auto_revive_in_practice = true
	_pc.practice_revive_requested.connect(func(_v: Node3D) -> void:
		_overlay.toast("EN UNA PELEA REAL HABRÍAS CAÍDO", "Aquí te levantas y sigues.")
	)
	_pc.hit_received.connect(_on_player_hit)
	_pc.attack_started.connect(_on_player_attack_started)
	_player.dodge_component.dodge_started.connect(_on_player_dodge_started)
	_player.dodge_component.planted_evade_succeeded.connect(_on_player_planted_evade)
	_player.input_gate = _gate_input
	_pc.takedown_locked = true
	_player.dodge_component.floating_prompt.muted = true
	# Junto a una mesa o caja, SHIFT la salta: también vale como salida
	_player.environment_action_performed.connect(func(kind: StringName) -> void:
		if lesson == &"practice" and kind == EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE:
			_dashes += 1
	)
	_run()


func _configure_intro() -> void:
	intro.keep_control = true


func _process(delta: float) -> void:
	_hold_freeze()
	if _camera_target != null and is_instance_valid(_camera_target) and not get_tree().paused:
		_player.aim_camera_at(_camera_target.global_position, 1.0 - exp(-5.0 * delta))
	_tick.emit(delta)


func _physics_process(_delta: float) -> void:
	_hold_freeze()
	_guide_incoming()
	_physics_tick.emit()


## El menú de pausa quita `paused` al cerrarse: si la lección sigue congelada, se vuelve a congelar.
func _hold_freeze() -> void:
	if _frozen and not get_tree().paused:
		get_tree().paused = true


func _input(event: InputEvent) -> void:
	if not _frozen or _wanted == &"" or _overlay.is_menu_open():
		return
	if event.is_action_pressed(_wanted) and not event.is_echo():
		_wanted_pressed = true
		get_viewport().set_input_as_handled()


func _gate_input(event: InputEvent) -> bool:
	if not event.is_pressed():
		return true
	for action: StringName in GATED:
		if event.is_action_pressed(action):
			return _allowed.has(action)
	return true


func _evaluate_escalation_waves() -> void:
	pass


func get_progress_line() -> String:
	return "%d %s" % [_total_defeated, "RIVAL INCAPACITADO" if _total_defeated == 1 else "RIVALES INCAPACITADOS"]


func get_skip_scene() -> String:
	return stage_config.next_stage_scene


func get_clear_texts() -> Dictionary:
	return {
		"kicker": "TUTORIAL COMPLETADO",
		"title": "YA SABES PELEAR",
		"subtitle": "Esquivar, rematar, contraatacar, curarte y moverte. Lo demás se aprende en El Callejón.",
		"next": "IR A EL CALLEJÓN  ▸",
	}


## --- Guion --------------------------------------------------------------------------------------

func _run() -> void:
	# 1. Entra en la plaza con alguien ya esperándole en plano, que echa a correr hacia él en cuanto llega
	lesson = &"dodge"
	var first: EnemyAIController = _spawn(&"rusher", FIRST_RIVAL_POS, 1.0, 1.0)
	CombatDirector.unregister_enemy(first)
	first.rotate_visual_toward(_player.global_position - first.global_position, 1.0)
	if intro != null and intro.is_playing:
		await intro.settling
	_player.set_exploration_mode(false)
	_send(first, 5.6)
	if intro != null and intro.is_playing:
		await intro.finished
	_block_player(true)
	_camera_target = first
	await _strike_until_impact(first)
	await _freeze(&"dodge", ["ESPACIO"], "¡ESQUIVA!", "Pulsa justo antes de que llegue el golpe y tu cuerpo se aparta solo.", true)
	_block_player(false)
	_rearm_threat(first)
	_pc.request_smart_tap_dodge(Vector2.ZERO)
	_allow([])
	await _wait(0.9)
	while _player.dodge_component.counter_ready or not first.combat_component.can_move():
		await _tick

	# Mantener ESPACIO quieto: bloquear, con el mismo rival
	lesson = &"block"
	await _teach_block(first)

	# Mantener ESPACIO e inclinarse, con el mismo rival
	lesson = &"lean"
	await _teach_lean(first)

	# 2. Combo: izquierdo, izquierdo, derecho
	lesson = &"combo"
	await _teach_combo(first)
	_camera_target = null
	_overlay.toast("K.O.", "Dos rápidos y uno fuerte: el golpe fuerte después de un combo es el que tumba.")
	await _wait(2.6)

	# 3. Contra con el entorno
	lesson = &"counter"
	_block_player(true)
	var second: EnemyAIController = _spawn(&"brawler", _nearest_entry(), 2.0, 3.0)
	_send(second, 5.0)
	_player.dodge_component.floating_prompt.muted = false
	_camera_target = second
	await _walk_to_surface()
	await _strike_until_impact(second)
	await _freeze(&"interact_pickup", ["E"], "CONTRAATACA", "Le atrapas el golpe y lo estampas contra lo que haya cerca: mesas, cajas o muros.", true)
	_block_player(false)
	_rearm_threat(second)
	_pc.try_arkham_counter()
	_player.dodge_component.floating_prompt.muted = true
	_allow([])
	await _wait(0.5)
	# Mientras el rival sigue aturdido, sin parar el tiempo; se quita cuando llega el siguiente golpe
	_overlay.toast("ATURDIDO", "Si contraatacas a alguien contra un objeto o un muro, se queda aturdido unos segundos y no puede responder.", 8.0)
	await _wait(0.7)
	while _pc.current_state == CombatEnums.CombatState.COUNTERING:
		await _tick
	second.combat_component.raise_vitals(0.75, 0.6)

	# 4. Golpe que no se puede evitar y explicación de las barras
	lesson = &"bars"
	_block_player(true)
	await _wait_ready(second)
	await _take_mandatory_hit(second)
	_overlay.hide_toast()
	_pc.cap_vitals(0.45, 0.60, 0.55)
	await _wait(0.45)
	_overlay.bars_spotlight = true
	_overlay.highlight_bar(0)
	await _freeze(&"dodge", ["ESPACIO"], "VIDA", "Ese te ha dolido. Si la barra blanca se vacía, caes.")
	_overlay.highlight_bar(1)
	await _freeze(&"dodge", ["ESPACIO"], "ESTAMINA", "Pegar, esquivar y contraatacar te cansa. Sin estamina pegas flojo y lento; se recupera si paras un momento.")
	_overlay.highlight_bar(2)
	await _freeze(&"dodge", ["ESPACIO"], "EQUILIBRIO", "Cada golpe te desestabiliza. Si llega a cero quedas vendido. A tus rivales les pasa lo mismo.")
	_overlay.bars_spotlight = false
	_overlay.highlight_bar(-1)

	# 5. Romperle el equilibrio y rematar para curarse
	lesson = &"finisher"
	_block_player(false)
	await _teach_finisher(second)

	# 6. Dash
	lesson = &"dash"
	_block_player(true)
	var third: EnemyAIController = _spawn(&"brawler", _nearest_entry(), 1.0, 1.4)
	_send(third, 5.0)
	_camera_target = third
	await _strike_until_impact(third)
	await _freeze(&"sprint", ["SHIFT"], "DASH", "Un paso explosivo para salir del golpe. Con W, A, S o D eliges hacia dónde.", true)
	_block_player(false)
	_rearm_threat(third)
	_player.start_combat_dash(_free_side_dir())
	_camera_target = null
	await _wait(0.7)

	# 7. Práctica con gente que va apareciendo
	lesson = &"practice"
	await _practice(third)

	# 8. Pelea final, ya sin ayudas
	lesson = &"final"
	_overlay.toast("AHORA TÚ SOLO", "Vienen dos más, uno detrás de otro. Usa todo lo que has aprendido.")
	await _wait(1.6)
	_pc.raise_vitals(0.8, 1.0)
	for i: int in range(2):
		_send(_spawn(&"rusher" if i == 0 else &"brawler", _plaza.get_entries()[1 + i], 0.7, 0.8), 4.2, true)
		while _count_total_alive_enemies() > 0:
			_pc.raise_vitals(0.0, 0.5)
			await _tick
	await _wait(1.0)
	lesson = &"done"
	_overlay.clear()
	_enter_phase_stage_clear()


func _teach_block(enemy: EnemyAIController) -> void:
	_camera_target = enemy
	_overlay.guide(["ESPACIO"], "CÚBRETE", "Deja ESPACIO pulsado sin moverte: subes la guardia y bloqueas el golpe.")
	await _wait(1.8)
	while not _hold_blocked:
		await _begin_strike(enemy)
		var left: float = 1.4
		while left > 0.0 and not _hold_blocked:
			left -= await _tick
		if not _hold_blocked:
			_pc.raise_vitals(0.9, 1.0)
			_overlay.toast("MANTÉN LA GUARDIA", "Deja ESPACIO pulsado, sin tocar W, A, S ni D, hasta que llegue el golpe.")
			await _wait(1.4)
	_overlay.clear()
	_overlay.toast("BLOQUEADO", "Bloquear te ahorra la mayor parte del daño, pero gasta estamina y equilibrio.")
	await _wait(2.6)
	_pc.raise_vitals(1.0, 1.0)


func _teach_lean(enemy: EnemyAIController) -> void:
	_camera_target = enemy
	_overlay.guide(["ESPACIO", "W", "A", "S", "D"], "ESPACIO + MOVERTE", "Sin soltar ESPACIO, prueba W, A, S y D: te agachas, te vas a los lados o te echas atrás sin mover los pies.")
	var held: Array[float] = [0.0, 0.0, 0.0, 0.0]
	while _leaned.has(false):
		var d: float = await _tick
		var planted: bool = _player.dodge_component.is_planted_stance
		if planted and not get_tree().paused:
			var v: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
			var pushed: Array[bool] = [v.y < -0.5, v.x < -0.5, v.y > 0.5, v.x > 0.5]
			for i: int in range(4):
				held[i] += d if pushed[i] else 0.0
				_leaned[i] = _leaned[i] or held[i] > 0.18
		_overlay.set_guide_done([planted, _leaned[0], _leaned[1], _leaned[2], _leaned[3]])
	await _wait(0.5)
	_overlay.guide(["ESPACIO"], "AHORA CON UN GOLPE", "Va a pegarte. Mantén ESPACIO e inclínate hacia cualquier lado antes de que llegue.")
	await _wait(1.6)
	while not _lean_evaded:
		await _begin_strike(enemy, true)
		var left: float = 1.4
		while left > 0.0 and not _lean_evaded:
			left -= await _tick
		if not _lean_evaded:
			_pc.raise_vitals(0.9, 1.0)
			_overlay.toast("INCLÍNATE ANTES", "Con ESPACIO mantenido, deja pulsada W, A, S o D hasta que pase el golpe.")
			await _wait(1.2)
	_overlay.clear()
	_overlay.toast("BIEN ESQUIVADO", "Un toque de ESPACIO esquiva solo. Mantenerlo te cubre, y si te mueves eliges hacia dónde esquivar.")
	await _wait(2.4)
	_pc.raise_vitals(1.0, 1.0)
	while _player.dodge_component.counter_ready or not enemy.combat_component.can_move():
		await _tick


func _teach_combo(enemy: EnemyAIController) -> void:
	var ec: CombatComponent = enemy.combat_component
	_combo_step = 0
	_overlay.guide(["CLIC IZQ", "CLIC IZQ", "CLIC DER"], "COMBO DE K.O.", "Dos golpes rápidos y remata con uno fuerte, sin pausas.")
	_camera_target = enemy
	while ec.is_alive():
		_allow([&"attack_heavy"] if _combo_step == 2 else ([&"attack_light"] if _combo_step < 2 else []))
		_overlay.set_guide_progress(_combo_step)
		if _combo_step == 2:
			# Que un golpe flojo o mal colocado no deje el K.O. a medias
			ec.cap_vitals(0.40, 1.0, 0.40)
		var d: float = await _tick
		if not get_tree().paused:
			_combo_idle += d
		if _combo_step > 0 and _combo_idle > 1.7 and ec.can_move():
			_combo_step = 0
			ec.raise_vitals(1.0, 1.0)
			_overlay.toast("MÁS SEGUIDO", "Encadena los tres clics sin parar.")
	_allow([])
	_overlay.clear()


func _teach_finisher(enemy: EnemyAIController) -> void:
	var ec: CombatComponent = enemy.combat_component
	_camera_target = null
	_overlay.guide(["CLIC IZQ"], "DEVUÉLVESELA", "Golpéalo hasta romperle el equilibrio.")
	while ec.is_alive():
		_allow([&"attack_light"])
		# Solo puede acabar con el remate: sin vida de menos y con el equilibrio a punto de romperse
		if ec.current_state != CombatEnums.CombatState.STRUCTURE_BROKEN:
			ec.raise_vitals(0.6, 0.0)
			ec.cap_vitals(1.0, 1.0, 0.20)
		await _tick
		if get_tree().paused or not _pc.can_attack():
			continue
		# El remate se abre justo cuando se va a explicar, ni un fotograma antes
		_pc.takedown_locked = false
		if _pc.find_takedown_candidate(Vector3.ZERO) == null:
			_pc.takedown_locked = true
			continue
		enemy.refresh_finisher_prompt()
		_overlay.clear()
		_allow([])
		await _freeze(&"takedown", ["F"], "REMÁTALO Y CÚRATE", "Con el rival roto, el remate lo noquea y te devuelve vida y equilibrio.")
		_overlay.highlight_bar(0)
		_pc.try_takedown(_flat_dir(enemy))
		await _wait(1.0)
		if ec.is_alive():
			_pc.takedown_locked = true
			_overlay.highlight_bar(-1)
			_overlay.guide(["CLIC IZQ"], "OTRA VEZ", "Rómpele el equilibrio y remata.")
	_allow([])
	_pc.takedown_locked = false
	_overlay.toast("TE HAS CURADO", "Cada remate con F recupera vida: es la forma de aguantar una pelea larga.")
	await _wait(3.0)
	_overlay.highlight_bar(-1)


## Pelea real y sencilla: no termina hasta practicar esquive y dash; si se acaban los rivales, llega otro.
func _practice(first: EnemyAIController) -> void:
	_dodges = 0
	_dashes = 0
	_allow(GATED)
	_overlay.mute_hud_keys = false
	_player.dodge_component.floating_prompt.muted = false
	CombatDirector.set_max_tokens(1)
	if first.combat_component.is_alive():
		first.release_scripted()
	_overlay.guide(["ESPACIO", "SHIFT"], "", "Esquiva dos golpes con ESPACIO (un toque, o mantenido e inclinándote) y aléjate dos veces con SHIFT.\nMueve el ratón para tener siempre a tu rival delante.")
	while _dodges < 2 or _dashes < 2:
		_pc.raise_vitals(0.5, 1.0)
		_overlay.set_guide_counts([mini(_dodges, 2), mini(_dashes, 2)], 2)
		if _count_total_alive_enemies() == 0:
			await _wait(0.8)
			_send(_spawn(&"brawler", _nearest_entry(), 1.0, 1.0), 4.2, true)
		await _tick
	_overlay.set_guide_counts([2, 2], 2)
	await _wait(0.8)
	_overlay.guide([], "BIEN", "Ahora acaba con él.")
	while _count_total_alive_enemies() > 0:
		await _tick
	_overlay.clear()
	await _wait(1.0)


## --- Piezas del guion ---------------------------------------------------------------------------

func _wait(seconds: float) -> void:
	var left: float = seconds
	while left > 0.0:
		var d: float = await _tick
		if not get_tree().paused:
			left -= d


## Congela la imagen y espera la tecla. Al volver, el juego ya corre de nuevo.
## `side_view`: la cámara gira alrededor para que se vea el golpe que viene, y vuelve a su sitio al pulsar.
func _freeze(action: StringName, keys: Array[String], title: String, body: String, side_view: bool = false) -> void:
	_frozen = true
	_wanted = &""
	_hold_freeze()
	_overlay.prompt(keys, title, body)
	# Un instante de margen: que una pulsación que ya venía de antes no se salte la explicación
	var yaw: float = _player.camera_pivot.rotation.y
	var swing: float = 0.0
	while swing < 1.0:
		swing = minf(1.0, swing + (await _tick) / 0.32)
		if side_view:
			_player.camera_pivot.rotation.y = yaw + deg_to_rad(58.0) * smoothstep(0.0, 1.0, swing)
	_wanted_pressed = false
	_wanted = action
	while not _wanted_pressed:
		await _tick
	_wanted = &""
	while side_view and swing > 0.0:
		swing = maxf(0.0, swing - (await _tick) * 10.0)
		_player.camera_pivot.rotation.y = yaw + deg_to_rad(58.0) * smoothstep(0.0, 1.0, swing)
	_frozen = false
	_overlay.clear()
	get_tree().paused = false


## El rival se acerca y pega; vuelve cuando el puño está a punto de llegar.
func _strike_until_impact(enemy: EnemyAIController) -> void:
	await _begin_strike(enemy)
	while enemy.combat_component.get_startup_remaining() > FREEZE_BEFORE_HIT:
		await _physics_tick
	# Si algo le cortó el golpe, vuelve a intentarlo
	if enemy.combat_component.get_startup_remaining() < 0.0:
		await _strike_until_impact(enemy)


## `any_side`: recto al centro de la cara, que se esquiva inclinándose hacia cualquier lado.
func _begin_strike(enemy: EnemyAIController, any_side: bool = false) -> void:
	await _wait_ready(enemy)
	var ec: CombatComponent = enemy.combat_component
	var cross: AttackData = ec.current_moveset.get_light_attack(1).duplicate() as AttackData
	cross.startup_time = 0.55
	cross.hp_damage = 10.0
	cross.structure_damage = 14.0
	if any_side:
		cross.attack_height = CombatEnums.AttackHeight.HIGH
		cross.attack_direction = CombatEnums.AttackDirection.CENTER
	var dir: Vector3 = -_flat_dir(enemy)
	enemy.rotate_visual_toward(dir, 1.0)
	while not ec.request_custom_attack(cross, dir, _player):
		await _tick


func _wait_ready(enemy: EnemyAIController) -> void:
	while _flat_distance(enemy) > STRIKE_DISTANCE + 0.22 or not enemy.combat_component.can_move() or enemy.is_recovering_from_knockdown():
		await _tick


func _take_mandatory_hit(enemy: EnemyAIController) -> void:
	var got: Array[bool] = [false]
	var on_hit: Callable = func(_a: Node3D, _d: AttackData, _hp: float, _st: float, _b: bool) -> void: got[0] = true
	_pc.hit_received.connect(on_hit)
	for _try: int in range(3):
		await _begin_strike(enemy)
		var left: float = 1.6
		while left > 0.0 and not got[0]:
			left -= await _tick
		if got[0]:
			break
	_pc.hit_received.disconnect(on_hit)


## Las amenazas caducan en tiempo real: tras congelar hay que volver a anunciar el golpe que está en el aire.
func _rearm_threat(enemy: EnemyAIController) -> void:
	var atk: AttackData = enemy.combat_component.active_attack
	if atk != null:
		_player.dodge_component.register_incoming_attack(enemy, atk, 0.6)


## El personaje camina solo hasta tener a mano algo contra lo que estampar a un rival.
func _walk_to_surface() -> void:
	var best: Node3D = null
	for node: Node in get_tree().get_nodes_in_group(&"env_low_obstacle"):
		var ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(node)
		if ctrl != null and not ctrl.is_broken and (best == null or _flat_distance(node as Node3D) < _flat_distance(best)):
			best = node as Node3D
	var left: float = 3.5
	while best != null and is_instance_valid(best) and left > 0.0 and _flat_distance(best) > 2.0:
		_player.scripted_walk_velocity = _flat_dir(best) * 1.8
		left -= await _tick
	_player.scripted_walk_velocity = Vector3.ZERO


## Manda al rival hacia el jugador entrando por su bocacalle. `fight`: al llegar pelea con su IA normal.
func _send(enemy: EnemyAIController, speed: float, fight: bool = false) -> void:
	_incoming[enemy] = {"speed": speed, "fight": fight}
	enemy.set_scripted_pursuit(_plaza.get_gate_mark(enemy.global_position), 0.4, speed)


func _guide_incoming() -> void:
	for enemy: EnemyAIController in _incoming.keys():
		if not is_instance_valid(enemy) or not enemy.combat_component.is_alive():
			_incoming.erase(enemy)
		elif _plaza.is_inside(enemy.global_position):
			var plan: Dictionary = _incoming[enemy]
			_incoming.erase(enemy)
			if plan["fight"]:
				enemy.release_scripted()
			else:
				enemy.set_scripted_pursuit(_player, STRIKE_DISTANCE, plan["speed"])
	# Las bocacalles no frenan a los rivales: si alguno se sale peleando, vuelve a entrar
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		var e: EnemyAIController = node as EnemyAIController
		if e != null and not e.is_scripted and e.combat_component.can_move() and not _plaza.is_inside(e.global_position) \
				and _plaza.get_gate_mark(e.global_position).global_position.distance_to(e.global_position) < 4.0 \
				and e.global_position.distance_to(_player.global_position) > 1.6:
			_send(e, 3.2, true)


func _spawn(kind: StringName, pos: Vector3, hp_mult: float, structure_mult: float) -> EnemyAIController:
	var stats: CharacterStatsResource = _load_character_stats(STATS[kind], "BRAWLER").duplicate() as CharacterStatsResource
	stats.max_hp *= hp_mult
	stats.max_structure *= structure_mult
	var spawner: EnemySpawner = EnemySpawner.new()
	spawner.spawn_scatter_radius = 0.0
	spawner.require_occlusion = false
	add_child(spawner)
	spawner.global_position = pos
	var enemy: EnemyAIController = spawner.spawn_enemy(stats, _enemies_container, false)
	spawner.queue_free()
	enemy.set_scripted_pursuit(null, STRIKE_DISTANCE, 2.4)
	enemy.combat_component.died.connect(_on_stage_enemy_died)
	return enemy


## Bocacalle más cercana que no quede pegada al jugador.
func _nearest_entry() -> Vector3:
	var best: Vector3 = _plaza.get_entries()[0]
	var best_d: float = INF
	for e: Vector3 in _plaza.get_entries():
		var d: float = e.distance_to(_player.global_position)
		if d > 7.0 and d < best_d:
			best_d = d
			best = e
	return best


func _free_side_dir() -> Vector3:
	var fwd: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, _player.camera_pivot.rotation.y)
	var right: Vector3 = fwd.cross(Vector3.UP)
	return right if bool(_player.dodge_component.sample_spatial_sensors().get("right_clear", true)) else -right


func _block_player(blocked: bool) -> void:
	_player.input_blocked_by_ui = blocked
	_player.scripted_control = blocked
	_player.scripted_walk_velocity = Vector3.ZERO


func _allow(actions: Array) -> void:
	_allowed.assign(actions)


func _flat_dir(node: Node3D) -> Vector3:
	var d: Vector3 = node.global_position - _player.global_position
	d.y = 0.0
	return d.normalized() if d.length_squared() > 0.0001 else Vector3.FORWARD


func _flat_distance(node: Node3D) -> float:
	var d: Vector3 = node.global_position - _player.global_position
	return Vector2(d.x, d.z).length()


## Quien está aprendiendo no puede quedar encadenado: tras cada golpe recibido, los rivales aflojan un momento.
func _on_player_hit(_attacker: Node3D, _attack: AttackData, _hp: float, _st: float, blocked: bool) -> void:
	if lesson == &"block" and blocked:
		_hold_blocked = true
	if lesson not in [&"practice", &"final"]:
		return
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		if node is EnemyAIController:
			CombatDirector.set_enemy_attack_cooldown(node as EnemyAIController, 2.4 if lesson == &"practice" else 1.5)


func _on_player_attack_started(attack: AttackData, _target: Node3D) -> void:
	if lesson != &"combo":
		return
	_combo_idle = 0.0
	if attack.attack_type == CombatEnums.AttackType.HEAVY:
		_combo_step = 3 if _combo_step == 2 else 0
	elif _combo_step < 2:
		_combo_step += 1


## Esquive con ESPACIO mantenido.
func _on_player_planted_evade(_maneuver: CombatEnums.DodgeManeuver, _attacker: Node3D) -> void:
	if not _player.dodge_component.is_planted_stance:
		return
	if lesson == &"lean":
		_lean_evaded = true
	elif lesson == &"practice" and Time.get_ticks_msec() - _last_tap_dodge_msec > 1200:
		_dodges += 1


func _on_player_dodge_started(_maneuver: CombatEnums.DodgeManeuver, had_threat: bool, _threat: Node3D) -> void:
	if lesson != &"practice":
		return
	# El dash avisa por la misma señal y marca su temporizador justo después
	await _tick
	if _player.is_combat_dashing():
		_dashes += 1
	elif had_threat:
		_last_tap_dodge_msec = Time.get_ticks_msec()
		_dodges += 1
