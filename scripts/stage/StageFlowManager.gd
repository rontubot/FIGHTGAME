class_name StageFlowManager
extends Node
## Gestor reutilizable de flujo de escenario en 4 fases (100% Data-Driven vía StageWaveResource / JSON).
## Configurado inicialmente para el Stage 1 ("El Callejón"), listo para cualquier nivel futuro o UGC.

signal phase_changed(old_phase: CombatEnums.StagePhase, new_phase: CombatEnums.StagePhase, banner_text: String)
signal wave_spawned(wave_name: String, spawned_count: int)
signal boss_duel_activated(boss: EnemyAIController, was_provoked_early: bool)
signal stage_completed(stage_id: StringName, next_stage_scene: String)

@export_file("*.json", "*.tres") var stage_config_path: String = "res://data/stages/stage_01_alley.json"
@export var player_path: NodePath
@export var enemies_container_path: NodePath
@export var spawners_container_path: NodePath
@export var ignition_trigger_path: NodePath

var stage_config: StageWaveResource = null
var current_phase: CombatEnums.StagePhase = CombatEnums.StagePhase.EXPLORATION
## Entrada con cámara fija; null si el escenario no la usa
var intro: StageIntro = null

var _player: PlayerController = null
var _enemies_container: Node = null
var _spawners: Dictionary = {}
var _activated_triggers: Dictionary = {}
var _ignition_trigger_node: StageTriggerZone = null
var _ignition_enemies: Array[EnemyAIController] = []
var _spawned_wave_indices: Dictionary = {}
var _wave_spawn_in_progress: bool = false
var _total_defeated: int = 0
var _total_expected: int = 0


func _ready() -> void:
	CombatDirector.reset_encounter()
	stage_config = DataLoader.load_stage_config(stage_config_path)

	_resolve_scene_references()
	_index_spawners()
	_compute_total_expected_enemies()

	CombatDirector.tokens_changed.connect(_on_director_state_changed)

	# Actualizar automáticamente todas las cajas, mesas y obstáculos (`env_low_obstacle`) con físicas y detalle 3D
	InteractiveObstacle.upgrade_scene_obstacles.call_deferred(get_tree())

	# Fase 1: Exploración / Tensión en el callejón
	_enter_phase_exploration()
	if _player != null:
		intro = StageIntro.new()
		add_child(intro)
		_configure_intro()
		intro.begin(_player)


## Para que un escenario ajuste la entrada antes de empezar.
func _configure_intro() -> void:
	pass


func is_intro_playing() -> bool:
	return intro != null and intro.is_playing


func _exit_tree() -> void:
	if CombatDirector != null and CombatDirector.tokens_changed.is_connected(_on_director_state_changed):
		CombatDirector.tokens_changed.disconnect(_on_director_state_changed)


func get_total_defeated() -> int:
	return _total_defeated


func get_total_expected() -> int:
	return _total_expected


## Línea de progreso para el menú de pausa (los stages sin final muestran tiempo y bajas).
func get_progress_line() -> String:
	return "%d / %d" % [_total_defeated, _total_expected]


## Resultado final cuando cae el jugador; vacío = pantalla de derrota normal.
func get_defeat_report() -> Dictionary:
	return {}


## Textos propios para la pantalla de final (`kicker`, `title`, `subtitle`); vacío = "zona despejada".
func get_clear_texts() -> Dictionary:
	return {}


## Escena a la que lleva "saltar" desde la pausa; vacío = este stage no se puede saltar.
func get_skip_scene() -> String:
	return ""


func _enter_phase_exploration() -> void:
	current_phase = CombatEnums.StagePhase.EXPLORATION
	if _player != null:
		_player.set_exploration_mode(true)
		_player.transition_camera_spring(stage_config.exploration_spring_length, 0.35, -10.0)

	# Posicionar a los asaltantes iniciales (en sigilo conversando, o ya cazando si el Stage lo configura)
	_ignition_enemies.clear()
	for entry: Dictionary in stage_config.ignition_spawns:
		var force_alert: bool = stage_config.ignition_already_alert or bool(entry.get("already_knows_target", false))
		var enemy: EnemyAIController = _spawn_from_entry(entry, force_alert)
		if enemy != null:
			_ignition_enemies.append(enemy)
			enemy.player_detected_threat.connect(_on_npc_detected_player)
			enemy.confrontation_started.connect(_on_npc_confrontation_started)

	# Emparejarlos solo si arrancan conversando tranquilos (no cazando al jugador ni patrullando)
	if not stage_config.ignition_already_alert and _ignition_enemies.size() >= 2:
		var has_patrol_0: bool = stage_config.ignition_spawns[0].has("patrol_offsets")
		var has_patrol_1: bool = stage_config.ignition_spawns[1].has("patrol_offsets")
		if not has_patrol_0 and not has_patrol_1:
			_ignition_enemies[0].set_conversation_partner(_ignition_enemies[1])
			_ignition_enemies[1].set_conversation_partner(_ignition_enemies[0])

	var banner: String = stage_config.start_alert_banner
	if banner.is_empty():
		banner = "FASE 1: SIGILO / EXPLORACIÓN — [C] Sigilo | Los NPCs hablan adelante (no te ven aún)"
	phase_changed.emit(
		CombatEnums.StagePhase.EXPLORATION,
		CombatEnums.StagePhase.EXPLORATION,
		banner
	)


func _enter_phase_ignition(detector_enemy: EnemyAIController = null) -> void:
	if current_phase != CombatEnums.StagePhase.EXPLORATION:
		return

	var old_phase: CombatEnums.StagePhase = current_phase
	current_phase = CombatEnums.StagePhase.IGNITION_1V2

	CombatDirector.set_max_tokens(stage_config.ignition_max_tokens)

	if _player != null:
		_player.set_exploration_mode(false)
		_player.transition_camera_spring(
			stage_config.combat_spring_length,
			stage_config.camera_transition_duration,
			-12.0
		)

	_set_interactive_props_highlight(true)

	# Activar a los asaltantes que sigan vivos (el empujón de advertencia ya ocurrió orgánicamente en confrontación)
	for thug: EnemyAIController in _ignition_enemies:
		if not is_instance_valid(thug) or thug.combat_component == null or not thug.combat_component.is_alive():
			continue
		thug.activate_combat(false)

	phase_changed.emit(
		old_phase,
		current_phase,
		"FASE 2: ¡PELEA INICIADA! — ([Espacio+WASD] Guardia Plantada | [E] Llave/Contra)"
	)


func _enter_phase_escalation() -> void:
	if current_phase == CombatEnums.StagePhase.GANG_ESCALATION or current_phase == CombatEnums.StagePhase.STAGE_CLEAR:
		return

	var old_phase: CombatEnums.StagePhase = current_phase
	current_phase = CombatEnums.StagePhase.GANG_ESCALATION
	CombatDirector.set_max_tokens(stage_config.escalation_max_tokens)

	if _player != null:
		_player.set_exploration_mode(false)
		_player.transition_camera_spring(
			stage_config.escalation_spring_length,
			stage_config.camera_transition_duration,
			-14.0
		)

	phase_changed.emit(
		old_phase,
		current_phase,
		"FASE 3: ESCALADA DE BANDA — ¡Llegan los refuerzos!"
	)
	_evaluate_escalation_waves()


func _enter_phase_stage_clear(via_stealth: bool = false) -> void:
	if current_phase == CombatEnums.StagePhase.STAGE_CLEAR:
		return

	var old_phase: CombatEnums.StagePhase = current_phase
	current_phase = CombatEnums.StagePhase.STAGE_CLEAR
	_set_interactive_props_highlight(false)

	# Remate final cinematográfico (breve slow-motion)
	Engine.time_scale = 0.35
	get_tree().create_timer(0.45, true, false, true).timeout.connect(func() -> void:
		Engine.time_scale = 1.0
	)

	if _player != null:
		_player.set_exploration_mode(true)
		_player.transition_camera_spring(stage_config.exploration_spring_length + 0.5, 1.1, -14.0)

	var clear_msg: String = (
		"FASE 4: INFILTRACIÓN SILENCIOSA — %s Completado en Sigilo" % stage_config.stage_name
		if via_stealth
		else "FASE 4: ZONA DESPEJADA — %s Completado" % stage_config.stage_name
	)
	phase_changed.emit(old_phase, current_phase, clear_msg)
	stage_completed.emit(stage_config.stage_id, stage_config.next_stage_scene)


func _evaluate_escalation_waves() -> void:
	if not is_inside_tree() or _wave_spawn_in_progress:
		return
	var alive_total: int = _count_total_alive_enemies()
	var total_waves: int = stage_config.escalation_waves.size()
	if _spawned_wave_indices.size() >= total_waves:
		if alive_total == 0:
			_enter_phase_stage_clear(false)
		return

	var is_open_combat: bool = (
		current_phase == CombatEnums.StagePhase.GANG_ESCALATION
		or CombatDirector.get_active_enemy_count() > 0
	)
	var chosen_idx: int = -1
	var blocked_triggers: Dictionary = {}
	for i: int in range(total_waves):
		if _spawned_wave_indices.has(i):
			continue
		var wave: Dictionary = stage_config.escalation_waves[i]
		var req_trigger: String = str(wave.get("trigger_zone_id", ""))
		var is_combat_only: bool = bool(wave.get("combat_only", false))
		var is_stealth_patrol: bool = bool(wave.get("stealth_patrol", false))
		if is_combat_only and not is_open_combat:
			continue
		if not is_open_combat and not is_stealth_patrol:
			continue
		# Mantener orden secuencial dentro del mismo piso/trigger (incluyendo "" para Stage 1 y Piso 1)
		if blocked_triggers.has(req_trigger):
			continue
		if not req_trigger.is_empty() and not _activated_triggers.has(req_trigger):
			blocked_triggers[req_trigger] = true
			continue
		var threshold: int = int(wave.get("trigger_when_alive_lte", 2))
		if alive_total <= threshold or (is_stealth_patrol and not is_open_combat):
			chosen_idx = i
			break
		blocked_triggers[req_trigger] = true

	if chosen_idx < 0:
		return

	var chosen_wave: Dictionary = stage_config.escalation_waves[chosen_idx]
	_spawned_wave_indices[chosen_idx] = true
	_wave_spawn_in_progress = true
	var spawn_stealth: bool = bool(chosen_wave.get("stealth_patrol", false)) and not is_open_combat
	var delay: float = 0.08 if spawn_stealth else float(chosen_wave.get("delay", 0.6))
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	tree.create_timer(delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_inside_tree():
			return
		await _spawn_wave(chosen_wave, not spawn_stealth)
		if not is_instance_valid(self) or not is_inside_tree():
			return
		_wave_spawn_in_progress = false
		_evaluate_escalation_waves()
	)


func _count_total_alive_enemies() -> int:
	var tree: SceneTree = get_tree()
	if tree == null:
		return 0
	var count: int = 0
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node is FighterBase:
			var f: FighterBase = node as FighterBase
			if is_instance_valid(f) and f.combat_component != null and f.combat_component.is_alive():
				count += 1
	return count


func _spawn_wave(wave: Dictionary, start_active: bool = true) -> void:
	var wave_name: String = str(wave.get("wave_name", "Refuerzos"))
	var raw_spawns: Variant = wave.get("spawns", [])
	var spawned_count: int = 0
	var wave_enemies: Array[EnemyAIController] = []

	if raw_spawns is Array:
		var spawns_arr: Array = raw_spawns as Array
		# Un enemigo por fotograma: montar varios a la vez se nota como un tirón
		for idx: int in range(spawns_arr.size()):
			var item: Variant = spawns_arr[idx]
			if item is Dictionary:
				var entry_dict: Dictionary = item as Dictionary
				var entry_force_alert: bool = start_active or bool(entry_dict.get("already_knows_target", false))
				var spawned: EnemyAIController = _spawn_from_entry(entry_dict, entry_force_alert)
				if spawned != null:
					spawned_count += 1
					wave_enemies.append(spawned)
					if not entry_force_alert:
						spawned.player_detected_threat.connect(_on_npc_detected_player)
						spawned.confrontation_started.connect(_on_npc_confrontation_started)
				if idx + 1 < spawns_arr.size() and is_inside_tree():
					await get_tree().process_frame
					if not is_instance_valid(self) or not is_inside_tree():
						return

	# Si la oleada apareció en patrulla sigilosa y hay pareja sin patrulla, emparejar conversación orgánica
	if not start_active and wave_enemies.size() >= 2 and raw_spawns is Array:
		var s_arr: Array = raw_spawns as Array
		for k: int in range(mini(wave_enemies.size(), s_arr.size())):
			if s_arr[k] is Dictionary:
				var partner_idx: int = int((s_arr[k] as Dictionary).get("partner_index", -1))
				if partner_idx >= 0 and partner_idx < wave_enemies.size() and partner_idx != k:
					wave_enemies[k].set_conversation_partner(wave_enemies[partner_idx])

	wave_spawned.emit(wave_name, spawned_count)
	var wave_banner: String = str(wave.get("banner_text", ""))
	if not wave_banner.is_empty():
		phase_changed.emit(current_phase, current_phase, wave_banner)


func _spawn_from_entry(entry: Dictionary, start_active: bool) -> EnemyAIController:
	var spawner_id: StringName = StringName(str(entry.get("spawner_id", "alley_front")))
	var spawner: EnemySpawner = _spawners.get(spawner_id, null) as EnemySpawner
	if spawner == null and not _spawners.is_empty():
		var first_key: Variant = _spawners.keys()[0]
		spawner = _spawners[first_key] as EnemySpawner

	if spawner == null:
		push_warning("StageFlowManager: No existe EnemySpawner '%s'." % String(spawner_id))
		return null

	# Garantía sistémica de "cero enemigos saliendo de la nada":
	# Si un refuerzo activo fuese a aparecer a plena vista del jugador, elegir automáticamente
	# un punto de aparición alterno que esté físicamente oculto detrás de puerta, muro o escalera.
	if start_active and _player != null and is_instance_valid(_player) and spawner.require_occlusion:
		if not spawner.is_occluded_from_viewer(_player.global_position):
			var alt: EnemySpawner = _find_occluded_fallback_spawner(spawner, entry)
			if alt != null:
				spawner = alt

	var stats_path: String = str(entry.get("stats_path", "res://resources/stats_enemy_brawler.tres"))
	var stats_res: CharacterStatsResource = _load_character_stats(stats_path, str(entry.get("archetype", "BRAWLER")))
	var entry_is_boss: bool = bool(entry.get("is_boss", false))
	var wait_for_henchmen: bool = bool(entry.get("boss_wait_for_henchmen", false))
	var knows_target: bool = bool(entry.get("already_knows_target", false))
	var spawn_active: bool = false if (entry_is_boss and wait_for_henchmen) else (start_active or knows_target)
	var enemy: EnemyAIController = spawner.spawn_enemy(stats_res, _enemies_container, spawn_active, knows_target)
	if enemy != null:
		if enemy.combat_component != null:
			enemy.combat_component.died.connect(_on_stage_enemy_died)
		if entry_is_boss:
			enemy.boss_duel_started.connect(_on_boss_duel_started)
			enemy.configure_as_boss(wait_for_henchmen)
		elif not spawn_active:
			var raw_patrol: Variant = entry.get("patrol_offsets", [])
			if raw_patrol is Array and not (raw_patrol as Array).is_empty():
				var pts: Array[Vector3] = [enemy.global_position]
				for off_v: Variant in (raw_patrol as Array):
					if off_v is Array and (off_v as Array).size() >= 3:
						var oa: Array = off_v as Array
						pts.append(enemy.global_position + Vector3(float(oa[0]), float(oa[1]), float(oa[2])))
				if pts.size() >= 2:
					enemy.set_patrol_route(pts)
	return enemy


func _find_occluded_fallback_spawner(primary: EnemySpawner, entry: Dictionary) -> EnemySpawner:
	if _player == null or not is_instance_valid(_player):
		return null
	var p_pos: Vector3 = _player.global_position
	# 1. Revisar lista explícita `fallback_spawner_ids` en el JSON
	var raw_fb: Variant = entry.get("fallback_spawner_ids", [])
	if raw_fb is Array:
		for fb_v: Variant in (raw_fb as Array):
			var fb_sp: EnemySpawner = _spawners.get(StringName(str(fb_v)), null) as EnemySpawner
			if fb_sp != null and fb_sp != primary and fb_sp.is_occluded_from_viewer(p_pos):
				return fb_sp

	# 2. Fallback automático: spawner oculto más cercano al primario (en el mismo piso o adyacente)
	var best_sp: EnemySpawner = null
	var best_d: float = 18.0
	for sp_v: Variant in _spawners.values():
		var cand: EnemySpawner = sp_v as EnemySpawner
		if cand == null or cand == primary:
			continue
		if absf(cand.global_position.y - primary.global_position.y) > 4.2:
			continue
		if not cand.is_occluded_from_viewer(p_pos):
			continue
		var d: float = cand.global_position.distance_to(primary.global_position)
		if d < best_d:
			best_d = d
			best_sp = cand
	return best_sp


func _load_character_stats(path: String, archetype_str: String) -> CharacterStatsResource:
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		if res is CharacterStatsResource:
			return res as CharacterStatsResource
	var fallback: CharacterStatsResource = CharacterStatsResource.new()
	fallback.archetype = CombatEnums.parse_enemy_archetype(archetype_str)
	fallback.display_name = archetype_str.capitalize()
	return fallback


func _set_interactive_props_highlight(enabled: bool) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if node is ThrowableProp:
			(node as ThrowableProp).set_interactive_highlight(enabled)
	for node: Node in tree.get_nodes_in_group(&"env_weapon"):
		if node is WeaponProp:
			(node as WeaponProp).set_interactive_highlight(enabled)


func _resolve_scene_references() -> void:
	if not player_path.is_empty():
		_player = get_node_or_null(player_path) as PlayerController
	if not enemies_container_path.is_empty():
		_enemies_container = get_node_or_null(enemies_container_path)
	if _enemies_container == null:
		_enemies_container = get_parent()

	if not ignition_trigger_path.is_empty():
		_ignition_trigger_node = get_node_or_null(ignition_trigger_path) as StageTriggerZone

	# Descubrir y conectar automáticamente todos los StageTriggerZone del escenario (pisos, escaleras, salas de jefe)
	var parent_node: Node = get_parent()
	if parent_node != null:
		for child: Node in parent_node.get_children():
			if child is StageTriggerZone:
				var tz: StageTriggerZone = child as StageTriggerZone
				if not tz.player_entered_zone.is_connected(_on_stage_trigger_entered):
					tz.player_entered_zone.connect(_on_stage_trigger_entered)
	if _ignition_trigger_node != null and not _ignition_trigger_node.player_entered_zone.is_connected(_on_stage_trigger_entered):
		_ignition_trigger_node.player_entered_zone.connect(_on_stage_trigger_entered)


func _index_spawners() -> void:
	_spawners.clear()
	var root_search: Node = get_node_or_null(spawners_container_path) if not spawners_container_path.is_empty() else get_parent()
	if root_search == null:
		return
	for child: Node in root_search.get_children():
		if child is EnemySpawner:
			var sp: EnemySpawner = child as EnemySpawner
			_spawners[sp.spawner_id] = sp


func _compute_total_expected_enemies() -> void:
	_total_expected = stage_config.ignition_spawns.size()
	for wave: Dictionary in stage_config.escalation_waves:
		var spawns: Variant = wave.get("spawns", [])
		if spawns is Array:
			_total_expected += (spawns as Array).size()


func _on_stage_trigger_entered(trigger_id: StringName, player_node: PlayerController) -> void:
	var tid: String = String(trigger_id)
	_activated_triggers[tid] = true

	# Zona de Salida Sigilosa opcional: permite completar niveles sin activar combate si lograste pasar en silencio
	if stage_config != null and not stage_config.stealth_exit_trigger_id.is_empty() and tid == stage_config.stealth_exit_trigger_id:
		if CombatDirector.get_active_enemy_count() == 0:
			_enter_phase_stage_clear(true)
			return
		# Si ya hay combate activo, el jugador debe terminar la pelea para despejar la zona
		phase_changed.emit(current_phase, current_phase, "ZONA EN ALERTA — Neutraliza a los atacantes para salir")
		return

	if _ignition_trigger_node != null and _ignition_trigger_node.trigger_id == trigger_id:
		_on_ignition_trigger_entered(trigger_id, player_node)
		return

	# Si el jugador avanza sin ser detectado a una nueva zona cuyas oleadas soportan sigilo, desplegar guardias en patrulla
	if current_phase == CombatEnums.StagePhase.EXPLORATION and CombatDirector.get_active_enemy_count() == 0:
		if _has_stealth_wave_for_trigger(tid):
			_evaluate_escalation_waves()
			return

	# Si el jugador avanza a un nuevo piso / zona con oleada ligada a este trigger, activar escalada y evaluar
	if current_phase == CombatEnums.StagePhase.EXPLORATION or current_phase == CombatEnums.StagePhase.IGNITION_1V2:
		if _has_wave_for_trigger(tid):
			_enter_phase_escalation()
			return
	if current_phase == CombatEnums.StagePhase.GANG_ESCALATION:
		_evaluate_escalation_waves()


func _has_stealth_wave_for_trigger(tid: String) -> bool:
	if stage_config == null:
		return false
	for wave: Dictionary in stage_config.escalation_waves:
		if str(wave.get("trigger_zone_id", "")) == tid and bool(wave.get("stealth_patrol", false)):
			return true
	return false


func _has_wave_for_trigger(tid: String) -> bool:
	if stage_config == null:
		return false
	for wave: Dictionary in stage_config.escalation_waves:
		if str(wave.get("trigger_zone_id", "")) == tid:
			return true
	return false


func _on_boss_duel_started(boss: EnemyAIController, was_provoked_early: bool) -> void:
	boss_duel_activated.emit(boss, was_provoked_early)


func _on_ignition_trigger_entered(_trigger_id: StringName, _player_node: PlayerController) -> void:
	# Ya NO fuerza el combate al cruzar una línea invisible: el combate depende de si los NPCs te ven/oyen
	# o de si decides atacar. Si vas en sigilo, puedes evitar que te detecten y neutralizarlos por la espalda.
	if current_phase == CombatEnums.StagePhase.EXPLORATION:
		phase_changed.emit(
			CombatEnums.StagePhase.EXPLORATION,
			CombatEnums.StagePhase.EXPLORATION,
			"ZONA DE TENSIÓN — [C] Agacharse en Sigilo detrás de cobertura | [F] Noqueo Silencioso o Ataca"
		)


func _on_npc_confrontation_started(_npc: EnemyAIController, warning_line: String) -> void:
	if current_phase == CombatEnums.StagePhase.EXPLORATION:
		phase_changed.emit(
			CombatEnums.StagePhase.EXPLORATION,
			CombatEnums.StagePhase.EXPLORATION,
			"CONFRONTACIÓN: \"%s\" — Retrocede para evitar pelea o responde" % warning_line
		)


func _on_npc_detected_player(detector: EnemyAIController, _player_node: FighterBase) -> void:
	if current_phase == CombatEnums.StagePhase.EXPLORATION:
		_enter_phase_ignition(detector)


func _on_stage_enemy_died(_victim: Node3D) -> void:
	_total_defeated += 1
	if current_phase == CombatEnums.StagePhase.EXPLORATION:
		# Si el jugador neutralizó en sigilo sin levantar alarma, evaluar oleadas sigilosas sin forzar combate abierto
		var has_stealth_routes: bool = not stage_config.stealth_exit_trigger_id.is_empty() or _has_any_stealth_patrol_wave()
		if has_stealth_routes:
			_evaluate_escalation_waves()
			return
		var remaining_ignition: int = 0
		for thug: EnemyAIController in _ignition_enemies:
			if is_instance_valid(thug) and thug.combat_component != null and thug.combat_component.is_alive():
				remaining_ignition += 1
		if remaining_ignition == 0:
			_enter_phase_escalation()
	elif current_phase == CombatEnums.StagePhase.IGNITION_1V2:
		if CombatDirector.get_active_enemy_count() <= 1:
			_enter_phase_escalation()
	elif current_phase == CombatEnums.StagePhase.GANG_ESCALATION:
		_evaluate_escalation_waves()


func _has_any_stealth_patrol_wave() -> bool:
	if stage_config == null:
		return false
	for wave: Dictionary in stage_config.escalation_waves:
		if bool(wave.get("stealth_patrol", false)):
			return true
	return false


func _on_director_state_changed(_active_tokens: int, _max_tokens: int, total_enemies: int) -> void:
	if not is_inside_tree():
		return
	if current_phase == CombatEnums.StagePhase.GANG_ESCALATION and total_enemies == 0:
		if _count_total_alive_enemies() == 0:
			_evaluate_escalation_waves()
