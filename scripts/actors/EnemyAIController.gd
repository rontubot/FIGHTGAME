class_name EnemyAIController
extends FighterBase
## IA modular para NPCs con Detección Simétrica de Amenazas, Conversación Idle y Combate por Tokens.
## - Antes del combate, los NPCs conversan entre sí (`CONVERSING_IDLE`) y NO inician combate si no te ven ni oyen.
## - Detectan al jugador como amenaza real mediante `ThreatPerceptionComponent` (visión con cobertura + oído + sigilo).
## - Pasan por sospecha (`[ ? ]`) antes de alertarse (`[ ! ]`), permitiendo elegir entre sigilo o pelea frontal.

signal player_detected_threat(detector: EnemyAIController, player: FighterBase)
signal confrontation_started(npc: EnemyAIController, warning_line: String)
signal alert_state_changed(enemy: EnemyAIController, new_state: CombatEnums.NPCAlertState)
signal boss_duel_started(boss: EnemyAIController, was_provoked_early: bool)

enum NPCPersonality {
	CAUTIOUS_ANALYST,
	FLANKER,
	BRUISER_INTIMIDATOR,
}

@export var engagement_distance: float = 1.14
@export var separation_radius: float = 1.90
@export var separation_weight: float = 2.85
@export var start_active: bool = true
@export var ally_alert_radius: float = 9.0
@export var is_boss: bool = false

@onready var status_label: Label3D = get_node_or_null("StatusLabel3D") as Label3D

var is_combat_active: bool = false
var is_practice_dummy: bool = false
## Rival guiado por un guion (tutorial): se acerca a `_scripted_target` y espera; quien lleva el guion decide cuándo pega.
var is_scripted: bool = false
var _scripted_target: Node3D = null
var _scripted_distance: float = 1.2
var _scripted_speed: float = 2.4
var is_boss_waiting: bool = false
var alert_state: CombatEnums.NPCAlertState = CombatEnums.NPCAlertState.CONVERSING_IDLE
var awareness: float = 0.0
var conversation_partner: EnemyAIController = null
var personality: NPCPersonality = NPCPersonality.CAUTIOUS_ANALYST

var current_role: CombatEnums.EnemyTacticalRole = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
var assigned_ring_pos: Vector3 = Vector3.ZERO
var target_throwable: ThrowableProp = null

var _attack_cadence_timer: float = 0.0
var _taunt_timer: float = 0.0
var _attacks_performed_with_token: int = 0
var _max_combo_per_token: int = 2
var _talk_offset: float = 0.0
var _last_suspicious_pos: Vector3 = Vector3.ZERO
var _post_home_pos: Vector3 = Vector3.ZERO
var _patrol_points: Array[Vector3] = []
var _patrol_index: int = 0
var _patrol_wait_timer: float = 0.0
var _is_investigating_noise: bool = false
var _investigate_timer: float = 0.0
var _investigate_pause_timer: float = 0.0
var _noise_grunt_cooldown: float = 0.0
var _confront_timer: float = 0.0
var _shove_done: bool = false
var _warning_line: String = ""
var _is_confrontation_lead: bool = false
## Defensa táctica equilibrada de NPCs (bloqueo, esquive y contraataques con cooldowns justos)
var _defense_cooldown: float = 0.0
var _guard_hold_timer: float = 0.0
var _riposte_cooldown: float = 0.0
var _post_getup_recompose_timer: float = 0.0
var _post_getup_recompose_total: float = 1.2
var _consecutive_hits_taken: int = 0
var _hit_chain_reset_timer: float = 0.0
## Personalidad viva y psicología de grupo (análisis, flanqueo, fintas de distancia)
var _orbit_dir: float = 1.0
var _personality_timer: float = 0.0
var _study_pause_timer: float = 0.0
var _feint_phase: float = 0.0
var _feint_cooldown: float = 0.0
## Navegación consciente de paredes, esquinas y puertas (rodear cuartos y nunca atacar a través de muros)
var _wall_slide_sign: float = 1.0
var _wall_slide_lock_timer: float = 0.0
var _stuck_check_timer: float = 0.0
var _stuck_last_pos: Vector3 = Vector3.ZERO
var _active_door_waypoint: Vector3 = Vector3.ZERO
var _has_door_waypoint: bool = false
var _door_nav_refresh_timer: float = 0.0
var _crossing_door: InteractiveDoor = null
var _crossing_stage: int = 0 # 0=libre, 1=entrando al umbral, 2=atravesando hacia salida
var _crossing_entry_pos: Vector3 = Vector3.ZERO
var _crossing_exit_pos: Vector3 = Vector3.ZERO
var _crossing_timer: float = 0.0
var _door_ignore_cooldowns: Dictionary = {}
var _claimed_passage_door: InteractiveDoor = null
var _is_yielding_for_ally: bool = false
var _entry_route: Array[Vector3] = []
var _entry_route_timer: float = 0.0
var _stair_waypoints: Array[Vector3] = []
var _stair_nav_timer: float = 0.0
var _stair_nav_refresh_cd: float = 0.0
var _osc_anchor_pos: Vector3 = Vector3.ZERO
var _osc_timer: float = 0.0
var _osc_moving_time: float = 0.0
## Memoria persistente del jugador y tácticas coordinadas (rodeo sorpresa, distracción, armas y parkour)
var _last_known_player_pos: Vector3 = Vector3.ZERO
var _has_known_player_pos: bool = false
var _player_memory_timer: float = 0.0
var _ally_share_timer: float = 0.0
var _surprise_ambush_cooldown: float = 2.4
var _distract_feint_phase: float = 0.0
var _distract_action_cooldown: float = 1.6
var _wall_interact_cooldown: float = 2.5
var _vault_cooldown: float = 0.0
var _weapon_seek_target: WeaponProp = null
var _weapon_seek_cooldown: float = 1.5
## Sistema de Jefe Adaptativo y Duelo de Honor (espera a que acabes con sus secuaces salvo provocación)
var _boss_anchor_pos: Vector3 = Vector3.ZERO
var _boss_poll_timer: float = 0.0
var _boss_player_hooked: bool = false
var _adapt_light: float = 0.0
var _adapt_heavy: float = 0.0
var _adapt_high: float = 0.0
var _adapt_mid: float = 0.0
var _adapt_guard_pressure: float = 0.0
var _adapt_counter_spam: float = 0.0
var _boss_kick_cooldown: float = 0.0
var _ko_strike_cooldown: float = 1.8
var _finisher_prompt: FloatingDefensePrompt3D = null
var _finisher_prompt_mode: int = 0 # 0=oculto, 1=remate KO [F], 2=sigilo [F]

const BOSS_LOW_BALANCE_THRESHOLD: float = 0.38
const THREAT_LINES: Array[String] = [
	"¿Qué miras? Lárgate de aquí.",
	"Te equivocaste de callejón.",
	"Retrocede antes de que acabe mal.",
]
const SHOVE_LINES: Array[String] = [
	"¡Fuera de aquí!",
	"¡Te avisé, lárgate!",
	"¡No me provoques!",
]


func _ready() -> void:
	actor_group = &"enemies"
	opponent_group = &"player"
	_talk_offset = randf_range(0.0, TAU)
	super._ready()

	_configure_archetype_behavior()
	_assign_living_personality()
	_orbit_dir = 1.0 if randf() < 0.5 else -1.0
	_personality_timer = randf_range(1.6, 3.6)
	_feint_cooldown = randf_range(2.2, 4.5)
	_wall_slide_sign = 1.0 if randf() < 0.5 else -1.0
	_stuck_last_pos = global_position
	_boss_anchor_pos = global_position
	_post_home_pos = global_position
	CombatDirector.tactical_assignment_updated.connect(_on_tactical_assignment_updated)
	CombatDirector.token_granted.connect(_on_token_granted)
	CombatDirector.token_revoked.connect(_on_token_revoked)
	CombatDirector.noise_emitted.connect(_on_world_noise_emitted)

	if combat_component != null:
		combat_component.state_changed.connect(_on_enemy_state_changed)
		combat_component.hit_received.connect(_on_enemy_hit_received)
		combat_component.parry_executed.connect(_on_npc_parry_executed)
		combat_component.hp_changed.connect(func(_c: float, _m: float) -> void: _refresh_debug_label())
		combat_component.structure_changed.connect(func(_c: float, _m: float) -> void: _refresh_debug_label())

	if CombatDirector.player_target != null and CombatDirector.player_target.threat_perception != null:
		CombatDirector.player_target.threat_perception.primary_threat_changed.connect(
			func(_new_threat: Node3D, _info: Dictionary) -> void: _refresh_debug_label()
		)

	if status_label != null:
		status_label.visible = false
	if not is_boss:
		_finisher_prompt = FloatingDefensePrompt3D.new()
		_finisher_prompt.name = "FinisherPrompt3D"
		add_child(_finisher_prompt)
		_finisher_prompt.bind_owner(self)

	if start_active:
		activate_combat()
	else:
		_set_alert_state(CombatEnums.NPCAlertState.CONVERSING_IDLE)
		_refresh_debug_label()


func _exit_tree() -> void:
	if CombatDirector != null:
		if CombatDirector.tactical_assignment_updated.is_connected(_on_tactical_assignment_updated):
			CombatDirector.tactical_assignment_updated.disconnect(_on_tactical_assignment_updated)
		if CombatDirector.token_granted.is_connected(_on_token_granted):
			CombatDirector.token_granted.disconnect(_on_token_granted)
		if CombatDirector.token_revoked.is_connected(_on_token_revoked):
			CombatDirector.token_revoked.disconnect(_on_token_revoked)
		if CombatDirector.noise_emitted.is_connected(_on_world_noise_emitted):
			CombatDirector.noise_emitted.disconnect(_on_world_noise_emitted)
		CombatDirector.unregister_enemy(self)


func set_conversation_partner(partner: EnemyAIController) -> void:
	conversation_partner = partner
	if partner != null and is_instance_valid(partner) and not is_combat_active:
		var look_dir: Vector3 = partner.global_position - global_position
		look_dir.y = 0.0
		if look_dir.length_squared() > 0.01:
			rotate_visual_toward(look_dir, 1.0)


## Asigna una secuencia de puntos de entrada (ej. salir de habitación por puerta, subir escalera o doblar esquina)
## para que el NPC irrumpa fluidamente sin atascarse ni aparecer de la nada.
func set_entry_route(points: Array[Vector3], max_duration: float = 6.5) -> void:
	_entry_route.clear()
	for pt: Vector3 in points:
		_entry_route.append(pt)
	_entry_route_timer = max_duration if not _entry_route.is_empty() else 0.0


## Asigna una ruta de patrulla pre-combate (para niveles con zonas de sigilo táctico).
func set_patrol_route(points: Array[Vector3]) -> void:
	_patrol_points.clear()
	for pt: Vector3 in points:
		_patrol_points.append(pt)
	_patrol_index = 0
	_patrol_wait_timer = randf_range(0.6, 1.8)
	if not _patrol_points.is_empty():
		_post_home_pos = _patrol_points[0]


func _on_world_noise_emitted(
	world_pos: Vector3,
	radius: float,
	loudness: float,
	source_node: Node3D,
	noise_type: StringName
) -> void:
	if is_practice_dummy or is_boss_waiting or is_combat_active:
		return
	if combat_component == null or not combat_component.is_alive() or threat_perception == null:
		return
	if source_node == self:
		return
	if source_node != null and source_node.is_in_group(&"enemies") and noise_type != &"distraction":
		return

	var res: Dictionary = threat_perception.evaluate_noise_event(world_pos, radius, loudness, noise_type)
	if not bool(res.get("heard", false)):
		return

	var gain: float = float(res.get("awareness_gain", 0.0))
	var is_distraction: bool = bool(res.get("is_distraction", false))
	_last_suspicious_pos = world_pos
	if is_distraction:
		awareness = clampf(maxf(awareness + gain * 0.55, 0.42), 0.0, 0.88)
	else:
		awareness = clampf(awareness + gain, 0.0, 1.0)

	if awareness >= 1.0 and not is_distraction:
		_is_investigating_noise = false
		_begin_confrontation(true)
		_notify_partner_confrontation()
		return

	if is_distraction or awareness >= 0.30:
		_is_investigating_noise = true
		_investigate_timer = 5.2 if is_distraction else 3.8
		_investigate_pause_timer = 0.0
		_set_alert_state(CombatEnums.NPCAlertState.SUSPICIOUS)
		if _noise_grunt_cooldown <= 0.0:
			_noise_grunt_cooldown = 2.6
			SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.56, 0.0), -4.0, _voice_pitch_mult * 1.04, 380)
	_refresh_debug_label()


func configure_as_boss(wait_for_henchmen: bool) -> void:
	is_boss = true
	personality = NPCPersonality.BRUISER_INTIMIDATOR
	_max_combo_per_token = 4
	engagement_distance = 1.18
	_boss_anchor_pos = global_position
	_hook_player_observation_for_boss()

	if wait_for_henchmen:
		is_boss_waiting = true
		is_combat_active = false
		is_unaware_for_stealth = false
		awareness = 1.0
		alert_state = CombatEnums.NPCAlertState.CONFRONTING
		if CombatDirector != null:
			CombatDirector.unregister_enemy(self)
		if stickman_animator != null:
			stickman_animator.set_conversation_mode(false, false, _talk_offset)
			stickman_animator.set_confrontation_mode(1)
	else:
		begin_boss_duel(false)


func begin_boss_duel(was_provoked_early: bool) -> void:
	if not is_boss:
		return
	var was_waiting: bool = is_boss_waiting
	is_boss_waiting = false
	_hook_player_observation_for_boss()
	if not is_combat_active:
		activate_combat(was_provoked_early)
	if was_waiting or was_provoked_early:
		SoundManager.play_sfx_3d(&"aggro_charge", global_position + Vector3(0.0, 1.62, 0.0), 2.5, 0.84, 240)
	boss_duel_started.emit(self, was_provoked_early)


func _hook_player_observation_for_boss() -> void:
	if _boss_player_hooked:
		return
	var player: FighterBase = CombatDirector.player_target
	if player != null and is_instance_valid(player) and player.combat_component != null:
		if not player.combat_component.attack_started.is_connected(_on_observed_player_attack):
			player.combat_component.attack_started.connect(_on_observed_player_attack)
		if not player.combat_component.arkham_counter_executed.is_connected(_on_observed_player_counter):
			player.combat_component.arkham_counter_executed.connect(_on_observed_player_counter)
		if not player.combat_component.parry_executed.is_connected(_on_observed_player_parry):
			player.combat_component.parry_executed.connect(_on_observed_player_parry)
		_boss_player_hooked = true


func _on_observed_player_counter(target_node: Node3D, _plan: Dictionary) -> void:
	if not is_boss or combat_component == null or not combat_component.is_alive():
		return
	if target_node == self or (target_node != null and global_position.distance_to(target_node.global_position) < 16.0):
		_adapt_counter_spam = minf(5.0, _adapt_counter_spam + (1.35 if target_node == self else 0.70))


func _on_observed_player_parry(attacker_node: Node3D, _atk: AttackData) -> void:
	if not is_boss or combat_component == null or not combat_component.is_alive():
		return
	if attacker_node == self:
		_adapt_counter_spam = minf(5.0, _adapt_counter_spam + 1.05)


## True cuando el Jefe perdió gran parte de su equilibrio (<= 38%) y sus golpes salen más suaves/lentos,
## momento en el que SÍ se pueden bloquear [Q] para contraatacar o atrapar [E].
func is_boss_low_balance() -> bool:
	if not is_boss or combat_component == null:
		return false
	if combat_component.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
		return true
	var bal_ratio: float = combat_component.current_structure / maxf(1.0, combat_component.max_structure)
	return bal_ratio <= BOSS_LOW_BALANCE_THRESHOLD


## Si el jugador abusa del contraataque [E], el Jefe se adapta y rompe el agarre con un empujón + contragolpe/patada.
func try_break_player_counter(defender: Node3D) -> bool:
	if not is_boss or combat_component == null or not combat_component.is_alive():
		return false
	# Si el Jefe está con poco equilibrio, el jugador se ganó la ventana de contraataque: no puede romperla
	if is_boss_low_balance():
		return false
	if _adapt_counter_spam < 1.75:
		return false
	if combat_component.get_stamina_ratio() < 0.18:
		return false
	if combat_component.current_structure < combat_component.max_structure * 0.24:
		return false

	var break_chance: float = clampf(0.46 + (_adapt_counter_spam - 1.75) * 0.20, 0.46, 0.78)
	if randf() > break_chance:
		return false

	SoundManager.play_sfx_3d(&"aggro_shove", global_position + Vector3(0.0, 1.58, 0.0), 1.5, 0.86, 200)
	combat_component.drain_stamina(8.0)
	combat_component.cancel_attack_by_counter(0.16)
	# Tras zafarse de la llave, castiga con patada rápida o gancho
	if defender != null and is_instance_valid(defender):
		_schedule_npc_riposte(defender, 0.22, true)
	return true


func _on_npc_parry_executed(attacker: Node3D, _attack_data: AttackData) -> void:
	if not is_boss or attacker == null or not is_instance_valid(attacker):
		return
	_guard_hold_timer = 0.0
	_defense_cooldown = randf_range(0.55, 0.95)
	_schedule_npc_riposte(attacker, 0.18, true)


func _on_observed_player_attack(attack_data: AttackData, _target: Node3D) -> void:
	if not is_boss or attack_data == null or combat_component == null or not combat_component.is_alive():
		return
	var player: FighterBase = CombatDirector.player_target
	if player == null or not is_instance_valid(player):
		return
	if global_position.distance_to(player.global_position) > 18.0:
		return
	# El Jefe memoriza patrones repetitivos del jugador tanto mientras observa como durante el duelo
	var weight: float = 0.72 if is_boss_waiting else 1.0
	if attack_data.attack_type == CombatEnums.AttackType.LIGHT:
		_adapt_light = minf(4.5, _adapt_light + 0.85 * weight)
	elif attack_data.attack_type == CombatEnums.AttackType.HEAVY:
		_adapt_heavy = minf(4.5, _adapt_heavy + 1.05 * weight)
	if attack_data.attack_height == CombatEnums.AttackHeight.HIGH:
		_adapt_high = minf(4.5, _adapt_high + 0.85 * weight)
	elif attack_data.attack_height == CombatEnums.AttackHeight.MID:
		_adapt_mid = minf(4.5, _adapt_mid + 0.85 * weight)


func _decay_boss_adaptation(delta: float) -> void:
	# Decaimiento progresivo: si el jugador cambia su estrategia y mezcla golpes, supera la lectura del Jefe
	_adapt_light = maxf(0.0, _adapt_light - 0.14 * delta)
	_adapt_heavy = maxf(0.0, _adapt_heavy - 0.13 * delta)
	_adapt_high = maxf(0.0, _adapt_high - 0.14 * delta)
	_adapt_mid = maxf(0.0, _adapt_mid - 0.14 * delta)
	_adapt_guard_pressure = maxf(0.0, _adapt_guard_pressure - 0.25 * delta)
	_adapt_counter_spam = maxf(0.0, _adapt_counter_spam - 0.11 * delta)
	if _boss_kick_cooldown > 0.0:
		_boss_kick_cooldown = maxf(0.0, _boss_kick_cooldown - delta)


func _count_alive_other_enemies_nearby() -> int:
	var tree: SceneTree = get_tree()
	if tree == null:
		return 0
	var count: int = 0
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is EnemyAIController):
			continue
		var other: EnemyAIController = node as EnemyAIController
		if other.combat_component != null and other.combat_component.is_alive():
			if absf(other.global_position.y - global_position.y) <= 2.4 or other.global_position.distance_to(global_position) <= 18.0:
				count += 1
	return count


func _process_boss_waiting(delta: float) -> void:
	_hook_player_observation_for_boss()
	_decay_boss_adaptation(delta * 0.5)
	var player: FighterBase = CombatDirector.player_target
	if player == null or not is_instance_valid(player):
		drive_planar(Vector3.ZERO, 14.0, delta)
		return

	var to_player: Vector3 = player.global_position - global_position
	var vert_diff: float = absf(to_player.y)
	to_player.y = 0.0
	var dist: float = to_player.length()
	var dir_to_player: Vector3 = to_player / maxf(0.01, dist)
	rotate_visual_toward(dir_to_player, delta * 0.85)
	set_combat_readiness(0.42, 0.32)

	# Caminar lento e intimidante de lado a lado mientras analiza cómo peleas con sus secuaces
	_feint_phase += delta * 1.15
	var right_dir: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x)
	var pace_target: Vector3 = _boss_anchor_pos + right_dir * (sin(_feint_phase) * 1.55)
	var to_pace: Vector3 = pace_target - global_position
	to_pace.y = 0.0
	if to_pace.length() > 0.22:
		var pace_vel: Vector3 = to_pace.normalized() * 0.95
		drive_planar(pace_vel, 8.0, delta)
	else:
		drive_planar(Vector3.ZERO, 10.0, delta)

	# Regla de Duelo de Honor: espera hasta que acabes con todos sus secuaces en el piso,
	# momento en que da un paso adelante y comienza el 1v1 intenso.
	_boss_poll_timer -= delta
	if _boss_poll_timer <= 0.0:
		_boss_poll_timer = 0.28
		if vert_diff < 2.2 and dist <= 15.5 and _count_alive_other_enemies_nearby() == 0:
			begin_boss_duel(false)


func activate_combat(propagate_to_allies: bool = false) -> void:
	if is_practice_dummy:
		return
	if is_combat_active:
		return
	is_combat_active = true
	awareness = 1.0
	_set_alert_state(CombatEnums.NPCAlertState.COMBAT_ALERT)
	if stickman_animator != null:
		stickman_animator.set_conversation_mode(false, false, _talk_offset)
		stickman_animator.set_confrontation_mode(0)
	CombatDirector.register_enemy(self)
	if propagate_to_allies:
		SoundManager.play_sfx_3d(&"aggro_charge", global_position + Vector3(0.0, 1.58, 0.0), 0.5, _voice_pitch_mult, 260)
		_alert_nearby_allies()
	_refresh_debug_label()


## Pone al rival bajo guion: no decide nada por su cuenta, solo persigue a `target` hasta `distance` a `speed` m/s.
func set_scripted_pursuit(target: Node3D, distance: float, speed: float) -> void:
	is_scripted = true
	is_practice_dummy = true
	is_combat_active = false
	is_unaware_for_stealth = false
	_scripted_target = target
	_scripted_distance = distance
	_scripted_speed = speed
	CombatDirector.register_enemy(self)


## Fin del guion: pasa a pelear con su IA normal.
func release_scripted() -> void:
	is_scripted = false
	is_practice_dummy = false
	if stickman_animator != null:
		stickman_animator.set_sprinting(false)
	activate_combat()


func _process_scripted(delta: float) -> void:
	is_combat_active = false
	is_unaware_for_stealth = false
	_vault_cooldown = maxf(0.0, _vault_cooldown - delta)
	_wall_slide_lock_timer = maxf(0.0, _wall_slide_lock_timer - delta)
	_door_nav_refresh_timer = maxf(0.0, _door_nav_refresh_timer - delta)
	_post_getup_recompose_timer = maxf(0.0, _post_getup_recompose_timer - delta)
	if _scripted_target == null or not is_instance_valid(_scripted_target):
		return
	var to_t: Vector3 = _scripted_target.global_position - global_position
	to_t.y = 0.0
	var dist: float = to_t.length()
	var dir: Vector3 = to_t / dist if dist > 0.01 else Vector3.FORWARD
	var running: bool = false
	var vaulting: bool = env_component != null and env_component.is_vaulting
	if combat_component.can_move() and not vaulting:
		var vel: Vector3 = Vector3.ZERO
		var look: Vector3 = dir
		if _post_getup_recompose_timer <= 0.0 and dist > _scripted_distance:
			var nav: Vector3 = _compute_wall_aware_move_dir(_scripted_target.global_position, delta)
			_try_ai_vault_low_obstacle(nav)
			# Frena en el último metro para llegar plantado a distancia de golpeo
			vel = nav * lerpf(minf(_scripted_speed, 1.4), _scripted_speed, clampf((dist - _scripted_distance) / 1.1, 0.0, 1.0))
			if dist > 3.0:
				look = nav
		running = vel.length() > 3.4
		set_combat_readiness(0.35 if running else 1.0, 0.7)
		rotate_visual_toward(look, delta)
		drive_planar(vel, 18.0, delta)
	elif not combat_component.has_active_lunge() and not combat_component.has_active_knockback_or_rebound():
		drive_planar(Vector3.ZERO, 22.0, delta)
	if stickman_animator != null:
		stickman_animator.set_sprinting(running)
	var locked: bool = vaulting or combat_component.current_state in [
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
	]
	if not locked:
		move_and_slide()
	update_locomotion_animation(velocity)
	enforce_fighter_body_separation(delta, 0.88)


func perform_opening_shove(target: Node3D) -> void:
	if target == null or combat_component == null:
		return
	var dir: Vector3 = (target.global_position - global_position)
	dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 0.01 else Vector3.FORWARD
	rotate_visual_toward(dir, 1.0)
	var shove: AttackData = AttackData.new()
	shove.attack_id = &"npc_chest_shove"
	shove.display_name = "Empujón al Pecho"
	shove.animation_state = &"npc_chest_shove"
	shove.attack_type = CombatEnums.AttackType.LIGHT
	shove.attack_height = CombatEnums.AttackHeight.MID
	shove.attack_direction = CombatEnums.AttackDirection.CENTER
	shove.hp_damage = 2.0
	shove.structure_damage = 24.0
	shove.knockback_force = 5.4
	shove.startup_time = 0.44
	shove.active_time = 0.14
	shove.recovery_time = 0.34
	shove.impact_window = 0.42
	shove.magnet_range = 2.2
	shove.range_distance = 1.8
	SoundManager.play_sfx_3d(&"aggro_shove", global_position + Vector3(0.0, 1.58, 0.0), 0.5, _voice_pitch_mult, 220)
	combat_component.request_custom_attack(shove, dir, target)


func _physics_process(delta: float) -> void:
	apply_gravity(delta)

	if combat_component == null or not combat_component.is_alive():
		_release_claimed_passage_door()
		is_unaware_for_stealth = false
		drive_planar(Vector3.ZERO, 14.0, delta)
		move_and_slide()
		return

	if is_scripted:
		_process_scripted(delta)
		return

	if is_practice_dummy:
		is_combat_active = false
		is_unaware_for_stealth = false
		drive_planar(Vector3.ZERO, 12.0, delta)
		var p_ref: FighterBase = CombatDirector.player_target if CombatDirector != null else null
		if p_ref != null and is_instance_valid(p_ref) and combat_component.can_move():
			var to_p: Vector3 = p_ref.global_position - global_position
			to_p.y = 0.0
			if to_p.length_squared() > 0.04:
				rotate_visual_toward(to_p, clampf(delta * 5.0, 0.0, 1.0))
		move_and_slide()
		update_locomotion_animation(velocity)
		return

	# MODO JEFE OBSERVANDO EN DUELO DE HONOR: estudia al jugador y espera hasta que acabe con todos (salvo que lo ataques)
	if is_boss and is_boss_waiting:
		_process_boss_waiting(delta)
		move_and_slide()
		update_locomotion_animation(velocity)
		return

	# MODO PRE-COMBATE: Hablando -> Sospecha -> Confrontación (se acerca, amenaza y empuja antes de pelear)
	if not is_combat_active:
		_process_pre_combat_perception(delta)
		move_and_slide()
		update_locomotion_animation(velocity)
		return

	if CombatDirector.player_target == null:
		return

	if is_boss:
		_hook_player_observation_for_boss()
		_decay_boss_adaptation(delta)
		if CombatDirector.player_target.combat_component != null and CombatDirector.player_target.combat_component.is_guarding():
			_adapt_guard_pressure = minf(3.0, _adapt_guard_pressure + delta * 1.35)

	if _attack_cadence_timer > 0.0:
		_attack_cadence_timer -= delta
	if _post_getup_recompose_timer > 0.0:
		_post_getup_recompose_timer = maxf(0.0, _post_getup_recompose_timer - delta)
	if _defense_cooldown > 0.0:
		_defense_cooldown = maxf(0.0, _defense_cooldown - delta)
	if _riposte_cooldown > 0.0:
		_riposte_cooldown = maxf(0.0, _riposte_cooldown - delta)
	if _feint_cooldown > 0.0:
		_feint_cooldown = maxf(0.0, _feint_cooldown - delta)
	if _study_pause_timer > 0.0:
		_study_pause_timer = maxf(0.0, _study_pause_timer - delta)
	if _ko_strike_cooldown > 0.0:
		_ko_strike_cooldown = maxf(0.0, _ko_strike_cooldown - delta)
	if _wall_slide_lock_timer > 0.0:
		_wall_slide_lock_timer = maxf(0.0, _wall_slide_lock_timer - delta)
	if _door_nav_refresh_timer > 0.0:
		_door_nav_refresh_timer = maxf(0.0, _door_nav_refresh_timer - delta)
	if _stair_nav_refresh_cd > 0.0:
		_stair_nav_refresh_cd = maxf(0.0, _stair_nav_refresh_cd - delta)
	if _surprise_ambush_cooldown > 0.0:
		_surprise_ambush_cooldown = maxf(0.0, _surprise_ambush_cooldown - delta)
	if _distract_action_cooldown > 0.0:
		_distract_action_cooldown = maxf(0.0, _distract_action_cooldown - delta)
	if _wall_interact_cooldown > 0.0:
		_wall_interact_cooldown = maxf(0.0, _wall_interact_cooldown - delta)
	if _vault_cooldown > 0.0:
		_vault_cooldown = maxf(0.0, _vault_cooldown - delta)
	if _weapon_seek_cooldown > 0.0:
		_weapon_seek_cooldown = maxf(0.0, _weapon_seek_cooldown - delta)
	if _player_memory_timer > 0.0:
		_player_memory_timer = maxf(0.0, _player_memory_timer - delta)
	if _ally_share_timer > 0.0:
		_ally_share_timer = maxf(0.0, _ally_share_timer - delta)
	_stuck_check_timer += delta
	if _stuck_check_timer >= 0.85:
		_stuck_check_timer = 0.0
		var moved_sq: float = Vector2(global_position.x - _stuck_last_pos.x, global_position.z - _stuck_last_pos.z).length_squared()
		if moved_sq < 0.08 and Vector2(velocity.x, velocity.z).length_squared() > 0.25:
			_wall_slide_sign = -_wall_slide_sign
			_wall_slide_lock_timer = 1.75
			_door_nav_refresh_timer = 0.0
			_stair_nav_refresh_cd = 0.0
			# Si quedó trabado contra una puerta, empujarla con fuerza para liberar el paso de inmediato
			if _crossing_door != null and is_instance_valid(_crossing_door):
				_crossing_door.npc_open_through(global_position, _crossing_exit_pos, true)
		_stuck_last_pos = global_position

	# Detector anti-oscilación: evita que un NPC camine de un lado a otro sin avanzar frente a barandillas o esquinas
	if Vector2(velocity.x, velocity.z).length_squared() > 0.35:
		_osc_moving_time += delta
	_osc_timer += delta
	if _osc_timer >= 1.45:
		var net_disp_sq: float = Vector2(global_position.x - _osc_anchor_pos.x, global_position.z - _osc_anchor_pos.z).length_squared()
		if _osc_moving_time >= 0.95 and net_disp_sq < 1.10 and combat_component.can_move() and current_role != CombatEnums.EnemyTacticalRole.TAUNT_INTIMIDATE:
			var p_ref: FighterBase = CombatDirector.player_target
			if p_ref != null and is_instance_valid(p_ref):
				var p_dist_flat: float = Vector2(p_ref.global_position.x - global_position.x, p_ref.global_position.z - global_position.z).length()
				if p_dist_flat > 2.35 or absf(p_ref.global_position.y - global_position.y) > 1.15:
					_last_known_player_pos = p_ref.global_position
					_has_known_player_pos = true
					_player_memory_timer = 14.0
					_stair_waypoints.clear()
					_stair_nav_refresh_cd = 0.0
					_door_nav_refresh_timer = 0.0
					_wall_slide_sign = -_wall_slide_sign
					_wall_slide_lock_timer = 2.05
					_orbit_dir = -_orbit_dir
		_osc_anchor_pos = global_position
		_osc_timer = 0.0
		_osc_moving_time = 0.0
	_personality_timer -= delta
	if _personality_timer <= 0.0:
		_personality_timer = randf_range(2.2, 4.4)
		if randf() < 0.62:
			_orbit_dir = -_orbit_dir
		if personality == NPCPersonality.CAUTIOUS_ANALYST and randf() < 0.42:
			_study_pause_timer = randf_range(0.55, 1.15)
	if _hit_chain_reset_timer > 0.0:
		_hit_chain_reset_timer -= delta
		if _hit_chain_reset_timer <= 0.0:
			_consecutive_hits_taken = 0
	if _guard_hold_timer > 0.0:
		_guard_hold_timer -= delta
		if _guard_hold_timer <= 0.0 and combat_component.is_guarding():
			combat_component.set_guarding(false)

	var player: FighterBase = CombatDirector.player_target
	var to_player: Vector3 = player.global_position - global_position
	to_player.y = 0.0
	var dist_to_player: float = to_player.length()
	var dir_to_player: Vector3 = to_player / dist_to_player if dist_to_player > 0.01 else Vector3.FORWARD

	# Memoria táctica persistente (soporta alturas de hasta 5.5m para plataformas/contenedores/balcones)
	if absf(player.global_position.y - global_position.y) <= 5.5 and _has_clear_line_to_point(player.global_position):
		_last_known_player_pos = player.global_position
		_has_known_player_pos = true
		_player_memory_timer = 14.0
		if _ally_share_timer <= 0.0:
			_ally_share_timer = 0.65
			_share_player_sighting_with_allies(player.global_position)
	elif not _has_known_player_pos or _player_memory_timer <= 0.0 or absf(player.global_position.y - global_position.y) > 1.35:
		_last_known_player_pos = player.global_position
		_has_known_player_pos = true
		_player_memory_timer = 12.0
	else:
		var dist_to_mem: float = Vector2(_last_known_player_pos.x - global_position.x, _last_known_player_pos.z - global_position.z).length()
		if dist_to_mem <= 1.25:
			# Llegó al último punto visto pero el jugador se movió: escucha pasos y actualiza rastro real
			_last_known_player_pos = player.global_position
			_player_memory_timer = 12.0

	# Lenguaje corporal real: sube agresividad visible cuando tiene Token de ataque;
	# si acaba de levantarse del suelo, sube la guardia gradualmente mientras se recompone.
	var has_tok: bool = CombatDirector.has_attack_token(self)
	var base_aggr: float = clampf(((stats.aggression_level if stats != null else 1.0) - 0.5) * 0.55, 0.2, 0.9)
	if _post_getup_recompose_timer > 0.0:
		var rec_prog: float = 1.0 - clampf(_post_getup_recompose_timer / maxf(0.25, _post_getup_recompose_total), 0.0, 1.0)
		set_combat_readiness(lerpf(0.45, 1.0, rec_prog), lerpf(0.05, base_aggr * 0.55, rec_prog))
	else:
		set_combat_readiness(1.0, clampf(base_aggr + (0.45 if has_tok else 0.0), 0.25, 1.0))

	if combat_component.is_guarding():
		rotate_visual_toward(dir_to_player, delta)
		drive_planar(Vector3.ZERO, 22.0, delta)
		move_and_slide()
		update_locomotion_animation(velocity)
	elif _post_getup_recompose_timer > 0.0 and combat_component.can_move():
		_process_post_getup_recompose(delta, dir_to_player, dist_to_player)
		update_door_push_interaction(velocity, delta)
		move_and_slide()
		update_locomotion_animation(velocity)
	elif combat_component.can_move():
		if _try_door_slam_ambush(player):
			rotate_visual_toward(dir_to_player, delta)
		elif _process_weapon_scavenge(delta, player):
			pass
		else:
			match current_role:
				CombatEnums.EnemyTacticalRole.ATTACKER:
					_process_attacker_role(delta, player, dir_to_player, dist_to_player)
				CombatEnums.EnemyTacticalRole.FLANK_AMBUSH:
					_process_flank_ambush_role(delta, player, dir_to_player, dist_to_player)
				CombatEnums.EnemyTacticalRole.DISTRACT_FEINT:
					_process_distract_feint_role(delta, player, dir_to_player, dist_to_player)
				CombatEnums.EnemyTacticalRole.SEEK_THROWABLE:
					_process_seek_throwable_role(delta, player, dir_to_player)
				CombatEnums.EnemyTacticalRole.TAUNT_INTIMIDATE:
					_process_taunt_role(delta, dir_to_player)
				_:
					_process_circle_strafe_role(delta, dir_to_player)

		update_door_push_interaction(velocity, delta)
		move_and_slide()
		update_locomotion_animation(velocity)
	elif combat_component.current_state == CombatEnums.CombatState.DODGING:
		# Conservar el desplazamiento ágil lateral/trasero durante esquives del Jefe/NPC
		rotate_visual_toward(dir_to_player, delta)
		drive_planar(Vector3.ZERO, 10.5, delta)
		move_and_slide()
		update_locomotion_animation(velocity)
	elif combat_component.can_stagger_move() and not combat_component.has_active_knockback_or_rebound():
		# Breve tambaleo en el sitio sin alejarse corriendo fuera del alcance de combos del jugador
		var retreat_spd: float = 0.34 if (dist_to_player < 1.05 and combat_component.current_state == CombatEnums.CombatState.STUNNED) else 0.0
		var retreat_dir: Vector3 = -dir_to_player
		drive_planar(Vector3(retreat_dir.x * retreat_spd, 0.0, retreat_dir.z * retreat_spd), 14.0, delta)
		move_and_slide()
		update_locomotion_animation(velocity)
	else:
		if not combat_component.has_active_lunge() and not combat_component.has_active_knockback_or_rebound():
			drive_planar(Vector3.ZERO, 22.0, delta)
		var ai_locked_cin: bool = (env_component != null and env_component.is_vaulting) or combat_component.current_state in [
			CombatEnums.CombatState.TAKEDOWN_ATTACKER,
			CombatEnums.CombatState.TAKEDOWN_VICTIM,
			CombatEnums.CombatState.COUNTERING,
			CombatEnums.CombatState.GRAPPLED_VICTIM,
		]
		if not ai_locked_cin:
			move_and_slide()
		update_locomotion_animation(velocity)

	enforce_fighter_body_separation(delta, 0.88)


func _process_pre_combat_perception(delta: float) -> void:
	if _noise_grunt_cooldown > 0.0:
		_noise_grunt_cooldown = maxf(0.0, _noise_grunt_cooldown - delta)
	var player: FighterBase = CombatDirector.player_target
	if player == null or not is_instance_valid(player) or threat_perception == null:
		set_combat_readiness(0.0, 0.0)
		drive_planar(Vector3.ZERO, 14.0, delta)
		return

	# Si ya está en Confrontación o Advertencia de Empujón, gestionar escalada callejera inteligente
	if alert_state in [CombatEnums.NPCAlertState.CONFRONTING, CombatEnums.NPCAlertState.SHOVE_WARNING]:
		_process_street_confrontation(delta, player)
		return

	var detection: Dictionary = threat_perception.detect_target_presence(player)
	var seen: bool = bool(detection.get("seen", false))
	var heard: bool = bool(detection.get("heard", false))
	var rate: float = float(detection.get("detection_rate", 0.0))

	if seen or heard:
		_last_suspicious_pos = player.global_position
		awareness = clampf(awareness + rate * delta, 0.0, 1.0)
		if heard and awareness >= 0.34:
			_is_investigating_noise = true
			_investigate_timer = maxf(_investigate_timer, 3.6)
	else:
		var decay: float = 0.16 if _is_investigating_noise else 0.38
		awareness = maxf(0.0, awareness - decay * delta)

	if awareness >= 1.0:
		_is_investigating_noise = false
		# Si el jugador fue detectado en una altura o corriendo muy fuerte, confrontar o activar combate según distancia vertical
		if absf(player.global_position.y - global_position.y) > 1.45:
			activate_combat(true)
			player_detected_threat.emit(self, player)
			return
		_begin_confrontation(true)
		_notify_partner_confrontation()
		return

	if awareness >= 0.14 or _is_investigating_noise:
		_set_alert_state(CombatEnums.NPCAlertState.SUSPICIOUS)
		set_combat_readiness(clampf(awareness * 0.42, 0.12, 0.48), 0.0)
		if stickman_animator != null:
			stickman_animator.set_conversation_mode(false, true, _talk_offset)
			stickman_animator.set_confrontation_mode(0)
		if _is_investigating_noise:
			_investigate_timer -= delta
			var to_susp: Vector3 = _last_suspicious_pos - global_position
			to_susp.y = 0.0
			var dist_susp: float = to_susp.length()
			if dist_susp > 1.35 and _investigate_timer > 0.0 and combat_component.can_move():
				var nav_s: Vector3 = _compute_wall_aware_move_dir(_last_suspicious_pos, delta)
				var inv_spd: float = (stats.move_speed if stats != null else 4.0) * 0.46
				rotate_visual_toward(nav_s, delta * 0.75)
				drive_planar(Vector3(nav_s.x * inv_spd, 0.0, nav_s.z * inv_spd), 12.0, delta)
				update_door_push_interaction(velocity, delta)
			else:
				drive_planar(Vector3.ZERO, 14.0, delta)
				_investigate_pause_timer += delta
				# Mirar alrededor buscando el origen del ruido antes de volver al puesto
				var scan_yaw: float = sin(_investigate_pause_timer * 2.2) * 0.65
				if to_susp.length_squared() > 0.02:
					rotate_visual_toward(to_susp.rotated(Vector3.UP, scan_yaw), delta * 0.45)
				if _investigate_pause_timer >= 2.6 or _investigate_timer <= -1.2:
					_is_investigating_noise = false
					_investigate_pause_timer = 0.0
		else:
			drive_planar(Vector3.ZERO, 14.0, delta)
			var look_susp: Vector3 = _last_suspicious_pos - global_position
			look_susp.y = 0.0
			if look_susp.length_squared() > 0.01:
				rotate_visual_toward(look_susp, delta * 0.52)
	else:
		_set_alert_state(CombatEnums.NPCAlertState.CONVERSING_IDLE)
		set_combat_readiness(0.0, 0.0)
		if _patrol_points.size() >= 2 and combat_component.can_move():
			if stickman_animator != null:
				stickman_animator.set_conversation_mode(false, false, _talk_offset)
				stickman_animator.set_confrontation_mode(0)
			if _patrol_wait_timer > 0.0:
				_patrol_wait_timer -= delta
				drive_planar(Vector3.ZERO, 12.0, delta)
			else:
				var wp: Vector3 = _patrol_points[_patrol_index]
				var to_wp: Vector3 = wp - global_position
				to_wp.y = 0.0
				if to_wp.length() <= 0.72:
					_patrol_index = (_patrol_index + 1) % _patrol_points.size()
					_patrol_wait_timer = randf_range(1.4, 2.8)
					drive_planar(Vector3.ZERO, 12.0, delta)
				else:
					var pat_dir: Vector3 = _compute_wall_aware_move_dir(wp, delta)
					var pat_spd: float = (stats.move_speed if stats != null else 4.0) * 0.36
					rotate_visual_toward(pat_dir, delta * 0.55)
					drive_planar(Vector3(pat_dir.x * pat_spd, 0.0, pat_dir.z * pat_spd), 10.0, delta)
					update_door_push_interaction(velocity, delta)
		else:
			drive_planar(Vector3.ZERO, 14.0, delta)
			var has_alive_partner: bool = (
				conversation_partner != null
				and is_instance_valid(conversation_partner)
				and conversation_partner.combat_component != null
				and conversation_partner.combat_component.is_alive()
			)
			if stickman_animator != null:
				stickman_animator.set_conversation_mode(has_alive_partner, false, _talk_offset)
				stickman_animator.set_confrontation_mode(0)
			if has_alive_partner:
				var to_partner: Vector3 = conversation_partner.global_position - global_position
				to_partner.y = 0.0
				if to_partner.length_squared() > 0.01:
					rotate_visual_toward(to_partner, delta * 0.35)

	_refresh_debug_label()


func _begin_confrontation(as_lead: bool) -> void:
	if is_combat_active or alert_state in [CombatEnums.NPCAlertState.CONFRONTING, CombatEnums.NPCAlertState.SHOVE_WARNING]:
		return
	_is_confrontation_lead = as_lead
	_confront_timer = 0.0
	_shove_done = false
	_warning_line = THREAT_LINES[randi() % THREAT_LINES.size()] if as_lead else "Oye, retrocede..."
	_set_alert_state(CombatEnums.NPCAlertState.CONFRONTING)
	if stickman_animator != null:
		stickman_animator.set_conversation_mode(false, false, _talk_offset)
		stickman_animator.set_confrontation_mode(1)
	if as_lead:
		SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), 0.5, _voice_pitch_mult, 320)
		confrontation_started.emit(self, _warning_line)
	_refresh_debug_label()


func _notify_partner_confrontation() -> void:
	if conversation_partner != null and is_instance_valid(conversation_partner):
		if not conversation_partner.is_combat_active and conversation_partner.combat_component != null and conversation_partner.combat_component.is_alive():
			conversation_partner._begin_confrontation(false)


## Escalada callejera inteligente: se acerca, amenaza cara a cara, empuja si no retrocedes,
## desescala si te alejas y solo inicia pelea a puños si insistes en desafiarlo o golpeas.
func _process_street_confrontation(delta: float, player: FighterBase) -> void:
	var to_player: Vector3 = player.global_position - global_position
	to_player.y = 0.0
	var dist: float = to_player.length()
	var dir: Vector3 = to_player / maxf(0.01, dist)
	rotate_visual_toward(dir, delta * 0.9)

	# Si el jugador decide alejarse (> 4.8m), el NPC baja tensión y NO inicia pelea a golpes
	if dist > 4.8:
		_confront_timer = maxf(0.0, _confront_timer - delta * 1.4)
		set_combat_readiness(0.25, 0.0)
		drive_planar(Vector3.ZERO, 14.0, delta)
		if dist > 6.2 and _confront_timer <= 0.05:
			awareness = 0.35
			_shove_done = false
			_set_alert_state(CombatEnums.NPCAlertState.SUSPICIOUS)
			if stickman_animator != null:
				stickman_animator.set_confrontation_mode(0)
		_refresh_debug_label()
		return

	# El instigador se acerca a distancia cara a cara (1.42m); su compañero respalda a 2.55m
	var desired_dist: float = 1.42 if _is_confrontation_lead else 2.55
	var walk_speed: float = (stats.move_speed if stats != null else 4.2) * 0.54
	var has_los_player: bool = _has_clear_line_to_point(player.global_position)
	if combat_component.can_move() and (dist > desired_dist + 0.12 or not has_los_player):
		var nav_dir: Vector3 = _compute_wall_aware_move_dir(player.global_position, delta)
		var move_v: Vector3 = (nav_dir + _compute_separation_vector() * 0.35).normalized() * walk_speed
		drive_planar(move_v, 14.0, delta)
	else:
		drive_planar(Vector3.ZERO, 16.0, delta)

	# Subir tensión solo cuando ya está cerca Y en línea de visión real (no a través de paredes)
	if dist <= 3.1 and has_los_player:
		var crowd_mult: float = 2.0 if dist < 1.15 else 1.0
		_confront_timer += delta * crowd_mult

	if not _is_confrontation_lead:
		set_combat_readiness(0.35, 0.15)
		if stickman_animator != null:
			stickman_animator.set_confrontation_mode(1)
		_refresh_debug_label()
		return

	if alert_state == CombatEnums.NPCAlertState.CONFRONTING:
		set_combat_readiness(0.22, 0.15)
		if stickman_animator != null:
			stickman_animator.set_confrontation_mode(1)
		# Tras amenazar unos segundos (o si te le pegas encima), te da un empujón de advertencia al pecho
		if _confront_timer >= 2.25 and dist <= 1.95 and has_los_player and not _shove_done and combat_component.can_attack():
			_shove_done = true
			_confront_timer = 0.0
			_warning_line = SHOVE_LINES[randi() % SHOVE_LINES.size()]
			_set_alert_state(CombatEnums.NPCAlertState.SHOVE_WARNING)
			if stickman_animator != null:
				stickman_animator.set_confrontation_mode(2)
			perform_opening_shove(player)
	elif alert_state == CombatEnums.NPCAlertState.SHOVE_WARNING:
		set_combat_readiness(0.65, 0.45)
		if stickman_animator != null:
			stickman_animator.set_confrontation_mode(2)
		# Si después del empujón sigues desafiándolo frente a frente, recién ahí estalla la pelea a puños
		if _confront_timer >= 2.15 and dist <= 3.35:
			activate_combat(true)
			player_detected_threat.emit(self, player)
			return

	_refresh_debug_label()


func _set_alert_state(new_state: CombatEnums.NPCAlertState) -> void:
	is_unaware_for_stealth = (new_state == CombatEnums.NPCAlertState.CONVERSING_IDLE or new_state == CombatEnums.NPCAlertState.SUSPICIOUS)
	if alert_state == new_state:
		return
	alert_state = new_state
	alert_state_changed.emit(self, new_state)


func _alert_nearby_allies() -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is EnemyAIController):
			continue
		var ally: EnemyAIController = node as EnemyAIController
		if ally.is_boss_waiting or ally.is_combat_active or ally.combat_component == null or not ally.combat_component.is_alive():
			continue
		if absf(ally.global_position.y - global_position.y) > 2.0:
			continue
		if global_position.distance_to(ally.global_position) <= ally_alert_radius:
			if _has_clear_line_to_point(ally.global_position) or global_position.distance_to(ally.global_position) <= 4.5:
				ally.activate_combat(false)


func _on_enemy_hit_received(attacker: Node3D, attack_data: AttackData, _hp_dmg: float, _st_dmg: float, was_blocked: bool) -> void:
	# Un noqueo sigiloso silencioso neutraliza al NPC sin alertar automáticamente al resto
	if attack_data != null and attack_data.attack_id == &"stealth_silent_ko":
		_set_alert_state(CombatEnums.NPCAlertState.UNCONSCIOUS)
		return
	# Si el jugador ataca al Jefe mientras esperaba su turno de honor, el Jefe entra inmediatamente junto con todos
	if is_boss and is_boss_waiting and attacker is FighterBase:
		begin_boss_duel(true)
		return
	# Si el jugador decide atacar abiertamente a un NPC hablando, se inicia el combate
	if not is_combat_active and attacker is FighterBase:
		activate_combat(true)
		player_detected_threat.emit(self, attacker as FighterBase)
		return

	if was_blocked:
		_consecutive_hits_taken = 0
		_guard_hold_timer = minf(_guard_hold_timer, 0.14 if is_boss else 0.16)
		# Tras bloquear limpiamente un golpe ligero, el NPC/Jefe puede lanzar un contraataque legible
		var can_riposte: bool = (
			_riposte_cooldown <= 0.0
			and combat_component != null
			and combat_component.is_alive()
			and combat_component.get_stamina_ratio() >= (0.20 if is_boss else 0.28)
			and (is_boss or attack_data == null or attack_data.attack_type == CombatEnums.AttackType.LIGHT)
		)
		var riposte_prob: float = 0.56 if is_boss else 0.36
		if can_riposte and randf() < riposte_prob:
			_schedule_npc_riposte(attacker, 0.13 if is_boss else 0.16)
	else:
		_post_getup_recompose_timer = 0.0
		_consecutive_hits_taken += 1
		_hit_chain_reset_timer = 1.65
		if _guard_hold_timer > 0.0:
			_guard_hold_timer = 0.0
			if combat_component != null:
				combat_component.set_guarding(false)


## Reacción defensiva realista cuando el jugador telegrafía un golpe frontal:
## - NPCs comunes: bloqueo/esquive ocasional y lento (nunca parry perfecto).
## - Jefe en buen estado: MAESTRO en PARRY perfecto sincronizado al impacto y ESQUIVES ágiles con contragolpe.
## - Jefe con poco equilibrio: reflejos mermados, vulnerable a ofensiva y a bloqueos/contraataques sobre sus golpes suaves.
func on_incoming_attack_telegraphed(attacker: Node3D, attack_data: AttackData) -> void:
	if not is_combat_active or combat_component == null or not combat_component.is_alive():
		return
	if attacker == null or not is_instance_valid(attacker) or attack_data == null:
		return
	if attack_data.attack_type in [CombatEnums.AttackType.COUNTER, CombatEnums.AttackType.TAKEDOWN, CombatEnums.AttackType.THROW]:
		return
	var boss_low_bal: bool = is_boss_low_balance()
	var boss_healthy: bool = is_boss and not boss_low_bal
	# JEFE EN BUEN ESTADO: puede romper combos del jugador desde STUNNED o RECOVERY a partir del 2º golpe
	# (jamás queda atrapado en stunlock infinito; los NPCs comunes NO tienen combo-breaker de élite).
	var boss_can_combo_break: bool = (
		boss_healthy
		and _consecutive_hits_taken >= 1
		and combat_component.current_state in [
			CombatEnums.CombatState.STUNNED,
			CombatEnums.CombatState.RECOVERY,
			CombatEnums.CombatState.STARTUP,
		]
	)
	if combat_component.is_guarding():
		return
	# Si acaba de levantarse del suelo y sigue reincorporándose, aún no tiene reflejos para esquivar ni contraatacar
	if _post_getup_recompose_timer > 0.25:
		if _defense_cooldown <= 0.0 and combat_component.can_move() and randf() < 0.22:
			_defense_cooldown = 1.6
			_guard_hold_timer = 0.45
			combat_component.set_guarding(true)
		return
	if not boss_can_combo_break:
		if _defense_cooldown > 0.0 or not combat_component.can_move():
			return
	elif _defense_cooldown > 0.0 and _consecutive_hits_taken < 2:
		return
	var min_stam: float = 0.08 if boss_healthy else 0.26
	if combat_component.get_stamina_ratio() < min_stam:
		return
	var bal_ratio: float = combat_component.current_structure / maxf(1.0, combat_component.max_structure)
	if not is_boss and bal_ratio < 0.36:
		return

	# Solo puede defenderse si está mirando hacia el atacante (en combo-break el Jefe gira y lee el ritmo del rival)
	var to_att: Vector3 = attacker.global_position - global_position
	to_att.y = 0.0
	if to_att.length_squared() < 0.01 or to_att.length() > (3.8 if is_boss else 3.1):
		return
	var fwd: Vector3 = -visual_root.global_transform.basis.z if visual_root != null else -global_transform.basis.z
	fwd.y = 0.0
	var min_dot: float = -0.35 if boss_can_combo_break else (0.05 if boss_healthy else 0.30)
	if fwd.normalized().dot(to_att.normalized()) < min_dot:
		return

	var arch: CombatEnums.EnemyArchetype = stats.archetype if stats != null else CombatEnums.EnemyArchetype.BRAWLER
	var spam_bonus: float = 0.14 if _consecutive_hits_taken >= 2 else 0.0

	var parry_chance: float = 0.0
	var dodge_chance: float = 0.12 + spam_bonus * 0.55
	var block_chance: float = 0.20 + spam_bonus * 0.85
	if is_boss:
		if boss_low_bal:
			# Con poco equilibrio el Jefe pierde reflejos de élite: apenas puede defenderse
			parry_chance = 0.0
			dodge_chance = 0.08
			block_chance = 0.12
		else:
			# JEFE EN BUEN ESTADO: maestro en PARRY sincronizado y ESQUIVE ágil, muy por encima de NPCs comunes.
			# Si intentas encadenarle un combo, en el 2º golpe rompe ~78% y en el 3º+ casi garantiza (~95%) Parry o Esquive.
			if _consecutive_hits_taken >= 2:
				parry_chance = 0.49
				dodge_chance = 0.46
				block_chance = 0.0
			elif _consecutive_hits_taken == 1:
				parry_chance = 0.40
				dodge_chance = 0.40
				block_chance = 0.04
			else:
				parry_chance = 0.38
				dodge_chance = 0.40
				block_chance = 0.06
			if attack_data.attack_type == CombatEnums.AttackType.LIGHT:
				if _adapt_light >= 1.2:
					parry_chance += clampf((_adapt_light - 1.0) * 0.10, 0.0, 0.16)
					dodge_chance += clampf((_adapt_light - 1.0) * 0.08, 0.0, 0.12)
			elif attack_data.attack_type == CombatEnums.AttackType.HEAVY:
				dodge_chance += 0.14 + (clampf((_adapt_heavy - 1.0) * 0.12, 0.0, 0.16) if _adapt_heavy >= 1.0 else 0.0)
				parry_chance = maxf(0.26, parry_chance * 0.72)
				block_chance = 0.0
			if attack_data.attack_height == CombatEnums.AttackHeight.HIGH and _adapt_high >= 1.4:
				dodge_chance += 0.08
			elif attack_data.attack_height == CombatEnums.AttackHeight.MID and _adapt_mid >= 1.4:
				parry_chance += 0.08
			var max_cap: float = 0.95 if _consecutive_hits_taken >= 2 else (0.86 if _consecutive_hits_taken == 1 else 0.84)
			var total_elite: float = parry_chance + dodge_chance
			if total_elite > max_cap:
				var scale_f: float = max_cap / total_elite
				parry_chance *= scale_f
				dodge_chance *= scale_f
	else:
		match arch:
			CombatEnums.EnemyArchetype.RUSHER:
				dodge_chance = 0.20 + spam_bonus * 0.75
				block_chance = 0.14 + spam_bonus * 0.45
			CombatEnums.EnemyArchetype.HEAVY_LEADER:
				dodge_chance = 0.06
				block_chance = 0.28 + spam_bonus
		if personality == NPCPersonality.CAUTIOUS_ANALYST:
			block_chance += 0.06
		elif personality == NPCPersonality.FLANKER:
			dodge_chance += 0.05

	# Degradación realista de reflejos/defensa por DOLOR acumulado (cabeza, piernas y brazos)
	var pain_mods: Dictionary = combat_component.get_pain_stat_modifiers()
	var react_m: float = float(pain_mods.get("reaction_mult", 1.0))
	var leg_p: float = float(pain_mods.get("leg_pain", 0.0))
	var arms_p: float = 0.5 * (float(pain_mods.get("arm_l_pain", 0.0)) + float(pain_mods.get("arm_r_pain", 0.0)))
	var boss_pain_resist: float = 0.45 if (is_boss and not boss_low_bal) else 1.0
	parry_chance *= lerpf(1.0, react_m, boss_pain_resist)
	dodge_chance *= lerpf(1.0, react_m * lerpf(1.0, 0.48, clampf((leg_p - 0.35) / 0.65, 0.0, 1.0)), boss_pain_resist)
	block_chance *= lerpf(1.0, lerpf(1.0, 0.56, clampf((arms_p - 0.35) / 0.65, 0.0, 1.0)), boss_pain_resist)

	# Los golpes pesados/guard-break son más difíciles de bloquear de frente;
	# además, un Raw KO (solo clic derecho) es lento y muy telegrafiado -> los rivales lo esquivan mucho mejor,
	# mientras que un Combo KO (L->R, L->L->R, Esquive->R...) llega veloz y sorprende su ritmo!
	var is_raw_ko_in: bool = bool(attack_data.get_meta(&"stationary_ko_strike", false))
	var is_combo_ko_in: bool = bool(attack_data.get_meta(&"is_combo_ko", false))
	var ko_tier_in: int = int(attack_data.get_meta(&"ko_tier", 0))
	var ko_level_chg_in: bool = bool(attack_data.get_meta(&"ko_level_change", false))

	if attack_data.guard_break or attack_data.attack_type == CombatEnums.AttackType.HEAVY:
		block_chance *= 0.35

	if is_raw_ko_in:
		# Raw KO lento y telegrafiado: muy fácil de leer y esquivar para cualquier rival fresco
		if is_boss and not boss_low_bal:
			dodge_chance = minf(0.88, dodge_chance + 0.26)
		elif not is_boss:
			var raw_evade_bonus: float = 0.34
			if arch == CombatEnums.EnemyArchetype.RUSHER:
				raw_evade_bonus = 0.42
			elif arch == CombatEnums.EnemyArchetype.HEAVY_LEADER:
				raw_evade_bonus = 0.20
			dodge_chance = clampf(dodge_chance + raw_evade_bonus * lerpf(1.0, react_m, 0.85), 0.0, 0.72)
			block_chance *= 0.25
	elif is_combo_ko_in:
		# Combinación de Nocaut veloz: sorprende al rival y premia el combo real (aún más con cambio de nivel)
		if not is_boss:
			var combo_evade_scale: float = 0.38 if ko_tier_in <= 1 else 0.20
			if ko_level_chg_in:
				combo_evade_scale *= 0.65
			dodge_chance *= combo_evade_scale
		elif not boss_low_bal and (ko_level_chg_in or ko_tier_in >= 3):
			dodge_chance = maxf(0.18, dodge_chance - 0.12)
			parry_chance = maxf(0.16, parry_chance - 0.10)

	var attacker_startup: float = clampf(attack_data.startup_time, 0.14, 0.72)
	var roll: float = randf()
	if boss_healthy and roll < parry_chance:
		# PARRY ÉLITE SINCRONIZADO AL IMPACTO: calcula el momento exacto del golpe del jugador para desviar con Parry Perfecto
		_defense_cooldown = randf_range(0.36, 0.62)
		_consecutive_hits_taken = 0
		var parry_delay: float = maxf(0.0, attacker_startup - 0.13)
		if parry_delay <= 0.03:
			_execute_boss_timed_parry(attacker, boss_can_combo_break)
		else:
			var tree: SceneTree = get_tree()
			if tree != null:
				tree.create_timer(parry_delay).timeout.connect(func() -> void:
					_execute_boss_timed_parry(attacker, boss_can_combo_break)
				)
	elif roll < parry_chance + dodge_chance and dodge_component != null:
		_defense_cooldown = randf_range(0.40, 0.68) if boss_healthy else (randf_range(1.4, 2.3) if is_raw_ko_in else randf_range(2.6, 4.1))
		_consecutive_hits_taken = 0
		# Sincronizar el esquive con el impacto real (especialmente ante Raw KO lentos de 0.56s+ para esquivar justo al pasar el puño)
		var evade_delay: float = 0.0
		if is_boss:
			evade_delay = maxf(0.0, attacker_startup - 0.11)
		elif is_raw_ko_in or attacker_startup >= 0.40:
			evade_delay = maxf(0.0, attacker_startup - 0.16)
		if evade_delay <= 0.03:
			_execute_ai_timed_evade(attacker, attack_data, boss_can_combo_break)
		else:
			var tree: SceneTree = get_tree()
			if tree != null:
				tree.create_timer(evade_delay).timeout.connect(func() -> void:
					_execute_ai_timed_evade(attacker, attack_data, boss_can_combo_break)
				)
	elif roll < parry_chance + dodge_chance + block_chance and not boss_can_combo_break:
		_defense_cooldown = randf_range(0.95, 1.55) if is_boss else randf_range(2.2, 3.6)
		_guard_hold_timer = randf_range(0.34, 0.52) if is_boss else randf_range(0.58, 0.92)
		combat_component.set_guarding(true)


func _execute_boss_timed_parry(attacker: Node3D, allow_stun_break: bool = false) -> void:
	if not is_instance_valid(self) or not is_instance_valid(attacker) or combat_component == null or not combat_component.is_alive():
		return
	if is_boss_low_balance():
		return
	var att_c: CombatComponent = attacker.get_node_or_null("Components/CombatComponent") as CombatComponent
	if att_c == null or att_c.current_state not in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
		return
	var can_break_now: bool = allow_stun_break and combat_component.current_state in [
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.RECOVERY,
		CombatEnums.CombatState.STARTUP,
	]
	if not combat_component.can_move() and not combat_component.is_guarding() and not can_break_now:
		return
	var to_att: Vector3 = attacker.global_position - global_position
	to_att.y = 0.0
	if to_att.length_squared() > 0.01:
		rotate_visual_toward(to_att.normalized(), 1.0)
	_guard_hold_timer = 0.30
	combat_component.arm_ai_parry(allow_stun_break)


func _execute_ai_timed_evade(attacker: Node3D, attack_data: AttackData, allow_stun_break: bool = false) -> void:
	if not is_instance_valid(self) or not is_instance_valid(attacker) or combat_component == null or not combat_component.is_alive() or dodge_component == null:
		return
	var can_break_now: bool = allow_stun_break and is_boss and not is_boss_low_balance() and combat_component.current_state in [
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.RECOVERY,
		CombatEnums.CombatState.STARTUP,
	]
	if not combat_component.can_move() and not can_break_now:
		return
	var att_c: CombatComponent = attacker.get_node_or_null("Components/CombatComponent") as CombatComponent
	if att_c != null and att_c.current_state not in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
		return
	var clearance: Dictionary = dodge_component.sample_spatial_sensors()
	var maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.DUCK
	var duck_pref: float = 0.72 if (is_boss and _adapt_high >= 1.6) else 0.48
	if attack_data.attack_height == CombatEnums.AttackHeight.HIGH and randf() < duck_pref:
		maneuver = CombatEnums.DodgeManeuver.DUCK
	elif bool(clearance.get("right_clear", true)) and (attack_data.attack_direction == CombatEnums.AttackDirection.LEFT or randf() < 0.5):
		maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
	elif bool(clearance.get("left_clear", true)):
		maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
	elif bool(clearance.get("back_clear", true)):
		maneuver = CombatEnums.DodgeManeuver.STEP_BACK

	combat_component.drain_stamina(4.0 if is_boss else 8.0)
	var evade_dur: float = 0.28 if is_boss else 0.34
	combat_component.enter_evade_state(evade_dur)
	dodge_component.trigger_ai_evade(maneuver, evade_dur, attacker)

	# Impulso atlético real en el Jefe al hacer Slip lateral o Step-Back para salir físicamente del combo
	if is_boss and maneuver != CombatEnums.DodgeManeuver.DUCK:
		var to_att: Vector3 = attacker.global_position - global_position
		to_att.y = 0.0
		var fwd_dir: Vector3 = to_att.normalized() if to_att.length_squared() > 0.01 else Vector3.FORWARD
		var right_dir: Vector3 = Vector3(-fwd_dir.z, 0.0, fwd_dir.x)
		var step_dir: Vector3 = -fwd_dir
		if maneuver == CombatEnums.DodgeManeuver.SLIP_RIGHT:
			step_dir = right_dir
		elif maneuver == CombatEnums.DodgeManeuver.SLIP_LEFT:
			step_dir = -right_dir
		var step_v: Vector3 = _steer_around_walls(step_dir, 0.016) * 4.2
		velocity.x = step_v.x
		velocity.z = step_v.z

	# Tras un esquive limpio, el Jefe castiga rápido con golpe o patada
	var riposte_after_dodge: float = 0.92 if (is_boss and not is_boss_low_balance()) else 0.48
	if _riposte_cooldown <= 0.0 and randf() < riposte_after_dodge:
		_schedule_npc_riposte(attacker, 0.14 if is_boss else 0.24, is_boss and not is_boss_low_balance())


func _schedule_npc_riposte(target: Node3D, delay_sec: float, allow_boss_kick: bool = false) -> void:
	_riposte_cooldown = randf_range(0.85, 1.45) if is_boss else randf_range(3.6, 5.4)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	tree.create_timer(delay_sec).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(target) or combat_component == null or not combat_component.is_alive():
			return
		if combat_component.is_guarding():
			combat_component.set_guarding(false)
		if not combat_component.can_attack():
			return
		var to_t: Vector3 = target.global_position - global_position
		to_t.y = 0.0
		if to_t.length() > 2.45:
			return
		var dir: Vector3 = to_t.normalized() if to_t.length_squared() > 0.01 else Vector3.FORWARD
		rotate_visual_toward(dir, 1.0)
		if is_boss and not is_boss_low_balance() and allow_boss_kick and _boss_kick_cooldown <= 0.0 and randf() < 0.44:
			_execute_boss_kick(dir, target)
		elif randf() < 0.42:
			combat_component.request_heavy_attack(dir)
		else:
			combat_component.request_light_attack(dir)
	)


func is_recovering_from_knockdown() -> bool:
	return _post_getup_recompose_timer > 0.0


## Pausa orgánica de reincorporación tras levantarse de la lona (~0.95-1.55s):
## se orienta hacia ti sin lanzar un golpe instantáneo, recupera aliento, toma un paso prudente atrás si estás pegado
## y vuelve a subir la guardia antes de reintegrarse al combate.
func _process_post_getup_recompose(delta: float, dir_to_player: Vector3, dist_to_player: float) -> void:
	rotate_visual_toward(dir_to_player, delta * 0.62)
	var rec_prog: float = 1.0 - clampf(_post_getup_recompose_timer / maxf(0.25, _post_getup_recompose_total), 0.0, 1.0)
	var desired_vel: Vector3 = Vector3.ZERO
	if rec_prog > 0.28 and dist_to_player < 2.25:
		var tangent: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _orbit_dir
		var raw_step: Vector3 = (-dir_to_player * 0.85 + tangent * 0.42).normalized()
		var steered: Vector3 = _steer_around_walls(raw_step, delta)
		var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
		desired_vel = steered * (0.95 * leg_mult)
	drive_planar(desired_vel, 12.0, delta)


func _process_attacker_role(delta: float, player: FighterBase, dir_to_player: Vector3, dist_to_player: float) -> void:
	var speed_mult: float = (0.72 if is_boss_low_balance() else 1.04) if is_boss else 0.84
	var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
	var stam_mult: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
	var speed: float = (stats.move_speed if stats != null else 4.4) * speed_mult * leg_mult * stam_mult
	var same_floor: bool = absf(player.global_position.y - global_position.y) <= 1.55
	var has_clear_los: bool = same_floor and _has_clear_line_to_point(player.global_position)
	var pursue_pos: Vector3 = player.global_position if (has_clear_los or not _has_known_player_pos) else _last_known_player_pos

	# Si hay una pared o cuarto de por medio, JAMÁS atacar a través del muro: cruzar puerta o rodear hacia la posición conocida
	if not has_clear_los or dist_to_player > engagement_distance:
		var nav_dir: Vector3 = _compute_wall_aware_move_dir(pursue_pos, delta)
		if not _is_yielding_for_ally and has_clear_los and dist_to_player > 1.85 and dist_to_player < 4.4:
			# Posicionamiento inteligente contra paredes/puertas: intenta arrinconar al jugador contra el muro más cercano
			var pin_bias: Vector3 = _compute_wall_pin_strafe(player, dir_to_player)
			if pin_bias.length_squared() > 0.01:
				nav_dir = _steer_around_walls((nav_dir + pin_bias * 0.42).normalized(), delta)
			elif personality == NPCPersonality.FLANKER and dist_to_player > 2.4:
				var tangent: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _orbit_dir
				nav_dir = _steer_around_walls((nav_dir + tangent * 0.34).normalized(), delta)
		if not _is_yielding_for_ally:
			_try_ai_vault_low_obstacle(nav_dir)
			# Si el jugador está subido a una plataforma/caja/contenedor escalable, el NPC también puede trepar para alcanzarlo!
			var dy_p: float = player.global_position.y - global_position.y
			var dist_p_xz: float = Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length()
			if dy_p > 0.65 and dy_p <= 2.95 and dist_p_xz < 3.4 and _vault_cooldown <= 0.0 and env_component != null and not env_component.is_vaulting:
				var ai_cl: Dictionary = env_component.try_platform_mantle(dir_to_player, true)
				if bool(ai_cl.get("climbed", false)):
					_vault_cooldown = 1.65
		var look_dir: Vector3 = dir_to_player if (has_clear_los or _is_yielding_for_ally) else nav_dir
		rotate_visual_toward(look_dir, delta)
		_apply_ally_aware_velocity(nav_dir, speed, 18.0, delta)
	else:
		_is_yielding_for_ally = false
		rotate_visual_toward(dir_to_player, delta)
		var chest_p: float = maxf(combat_component.get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO), combat_component.get_body_part_pain_ratio(CombatEnums.BodyPart.BACK))
		var micro_lat: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * (_orbit_dir * (0.45 if is_boss else 0.28))
		var ally_sep: Vector3 = _compute_separation_vector()
		# Si un aliado está justo en nuestra línea de golpeo, rodearlo lateralmente antes de soltar el puño
		var ally_in_strike_lane: bool = _is_strike_lane_blocked_by_ally(dir_to_player, dist_to_player)
		if ally_in_strike_lane:
			micro_lat = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * (_orbit_dir * 2.1) + ally_sep * 1.15
		else:
			micro_lat += ally_sep * 0.85
		# Si le duele mucho el pecho/torso, se echa un poco hacia atrás protegiendo las costillas mientras recupera aire
		if chest_p >= 0.40 and _attack_cadence_timer > 0.05 and dist_to_player < 2.05:
			micro_lat -= dir_to_player * lerpf(0.45, 1.25, clampf((chest_p - 0.40) / 0.60, 0.0, 1.0))
		if micro_lat.length() > speed * 0.85:
			micro_lat = micro_lat.normalized() * (speed * 0.85)
		drive_planar(micro_lat, 22.0, delta)
		if not ally_in_strike_lane and _attack_cadence_timer <= 0.0 and combat_component.can_attack():
			_execute_archetype_strike(dir_to_player, player)


## Rol táctico FLANK_AMBUSH: rodea rápidamente buscando el punto ciego/espalda del jugador
## (usando esquinas/puertas si hace falta) y lanza ataques sorpresa coordinados cuando te distraen al frente.
func _process_flank_ambush_role(delta: float, player: FighterBase, dir_to_player: Vector3, dist_to_player: float) -> void:
	var has_los: bool = absf(player.global_position.y - global_position.y) <= 1.65 and _has_clear_line_to_point(player.global_position)
	var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
	var stam_mult: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
	var base_speed: float = (stats.move_speed if stats != null else 4.4) * 0.92 * leg_mult * stam_mult

	if not has_los:
		var chase_p: Vector3 = _last_known_player_pos if _has_known_player_pos else player.global_position
		var nav_dir: Vector3 = _compute_wall_aware_move_dir(chase_p, delta)
		if not _is_yielding_for_ally:
			_try_ai_vault_low_obstacle(nav_dir)
			# Si el jugador está subido a una plataforma/caja/contenedor escalable, el NPC también puede trepar para alcanzarlo!
			var dy_p: float = player.global_position.y - global_position.y
			var dist_p_xz: float = Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length()
			if dy_p > 0.65 and dy_p <= 2.95 and dist_p_xz < 3.4 and _vault_cooldown <= 0.0 and env_component != null and not env_component.is_vaulting:
				var ai_cl: Dictionary = env_component.try_platform_mantle(dir_to_player, true)
				if bool(ai_cl.get("climbed", false)):
					_vault_cooldown = 1.65
		rotate_visual_toward(dir_to_player if _is_yielding_for_ally else nav_dir, delta)
		_apply_ally_aware_velocity(nav_dir, base_speed, 16.0, delta)
		return

	var in_blind_spot: bool = player.threat_perception != null and player.threat_perception.is_node_in_blind_spot(self)
	if in_blind_spot and dist_to_player <= 2.15 and _surprise_ambush_cooldown <= 0.0 and combat_component.can_attack() and not _is_strike_lane_blocked_by_ally(dir_to_player, dist_to_player):
		# ATAQUE SORPRESA POR LA ESPALDA: entra rápido cuando estás mirando a otro rival al frente
		rotate_visual_toward(dir_to_player, 1.0)
		_surprise_ambush_cooldown = randf_range(4.2, 6.2)
		SoundManager.play_sfx_3d(&"aggro_charge", global_position + Vector3(0.0, 1.56, 0.0), -0.5, _voice_pitch_mult * 1.04, 380)
		var surprise_heavy: bool = randf() < 0.38
		if surprise_heavy:
			combat_component.request_heavy_attack(dir_to_player, int(CombatEnums.AttackHeight.HIGH), player)
		else:
			combat_component.request_light_attack(dir_to_player, int(CombatEnums.AttackHeight.HIGH), player)
		drive_planar(Vector3.ZERO, 20.0, delta)
		return

	# Si ya está en tu punto ciego pero un poco lejos, acorta rápido hacia tu espalda; si lo miras, rodea en arco amplio
	var target_pt: Vector3 = assigned_ring_pos
	if in_blind_spot and _surprise_ambush_cooldown <= 0.8:
		target_pt = player.global_position - dir_to_player * 1.25
	else:
		var p_fwd: Vector3 = -player.visual_root.global_transform.basis.z if player.visual_root != null else -player.global_transform.basis.z
		p_fwd.y = 0.0
		p_fwd = p_fwd.normalized() if p_fwd.length_squared() > 0.01 else Vector3.FORWARD
		var rear_dir: Vector3 = (-p_fwd * 0.80 + Vector3(-p_fwd.z, 0.0, p_fwd.x) * (_orbit_dir * 0.60)).normalized()
		target_pt = player.global_position + rear_dir * 2.45

	var move_dir: Vector3 = _compute_wall_aware_move_dir(target_pt, delta)
	if not _is_yielding_for_ally:
		_try_ai_vault_low_obstacle(move_dir)
	rotate_visual_toward(dir_to_player if (dist_to_player < 3.6 or _is_yielding_for_ally) else move_dir, delta)
	_apply_ally_aware_velocity(move_dir, base_speed, 16.0, delta)


## Rol táctico DISTRACT_FEINT: se mantiene en tu campo visual frontal haciendo fintas de avance,
## amagues de guardia, provocaciones y golpeando paredes/puertas cercanas para desviar tu atención
## mientras un compañero rodea por tu espalda.
func _process_distract_feint_role(delta: float, player: FighterBase, dir_to_player: Vector3, dist_to_player: float) -> void:
	var has_los: bool = absf(player.global_position.y - global_position.y) <= 1.65 and _has_clear_line_to_point(player.global_position)
	var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
	var stam_mult: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
	var base_speed: float = (stats.move_speed if stats != null else 4.2) * 0.72 * leg_mult * stam_mult

	if not has_los:
		var chase_p: Vector3 = _last_known_player_pos if _has_known_player_pos else player.global_position
		var nav_dir: Vector3 = _compute_wall_aware_move_dir(chase_p, delta)
		rotate_visual_toward(dir_to_player if _is_yielding_for_ally else nav_dir, delta)
		_apply_ally_aware_velocity(nav_dir, base_speed * 1.2, 15.0, delta)
		return

	rotate_visual_toward(dir_to_player, delta)
	_distract_feint_phase += delta * 2.85
	var tangent: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _orbit_dir
	var radial_feint: float = sin(_distract_feint_phase) # Avanza amagando -> retrocede en ritmo provocador

	# Acciones de distracción ambiental: golpear muro/puerta cercana o gritar finta para atraer tu mirada
	if _distract_action_cooldown <= 0.0 and dist_to_player < 5.2:
		_distract_action_cooldown = randf_range(2.6, 4.4)
		var did_env_bang: bool = _try_wall_or_door_distraction_bang()
		if not did_env_bang:
			SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), 0.2, _voice_pitch_mult, 950)
		# Micro-amague defensivo / finta de paso para parecer a punto de atacar
		if randf() < 0.45 and _defense_cooldown <= 0.0:
			_guard_hold_timer = 0.28
			combat_component.set_guarding(true)

	var desired_dist: float = 2.65
	var radial_corr: float = clampf((dist_to_player - desired_dist) * 0.85, -1.0, 1.0)
	var raw_dir: Vector3 = (dir_to_player * (radial_corr + radial_feint * 0.65) + tangent * 0.72)
	if raw_dir.length_squared() < 0.01:
		raw_dir = tangent
	var steered: Vector3 = _steer_around_walls(raw_dir.normalized(), delta)
	_is_yielding_for_ally = false
	_apply_ally_aware_velocity(steered, base_speed, 15.0, delta)


func _process_circle_strafe_role(delta: float, dir_to_player: Vector3) -> void:
	var player: FighterBase = CombatDirector.player_target
	if player == null or not is_instance_valid(player):
		return

	var has_los_player: bool = absf(player.global_position.y - global_position.y) <= 1.6 and _has_clear_line_to_point(player.global_position)
	var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
	var stam_mult: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
	var base_speed: float = (stats.move_speed if stats != null else 4.2) * (0.76 if is_boss else 0.56) * leg_mult * stam_mult

	# Si el NPC está dentro de un cuarto o detrás de una pared sin ver al jugador, primero sale por la puerta / rodea el muro
	if not has_los_player:
		var chase_p: Vector3 = _last_known_player_pos if _has_known_player_pos else player.global_position
		var nav_dir: Vector3 = _compute_wall_aware_move_dir(chase_p, delta)
		if not _is_yielding_for_ally:
			_try_ai_vault_low_obstacle(nav_dir)
			# Si el jugador está subido a una plataforma/caja/contenedor escalable, el NPC también puede trepar para alcanzarlo!
			var dy_p: float = player.global_position.y - global_position.y
			var dist_p_xz: float = Vector2(player.global_position.x - global_position.x, player.global_position.z - global_position.z).length()
			if dy_p > 0.65 and dy_p <= 2.95 and dist_p_xz < 3.4 and _vault_cooldown <= 0.0 and env_component != null and not env_component.is_vaulting:
				var ai_cl: Dictionary = env_component.try_platform_mantle(dir_to_player, true)
				if bool(ai_cl.get("climbed", false)):
					_vault_cooldown = 1.65
		rotate_visual_toward(dir_to_player if _is_yielding_for_ally else nav_dir, delta)
		_apply_ally_aware_velocity(nav_dir, base_speed * 1.25, 15.0, delta)
		return

	rotate_visual_toward(dir_to_player, delta)
	var to_player: Vector3 = player.global_position - global_position
	to_player.y = 0.0
	var dist_player: float = to_player.length()
	var tangent: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x) * _orbit_dir

	# Si un aliado ya está atacando, los demás analizan la pelea y rodean con personalidad real
	var allies_attacking: int = CombatDirector.get_active_token_count()
	var target_point: Vector3 = assigned_ring_pos
	var desired_radius: float = 3.65

	match personality:
		NPCPersonality.CAUTIOUS_ANALYST:
			desired_radius = 4.35 if allies_attacking >= 1 else 3.75
			base_speed *= 0.84
			if _study_pause_timer > 0.0 and dist_player > 2.5:
				var sep_only: Vector3 = _compute_separation_vector()
				drive_planar(Vector3(sep_only.x * 1.1, 0.0, sep_only.z * 1.1), 12.0, delta)
				return
		NPCPersonality.FLANKER:
			desired_radius = 3.45
			base_speed *= 1.12
			var p_fwd: Vector3 = -player.visual_root.global_transform.basis.z if player.visual_root != null else -player.global_transform.basis.z
			p_fwd.y = 0.0
			p_fwd = p_fwd.normalized() if p_fwd.length_squared() > 0.01 else Vector3.FORWARD
			var flank_angle: float = deg_to_rad(118.0) * _orbit_dir
			var flank_dir: Vector3 = p_fwd.rotated(Vector3.UP, flank_angle)
			target_point = player.global_position + flank_dir * desired_radius
		NPCPersonality.BRUISER_INTIMIDATOR:
			desired_radius = 2.95 if not is_boss else 2.55
			base_speed *= 0.96
			if _feint_cooldown <= 0.0 and dist_player < 4.6 and dist_player > 2.1:
				_feint_cooldown = randf_range(3.4, 5.8)
				if randf() < 0.45:
					SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), -2.5, _voice_pitch_mult, 1400)

	# Si el jugador se le acerca demasiado mientras analiza sin token, cede un paso atrás evitando paredes
	if dist_player < 2.05 and not is_boss:
		var raw_evade: Vector3 = (-dir_to_player * 0.85 + tangent * 0.65).normalized()
		var evade_step: Vector3 = _steer_around_walls(raw_evade, delta)
		drive_planar(Vector3(evade_step.x * base_speed * 1.15, 0.0, evade_step.z * base_speed * 1.15), 16.0, delta)
		return

	var to_slot: Vector3 = target_point - global_position
	to_slot.y = 0.0
	var dist_slot: float = to_slot.length()
	_feint_phase += delta * (2.4 if personality == NPCPersonality.FLANKER else 1.55)
	var pulse_radial: float = sin(_feint_phase) * 0.28

	var raw_dir: Vector3 = (
		(to_slot.normalized() + tangent * 0.30 + dir_to_player * pulse_radial).normalized()
		if dist_slot > 0.65 else
		(tangent * 0.68 + dir_to_player * pulse_radial).normalized()
	)
	var steered_dir: Vector3 = _steer_around_walls(raw_dir, delta)
	var speed_scale: float = 1.0 if dist_slot > 0.65 else 0.72
	_is_yielding_for_ally = false
	_apply_ally_aware_velocity(steered_dir, base_speed * speed_scale, 13.0, delta)


func _process_taunt_role(delta: float, dir_to_player: Vector3) -> void:
	var player: FighterBase = CombatDirector.player_target
	if player != null and is_instance_valid(player):
		if absf(player.global_position.y - global_position.y) > 1.55 or not _has_clear_line_to_point(player.global_position):
			_process_circle_strafe_role(delta, dir_to_player)
			return
	rotate_visual_toward(dir_to_player, delta)
	drive_planar(Vector3.ZERO, 14.0, delta)
	_taunt_timer += delta
	if _taunt_timer >= 2.8:
		_taunt_timer = 0.0
		SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), -1.0, _voice_pitch_mult, 1200)


func _process_seek_throwable_role(delta: float, player: FighterBase, dir_to_player: Vector3) -> void:
	if target_throwable == null or not is_instance_valid(target_throwable) or not target_throwable.can_be_thrown():
		current_role = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
		target_throwable = null
		return

	var to_prop: Vector3 = target_throwable.global_position - global_position
	to_prop.y = 0.0
	var dist_prop: float = to_prop.length()
	var speed: float = (stats.move_speed if stats != null else 4.5) * 0.85

	if dist_prop > 1.45:
		var dir_prop: Vector3 = _compute_wall_aware_move_dir(target_throwable.global_position, delta)
		rotate_visual_toward(dir_prop, delta)
		drive_planar(Vector3(dir_prop.x * speed, 0.0, dir_prop.z * speed), 16.0, delta)
	else:
		# No lanzar objetos a través de una pared
		if not _has_clear_line_to_point(player.global_position):
			target_throwable = null
			current_role = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
			return
		rotate_visual_toward(dir_to_player, delta)
		velocity.x = 0.0
		velocity.z = 0.0
		SoundManager.play_sfx_3d(&"whoosh_heavy", global_position + Vector3(0.0, 1.35, 0.0), 0.0, 1.05, 100)
		SoundManager.play_sfx_3d(&"aggro_shove", global_position + Vector3(0.0, 1.58, 0.0), -0.5, _voice_pitch_mult, 260)
		target_throwable.launch_toward(player.global_position, self, 0.88)
		target_throwable = null
		current_role = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE


func _execute_archetype_strike(dir_to_player: Vector3, player: FighterBase = null) -> void:
	var use_heavy: bool = false
	var arch: CombatEnums.EnemyArchetype = stats.archetype if stats != null else CombatEnums.EnemyArchetype.BRAWLER

	var player_wound: float = 0.0
	var player_guarding: bool = false
	var player_ducking: bool = false
	var player_vulnerable: bool = false
	var player_near_env_hazard: bool = false
	if player != null and player.combat_component != null:
		player_wound = player.combat_component.get_wound_difficulty_factor()
		player_guarding = player.combat_component.is_guarding()
		player_vulnerable = player.combat_component.current_state in [
			CombatEnums.CombatState.STUNNED,
			CombatEnums.CombatState.STRUCTURE_BROKEN,
			CombatEnums.CombatState.WALL_SLAMMED,
			CombatEnums.CombatState.COUNTER_WHIFF,
		]
	if player != null and player.dodge_component != null:
		player_ducking = player.dodge_component.current_stance == CombatEnums.Stance.CROUCHED
	if situational_detector != null and player != null:
		var ai_sit: Dictionary = situational_detector.sample_situation(player, velocity, CombatEnums.Stance.STANDING)
		player_near_env_hazard = bool(ai_sit.get("rival_back_against_wall", false)) or bool(ai_sit.get("rival_near_ledge", false))

	# Lectura situacional de altura (adaptativa pero menos frecuente que el jugador para mantener el combate justo)
	var aimed_h: int = -1
	if player_guarding and randf() < (0.58 if is_boss else 0.36):
		aimed_h = int(CombatEnums.AttackHeight.MID)
	elif player_ducking and randf() < (0.50 if is_boss else 0.28):
		aimed_h = int(CombatEnums.AttackHeight.MID)
	elif player_near_env_hazard and randf() < 0.42:
		aimed_h = int(CombatEnums.AttackHeight.HIGH)

	var can_try_ko: bool = (_ko_strike_cooldown <= 0.0)
	var has_combo_setup: bool = (_attacks_performed_with_token >= 1)

	if is_boss:
		var boss_low_bal: bool = is_boss_low_balance()
		# Cuando el Jefe tiene POCO EQUILIBRIO, lanza golpes suaves (sin patadas incontraatacables)
		# que el jugador puede bloquear [Q] para contraatacar o atrapar [E].
		if not boss_low_bal:
			var player_turtling: bool = (_adapt_guard_pressure >= 0.95 or player_guarding)
			var kick_prob: float = 0.32 + player_wound * 0.12
			if player_turtling:
				kick_prob = 0.52 + player_wound * 0.10
			elif _adapt_counter_spam >= 1.2:
				kick_prob = 0.46 + player_wound * 0.10
			var self_leg_p: float = combat_component.get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
			if self_leg_p >= 0.38:
				kick_prob *= lerpf(1.0, 0.32, clampf((self_leg_p - 0.38) / 0.62, 0.0, 1.0))
			if _boss_kick_cooldown <= 0.0 and randf() < kick_prob:
				if _execute_boss_kick(dir_to_player, player):
					_attacks_performed_with_token += 1
					_attack_cadence_timer = randf_range(0.18, 0.32) * lerpf(1.0, 0.80, player_wound)
					if _attacks_performed_with_token >= _max_combo_per_token:
						var tree_k: SceneTree = get_tree()
						if tree_k != null:
							tree_k.create_timer(0.36 * lerpf(1.0, 0.78, player_wound)).timeout.connect(func() -> void:
								if is_instance_valid(self) and CombatDirector.has_attack_token(self):
									CombatDirector.release_attack_token(self, 0.52 * lerpf(1.0, 0.78, player_wound))
							)
					return

			# Jefe lee aperturas para lanzar Golpes de Nocaut (combinación al cierre del combo o contra pared/guardia)
			if can_try_ko:
				if player_vulnerable or player_near_env_hazard or player_turtling:
					use_heavy = randf() < clampf(0.56 + player_wound * 0.10, 0.0, 0.74)
				elif has_combo_setup:
					use_heavy = randf() < clampf(0.44 + player_wound * 0.12, 0.0, 0.64)
				else:
					use_heavy = randf() < clampf(0.18 + player_wound * 0.08, 0.0, 0.34)
		else:
			# Jefe con poco equilibrio: ataque más suave/predecible de puño ligero para que se note la debilidad
			use_heavy = false
	else:
		# NPCs normales también leen el entorno y las combinaciones de nocaut, pero con menor frecuencia que el jugador
		if can_try_ko:
			var situation_bonus: float = 0.0
			if player_near_env_hazard:
				situation_bonus += 0.12
			if player_vulnerable or player_guarding:
				situation_bonus += 0.10
			match arch:
				CombatEnums.EnemyArchetype.HEAVY_LEADER:
					var base_p: float = 0.42 if has_combo_setup else 0.24
					use_heavy = randf() < clampf(base_p + situation_bonus + player_wound * 0.10, 0.0, 0.62)
				CombatEnums.EnemyArchetype.RUSHER:
					var base_p: float = 0.24 if has_combo_setup else 0.10
					use_heavy = randf() < clampf(base_p + situation_bonus * 0.8 + player_wound * 0.08, 0.0, 0.42)
				_:
					var base_p: float = 0.28 if has_combo_setup else 0.14
					use_heavy = randf() < clampf(base_p + situation_bonus + player_wound * 0.10, 0.0, 0.48)

	var started: bool = combat_component.request_heavy_attack(dir_to_player, aimed_h, player) if use_heavy else combat_component.request_light_attack(dir_to_player, aimed_h, player)
	if started:
		if use_heavy:
			if is_boss:
				_ko_strike_cooldown = randf_range(2.2, 3.2)
			elif arch == CombatEnums.EnemyArchetype.HEAVY_LEADER:
				_ko_strike_cooldown = randf_range(2.6, 3.8)
			else:
				_ko_strike_cooldown = randf_range(3.8, 5.4)
			if randf() < 0.72:
				SoundManager.play_sfx_3d(&"aggro_charge", global_position + Vector3(0.0, 1.58, 0.0), -0.5, _voice_pitch_mult, 450)
		_attacks_performed_with_token += 1
		var aggr: float = stats.aggression_level if stats != null else 1.0
		var blood_pressure_mult: float = lerpf(1.0, 0.76, player_wound)
		var self_pain_slow: float = lerpf(1.0, 1.42, combat_component.get_overall_pain_ratio())
		var self_stam_slow: float = lerpf(1.0, 1.55, combat_component.get_stamina_fatigue_factor())
		if is_boss:
			_attack_cadence_timer = (randf_range(0.56, 0.78) if is_boss_low_balance() else randf_range(0.18, 0.32)) * blood_pressure_mult * lerpf(1.0, self_pain_slow * self_stam_slow, 0.55)
		else:
			var base_cadence: float = 0.45 if arch == CombatEnums.EnemyArchetype.RUSHER else 0.72
			_attack_cadence_timer = clampf((base_cadence / maxf(0.6, aggr)) * blood_pressure_mult * self_pain_slow * self_stam_slow, 0.24, 1.75)
		if _attacks_performed_with_token >= _max_combo_per_token:
			var release_delay: float = (0.36 if is_boss else 0.65) * lerpf(1.0, 0.74, player_wound)
			var tree_r: SceneTree = get_tree()
			if tree_r != null:
				tree_r.create_timer(release_delay).timeout.connect(func() -> void:
					if is_instance_valid(self) and CombatDirector.has_attack_token(self):
						CombatDirector.release_attack_token(self, (0.55 if is_boss else -1.0))
				)


func _execute_boss_kick(dir_to_player: Vector3, player: Node3D = null) -> bool:
	if combat_component == null or not combat_component.can_attack():
		return false
	_boss_kick_cooldown = randf_range(1.05, 1.90) if _adapt_counter_spam >= 1.6 else randf_range(2.2, 3.6)
	var is_low_sweep: bool = randf() < 0.48
	var kick: AttackData = AttackData.new()
	if is_low_sweep:
		kick.attack_id = &"boss_low_kick_l"
		kick.display_name = "Patada Baja"
		kick.animation_state = &"boss_low_kick_l"
		kick.hitbox_socket = &"foot_l"
		kick.attack_type = CombatEnums.AttackType.LIGHT
		kick.attack_height = CombatEnums.AttackHeight.LOW
		kick.attack_direction = CombatEnums.AttackDirection.LEFT
		kick.hp_damage = 13.0
		kick.structure_damage = 28.0
		kick.guard_break = false
		kick.uncounterable = true
		kick.knockback_force = 3.8
		kick.startup_time = 0.30
		kick.active_time = 0.16
		kick.recovery_time = 0.24
	else:
		kick.attack_id = &"boss_front_kick_r"
		kick.display_name = "Patada Frontal"
		kick.animation_state = &"boss_front_kick_r"
		kick.hitbox_socket = &"foot_r"
		kick.attack_type = CombatEnums.AttackType.HEAVY
		kick.attack_height = CombatEnums.AttackHeight.MID
		kick.attack_direction = CombatEnums.AttackDirection.CENTER
		kick.hp_damage = 16.0
		kick.structure_damage = 34.0
		kick.guard_break = true
		kick.uncounterable = true
		kick.knockback_force = 6.2
		kick.startup_time = 0.34
		kick.active_time = 0.16
		kick.recovery_time = 0.28
	kick.impact_window = 0.36
	kick.range_distance = 1.65
	kick.magnet_range = 2.6
	SoundManager.play_sfx_3d(&"exert_heavy", global_position + Vector3(0.0, 1.56, 0.0), 1.0, 0.85, 220)
	return combat_component.request_custom_attack(kick, dir_to_player, player)


func _compute_separation_vector() -> Vector3:
	var tree: SceneTree = get_tree()
	if tree == null:
		return Vector3.ZERO
	var push: Vector3 = Vector3.ZERO
	var soft_r: float = maxf(1.55, separation_radius)
	var hard_r: float = 1.30
	var sep_sq: float = soft_r * soft_r
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is FighterBase):
			continue
		var other: FighterBase = node as FighterBase
		if other.combat_component != null and not other.combat_component.is_alive():
			continue
		if absf(other.global_position.y - global_position.y) > 1.75:
			continue
		var diff: Vector3 = global_position - other.global_position
		diff.y = 0.0
		var d_sq: float = diff.length_squared()
		if d_sq > 0.0001 and d_sq < sep_sq:
			var dist: float = sqrt(d_sq)
			var norm: Vector3 = diff / dist
			var soft_w: float = 1.0 - (dist / soft_r)
			if dist < hard_r:
				var hard_w: float = (hard_r - dist) / hard_r
				push += norm * (soft_w + hard_w * hard_w * 2.8)
			else:
				push += norm * soft_w
	return push * separation_weight


## Aplica movimiento respetando estrictamente la proximidad de aliados y la cola 1-a-1 en puertas:
## evita choques de cápsulas, empujones por la espalda y solapamientos de rigs/brazos en combate.
func _apply_ally_aware_velocity(desired_dir: Vector3, target_speed: float, accel: float, delta: float) -> void:
	var sep: Vector3 = _compute_separation_vector()
	if _is_yielding_for_ally:
		# Esperando turno frente a una puerta ocupada por un aliado: mantener distancia limpia sin empujar
		var hold_v: Vector3 = Vector3.ZERO
		if desired_dir.length_squared() > 0.01:
			hold_v += desired_dir.normalized() * (target_speed * 0.45)
		if sep.length_squared() > 0.01:
			hold_v += sep * 0.95
		if hold_v.length() > target_speed * 0.65:
			hold_v = hold_v.normalized() * (target_speed * 0.65)
		drive_planar(hold_v, accel, delta)
		return

	var base_dir: Vector3 = Vector3(desired_dir.x, 0.0, desired_dir.z)
	if base_dir.length_squared() < 0.001:
		var rest_v: Vector3 = sep * 0.80
		if rest_v.length() > target_speed * 0.70:
			rest_v = rest_v.normalized() * (target_speed * 0.70)
		drive_planar(rest_v, accel, delta)
		return
	base_dir = base_dir.normalized()

	# Si tenemos reserva exclusiva cruzando activamente el umbral de una puerta, priorizar el eje limpio del marco
	var inside_claimed_door: bool = false
	if _claimed_passage_door != null and is_instance_valid(_claimed_passage_door):
		var d_door: float = Vector2(_claimed_passage_door.global_position.x - global_position.x, _claimed_passage_door.global_position.z - global_position.z).length()
		inside_claimed_door = (d_door <= 1.15)

	# Esquive predictivo de aliados justo delante en nuestra trayectoria (evita chocar por la espalda en pasillos y combate)
	var sidestep: Vector3 = Vector3.ZERO
	var speed_brake: float = 1.0
	if not inside_claimed_door:
		var tree: SceneTree = get_tree()
		if tree != null:
			var right_v: Vector3 = Vector3(-base_dir.z, 0.0, base_dir.x)
			for node: Node in tree.get_nodes_in_group(&"enemies"):
				if node == self or not (node is FighterBase):
					continue
				var ally: FighterBase = node as FighterBase
				if ally.combat_component != null and not ally.combat_component.is_alive():
					continue
				if absf(ally.global_position.y - global_position.y) > 1.65:
					continue
				var to_ally: Vector3 = ally.global_position - global_position
				to_ally.y = 0.0
				var d_a: float = to_ally.length()
				if d_a < 0.05 or d_a > 1.80:
					continue
				var fwd_proj: float = (to_ally / d_a).dot(base_dir)
				if fwd_proj > 0.42:
					var lat_proj: float = to_ally.dot(right_v)
					var pass_sign: float = -1.0 if lat_proj >= 0.0 else 1.0
					var urgency: float = clampf((1.80 - d_a) / 0.75, 0.0, 1.0)
					sidestep += right_v * (pass_sign * urgency * 1.15)
					if d_a < 1.38:
						speed_brake = minf(speed_brake, clampf((d_a - 0.92) / 0.46, 0.12, 1.0))

	var sep_w: float = 0.25 if inside_claimed_door else 0.92
	var combined: Vector3 = base_dir * speed_brake + sidestep + sep * sep_w
	if combined.length_squared() < 0.001:
		drive_planar(Vector3.ZERO, accel, delta)
		return
	var final_spd: float = target_speed * clampf(combined.length(), 0.25, 1.08)
	var final_v: Vector3 = combined.normalized() * final_spd
	drive_planar(final_v, accel, delta)


## Verifica si un aliado vivo bloquea nuestra línea inmediata de golpeo hacia el jugador (evita pegar atravesando compañeros).
func _is_strike_lane_blocked_by_ally(dir_to_player: Vector3, dist_to_player: float) -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	var fwd: Vector3 = Vector3(dir_to_player.x, 0.0, dir_to_player.z).normalized()
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is FighterBase):
			continue
		var ally: FighterBase = node as FighterBase
		if ally.combat_component != null and not ally.combat_component.is_alive():
			continue
		if absf(ally.global_position.y - global_position.y) > 1.55:
			continue
		var to_a: Vector3 = ally.global_position - global_position
		to_a.y = 0.0
		var d_a: float = to_a.length()
		if d_a < 0.05 or d_a > minf(dist_to_player + 0.20, 1.42):
			continue
		var along: float = to_a.dot(fwd)
		if along > 0.10 and along < dist_to_player + 0.10:
			var perp_sq: float = maxf(0.0, d_a * d_a - along * along)
			if perp_sq < 0.78 * 0.78:
				return true
	return false


func _release_claimed_passage_door() -> void:
	if _claimed_passage_door != null:
		if is_instance_valid(_claimed_passage_door):
			_claimed_passage_door.release_passage(self)
		_claimed_passage_door = null


## Busca si existe una puerta física cercana justo en el tramo hacia `next_wp` para aplicar cola 1-a-1.
func _find_nearby_door_on_path(next_wp: Vector3, max_dist: float = 2.45) -> InteractiveDoor:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best_door: InteractiveDoor = null
	var best_d: float = max_dist
	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if not (node is InteractiveDoor):
			continue
		var door: InteractiveDoor = node as InteractiveDoor
		if absf(door.global_position.y - global_position.y) > 1.65:
			continue
		var d_self: float = Vector2(door.global_position.x - global_position.x, door.global_position.z - global_position.z).length()
		var d_wp: float = Vector2(door.global_position.x - next_wp.x, door.global_position.z - next_wp.z).length()
		if d_self <= best_d and (d_wp <= 2.35 or d_self <= 1.65):
			best_d = d_self
			best_door = door
	return best_door


## Coordina el paso en fila india (1-a-1) por `door`: si un aliado ya está cruzando,
## cede el paso manteniendo distancia segura detrás del umbral en vez de encajarse en el marco.
func _coordinate_door_single_file(door: InteractiveDoor, desired_dir: Vector3, target_pos: Vector3) -> Vector3:
	if door == null or not is_instance_valid(door):
		_is_yielding_for_ally = false
		return desired_dir
	var d_door: float = Vector2(door.global_position.x - global_position.x, door.global_position.z - global_position.z).length()
	if d_door > 2.55:
		if _claimed_passage_door == door:
			_release_claimed_passage_door()
		_is_yielding_for_ally = false
		return desired_dir

	if door.try_claim_passage(self, 2.5):
		if _claimed_passage_door != null and _claimed_passage_door != door:
			_release_claimed_passage_door()
		_claimed_passage_door = door
		_is_yielding_for_ally = false
		if d_door <= 1.65:
			door.npc_open_through(global_position, target_pos, is_combat_active)
		return desired_dir

	# Otro aliado tiene turno de paso en esta puerta: esperar ordenadamente detrás sin bloquear ni chocar
	_is_yielding_for_ally = true
	var away_from_door: Vector3 = global_position - door.global_position
	away_from_door.y = 0.0
	if d_door < 1.48 and away_from_door.length_squared() > 0.001:
		return away_from_door.normalized()
	return Vector3.ZERO


## Comparte la posición vista del jugador con aliados cercanos en el mismo piso para coordinación de grupo.
func _share_player_sighting_with_allies(pos: Vector3) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is EnemyAIController):
			continue
		var ally: EnemyAIController = node as EnemyAIController
		if not ally.is_combat_active or ally.combat_component == null or not ally.combat_component.is_alive():
			continue
		if absf(ally.global_position.y - global_position.y) > 2.4:
			continue
		if ally.global_position.distance_squared_to(global_position) <= 144.0:
			ally._last_known_player_pos = pos
			ally._has_known_player_pos = true
			ally._player_memory_timer = maxf(ally._player_memory_timer, 12.0)


## Calcula vector lateral suave para empujar y arrinconar al jugador contra una pared, puerta o barandilla cercana.
func _compute_wall_pin_strafe(player: FighterBase, dir_to_player: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var p_orig: Vector3 = player.global_position + Vector3(0.0, 1.05, 0.0)
	var tangent: Vector3 = Vector3(-dir_to_player.z, 0.0, dir_to_player.x)
	var q_l: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p_orig, p_orig + tangent * 2.25, 1)
	q_l.exclude = [player.get_rid(), get_rid()]
	var q_r: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p_orig, p_orig - tangent * 2.25, 1)
	q_r.exclude = [player.get_rid(), get_rid()]
	var hit_l: Dictionary = space.intersect_ray(q_l)
	var hit_r: Dictionary = space.intersect_ray(q_r)
	if not hit_l.is_empty() and hit_r.is_empty():
		return -tangent # Colocarse del lado abierto para empujarlo hacia el muro izquierdo
	if not hit_r.is_empty() and hit_l.is_empty():
		return tangent
	return Vector3.ZERO


## Si el NPC está junto a una puerta física y el jugador está del otro lado, la azota violentamente contra él.
func _try_door_slam_ambush(player: FighterBase) -> bool:
	if player == null or not is_instance_valid(player) or _wall_interact_cooldown > 0.0:
		return false
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if not (node is InteractiveDoor):
			continue
		var door: InteractiveDoor = node as InteractiveDoor
		if absf(door.global_position.y - global_position.y) > 1.55:
			continue
		if door.global_position.distance_squared_to(global_position) > 2.35:
			continue
		if door.global_position.distance_squared_to(player.global_position) > 2.85:
			continue
		if door.npc_slam_at_target(self, player):
			_wall_interact_cooldown = 3.2
			SoundManager.play_sfx_3d(&"aggro_charge", global_position + Vector3(0.0, 1.56, 0.0), 0.5, _voice_pitch_mult, 260)
			if stickman_animator != null:
				stickman_animator.set_door_push_pose(1.0, 1.0, 1.0)
			return true
	return false


## Golpea una pared o puerta cercana para generar ruido/distracción mientras un compañero flanquea.
func _try_wall_or_door_distraction_bang() -> bool:
	if _wall_interact_cooldown > 0.0:
		return false
	var tree: SceneTree = get_tree()
	if tree != null:
		for node: Node in tree.get_nodes_in_group(&"env_door"):
			if node is InteractiveDoor:
				var door: InteractiveDoor = node as InteractiveDoor
				if absf(door.global_position.y - global_position.y) <= 1.5 and door.global_position.distance_to(global_position) <= 1.75:
					door.npc_open_through(global_position, global_position + (door.global_position - global_position) * 2.0, true)
					_wall_interact_cooldown = 3.6
					SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), 0.3, _voice_pitch_mult, 600)
					return true
	if _env_wall_l > 0.38 or _env_wall_r > 0.38:
		_wall_interact_cooldown = 3.4
		SoundManager.play_sfx_3d(&"wall_slam", global_position + Vector3(0.0, 1.20, 0.0), -6.5, randf_range(0.85, 1.05), 350)
		SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.58, 0.0), 0.2, _voice_pitch_mult, 600)
		return true
	return false


## Permite a NPCs desarmados sin token recoger armas tiradas en el suelo (`WeaponProp` / `env_weapon`).
func _process_weapon_scavenge(delta: float, player: FighterBase) -> bool:
	if is_boss or env_component == null or env_component.has_weapon_equipped():
		_weapon_seek_target = null
		return false
	if current_role == CombatEnums.EnemyTacticalRole.ATTACKER or CombatDirector.has_attack_token(self):
		if _weapon_seek_target != null and is_instance_valid(_weapon_seek_target):
			_weapon_seek_target.release_reserve()
		_weapon_seek_target = null
		return false

	if _weapon_seek_target == null or not is_instance_valid(_weapon_seek_target) or _weapon_seek_target.is_picked_up:
		_weapon_seek_target = null
		if _weapon_seek_cooldown > 0.0:
			return false
		_weapon_seek_cooldown = 2.4
		var cand: WeaponProp = env_component.find_nearest_weapon(4.2)
		if cand != null and not cand.is_reserved and absf(cand.global_position.y - global_position.y) <= 1.35:
			if _has_clear_line_to_point(cand.global_position) and cand.global_position.distance_to(player.global_position) > 1.85:
				if cand.reserve_pickup():
					_weapon_seek_target = cand
		if _weapon_seek_target == null:
			return false

	var to_w: Vector3 = _weapon_seek_target.global_position - global_position
	to_w.y = 0.0
	var d_w: float = to_w.length()
	if d_w <= 1.45:
		drive_planar(Vector3.ZERO, 22.0, delta)
		rotate_visual_toward(to_w.normalized() if d_w > 0.01 else Vector3.FORWARD, delta)
		_weapon_seek_target.release_reserve()
		env_component.try_pickup_nearest_weapon()
		_weapon_seek_target = null
		_weapon_seek_cooldown = 6.0
		return true

	var nav_d: Vector3 = _compute_wall_aware_move_dir(_weapon_seek_target.global_position, delta)
	rotate_visual_toward(nav_d, delta)
	var spd: float = (stats.move_speed if stats != null else 4.3) * 0.85
	drive_planar(Vector3(nav_d.x * spd, 0.0, nav_d.z * spd), 16.0, delta)
	return true


## Permite a NPCs saltar dinámicamente obstáculos bajos (`env_obstacle`) al perseguir o flanquear.
func _try_ai_vault_low_obstacle(move_dir: Vector3) -> void:
	if _vault_cooldown > 0.0 or env_component == null or combat_component == null:
		return
	if _crossing_door != null or not combat_component.can_move():
		return
	var probe: Dictionary = env_component.detect_obstacle_in_direction(move_dir, 1.15)
	if not probe.is_empty():
		if env_component.try_vault_low_obstacle(move_dir, false, false):
			_vault_cooldown = 2.6


## Recopila RIDs de puertas abiertas, muy cercanas o actualmente en cruce para que NUNCA cieguen ni reboten al NPC.
func _collect_ignored_door_rids(near_radius: float = 1.85) -> Array[RID]:
	var rids: Array[RID] = []
	if _crossing_door != null and is_instance_valid(_crossing_door) and _crossing_door.door_body != null:
		rids.append(_crossing_door.door_body.get_rid())
	var tree: SceneTree = get_tree()
	if tree == null:
		return rids
	var r_sq: float = near_radius * near_radius
	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if node is InteractiveDoor:
			var door: InteractiveDoor = node as InteractiveDoor
			if door.door_body == null:
				continue
			if door.is_open or door.global_position.distance_squared_to(global_position) <= r_sq:
				var rid: RID = door.door_body.get_rid()
				if not rids.has(rid):
					rids.append(rid)
	return rids


## Verifica con RayCast en Capa 1 (paredes sólidas) si existe línea directa libre hasta un punto,
## excluyendo hojas de puertas abiertas o cercanas para jamás perder detección en umbrales.
func _has_clear_line_to_point(world_pos: Vector3, extra_exclude: Array[RID] = []) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from_p: Vector3 = global_position + Vector3(0.0, 1.15, 0.0)
	var to_p: Vector3 = world_pos + Vector3(0.0, 1.15, 0.0)
	if from_p.distance_squared_to(to_p) < 0.04:
		return true
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	var excl: Array[RID] = [get_rid()]
	for dr: RID in _collect_ignored_door_rids(1.75):
		excl.append(dr)
	for r: RID in extra_exclude:
		if not excl.has(r):
			excl.append(r)
	q.exclude = excl
	return space.intersect_ray(q).is_empty()


func _has_clear_segment(from_world: Vector3, to_world: Vector3, extra_exclude: Array[RID] = []) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from_p: Vector3 = from_world + Vector3(0.0, 1.15, 0.0)
	var to_p: Vector3 = to_world + Vector3(0.0, 1.15, 0.0)
	if from_p.distance_squared_to(to_p) < 0.04:
		return true
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	var excl: Array[RID] = [get_rid()]
	for dr: RID in _collect_ignored_door_rids(1.75):
		excl.append(dr)
	for r: RID in extra_exclude:
		if not excl.has(r):
			excl.append(r)
	q.exclude = excl
	return space.intersect_ray(q).is_empty()


## Navegación inteligente universal con máquina de estados comprometida de cruce de puertas:
## 1) Si ya está cruzando una puerta -> completa el cruce de umbral -> salida SIN rebotar ni dar media vuelta.
## 2) Si el camino directo está libre -> avanza con esquive fino de columnas/muros.
## 3) Si una pared bloquea el paso -> compromete el cruce de la mejor puerta hacia `goal_pos` (siempre eligiendo el lado del objetivo como salida).
func _compute_wall_aware_move_dir(goal_pos: Vector3, delta: float) -> Vector3:
	_auto_open_blocking_doors_nearby()
	_is_yielding_for_ally = false

	# Liberar reserva de puerta anterior si ya salimos lejos de su umbral
	if _claimed_passage_door != null:
		if not is_instance_valid(_claimed_passage_door) or Vector2(_claimed_passage_door.global_position.x - global_position.x, _claimed_passage_door.global_position.z - global_position.z).length() > 2.25:
			_release_claimed_passage_door()

	# Priorizar ruta física de irrupción (salir por puerta cerrada o subir escalera ciega) antes de perseguir directo
	if not _entry_route.is_empty():
		_entry_route_timer = maxf(0.0, _entry_route_timer - delta)
		var player_near_clear: bool = (
			absf(goal_pos.y - global_position.y) <= 1.25
			and global_position.distance_to(goal_pos) <= 2.9
			and _has_clear_line_to_point(goal_pos)
		)
		if _entry_route_timer <= 0.0 or player_near_clear:
			_entry_route.clear()
		else:
			while not _entry_route.is_empty():
				var wp: Vector3 = _entry_route[0]
				var d_xz: float = Vector2(wp.x - global_position.x, wp.z - global_position.z).length()
				var d_y: float = absf(wp.y - global_position.y)
				if d_xz <= 0.85 and d_y <= 1.85:
					_entry_route.remove_at(0)
				else:
					break
			if not _entry_route.is_empty():
				var next_wp: Vector3 = _entry_route[0]
				var to_wp: Vector3 = next_wp - global_position
				to_wp.y = 0.0
				var wp_dir: Vector3 = to_wp.normalized() if to_wp.length_squared() > 0.001 else Vector3.FORWARD
				var route_door: InteractiveDoor = _find_nearby_door_on_path(next_wp, 2.45)
				if route_door != null:
					var exit_wp: Vector3 = _entry_route[_entry_route.size() - 1]
					var queued_dir: Vector3 = _coordinate_door_single_file(route_door, wp_dir, exit_wp)
					if _is_yielding_for_ally:
						return queued_dir
					if Vector2(route_door.global_position.x - global_position.x, route_door.global_position.z - global_position.z).length() <= 1.35:
						return queued_dir
				return _steer_around_walls(wp_dir, delta)

	# 1. CRUCE COMPROMETIDO DE PUERTA: cola 1-a-1 y avance decidido sin invertir dirección ni rebotar en el marco
	if _crossing_door != null:
		if not is_instance_valid(_crossing_door):
			_crossing_door = null
			_crossing_stage = 0
		else:
			_crossing_timer -= delta
			var dist_door_xz: float = Vector2(_crossing_door.global_position.x - global_position.x, _crossing_door.global_position.z - global_position.z).length()
			var dist_exit_xz: float = Vector2(_crossing_exit_pos.x - global_position.x, _crossing_exit_pos.z - global_position.z).length()
			var dist_entry_xz: float = Vector2(_crossing_entry_pos.x - global_position.x, _crossing_entry_pos.z - global_position.z).length()
			if _crossing_timer <= 0.0 or dist_exit_xz <= 0.62:
				_crossing_door.release_passage(self)
				if _claimed_passage_door == _crossing_door:
					_claimed_passage_door = null
				_door_ignore_cooldowns[_crossing_door.get_instance_id()] = Time.get_ticks_msec() + 2100
				_crossing_door = null
				_crossing_stage = 0
				_has_door_waypoint = false
			else:
				if _crossing_stage == 1 and (dist_entry_xz <= 0.68 or dist_door_xz <= 0.85 or dist_exit_xz < dist_entry_xz):
					_crossing_stage = 2
				var step_target: Vector3 = _crossing_entry_pos if _crossing_stage == 1 else _crossing_exit_pos
				var to_st: Vector3 = step_target - global_position
				to_st.y = 0.0
				var st_dir: Vector3 = to_st.normalized() if to_st.length_squared() > 0.001 else Vector3.FORWARD
				var coord_dir: Vector3 = _coordinate_door_single_file(_crossing_door, st_dir, _crossing_exit_pos)
				if _is_yielding_for_ally:
					# Pausar el timeout mientras espera educadamente su turno en la fila de la puerta
					_crossing_timer = minf(_crossing_timer + delta * 0.85, 4.0)
					return coord_dir
				# En fase 2 (atravesando el marco con turno exclusivo), avanzar recto sin desviarse con las jambas
				if _crossing_stage == 2 and dist_door_xz <= 1.25:
					return coord_dir
				return _steer_around_walls(coord_dir, delta)

	# 1B. NAVEGACIÓN MULTI-PISO POR ESCALERAS (`env_stair_flight`):
	# Si el objetivo está en otro piso, comprometer el tramo de escalera real en vez de caminar contra el muro/barandilla.
	var goal_dy: float = goal_pos.y - global_position.y
	if absf(goal_dy) <= 1.15:
		_stair_waypoints.clear()
		_stair_nav_timer = 0.0
	else:
		if not _stair_waypoints.is_empty():
			_stair_nav_timer = maxf(0.0, _stair_nav_timer - delta)
			if _stair_nav_timer <= 0.0:
				_stair_waypoints.clear()
			else:
				while not _stair_waypoints.is_empty():
					var swp: Vector3 = _stair_waypoints[0]
					var sd_xz: float = Vector2(swp.x - global_position.x, swp.z - global_position.z).length()
					var sd_y: float = absf(swp.y - global_position.y)
					if sd_xz <= 0.85 and sd_y <= 1.65:
						_stair_waypoints.remove_at(0)
					else:
						break
		if _stair_waypoints.is_empty() and _stair_nav_refresh_cd <= 0.0:
			_stair_nav_refresh_cd = 0.45
			_plan_stair_flight_route(goal_pos)
		if not _stair_waypoints.is_empty():
			var stair_t: Vector3 = _stair_waypoints[0]
			var to_stair: Vector3 = stair_t - global_position
			to_stair.y = 0.0
			var stair_dir: Vector3 = to_stair.normalized() if to_stair.length_squared() > 0.001 else Vector3.FORWARD
			# Si ya entró al tramo central o salida de la escalera, seguir recto por el eje sin rebotar con barandillas
			if _stair_waypoints.size() <= 2:
				return stair_dir
			# Si necesita cruzar una puerta para llegar a la entrada de la escalera, priorizarla
			if not _has_clear_line_to_point(stair_t) and _door_nav_refresh_timer <= 0.0:
				_door_nav_refresh_timer = 0.42
				_refresh_doorway_waypoint(stair_t)
				if _crossing_door != null and is_instance_valid(_crossing_door):
					var dt_pt: Vector3 = _crossing_entry_pos if _crossing_stage == 1 else _crossing_exit_pos
					var to_dt: Vector3 = dt_pt - global_position
					to_dt.y = 0.0
					return _steer_around_walls(to_dt.normalized() if to_dt.length_squared() > 0.001 else stair_dir, delta)
			return _steer_around_walls(stair_dir, delta)

	# 2. CAMINO DIRECTO LIBRE (ignorando puertas abiertas/cercanas, pero respetando fila 1-a-1 si cruzamos una puerta abierta)
	var direct_clear: bool = absf(goal_pos.y - global_position.y) <= 1.65 and _has_clear_line_to_point(goal_pos)
	if direct_clear:
		_has_door_waypoint = false
		var to_goal: Vector3 = goal_pos - global_position
		to_goal.y = 0.0
		var raw: Vector3 = to_goal.normalized() if to_goal.length_squared() > 0.001 else Vector3.FORWARD
		var open_door: InteractiveDoor = _find_nearby_door_on_path(goal_pos, 2.25)
		if open_door != null:
			var to_od: Vector3 = open_door.global_position - global_position
			to_od.y = 0.0
			if to_od.length() > 0.05 and (to_od / to_od.length()).dot(raw) > 0.38:
				var q_open_dir: Vector3 = _coordinate_door_single_file(open_door, raw, goal_pos)
				if _is_yielding_for_ally:
					return q_open_dir
				if to_od.length() <= 1.25:
					return q_open_dir
		return _steer_around_walls(raw, delta)

	# 3. BUSCAR PUERTA PARA COMPROMETER CRUCE (solo si no estamos ya cruzando una)
	if _door_nav_refresh_timer <= 0.0:
		_door_nav_refresh_timer = 0.42
		_refresh_doorway_waypoint(goal_pos)

	if _crossing_door != null and is_instance_valid(_crossing_door):
		var first_t: Vector3 = _crossing_entry_pos if _crossing_stage == 1 else _crossing_exit_pos
		var to_f: Vector3 = first_t - global_position
		to_f.y = 0.0
		var f_dir: Vector3 = to_f.normalized() if to_f.length_squared() > 0.001 else Vector3.FORWARD
		return _steer_around_walls(f_dir, delta)

	var to_t: Vector3 = goal_pos - global_position
	to_t.y = 0.0
	var desired: Vector3 = to_t.normalized() if to_t.length_squared() > 0.001 else Vector3.FORWARD
	return _steer_around_walls(desired, delta)


## Planifica el mejor tramo de escalera (`env_stair_flight`) para subir o bajar hacia el piso de `goal_pos`.
func _plan_stair_flight_route(goal_pos: Vector3) -> void:
	_stair_waypoints.clear()
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var need_up: bool = (goal_pos.y > global_position.y)
	var best_score: float = -99999.0
	var best_entry: Vector3 = Vector3.ZERO
	var best_mid: Vector3 = Vector3.ZERO
	var best_exit: Vector3 = Vector3.ZERO
	var found: bool = false

	for node: Node in tree.get_nodes_in_group(&"env_stair_flight"):
		if not (node is Node3D):
			continue
		var link: Node3D = node as Node3D
		if not link.has_meta(&"stair_bottom_local") or not link.has_meta(&"stair_top_local"):
			continue
		var bot_w: Vector3 = link.to_global(link.get_meta(&"stair_bottom_local") as Vector3)
		var top_w: Vector3 = link.to_global(link.get_meta(&"stair_top_local") as Vector3)
		var mid_w: Vector3 = link.to_global(link.get_meta(&"stair_mid_local") as Vector3) if link.has_meta(&"stair_mid_local") else bot_w.lerp(top_w, 0.5)

		var entry_w: Vector3 = bot_w if need_up else top_w
		var exit_w: Vector3 = top_w if need_up else bot_w
		var dy_to_entry: float = absf(entry_w.y - global_position.y)
		if dy_to_entry > 2.05:
			continue

		# Verificar que este tramo realmente nos acerque en altura al objetivo
		var cur_gap: float = absf(goal_pos.y - global_position.y)
		var exit_gap: float = absf(goal_pos.y - exit_w.y)
		if exit_gap >= cur_gap - 0.35:
			continue

		var dist_entry: float = Vector2(entry_w.x - global_position.x, entry_w.z - global_position.z).length()
		var clear_entry: bool = _has_clear_line_to_point(entry_w)
		var score: float = (18.0 if clear_entry else 4.0) - dist_entry * 0.9 - dy_to_entry * 2.5 - exit_gap * 1.4
		if score > best_score:
			best_score = score
			best_entry = entry_w
			best_mid = mid_w
			best_exit = exit_w
			found = true

	if found:
		var d_ent: float = Vector2(best_entry.x - global_position.x, best_entry.z - global_position.z).length()
		if d_ent > 0.75:
			_stair_waypoints.append(best_entry)
		_stair_waypoints.append(best_mid)
		_stair_waypoints.append(best_exit)
		_stair_nav_timer = 7.5


func _refresh_doorway_waypoint(goal_pos: Vector3) -> void:
	_has_door_waypoint = false
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var now_ms: int = Time.get_ticks_msec()
	var best_score: float = -9999.0
	var best_door: InteractiveDoor = null
	var best_entry: Vector3 = Vector3.ZERO
	var best_exit: Vector3 = Vector3.ZERO

	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if not (node is InteractiveDoor):
			continue
		var door: InteractiveDoor = node as InteractiveDoor
		if absf(door.global_position.y - global_position.y) > 1.85:
			continue
		var dist_self_door: float = global_position.distance_to(door.global_position)
		if dist_self_door > 13.0:
			continue
		var cd_until: int = int(_door_ignore_cooldowns.get(door.get_instance_id(), 0))
		if cd_until > now_ms and dist_self_door < 2.2:
			continue

		var door_excl: Array[RID] = []
		if door.door_body != null:
			door_excl.append(door.door_body.get_rid())

		var door_normal: Vector3 = door.global_transform.basis.z
		door_normal.y = 0.0
		door_normal = door_normal.normalized() if door_normal.length_squared() > 0.001 else Vector3.FORWARD

		var side_a: Vector3 = door.global_position + door_normal * 1.38
		var side_b: Vector3 = door.global_position - door_normal * 1.38

		# CLAVE ANTI-PING-PONG: el lado de SALIDA es siempre el que está más cerca de `goal_pos` (nunca se invierte al cruzar)
		var exit_side: Vector3 = side_a if goal_pos.distance_squared_to(side_a) < goal_pos.distance_squared_to(side_b) else side_b
		var exit_dir_n: Vector3 = door_normal if exit_side == side_a else -door_normal
		var entry_side: Vector3 = door.global_position - exit_dir_n * 0.72

		# Si ya estamos del lado de salida y la puerta queda detrás de nosotros, no volver a meterse
		if global_position.distance_squared_to(exit_side) < global_position.distance_squared_to(entry_side) and dist_self_door < 2.0:
			continue

		var can_reach_door: bool = _has_clear_line_to_point(entry_side, door_excl) or _has_clear_line_to_point(door.global_position, door_excl)
		if not can_reach_door:
			continue

		var far_sees_goal: bool = _has_clear_segment(exit_side, goal_pos, door_excl)
		var total_path_len: float = dist_self_door + exit_side.distance_to(goal_pos)
		var score: float = (20.0 if far_sees_goal else 5.0) - total_path_len * 0.75
		if score > best_score:
			best_score = score
			best_door = door
			best_entry = entry_side
			best_exit = exit_side

	if best_door != null:
		_crossing_door = best_door
		_crossing_entry_pos = best_entry
		_crossing_exit_pos = best_exit
		_crossing_stage = 2 if global_position.distance_to(best_door.global_position) < 0.90 else 1
		_crossing_timer = 3.4
		_active_door_waypoint = best_exit
		_has_door_waypoint = true


func _auto_open_blocking_doors_nearby() -> void:
	# Empuja físicamente puertas en la trayectoria; si está cruzando una puerta comprometida, la abre con decisión
	if _crossing_door != null and is_instance_valid(_crossing_door):
		if _crossing_door.global_position.distance_to(global_position) <= 1.55:
			_crossing_door.npc_open_through(global_position, _crossing_exit_pos, is_combat_active)
	var move_v: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if move_v.length_squared() < 0.04 and visual_root != null:
		move_v = -visual_root.global_transform.basis.z * 1.4
	update_door_push_interaction(move_v, get_physics_process_delta_time())


## Abanico de 12 rayos de contexto (360°) para rodear paredes, columnas y esquinas con fluidez natural,
## excluyendo hojas de puertas abiertas o en cruce para jamás rebotar dentro de un umbral.
func _steer_around_walls(desired_dir: Vector3, _delta: float) -> Vector3:
	var flat_des: Vector3 = Vector3(desired_dir.x, 0.0, desired_dir.z)
	if flat_des.length_squared() < 0.001:
		return Vector3.FORWARD
	flat_des = flat_des.normalized()

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = global_position + Vector3(0.0, 1.02, 0.0)
	var probe_dist: float = 2.05
	var excl: Array[RID] = [get_rid()]
	for dr: RID in _collect_ignored_door_rids(1.95):
		excl.append(dr)

	# Prueba rápida frontal: si está despejado al frente y a los lados cortos, mantener dirección limpia sin zigzagueo
	var q_front: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + flat_des * 1.45, 1)
	q_front.exclude = excl
	var hit_front: Dictionary = space.intersect_ray(q_front)
	if hit_front.is_empty():
		var left_v: Vector3 = flat_des.rotated(Vector3.UP, deg_to_rad(32.0))
		var right_v: Vector3 = flat_des.rotated(Vector3.UP, deg_to_rad(-32.0))
		var ql: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + left_v * 0.88, 1)
		ql.exclude = excl
		var qr: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + right_v * 0.88, 1)
		qr.exclude = excl
		var hl: Dictionary = space.intersect_ray(ql)
		var hr: Dictionary = space.intersect_ray(qr)
		if hl.is_empty() and hr.is_empty():
			return flat_des
		if not hl.is_empty() and hr.is_empty():
			return (flat_des + right_v * 0.55).normalized()
		if not hr.is_empty() and hl.is_empty():
			return (flat_des + left_v * 0.55).normalized()

	# Bloqueo frontal o esquina: evaluar 12 direcciones alrededor y rodear por el costado con mayor holgura
	var slide_pref_dir: Vector3 = Vector3(-flat_des.z, 0.0, flat_des.x) * _wall_slide_sign
	var best_dir: Vector3 = flat_des
	var best_score: float = -9999.0

	for k: int in range(12):
		var ang: float = (TAU / 12.0) * float(k)
		var cand: Vector3 = flat_des.rotated(Vector3.UP, ang)
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + cand * probe_dist, 1)
		q.exclude = excl
		var hit: Dictionary = space.intersect_ray(q)
		var clear_ratio: float = 1.0
		if not hit.is_empty():
			var hit_p: Vector3 = hit["position"] as Vector3
			var d: float = origin.distance_to(hit_p)
			clear_ratio = clampf((d - 0.45) / maxf(0.1, probe_dist - 0.45), 0.0, 1.0)

		var align_goal: float = cand.dot(flat_des)
		var align_slide: float = cand.dot(slide_pref_dir)
		var score: float = align_goal * 1.45 + clear_ratio * 2.40 + align_slide * (0.65 if _wall_slide_lock_timer > 0.0 else 0.25)
		if clear_ratio < 0.22:
			score -= 3.5

		if score > best_score:
			best_score = score
			best_dir = cand

	# Si tuvimos que girar fuerte por un muro, comprometer el lado de rodeo para no oscilar en esquinas
	if best_dir.dot(flat_des) < 0.65 and _wall_slide_lock_timer <= 0.0:
		var cross_y: float = flat_des.x * best_dir.z - flat_des.z * best_dir.x
		if absf(cross_y) > 0.15:
			_wall_slide_sign = 1.0 if cross_y > 0.0 else -1.0
			_wall_slide_lock_timer = 0.80

	return best_dir.normalized()


func _configure_archetype_behavior() -> void:
	if stats == null:
		return
	if is_boss:
		_max_combo_per_token = 4
		engagement_distance = 1.18
		return
	match stats.archetype:
		CombatEnums.EnemyArchetype.RUSHER:
			_max_combo_per_token = 3
			engagement_distance = 1.06
		CombatEnums.EnemyArchetype.HEAVY_LEADER:
			_max_combo_per_token = 1
			engagement_distance = 1.24
		_:
			_max_combo_per_token = 2
			engagement_distance = 1.14


func _assign_living_personality() -> void:
	if is_boss:
		personality = NPCPersonality.BRUISER_INTIMIDATOR
		return
	var arch: CombatEnums.EnemyArchetype = stats.archetype if stats != null else CombatEnums.EnemyArchetype.BRAWLER
	var roll: float = randf()
	match arch:
		CombatEnums.EnemyArchetype.RUSHER:
			personality = NPCPersonality.FLANKER if roll < 0.65 else NPCPersonality.CAUTIOUS_ANALYST
		CombatEnums.EnemyArchetype.HEAVY_LEADER:
			personality = NPCPersonality.BRUISER_INTIMIDATOR if roll < 0.72 else NPCPersonality.CAUTIOUS_ANALYST
		_:
			if roll < 0.38:
				personality = NPCPersonality.CAUTIOUS_ANALYST
			elif roll < 0.74:
				personality = NPCPersonality.FLANKER
			else:
				personality = NPCPersonality.BRUISER_INTIMIDATOR


func _on_tactical_assignment_updated(enemy: FighterBase, role: CombatEnums.EnemyTacticalRole, target_pos: Vector3, prop: ThrowableProp) -> void:
	if enemy != self:
		return
	current_role = role
	assigned_ring_pos = target_pos
	target_throwable = prop
	_refresh_debug_label()


func _on_token_granted(enemy: FighterBase) -> void:
	if enemy != self:
		return
	_attacks_performed_with_token = 0
	_attack_cadence_timer = 0.15
	_refresh_debug_label()


func _on_token_revoked(enemy: FighterBase) -> void:
	if enemy != self:
		return
	_attacks_performed_with_token = 0
	_refresh_debug_label()


func _on_enemy_state_changed(old_state: CombatEnums.CombatState, new_state: CombatEnums.CombatState) -> void:
	if new_state in [
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.DEAD,
	]:
		_post_getup_recompose_timer = 0.0
		_crossing_door = null
		_crossing_stage = 0
		if _weapon_seek_target != null and is_instance_valid(_weapon_seek_target):
			_weapon_seek_target.release_reserve()
		_weapon_seek_target = null
		CombatDirector.release_attack_token(self, 2.2)

	# Al levantarse de la lona (KNOCKED_DOWN -> IDLE/MOVING), jamás golpear en el primer frame:
	# dedicar un beat natural a reincorporarse, recuperar postura, orientarse y subir la guardia.
	if old_state == CombatEnums.CombatState.KNOCKED_DOWN and new_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		var arch: CombatEnums.EnemyArchetype = stats.archetype if stats != null else CombatEnums.EnemyArchetype.BRAWLER
		var recompose_t: float = randf_range(1.05, 1.42)
		if is_boss or arch == CombatEnums.EnemyArchetype.RUSHER:
			recompose_t = randf_range(0.88, 1.15)
		elif arch == CombatEnums.EnemyArchetype.HEAVY_LEADER:
			recompose_t = randf_range(1.22, 1.58)
		if combat_component != null:
			var hp_r: float = combat_component.current_hp / maxf(1.0, combat_component.max_hp)
			if hp_r < 0.45 or combat_component.get_stamina_ratio() < 0.35:
				recompose_t += 0.24
		_post_getup_recompose_total = recompose_t
		_post_getup_recompose_timer = recompose_t
		_attack_cadence_timer = maxf(_attack_cadence_timer, recompose_t + randf_range(0.25, 0.48))
		CombatDirector.set_enemy_attack_cooldown(self, recompose_t + 0.35)
		if stickman_animator != null:
			stickman_animator.notify_standup_recompose(recompose_t)

	_refresh_debug_label()


func refresh_finisher_prompt() -> void:
	_refresh_debug_label()


func _is_takedown_locked() -> bool:
	var p: FighterBase = CombatDirector.player_target
	return p != null and is_instance_valid(p) and p.combat_component != null and p.combat_component.takedown_locked


func _refresh_debug_label() -> void:
	if status_label != null:
		status_label.visible = false
	if combat_component == null or _finisher_prompt == null:
		return

	# Los Jefes NUNCA tienen ejecución [F]
	if is_boss:
		if _finisher_prompt_mode != 0:
			_finisher_prompt_mode = 0
			_finisher_prompt.hide_prompt()
		return

	if not combat_component.is_alive():
		if _finisher_prompt_mode == 1:
			_finisher_prompt_mode = 0
			_finisher_prompt.show_executed_flash(self, "", Color(1.0, 0.82, 0.24, 1.0), 0.36)
		elif _finisher_prompt_mode != 0:
			_finisher_prompt_mode = 0
			_finisher_prompt.hide_prompt()
		return

	if combat_component.current_state == CombatEnums.CombatState.TAKEDOWN_VICTIM:
		if _finisher_prompt_mode != 0:
			var flash_col: Color = Color(0.38, 0.96, 0.65, 1.0) if _finisher_prompt_mode == 2 else Color(1.0, 0.82, 0.24, 1.0)
			_finisher_prompt_mode = 0
			_finisher_prompt.show_executed_flash(self, "", flash_col, 0.38)
		return

	# Indicador 3D de Finalización [F] con exactamente la misma línea gráfica Noir que [E]
	if combat_component.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN and not _is_takedown_locked():
		if _finisher_prompt_mode != 1:
			_finisher_prompt_mode = 1
			var dur: float = maxf(1.2, combat_component.structure_broken_duration)
			_finisher_prompt.show_finisher_prompt(self, "F", Color(1.0, 0.82, 0.24, 1.0), dur)
		return

	if _finisher_prompt_mode != 0 and not _finisher_prompt.is_showing_result_flash():
		_finisher_prompt_mode = 0
		_finisher_prompt.hide_prompt()


## Muestra u oculta el indicador flotante 3D de Noqueo Sigiloso [F] con la misma línea gráfica Noir que [E].
func set_stealth_finisher_prompt(enabled: bool) -> void:
	if is_boss or _finisher_prompt == null or combat_component == null or not combat_component.is_alive():
		return
	if combat_component.current_state in [CombatEnums.CombatState.STRUCTURE_BROKEN, CombatEnums.CombatState.TAKEDOWN_VICTIM]:
		return
	if enabled:
		if _finisher_prompt_mode != 2:
			_finisher_prompt_mode = 2
			_finisher_prompt.show_finisher_prompt(self, "F", Color(0.38, 0.96, 0.65, 1.0), 0.0)
	elif _finisher_prompt_mode == 2:
		_finisher_prompt_mode = 0
		_finisher_prompt.hide_prompt()
