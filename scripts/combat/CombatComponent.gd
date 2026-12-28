class_name CombatComponent
extends Node
## Pilar A: Sistema de Combate Fluido, Postura/Estructura, Soft-Lock Magnético y Remates (Takedown).
## Desacoplado de animaciones y modelos 3D: consume MovesetResource y CharacterStatsResource.

signal hp_changed(current: float, maximum: float)
signal stamina_changed(current: float, maximum: float)
signal structure_changed(current: float, maximum: float)
signal damage_status_changed(new_status: CombatEnums.DamageStatus)
signal state_changed(old_state: CombatEnums.CombatState, new_state: CombatEnums.CombatState)
signal attack_telegraphed(attacker: Node3D, target: Node3D, attack_data: AttackData)
signal attack_started(attack_data: AttackData, target: Node3D)
signal attack_phase_changed(attack_data: AttackData, phase: CombatEnums.CombatState, phase_duration: float)
signal attack_landed(target: Node3D, attack_data: AttackData, was_blocked: bool)
signal hit_received(attacker: Node3D, attack_data: AttackData, hp_damage: float, structure_damage: float, was_blocked: bool)
signal physical_impact_applied(hit_zone: CombatEnums.HitZone, local_hit_dir: Vector3, connection_magnitude: float, was_blocked: bool, balance_ratio: float, loss_dir: CombatEnums.BalanceLossDirection)
signal balance_lost(direction: CombatEnums.BalanceLossDirection, caused_fall: bool)
signal body_part_damaged(part: CombatEnums.BodyPart, integrity: float, max_integrity: float, impact_pos: Vector3)
signal pain_state_changed(part: CombatEnums.BodyPart, pain_value: float, category: CombatEnums.PainCategory, overall_pain: float)
signal leg_stumble_triggered(stumble_dir: Vector3, severe_buckle: bool)
signal parry_executed(attacker: Node3D, attack_data: AttackData)
signal critical_recovery_evade(maneuver: CombatEnums.DodgeManeuver, attacker: Node3D)
signal blind_spot_hit_received(attacker: Node3D, attack_data: AttackData)
signal counter_choreography_phase(style: CombatEnums.CounterStyle, phase: int)
signal grapple_victim_phase_changed(phase: int)
signal arkham_counter_executed(target: Node3D, plan: Dictionary)
signal counter_slowmo_triggered(duration_sec: float)
signal lucidity_focus_triggered(real_duration: float, inspiration_duration: float)
signal inspired_strike_executed(attack_data: AttackData)
signal structure_broken(victim: Node3D)
signal takedown_started(attacker: Node3D, victim: Node3D)
signal takedown_finished(attacker: Node3D, victim: Node3D)
signal stealth_takedown_executed(attacker: Node3D, victim: Node3D)
signal camera_impact_impulse(strength: float)
signal died(victim: Node3D)
signal practice_revive_requested(victim: Node3D)
signal moveset_changed(new_moveset: MovesetResource)

@export_group("Combat Tuning")
@export var soft_lock_cone_degrees: float = 115.0
## Paso corto y realista de boxeo en corta distancia (sin efecto teletransporte; a media/larga distancia entra con slips).
@export var magnetic_lunge_speed: float = 5.6
@export var max_lunge_step: float = 0.78
@export var takedown_range: float = 1.85
@export var takedown_duration: float = 0.38
@export var knockdown_duration: float = 2.65
@export var structure_broken_duration: float = 3.2
@export var wall_slam_stun_duration: float = 0.85
@export var guard_hp_chip_ratio: float = 0.24
@export var guard_structure_ratio: float = 0.65
@export var blind_spot_hp_multiplier: float = 1.35
@export var blind_spot_structure_multiplier: float = 1.5
@export var enemy_telegraph_min_light: float = 0.22
@export var enemy_telegraph_min_heavy: float = 0.48
@export_group("Stamina Costs")
@export var light_attack_stamina_cost: float = 4.5
@export var heavy_attack_stamina_cost: float = 10.0
@export var raw_ko_stamina_cost: float = 15.5
@export var counter_lock_stamina_cost: float = 14.0
@export var counter_whiff_stamina_cost: float = 7.0
@export var guard_block_stamina_cost: float = 6.5
@export_group("Counter Slow-Motion")
@export var counter_slowmo_scale: float = 0.36
@export var counter_slowmo_duration: float = 0.55

var owner_body: CharacterBody3D = null
var visual_root: Node3D = null
var dodge_component: AdaptiveDodgeComponent = null
var env_component: EnvironmentInteractionComponent = null
var threat_perception: ThreatPerceptionComponent = null
var situational_detector: SituationalCombatDetector = null
var stats: CharacterStatsResource = null

## Atributos activos en combate
var max_hp: float = 120.0
var current_hp: float = 120.0
var max_stamina: float = 100.0
var current_stamina: float = 100.0
var max_structure: float = 100.0
var current_structure: float = 100.0
var move_speed: float = 5.4
var weight: float = 75.0
var target_group: StringName = &"enemies"

var base_moveset: MovesetResource = null
var current_moveset: MovesetResource = null
var current_state: CombatEnums.CombatState = CombatEnums.CombatState.IDLE
var active_attack: AttackData = null
var soft_lock_target: Node3D = null
var last_balance_loss_dir: CombatEnums.BalanceLossDirection = CombatEnums.BalanceLossDirection.NONE

var _state_timer: float = 0.0
var _stun_total_duration: float = 0.3
var _knockdown_total_duration: float = 2.65
var _combo_step_light: int = 0
var _combo_step_heavy: int = 0
var _combo_hits_landed: int = 0
var _combo_light_heights: Array[int] = []
var _heavy_ko_chain_step: int = 0
var _last_attack_was_heavy: bool = false
var _recent_evade_timer: float = 0.0
var _recent_evade_maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.NONE
var _recent_vault_timer: float = 0.0
var _recent_parry_timer: float = 0.0
var _combo_reset_timer: float = 0.0
var _last_attack_id: StringName = &""
var _last_anim_state: StringName = &""
var _last_strike_hand: int = 0 # -1 = hand_l, +1 = hand_r, 0 = none
var _structure_regen_delay_timer: float = 0.0
var _stamina_regen_delay_timer: float = 0.0
var _rest_calm_timer: float = 0.0
var _is_exhausted_state: bool = false
var _recent_damage_timer: float = 0.0
var _buffered_attack_kind: int = 0 # 0=none, 1=light, 2=heavy
var _buffered_attack_dir: Vector3 = Vector3.ZERO
var _buffered_attack_height: int = -1
var _buffered_attack_target: Node3D = null
var _buffered_attack_timer: float = 0.0
var _last_damage_status: CombatEnums.DamageStatus = CombatEnums.DamageStatus.INTACT
var _telegraph_sent: bool = false
var _hit_applied_this_attack: bool = false
var _hit_victims_this_attack: Array[Node3D] = []
var _prev_strike_socket_pos: Vector3 = Vector3.ZERO
var _strike_query_sphere: SphereShape3D = null
var _knockback_velocity: Vector3 = Vector3.ZERO
## Relación entre la potencia nominal del golpe y la velocidad física aplicada (los choques con el entorno se calibran con la nominal).
var _knockback_env_scale: float = 1.0
var _lunge_total: float = 0.0
## Dirección de viaje y velocidad real del puño/pie durante el golpe activo.
var _strike_travel_dir: Vector3 = Vector3.ZERO
var _strike_peak_speed: float = 0.0
var _strike_reach_active: bool = false
## Último contacto recibido: lo consume FighterBase para mover el cuerpo desde el punto golpeado.
var last_contact_point: Vector3 = Vector3.ZERO
var last_contact_impulse: Vector3 = Vector3.ZERO
var last_contact_part: CombatEnums.BodyPart = CombatEnums.BodyPart.TORSO
var _wall_rebound_velocity: Vector3 = Vector3.ZERO
var _lunge_velocity: Vector3 = Vector3.ZERO
var _lunge_timer: float = 0.0
var _lunge_target: Node3D = null
var _lunge_stop_dist: float = 0.86
## Entrada táctica de acercamiento con slips (Peek-a-Boo) al atacar a un objetivo a media/larga distancia
var _slip_approach_active: bool = false
var _slip_approach_target: Node3D = null
var _slip_approach_is_heavy: bool = false
var _slip_approach_aimed_height: int = -1
var _slip_approach_input_dir: Vector3 = Vector3.ZERO
var _slip_approach_timer: float = 0.0
var _slip_approach_phase: float = 0.0
var _slip_approach_side_sign: float = 1.0
var _slip_approach_whoosh_half: int = -1
var _active_strike_aim_world_pos: Vector3 = Vector3.ZERO
var _active_strike_aim_pitch_deg: float = 0.0
## Resistencia localizada por zona anatómica del modelo 3D (Cara, Torso, Espalda, Brazos, Piernas)
var body_integrity: Dictionary = {
	CombatEnums.BodyPart.HEAD: 100.0,
	CombatEnums.BodyPart.TORSO: 100.0,
	CombatEnums.BodyPart.BACK: 100.0,
	CombatEnums.BodyPart.LEFT_ARM: 100.0,
	CombatEnums.BodyPart.RIGHT_ARM: 100.0,
	CombatEnums.BodyPart.LEGS: 100.0,
}
## Dolor localizado activo y categorizado por zona (0 = sin dolor .. 100 = dolor crítico / choque agudo)
var body_pain: Dictionary = {
	CombatEnums.BodyPart.HEAD: 0.0,
	CombatEnums.BodyPart.TORSO: 0.0,
	CombatEnums.BodyPart.BACK: 0.0,
	CombatEnums.BodyPart.LEFT_ARM: 0.0,
	CombatEnums.BodyPart.RIGHT_ARM: 0.0,
	CombatEnums.BodyPart.LEGS: 0.0,
}
var _pain_flank_bias: float = 0.0 # -1 = costado izq adolorido, +1 = costado der adolorido
var _leg_stumble_cooldown: float = 0.0
var _leg_instability_accum: float = 0.0
var _prev_planar_move_dir: Vector3 = Vector3.ZERO
var _wall_slam_checked: bool = false
var _magnet_tween: Tween = null
var _face_tween: Tween = null
var _slowmo_tween: Tween = null
var _is_counter_slowmo_active: bool = false
## Recuperación crítica de equilibrio + Parry perfecto al bloquear justo a tiempo ([Q] / [ESPACIO])
var _guard_pressed_at_msec: int = 0
var _parry_window_msec: int = 260
var _is_critical_recovery_dodge: bool = false
var _critical_slowmo_used: bool = false
var _critical_parry_guard_timer: float = 0.0
var _lucidity_cooldown_timer: float = 0.0
var _lucidity_focus_timer: float = 0.0
var _lucidity_focus_duration: float = 2.25
var _inspired_strike_timer: float = 0.0
var _is_lucidity_slowmo_active: bool = false
var _env_counter_combo_toggle: int = 0
var _env_grapple_slam_cooldown: float = 0.0
var auto_revive_in_practice: bool = false
## El tutorial lo activa hasta explicar el remate [F]: ni se puede usar ni se anuncia.
var takedown_locked: bool = false
var _practice_revive_invuln_timer: float = 0.0


func _exit_tree() -> void:
	if _is_counter_slowmo_active or _is_lucidity_slowmo_active:
		_is_counter_slowmo_active = false
		_is_lucidity_slowmo_active = false
		Engine.time_scale = 1.0


func setup(
	body: CharacterBody3D,
	visual: Node3D,
	character_stats: CharacterStatsResource,
	dodge_comp: AdaptiveDodgeComponent,
	env_comp: EnvironmentInteractionComponent,
	enemy_target_group: StringName
) -> void:
	owner_body = body
	visual_root = visual
	stats = character_stats if character_stats != null else CharacterStatsResource.new()
	dodge_component = dodge_comp
	env_component = env_comp
	target_group = enemy_target_group

	max_hp = stats.max_hp
	current_hp = max_hp
	max_stamina = stats.max_stamina
	current_stamina = max_stamina
	max_structure = stats.max_structure
	current_structure = max_structure
	move_speed = stats.move_speed
	weight = stats.weight

	base_moveset = DataLoader.load_moveset(stats.base_moveset_path)
	current_moveset = base_moveset

	if dodge_component != null:
		dodge_component.dodge_started.connect(_on_dodge_started)
		dodge_component.dodge_finished.connect(_on_dodge_finished)
		dodge_component.planted_evade_succeeded.connect(_on_planted_evade_reward)

	if env_component != null:
		env_component.weapon_equipped.connect(_on_weapon_equipped)
		env_component.weapon_broken.connect(_on_weapon_broken)
		env_component.vault_started.connect(_on_vault_started)
		env_component.vault_finished.connect(_on_vault_finished)

	_last_damage_status = get_damage_status()
	_reset_body_integrity()
	_strike_query_sphere = SphereShape3D.new()
	_strike_query_sphere.radius = 0.165
	hp_changed.emit(current_hp, max_hp)
	stamina_changed.emit(current_stamina, max_stamina)
	structure_changed.emit(current_structure, max_structure)
	damage_status_changed.emit(_last_damage_status)
	moveset_changed.emit(current_moveset)


func _physics_process(delta: float) -> void:
	if current_state == CombatEnums.CombatState.DEAD:
		return

	var real_dt: float = delta / maxf(0.05, Engine.time_scale)
	if _lucidity_cooldown_timer > 0.0:
		_lucidity_cooldown_timer = maxf(0.0, _lucidity_cooldown_timer - real_dt)
	if _lucidity_focus_timer > 0.0:
		_lucidity_focus_timer = maxf(0.0, _lucidity_focus_timer - real_dt)
	if _inspired_strike_timer > 0.0:
		_inspired_strike_timer = maxf(0.0, _inspired_strike_timer - real_dt)

	if _recent_damage_timer > 0.0:
		_recent_damage_timer = maxf(0.0, _recent_damage_timer - delta)
	if _critical_parry_guard_timer > 0.0:
		_critical_parry_guard_timer -= delta
		if _critical_parry_guard_timer <= 0.0 and current_state == CombatEnums.CombatState.GUARDING and current_structure <= 0.0:
			_set_state(CombatEnums.CombatState.STRUCTURE_BROKEN)
			_state_timer = maxf(_state_timer, 1.4)

	# Procesar input buffer de ataque para encadenar combos fluidos sin perder clics ni perder la altura apuntada
	if _buffered_attack_timer > 0.0:
		_buffered_attack_timer -= delta
		if _buffered_attack_kind != 0 and can_attack():
			var kind: int = _buffered_attack_kind
			var bdir: Vector3 = _buffered_attack_dir
			var bh: int = _buffered_attack_height
			var bt: Node3D = _buffered_attack_target if (_buffered_attack_target != null and is_instance_valid(_buffered_attack_target)) else null
			_buffered_attack_kind = 0
			_buffered_attack_height = -1
			_buffered_attack_target = null
			_buffered_attack_timer = 0.0
			if kind == 1:
				request_light_attack(bdir, bh, bt)
			elif kind == 2:
				request_heavy_attack(bdir, bh, bt)
		elif _buffered_attack_timer <= 0.0:
			_buffered_attack_kind = 0
			_buffered_attack_height = -1
			_buffered_attack_target = null

	# Regeneración gradual de Postura tras un periodo sin recibir impactos
	if _structure_regen_delay_timer > 0.0:
		_structure_regen_delay_timer = maxf(0.0, _structure_regen_delay_timer - delta)
	elif current_state != CombatEnums.CombatState.STRUCTURE_BROKEN and current_structure < max_structure:
		var regen_rate: float = stats.structure_regen_rate if stats != null else 10.0
		_set_structure(current_structure + regen_rate * delta)

	# Seguimiento de descanso consciente: detener ataques/dashes y bajar el ritmo permite recuperar aire mucho más rápido
	var planar_spd: float = Vector2(owner_body.velocity.x, owner_body.velocity.z).length() if owner_body != null else 0.0
	var is_resting_calmly: bool = (
		_stamina_regen_delay_timer <= 0.0
		and current_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]
		and planar_spd < 1.35
	)
	if is_resting_calmly:
		_rest_calm_timer = minf(4.0, _rest_calm_timer + delta)
	else:
		_rest_calm_timer = maxf(0.0, _rest_calm_timer - delta * 2.2)

	# Histéresis de agotamiento real: al vaciar la estamina (< 12%) quedas pesado/exhausto hasta tomar un breve respiro (> 32%)
	var sr_now: float = get_stamina_ratio()
	if sr_now <= 0.12:
		_is_exhausted_state = true
	elif sr_now >= 0.32:
		_is_exhausted_state = false

	# Regeneración realista de Estamina (premia darte un respiro real sin atacar ni correr)
	if _stamina_regen_delay_timer > 0.0:
		_stamina_regen_delay_timer = maxf(0.0, _stamina_regen_delay_timer - delta)
	elif current_stamina < max_stamina and current_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.PLANTED_SLIP,
		CombatEnums.CombatState.STUNNED,
	]:
		var stam_rate: float = stats.stamina_regen_rate if stats != null else 22.0
		if current_state == CombatEnums.CombatState.IDLE:
			# Descansar quieto tomando aire acelera progresivamente el segundo aliento (hasta 1.50x tras ~1.4s)
			var rest_ramp: float = clampf((_rest_calm_timer - 0.55) / 1.0, 0.0, 1.0)
			stam_rate *= lerpf(1.0, 1.50, rest_ramp)
		elif current_state == CombatEnums.CombatState.MOVING:
			if planar_spd < 1.35:
				var walk_rest: float = clampf((_rest_calm_timer - 0.65) / 1.1, 0.0, 1.0)
				stam_rate *= lerpf(0.76, 1.15, walk_rest)
			else:
				stam_rate *= 0.58
		elif current_state == CombatEnums.CombatState.PLANTED_SLIP:
			stam_rate *= 0.42
		elif current_state == CombatEnums.CombatState.STUNNED:
			stam_rate *= 0.30
		# Si el torso está castigado, cuesta más recuperar el aliento (regeneración de estamina más lenta)
		var torso_ratio: float = get_body_part_ratio(CombatEnums.BodyPart.TORSO)
		if torso_ratio < 0.70:
			stam_rate *= lerpf(0.58, 1.0, torso_ratio / 0.70)
		# Si está herido, la fatiga y falta de aire ralentizan progresivamente la recuperación de estamina
		var wound_diff: float = get_wound_difficulty_factor()
		if wound_diff > 0.01:
			stam_rate *= lerpf(1.0, 0.52, wound_diff)
		elif get_damage_status() == CombatEnums.DamageStatus.CRITICAL:
			stam_rate *= 0.65
		_set_stamina(current_stamina + stam_rate * delta)

	if _recent_evade_timer > 0.0:
		_recent_evade_timer = maxf(0.0, _recent_evade_timer - delta)
		if _recent_evade_timer <= 0.0:
			_recent_evade_maneuver = CombatEnums.DodgeManeuver.NONE
	if _recent_vault_timer > 0.0:
		_recent_vault_timer = maxf(0.0, _recent_vault_timer - delta)
	if _recent_parry_timer > 0.0:
		_recent_parry_timer = maxf(0.0, _recent_parry_timer - delta)
	if _practice_revive_invuln_timer > 0.0:
		_practice_revive_invuln_timer = maxf(0.0, _practice_revive_invuln_timer - delta)
	if _env_grapple_slam_cooldown > 0.0:
		_env_grapple_slam_cooldown = maxf(0.0, _env_grapple_slam_cooldown - delta)
	_tick_body_pain_and_stumble(delta)

	# Reinicio del índice de combo si pasa demasiado tiempo entre golpes
	if _combo_reset_timer > 0.0:
		_combo_reset_timer -= delta
		if _combo_reset_timer <= 0.0:
			_combo_step_light = 0
			_combo_step_heavy = 0
			_combo_hits_landed = 0
			_combo_light_heights.clear()
			_heavy_ko_chain_step = 0
			_last_attack_was_heavy = false
			_last_attack_id = &""
			_last_anim_state = &""
			_last_strike_hand = 0

	# Procesar entrada táctica con slips hacia objetivo a media/larga distancia (sin teletransporte)
	if _slip_approach_active:
		_process_slip_approach(delta)

	# Paso físico de ataque (reemplaza el antiguo tween de global_position que hacía flotar en escaleras):
	# aplica velocidad horizontal controlada para que CharacterBody3D + gravedad + floor_snap bajen/suban escalones pegados al suelo.
	if _lunge_timer > 0.0 and owner_body != null:
		_lunge_timer = maxf(0.0, _lunge_timer - delta)
		var cancel_lunge: bool = current_state not in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.COUNTERING, CombatEnums.CombatState.TAKEDOWN_ATTACKER]
		if not cancel_lunge and _lunge_target != null and is_instance_valid(_lunge_target):
			var to_lt: Vector3 = _lunge_target.global_position - owner_body.global_position
			to_lt.y = 0.0
			if _lunge_velocity.dot(to_lt) > 0.0 and to_lt.length() <= _lunge_stop_dist:
				cancel_lunge = true
		# Impedir que un NPC en lunge de ataque choque o encime el rig de un compañero aliado
		if not cancel_lunge and target_group == &"player":
			var l_tree: SceneTree = get_tree()
			if l_tree != null:
				for a_node: Node in l_tree.get_nodes_in_group(&"enemies"):
					if a_node == owner_body or not (a_node is FighterBase):
						continue
					var a_fb: FighterBase = a_node as FighterBase
					if a_fb.combat_component != null and not a_fb.combat_component.is_alive():
						continue
					if absf(a_fb.global_position.y - owner_body.global_position.y) > 1.55:
						continue
					var to_a: Vector3 = a_fb.global_position - owner_body.global_position
					to_a.y = 0.0
					if to_a.length() < 1.22 and _lunge_velocity.dot(to_a) > 0.0:
						cancel_lunge = true
						break
		if cancel_lunge:
			_lunge_timer = 0.0
			_lunge_velocity = Vector3.ZERO
			_lunge_target = null
		else:
			# Paso con impulso y frenada (misma distancia total): nunca arranca ni se detiene en un solo frame
			var lunge_u: float = 1.0 - _lunge_timer / maxf(0.01, _lunge_total)
			var lunge_k: float = clampf(minf((lunge_u + 0.06) / 0.25, (1.06 - lunge_u) / 0.30), 0.0, 1.0) / 0.78
			owner_body.velocity.x = _lunge_velocity.x * lunge_k
			owner_body.velocity.z = _lunge_velocity.z * lunge_k
	elif _lunge_velocity.length_squared() > 0.01:
		_lunge_velocity = Vector3.ZERO
		_lunge_target = null

	# Gestión de rebote físico tras impactar pared/obstáculo (desplaza al luchador hacia afuera de la pared durante el micro-stun)
	if _wall_rebound_velocity.length_squared() > 0.04 and owner_body != null:
		owner_body.velocity.x = _wall_rebound_velocity.x
		owner_body.velocity.z = _wall_rebound_velocity.z
		_wall_rebound_velocity = _wall_rebound_velocity.move_toward(Vector3.ZERO, 6.75 * delta)

	# Derribado en caída física: la cápsula sigue a la cadera del ragdoll (y choca con paredes por el camino)
	var fall_driver: HumanoidSkeletonDriver = _get_own_driver()
	if current_state == CombatEnums.CombatState.KNOCKED_DOWN and fall_driver != null and fall_driver.is_living_fall():
		_knockback_velocity = fall_driver.get_fall_follow_velocity(delta)

	# Gestión de knockback físico y detección de impacto contra puertas (`env_door`), paredes (`env_wall` / muros Capa 1), props y otros cuerpos
	if _knockback_velocity.length_squared() > 0.04 and owner_body != null:
		var kb_dir_cur: Vector3 = _knockback_velocity.normalized()
		var kb_spd_cur: float = _knockback_velocity.length() * _knockback_env_scale
		owner_body.velocity.x = _knockback_velocity.x
		owner_body.velocity.z = _knockback_velocity.z
		# El desplazamiento lo hace el único move_and_slide() del controlador (antes se movía dos veces por tick)
		if not _wall_slam_checked and env_component != null:
			var slam_info: Dictionary = env_component.check_knockback_environment_collision(kb_spd_cur, kb_dir_cur)
			if bool(slam_info.get("hit", false)):
				_wall_slam_checked = true
				_apply_wall_slam_bonus(
					float(slam_info.get("hp_bonus", 10.0)),
					float(slam_info.get("structure_bonus", 25.0)),
					bool(slam_info.get("hard_slam", true)),
					slam_info.get("wall_normal", -kb_dir_cur) as Vector3,
					slam_info.get("hit_pos", owner_body.global_position + Vector3(0.0, 1.1, 0.0)) as Vector3,
					float(slam_info.get("impact_speed", kb_spd_cur)),
					kb_dir_cur
				)
		# Frenada por fricción de las suelas mientras los pies dan pasos de recuperación
		_knockback_velocity = _knockback_velocity.move_toward(Vector3.ZERO, 7.5 * delta)
	elif owner_body != null and env_component != null and not _wall_slam_checked and current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.STRUCTURE_BROKEN]:
		# Incluso al tambalearse desbalanceado tras un golpe, si choca contra pared/puerta/mueble cercano sufre rebote + micro-stun
		var drift_spd: float = Vector2(owner_body.velocity.x, owner_body.velocity.z).length()
		if drift_spd >= 1.30:
			var drift_dir: Vector3 = Vector3(owner_body.velocity.x, 0.0, owner_body.velocity.z).normalized()
			var bump_info: Dictionary = env_component.check_knockback_environment_collision(drift_spd, drift_dir)
			if bool(bump_info.get("hit", false)):
				_wall_slam_checked = true
				_apply_wall_slam_bonus(
					float(bump_info.get("hp_bonus", 5.0)),
					float(bump_info.get("structure_bonus", 18.0)),
					false,
					bump_info.get("wall_normal", -drift_dir) as Vector3,
					bump_info.get("hit_pos", owner_body.global_position + Vector3(0.0, 1.1, 0.0)) as Vector3,
					float(bump_info.get("impact_speed", drift_spd)),
					drift_dir
				)

	# Máquina de estados de fases de ataque y recuperación
	if current_state == CombatEnums.CombatState.ACTIVE:
		_track_strike_reach()
		_poll_physical_strike_contact()
	if _state_timer > 0.0:
		_state_timer -= delta
		_process_timed_state()


func is_alive() -> bool:
	return current_state != CombatEnums.CombatState.DEAD


func can_move() -> bool:
	return current_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
	]


func set_planted_slip_state(active: bool) -> void:
	if not is_alive():
		return
	if active:
		if current_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING]:
			_set_state(CombatEnums.CombatState.PLANTED_SLIP)
	else:
		if current_state == CombatEnums.CombatState.PLANTED_SLIP:
			_set_state(CombatEnums.CombatState.IDLE)


func has_stamina(amount: float) -> bool:
	return current_stamina >= amount


func consume_stamina(amount: float) -> bool:
	if current_stamina < amount:
		return false
	_set_stamina(current_stamina - amount)
	_rest_calm_timer = 0.0
	var base_delay: float = stats.stamina_regen_delay if stats != null else 0.85
	_stamina_regen_delay_timer = base_delay * (1.28 if get_stamina_ratio() < 0.16 else 1.0)
	return true


func drain_stamina(amount: float) -> void:
	if amount <= 0.0:
		return
	_set_stamina(current_stamina - amount)
	_rest_calm_timer = 0.0
	var min_delay: float = 0.62 if get_stamina_ratio() < 0.18 else 0.38
	_stamina_regen_delay_timer = maxf(_stamina_regen_delay_timer, min_delay)


func get_stamina_ratio() -> float:
	return clampf(current_stamina / maxf(1.0, max_stamina), 0.0, 1.0)


## Factor progresivo de cansancio por estamina (0.0 fresco >= 55% -> 1.0 completamente exhausto en 0%).
## Incluye histéresis leve si vaciaste la barra hasta que recuperes aire.
func get_stamina_fatigue_factor() -> float:
	var sr: float = get_stamina_ratio()
	var base_fat: float = 0.0
	if sr < 0.58:
		var norm: float = clampf((0.58 - sr) / 0.58, 0.0, 1.0)
		base_fat = pow(norm, 1.12)
	if _is_exhausted_state:
		base_fat = maxf(base_fat, lerpf(0.55, 1.0, clampf((0.32 - sr) / 0.32, 0.0, 1.0)))
	return clampf(base_fat, 0.0, 1.0)


func is_resting_recovery_active() -> bool:
	return _rest_calm_timer >= 0.65 and get_stamina_ratio() < 0.96


## Multiplicador de lentitud en ataques (startup / active / recovery) por baja estamina:
## 1.00x fresco -> hasta 1.64x más lento cuando estás sin aliento.
func get_stamina_attack_speed_multiplier() -> float:
	var fat: float = get_stamina_fatigue_factor()
	return lerpf(1.0, 1.64, fat)


## Multiplicador de pesadez/velocidad corporal al caminar, girar o acercarte por baja estamina:
## 1.00x fresco -> hasta 0.66x más pesado cuando estás agotado.
func get_stamina_move_multiplier() -> float:
	var fat: float = get_stamina_fatigue_factor()
	return lerpf(1.0, 0.66, fat)


## Multiplicador de fuerza de empuje / impacto según la estamina (golpes exhaustos empujan y sacuden mucho menos).
func get_stamina_knockback_multiplier() -> float:
	var fat: float = get_stamina_fatigue_factor()
	return lerpf(1.0, 0.48, fat)


## Factor de dificultad y fatiga cuando el protagonista está herido (0.0 sano -> 1.0 en estado crítico).
func get_wound_difficulty_factor() -> float:
	if target_group != &"enemies":
		return 0.0
	var hp_r: float = clampf(current_hp / maxf(1.0, max_hp), 0.0, 1.0)
	if hp_r >= 0.58:
		return 0.0
	return clampf((0.58 - hp_r) / 0.58, 0.0, 1.0)


## Potencia de golpe dinámica según Estamina, integridad y DOLOR localizado del brazo/pierna y torso.
## Cuando baja la estamina los golpes salen notablemente más suaves (hasta 0.36x); un brazo adolorido los debilita aún más.
func get_strike_power_multiplier(hand_socket: StringName = &"hand_r") -> float:
	var sr: float = get_stamina_ratio()
	var fat: float = get_stamina_fatigue_factor()
	var base_mult: float = 1.0
	if sr >= 0.58:
		base_mult = lerpf(1.02, 1.14, (sr - 0.58) / 0.42)
	else:
		base_mult = lerpf(1.02, 0.36, fat)

	# Dolor de pecho/espalda resta torque corporal a TODOS los golpes
	var core_pain: float = maxf(get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO), get_body_part_pain_ratio(CombatEnums.BodyPart.BACK))
	if core_pain > 0.16:
		base_mult *= lerpf(1.0, 0.76, clampf((core_pain - 0.16) / 0.84, 0.0, 1.0))

	if hand_socket == &"foot_l" or hand_socket == &"foot_r":
		var leg_r: float = get_body_part_ratio(CombatEnums.BodyPart.LEGS)
		var leg_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
		var leg_impair: float = maxf(clampf((0.78 - leg_r) / 0.78, 0.0, 1.0), leg_p)
		if leg_impair > 0.08:
			base_mult *= lerpf(1.0, 0.44, leg_impair)
		return base_mult

	var arm_part: CombatEnums.BodyPart = CombatEnums.BodyPart.LEFT_ARM if hand_socket == &"hand_l" else CombatEnums.BodyPart.RIGHT_ARM
	var arm_ratio: float = get_body_part_ratio(arm_part)
	var arm_pain: float = get_body_part_pain_ratio(arm_part)
	var arm_impair: float = maxf(clampf((0.78 - arm_ratio) / 0.78, 0.0, 1.0), arm_pain)
	if arm_impair > 0.08:
		base_mult *= lerpf(1.0, 0.38, arm_impair)

	# Dolor en piernas reduce ligeramente la base/empuje de puñetazos
	var leg_base_pain: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	if leg_base_pain > 0.30:
		base_mult *= lerpf(1.0, 0.86, clampf((leg_base_pain - 0.30) / 0.70, 0.0, 1.0))

	var wound_diff: float = get_wound_difficulty_factor()
	if wound_diff > 0.01:
		base_mult *= lerpf(1.0, 0.80, wound_diff)
	return clampf(base_mult, 0.28, 1.18)


## Factor de lentitud al atacar por baja estamina, brazo/pierna adolorido o dolor general elevado.
func get_limb_startup_multiplier(hand_socket: StringName = &"hand_r") -> float:
	var overall_p: float = get_overall_pain_ratio()
	var stam_slow: float = get_stamina_attack_speed_multiplier()
	var global_slow: float = lerpf(1.0, 1.18, maxf(get_wound_difficulty_factor(), overall_p * 0.85)) * stam_slow
	if hand_socket == &"foot_l" or hand_socket == &"foot_r":
		var leg_r: float = get_body_part_ratio(CombatEnums.BodyPart.LEGS)
		var leg_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
		var leg_imp: float = maxf(clampf((0.78 - leg_r) / 0.78, 0.0, 1.0), leg_p)
		return lerpf(1.0, 1.38, leg_imp) * global_slow
	var arm_part: CombatEnums.BodyPart = CombatEnums.BodyPart.LEFT_ARM if hand_socket == &"hand_l" else CombatEnums.BodyPart.RIGHT_ARM
	var arm_r: float = get_body_part_ratio(arm_part)
	var arm_p: float = get_body_part_pain_ratio(arm_part)
	var arm_imp: float = maxf(clampf((0.78 - arm_r) / 0.78, 0.0, 1.0), arm_p)
	return lerpf(1.0, 1.36, arm_imp) * global_slow


func get_body_part_ratio(part: CombatEnums.BodyPart) -> float:
	return clampf(float(body_integrity.get(part, 100.0)) / 100.0, 0.0, 1.0)


func get_body_part_pain(part: CombatEnums.BodyPart) -> float:
	return clampf(float(body_pain.get(part, 0.0)), 0.0, 100.0)


func get_body_part_pain_ratio(part: CombatEnums.BodyPart) -> float:
	return get_body_part_pain(part) / 100.0


func get_body_part_pain_category(part: CombatEnums.BodyPart) -> CombatEnums.PainCategory:
	return CombatEnums.pain_value_to_category(get_body_part_pain(part))


func get_limb_pain_ratio(socket_name: StringName) -> float:
	if socket_name == &"foot_l" or socket_name == &"foot_r":
		return get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	if socket_name == &"hand_l":
		return get_body_part_pain_ratio(CombatEnums.BodyPart.LEFT_ARM)
	return get_body_part_pain_ratio(CombatEnums.BodyPart.RIGHT_ARM)


func get_overall_pain_ratio() -> float:
	var h: float = get_body_part_pain_ratio(CombatEnums.BodyPart.HEAD)
	var t: float = get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO)
	var b: float = get_body_part_pain_ratio(CombatEnums.BodyPart.BACK)
	var al: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEFT_ARM)
	var ar: float = get_body_part_pain_ratio(CombatEnums.BodyPart.RIGHT_ARM)
	var lg: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	var weighted: float = h * 0.22 + t * 0.22 + b * 0.14 + al * 0.12 + ar * 0.12 + lg * 0.18
	var peak: float = maxf(maxf(h, maxf(t, b)), maxf(maxf(al, ar), lg))
	return clampf(weighted * 0.65 + peak * 0.35, 0.0, 1.0)


func get_pain_flank_bias() -> float:
	return _pain_flank_bias


## Snapshot estructurado de degradación de stats por dolor (compartido por jugador, NPCs y Jefes).
func get_pain_stat_modifiers() -> Dictionary:
	var overall: float = get_overall_pain_ratio()
	var head_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.HEAD)
	var chest_p: float = maxf(get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO), get_body_part_pain_ratio(CombatEnums.BodyPart.BACK))
	var arm_l_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEFT_ARM)
	var arm_r_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.RIGHT_ARM)
	var leg_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	return {
		"overall_pain": overall,
		"pain_category": CombatEnums.pain_value_to_category(overall * 100.0),
		"head_pain": head_p,
		"chest_pain": chest_p,
		"arm_l_pain": arm_l_p,
		"arm_r_pain": arm_r_p,
		"leg_pain": leg_p,
		"power_l": get_strike_power_multiplier(&"hand_l"),
		"power_r": get_strike_power_multiplier(&"hand_r"),
		"power_legs": get_strike_power_multiplier(&"foot_r"),
		"speed_mult": get_leg_speed_multiplier() * get_stamina_move_multiplier(),
		"stamina_fatigue": get_stamina_fatigue_factor(),
		"reaction_mult": lerpf(1.0, 0.45, clampf(head_p * 0.72 + overall * 0.35, 0.0, 1.0)),
		"stumble_risk": clampf((leg_p - 0.36) / 0.64, 0.0, 1.0),
	}


func get_leg_speed_multiplier() -> float:
	var leg_r: float = get_body_part_ratio(CombatEnums.BodyPart.LEGS)
	var leg_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	var chest_p: float = maxf(get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO), get_body_part_pain_ratio(CombatEnums.BodyPart.BACK))
	var leg_impair: float = maxf(clampf((0.78 - leg_r) / 0.78, 0.0, 1.0), leg_p)
	var mult: float = lerpf(1.0, 0.48, leg_impair)
	if chest_p > 0.32:
		mult *= lerpf(1.0, 0.84, clampf((chest_p - 0.32) / 0.68, 0.0, 1.0))
	return clampf(mult, 0.44, 1.0)


func _reset_body_integrity() -> void:
	_pain_flank_bias = 0.0
	_leg_stumble_cooldown = 0.0
	_leg_instability_accum = 0.0
	for p: CombatEnums.BodyPart in [
		CombatEnums.BodyPart.HEAD,
		CombatEnums.BodyPart.TORSO,
		CombatEnums.BodyPart.BACK,
		CombatEnums.BodyPart.LEFT_ARM,
		CombatEnums.BodyPart.RIGHT_ARM,
		CombatEnums.BodyPart.LEGS,
	]:
		body_integrity[p] = 100.0
		body_pain[p] = 0.0
		body_part_damaged.emit(p, 100.0, 100.0, Vector3.ZERO)
		pain_state_changed.emit(p, 0.0, CombatEnums.PainCategory.NONE, 0.0)


func _damage_body_part(part: CombatEnums.BodyPart, amount: float, impact_pos: Vector3, side_bias: float = 0.0) -> void:
	if amount <= 0.0:
		return
	var cur: float = float(body_integrity.get(part, 100.0))
	var next_v: float = clampf(cur - amount, 0.0, 100.0)
	body_integrity[part] = next_v
	body_part_damaged.emit(part, next_v, 100.0, impact_pos)

	# Pico de dolor agudo + base crónica proporcional al desgaste de esa zona roja
	var already_red_mult: float = 1.0 + clampf((80.0 - cur) / 80.0, 0.0, 1.0) * 0.42
	_add_part_pain(part, amount * 1.18 * already_red_mult)

	# Si el golpe pega en un costado del torso/espalda, irradia dolor real al costado y al brazo de ese lado
	if part in [CombatEnums.BodyPart.TORSO, CombatEnums.BodyPart.BACK] and absf(side_bias) >= 0.25:
		var flank_arm: CombatEnums.BodyPart = CombatEnums.BodyPart.LEFT_ARM if side_bias < 0.0 else CombatEnums.BodyPart.RIGHT_ARM
		_add_part_pain(flank_arm, amount * 0.52 * already_red_mult)
		_pain_flank_bias = clampf(_pain_flank_bias + signf(side_bias) * 0.45, -1.0, 1.0)
	elif part == CombatEnums.BodyPart.LEFT_ARM:
		_pain_flank_bias = clampf(_pain_flank_bias - 0.35, -1.0, 1.0)
	elif part == CombatEnums.BodyPart.RIGHT_ARM:
		_pain_flank_bias = clampf(_pain_flank_bias + 0.35, -1.0, 1.0)


func _add_part_pain(part: CombatEnums.BodyPart, amount: float) -> void:
	if amount <= 0.0:
		return
	var cur_p: float = float(body_pain.get(part, 0.0))
	var next_p: float = clampf(cur_p + amount, 0.0, 100.0)
	body_pain[part] = next_p
	var cat: CombatEnums.PainCategory = CombatEnums.pain_value_to_category(next_p)
	pain_state_changed.emit(part, next_p, cat, get_overall_pain_ratio())


func _tick_body_pain_and_stumble(delta: float) -> void:
	if _leg_stumble_cooldown > 0.0:
		_leg_stumble_cooldown = maxf(0.0, _leg_stumble_cooldown - delta)

	# El dolor agudo baja gradualmente hacia el piso crónico de la zona lesionada (jamás desaparece si la zona está roja)
	for p: CombatEnums.BodyPart in [
		CombatEnums.BodyPart.HEAD,
		CombatEnums.BodyPart.TORSO,
		CombatEnums.BodyPart.BACK,
		CombatEnums.BodyPart.LEFT_ARM,
		CombatEnums.BodyPart.RIGHT_ARM,
		CombatEnums.BodyPart.LEGS,
	]:
		var integ: float = float(body_integrity.get(p, 100.0))
		var chronic_floor: float = clampf((100.0 - integ) * 0.80, 0.0, 92.0)
		var cur_p: float = float(body_pain.get(p, 0.0))
		if cur_p > chronic_floor + 0.05:
			body_pain[p] = move_toward(cur_p, chronic_floor, 3.2 * delta)
		elif cur_p < chronic_floor:
			body_pain[p] = chronic_floor

	var arm_diff: float = get_body_part_pain_ratio(CombatEnums.BodyPart.RIGHT_ARM) - get_body_part_pain_ratio(CombatEnums.BodyPart.LEFT_ARM)
	_pain_flank_bias = move_toward(_pain_flank_bias, clampf(arm_diff * 1.4, -1.0, 1.0), 0.35 * delta)

	# Factor real de tropiezo / fallo de rodilla si las piernas tienen dolor moderado-crítico al moverse rápido o girar brusco
	if owner_body == null or not is_alive():
		return
	var leg_p: float = get_body_part_pain_ratio(CombatEnums.BodyPart.LEGS)
	if leg_p < 0.42 or current_state in [
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.VAULTING,
		CombatEnums.CombatState.DEAD,
	]:
		_leg_instability_accum = maxf(0.0, _leg_instability_accum - delta * 1.6)
		return

	var vel_flat: Vector3 = Vector3(owner_body.velocity.x, 0.0, owner_body.velocity.z)
	var spd: float = vel_flat.length()
	if spd > 1.35:
		var move_dir: Vector3 = vel_flat / spd
		var sharp_pivot: float = 0.0
		if _prev_planar_move_dir.length_squared() > 0.5:
			sharp_pivot = clampf((0.65 - _prev_planar_move_dir.dot(move_dir)) * 2.2, 0.0, 1.5)
		_prev_planar_move_dir = move_dir
		var severity: float = clampf((leg_p - 0.38) / 0.62, 0.0, 1.0)
		var speed_drive: float = clampf((spd - 1.25) / 2.2, 0.25, 1.8)
		_leg_instability_accum += (0.36 * severity * speed_drive + sharp_pivot * severity * 0.95) * delta
		if _leg_instability_accum >= 1.0 and _leg_stumble_cooldown <= 0.0:
			_leg_instability_accum = 0.0
			var stumble_chance: float = lerpf(0.32, 0.88, severity)
			if randf() < stumble_chance:
				trigger_leg_stumble(move_dir, leg_p >= 0.78)
			else:
				_leg_stumble_cooldown = 1.2
	else:
		_leg_instability_accum = maxf(0.0, _leg_instability_accum - delta * 0.85)


## Dispara un tropiezo / fallo físico de pierna por dolor acumulado en las piernas (jugador o NPC).
func trigger_leg_stumble(stumble_dir: Vector3, severe_buckle: bool = false) -> void:
	if owner_body == null or not is_alive() or _leg_stumble_cooldown > 0.0:
		return
	var is_self_boss: bool = _is_node_boss(owner_body)
	var is_npc: bool = (target_group == &"player")
	_leg_stumble_cooldown = randf_range(3.2, 4.8) if not is_npc else randf_range(2.4, 3.8)
	_leg_instability_accum = 0.0

	var dir: Vector3 = Vector3(stumble_dir.x, 0.0, stumble_dir.z)
	if dir.length_squared() < 0.01:
		dir = _get_forward_dir()
	else:
		dir = dir.normalized()

	_cancel_active_attack()
	_combo_hits_landed = 0
	var bal_loss: float = 20.0 if severe_buckle else 13.0
	_set_structure(current_structure - bal_loss)
	_knockback_velocity = dir * (3.2 if severe_buckle else 2.2)

	if visual_root != null:
		var anim: ProceduralStickmanAnimator = visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator
		if anim != null:
			anim.play_env_interaction(&"pain_leg_stumble", 0.44 if severe_buckle else 0.36)

	SoundManager.play_sfx_3d(&"footstep_wet", owner_body.global_position + Vector3(0.0, 0.15, 0.0), 1.5, 0.76, 80)
	SoundManager.play_sfx_3d(&"pain_light", owner_body.global_position + Vector3(0.0, 1.50, 0.0), -0.5, 1.0, 220)

	# Si un NPC normal tiene dolor crítico de piernas y poco equilibrio, se tropieza y cae a la lona
	if is_npc and not is_self_boss and severe_buckle and current_structure <= max_structure * 0.36:
		var kd_dur: float = knockdown_duration * 0.88
		_knockdown_total_duration = kd_dur
		_state_timer = kd_dur
		_set_state(CombatEnums.CombatState.KNOCKED_DOWN)
		balance_lost.emit(CombatEnums.BalanceLossDirection.FORWARD, true)
	else:
		_set_state(CombatEnums.CombatState.STUNNED)
		_stun_total_duration = (0.34 if not is_npc else 0.50) if not severe_buckle else (0.42 if not is_npc else 0.64)
		if is_self_boss:
			_stun_total_duration *= 0.65
		_state_timer = _stun_total_duration

	camera_impact_impulse.emit(0.32 if severe_buckle else 0.20)
	leg_stumble_triggered.emit(dir, severe_buckle)


## Factor de potencia para contraataques `[ E ]`:
## alto cuando estás fresco y entero (-> Incapacitación); cae si estás cansado, herido o recién golpeado.
func get_counter_power_factor() -> float:
	var sr: float = get_stamina_ratio()
	var hr: float = clampf(current_hp / maxf(1.0, max_hp), 0.0, 1.0)
	var br: float = clampf(current_structure / maxf(1.0, max_structure), 0.0, 1.0)
	var factor: float = 0.55 + sr * 0.34 + hr * 0.14 + br * 0.12
	if sr < 0.28:
		factor -= 0.28
	if hr < 0.32:
		factor -= 0.20
	if _recent_damage_timer > 0.0:
		factor -= 0.34
	return clampf(factor, 0.30, 1.20)


func get_counter_weakness_reason() -> String:
	if _recent_damage_timer > 0.0:
		return "ATURDIDO"
	if get_stamina_ratio() < 0.28:
		return "CANSADO"
	if (current_hp / maxf(1.0, max_hp)) < 0.32:
		return "MUY HERIDO"
	return ""


func restore_stamina(amount: float) -> void:
	if amount <= 0.0:
		return
	_set_stamina(current_stamina + amount)


func get_damage_status() -> CombatEnums.DamageStatus:
	if current_state in [
		CombatEnums.CombatState.DEAD,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
	] or current_hp <= 0.0:
		return CombatEnums.DamageStatus.INCAPACITATED
	var hp_ratio: float = current_hp / maxf(1.0, max_hp)
	if hp_ratio >= 0.80:
		return CombatEnums.DamageStatus.INTACT
	if hp_ratio >= 0.55:
		return CombatEnums.DamageStatus.BRUISED
	if hp_ratio >= 0.30:
		return CombatEnums.DamageStatus.DAMAGED
	return CombatEnums.DamageStatus.CRITICAL


## Permite retroceder tambaleándose durante la fase de recuperación del stun o (en el jugador) sin equilibrio.
func can_stagger_move() -> bool:
	if current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
		return target_group == &"enemies"
	if current_state != CombatEnums.CombatState.STUNNED:
		return false
	return _state_timer <= maxf(0.14, _stun_total_duration * 0.68)


## True cuando el luchador perdió todo el equilibrio o está tambaleando en situación crítica.
func is_in_critical_balance() -> bool:
	if current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
		return true
	if current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.WALL_SLAMMED]:
		return current_structure <= max_structure * 0.22
	return false


## Dispara una micro-oportunidad de reflejo (breve slow-mo orgánico) si un rival ataca mientras estás sin equilibrio.
func notify_critical_incoming_opportunity() -> void:
	if not is_alive() or target_group != &"enemies":
		return
	if current_state != CombatEnums.CombatState.STRUCTURE_BROKEN or _critical_slowmo_used:
		return
	_critical_slowmo_used = true
	_trigger_counter_slowmo(0.58, 0.40)


func find_stealth_takedown_candidate() -> Node3D:
	if takedown_locked or owner_body == null or not is_inside_tree():
		return null
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: Node3D = null
	var best_dist: float = 2.2
	for node: Node in tree.get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		if _is_node_boss(node):
			continue
		var cand: Node3D = node as Node3D
		if not cand.has_method(&"get_threat_profile"):
			continue
		var prof_var: Variant = cand.call(&"get_threat_profile")
		if not (prof_var is Dictionary):
			continue
		var prof: Dictionary = prof_var as Dictionary
		if not bool(prof.get("alive", false)):
			continue
		if not bool(prof.get("is_unaware_for_stealth", false)):
			continue
		var dist: float = owner_body.global_position.distance_to(cand.global_position)
		if dist <= best_dist:
			best_dist = dist
			best = cand
	return best


func try_stealth_takedown() -> bool:
	if not is_alive() or not can_attack():
		return false
	var victim: Node3D = find_stealth_takedown_candidate()
	if victim == null or _is_node_boss(victim):
		return false

	soft_lock_target = victim
	_face_target_instantly(victim)
	_perform_magnetic_lunge(victim, 0.95, 0.14)

	_set_state(CombatEnums.CombatState.TAKEDOWN_ATTACKER)
	_state_timer = 0.45
	takedown_started.emit(owner_body, victim)

	var victim_combat: CombatComponent = _get_combat_component(victim)
	if victim_combat != null:
		victim_combat.enter_takedown_victim_state(0.50)

	get_tree().create_timer(0.28).timeout.connect(func() -> void:
		if not is_alive() or not is_instance_valid(victim):
			return
		var silent_ko: AttackData = AttackData.new()
		silent_ko.attack_id = &"stealth_silent_ko"
		silent_ko.display_name = "Noqueo Sigiloso"
		silent_ko.attack_type = CombatEnums.AttackType.TAKEDOWN
		silent_ko.attack_height = CombatEnums.AttackHeight.HIGH
		silent_ko.hp_damage = 999.0
		silent_ko.structure_damage = 100.0
		silent_ko.guard_break = true
		silent_ko.knockback_force = 2.2
		var dir: Vector3 = (victim.global_position - owner_body.global_position).normalized()
		if victim.has_method(&"receive_hit"):
			victim.call(&"receive_hit", owner_body, silent_ko, dir)
		camera_impact_impulse.emit(0.45)
		stealth_takedown_executed.emit(owner_body, victim)
		takedown_finished.emit(owner_body, victim)
	)
	return true


func can_attack() -> bool:
	if current_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
	]:
		return true
	# Fluidez Arkham/Sifu: encadenar muy fluido durante la recuperación de golpes ligeros/combo;
	# si estás cansado/sin estamina o tras un Raw KO, la recuperación pesa más y el ritmo se frena.
	if current_state == CombatEnums.CombatState.RECOVERY and active_attack != null:
		var is_raw_ko_rec: bool = bool(active_attack.get_meta(&"stationary_ko_strike", false))
		var base_cancel: float = 0.34 if is_raw_ko_rec else (0.68 if active_attack.attack_type == CombatEnums.AttackType.HEAVY else 0.88)
		var fatigue_damp: float = lerpf(1.0, 0.62, get_stamina_fatigue_factor())
		return _state_timer <= active_attack.recovery_time * base_cancel * fatigue_damp
	# Permitir conectar golpe fluido saliendo del esquive / paso rápido de combate (Dodge -> KO rápido!)
	if current_state == CombatEnums.CombatState.DODGING and _state_timer <= 0.115:
		return true
	return false


func can_cancel_into_defense() -> bool:
	if current_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
	]:
		return true
	if current_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.RECOVERY]:
		return active_attack != null and active_attack.cancellable_to_defense
	return false


func is_guarding() -> bool:
	return current_state in [
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
	]


func set_guarding(active: bool, is_fresh_press: bool = false) -> void:
	if not is_alive():
		return
	if active:
		if current_state == CombatEnums.CombatState.GUARDING:
			return
		# En situación crítica sin equilibrio: SOLO se permite levantar un Parry reactivo justo al llegar un ataque
		if is_in_critical_balance():
			if not is_fresh_press or dodge_component == null or not dodge_component.has_active_incoming_threat():
				return
			_cancel_active_attack()
			_guard_pressed_at_msec = Time.get_ticks_msec()
			_critical_parry_guard_timer = 0.30
			_set_state(CombatEnums.CombatState.GUARDING)
			return
		if not can_cancel_into_defense():
			return
		cancel_slip_approach()
		_cancel_active_attack()
		_guard_pressed_at_msec = Time.get_ticks_msec()
		_critical_parry_guard_timer = 0.0
		_set_state(CombatEnums.CombatState.GUARDING)
	else:
		if current_state == CombatEnums.CombatState.GUARDING and _critical_parry_guard_timer <= 0.0:
			_set_state(CombatEnums.CombatState.IDLE)


## Activa o refresca la ventana exacta de Parry perfecto para la IA del Jefe justo antes del impacto.
## Cuando `allow_from_stun` es true, un Jefe en buen estado puede romper un combo del jugador desde STUNNED/RECOVERY.
func arm_ai_parry(allow_from_stun: bool = false) -> bool:
	if not is_alive():
		return false
	var can_break_combo: bool = allow_from_stun and current_state in [
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.RECOVERY,
		CombatEnums.CombatState.STARTUP,
	]
	if current_state != CombatEnums.CombatState.GUARDING and not can_cancel_into_defense() and not can_break_combo:
		return false
	_cancel_active_attack()
	_knockback_velocity = Vector3.ZERO
	_guard_pressed_at_msec = Time.get_ticks_msec()
	_critical_parry_guard_timer = 0.0
	_set_state(CombatEnums.CombatState.GUARDING)
	return true


func request_light_attack(input_dir_world: Vector3, aimed_height: int = -1, preferred_target: Node3D = null) -> bool:
	if not is_alive() or current_moveset == null:
		return false

	# Prioridad: si hay ventana de contraataque abierta tras Esquive limpio o Bloqueo de golpe suave del Boss
	if dodge_component != null and dodge_component.counter_ready:
		var counter_info: Dictionary = dodge_component.consume_counter_window()
		var counter_target_node: Node3D = counter_info.get("target", null) as Node3D
		# Si el objetivo es un Jefe EN BUEN ESTADO, no se permite contraataque: ejecuta golpe normal limpio tras esquivar
		if not _is_healthy_boss(counter_target_node):
			if not consume_stamina(light_attack_stamina_cost * 0.75):
				if dodge_component != null:
					dodge_component.show_counter_feedback_failure("¡SIN ESTAMINA!")
				return false
			var maneuver: CombatEnums.DodgeManeuver = counter_info.get("maneuver", CombatEnums.DodgeManeuver.NONE) as CombatEnums.DodgeManeuver
			var counter_atk: AttackData = current_moveset.get_counter_attack(maneuver)
			if target_group == &"enemies":
				_trigger_counter_slowmo(0.42, minf(counter_slowmo_duration, 0.46))
			return _begin_attack(counter_atk, input_dir_world, counter_target_node)

	if not can_attack():
		# Encolar el golpe (input buffer) conservando la zona exacta del cuerpo que estás apuntando con el mouse
		if current_state in [CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY, CombatEnums.CombatState.COUNTERING, CombatEnums.CombatState.DODGING]:
			_buffered_attack_kind = 1
			_buffered_attack_dir = input_dir_world
			_buffered_attack_height = aimed_height
			_buffered_attack_target = preferred_target
			_buffered_attack_timer = 0.25
		return false

	# Si ya está entrando haciendo slips hacia el rival, actualizar el golpe encolado sin reiniciar
	if _slip_approach_active:
		_slip_approach_is_heavy = false
		_slip_approach_aimed_height = aimed_height
		_slip_approach_input_dir = input_dir_world
		return true

	var base_atk: AttackData = current_moveset.get_light_attack(_combo_step_light)
	var target_preview: Node3D = preferred_target if (preferred_target != null and is_instance_valid(preferred_target) and owner_body != null and owner_body.global_position.distance_to(preferred_target.global_position) <= maxf(base_atk.magnet_range, 5.2)) else find_soft_lock_target(input_dir_world, base_atk.magnet_range)

	# Adaptación real por distancia (jugador): si el rival apuntado está lejos (> 2.20m), acercarse con slips rítmicos
	# y guardia cerrada a velocidad humana en lugar de teletransportarse; si está cerca, soltar golpe rápido de inmediato.
	if target_group == &"enemies" and target_preview != null and is_instance_valid(target_preview) and owner_body != null:
		var is_wep_l: bool = current_moveset != null and current_moveset.is_weapon_moveset
		var close_thresh_l: float = 2.45 if is_wep_l else 2.20
		var flat_d_l: float = Vector2(target_preview.global_position.x - owner_body.global_position.x, target_preview.global_position.z - owner_body.global_position.z).length()
		var dy_l: float = absf(target_preview.global_position.y - owner_body.global_position.y)
		if flat_d_l > close_thresh_l and flat_d_l <= 5.4 and dy_l <= 2.2:
			_begin_slip_approach(target_preview, false, aimed_height, input_dir_world)
			return true

	# Los golpes ligeros SIEMPRE salen incluso con poca estamina (solo salen más cansados/débiles)
	var wound_cost_mult: float = lerpf(1.0, 1.28, get_wound_difficulty_factor())
	var light_cost: float = light_attack_stamina_cost * wound_cost_mult
	if current_stamina >= light_cost:
		consume_stamina(light_cost)
	else:
		drain_stamina(current_stamina)

	var final_atk: AttackData = _resolve_situational_attack(false, target_preview, base_atk, aimed_height)
	_combo_step_light += 1
	_combo_light_heights.append(int(final_atk.attack_height))
	if _combo_light_heights.size() > 4:
		_combo_light_heights.pop_front()
	_heavy_ko_chain_step = 0
	_last_attack_was_heavy = false
	_combo_reset_timer = maxf(current_moveset.combo_reset_time, 1.38)
	return _begin_attack(final_atk, input_dir_world, target_preview)


func request_heavy_attack(input_dir_world: Vector3, aimed_height: int = -1, preferred_target: Node3D = null) -> bool:
	if not is_alive() or current_moveset == null:
		return false
	if not can_attack():
		if current_state in [CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY, CombatEnums.CombatState.COUNTERING, CombatEnums.CombatState.DODGING]:
			_buffered_attack_kind = 2
			_buffered_attack_dir = input_dir_world
			_buffered_attack_height = aimed_height
			_buffered_attack_target = preferred_target
			_buffered_attack_timer = 0.28
		return false

	if _slip_approach_active:
		_slip_approach_is_heavy = true
		_slip_approach_aimed_height = aimed_height
		_slip_approach_input_dir = input_dir_world
		return true

	var base_atk: AttackData = current_moveset.get_heavy_attack(_combo_step_heavy)
	var target_preview: Node3D = preferred_target if (preferred_target != null and is_instance_valid(preferred_target) and owner_body != null and owner_body.global_position.distance_to(preferred_target.global_position) <= maxf(base_atk.magnet_range, 5.2)) else find_soft_lock_target(input_dir_world, base_atk.magnet_range)

	if target_group == &"enemies" and target_preview != null and is_instance_valid(target_preview) and owner_body != null:
		var is_wep_h: bool = current_moveset != null and current_moveset.is_weapon_moveset
		var close_thresh_h: float = 2.45 if is_wep_h else 2.20
		var flat_d_h: float = Vector2(target_preview.global_position.x - owner_body.global_position.x, target_preview.global_position.z - owner_body.global_position.z).length()
		var dy_h: float = absf(target_preview.global_position.y - owner_body.global_position.y)
		if flat_d_h > close_thresh_h and flat_d_h <= 5.4 and dy_h <= 2.2:
			_begin_slip_approach(target_preview, true, aimed_height, input_dir_world)
			return true

	var final_atk: AttackData = _build_situational_knockout_attack(base_atk, target_preview, aimed_height)
	var was_combo_ko: bool = bool(final_atk.get_meta(&"is_combo_ko", false))

	var base_cost: float = heavy_attack_stamina_cost if was_combo_ko else raw_ko_stamina_cost
	var heavy_cost: float = base_cost * lerpf(1.0, 1.28, get_wound_difficulty_factor())
	if not consume_stamina(heavy_cost):
		if dodge_component != null and target_group == &"enemies":
			dodge_component.show_counter_feedback_failure("¡SIN ESTAMINA PARA NOCAUT!")
		return false

	# Si el Clic Derecho aprovechó la ventana de esquive limpio, consumirla
	if dodge_component != null and dodge_component.counter_ready and bool(final_atk.get_meta(&"consumed_evade_counter", false)):
		dodge_component.consume_counter_window()

	_combo_step_heavy += 1
	_last_attack_was_heavy = true
	if was_combo_ko:
		_heavy_ko_chain_step += 1
		_combo_step_light = 0
		_combo_light_heights.clear()
		_recent_evade_timer = 0.0
		_recent_evade_maneuver = CombatEnums.DodgeManeuver.NONE
		_recent_vault_timer = 0.0
		_recent_parry_timer = 0.0
	else:
		_heavy_ko_chain_step = 0
		_combo_step_light = 0
		_combo_light_heights.clear()
		_combo_hits_landed = 0
	_combo_reset_timer = current_moveset.combo_reset_time
	return _begin_attack(final_atk, input_dir_world, target_preview)


func request_custom_attack(attack_data: AttackData, input_dir_world: Vector3, forced_target: Node3D = null) -> bool:
	if not is_alive() or attack_data == null or not can_attack():
		return false
	return _begin_attack(attack_data, input_dir_world, forced_target)


func request_dodge(input_dir_world: Vector3) -> CombatEnums.DodgeManeuver:
	if not is_alive() or dodge_component == null:
		return CombatEnums.DodgeManeuver.NONE
	if not can_cancel_into_defense():
		return CombatEnums.DodgeManeuver.NONE
	cancel_slip_approach()
	_cancel_active_attack()
	return dodge_component.request_dodge(input_dir_world)


func request_duck() -> CombatEnums.DodgeManeuver:
	if not is_alive() or dodge_component == null:
		return CombatEnums.DodgeManeuver.NONE
	if not can_cancel_into_defense():
		return CombatEnums.DodgeManeuver.NONE
	cancel_slip_approach()
	_cancel_active_attack()
	return dodge_component.request_duck()


## Toque único de `[ESPACIO]`: finta rápida al aire, esquive situacional automático o
## ESQUIVE CRÍTICO DE RECUPERACIÓN cuando estás sin equilibrio y viene un ataque entrante.
func request_smart_tap_dodge(wasd_input: Vector2) -> bool:
	if not is_alive() or dodge_component == null:
		return false

	# RUTA DE SUPERVIVENCIA CRÍTICA (sin equilibrio):
	# SOLO permite esquivar si realmente viene un ataque/proyectil (no se puede spamear al vacío para cancelar el stun).
	if is_in_critical_balance():
		if not dodge_component.has_active_incoming_threat():
			return false
		_cancel_active_attack()
		_critical_parry_guard_timer = 0.0
		_critical_slowmo_used = false
		_is_critical_recovery_dodge = true
		var crit_res: Dictionary = dodge_component.perform_smart_tap_dodge(wasd_input, false, false, true)
		var crit_dur: float = float(crit_res.get("duration", 0.42))
		var crit_maneuver: CombatEnums.DodgeManeuver = crit_res.get("maneuver", CombatEnums.DodgeManeuver.SLIP_RIGHT) as CombatEnums.DodgeManeuver
		var crit_actor: Node3D = crit_res.get("threat_actor", null) as Node3D
		_set_state(CombatEnums.CombatState.DODGING)
		_state_timer = crit_dur
		# Recompensa inicial de apoyo al acomodar el cuerpo; el grueso del equilibrio se recupera al evadir físicamente el golpe
		if bool(crit_res.get("was_projectile", false)):
			_is_critical_recovery_dodge = false
			if not _try_trigger_critical_lucidity(true):
				_set_structure(current_structure + max_structure * 0.36)
				restore_stamina(18.0)
				if target_group == &"enemies":
					_trigger_counter_slowmo(0.46, 0.30)
		else:
			_set_structure(maxf(current_structure, max_structure * 0.14))
		if owner_body != null:
			SoundManager.play_sfx_3d(&"whoosh_light", owner_body.global_position + Vector3(0.0, 1.35, 0.0), 1.0, 1.12, 90)
		critical_recovery_evade.emit(crit_maneuver, crit_actor)
		return true

	if current_state in [
		CombatEnums.CombatState.DODGING,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.DEAD,
	]:
		return false

	# Permitir cancelar incluso en medio de un golpe para esquivar un jab/cross a tiempo hacia un costado
	var was_mid_attack: bool = current_state in [
		CombatEnums.CombatState.STARTUP,
		CombatEnums.CombatState.ACTIVE,
		CombatEnums.CombatState.RECOVERY,
	]
	if was_mid_attack and active_attack != null and active_attack.attack_type == CombatEnums.AttackType.HEAVY and current_state == CombatEnums.CombatState.ACTIVE:
		return false

	if not has_stamina(3.5):
		return false

	var is_advancing: bool = false
	if owner_body != null and visual_root != null:
		var local_v: Vector3 = visual_root.global_transform.basis.inverse() * owner_body.velocity
		is_advancing = local_v.z < -0.55

	_cancel_active_attack()
	_is_critical_recovery_dodge = false
	var res: Dictionary = dodge_component.perform_smart_tap_dodge(wasd_input, was_mid_attack, is_advancing, false)
	var dur: float = float(res.get("duration", 0.25))
	var had_threat: bool = bool(res.get("had_threat", false))
	_recent_evade_maneuver = res.get("maneuver", CombatEnums.DodgeManeuver.SLIP_RIGHT) as CombatEnums.DodgeManeuver
	_recent_evade_timer = maxf(_recent_evade_timer, dur + 0.72)

	drain_stamina(5.0 if had_threat else 3.5)
	_set_state(CombatEnums.CombatState.DODGING)
	_state_timer = dur
	return true


## Paso explosivo 360° de combate al pulsar `[Shift]` una sola vez:
## Mantiene la guardia y la orientación hacia el objetivo mientras esquiva rápidamente hacia cualquier dirección.
func request_combat_dash(local_dir_2d: Vector2, dash_duration: float = 0.24) -> bool:
	if not is_alive() or dodge_component == null:
		return false

	# Ruta crítica (sin equilibrio): permite escapar con paso rápido solo si hay un ataque/proyectil entrante real
	if is_in_critical_balance():
		if not dodge_component.has_active_incoming_threat():
			return false
		_cancel_active_attack()
		_critical_parry_guard_timer = 0.0
		_critical_slowmo_used = false
		_is_critical_recovery_dodge = true
		var crit_res: Dictionary = dodge_component.perform_combat_step_dash(local_dir_2d, dash_duration, true)
		var crit_dur: float = float(crit_res.get("duration", dash_duration))
		var crit_maneuver: CombatEnums.DodgeManeuver = crit_res.get("maneuver", CombatEnums.DodgeManeuver.STEP_BACK) as CombatEnums.DodgeManeuver
		var crit_actor: Node3D = crit_res.get("threat_actor", null) as Node3D
		_set_state(CombatEnums.CombatState.DODGING)
		_state_timer = crit_dur
		if bool(crit_res.get("was_projectile", false)):
			_is_critical_recovery_dodge = false
			if not _try_trigger_critical_lucidity(true):
				_set_structure(current_structure + max_structure * 0.36)
				restore_stamina(18.0)
				if target_group == &"enemies":
					_trigger_counter_slowmo(0.46, 0.30)
		else:
			_set_structure(maxf(current_structure, max_structure * 0.14))
		if owner_body != null:
			SoundManager.play_sfx_3d(&"whoosh_light", owner_body.global_position + Vector3(0.0, 1.35, 0.0), 1.0, 1.14, 90)
		critical_recovery_evade.emit(crit_maneuver, crit_actor)
		return true

	if current_state in [
		CombatEnums.CombatState.DODGING,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.DEAD,
	]:
		return false

	var was_mid_attack: bool = current_state in [
		CombatEnums.CombatState.STARTUP,
		CombatEnums.CombatState.ACTIVE,
		CombatEnums.CombatState.RECOVERY,
	]
	if was_mid_attack and active_attack != null and active_attack.attack_type == CombatEnums.AttackType.HEAVY and current_state == CombatEnums.CombatState.ACTIVE:
		return false

	if not has_stamina(6.0):
		return false

	_cancel_active_attack()
	_is_critical_recovery_dodge = false
	var res: Dictionary = dodge_component.perform_combat_step_dash(local_dir_2d, dash_duration, false)
	var dur: float = float(res.get("duration", dash_duration))
	var had_threat: bool = bool(res.get("had_threat", false))
	_recent_evade_maneuver = res.get("maneuver", CombatEnums.DodgeManeuver.STEP_BACK) as CombatEnums.DodgeManeuver
	_recent_evade_timer = maxf(_recent_evade_timer, dur + 0.75)

	var dash_drain: float = (7.5 if had_threat else 6.5) * lerpf(1.0, 1.28, get_wound_difficulty_factor())
	drain_stamina(dash_drain)
	_set_state(CombatEnums.CombatState.DODGING)
	_state_timer = dur
	return true


func try_parry_incoming() -> bool:
	return try_arkham_counter()


## Contraataque táctico de LLAVE / AGARRE DE BRAZO en 3 fases fluidas al pulsar `[ E ]` en ventana activa:
## Fase 0 (0.00s): Atrapa el antebrazo/muñeca del golpe entrante.
## Fase 1 (0.17s): Aplica torsión / palanca al brazo forzando al rival a doblarse (`GRAPPLED_VICTIM`).
## Fase 2 (0.36s): Resuelve la llave (empuje/separación + stun breve, o incapacitación solo si ya estaba muy dañado).
## Consume Estamina y penaliza spamear `[ E ]` al vacío.
func try_arkham_counter() -> bool:
	if not is_alive() or dodge_component == null:
		return false
	if current_state in [
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.COUNTER_WHIFF,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.DEAD,
	]:
		return false

	# Si acaba de bloquear un golpe suave de un Jefe con poco equilibrio -> [E] ejecuta contraataque directo
	var block_opp: Dictionary = dodge_component.consume_block_counter_opportunity()
	if not block_opp.is_empty():
		var blk_attacker: Node3D = block_opp.get("attacker", null) as Node3D
		var blk_plan: Dictionary = block_opp.get("plan", {}) as Dictionary
		if blk_attacker != null and is_instance_valid(blk_attacker) and not blk_plan.is_empty():
			if not has_stamina(counter_lock_stamina_cost * 0.75):
				dodge_component.show_counter_feedback_failure("¡SIN ESTAMINA!")
				return true
			return _execute_arkham_counter_on(blk_attacker, blk_plan)

	if not dodge_component.has_active_incoming_threat():
		return false

	# Los ataques de un Jefe en buen estado (y patadas) NO se pueden contraatacar con [E]: solo esquivar [ESPACIO]
	if dodge_component.is_most_urgent_threat_uncounterable():
		dodge_component.show_counter_feedback_failure("¡SOLO ESQUIVAR!")
		return true

	# Prioridad: si viene un objeto/arma lanzado en el aire, `[E]` lo esquiva limpiamente antes de que llegue (0 daño)
	var proj_evade: Dictionary = dodge_component.try_evade_incoming_projectile()
	if not proj_evade.is_empty():
		_cancel_active_attack()
		_set_state(CombatEnums.CombatState.DODGING)
		_state_timer = 0.34
		restore_stamina(10.0)
		_set_structure(current_structure + max_structure * 0.14)
		if target_group == &"enemies":
			_trigger_counter_slowmo(0.55, 0.28)
		return true

	if not has_stamina(counter_lock_stamina_cost * 0.85):
		dodge_component.show_counter_feedback_failure("¡SIN ESTAMINA!")
		return true

	var opportunity: Dictionary = dodge_component.consume_arkham_counter_opportunity()
	if opportunity.is_empty():
		return false

	var attacker: Node3D = opportunity.get("attacker", null) as Node3D
	var plan: Dictionary = opportunity.get("plan", {}) as Dictionary
	if attacker == null or not is_instance_valid(attacker) or plan.is_empty():
		return false

	# Doble garantía: un Jefe en buen estado jamás puede ser contraatacado con [E]
	if _is_healthy_boss(attacker):
		dodge_component.show_counter_feedback_failure("¡SOLO ESQUIVAR!")
		return true

	# Si el Jefe ya se adaptó a que spameas contraataques [E], puede ROMPER tu agarre y devolverte una patada/golpe
	if attacker is EnemyAIController and (attacker as EnemyAIController).try_break_player_counter(owner_body):
		drain_stamina(counter_lock_stamina_cost * 0.75)
		_set_structure(current_structure - 14.0)
		_cancel_active_attack()
		_set_state(CombatEnums.CombatState.STUNNED)
		_stun_total_duration = 0.42
		_state_timer = 0.42
		if owner_body != null:
			var push_back: Vector3 = owner_body.global_position - attacker.global_position
			push_back.y = 0.0
			_knockback_velocity = (push_back.normalized() if push_back.length_squared() > 0.01 else -_get_forward_dir()) * 3.2
			SoundManager.play_sfx_3d(&"block_impact", owner_body.global_position + Vector3(0.0, 1.32, 0.0), 2.5, 0.90, 80)
		dodge_component.show_counter_feedback_failure("¡CONTRA ROTA!")
		camera_impact_impulse.emit(0.42)
		return true

	return _execute_arkham_counter_on(attacker, plan)


func _execute_arkham_counter_on(attacker: Node3D, plan: Dictionary) -> bool:

	# Consumir estamina por ejecutar la llave de brazo
	drain_stamina(counter_lock_stamina_cost)
	_stamina_regen_delay_timer = (stats.stamina_regen_delay if stats != null else 0.85) + 0.30

	# Cancelar cualquier ataque propio en curso para atrapar el brazo con fluidez
	_cancel_active_attack()
	if env_component != null and env_component.has_held_small_prop():
		env_component.drop_held_small_prop()
	soft_lock_target = attacker
	_face_target_instantly(attacker)

	var style: CombatEnums.CounterStyle = plan.get("style", CombatEnums.CounterStyle.ARM_TRAP_TAKEDOWN) as CombatEnums.CounterStyle
	var is_ko: bool = bool(plan.get("is_ko_finisher", false))

	# CONDICIÓN 1 CUMPLIDA (el NPC atacó y el jugador presionó [E] a tiempo).
	# Ahora verificamos CONDICIÓN 2: ¿hay un objeto adyacente (prop pequeño, mesa, caja, barandal, puerta o pared) cerca?
	if env_component != null and not _is_node_boss(attacker):
		# 2A. Objeto pequeño adyacente (botella, ladrillo, extintor, caja de herramientas) -> golpe brutal con el objeto en contraataque!
		var adj_prop: ThrowableProp = env_component.find_adjacent_counter_prop(owner_body.global_position, attacker.global_position, 2.10)
		var slam_surf: Dictionary = env_component.find_environmental_slam_surface(attacker.global_position, _get_forward_dir(), 3.05)
		var has_surf: bool = bool(slam_surf.get("found", false))
		var surf_dist: float = float(slam_surf.get("dist", 99.0)) if has_surf else 99.0
		if adj_prop != null and (not has_surf or owner_body.global_position.distance_to(adj_prop.global_position) <= surf_dist + 0.35):
			if _try_environmental_prop_counter_smash(attacker, adj_prop):
				return true
		# 2B. Mesa, caja, barandal, puerta o pared adyacente -> redirigir el golpe y estampar contra el objeto!
		if has_surf and style != CombatEnums.CounterStyle.LEDGE_THROW_COUNTER:
			if try_environmental_grapple_slam(attacker, slam_surf, true):
				return true

	# COMBINACIÓN CREATIVA CON OBJETO GRANDE CERCANO (respaldo para jefes / casos especiales):
	# el contraataque lo estampa contra el objeto o lo empuja contra el objeto y remata al rebote!
	var env_obs: InteractiveObstacle = null
	var env_combo_mode: int = 0 # 0 = normal, 1 = estampa contra objeto, 2 = empuje contra objeto + golpe de remate KO
	if style != CombatEnums.CounterStyle.LEDGE_THROW_COUNTER and env_component != null:
		env_obs = env_component.find_nearby_large_combat_obstacle(attacker.global_position, 2.75)
		if env_obs != null and env_obs.body != null:
			_env_counter_combo_toggle = (_env_counter_combo_toggle + 1) % 2
			env_combo_mode = 1 if _env_counter_combo_toggle == 0 else 2
			plan = plan.duplicate()
			plan["env_object_combo"] = env_combo_mode
			plan["env_obstacle"] = env_obs
			plan["title"] = "★ ESTAMPA CONTRA OBJETO" if env_combo_mode == 1 else "★ EMPUJE + REMATE KO"
			var att_c_check: CombatComponent = _get_combat_component(attacker)
			if att_c_check != null and not _is_node_boss(attacker):
				var low_hp_or_bal: bool = (att_c_check.current_hp <= att_c_check.max_hp * 0.58) or (att_c_check.current_structure <= att_c_check.max_structure * 0.45)
				if low_hp_or_bal:
					is_ko = true
					plan["is_ko_finisher"] = true
					plan["hp_damage"] = maxf(float(plan.get("hp_damage", 16.0)) + 28.0, att_c_check.current_hp + 20.0)
				else:
					plan["hp_damage"] = float(plan.get("hp_damage", 14.0)) + (24.0 if env_combo_mode == 1 else 28.0)
				plan["structure_damage"] = float(plan.get("structure_damage", 34.0)) + 52.0
				plan["causes_knockdown"] = is_ko or env_combo_mode == 1

	var total_lock_time: float = 0.52 if env_combo_mode > 0 else (0.56 if is_ko else 0.50)

	# Sincronizar al rival dentro de la llave (`GRAPPLED_VICTIM`)
	var attacker_combat: CombatComponent = _get_combat_component(attacker)
	if attacker_combat != null:
		attacker_combat.enter_grappled_victim_phase(0, total_lock_time + 0.08, owner_body)

	_set_state(CombatEnums.CombatState.COUNTERING)
	_state_timer = total_lock_time
	counter_choreography_phase.emit(style, 0)
	arkham_counter_executed.emit(attacker, plan)
	# Breve cámara lenta orgánica en tiempo real (~0.55s) para resaltar la reacción y llave del contraataque
	if target_group == &"enemies":
		_trigger_counter_slowmo(counter_slowmo_scale, 0.65 if is_ko else counter_slowmo_duration)

	# Paso natural de cierre para sujetar el brazo del rival a distancia real de agarre (1.02m)
	_perform_magnetic_lunge(attacker, 1.02, 0.13)

	# Fase 1 (0.15s): Torsión de muñeca/codo o empujón inicial directo contra el objeto grande
	get_tree().create_timer(0.15).timeout.connect(func() -> void:
		if not is_alive() or current_state != CombatEnums.CombatState.COUNTERING or not is_instance_valid(attacker):
			return
		_face_target_instantly(attacker)
		counter_choreography_phase.emit(style, 1)
		if attacker_combat != null and attacker_combat.is_alive():
			attacker_combat.advance_grappled_victim_phase(1)
		if env_combo_mode == 2 and env_obs != null and is_instance_valid(env_obs) and env_obs.body != null:
			# Empuja al rival de espaldas contra la caja grande antes de rematarlo al rebote
			var to_o: Vector3 = env_obs.body.global_position - attacker.global_position
			to_o.y = 0.0
			var to_o_dir: Vector3 = to_o.normalized() if to_o.length_squared() > 0.01 else _get_forward_dir()
			env_obs.apply_physical_impact(to_o_dir, 1.45, 30.0)
			SoundManager.play_sfx_3d(&"wall_slam", env_obs.body.global_position + Vector3(0.0, 0.65, 0.0), 1.0, 0.90, 90)
			camera_impact_impulse.emit(0.38)
		else:
			camera_impact_impulse.emit(0.24)
	)

	# Fase 2 (0.33s): Resolución — estampa brutal contra la caja, remate al rebote o llave estándar
	get_tree().create_timer(0.33).timeout.connect(func() -> void:
		if not is_alive() or not is_instance_valid(attacker):
			return
		_face_target_instantly(attacker)
		counter_choreography_phase.emit(style, 2)
		if attacker_combat != null and attacker_combat.is_alive():
			attacker_combat.advance_grappled_victim_phase(2)
		if env_combo_mode == 1 and env_obs != null and is_instance_valid(env_obs) and env_obs.body != null:
			var slam_d: Vector3 = env_obs.body.global_position - owner_body.global_position
			slam_d.y = 0.0
			var slam_n: Vector3 = slam_d.normalized() if slam_d.length_squared() > 0.01 else _get_forward_dir()
			env_obs.apply_physical_impact(slam_n, 1.95, 54.0)
			SoundManager.play_sfx_3d(&"wall_slam", env_obs.body.global_position + Vector3(0.0, 0.72, 0.0), 2.5, 0.84, 110)
			SoundManager.play_sfx_3d(&"punch_heavy", attacker.global_position + Vector3(0.0, 1.25, 0.0), 2.0, 0.88, 100)
		elif env_combo_mode == 2:
			SoundManager.play_sfx_3d(&"punch_heavy", attacker.global_position + Vector3(0.0, 1.38, 0.0), 3.0, 0.86, 120)
		_deliver_arkham_counter_impact(attacker, plan)
	)
	return true


## Contraataque ambiental con objeto pequeño adyacente (botella, ladrillo, extintor, caja de herramientas).
## SOLO puede ocurrir cuando se cumplen las 2 condiciones: contraataque [E] a tiempo + objeto adyacente cerca.
func _try_environmental_prop_counter_smash(victim: Node3D, prop: ThrowableProp) -> bool:
	if owner_body == null or victim == null or not is_instance_valid(victim) or prop == null or not is_instance_valid(prop):
		return false
	var victim_combat: CombatComponent = _get_combat_component(victim)
	if victim_combat == null or not victim_combat.is_alive():
		return false

	prop.is_claimed = true
	prop.set_held_in_hand(true, owner_body)
	var total_dur: float = 0.54
	soft_lock_target = victim
	_face_target_instantly(victim)
	_set_state(CombatEnums.CombatState.COUNTERING)
	_state_timer = total_dur
	victim_combat.enter_grappled_victim_phase(0, total_dur + 0.08, owner_body)
	_perform_magnetic_lunge(victim, 1.04, 0.14)

	var prop_title: String = "★ CONTRA CON %s" % prop.display_name.to_upper()
	counter_choreography_phase.emit(CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS, 0)
	arkham_counter_executed.emit(victim, {"title": prop_title, "env_object_combo": 1})
	if target_group == &"enemies":
		_trigger_counter_slowmo(counter_slowmo_scale, 0.42)

	var att_anim: ProceduralStickmanAnimator = visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator if visual_root != null else null
	if att_anim != null:
		att_anim.play_env_interaction(&"env_slam_crate", total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		prop.set_held_in_hand(false, owner_body)
		prop.is_claimed = false
		return false

	# Mover brevemente el prop hacia la mano derecha y estrellarlo en el rostro del atacante en el pico del contraataque
	var hand_pos: Vector3 = owner_body.global_position + Vector3(0.0, 1.25, 0.0)
	if owner_body.has_method(&"get_socket_global_position"):
		var hp_v: Variant = owner_body.call(&"get_socket_global_position", &"hand_r")
		if hp_v is Vector3:
			hand_pos = hp_v as Vector3
	prop.global_position = hand_pos

	tree.create_timer(0.15).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_alive() or not is_instance_valid(victim):
			return
		_face_target_instantly(victim)
		counter_choreography_phase.emit(CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS, 1)
		if victim_combat != null and victim_combat.is_alive():
			victim_combat.advance_grappled_victim_phase(1)
		if is_instance_valid(prop):
			prop.global_position = victim.global_position + Vector3(0.0, 1.32, 0.0)
	)

	tree.create_timer(0.30).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_alive() or not is_instance_valid(victim):
			if is_instance_valid(prop):
				prop.set_held_in_hand(false, owner_body)
				prop.is_claimed = false
			return
		_face_target_instantly(victim)
		counter_choreography_phase.emit(CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS, 2)
		if victim_combat != null and victim_combat.is_alive():
			victim_combat.advance_grappled_victim_phase(2)

		var fx_pos: Vector3 = victim.global_position + Vector3(0.0, 1.38, 0.0)
		if is_instance_valid(prop):
			prop.global_position = fx_pos
			prop.set_held_in_hand(false, owner_body)
			prop.remaining_uses = 0
			prop.call(&"_shatter_prop")

		SoundManager.play_sfx_3d(&"wall_slam", fx_pos, 2.5, 1.18, 100)
		SoundManager.play_sfx_3d(&"punch_heavy", fx_pos, 2.5, 0.88, 100)
		camera_impact_impulse.emit(0.64)

		var vic_c: CombatComponent = _get_combat_component(victim)
		var should_ko: bool = (
			vic_c != null
			and (vic_c.current_hp <= vic_c.max_hp * 0.60 or vic_c.current_structure <= vic_c.max_structure * 0.48)
		)
		var prop_atk: AttackData = AttackData.new()
		prop_atk.attack_id = &"env_counter_prop_smash"
		prop_atk.display_name = prop_title
		prop_atk.attack_type = CombatEnums.AttackType.ENVIRONMENTAL
		prop_atk.attack_height = CombatEnums.AttackHeight.HIGH
		prop_atk.hp_damage = maxf(34.0, vic_c.current_hp + 15.0) if (should_ko and vic_c != null) else 34.0
		prop_atk.structure_damage = 84.0
		prop_atk.guard_break = true
		prop_atk.is_ko_finisher = true
		prop_atk.knockback_force = 5.8

		var push_d: Vector3 = victim.global_position - owner_body.global_position
		push_d.y = 0.0
		push_d = push_d.normalized() if push_d.length_squared() > 0.01 else _get_forward_dir()
		if victim.has_method(&"receive_hit"):
			victim.call(&"receive_hit", owner_body, prop_atk, push_d, fx_pos)
	)
	return true


## Estampa ambiental durante un CONTRAATAQUE `[E]` (exige estrictamente `from_counter == true`):
## 1) Un NPC atacó y el jugador pulsó `[E]` a tiempo.
## 2) Existe un objeto/superficie adyacente (mesa, caja, barandal, puerta o pared) cerca.
func try_environmental_grapple_slam(victim: Node3D, surface: Dictionary, from_counter: bool = false) -> bool:
	if not from_counter:
		return false
	if owner_body == null or victim == null or not is_instance_valid(victim) or not is_alive():
		return false
	if not bool(surface.get("found", false)):
		return false
	if _is_node_boss(victim):
		return false

	var victim_combat: CombatComponent = _get_combat_component(victim)
	if victim_combat == null or not victim_combat.is_alive():
		return false
	if victim_combat.current_state in [CombatEnums.CombatState.DEAD, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.TAKEDOWN_VICTIM]:
		return false

	_cancel_active_attack()
	if env_component != null and env_component.has_held_small_prop():
		env_component.drop_held_small_prop()
	if not from_counter:
		drain_stamina(14.0)
		_env_grapple_slam_cooldown = 1.45

	var surf_kind: String = str(surface.get("kind", "wall"))
	var contact_pt: Vector3 = surface.get("contact_point", victim.global_position) as Vector3
	var surf_normal: Vector3 = surface.get("surface_normal", -_get_forward_dir()) as Vector3
	surf_normal.y = 0.0
	if surf_normal.length_squared() < 0.01:
		surf_normal = -_get_forward_dir()
	else:
		surf_normal = surf_normal.normalized()
	var drive_dir: Vector3 = surface.get("drive_dir", -surf_normal) as Vector3
	drive_dir.y = 0.0
	if drive_dir.length_squared() < 0.01:
		drive_dir = -surf_normal
	else:
		drive_dir = drive_dir.normalized()

	var obs_ctrl: InteractiveObstacle = surface.get("obstacle", null) as InteractiveObstacle
	var surf_node: Node3D = surface.get("node", null) as Node3D

	# Destinos físicos exactos: víctima pegada a la cara del objeto, jugador justo detrás conduciéndola con las manos
	var victim_stand_offset: float = 0.42 if surf_kind in ["table", "crate", "railing"] else 0.50
	var victim_dest: Vector3 = Vector3(contact_pt.x, owner_body.global_position.y, contact_pt.z) + surf_normal * victim_stand_offset
	var attacker_dest: Vector3 = victim_dest - drive_dir * 0.78

	# Protección anti-clipping: asegurar que ni el jugador ni la víctima traspasen paredes/barreras durante el arrastre
	var world_slam: World3D = owner_body.get_world_3d()
	if world_slam != null and world_slam.direct_space_state != null:
		var sp_slam: PhysicsDirectSpaceState3D = world_slam.direct_space_state
		var slam_mask: int = 65 if owner_body.is_in_group(&"player") else 1
		var excl_slam: Array[RID] = [owner_body.get_rid()]
		if victim is CollisionObject3D:
			excl_slam.append((victim as CollisionObject3D).get_rid())
		var q_att: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			owner_body.global_position + Vector3(0.0, 1.0, 0.0),
			attacker_dest + Vector3(0.0, 1.0, 0.0),
			slam_mask
		)
		q_att.exclude = excl_slam
		var h_att: Dictionary = sp_slam.intersect_ray(q_att)
		if not h_att.is_empty():
			var hp_a: Vector3 = h_att["position"] as Vector3
			var back_a: Vector3 = (owner_body.global_position - attacker_dest)
			back_a.y = 0.0
			back_a = back_a.normalized() if back_a.length_squared() > 0.001 else -drive_dir
			attacker_dest = Vector3(hp_a.x, owner_body.global_position.y, hp_a.z) + back_a * 0.46
			victim_dest = attacker_dest + drive_dir * 0.74
	var carry_start_vic: Vector3 = owner_body.global_position + drive_dir * 0.74
	carry_start_vic.y = victim.global_position.y

	var carry_dur: float = clampf(owner_body.global_position.distance_to(attacker_dest) * 0.14 + 0.24, 0.28, 0.46)
	var slam_dur: float = 0.38
	var total_dur: float = carry_dur + slam_dur

	soft_lock_target = victim
	_set_state(CombatEnums.CombatState.COUNTERING)
	_state_timer = total_dur
	victim_combat.enter_grappled_victim_phase(0, total_dur + 0.10, owner_body)

	# Orientar al atacante hacia el objeto y a la víctima en la dirección de empuje
	var drive_yaw: float = atan2(-drive_dir.x, -drive_dir.z)
	if visual_root != null:
		visual_root.rotation.y = drive_yaw
	if victim is FighterBase and (victim as FighterBase).visual_root != null:
		var vic_vr: Node3D = (victim as FighterBase).visual_root
		vic_vr.rotation.y = atan2(drive_dir.x, drive_dir.z) if surf_kind == "wall" else drive_yaw

	var att_anim: ProceduralStickmanAnimator = visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator if visual_root != null else null
	var vic_anim: ProceduralStickmanAnimator = (victim as FighterBase).stickman_animator if victim is FighterBase else null
	if att_anim != null:
		att_anim.play_env_interaction(&"env_slam_grab_carry", carry_dur)
	if vic_anim != null:
		vic_anim.play_env_interaction(&"env_victim_dragged", carry_dur)

	SoundManager.play_sfx_3d(&"exert_heavy", owner_body.global_position + Vector3(0.0, 1.45, 0.0), 0.2, 0.96, 120)
	SoundManager.play_sfx_3d(&"shove_impact", victim.global_position + Vector3(0.0, 1.15, 0.0), -0.5, 1.05, 80)

	# Título descriptivo según el objeto real contra el que lo estampas
	var title_txt: String = "★ ESTAMPA CONTRA PARED"
	match surf_kind:
		"table":
			title_txt = "★ ESTAMPA CONTRA MESA"
		"crate":
			title_txt = "★ ESTAMPA CONTRA CAJA"
		"railing":
			title_txt = "★ ESTAMPA EN BARANDAL"
	arkham_counter_executed.emit(victim, {"title": title_txt, "env_object_combo": 1})

	# FASE 1: Llevar físicamente al rival hasta la cara del objeto (jugador y víctima se desplazan juntos)
	var carry_tw: Tween = create_tween()
	carry_tw.set_parallel(true)
	carry_tw.tween_property(owner_body, "global_position", attacker_dest, carry_dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	carry_tw.tween_property(victim, "global_position", victim_dest, carry_dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)

	var tree: SceneTree = get_tree()
	if tree == null:
		return true

	# FASE 2: Estampado diferenciado según superficie al llegar al objeto
	tree.create_timer(carry_dur).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_alive() or not is_instance_valid(victim):
			return
		var slam_anim_name: StringName = &"env_slam_wall"
		var vic_slam_anim: StringName = &"env_victim_slammed_wall"
		var hp_dmg: float = 28.0
		var st_dmg: float = 68.0
		match surf_kind:
			"table":
				slam_anim_name = &"env_slam_table"
				vic_slam_anim = &"env_victim_slammed_table"
				hp_dmg = 34.0
				st_dmg = 82.0
			"crate":
				slam_anim_name = &"env_slam_crate"
				vic_slam_anim = &"env_victim_slammed_crate"
				hp_dmg = 32.0
				st_dmg = 78.0
			"railing":
				slam_anim_name = &"env_slam_railing"
				vic_slam_anim = &"env_victim_slammed_railing"
				hp_dmg = 30.0
				st_dmg = 85.0

		if att_anim != null and is_instance_valid(att_anim):
			att_anim.play_env_interaction(slam_anim_name, slam_dur)
		if vic_anim != null and is_instance_valid(vic_anim):
			vic_anim.play_env_interaction(vic_slam_anim, slam_dur)

		# Impacto exacto en el pico del golpe (0.14s dentro de la fase de estampa)
		var impact_tree: SceneTree = get_tree()
		if impact_tree == null:
			return
		impact_tree.create_timer(0.14).timeout.connect(func() -> void:
			if not is_instance_valid(self) or not is_alive() or not is_instance_valid(victim):
				return
			# Reacción física real del objeto estampado
			if obs_ctrl != null and is_instance_valid(obs_ctrl):
				obs_ctrl.apply_physical_impact(drive_dir, 2.15, 58.0)
			elif surf_node != null and is_instance_valid(surf_node) and surf_node.is_in_group(EnvironmentInteractionComponent.GROUP_DOOR):
				var door_c: InteractiveDoor = env_component._resolve_door_controller(surf_node) if env_component != null else null
				if door_c != null:
					door_c.slam_with_body(victim, drive_dir, 1.55)

			var fx_pos: Vector3 = victim.global_position + Vector3(0.0, 1.12, 0.0)
			SoundManager.play_sfx_3d(&"wall_slam", fx_pos, 3.0, 0.84 if surf_kind != "railing" else 1.18, 120)
			SoundManager.play_sfx_3d(&"punch_heavy", fx_pos, 2.2, 0.88, 110)
			camera_impact_impulse.emit(0.68)
			if target_group == &"enemies":
				_trigger_counter_slowmo(0.40, 0.26)

			var vic_c: CombatComponent = _get_combat_component(victim)
			var should_ko: bool = (
				vic_c != null
				and (vic_c.current_hp <= vic_c.max_hp * 0.56 or vic_c.current_structure <= vic_c.max_structure * 0.45)
			)
			var slam_atk: AttackData = AttackData.new()
			slam_atk.attack_id = &"env_grapple_slam"
			slam_atk.display_name = title_txt
			slam_atk.attack_type = CombatEnums.AttackType.ENVIRONMENTAL
			slam_atk.attack_height = CombatEnums.AttackHeight.HIGH
			slam_atk.hp_damage = maxf(hp_dmg, vic_c.current_hp + 15.0) if (should_ko and vic_c != null) else hp_dmg
			slam_atk.structure_damage = st_dmg
			slam_atk.guard_break = true
			slam_atk.is_ko_finisher = true
			slam_atk.knockback_force = 6.2 if surf_kind == "railing" else 4.8

			var out_dir: Vector3 = drive_dir if surf_kind == "railing" else surf_normal
			if victim.has_method(&"receive_hit"):
				victim.call(&"receive_hit", owner_body, slam_atk, out_dir, fx_pos)
		)
	)
	return true


## Penaliza pulsar `[ E ]` sin amenaza activa en combate (evita el spam de contraataque).
func trigger_counter_whiff() -> void:
	if not is_alive():
		return
	if current_state not in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
	]:
		return
	drain_stamina(counter_whiff_stamina_cost)
	_set_state(CombatEnums.CombatState.COUNTER_WHIFF)
	_state_timer = 0.32
	if dodge_component != null:
		dodge_component.show_counter_feedback_failure("¡AGARRE AL VACÍO!")


func enter_grappled_victim_phase(phase: int, duration: float, grappler: Node3D = null) -> void:
	if not is_alive():
		return
	_cancel_active_attack()
	if grappler != null and is_instance_valid(grappler):
		_face_target_instantly(grappler)
	_set_state(CombatEnums.CombatState.GRAPPLED_VICTIM)
	_state_timer = duration
	grapple_victim_phase_changed.emit(phase)


func advance_grappled_victim_phase(phase: int) -> void:
	if not is_alive() or current_state != CombatEnums.CombatState.GRAPPLED_VICTIM:
		return
	grapple_victim_phase_changed.emit(phase)


func cancel_attack_by_counter(stagger_duration: float = 0.50) -> void:
	if not is_alive():
		return
	_cancel_active_attack()
	_set_state(CombatEnums.CombatState.STUNNED)
	_stun_total_duration = stagger_duration
	_state_timer = stagger_duration


## Retroceso limpio cuando tu golpe es desviado por un Parry perfecto del rival.
func apply_parry_recoil(stun_duration: float = 0.92, structure_loss: float = 28.0) -> void:
	if not is_alive():
		return
	_cancel_active_attack()
	_set_structure(current_structure - structure_loss)
	if owner_body != null:
		var back_dir: Vector3 = -_get_forward_dir()
		_knockback_velocity = back_dir * 2.4
		_wall_slam_checked = false
	if current_structure <= 0.0:
		_set_state(CombatEnums.CombatState.STRUCTURE_BROKEN)
		_state_timer = structure_broken_duration
		structure_broken.emit(owner_body)
	else:
		_set_state(CombatEnums.CombatState.STUNNED)
		_stun_total_duration = stun_duration
		_state_timer = stun_duration


## Empuje físico + micro-stun SIN daño de HP cuando una mesa o caja mediana pateada choca contra un luchador.
func apply_heavy_object_shove_microstun(push_dir: Vector3, push_speed: float = 4.1, stun_duration: float = 0.65, structure_loss: float = 16.0) -> void:
	if not is_alive():
		return
	if current_state in [CombatEnums.CombatState.TAKEDOWN_ATTACKER, CombatEnums.CombatState.TAKEDOWN_VICTIM, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.DEAD]:
		return
	_cancel_active_attack()
	var flat_d: Vector3 = Vector3(push_dir.x, 0.0, push_dir.z)
	flat_d = flat_d.normalized() if flat_d.length_squared() > 0.001 else -_get_forward_dir()
	_knockback_velocity = flat_d * clampf(push_speed, 2.2, 5.5)
	_wall_slam_checked = false
	_set_structure(current_structure - structure_loss)
	if current_structure <= 0.0:
		_set_state(CombatEnums.CombatState.STRUCTURE_BROKEN)
		_state_timer = structure_broken_duration
		structure_broken.emit(owner_body)
	else:
		_set_state(CombatEnums.CombatState.STUNNED)
		_stun_total_duration = clampf(stun_duration, 0.45, 0.85)
		_state_timer = _stun_total_duration
	var local_d: Vector3 = (visual_root.global_transform.basis.inverse() * flat_d) if visual_root != null else Vector3.BACK
	physical_impact_applied.emit(CombatEnums.HitZone.BODY, local_d, 0.72, false, current_structure / maxf(1.0, max_structure), CombatEnums.BalanceLossDirection.BACK)


func apply_knockdown(duration: float = -1.0) -> void:
	if not is_alive():
		return
	_cancel_active_attack()
	var kd_dur: float = duration if duration > 0.0 else knockdown_duration
	_knockdown_total_duration = maxf(1.25, kd_dur)
	_state_timer = _knockdown_total_duration
	_set_state(CombatEnums.CombatState.KNOCKED_DOWN)


func get_knockdown_remaining() -> float:
	return maxf(0.0, _state_timer) if current_state == CombatEnums.CombatState.KNOCKED_DOWN else 0.0


func get_knockdown_total() -> float:
	return maxf(0.5, _knockdown_total_duration)


func enter_evade_state(duration: float = 0.34) -> void:
	if not is_alive():
		return
	_cancel_active_attack()
	_set_state(CombatEnums.CombatState.DODGING)
	_state_timer = clampf(duration, 0.20, 0.45)


func _deliver_arkham_counter_impact(victim: Node3D, plan: Dictionary) -> void:
	if owner_body == null or victim == null or not is_instance_valid(victim):
		return

	var counter_atk: AttackData = AttackData.new()
	counter_atk.attack_id = &"arkham_counter_lock"
	counter_atk.display_name = str(plan.get("title", "Llave de Brazo"))
	counter_atk.attack_type = CombatEnums.AttackType.COUNTER
	counter_atk.hp_damage = float(plan.get("hp_damage", 13.0))
	counter_atk.structure_damage = float(plan.get("structure_damage", 32.0))
	counter_atk.guard_break = true
	counter_atk.is_ko_finisher = bool(plan.get("is_ko_finisher", false))
	counter_atk.knockback_force = float(plan.get("knockback", 6.2))
	counter_atk.hitstop_duration = 0.070 if bool(plan.get("is_ko_finisher", false)) else 0.038

	var hit_zone: CombatEnums.HitZone = plan.get("hit_zone", CombatEnums.HitZone.BODY) as CombatEnums.HitZone
	match hit_zone:
		CombatEnums.HitZone.BODY:
			counter_atk.attack_height = CombatEnums.AttackHeight.MID
			counter_atk.animation_state = &"boxing_body_hook_l"
		CombatEnums.HitZone.CHIN_UP:
			counter_atk.attack_height = CombatEnums.AttackHeight.MID
			counter_atk.animation_state = &"boxing_uppercut_r"
		_:
			counter_atk.attack_height = CombatEnums.AttackHeight.HIGH
			counter_atk.animation_state = &"boxing_cross_r"

	var style: CombatEnums.CounterStyle = plan.get("style", CombatEnums.CounterStyle.ARM_TRAP_TAKEDOWN) as CombatEnums.CounterStyle
	if style == CombatEnums.CounterStyle.SLIP_LEFT_CHECK_HOOK:
		counter_atk.attack_direction = CombatEnums.AttackDirection.LEFT
	elif style == CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS:
		counter_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
	else:
		counter_atk.attack_direction = CombatEnums.AttackDirection.CENTER

	var push_dir: Vector3 = victim.global_position - owner_body.global_position
	push_dir.y = 0.0
	if style == CombatEnums.CounterStyle.LEDGE_THROW_COUNTER:
		var ledge_var: Variant = plan.get("ledge_node", null)
		if ledge_var is Node3D and is_instance_valid(ledge_var):
			var ledge: Node3D = ledge_var as Node3D
			if ledge.has_meta(&"env_ledge_direction"):
				var mdir: Variant = ledge.get_meta(&"env_ledge_direction")
				if mdir is Vector3 and (mdir as Vector3).length_squared() > 0.01:
					push_dir = (mdir as Vector3).normalized()
	elif style == CombatEnums.CounterStyle.WALL_REDIRECT_SLAM:
		var wall_dir_v: Variant = plan.get("wall_slam_dir", Vector3.ZERO)
		if wall_dir_v is Vector3 and (wall_dir_v as Vector3).length_squared() > 0.01:
			push_dir = (wall_dir_v as Vector3).normalized()
	push_dir = push_dir.normalized() if push_dir.length_squared() > 0.001 else _get_forward_dir()

	var lock_origin: Vector3 = _get_hitbox_origin(&"hand_r")
	if victim.has_method(&"receive_hit"):
		victim.call(&"receive_hit", owner_body, counter_atk, push_dir, lock_origin)

	var v_combat: CombatComponent = _get_combat_component(victim)
	if v_combat != null and v_combat.is_alive():
		if bool(plan.get("causes_knockdown", false)):
			v_combat.apply_knockdown(knockdown_duration)
		elif v_combat.current_state != CombatEnums.CombatState.STRUCTURE_BROKEN:
			var lock_stun: float = float(plan.get("stun_duration", 0.90))
			v_combat.cancel_attack_by_counter(lock_stun)

	# Recompensa de flujo por contraataque limpio: recupera estamina y equilibrio para seguir peleando fluido
	restore_stamina(14.0)
	_set_structure(current_structure + max_structure * 0.20)
	camera_impact_impulse.emit(0.68 if bool(plan.get("is_ko_finisher", false)) else 0.40)
	_trigger_hitstop(counter_atk.hitstop_duration)


func try_takedown(input_dir_world: Vector3) -> bool:
	if not is_alive() or current_moveset == null or not can_attack():
		return false

	var victim: Node3D = find_takedown_candidate(input_dir_world)
	if victim == null or _is_node_boss(victim):
		return false

	var raw_td: AttackData = current_moveset.get_takedown_attack()
	var td_attack: AttackData = raw_td.duplicate() as AttackData if raw_td != null else AttackData.new()
	td_attack.attack_id = &"ko_finisher_decisive"
	td_attack.display_name = "GOLPE DE KO"
	td_attack.attack_type = CombatEnums.AttackType.HEAVY
	td_attack.attack_height = CombatEnums.AttackHeight.HIGH
	td_attack.hp_damage = 999.0
	td_attack.structure_damage = 140.0
	td_attack.knockback_force = 8.4
	td_attack.guard_break = true
	td_attack.is_ko_finisher = true
	td_attack.hitstop_duration = 0.075

	soft_lock_target = victim
	_face_target_instantly(victim)
	# Paso corto y explosivo a distancia de nocaut real (0.86m) en 0.11s
	_perform_magnetic_lunge(victim, 0.86, 0.11)

	var fast_td_dur: float = clampf(takedown_duration, 0.34, 0.42)
	_set_state(CombatEnums.CombatState.TAKEDOWN_ATTACKER)
	_state_timer = fast_td_dur
	takedown_started.emit(owner_body, victim)
	if owner_body != null:
		SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 1.38, 0.0), 1.5, 0.92, 90)

	# Inmovilizar víctima durante la descarga seca del golpe de KO
	var victim_combat: CombatComponent = _get_combat_component(victim)
	if victim_combat != null:
		victim_combat.enter_takedown_victim_state(fast_td_dur + 0.06)

	get_tree().create_timer(fast_td_dur * 0.54).timeout.connect(func() -> void:
		if not is_alive() or not is_instance_valid(victim):
			return
		var hit_dir: Vector3 = (victim.global_position - owner_body.global_position)
		hit_dir.y = 0.0
		hit_dir = hit_dir.normalized() if hit_dir.length_squared() > 0.001 else _get_forward_dir()
		var jaw_pos: Vector3 = victim.global_position + Vector3(0.0, 1.48, 0.0)
		SoundManager.play_sfx_3d(&"punch_heavy", jaw_pos, 3.8, 0.80, 140)
		SoundManager.play_sfx_3d(&"wall_slam", jaw_pos, 1.8, 1.15, 110)
		if victim.has_method(&"receive_hit"):
			victim.call(&"receive_hit", owner_body, td_attack, hit_dir, jaw_pos)
		camera_impact_impulse.emit(0.88)
		_trigger_hitstop(0.075)
		if target_group == &"enemies":
			_trigger_counter_slowmo(0.38, 0.28)
		# Recompensa Sifu/Arkham: restaurar parte de salud y postura al completar remate
		_set_hp(current_hp + max_hp * 0.12)
		_set_structure(current_structure + max_structure * 0.35)
		takedown_finished.emit(owner_body, victim)
	)
	return true


func enter_takedown_victim_state(duration: float) -> void:
	_cancel_active_attack()
	_set_state(CombatEnums.CombatState.TAKEDOWN_VICTIM)
	_state_timer = duration


func bind_threat_perception(perception: ThreatPerceptionComponent) -> void:
	threat_perception = perception


func bind_situational_detector(detector: SituationalCombatDetector) -> void:
	situational_detector = detector


func _resolve_situational_attack(is_heavy: bool, target: Node3D, base_attack: AttackData, aimed_height: int = -1) -> AttackData:
	# 0. DETECCIÓN DE RIVAL CAÍDO EN LA LONA:
	# Si el rival está tendido en el suelo, adapta el golpe al piso; si está de pie/encorvado, respeta estrictamente la mira (arriba = puños)
	if target != null and is_instance_valid(target):
		var grounded_atk: AttackData = _try_resolve_low_or_grounded_attack(is_heavy, target, aimed_height)
		if grounded_atk != null:
			return grounded_atk

	# 1. APUNTADO DELIBERADO CON MOUSE A LAS PIERNAS DEL NPC (LOW): patadas bajas SOLO si hay NPC en mira
	if aimed_height == int(CombatEnums.AttackHeight.LOW) and target != null and is_instance_valid(target):
		if current_moveset != null and current_moveset.is_weapon_moveset:
			# Con arma: alterna barrido bajo con el tubo y patada baja izquierda para fluidez marcial
			if _last_anim_state != &"weapon_pipe_low_sweep_r":
				var low_wep: AttackData = _resolve_weapon_situational_attack(is_heavy, target, base_attack, aimed_height)
				if low_wep != null and low_wep.attack_height == CombatEnums.AttackHeight.LOW:
					return low_wep
			return _build_player_low_kick(is_heavy, true)
		return _build_player_low_kick(is_heavy, false)

	if current_moveset == null:
		return base_attack
	if current_moveset.is_weapon_moveset:
		return _resolve_weapon_situational_attack(is_heavy, target, base_attack, aimed_height)

	var stance: CombatEnums.Stance = dodge_component.current_stance if dodge_component != null else CombatEnums.Stance.STANDING
	var vel: Vector3 = owner_body.velocity if owner_body != null else Vector3.ZERO
	var sit: Dictionary = {}
	if situational_detector != null:
		sit = situational_detector.sample_situation(target, vel, stance)

	# Construir pool dinámico de golpes reales del moveset (combina ambos brazos + variantes situacionales)
	var pool: Array[AttackData] = []
	var seen_ids: Dictionary = {}
	var base_list: Array[AttackData] = current_moveset.heavy_combo
	if not is_heavy:
		base_list = current_moveset.light_combo
	for a: AttackData in base_list:
		if a != null and not seen_ids.has(a.attack_id):
			seen_ids[a.attack_id] = true
			pool.append(a)

	# Si el jugador apuntó arriba o al medio con golpe pesado, incluir golpes de la misma altura para que SIEMPRE obedezca la mira
	if aimed_height >= 0 and is_heavy:
		for a_l: AttackData in current_moveset.light_combo:
			if a_l != null and int(a_l.attack_height) == aimed_height and not seen_ids.has(a_l.attack_id):
				seen_ids[a_l.attack_id] = true
				var boosted_h: AttackData = a_l.duplicate() as AttackData
				boosted_h.attack_type = CombatEnums.AttackType.HEAVY
				boosted_h.hp_damage *= 1.38
				boosted_h.structure_damage *= 1.42
				boosted_h.knockback_force *= 1.25
				boosted_h.startup_time *= 1.22
				boosted_h.guard_break = true
				pool.append(boosted_h)

	var sit_keys: Array[String] = []
	if is_heavy:
		sit_keys = ["CROUCHED_HEAVY", "WALL_PUSH_HEAVY", "INFIGHTING_HEAVY", "OUTSIDE_HEAVY"]
	else:
		sit_keys = ["CROUCHED_LIGHT", "GUARD_BREAK_BODY", "INFIGHTING_LIGHT", "OUTSIDE_LIGHT", "RETREATING_LIGHT", "FLANK_LEFT_LIGHT", "FLANK_RIGHT_LIGHT", "WALL_LEFT_BLOCKED_LIGHT", "WALL_RIGHT_BLOCKED_LIGHT"]
	for sk: String in sit_keys:
		var sa: AttackData = current_moveset.get_situational_attack(sk)
		if sa != null and not seen_ids.has(sa.attack_id):
			seen_ids[sa.attack_id] = true
			pool.append(sa)

	if pool.is_empty():
		return base_attack

	var has_target: bool = bool(sit.get("has_target", false))
	var range_band: CombatEnums.CombatRangeBand = sit.get("range_band", CombatEnums.CombatRangeBand.MID_POCKET) as CombatEnums.CombatRangeBand
	var flank: CombatEnums.RelativeFlank = sit.get("relative_flank", CombatEnums.RelativeFlank.FRONT) as CombatEnums.RelativeFlank
	var rival_guarding: bool = bool(sit.get("rival_guarding", false))
	var rival_wall: bool = bool(sit.get("rival_back_against_wall", false))
	var is_retreating: bool = bool(sit.get("is_retreating", false))
	var left_clear: bool = bool(sit.get("left_clear", true))
	var right_clear: bool = bool(sit.get("right_clear", true))
	var is_crouched: bool = (stance == CombatEnums.Stance.CROUCHED)

	var best_atk: AttackData = base_attack
	var best_score: float = -999.0

	for cand: AttackData in pool:
		var score: float = randf_range(0.0, 0.78)
		var anim_s: String = String(cand.animation_state).to_lower()
		var cand_hand: int = _get_attack_hand_sign(cand)

		# 0. PRIORIDAD DE MIRA DEL MOUSE (Cabeza = HIGH, Cuerpo = MID) sin bloquear jamás el 1-2 (Jab -> Cross rectos)
		var is_straight_12: bool = anim_s.contains("jab") or anim_s.contains("cross")
		if aimed_height >= 0:
			if int(cand.attack_height) == aimed_height:
				score += 9.5
			elif not is_heavy and aimed_height == int(CombatEnums.AttackHeight.MID) and is_straight_12:
				# Los rectos 1-2 (Jab y Cross) también se lanzan al cuerpo/pecho (no forzar solo hooks al apuntar al torso)
				score += 8.8
			else:
				score -= 7.5

		# 1. REGLA ANTI-REPETICIÓN: jamás encadenar el mismo golpe (adiós a 3 uppercuts o 3 jabs idénticos)
		if cand.attack_id == _last_attack_id:
			score -= 8.0
		elif cand.animation_state == _last_anim_state:
			score -= 5.8

		# 2. FLUJO CINÉTICO ALTERNANDO AMBOS BRAZOS (Izq <-> Der) + COMBINACIÓN CLÁSICA 1-2 (JAB -> CROSS -> HOOKS)
		var is_high_or_body: bool = (aimed_height < 0 or aimed_height == int(CombatEnums.AttackHeight.HIGH) or aimed_height == int(CombatEnums.AttackHeight.MID))
		var cycle_step: int = _combo_step_light % 4
		var left_arm_severely_hurt: bool = get_limb_pain_ratio(&"hand_l") > 0.55
		if _last_strike_hand != 0:
			if cand_hand == -_last_strike_hand:
				score += 2.65
			else:
				score -= 1.35
			# Cadencia real de boxeo profesional:
			# 1 (Jab recto) -> 2 (Cross recto) -> 3 (Hook izq) -> 4 (Hook der / Uppercut) -> vuelve a 1-2
			var last_s: String = String(_last_anim_state).to_lower()
			if not is_heavy and not is_crouched and is_high_or_body:
				if cycle_step == 0 and anim_s.contains("jab") and not left_arm_severely_hurt:
					score += 7.5
				elif (last_s.contains("jab") or cycle_step == 1) and anim_s.contains("cross"):
					score += 8.5
				elif last_s.contains("cross") and (anim_s.contains("hook_l") or anim_s.contains("body_hook_l")):
					score += 4.2
				elif (last_s.contains("hook_l") or last_s.contains("body_hook_l")) and (anim_s.contains("hook_r") or anim_s.contains("body_hook_r") or anim_s.contains("uppercut_r")):
					score += 3.6
				elif (last_s.contains("hook_r") or last_s.contains("uppercut") or last_s.contains("body_hook_r")) and anim_s.contains("jab"):
					score += 6.2
			else:
				if last_s.contains("jab") and (anim_s.contains("cross") or anim_s.contains("hook_r") or anim_s.contains("body_hook_r") or anim_s.contains("overhand")):
					score += 1.60
				elif (last_s.contains("cross") or last_s.contains("hook_r")) and (anim_s.contains("hook_l") or anim_s.contains("body_hook_l") or anim_s.contains("uppercut_l")):
					score += 1.30
				elif (last_s.contains("hook_l") or last_s.contains("body_hook_l")) and (anim_s.contains("cross") or anim_s.contains("hook_r") or anim_s.contains("uppercut_r") or anim_s.contains("overhand")):
					score += 1.30
				elif (last_s.contains("uppercut") or last_s.contains("body_hook_r")) and (anim_s.contains("hook_l") or anim_s.contains("jab") or anim_s.contains("cross")):
					score += 1.15
		else:
			# Apertura natural desde guardia: 1-2 (Jab izquierdo recto como primer golpe del combo)
			if not is_crouched:
				if not is_heavy and is_high_or_body:
					if anim_s.contains("jab") and not left_arm_severely_hurt:
						score += 8.0
					elif anim_s.contains("cross"):
						score += 4.2 if left_arm_severely_hurt else 1.4
					elif anim_s.contains("hook_l") or anim_s.contains("hook_r"):
						score += 0.2
					elif anim_s.contains("uppercut"):
						score -= 1.2
				elif range_band != CombatEnums.CombatRangeBand.INFIGHTING:
					if anim_s.contains("jab") or anim_s.contains("cross") or anim_s.contains("hook_l") or anim_s.contains("hook_r") or anim_s.contains("overhand"):
						score += 1.05
					elif anim_s.contains("uppercut"):
						score -= 0.85

		# 2b. EVITACIÓN AUTOMÁTICA POR DOLOR DE BRAZO/COSTADO:
		# Si le duele un brazo o costado (dolor moderado-crítico), la automatización de golpes ataca menos por ese lado
		# y prioriza el brazo sano para proteger la zona herida.
		var cand_limb_pain: float = get_limb_pain_ratio(cand.hitbox_socket)
		var other_sock: StringName = &"hand_r" if cand_hand < 0 else &"hand_l"
		var other_limb_pain: float = get_limb_pain_ratio(other_sock)
		if cand_limb_pain >= 0.24:
			score -= cand_limb_pain * 4.4
			if other_limb_pain + 0.14 < cand_limb_pain:
				score -= (cand_limb_pain - other_limb_pain) * 2.6
		elif other_limb_pain >= 0.32 and cand_limb_pain + 0.14 < other_limb_pain:
			score += (other_limb_pain - cand_limb_pain) * 2.4

		# 3. ADECUACIÓN SITUACIONAL REAL (distancia, agachado, guardia rival, paredes y flancos)
		if is_crouched:
			if anim_s.contains("uppercut") or anim_s.contains("body_hook"):
				score += 2.4
			else:
				score -= 0.8

		if has_target:
			match range_band:
				CombatEnums.CombatRangeBand.OUTSIDE_RANGE:
					if anim_s.contains("jab") or anim_s.contains("cross") or anim_s.contains("overhand"):
						score += 2.1
					elif anim_s.contains("uppercut"):
						score -= 1.6
				CombatEnums.CombatRangeBand.INFIGHTING:
					if anim_s.contains("uppercut") or anim_s.contains("body_hook") or anim_s.contains("hook"):
						score += 1.15
					elif anim_s.contains("jab") and cycle_step != 0:
						score -= 0.45
				_:
					# Mid-pocket: zona ideal donde brillan 1-2 (jab/cross) y cruzados
					if anim_s.contains("jab") or anim_s.contains("cross") or anim_s.contains("hook") or anim_s.contains("body_hook"):
						score += 0.85

			# Si el rival está bloqueando en guardia alta -> buscar ganchos al cuerpo / guard_break para abrirlo
			if rival_guarding:
				if cand.guard_break or cand.attack_height == CombatEnums.AttackHeight.MID:
					score += 2.5
				else:
					score -= 0.6

			# Rival contra pared -> favorecer rectos/empujes fuertes para estamparlo
			if rival_wall and (anim_s.contains("cross") or cand.knockback_force >= 7.0):
				score += 1.55

			# Flanqueo lateral -> castigar costillas / hígado por el costado abierto
			if flank == CombatEnums.RelativeFlank.FLANK_LEFT and anim_s.contains("body_hook_l"):
				score += 1.4
			elif flank == CombatEnums.RelativeFlank.FLANK_RIGHT and anim_s.contains("body_hook_r"):
				score += 1.4

		if is_retreating and (anim_s.contains("hook_l") or anim_s.contains("jab")):
			score += 1.25

		# Respetar paredes laterales estrechas (evita abrir un hook contra la pared del pasillo)
		if not left_clear and cand_hand < 0 and anim_s.contains("hook"):
			score -= 1.9
		if not right_clear and cand_hand > 0 and (anim_s.contains("overhand") or anim_s.contains("body_hook_r")):
			score -= 1.6

		if score > best_score:
			best_score = score
			best_atk = cand

	if is_crouched and dodge_component != null:
		dodge_component.set_stance(CombatEnums.Stance.STANDING)

	if best_atk != null and not is_heavy and aimed_height == int(CombatEnums.AttackHeight.MID):
		var best_s: String = String(best_atk.animation_state).to_lower()
		if (best_s.contains("jab") or best_s.contains("cross")) and best_atk.attack_height != CombatEnums.AttackHeight.MID:
			var body_straight: AttackData = best_atk.duplicate() as AttackData
			body_straight.attack_height = CombatEnums.AttackHeight.MID
			body_straight.display_name = "Jab al Cuerpo" if best_s.contains("jab") else "Recto al Cuerpo (1-2)"
			return body_straight
	return best_atk


## Motor de Golpes de Nocaut (Clic Derecho) y Combinaciones Cinéticas de Boxeo / Pelea Callejera:
## - SOLO CLIC DERECHO (en frío, sin combinación): golpe muy pesado, lento y telegrafiado (0.56s–0.64s),
##   pies plantados y fácil de esquivar para rivales atentos, pero devastador si realmente conecta.
## - COMBINACIONES CON CLIC IZQUIERDO / ESQUIVE / PARKOUR / PARRY -> CLIC DERECHO:
##   1) L -> R ("1-2 Relámpago"): nocaut ágil (~0.24s) con la mano opuesta.
##   2) L -> L -> R ("Tridente / Revés Giratorio"): nocaut muy rápido (~0.20s) con Spinning Backfist o gancho cruzado.
##   3) L -> L -> L+ -> R ("Ráfaga Blitz"): nocaut relámpago (~0.16s) con Gazelle KO explosivo y máximo derribo.
##   4) Esquive / Slip / Duck / Dash -> R ("Contragolpe de Nocaut"): sale desde la torsión (~0.17s) con Superman Punch,
##      Gazelle Uppercut, Spinning Backfist o Pull-Cross según cómo esquivaste.
##   5) Parkour Vault -> R ("Impacto en Vuelo"): Superman Punch con inercia de salto (~0.18s) y gran empuje.
##   6) Parry [Q] -> R ("Castigo de Desvío"): riposte instantáneo (~0.16s) por la guardia abierta.
##   + Bonus de Cambio de Nivel (ej. L al cuerpo/piernas -> R a la cabeza) para acelerar aún más y sorprender al rival.
func _build_situational_knockout_attack(base_attack: AttackData, target: Node3D, aimed_height: int = -1) -> AttackData:
	var stance: CombatEnums.Stance = dodge_component.current_stance if dodge_component != null else CombatEnums.Stance.STANDING
	var vel: Vector3 = owner_body.velocity if owner_body != null else Vector3.ZERO
	var sit: Dictionary = {}
	if situational_detector != null:
		sit = situational_detector.sample_situation(target, vel, stance)

	var is_player_attacker: bool = (target_group == &"enemies")
	var is_wep: bool = current_moveset != null and current_moveset.is_weapon_moveset
	var has_target: bool = target != null and is_instance_valid(target)
	var target_guarding: bool = bool(sit.get("rival_guarding", false))
	var env_redirect_dir: Vector3 = Vector3.ZERO
	var env_has_hazard: bool = false

	if has_target:
		if situational_detector != null:
			var wall_info: Dictionary = situational_detector._find_nearest_wall_or_door_for_target(target)
			if bool(wall_info.get("found", false)):
				env_redirect_dir = wall_info.get("dir", Vector3.ZERO) as Vector3
				env_has_hazard = env_redirect_dir.length_squared() > 0.01
		if not env_has_hazard and bool(sit.get("rival_near_ledge", false)) and env_component != null:
			var ledge_n: Node3D = env_component.find_nearest_node_in_group(EnvironmentInteractionComponent.GROUP_LEDGE, target.global_position, 2.8)
			if ledge_n != null:
				var ld: Vector3 = ledge_n.global_position - target.global_position
				ld.y = 0.0
				if ld.length_squared() > 0.01:
					env_redirect_dir = ld.normalized()
					env_has_hazard = true

	# Evaluar receta exacta de combinación activa (NUNCA regala velocidad por spam de Clic Derecho en frío)
	var light_chain: int = _combo_step_light if (_combo_reset_timer > 0.0 and not _last_attack_was_heavy) else 0
	var has_evade_counter_ready: bool = dodge_component != null and dodge_component.counter_ready
	var from_parry: bool = (_recent_parry_timer > 0.0)
	var from_vault: bool = (_recent_vault_timer > 0.0)
	var from_evade: bool = (
		_recent_evade_timer > 0.0
		or stance == CombatEnums.Stance.CROUCHED
		or has_evade_counter_ready
		or current_state == CombatEnums.CombatState.DODGING
	)
	var from_light_combo: bool = (light_chain >= 1)

	var combo_recipe: StringName = &"raw_ko"
	var combo_tier: int = 0 # 0=Raw lento, 1=L->R, 2=L->L->R / Evade->R, 3=L->L->L->R / Vault->R / Parry->R
	if from_parry:
		combo_recipe = &"parry_ko"
		combo_tier = 3
	elif from_vault:
		combo_recipe = &"vault_ko"
		combo_tier = 3
	elif from_evade and light_chain == 0:
		combo_recipe = &"evade_ko"
		combo_tier = 3 if has_evade_counter_ready else 2
	elif light_chain >= 3:
		combo_recipe = &"blitz_3l_ko"
		combo_tier = 3
	elif light_chain == 2:
		combo_recipe = &"trident_2l_ko"
		combo_tier = 2
	elif light_chain == 1:
		combo_recipe = &"onetwo_1l_ko"
		combo_tier = 1

	# Anti-spam: encadenar Clic Derecho tras otro Clic Derecho siempre cae en Raw KO lento/telegrafiado
	if _last_attack_was_heavy and not from_evade and not from_vault and not from_parry:
		combo_recipe = &"raw_ko"
		combo_tier = 0

	var is_combo_ko: bool = (combo_tier > 0)

	# Si el rival está cubierto en guardia alta y no forzamos altura baja, leer y castigar al cuerpo/quiebre
	var eff_height: int = aimed_height
	if eff_height < 0 and target_guarding and is_combo_ko:
		eff_height = int(CombatEnums.AttackHeight.MID)

	# Detectar Cambio de Nivel (ej. golpe ligero a cuerpo/piernas -> nocaut a la cabeza, o viceversa)
	var has_level_change: bool = false
	if not _combo_light_heights.is_empty():
		var target_h_cmp: int = eff_height if eff_height >= 0 else int(CombatEnums.AttackHeight.HIGH)
		var prev_h: int = _combo_light_heights[_combo_light_heights.size() - 1]
		if prev_h != target_h_cmp:
			has_level_change = true

	var chosen: AttackData = _resolve_situational_attack(true, target, base_attack, eff_height)
	if chosen == null:
		chosen = base_attack
	var ko_atk: AttackData = chosen.duplicate() as AttackData
	ko_atk.attack_type = CombatEnums.AttackType.HEAVY
	ko_atk.guard_break = true
	ko_atk.cancellable_to_defense = false
	ko_atk.set_meta(&"is_ko_strike", true)
	ko_atk.set_meta(&"is_combo_ko", is_combo_ko)
	ko_atk.set_meta(&"ko_recipe", combo_recipe)
	ko_atk.set_meta(&"ko_tier", combo_tier)
	ko_atk.set_meta(&"ko_level_change", has_level_change)

	# Asignar animación y estilo característico de cada combinación (solo a mano vacía y cuando no es patada baja/suelo)
	var is_ground_or_low_kick: bool = (
		bool(ko_atk.get_meta(&"is_low_ground_strike", false))
		or eff_height == int(CombatEnums.AttackHeight.LOW)
	)
	if not is_wep and not is_ground_or_low_kick and is_combo_ko:
		_apply_signature_ko_combo_style(ko_atk, combo_recipe, eff_height, stance, has_level_change)

	var npc_balance_scale: float = 1.0 if is_player_attacker else 0.78
	var npc_struct_scale: float = 1.0 if is_player_attacker else 0.84
	var hits_connected_bonus: float = clampf(float(_combo_hits_landed) * 0.04, 0.0, 0.14)

	if is_combo_ko:
		ko_atk.set_meta(&"stationary_ko_strike", false)
		ko_atk.set_meta(&"consumed_evade_counter", has_evade_counter_ready and combo_recipe == &"evade_ko")
		var target_startup: float = 0.20
		var target_recovery: float = 0.24
		var dmg_mult: float = 1.05
		var struct_mult: float = 1.15
		var kb_floor: float = 5.6

		match combo_recipe:
			&"onetwo_1l_ko":
				# L -> R: 1-2 Relámpago (rápido, seco y controlado)
				target_startup = 0.19 - (0.025 if _combo_hits_landed >= 1 else 0.0)
				target_recovery = 0.24
				dmg_mult = 1.04 + hits_connected_bonus * 0.35
				struct_mult = 1.14
				kb_floor = 5.4
			&"trident_2l_ko":
				# L -> L -> R: Tridente / Spinning Backfist (veloz y sólido)
				target_startup = 0.175 - (0.02 if _combo_hits_landed >= 2 else 0.0)
				target_recovery = 0.23
				dmg_mult = 1.10 + hits_connected_bonus * 0.45
				struct_mult = 1.22
				kb_floor = 6.0
			&"blitz_3l_ko":
				# L -> L -> L+ -> R: Ráfaga Blitz Finisher (máxima técnica, impacto contenido)
				target_startup = 0.15
				target_recovery = 0.22
				dmg_mult = 1.16 + hits_connected_bonus * 0.50
				struct_mult = 1.30
				kb_floor = 6.6
			&"evade_ko":
				# Esquive / Slip / Duck / Dash -> R: Contragolpe relámpago
				target_startup = 0.15 if has_evade_counter_ready else 0.175
				target_recovery = 0.22
				dmg_mult = 1.15 if has_evade_counter_ready else 1.08
				struct_mult = 1.28 if has_evade_counter_ready else 1.18
				kb_floor = 6.2
			&"vault_ko":
				# Parkour Vault / Roll -> R: Impacto con inercia controlada
				target_startup = 0.16
				target_recovery = 0.24
				dmg_mult = 1.16
				struct_mult = 1.30
				kb_floor = 6.8
			&"parry_ko":
				# Parry [Q] -> R: Castigo de Desvío instantáneo
				target_startup = 0.145
				target_recovery = 0.21
				dmg_mult = 1.16
				struct_mult = 1.34
				kb_floor = 6.2

		if has_level_change:
			target_startup *= 0.90
			struct_mult *= 1.06

		if is_wep:
			target_startup = clampf(target_startup + 0.03, 0.16, 0.26)

		ko_atk.startup_time = clampf(target_startup, 0.13, 0.26)
		ko_atk.recovery_time = clampf(target_recovery, 0.20, 0.30)
		ko_atk.hp_damage = ko_atk.hp_damage * dmg_mult * npc_balance_scale
		ko_atk.structure_damage = ko_atk.structure_damage * struct_mult * npc_struct_scale
		ko_atk.knockback_force = clampf(maxf(ko_atk.knockback_force * 0.95, kb_floor), 4.8, 7.2)
		ko_atk.hitstop_duration = maxf(ko_atk.hitstop_duration, 0.068)
		if env_has_hazard:
			ko_atk.set_meta(&"ko_redirect_dir", env_redirect_dir)
			ko_atk.knockback_force = clampf(maxf(ko_atk.knockback_force, 7.4), 5.6, 8.2)
	else:
		# SOLO CLIC DERECHO (Golpe cargado en frío): pesado y telegrafiado, pero daño y física contenidos (sin volar lejos)
		ko_atk.set_meta(&"stationary_ko_strike", true)
		ko_atk.set_meta(&"consumed_evade_counter", false)
		ko_atk.hp_damage = ko_atk.hp_damage * 1.10 * npc_balance_scale
		ko_atk.structure_damage = ko_atk.structure_damage * 1.18 * npc_struct_scale
		ko_atk.knockback_force = clampf(ko_atk.knockback_force * 0.95, 5.2, 6.8)
		ko_atk.startup_time = clampf(maxf(ko_atk.startup_time * 1.65, 0.42), 0.42, 0.50)
		ko_atk.recovery_time = clampf(maxf(ko_atk.recovery_time * 1.25, 0.36), 0.36, 0.44)
		ko_atk.hitstop_duration = maxf(ko_atk.hitstop_duration, 0.075)
		ko_atk.magnet_range = maxf(ko_atk.magnet_range, 3.4)
		if env_has_hazard:
			ko_atk.set_meta(&"ko_redirect_dir", env_redirect_dir)

	return ko_atk


## Selecciona la animación y trayectoria creativa de cada receta de Combinación de Nocaut.
func _apply_signature_ko_combo_style(
	ko_atk: AttackData,
	recipe: StringName,
	eff_height: int,
	stance: CombatEnums.Stance,
	has_level_change: bool
) -> void:
	match recipe:
		&"onetwo_1l_ko":
			# 1-2 Relámpago: sale con la mano contraria al golpe ligero previo
			if eff_height == int(CombatEnums.AttackHeight.MID):
				if _last_strike_hand >= 0:
					ko_atk.animation_state = &"boxing_body_hook_l"
					ko_atk.hitbox_socket = &"hand_l"
					ko_atk.attack_direction = CombatEnums.AttackDirection.LEFT
					ko_atk.display_name = "Gancho al Hígado KO"
				else:
					ko_atk.animation_state = &"boxing_uppercut_r"
					ko_atk.hitbox_socket = &"hand_r"
					ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
					ko_atk.display_name = "Uppercut Relámpago KO"
			else:
				if _last_strike_hand >= 0:
					ko_atk.animation_state = &"boxing_hook_l"
					ko_atk.hitbox_socket = &"hand_l"
					ko_atk.attack_direction = CombatEnums.AttackDirection.LEFT
					ko_atk.display_name = "Hook Izquierdo KO"
				else:
					ko_atk.animation_state = &"boxing_cross_r"
					ko_atk.hitbox_socket = &"hand_r"
					ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
					ko_atk.display_name = "1-2 Recto KO"
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH
		&"trident_2l_ko":
			# L -> L -> R (Boxeo puro): Cruzado Derecho KO (derecha -> izquierda), Volea Overhand o Gazelle Uppercut al cuerpo
			if eff_height == int(CombatEnums.AttackHeight.MID):
				ko_atk.animation_state = &"boxing_gazelle_ko_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
				ko_atk.attack_height = CombatEnums.AttackHeight.MID
				ko_atk.display_name = "Tridente Gazelle KO"
			elif has_level_change or randf() < 0.56:
				ko_atk.animation_state = &"boxing_hook_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH
				ko_atk.display_name = "Cruzado Derecho KO"
			else:
				ko_atk.animation_state = &"boxing_overhand_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH
				ko_atk.display_name = "Volea Overhand KO"
		&"blitz_3l_ko":
			# L -> L -> L+ -> R (Boxeo puro): Gazelle Uppercut KO o Cruzado Derecho Demoledor (derecha -> izquierda)
			if eff_height == int(CombatEnums.AttackHeight.MID):
				ko_atk.animation_state = &"boxing_gazelle_ko_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
				ko_atk.attack_height = CombatEnums.AttackHeight.MID
				ko_atk.display_name = "Ráfaga Gazelle KO"
			elif randf() < 0.52:
				ko_atk.animation_state = &"boxing_gazelle_ko_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH
				ko_atk.display_name = "Uppercut Blitz KO"
			else:
				ko_atk.animation_state = &"boxing_hook_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH
				ko_atk.display_name = "Cruzado Demoledor KO"
		&"evade_ko":
			# Esquive -> R (Boxeo puro): contragolpe de boxeo adaptado exactamente al esquive realizado
			var m: CombatEnums.DodgeManeuver = _recent_evade_maneuver
			if stance == CombatEnums.Stance.CROUCHED or m == CombatEnums.DodgeManeuver.DUCK:
				ko_atk.animation_state = &"boxing_gazelle_ko_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH if eff_height != int(CombatEnums.AttackHeight.MID) else CombatEnums.AttackHeight.MID
				ko_atk.display_name = "Gazelle Contragolpe KO"
			elif m == CombatEnums.DodgeManeuver.STEP_BACK:
				ko_atk.animation_state = &"boxing_cross_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.attack_height = CombatEnums.AttackHeight.HIGH if eff_height != int(CombatEnums.AttackHeight.MID) else CombatEnums.AttackHeight.MID
				ko_atk.display_name = "Pull-Counter Cross KO"
			elif m == CombatEnums.DodgeManeuver.SLIP_LEFT:
				ko_atk.animation_state = &"boxing_body_hook_l" if eff_height == int(CombatEnums.AttackHeight.MID) else &"boxing_hook_l"
				ko_atk.hitbox_socket = &"hand_l"
				ko_atk.attack_direction = CombatEnums.AttackDirection.LEFT
				ko_atk.display_name = "Slip-Hook Relámpago KO"
			elif m == CombatEnums.DodgeManeuver.SLIP_RIGHT:
				ko_atk.animation_state = &"boxing_uppercut_r" if eff_height == int(CombatEnums.AttackHeight.MID) else &"boxing_cross_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.display_name = "Slip-Cross Contragolpe KO"
			else:
				ko_atk.animation_state = &"boxing_overhand_r"
				ko_atk.hitbox_socket = &"hand_r"
				ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
				ko_atk.display_name = "Volea Contragolpe KO"
		&"vault_ko":
			ko_atk.animation_state = &"boxing_overhand_r"
			ko_atk.hitbox_socket = &"hand_r"
			ko_atk.attack_direction = CombatEnums.AttackDirection.RIGHT
			ko_atk.attack_height = CombatEnums.AttackHeight.HIGH if eff_height != int(CombatEnums.AttackHeight.MID) else CombatEnums.AttackHeight.MID
			ko_atk.display_name = "Volea de Entrada KO"
		&"parry_ko":
			ko_atk.animation_state = &"boxing_gazelle_ko_r" if eff_height == int(CombatEnums.AttackHeight.MID) else &"boxing_cross_r"
			ko_atk.hitbox_socket = &"hand_r"
			ko_atk.attack_direction = CombatEnums.AttackDirection.CENTER
			ko_atk.display_name = "Castigo de Desvío KO"


## Resolución situacional completa para ARMAS (tubo, palo, bate, etc.):
## Adapta el golpe según altura apuntada con el mouse (arriba/medio/abajo), distancia, paredes estrechas y flujo continuo.
func _resolve_weapon_situational_attack(is_heavy: bool, target: Node3D, base_attack: AttackData, aimed_height: int = -1) -> AttackData:
	var stance: CombatEnums.Stance = dodge_component.current_stance if dodge_component != null else CombatEnums.Stance.STANDING
	var vel: Vector3 = owner_body.velocity if owner_body != null else Vector3.ZERO
	var sit: Dictionary = {}
	if situational_detector != null:
		sit = situational_detector.sample_situation(target, vel, stance)

	var pool: Array[AttackData] = []
	var seen_ids: Dictionary = {}
	var base_list: Array[AttackData] = current_moveset.heavy_combo
	if not is_heavy:
		base_list = current_moveset.light_combo
	for a: AttackData in base_list:
		if a != null and not seen_ids.has(a.attack_id):
			seen_ids[a.attack_id] = true
			pool.append(a)

	var sit_keys: Array[String] = []
	if is_heavy:
		sit_keys = ["CROUCHED_HEAVY", "WALL_PUSH_HEAVY", "INFIGHTING_HEAVY", "OUTSIDE_HEAVY"]
	else:
		sit_keys = [
			"CROUCHED_LIGHT",
			"GUARD_BREAK_BODY",
			"INFIGHTING_LIGHT",
			"OUTSIDE_LIGHT",
			"RETREATING_LIGHT",
			"FLANK_LEFT_LIGHT",
			"FLANK_RIGHT_LIGHT",
			"WALL_LEFT_BLOCKED_LIGHT",
			"WALL_RIGHT_BLOCKED_LIGHT",
		]
	for sk: String in sit_keys:
		var sa: AttackData = current_moveset.get_situational_attack(sk)
		if sa != null and not seen_ids.has(sa.attack_id):
			seen_ids[sa.attack_id] = true
			pool.append(sa)

	if pool.is_empty():
		return base_attack

	var has_target: bool = bool(sit.get("has_target", false))
	var range_band: CombatEnums.CombatRangeBand = sit.get("range_band", CombatEnums.CombatRangeBand.MID_POCKET) as CombatEnums.CombatRangeBand
	var flank: CombatEnums.RelativeFlank = sit.get("relative_flank", CombatEnums.RelativeFlank.FRONT) as CombatEnums.RelativeFlank
	var rival_guarding: bool = bool(sit.get("rival_guarding", false))
	var rival_wall: bool = bool(sit.get("rival_back_against_wall", false))
	var is_retreating: bool = bool(sit.get("is_retreating", false))
	var left_clear: bool = bool(sit.get("left_clear", true))
	var right_clear: bool = bool(sit.get("right_clear", true))
	var is_crouched: bool = (stance == CombatEnums.Stance.CROUCHED)
	var last_s: String = String(_last_anim_state).to_lower()

	var best_atk: AttackData = base_attack
	var best_score: float = -999.0

	for cand: AttackData in pool:
		var score: float = randf_range(0.0, 0.72)
		var anim_s: String = String(cand.animation_state).to_lower()

		# 0. PRIORIDAD DE MIRA DEL MOUSE EN ARMAS (Cabeza / Cuerpo / Piernas) manteniendo fluidez del combo
		if aimed_height >= 0:
			if int(cand.attack_height) == aimed_height:
				score += 9.0
			else:
				score -= 6.5

		# 1. Jamás repetir el mismo movimiento de arma dos veces seguidas
		if cand.attack_id == _last_attack_id:
			score -= 9.0
		elif cand.animation_state == _last_anim_state:
			score -= 6.5

		# 2. Flujo experto de bastón/palo (cada golpe encadena desde donde terminó el anterior)
		if last_s.contains("slash_r") and (anim_s.contains("backhand_l") or anim_s.contains("low_sweep")):
			score += 2.6
		elif last_s.contains("backhand_l") and (anim_s.contains("low_sweep") or anim_s.contains("thrust") or anim_s.contains("overhead")):
			score += 2.5
		elif last_s.contains("low_sweep") and (anim_s.contains("rising_upper") or anim_s.contains("thrust") or anim_s.contains("slash_r")):
			score += 2.5
		elif last_s.contains("thrust") and (anim_s.contains("slash_r") or anim_s.contains("backhand_l") or anim_s.contains("spin_smash")):
			score += 2.3
		elif last_s.contains("overhead") and (anim_s.contains("rising_upper") or anim_s.contains("backhand_l") or anim_s.contains("low_sweep")):
			score += 2.4
		elif last_s.contains("rising_upper") and (anim_s.contains("overhead") or anim_s.contains("slash_r") or anim_s.contains("spin_smash")):
			score += 2.4
		elif last_s.contains("pommel") and (anim_s.contains("backhand_l") or anim_s.contains("low_sweep") or anim_s.contains("rising_upper")):
			score += 2.4
		elif last_s.is_empty():
			if anim_s.contains("slash_r") or anim_s.contains("overhead"):
				score += 1.2

		# 3. Detección situacional real: agachado, distancia, guardia rival, paredes y flancos
		if is_crouched:
			if anim_s.contains("rising_upper"):
				score += 3.2
			elif anim_s.contains("low_sweep"):
				score += 1.6
			else:
				score -= 0.8

		if has_target:
			match range_band:
				CombatEnums.CombatRangeBand.OUTSIDE_RANGE:
					if anim_s.contains("thrust") or anim_s.contains("overhead"):
						score += 2.3
					elif anim_s.contains("pommel"):
						score -= 2.2
				CombatEnums.CombatRangeBand.INFIGHTING:
					if anim_s.contains("pommel") or anim_s.contains("rising_upper"):
						score += 2.4
					elif anim_s.contains("spin_smash"):
						score -= 1.4
				_:
					if anim_s.contains("slash_r") or anim_s.contains("backhand_l") or anim_s.contains("low_sweep"):
						score += 0.9

			if rival_guarding:
				if anim_s.contains("low_sweep") or cand.guard_break:
					score += 2.8
				else:
					score -= 0.6

			if rival_wall and (anim_s.contains("thrust") or anim_s.contains("overhead")):
				score += 1.7

			if flank == CombatEnums.RelativeFlank.FLANK_LEFT and anim_s.contains("backhand_l"):
				score += 1.6
			elif flank == CombatEnums.RelativeFlank.FLANK_RIGHT and anim_s.contains("slash_r"):
				score += 1.6

		if is_retreating and (anim_s.contains("backhand_l") or anim_s.contains("thrust")):
			score += 1.5

		# Conciencia de pasillo estrecho: evitar swings amplios hacia una pared pegada y priorizar estocada/vertical
		if not right_clear and (anim_s.contains("slash_r") or anim_s.contains("spin_smash") or anim_s.contains("low_sweep")):
			score -= 2.4
		if not left_clear and anim_s.contains("backhand_l"):
			score -= 2.4
		if (not left_clear or not right_clear) and (anim_s.contains("thrust") or anim_s.contains("overhead") or anim_s.contains("pommel")):
			score += 1.8

		if score > best_score:
			best_score = score
			best_atk = cand

	if is_crouched and dodge_component != null:
		dodge_component.set_stance(CombatEnums.Stance.STANDING)

	return best_atk


## Genera patadas bajas fluidas y alternadas (der/izq) cuando el jugador apunta con el mouse a las piernas (LOW),
## manteniendo la cadena de combo continua entre Cabeza -> Cuerpo -> Piernas -> Cabeza.
func _build_player_low_kick(is_heavy: bool, force_left: bool = false) -> AttackData:
	var use_left: bool = force_left
	if not force_left:
		if _last_anim_state == &"player_low_kick_r" or _last_anim_state == &"player_low_oblique_kick_r":
			use_left = true
		elif _last_anim_state == &"player_low_kick_l" or _last_anim_state == &"player_low_sweep_kick_l":
			use_left = false
		else:
			# Alternar respecto al último lado golpeado para encadenar puño der -> patada izq o puño izq -> patada der
			use_left = (_last_strike_hand > 0)

	var atk: AttackData = AttackData.new()
	atk.attack_height = CombatEnums.AttackHeight.LOW
	atk.cancellable_to_defense = not is_heavy
	atk.impact_window = 0.38
	atk.range_distance = 2.35
	atk.hit_radius = 0.88
	atk.magnet_range = 4.9
	atk.set_meta(&"ground_strike_lunge_dist", 1.04)

	if is_heavy:
		if use_left:
			atk.attack_id = &"player_low_sweep_kick_l"
			atk.animation_state = &"player_low_sweep_kick_l"
			atk.display_name = "Patada Baja Circular Izq"
			atk.hitbox_socket = &"foot_l"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_direction = CombatEnums.AttackDirection.LEFT
			atk.hp_damage = 16.5
			atk.structure_damage = 34.0
			atk.guard_break = true
			atk.knockback_force = 5.4
			atk.startup_time = 0.24
			atk.active_time = 0.16
			atk.recovery_time = 0.26
			atk.hitstop_duration = 0.055
		else:
			atk.attack_id = &"player_low_oblique_kick_r"
			atk.animation_state = &"player_low_oblique_kick_r"
			atk.display_name = "Patada Frontal a Rodilla Der"
			atk.hitbox_socket = &"foot_r"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_direction = CombatEnums.AttackDirection.CENTER
			atk.hp_damage = 17.5
			atk.structure_damage = 38.0
			atk.guard_break = true
			atk.knockback_force = 6.2
			atk.startup_time = 0.25
			atk.active_time = 0.16
			atk.recovery_time = 0.26
			atk.hitstop_duration = 0.058
	else:
		if use_left:
			atk.attack_id = &"player_low_kick_l"
			atk.animation_state = &"player_low_kick_l"
			atk.display_name = "Low Kick Izquierdo"
			atk.hitbox_socket = &"foot_l"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_direction = CombatEnums.AttackDirection.LEFT
			atk.hp_damage = 11.5
			atk.structure_damage = 22.0
			atk.knockback_force = 3.2
			atk.startup_time = 0.17
			atk.active_time = 0.15
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.040
		else:
			atk.attack_id = &"player_low_kick_r"
			atk.animation_state = &"player_low_kick_r"
			atk.display_name = "Low Kick Derecho"
			atk.hitbox_socket = &"foot_r"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_direction = CombatEnums.AttackDirection.RIGHT
			atk.hp_damage = 12.0
			atk.structure_damage = 24.0
			atk.knockback_force = 3.5
			atk.startup_time = 0.18
			atk.active_time = 0.15
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.042

	return atk


func _get_attack_hand_sign(atk: AttackData) -> int:
	if atk == null:
		return 0
	if atk.hitbox_socket == &"hand_l" or atk.hitbox_socket == &"foot_l":
		return -1
	if atk.hitbox_socket == &"hand_r" or atk.hitbox_socket == &"foot_r" or atk.hitbox_socket == &"knee_r" or atk.hitbox_socket == &"weapon_socket":
		return 1
	var s: String = String(atk.animation_state).to_lower()
	if s.ends_with("_l"):
		return -1
	if s.ends_with("_r"):
		return 1
	return 1


## Mide la altura física real de la cabeza y postura del rival para detectar si está en la lona, arrodillado, sentado o agachado.
func _measure_target_vertical_posture(target: Node3D) -> Dictionary:
	var result: Dictionary = {
		"state": CombatEnums.CombatState.IDLE,
		"is_knocked_down": false,
		"is_on_floor": false,
		"is_low_posture": false,
		"head_rel_y": 1.62,
	}
	if target == null or not is_instance_valid(target):
		return result

	var t_combat: CombatComponent = _get_combat_component(target)
	var t_state: CombatEnums.CombatState = t_combat.current_state if t_combat != null else CombatEnums.CombatState.IDLE
	result["state"] = t_state

	var head_rel_y: float = 1.62
	var t_stickman: ProceduralStickmanAnimator = target.get_node_or_null("VisualRoot/StickmanAnimator") as ProceduralStickmanAnimator
	if t_stickman != null and t_stickman.head != null:
		head_rel_y = t_stickman.head.global_position.y - target.global_position.y
	elif t_stickman != null and t_stickman.pelvis != null:
		head_rel_y = (t_stickman.pelvis.global_position.y - target.global_position.y) + 0.65

	var t_dodge: AdaptiveDodgeComponent = _get_dodge_component(target)
	var is_crouched: bool = t_dodge != null and t_dodge.current_stance == CombatEnums.Stance.CROUCHED
	var is_kd: bool = (t_state == CombatEnums.CombatState.KNOCKED_DOWN)
	var is_kneeling_kd: bool = is_kd and (
		(t_combat != null and t_combat.last_balance_loss_dir == CombatEnums.BalanceLossDirection.FORWARD)
		or head_rel_y >= 0.78
	)
	var is_on_floor: bool = (is_kd and not is_kneeling_kd) or head_rel_y < 0.72
	var is_low: bool = (not is_on_floor) and (
		is_kneeling_kd
		or is_crouched
		or head_rel_y <= 1.30
		or (t_state == CombatEnums.CombatState.STRUCTURE_BROKEN and head_rel_y <= 1.38)
	)

	result["head_rel_y"] = head_rel_y
	result["is_knocked_down"] = is_kd
	result["is_on_floor"] = is_on_floor
	result["is_low_posture"] = is_low
	return result


## Selecciona automáticamente el ataque situacional exacto para rivales caídos en la lona o arrodillados.
## Nunca sustituye puños altos por patadas/rodillazos cuando el rival solo está encorvado/herido de pie.
func _try_resolve_low_or_grounded_attack(is_heavy: bool, target: Node3D, aimed_height: int = -1) -> AttackData:
	if owner_body == null or target == null or not is_instance_valid(target):
		return null
	var posture: Dictionary = _measure_target_vertical_posture(target)
	var is_on_floor: bool = bool(posture.get("is_on_floor", false))
	var is_kd: bool = bool(posture.get("is_knocked_down", false))
	var is_low: bool = bool(posture.get("is_low_posture", false))
	if not is_on_floor and not is_low:
		return null
	# Si el rival NO está derribado en la lona y el jugador apunta arriba (HIGH), jamás interrumpir con patadas/rodillazos
	if not is_on_floor and not is_kd and aimed_height == int(CombatEnums.AttackHeight.HIGH):
		return null

	var to_t: Vector3 = target.global_position - owner_body.global_position
	to_t.y = 0.0
	var dist: float = to_t.length()
	if dist > 2.45:
		return null

	var is_wep: bool = current_moveset != null and current_moveset.is_weapon_moveset
	var chosen_id: StringName = &""

	if is_on_floor:
		# RIVAL EN LA LONA (tendido de espaldas o costado):
		if is_wep:
			if _last_attack_id == &"ground_weapon_smash_r" and not is_heavy:
				var sweep_atk: AttackData = current_moveset.get_situational_attack("GUARD_BREAK_BODY") if current_moveset != null else null
				if sweep_atk != null:
					return sweep_atk
			chosen_id = &"ground_weapon_smash_r"
		elif is_heavy:
			# Pesado -> Pisotón seco vertical al torso/cabeza o patada rasante si apunta a piernas
			if _last_attack_id == &"ground_stomp_r" and aimed_height == int(CombatEnums.AttackHeight.LOW):
				chosen_id = &"ground_soccer_kick_l"
			else:
				chosen_id = &"ground_stomp_r"
		else:
			# Ligero: golpes descendentes al rostro/torso sobre el rival caído; patada rasante solo si apunta bajo
			if aimed_height == int(CombatEnums.AttackHeight.LOW) and dist > 1.25 and _last_attack_id != &"ground_soccer_kick_l":
				chosen_id = &"ground_soccer_kick_l"
			elif _last_attack_id == &"ground_pound_r":
				chosen_id = &"ground_pound_l"
			else:
				chosen_id = &"ground_pound_r"
	else:
		# RIVAL ARRODILLADO / AGACHADO MUY BAJO: puños picados y uppercuts ascendentes (sin patadas inesperadas)
		if is_wep:
			if _last_attack_id == &"ground_weapon_smash_r" or is_heavy:
				var rising_atk: AttackData = current_moveset.get_situational_attack("CROUCHED_HEAVY" if is_heavy else "CROUCHED_LIGHT") if current_moveset != null else null
				if rising_atk != null and _last_attack_id != rising_atk.attack_id:
					return rising_atk
			chosen_id = &"ground_weapon_smash_r"
		elif is_heavy:
			chosen_id = &"low_rising_uppercut_r"
		else:
			if _last_attack_id == &"downward_cross_r":
				chosen_id = &"downward_hook_l"
			elif _last_attack_id == &"downward_hook_l":
				chosen_id = &"knee_strike_r" if (dist <= 1.15 and randf() < 0.45) else &"low_rising_uppercut_r"
			elif _last_attack_id == &"low_rising_uppercut_r":
				chosen_id = &"downward_hook_l"
			else:
				chosen_id = &"downward_cross_r" if _last_strike_hand <= 0 else &"downward_hook_l"

	return _build_grounded_situational_attack(chosen_id)


func _build_grounded_situational_attack(attack_id: StringName) -> AttackData:
	var atk: AttackData = AttackData.new()
	atk.attack_id = attack_id
	atk.animation_state = attack_id
	atk.cancellable_to_defense = true
	atk.impact_window = 0.34
	atk.range_distance = 2.15
	atk.magnet_range = 3.85
	atk.set_meta(&"is_low_ground_strike", true)

	match attack_id:
		&"ground_pound_r":
			atk.display_name = "Martillo al Suelo Der"
			atk.hitbox_socket = &"hand_r"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_height = CombatEnums.AttackHeight.LOW
			atk.attack_direction = CombatEnums.AttackDirection.RIGHT
			atk.hp_damage = 12.0
			atk.structure_damage = 20.0
			atk.knockback_force = 2.2
			atk.startup_time = 0.20
			atk.active_time = 0.16
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.042
			atk.set_meta(&"ground_strike_lunge_dist", 0.94)
			atk.set_meta(&"ground_strike_y_bias", -0.18)
		&"ground_pound_l":
			atk.display_name = "Martillo al Suelo Izq"
			atk.hitbox_socket = &"hand_l"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_height = CombatEnums.AttackHeight.LOW
			atk.attack_direction = CombatEnums.AttackDirection.LEFT
			atk.hp_damage = 11.5
			atk.structure_damage = 20.0
			atk.knockback_force = 2.2
			atk.startup_time = 0.19
			atk.active_time = 0.16
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.040
			atk.set_meta(&"ground_strike_lunge_dist", 0.94)
			atk.set_meta(&"ground_strike_y_bias", -0.18)
		&"ground_stomp_r":
			atk.display_name = "Pisotón Brutal"
			atk.hitbox_socket = &"foot_r"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_height = CombatEnums.AttackHeight.LOW
			atk.attack_direction = CombatEnums.AttackDirection.CENTER
			atk.hp_damage = 17.0
			atk.structure_damage = 30.0
			atk.guard_break = true
			atk.knockback_force = 2.6
			atk.startup_time = 0.28
			atk.active_time = 0.17
			atk.recovery_time = 0.28
			atk.hitstop_duration = 0.060
			atk.set_meta(&"ground_strike_lunge_dist", 0.96)
			atk.set_meta(&"ground_strike_y_bias", -0.16)
		&"ground_soccer_kick_l":
			atk.display_name = "Patada Baja en Lona"
			atk.hitbox_socket = &"foot_l"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_height = CombatEnums.AttackHeight.LOW
			atk.attack_direction = CombatEnums.AttackDirection.LEFT
			atk.hp_damage = 13.5
			atk.structure_damage = 24.0
			atk.knockback_force = 3.6
			atk.startup_time = 0.22
			atk.active_time = 0.16
			atk.recovery_time = 0.24
			atk.hitstop_duration = 0.045
			atk.set_meta(&"ground_strike_lunge_dist", 1.02)
			atk.set_meta(&"ground_strike_y_bias", -0.12)
		&"ground_weapon_smash_r":
			atk.display_name = "Golpe Picado con Arma"
			atk.hitbox_socket = &"weapon_socket"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_height = CombatEnums.AttackHeight.LOW
			atk.attack_direction = CombatEnums.AttackDirection.CENTER
			atk.hp_damage = 20.0
			atk.structure_damage = 34.0
			atk.guard_break = true
			atk.knockback_force = 3.2
			atk.startup_time = 0.28
			atk.active_time = 0.18
			atk.recovery_time = 0.30
			atk.hitstop_duration = 0.062
			atk.set_meta(&"ground_strike_lunge_dist", 1.08)
			atk.set_meta(&"ground_strike_y_bias", -0.22)
		&"low_rising_uppercut_r":
			atk.display_name = "Uppercut Bajo al Mentón"
			atk.hitbox_socket = &"hand_r"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_height = CombatEnums.AttackHeight.MID
			atk.attack_direction = CombatEnums.AttackDirection.CENTER
			atk.hp_damage = 16.5
			atk.structure_damage = 32.0
			atk.guard_break = true
			atk.knockback_force = 4.6
			atk.startup_time = 0.24
			atk.active_time = 0.17
			atk.recovery_time = 0.26
			atk.hitstop_duration = 0.056
			atk.set_meta(&"ground_strike_lunge_dist", 0.95)
			atk.set_meta(&"ground_strike_y_bias", -0.06)
		&"knee_strike_r":
			atk.display_name = "Rodillazo Ascendente"
			atk.hitbox_socket = &"knee_r"
			atk.attack_type = CombatEnums.AttackType.HEAVY
			atk.attack_height = CombatEnums.AttackHeight.MID
			atk.attack_direction = CombatEnums.AttackDirection.CENTER
			atk.hp_damage = 16.0
			atk.structure_damage = 34.0
			atk.guard_break = true
			atk.knockback_force = 4.2
			atk.startup_time = 0.22
			atk.active_time = 0.16
			atk.recovery_time = 0.26
			atk.hitstop_duration = 0.055
			atk.set_meta(&"ground_strike_lunge_dist", 0.92)
			atk.set_meta(&"ground_strike_y_bias", 0.0)
		&"downward_hook_l":
			atk.display_name = "Gancho Picado Izq"
			atk.hitbox_socket = &"hand_l"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_height = CombatEnums.AttackHeight.MID
			atk.attack_direction = CombatEnums.AttackDirection.LEFT
			atk.hp_damage = 11.5
			atk.structure_damage = 22.0
			atk.knockback_force = 3.0
			atk.startup_time = 0.18
			atk.active_time = 0.16
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.036
			atk.set_meta(&"ground_strike_lunge_dist", 0.95)
			atk.set_meta(&"ground_strike_y_bias", -0.10)
		_:
			atk.display_name = "Recto Picado Der"
			atk.hitbox_socket = &"hand_r"
			atk.attack_type = CombatEnums.AttackType.LIGHT
			atk.attack_height = CombatEnums.AttackHeight.MID
			atk.attack_direction = CombatEnums.AttackDirection.RIGHT
			atk.hp_damage = 12.0
			atk.structure_damage = 22.0
			atk.knockback_force = 3.2
			atk.startup_time = 0.18
			atk.active_time = 0.16
			atk.recovery_time = 0.22
			atk.hitstop_duration = 0.036
			atk.set_meta(&"ground_strike_lunge_dist", 0.95)
			atk.set_meta(&"ground_strike_y_bias", -0.10)

	return atk


func find_soft_lock_target(input_dir_world: Vector3, max_range: float) -> Node3D:
	if owner_body == null:
		return null

	# Cuando existe percepción por campo visual/puntos ciegos (Protagonista),
	# SOLO se puede fijar un enemigo visible dentro del rango (nunca en punto ciego).
	if threat_perception != null:
		return threat_perception.get_best_visible_target(max_range, false)

	var search_dir: Vector3 = input_dir_world
	search_dir.y = 0.0
	if search_dir.length_squared() < 0.01:
		var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
		search_dir = -ref_basis.z
		search_dir.y = 0.0
	search_dir = search_dir.normalized()

	var min_dot: float = cos(deg_to_rad(soft_lock_cone_degrees * 0.5))
	var best_target: Node3D = null
	var best_score: float = -9999.0

	for node: Node in get_tree().get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		var candidate: Node3D = node as Node3D
		var cand_combat: CombatComponent = _get_combat_component(candidate)
		if cand_combat != null and not cand_combat.is_alive():
			continue

		var to_cand: Vector3 = candidate.global_position - owner_body.global_position
		if absf(to_cand.y) > 3.2:
			continue
		to_cand.y = 0.0
		var dist: float = to_cand.length()
		if dist > max_range or dist < 0.05:
			continue
		if not has_clear_strike_path(candidate):
			continue

		var dir_to_cand: Vector3 = to_cand / dist
		var alignment: float = search_dir.dot(dir_to_cand)
		if alignment < min_dot and dist > 2.0:
			continue

		# Priorizar alineación direccional + cercanía + enemigos con postura rota
		var score: float = alignment * 3.0 - (dist / max_range) * 2.0
		if cand_combat != null and cand_combat.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
			score += 1.25

		if score > best_score:
			best_score = score
			best_target = candidate

	return best_target


func find_takedown_candidate(input_dir_world: Vector3) -> Node3D:
	if takedown_locked:
		return null
	if threat_perception != null:
		var vis_cand: Node3D = threat_perception.get_best_visible_target(takedown_range, true, true)
		if vis_cand != null and not _is_node_boss(vis_cand):
			return vis_cand
		return null

	var best: Node3D = null
	var best_dist: float = takedown_range
	for node: Node in get_tree().get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		if _is_node_boss(node):
			continue
		var cand: Node3D = node as Node3D
		var cand_combat: CombatComponent = _get_combat_component(cand)
		if cand_combat == null or not cand_combat.is_alive():
			continue
		if cand_combat.current_state != CombatEnums.CombatState.STRUCTURE_BROKEN:
			continue
		var dist: float = owner_body.global_position.distance_to(cand.global_position)
		if dist <= best_dist:
			best_dist = dist
			best = cand
	if best != null:
		return best
	# Verificar si el soft-lock actual está roto (nunca permitir ejecución sobre un Jefe)
	var sl: Node3D = find_soft_lock_target(input_dir_world, takedown_range)
	if sl != null and not _is_node_boss(sl):
		var sl_combat: CombatComponent = _get_combat_component(sl)
		if sl_combat != null and sl_combat.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
			return sl
	return null


func receive_hit(
	attacker: Node3D,
	attack_data: AttackData,
	hit_direction: Vector3,
	impact_world_pos: Vector3 = Vector3.ZERO,
	forced_body_part: int = -1
) -> bool:
	if not is_alive() or attack_data == null:
		return false
	if _practice_revive_invuln_timer > 0.0:
		return false
	if current_state == CombatEnums.CombatState.COUNTERING:
		return false

	# El ataque ya llegó a contacto (sea esquivado, bloqueado o recibido): cerrar su ventana de contraataque [E] al instante
	if dodge_component != null and attacker != null:
		dodge_component.clear_incoming_threat_from(attacker)

	# Evaluar si el ataque proviene de un PUNTO CIEGO / ESPALDA
	var from_blind_spot: bool = (
		threat_perception != null
		and attacker != null
		and is_instance_valid(attacker)
		and threat_perception.is_node_in_blind_spot(attacker)
	)
	if not from_blind_spot and attacker != null and is_instance_valid(attacker):
		var to_att: Vector3 = attacker.global_position - owner_body.global_position
		to_att.y = 0.0
		if to_att.length_squared() > 0.01 and _get_forward_dir().dot(to_att.normalized()) < -0.35:
			from_blind_spot = true

	if dodge_component != null and dodge_component.can_evade_attack(attack_data, attacker):
		if not from_blind_spot or dodge_component.active_maneuver == CombatEnums.DodgeManeuver.STEP_BACK:
			return false

	# Determinar zona anatómica exacta impactada sobre el modelo 3D (Head, Torso, Back, Left/Right Arm, Legs)
	var struck_part: CombatEnums.BodyPart = _resolve_struck_body_part(forced_body_part, attack_data, impact_world_pos, from_blind_spot)
	if struck_part == CombatEnums.BodyPart.BACK:
		from_blind_spot = true

	var was_blocked: bool = false
	var final_hp_damage: float = attack_data.hp_damage
	var final_structure_damage: float = attack_data.structure_damage

	if from_blind_spot:
		final_hp_damage *= blind_spot_hp_multiplier
		final_structure_damage *= blind_spot_structure_multiplier
		blind_spot_hit_received.emit(attacker, attack_data)
	elif is_guarding():
		var is_healthy_boss_hit: bool = _is_healthy_boss_attack(attacker, attack_data)
		var is_soft_boss_hit: bool = _is_soft_boss_attack(attacker, attack_data)
		var since_guard_ms: int = Time.get_ticks_msec() - _guard_pressed_at_msec
		var wound_diff_def: float = get_wound_difficulty_factor()
		var eff_parry_ms: int = int(round(lerpf(float(_parry_window_msec), 195.0, wound_diff_def)))
		var is_perfect_parry: bool = (
			not is_healthy_boss_hit
			and since_guard_ms <= eff_parry_ms
			and attack_data.attack_type not in [CombatEnums.AttackType.COUNTER, CombatEnums.AttackType.TAKEDOWN]
		)
		if is_perfect_parry:
			# PARRY PERFECTO AL BLOQUEAR JUSTO A TIEMPO: 0 daño, desvía y desequilibra al atacante, recupera Equilibrio!
			var was_critical_parry: bool = _critical_parry_guard_timer > 0.0 or current_structure <= max_structure * 0.25
			_critical_parry_guard_timer = 0.0
			_critical_slowmo_used = false
			var struct_gain: float = max_structure * (0.42 if was_critical_parry else 0.30)
			_set_structure(current_structure + struct_gain)
			restore_stamina(22.0)
			_set_state(CombatEnums.CombatState.IDLE)
			var att_c: CombatComponent = _get_combat_component(attacker)
			if att_c != null and att_c.is_alive():
				# Si el Jefe hace parry al jugador, recoil breve (0.34s) para que el jugador pueda esquivar su contragolpe
				var recoil_stun: float = 0.95 if target_group == &"enemies" else 0.34
				var recoil_struct: float = 28.0 if target_group == &"enemies" else 18.0
				att_c.apply_parry_recoil(recoil_stun, recoil_struct)
			if owner_body != null:
				var fx_pos: Vector3 = impact_world_pos if impact_world_pos != Vector3.ZERO else (owner_body.global_position + Vector3(0.0, 1.35, 0.0))
				_spawn_contact_impact_fx(fx_pos, CombatEnums.BodyPart.RIGHT_ARM, true)
				SoundManager.play_sfx_3d(&"block_impact", owner_body.global_position + Vector3(0.0, 1.35, 0.0), 3.0, 1.26, 70)
				SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 1.30, 0.0), 0.8, 1.20, 70)
			if is_soft_boss_hit and dodge_component != null and attacker != null:
				dodge_component.open_block_counter_window(attacker, attack_data, 0.95)
			if dodge_component != null and dodge_component.floating_prompt != null and attacker != null:
				dodge_component.floating_prompt.show_executed_flash(attacker, "", Color(0.42, 0.96, 1.0, 1.0), 0.36)
			camera_impact_impulse.emit(0.42)
			_recent_parry_timer = 1.05
			if target_group == &"enemies":
				_trigger_counter_slowmo(0.46, 0.28)
			parry_executed.emit(attacker, attack_data)
			return false
		var arms_avg: float = (get_body_part_ratio(CombatEnums.BodyPart.LEFT_ARM) + get_body_part_ratio(CombatEnums.BodyPart.RIGHT_ARM)) * 0.5
		var arm_block_cost: float = guard_block_stamina_cost * lerpf(1.42, 1.0, clampf(arms_avg / 0.75, 0.0, 1.0)) * lerpf(1.0, 1.32, wound_diff_def)
		# En peleas de escalera, si el atacante está en un escalón inferior (atacándote desde abajo al cuerpo),
		# tu guardia baja las costillas y absorbe golpes normales/pesados de secuaces sin romperse injustamente.
		var attacker_is_lower_on_stairs: bool = (
			attacker != null
			and is_instance_valid(attacker)
			and owner_body != null
			and (owner_body.global_position.y - attacker.global_position.y) >= 0.16
		)
		var eff_guard_break: bool = attack_data.guard_break and not (attacker_is_lower_on_stairs and not is_healthy_boss_hit)
		if is_healthy_boss_hit or eff_guard_break or not consume_stamina(arm_block_cost):
			# Un Jefe en buen estado NO se puede bloquear: rompe tu guardia y te obliga a esquivarlo
			final_hp_damage = attack_data.hp_damage * (0.78 if is_healthy_boss_hit else 0.75)
			final_structure_damage = attack_data.structure_damage * (1.50 if is_healthy_boss_hit else 1.45)
			_set_state(CombatEnums.CombatState.STUNNED)
			_stun_total_duration = 0.44
			_state_timer = 0.44
		else:
			was_blocked = true
			# Bloquear reduce el daño pero SIEMPRE traspasa un porcentaje real (24% -> hasta 44% si estás herido/fatigado)
			var arm_fatigue_chip: float = clampf((0.75 - arms_avg) / 0.75, 0.0, 1.0)
			var bal_fatigue_chip: float = clampf((0.60 - (current_structure / maxf(1.0, max_structure))) / 0.60, 0.0, 1.0)
			var eff_chip_ratio: float = 0.14 if is_soft_boss_hit else clampf(guard_hp_chip_ratio + arm_fatigue_chip * 0.10 + bal_fatigue_chip * 0.06 + wound_diff_def * 0.07, 0.22, 0.44)
			final_hp_damage = maxf(1.5, attack_data.hp_damage * eff_chip_ratio)
			final_structure_damage = attack_data.structure_damage * (0.35 if is_soft_boss_hit else guard_structure_ratio * lerpf(1.0, 1.22, wound_diff_def))
			# Bloquear un ataque suave de un Jefe con poco equilibrio lo desestabiliza y abre ventana de CONTRAATAQUE!
			if is_soft_boss_hit and target_group == &"enemies" and attacker != null and is_instance_valid(attacker):
				var boss_c: CombatComponent = _get_combat_component(attacker)
				if boss_c != null and boss_c.is_alive():
					boss_c.cancel_attack_by_counter(0.72)
				if dodge_component != null:
					dodge_component.open_block_counter_window(attacker, attack_data, 0.95)
				if owner_body != null:
					SoundManager.play_sfx_3d(&"block_impact", owner_body.global_position + Vector3(0.0, 1.32, 0.0), 2.0, 1.16, 80)

	_structure_regen_delay_timer = stats.structure_regen_delay if stats != null else 2.4
	if not was_blocked and final_hp_damage >= 6.0:
		_recent_damage_timer = 1.85

	# Daño y DOLOR localizado por zona anatómica del modelo 3D (desgasta y adolora Cara, Torso/Costillas, Espalda, Brazos o Piernas)
	var part_ratio_before: float = get_body_part_ratio(struck_part)
	var hit_side_bias: float = 0.0
	if visual_root != null and impact_world_pos != Vector3.ZERO:
		var local_imp: Vector3 = visual_root.global_transform.basis.inverse() * (impact_world_pos - owner_body.global_position)
		hit_side_bias = clampf(local_imp.x * 3.0, -1.0, 1.0)
	elif attack_data.attack_direction == CombatEnums.AttackDirection.LEFT:
		hit_side_bias = 0.75 # Un golpe desde la izq del atacante pega en el costado derecho del defensor
	elif attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT:
		hit_side_bias = -0.75

	if was_blocked:
		# Bloquear absorbe el impacto en los antebrazos y los desgasta/adolora progresivamente
		var arm_block_wear: float = clampf(final_structure_damage * 0.34 + final_hp_damage * 0.85, 5.0, 13.0)
		_damage_body_part(CombatEnums.BodyPart.LEFT_ARM, arm_block_wear, impact_world_pos, -0.5)
		_damage_body_part(CombatEnums.BodyPart.RIGHT_ARM, arm_block_wear, impact_world_pos, 0.5)
	else:
		var part_wear: float = clampf(final_hp_damage * 1.65 + final_structure_damage * 0.42, 8.0, 42.0)
		_damage_body_part(struck_part, part_wear, impact_world_pos, hit_side_bias)
		# Efectos reales acumulados al debilitar/adolorar una zona específica del cuerpo:
		var part_pain_now: float = get_body_part_pain_ratio(struck_part)
		var weakness: float = maxf(clampf((0.75 - part_ratio_before) / 0.75, 0.0, 1.0), part_pain_now * 0.85)
		match struck_part:
			CombatEnums.BodyPart.HEAD:
				final_hp_damage *= (1.0 + weakness * 0.65)
				final_structure_damage *= (1.0 + weakness * 0.55)
			CombatEnums.BodyPart.TORSO:
				drain_stamina(8.0 + weakness * 16.0)
				final_hp_damage *= (1.0 + weakness * 0.55)
				final_structure_damage *= (1.0 + weakness * 0.38)
			CombatEnums.BodyPart.BACK:
				drain_stamina(6.0 + weakness * 12.0)
				final_hp_damage *= (1.15 + weakness * 0.60)
				final_structure_damage *= (1.30 + weakness * 0.65)
			CombatEnums.BodyPart.LEFT_ARM, CombatEnums.BodyPart.RIGHT_ARM:
				final_hp_damage *= (1.0 + weakness * 0.24)
				final_structure_damage *= (1.0 + weakness * 0.22)
			CombatEnums.BodyPart.LEGS:
				final_hp_damage *= (1.0 + weakness * 0.32)
				final_structure_damage *= (1.15 + weakness * 0.55)
				# Golpe directo a piernas ya adoloridas -> puede hacer tropezar / doblar la rodilla al instante
				if part_pain_now >= 0.54 and _leg_stumble_cooldown <= 0.0 and randf() < lerpf(0.30, 0.72, (part_pain_now - 0.54) / 0.46):
					_leg_instability_accum = 1.05

	_set_hp(current_hp - final_hp_damage)
	_set_structure(current_structure - final_structure_damage)

	# Calcular magnitud física real de conexión (energía del golpe + relación de masas + tipo de impacto)
	var attacker_weight: float = 75.0
	var attacker_combat: CombatComponent = _get_combat_component(attacker)
	if attacker_combat != null:
		attacker_weight = attacker_combat.weight
	var mass_ratio: float = clampf(attacker_weight / maxf(25.0, weight), 0.55, 1.65)
	var base_energy: float = (attack_data.hp_damage * 0.032) + (attack_data.structure_damage * 0.014)
	var connection_magnitude: float = clampf(base_energy * mass_ratio, 0.35, 2.4)
	if attack_data.attack_type == CombatEnums.AttackType.COUNTER:
		connection_magnitude *= 1.25
	elif attack_data.attack_type == CombatEnums.AttackType.HEAVY:
		connection_magnitude *= 1.18
	if from_blind_spot:
		connection_magnitude *= 1.25
	if was_blocked:
		connection_magnitude *= 0.32
	connection_magnitude = clampf(connection_magnitude, 0.25, 2.6)

	# Vector de empuje EXACTO desde el punto 3D real del puño hacia el cuerpo golpeado
	var body_hit_anchor: Vector3 = owner_body.global_position + Vector3(0.0, 1.28, 0.0)
	if attack_data.attack_height == CombatEnums.AttackHeight.MID:
		body_hit_anchor.y = owner_body.global_position.y + 1.02
	elif attack_data.attack_height == CombatEnums.AttackHeight.LOW:
		body_hit_anchor.y = owner_body.global_position.y + 0.65

	var raw_impact_vec: Vector3 = hit_direction
	if impact_world_pos != Vector3.ZERO and impact_world_pos.distance_squared_to(body_hit_anchor) > 0.002:
		raw_impact_vec = (body_hit_anchor - impact_world_pos).normalized()

	var kb_dir: Vector3 = Vector3(raw_impact_vec.x, 0.0, raw_impact_vec.z)
	if kb_dir.length_squared() < 0.01:
		kb_dir = Vector3(hit_direction.x, 0.0, hit_direction.z)
	if kb_dir.length_squared() < 0.01 and attacker != null:
		kb_dir = owner_body.global_position - attacker.global_position
		kb_dir.y = 0.0
	kb_dir = kb_dir.normalized() if kb_dir.length_squared() > 0.01 else Vector3.BACK

	var local_hit_dir: Vector3 = raw_impact_vec
	if visual_root != null:
		local_hit_dir = visual_root.global_transform.basis.inverse() * raw_impact_vec
	# Reforzar ligeramente el arco lateral del golpe si fue un hook/gancho
	if attack_data.attack_direction == CombatEnums.AttackDirection.LEFT:
		local_hit_dir.x += 0.45
	elif attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT:
		local_hit_dir.x -= 0.45
	local_hit_dir = local_hit_dir.normalized()

	var hit_zone: CombatEnums.HitZone = _determine_hit_zone(attack_data, was_blocked, impact_world_pos, struck_part)
	var balance_ratio: float = clampf(current_structure / maxf(1.0, max_structure), 0.0, 1.0)
	var loss_dir: CombatEnums.BalanceLossDirection = _determine_balance_loss_direction(local_hit_dir, hit_zone, attack_data)
	if not was_blocked:
		last_balance_loss_dir = loss_dir
	# Impulso del contacto (N·s) en el punto golpeado: un jab ronda 15, un golpe cargado supera 50
	var speed_factor: float = float(attack_data.get_meta(&"contact_speed_factor", 1.0))
	var travel_dir: Vector3 = attack_data.get_meta(&"contact_travel_dir", raw_impact_vec) as Vector3
	if travel_dir.length_squared() < 0.01:
		travel_dir = kb_dir
	last_contact_point = impact_world_pos if impact_world_pos != Vector3.ZERO else body_hit_anchor
	last_contact_part = struck_part
	last_contact_impulse = travel_dir.normalized() * connection_magnitude * 34.0 * speed_factor * (1.8 if was_blocked else 1.0)
	physical_impact_applied.emit(hit_zone, local_hit_dir, connection_magnitude, was_blocked, balance_ratio, loss_dir)
	last_contact_impulse = Vector3.ZERO

	# Retroceso físico proporcional a la potencia real del golpe (simétrico para jugador y NPCs):
	# - Jabs suaves: retroceso corto que mantiene el combo fluido.
	# - Golpes potentes (cross/hooks fuertes, pesados/KO, patadas, armas, empujones y contras): empujan claramente atrás
	#   y, si el rival está cerca de una pared, provocan choque + rebote físico + micro-stun.
	var is_shove_or_push: bool = (
		attack_data.attack_type == CombatEnums.AttackType.COUNTER
		or String(attack_data.attack_id).contains("shove")
		or String(attack_data.attack_id).contains("push")
	)
	var is_power_blow: bool = (
		attack_data.attack_type == CombatEnums.AttackType.HEAVY
		or attack_data.guard_break
		or attack_data.knockback_force >= 3.6
		or bool(attack_data.get_meta(&"is_ko_strike", false))
	)
	var kb_mult: float = 0.30
	if was_blocked:
		kb_mult = 0.36 if is_power_blow else 0.16
	elif is_shove_or_push:
		kb_mult = 0.96
	elif attack_data.attack_type == CombatEnums.AttackType.HEAVY or bool(attack_data.get_meta(&"is_ko_strike", false)):
		kb_mult = 0.88
	elif is_power_blow:
		kb_mult = 0.62
	# Si el equilibrio está bajo (< 45%), los golpes empujan notablemente más hacia atrás
	if not was_blocked and balance_ratio < 0.45:
		kb_mult *= 1.28

	var world_stumble_dir: Vector3 = kb_dir
	if visual_root != null and not was_blocked and not is_shove_or_push:
		var local_planar: Vector3 = Vector3(local_hit_dir.x, 0.0, local_hit_dir.z)
		if local_planar.length_squared() > 0.02:
			world_stumble_dir = (visual_root.global_transform.basis * local_planar.normalized())
			world_stumble_dir.y = 0.0
			world_stumble_dir = world_stumble_dir.normalized() if world_stumble_dir.length_squared() > 0.001 else kb_dir

	var max_kb_cap: float = 7.4 if is_shove_or_push else (6.8 if is_power_blow else 3.8)
	if was_blocked:
		max_kb_cap = 3.6 if is_power_blow else 1.8
	var kb_force: float = clampf(attack_data.knockback_force * mass_ratio * kb_mult * clampf(connection_magnitude, 0.55, 1.35), 0.55, max_kb_cap)
	# Redirección ambiental en Golpes de Nocaut: proyecta al rival hacia la pared/puerta/caja/borde leído en el entorno
	if not was_blocked and attack_data.has_meta(&"ko_redirect_dir"):
		var redir_v: Variant = attack_data.get_meta(&"ko_redirect_dir")
		if redir_v is Vector3 and (redir_v as Vector3).length_squared() > 0.01:
			var env_d: Vector3 = (redir_v as Vector3).normalized()
			world_stumble_dir = world_stumble_dir.lerp(env_d, 0.72).normalized()

	# Si duele el pecho/torso, cada golpe al pecho o cuerpo te echa notablemente más hacia atrás y encorvado
	var chest_pain_kb: float = get_body_part_pain_ratio(CombatEnums.BodyPart.TORSO)
	if not was_blocked and struck_part in [CombatEnums.BodyPart.TORSO, CombatEnums.BodyPart.BACK] and chest_pain_kb > 0.22:
		kb_force *= (1.0 + chest_pain_kb * 0.32)

	# Los golpes que llegan de lado también empujan de lado
	if not is_shove_or_push and attack_data.has_meta(&"contact_travel_dir"):
		var travel_flat: Vector3 = Vector3(travel_dir.x, 0.0, travel_dir.z)
		if travel_flat.length_squared() > 0.04:
			world_stumble_dir = (world_stumble_dir + travel_flat.normalized()).normalized()
	# De potencia nominal a velocidad de un cuerpo de ~75 kg que se frena con los pies: se suma al movimiento que ya traía
	var push_speed: float = kb_force * (0.80 if is_shove_or_push else 0.62) * speed_factor
	push_speed = maxf(push_speed, (0.40 + connection_magnitude * 1.1) if was_blocked else (0.50 + connection_magnitude * 0.85))
	_knockback_env_scale = clampf(kb_force / maxf(0.1, push_speed), 1.0, 1.7)
	_knockback_velocity = (_knockback_velocity * 0.35 + world_stumble_dir * push_speed).limit_length(6.0)
	_wall_rebound_velocity = Vector3.ZERO
	_wall_slam_checked = false
	cancel_slip_approach()

	var is_ko_strike: bool = bool(attack_data.get_meta(&"is_ko_strike", false))
	var is_combo_ko: bool = bool(attack_data.get_meta(&"is_combo_ko", false))
	var is_self_boss: bool = _is_node_boss(owner_body)
	var is_victim_enemy: bool = (target_group == &"player")

	# Evaluación de Nocaut / Derribo real al conectar un Golpe de Nocaut limpio sin bloqueo:
	# - Raw KO (solo clic derecho): pega fuertísimo, pero NO regala KO ni derribo barato en enemigos frescos.
	# - Combo KO (L->R, L->L->R, L->L->L->R, Esquive->R, Parkour->R, Parry->R): escala su poder de derribo/KO con la combinación.
	var triggered_ko_knockdown: bool = false
	var ko_tier: int = int(attack_data.get_meta(&"ko_tier", 1 if is_combo_ko else 0))
	if is_ko_strike and not was_blocked and current_hp > 0.0:
		var hp_after_r: float = current_hp / maxf(1.0, max_hp)
		var st_after_r: float = current_structure / maxf(1.0, max_structure)
		var was_vulnerable_state: bool = current_state in [
			CombatEnums.CombatState.STRUCTURE_BROKEN,
			CombatEnums.CombatState.WALL_SLAMMED,
		]
		if is_victim_enemy and not is_self_boss:
			var ko_hp_cut: float = 0.12 if ko_tier == 0 else (0.16 if ko_tier == 1 else (0.20 if ko_tier == 2 else 0.24))
			var ko_st_cut: float = 0.0 if ko_tier == 0 else (0.10 if ko_tier == 1 else (0.15 if ko_tier == 2 else 0.20))
			var kd_hp_cut: float = 0.0 if ko_tier == 0 else (0.32 if ko_tier == 1 else (0.44 if ko_tier == 2 else 0.54))
			var kd_st_cut: float = 0.20 if ko_tier == 0 else (0.30 if ko_tier == 1 else (0.40 if ko_tier == 2 else 0.48))
			if hp_after_r <= ko_hp_cut or (ko_st_cut > 0.0 and st_after_r <= ko_st_cut) or was_vulnerable_state:
				# NOCAUT LIMPIO INSTANTÁNEO
				current_hp = 0.0
				hp_changed.emit(current_hp, max_hp)
				attack_data.is_ko_finisher = true
				triggered_ko_knockdown = true
			elif (kd_hp_cut > 0.0 and hp_after_r <= kd_hp_cut) or st_after_r <= kd_st_cut or (is_combo_ko and attack_data.attack_height == CombatEnums.AttackHeight.LOW):
				triggered_ko_knockdown = true
		elif is_victim_enemy and is_self_boss:
			# Jefes: jamás KO barato frescos; solo caen con KO dramático cuando ya están al límite (<= 14% HP)
			if is_combo_ko and ko_tier >= 2 and hp_after_r <= 0.14:
				current_hp = 0.0
				hp_changed.emit(current_hp, max_hp)
				attack_data.is_ko_finisher = true
				triggered_ko_knockdown = true
		else:
			# NPC golpeando al jugador con Golpe de Nocaut: jamás 1-shot injusto; derriba solo si estás roto o en estado crítico
			if current_structure <= 0.0 or hp_after_r <= 0.28:
				triggered_ko_knockdown = true

	hit_received.emit(attacker, attack_data, final_hp_damage, final_structure_damage, was_blocked)
	camera_impact_impulse.emit(clampf(connection_magnitude * (0.20 if was_blocked else (0.68 if triggered_ko_knockdown else 0.48)), 0.1, 1.0))

	if current_hp <= 0.0:
		_handle_death()
		return true

	if triggered_ko_knockdown and not is_self_boss and current_state != CombatEnums.CombatState.TAKEDOWN_VICTIM:
		_cancel_active_attack()
		_combo_hits_landed = 0
		_knockdown_total_duration = knockdown_duration
		_state_timer = knockdown_duration
		_set_state(CombatEnums.CombatState.KNOCKED_DOWN)
		balance_lost.emit(loss_dir, true)
		return true

	if current_state == CombatEnums.CombatState.KNOCKED_DOWN and not was_blocked:
		# Al ser golpeado mientras está en la lona o intentando levantarse: vuelve a desplomarse antes de poder incorporarse
		if attack_data.attack_id == &"low_rising_uppercut_r" and _state_timer < 1.45:
			_state_timer = 1.95
		else:
			_state_timer = clampf(_state_timer + 0.55, 1.45, 2.45)
		_knockdown_total_duration = maxf(_knockdown_total_duration, _state_timer)

	# Sistema de Equilibrio estilo Sekiro: al agotarse la barra entra en Situación Crítica (`STRUCTURE_BROKEN`).
	# En Jefes: no tienen ejecución [F]; tambalean brevemente (2.0s) y al reponerse siguen con equilibrio bajo (ataques suaves).
	# Un rival en la lona sigue caído (el bloque anterior alarga la caída): pasar a STRUCTURE_BROKEN lo ponía de pie de golpe.
	# El jugador sí pasa: es su ventana para salir rodando y no quedarse encerrado en el suelo.
	if current_structure <= 0.0 and not (is_victim_enemy and current_state == CombatEnums.CombatState.KNOCKED_DOWN):
		var already_broken: bool = (current_state == CombatEnums.CombatState.STRUCTURE_BROKEN)
		var enemy_heavy_fall: bool = (not is_self_boss and target_group == &"player" and (connection_magnitude >= 1.15 or attack_data.attack_type == CombatEnums.AttackType.HEAVY))
		_cancel_active_attack()
		_combo_hits_landed = 0
		if (already_broken or enemy_heavy_fall) and not is_self_boss and current_state != CombatEnums.CombatState.TAKEDOWN_VICTIM:
			_knockdown_total_duration = knockdown_duration
			_state_timer = knockdown_duration
			_set_state(CombatEnums.CombatState.KNOCKED_DOWN)
			balance_lost.emit(loss_dir, true)
		elif current_state != CombatEnums.CombatState.STRUCTURE_BROKEN:
			_critical_slowmo_used = false
			_set_state(CombatEnums.CombatState.STRUCTURE_BROKEN)
			_state_timer = 2.0 if is_self_boss else structure_broken_duration
			structure_broken.emit(owner_body)
			balance_lost.emit(loss_dir, false)
	elif not was_blocked and current_state not in [CombatEnums.CombatState.TAKEDOWN_VICTIM, CombatEnums.CombatState.KNOCKED_DOWN]:
		_cancel_active_attack()
		_combo_hits_landed = 0
		_set_state(CombatEnums.CombatState.STUNNED)
		# Stun proporcional al daño, desgaste de equilibrio Y sensibilidad acumulada en cabeza/cuerpo
		var unbalance_bonus: float = (1.0 - balance_ratio) * 0.24
		var head_concussion_bonus: float = 0.0
		if struck_part == CombatEnums.BodyPart.HEAD:
			var head_weak: float = clampf((0.75 - get_body_part_ratio(CombatEnums.BodyPart.HEAD)) / 0.75, 0.0, 1.0)
			head_concussion_bonus = head_weak * 0.28
		elif struck_part == CombatEnums.BodyPart.TORSO or struck_part == CombatEnums.BodyPart.BACK:
			var body_weak: float = clampf((0.75 - get_body_part_ratio(struck_part)) / 0.75, 0.0, 1.0)
			head_concussion_bonus = body_weak * 0.16
		_stun_total_duration = clampf(0.22 + connection_magnitude * 0.19 + unbalance_bonus + head_concussion_bonus, 0.24, 0.96)
		# Jefes en buen estado tienen aplomo marcial: se recomponen más rápido del hit-stun para romper combos largos
		if _is_node_boss(owner_body) and not _is_low_balance_boss(owner_body):
			_stun_total_duration = clampf(_stun_total_duration * 0.62, 0.16, 0.34)
		_state_timer = _stun_total_duration

	return true


func _determine_balance_loss_direction(
	local_hit_dir: Vector3,
	hit_zone: CombatEnums.HitZone,
	attack_data: AttackData
) -> CombatEnums.BalanceLossDirection:
	if hit_zone == CombatEnums.HitZone.BODY and absf(local_hit_dir.x) < 0.72:
		return CombatEnums.BalanceLossDirection.FORWARD
	if attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT and local_hit_dir.x < -0.25:
		return CombatEnums.BalanceLossDirection.LEFT
	if attack_data.attack_direction == CombatEnums.AttackDirection.LEFT and local_hit_dir.x > 0.25:
		return CombatEnums.BalanceLossDirection.RIGHT
	if absf(local_hit_dir.x) >= 0.42 and absf(local_hit_dir.x) >= absf(local_hit_dir.z) * 0.72:
		return CombatEnums.BalanceLossDirection.LEFT if local_hit_dir.x < 0.0 else CombatEnums.BalanceLossDirection.RIGHT
	if local_hit_dir.z < -0.35:
		return CombatEnums.BalanceLossDirection.FORWARD
	return CombatEnums.BalanceLossDirection.BACK


func _resolve_struck_body_part(
	forced_part: int,
	attack_data: AttackData,
	impact_world_pos: Vector3,
	from_blind_spot: bool
) -> CombatEnums.BodyPart:
	if forced_part >= 0:
		var bp: CombatEnums.BodyPart = forced_part as CombatEnums.BodyPart
		if bp == CombatEnums.BodyPart.TORSO and from_blind_spot:
			return CombatEnums.BodyPart.BACK
		return bp
	if from_blind_spot and attack_data.attack_height != CombatEnums.AttackHeight.HIGH:
		return CombatEnums.BodyPart.BACK
	if attack_data.attack_height == CombatEnums.AttackHeight.LOW:
		return CombatEnums.BodyPart.LEGS
	if impact_world_pos != Vector3.ZERO and owner_body != null:
		var rel_y: float = impact_world_pos.y - owner_body.global_position.y
		if rel_y >= 1.38:
			return CombatEnums.BodyPart.HEAD
		if rel_y <= 0.78:
			return CombatEnums.BodyPart.LEGS
		return CombatEnums.BodyPart.BACK if from_blind_spot else CombatEnums.BodyPart.TORSO
	if attack_data.attack_height == CombatEnums.AttackHeight.HIGH:
		return CombatEnums.BodyPart.HEAD
	return CombatEnums.BodyPart.BACK if from_blind_spot else CombatEnums.BodyPart.TORSO


func _determine_hit_zone(attack_data: AttackData, was_blocked: bool, impact_world_pos: Vector3 = Vector3.ZERO, struck_part: CombatEnums.BodyPart = CombatEnums.BodyPart.TORSO) -> CombatEnums.HitZone:
	if was_blocked:
		return CombatEnums.HitZone.GUARD
	var anim_str: String = String(attack_data.animation_state).to_lower()
	if anim_str.contains("uppercut") and struck_part == CombatEnums.BodyPart.HEAD:
		return CombatEnums.HitZone.CHIN_UP
	if struck_part == CombatEnums.BodyPart.HEAD:
		return CombatEnums.HitZone.HEAD
	if struck_part in [CombatEnums.BodyPart.TORSO, CombatEnums.BodyPart.BACK, CombatEnums.BodyPart.LEGS]:
		return CombatEnums.HitZone.BODY
	if impact_world_pos != Vector3.ZERO and owner_body != null:
		var rel_y: float = impact_world_pos.y - owner_body.global_position.y
		if rel_y >= 1.36:
			return CombatEnums.HitZone.HEAD
		if rel_y <= 1.26:
			return CombatEnums.HitZone.BODY
	if attack_data.attack_height == CombatEnums.AttackHeight.MID or anim_str.contains("body"):
		return CombatEnums.HitZone.BODY
	return CombatEnums.HitZone.HEAD


func _begin_attack(attack_data: AttackData, input_dir_world: Vector3, forced_target: Node3D) -> bool:
	var prepared_attack: AttackData = attack_data
	if _is_node_boss(owner_body) and attack_data != null:
		prepared_attack = attack_data.duplicate() as AttackData
		if _is_low_balance_boss(owner_body):
			# Jefe con POCO EQUILIBRIO -> ataque más suave y lento que SÍ puede bloquearse [Q] para contraatacar o atrapar [E]
			prepared_attack.uncounterable = false
			prepared_attack.guard_break = false
			prepared_attack.hp_damage = attack_data.hp_damage * 0.68
			prepared_attack.structure_damage = attack_data.structure_damage * 0.60
			prepared_attack.set_meta(&"boss_soft_low_balance_attack", true)
			prepared_attack.set_meta(&"boss_healthy_unblockable", false)
		else:
			# Jefe en BUEN ESTADO -> NO puede contraatacarse ni bloquearse: SOLO esquivarse
			prepared_attack.uncounterable = true
			prepared_attack.guard_break = true
			prepared_attack.set_meta(&"boss_healthy_unblockable", true)
			prepared_attack.set_meta(&"boss_soft_low_balance_attack", false)

	var is_inspired_strike: bool = false
	if target_group == &"enemies" and _inspired_strike_timer > 0.0 and prepared_attack != null:
		is_inspired_strike = true
		_inspired_strike_timer = 0.0
		prepared_attack = prepared_attack.duplicate() as AttackData
		prepared_attack.startup_time = maxf(0.065, prepared_attack.startup_time * 0.56)
		prepared_attack.active_time = maxf(0.11, prepared_attack.active_time * 0.85)
		prepared_attack.recovery_time = maxf(0.12, prepared_attack.recovery_time * 0.72)
		prepared_attack.hp_damage *= 1.24
		prepared_attack.structure_damage *= 1.38
		prepared_attack.knockback_force *= 1.18
		prepared_attack.set_meta(&"inspired_strike", true)
		restore_stamina(8.0)
		_release_lucidity_slowmo_early(0.18)
		inspired_strike_executed.emit(prepared_attack)

	active_attack = prepared_attack
	_last_attack_id = prepared_attack.attack_id
	_last_anim_state = prepared_attack.animation_state
	_last_strike_hand = _get_attack_hand_sign(prepared_attack)
	_telegraph_sent = false
	_hit_applied_this_attack = false

	soft_lock_target = forced_target if (forced_target != null and is_instance_valid(forced_target)) else find_soft_lock_target(input_dir_world, prepared_attack.magnet_range)

	# Calcular punto 3D exacto del objetivo según la altura del radar/ataque para inclinar golpes en escaleras
	_active_strike_aim_world_pos = Vector3.ZERO
	_active_strike_aim_pitch_deg = 0.0
	if owner_body != null:
		var shoulder_origin: Vector3 = owner_body.global_position + Vector3(0.0, 1.38, 0.0)
		if soft_lock_target != null and is_instance_valid(soft_lock_target):
			_active_strike_aim_world_pos = _compute_target_aim_zone_pos(soft_lock_target, prepared_attack.attack_height)
			var delta_aim: Vector3 = _active_strike_aim_world_pos - shoulder_origin
			var horiz_d: float = maxf(0.45, Vector2(delta_aim.x, delta_aim.z).length())
			_active_strike_aim_pitch_deg = clampf(rad_to_deg(atan2(delta_aim.y, horiz_d)), -52.0, 38.0)
		elif absf(input_dir_world.y) > 0.06:
			var horiz_i: float = maxf(0.25, Vector2(input_dir_world.x, input_dir_world.z).length())
			_active_strike_aim_pitch_deg = clampf(rad_to_deg(atan2(input_dir_world.y, horiz_i)), -48.0, 34.0)
		prepared_attack.set_meta(&"strike_aim_pitch_deg", _active_strike_aim_pitch_deg)

	var is_stationary_ko: bool = bool(prepared_attack.get_meta(&"stationary_ko_strike", false))
	var anim_l: String = String(prepared_attack.animation_state).to_lower()
	var is_straight_strike: bool = anim_l.contains("jab") or anim_l.contains("cross") or anim_l.contains("superman") or anim_l.contains("thrust")
	var is_hook_strike: bool = anim_l.contains("hook") or anim_l.contains("overhand") or anim_l.contains("haymaker") or anim_l.contains("backfist")
	var strike_reach_mult: float = 1.28 if is_straight_strike else (1.20 if is_hook_strike else 1.12)
	if is_inspired_strike:
		strike_reach_mult *= 1.18
	var lunge_dur: float = clampf(maxf(prepared_attack.startup_time, 0.10 if is_inspired_strike else 0.14), 0.10 if is_inspired_strike else 0.14, 0.22)
	if soft_lock_target != null:
		_face_target_instantly(soft_lock_target)
		var is_wep: bool = current_moveset != null and current_moveset.is_weapon_moveset
		var target_c: CombatComponent = _get_combat_component(soft_lock_target)
		var target_stunned: bool = target_c != null and target_c.current_state in [
			CombatEnums.CombatState.STUNNED,
			CombatEnums.CombatState.STRUCTURE_BROKEN,
			CombatEnums.CombatState.WALL_SLAMMED,
		]
		var desired_dist: float = (1.12 if target_stunned else 1.22) if is_wep else (0.84 if target_stunned else 0.90)
		if not is_wep:
			desired_dist = _get_bare_strike_distance(anim_l, desired_dist)
		if prepared_attack.has_meta(&"ground_strike_lunge_dist"):
			desired_dist = float(prepared_attack.get_meta(&"ground_strike_lunge_dist", desired_dist))
		var eff_reach_mult: float = 0.95 if is_stationary_ko else strike_reach_mult
		_perform_magnetic_lunge(soft_lock_target, desired_dist, lunge_dur, eff_reach_mult)
	else:
		var free_dir: Vector3 = Vector3.ZERO
		if input_dir_world.length_squared() > 0.01 and visual_root != null:
			free_dir = Vector3(input_dir_world.x, 0.0, input_dir_world.z).normalized()
			_face_direction_smoothly(free_dir, 0.075)
		else:
			free_dir = _get_forward_dir()
		# Paso corto y natural hacia adelante al golpear al aire (sin impulso exagerado)
		var free_step: float = 0.36 if is_straight_strike else (0.30 if is_hook_strike else 0.24)
		if is_stationary_ko:
			free_step = 0.20
		_perform_free_strike_step(free_dir, free_step, lunge_dur)

	var own_driver: HumanoidSkeletonDriver = _get_own_driver()
	if own_driver != null:
		own_driver.hand_over_strike_reach()
	_set_state(CombatEnums.CombatState.STARTUP)
	var limb_slow: float = 1.0 if is_inspired_strike else get_limb_startup_multiplier(prepared_attack.hitbox_socket)
	var effective_startup: float = maxf(0.055, prepared_attack.startup_time * limb_slow)
	# Ritmo variable realista en NPCs: jabs rápidos difíciles de contraatacar vs ganchos y pesados más lentos/engañadores
	if target_group == &"player":
		effective_startup = _compute_enemy_variable_startup(prepared_attack) * lerpf(1.0, limb_slow, 0.75)
	_state_timer = effective_startup
	attack_started.emit(prepared_attack, soft_lock_target)
	attack_phase_changed.emit(prepared_attack, CombatEnums.CombatState.STARTUP, effective_startup)
	_send_attack_telegraph()
	return true


## Cada golpe tiene su distancia: el jab se lanza desde lejos, el directo a brazo extendido y los curvos pegado al rival.
func _get_bare_strike_distance(anim: String, fallback: float) -> float:
	if anim.contains("kick") or anim.contains("knee") or anim.contains("ground") or anim.contains("shove"):
		return fallback
	if anim.contains("jab"):
		return 1.02
	if anim.contains("cross"):
		return 0.95
	if anim.contains("hook") or anim.contains("uppercut") or anim.contains("gazelle"):
		return 0.84
	return fallback


func _compute_enemy_variable_startup(attack_data: AttackData) -> float:
	var anim_s: String = String(attack_data.animation_state).to_lower()
	var base_t: float = 0.38

	# 1. Velocidad intrínseca por tipo de golpe (jabs veloces vs Raw KO muy telegrafiado vs Combo KO ágil)
	var is_raw_ko: bool = bool(attack_data.get_meta(&"stationary_ko_strike", false))
	var is_combo_ko: bool = bool(attack_data.get_meta(&"is_combo_ko", false))
	if is_raw_ko:
		base_t = randf_range(0.64, 0.78)
	elif is_combo_ko:
		base_t = randf_range(0.40, 0.50)
	elif attack_data.attack_type == CombatEnums.AttackType.HEAVY or anim_s.contains("overhand"):
		base_t = randf_range(0.56, 0.70)
		# A veces un pesado amaga/retrasa levemente el impacto para romper el ritmo automático de [E]
		if randf() < 0.28:
			base_t += 0.11
	elif anim_s.contains("kick"):
		base_t = randf_range(0.28, 0.38)
	elif anim_s.contains("jab"):
		base_t = randf_range(0.22, 0.30)
	elif anim_s.contains("cross") or anim_s.contains("body_hook"):
		base_t = randf_range(0.30, 0.40)
	elif anim_s.contains("uppercut") or anim_s.contains("hook"):
		base_t = randf_range(0.38, 0.48)
	elif String(attack_data.attack_id).contains("shove"):
		base_t = 0.42
	else:
		base_t = randf_range(0.28, 0.42)

	# 2. Factor de arquetipo y Jefe:
	# - Jefe en buen estado: manos élite muy rápidas (0.72x)
	# - Jefe con POCO EQUILIBRIO: golpes visiblemente más suaves y lentos (1.28x) abiertos a bloqueo/contraataque
	var arch_mult: float = 1.0
	var is_soft_boss: bool = _is_low_balance_boss(owner_body)
	if _is_node_boss(owner_body):
		arch_mult = 1.28 if is_soft_boss else 0.72
	elif stats != null:
		match stats.archetype:
			CombatEnums.EnemyArchetype.RUSHER:
				arch_mult = 0.84
			CombatEnums.EnemyArchetype.HEAVY_LEADER:
				arch_mult = 1.12

	# 3. Aceleración en combos (en Jefe con poco equilibrio no acelera: mantiene el ritmo cansado)
	var combo_mult: float = 1.0 if is_soft_boss else (0.87 if (_combo_step_light + _combo_step_heavy) >= 1 else 1.0)

	var min_clamp: float = 0.44 if is_soft_boss else (0.54 if is_raw_ko else (0.19 if attack_data.attack_type != CombatEnums.AttackType.HEAVY else 0.36))
	return clampf(base_t * arch_mult * combo_mult, min_clamp, 0.86)


func _process_timed_state() -> void:
	match current_state:
		CombatEnums.CombatState.STARTUP:
			# Si el atacante estaba en punto ciego y el jugador giró el mouse a tiempo, dispara el prompt ahora
			if not _telegraph_sent and active_attack != null:
				_send_attack_telegraph()
			if _state_timer <= 0.0:
				_set_state(CombatEnums.CombatState.ACTIVE)
				var stam_fat_act: float = get_stamina_fatigue_factor()
				var base_act: float = maxf(0.14, active_attack.active_time if active_attack != null else 0.16)
				var active_dur: float = base_act * lerpf(1.0, 1.28, stam_fat_act)
				_state_timer = active_dur
				_hit_victims_this_attack.clear()
				_prev_strike_socket_pos = _get_hitbox_origin(active_attack.hitbox_socket if active_attack != null else &"hand_r")
				attack_phase_changed.emit(active_attack, CombatEnums.CombatState.ACTIVE, active_dur)
				_begin_strike_reach(active_dur)
				_poll_physical_strike_contact()
		CombatEnums.CombatState.ACTIVE:
			if _state_timer <= 0.0:
				_check_physical_evade_miss_on_active_end()
				_set_state(CombatEnums.CombatState.RECOVERY)
				var base_rec: float = active_attack.recovery_time if active_attack != null else 0.22
				var rec_dur: float = base_rec * lerpf(1.0, 1.54, get_stamina_fatigue_factor())
				_state_timer = rec_dur
				attack_phase_changed.emit(active_attack, CombatEnums.CombatState.RECOVERY, rec_dur)
		CombatEnums.CombatState.RECOVERY:
			if _state_timer <= 0.0:
				active_attack = null
				attack_phase_changed.emit(null, CombatEnums.CombatState.IDLE, 0.0)
				_set_state(CombatEnums.CombatState.IDLE)
		CombatEnums.CombatState.DODGING, CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.WALL_SLAMMED, CombatEnums.CombatState.COUNTERING, CombatEnums.CombatState.COUNTER_WHIFF, CombatEnums.CombatState.GRAPPLED_VICTIM:
			if _state_timer <= 0.0:
				_set_state(CombatEnums.CombatState.IDLE)
		CombatEnums.CombatState.KNOCKED_DOWN:
			if _state_timer <= 0.0:
				_set_structure(maxf(current_structure, max_structure * 0.60))
				_set_state(CombatEnums.CombatState.IDLE)
		CombatEnums.CombatState.STRUCTURE_BROKEN:
			if _state_timer <= 0.0:
				# En Jefes: se recompone todavía con equilibrio bajo (30%) lanzando ataques suaves antes de recuperar postura total
				var recover_ratio: float = 0.30 if _is_node_boss(owner_body) else 0.50
				_set_structure(max_structure * recover_ratio)
				_set_state(CombatEnums.CombatState.IDLE)
		CombatEnums.CombatState.TAKEDOWN_ATTACKER, CombatEnums.CombatState.TAKEDOWN_VICTIM:
			if _state_timer <= 0.0 and is_alive():
				_set_state(CombatEnums.CombatState.IDLE)


func _send_attack_telegraph() -> void:
	if _telegraph_sent or active_attack == null or owner_body == null:
		return

	var notified_target: Node3D = soft_lock_target
	if notified_target == null:
		notified_target = find_soft_lock_target(Vector3.ZERO, active_attack.range_distance + 1.4)

	if notified_target != null and is_instance_valid(notified_target):
		if not has_clear_strike_path(notified_target):
			return
		var target_perception: ThreatPerceptionComponent = notified_target.get_node_or_null("Components/ThreatPerceptionComponent") as ThreatPerceptionComponent
		var in_blind_spot: bool = target_perception != null and target_perception.is_node_in_blind_spot(owner_body)
		if not in_blind_spot:
			_telegraph_sent = true
			var target_dodge: AdaptiveDodgeComponent = _get_dodge_component(notified_target)
			if target_dodge != null:
				target_dodge.register_incoming_attack(owner_body, active_attack, maxf(0.18, _state_timer))
			var target_combat: CombatComponent = _get_combat_component(notified_target)
			if target_combat != null:
				target_combat.notify_critical_incoming_opportunity()
			if notified_target.has_method(&"on_incoming_attack_telegraphed"):
				notified_target.call(&"on_incoming_attack_telegraphed", owner_body, active_attack)
			attack_telegraphed.emit(owner_body, notified_target, active_attack)


func _get_own_driver() -> HumanoidSkeletonDriver:
	return (owner_body as FighterBase).humanoid_driver if owner_body is FighterBase else null


func take_knockback_velocity() -> Vector3:
	var v: Vector3 = _knockback_velocity
	_knockback_velocity = Vector3.ZERO
	return v


## Lanza la mano/pie hacia el cuerpo real del rival. Armas, rodillas y golpes al suelo conservan su trayectoria propia.
func _begin_strike_reach(active_dur: float) -> void:
	_strike_reach_active = false
	_strike_peak_speed = 0.0
	_strike_travel_dir = _get_forward_dir()
	if active_attack == null:
		return
	var sock: StringName = active_attack.hitbox_socket
	if sock not in [&"hand_l", &"hand_r", &"foot_l", &"foot_r"]:
		return
	if (current_moveset != null and current_moveset.is_weapon_moveset) or bool(active_attack.get_meta(&"is_low_ground_strike", false)):
		return
	var driver: HumanoidSkeletonDriver = _get_own_driver()
	var goal: Vector3 = _compute_strike_reach_goal()
	if driver == null or goal == Vector3.ZERO:
		return
	_strike_reach_active = true
	var anim: String = String(active_attack.animation_state).to_lower()
	var side: float = 1.0 if sock in [&"hand_r", &"foot_r"] else -1.0
	var fwd: Vector3 = _get_forward_dir()
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var curve: Vector3 = Vector3.ZERO
	var max_ext: float = 0.985
	if anim.contains("uppercut") or anim.contains("gazelle"):
		max_ext = 0.84
		curve = Vector3(0.0, -0.16, 0.0)
	elif anim.contains("overhand") or anim.contains("haymaker"):
		curve = right * side * 0.10 + Vector3(0.0, 0.14, 0.0)
		max_ext = 0.95
	elif anim.contains("hook") or anim.contains("backfist"):
		curve = right * side * 0.17
		max_ext = 0.86
	driver.begin_strike_reach(sock, goal, curve, active_dur * 0.62, max_ext)


## Punto donde debe quedar la muñeca/tobillo para que los nudillos toquen la superficie del rival.
func _compute_strike_reach_goal() -> Vector3:
	if soft_lock_target == null or not is_instance_valid(soft_lock_target) or not (soft_lock_target is FighterBase) or owner_body == null:
		return Vector3.ZERO
	var victim: FighterBase = soft_lock_target as FighterBase
	if victim.humanoid_driver == null:
		return Vector3.ZERO
	var fwd: Vector3 = _get_forward_dir()
	var to_v: Vector3 = victim.global_position - owner_body.global_position
	to_v.y = 0.0
	if to_v.length() > 2.1 or fwd.dot(to_v.normalized()) < 0.25:
		return Vector3.ZERO
	var bone: String = "Spine2"
	if active_attack.attack_height == CombatEnums.AttackHeight.HIGH:
		bone = "Head"
	elif active_attack.attack_height == CombatEnums.AttackHeight.LOW:
		var dl: float = victim.humanoid_driver.get_bone_world_position("LeftLeg").distance_squared_to(owner_body.global_position)
		var dr: float = victim.humanoid_driver.get_bone_world_position("RightLeg").distance_squared_to(owner_body.global_position)
		bone = "LeftUpLeg" if dl < dr else "RightUpLeg"
	var hb: Dictionary = victim.humanoid_driver.get_hurtbox_sphere(bone)
	if hb.is_empty():
		return Vector3.ZERO
	var center: Vector3 = hb["center"] as Vector3
	var from: Vector3 = owner_body.global_position + Vector3(0.0, 1.38, 0.0)
	if active_attack.hitbox_socket in [&"foot_l", &"foot_r"]:
		from.y = owner_body.global_position.y + 0.92
	var line: Vector3 = (center - from).normalized()
	var side: float = 1.0 if active_attack.hitbox_socket in [&"hand_r", &"foot_r"] else -1.0
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var anim: String = String(active_attack.animation_state).to_lower()
	if anim.contains("uppercut") or anim.contains("gazelle"):
		_strike_travel_dir = (line * 0.55 + Vector3.UP * 0.80).normalized()
	elif anim.contains("hook") or anim.contains("backfist"):
		_strike_travel_dir = (line * 0.62 - right * side * 0.78).normalized()
	elif anim.contains("overhand") or anim.contains("haymaker"):
		_strike_travel_dir = (line * 0.85 - Vector3.UP * 0.35 - right * side * 0.35).normalized()
	else:
		_strike_travel_dir = line
	return center - _strike_travel_dir * (float(hb["radius"]) * 0.80 + 0.075)


## Corrige la trayectoria solo en la primera mitad: después el golpe va lanzado y una esquiva tardía lo hace fallar.
func _track_strike_reach() -> void:
	if not _strike_reach_active or active_attack == null:
		return
	var driver: HumanoidSkeletonDriver = _get_own_driver()
	if driver == null or driver.get_strike_reach_progress() > 0.55 or not _hit_victims_this_attack.is_empty():
		return
	var goal: Vector3 = _compute_strike_reach_goal()
	if goal != Vector3.ZERO:
		driver.update_strike_reach(goal)


## Detección física 3D continua frame-a-frame durante ACTIVE:
## Barre la trayectoria real del puño/pie/arma del modelo 3D contra los Hurtboxes 3D montados en los huesos del rival (Capa 64).
## Si el puño pasa por el aire o el rival agachó/movió su cabeza/cuerpo fuera de la trayectoria -> NO conecta.
func _poll_physical_strike_contact() -> void:
	if active_attack == null or owner_body == null or not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	if active_attack.attack_type == CombatEnums.AttackType.LIGHT and not _hit_victims_this_attack.is_empty():
		return

	var sock_name: StringName = active_attack.hitbox_socket
	var raw_socket_pos: Vector3 = _get_hitbox_origin(sock_name)
	var fwd: Vector3 = _get_forward_dir()
	var is_wep: bool = (current_moveset != null and current_moveset.is_weapon_moveset) or sock_name == &"weapon_socket"
	var is_low_ground: bool = bool(active_attack.get_meta(&"is_low_ground_strike", false))
	var is_low_kick: bool = (not is_low_ground and active_attack.attack_height == CombatEnums.AttackHeight.LOW and (sock_name == &"foot_l" or sock_name == &"foot_r"))
	var y_bias: float = float(active_attack.get_meta(&"ground_strike_y_bias", 0.0)) if is_low_ground else (-0.06 if is_low_kick else 0.0)
	if is_wep and not is_low_ground:
		if active_attack.attack_height == CombatEnums.AttackHeight.LOW:
			y_bias = -0.26
		elif active_attack.attack_height == CombatEnums.AttackHeight.HIGH:
			y_bias = 0.06
	var anim_low: String = String(active_attack.animation_state).to_lower()
	var is_straight_reach: bool = anim_low.contains("jab") or anim_low.contains("cross") or anim_low.contains("superman")
	var is_hook_reach: bool = anim_low.contains("hook") or anim_low.contains("overhand") or anim_low.contains("haymaker") or anim_low.contains("backfist")
	var tip_len: float = 0.68 if is_wep else (0.36 if (is_low_ground or is_low_kick) else (0.42 if is_straight_reach else (0.37 if is_hook_reach else 0.32)))
	var strike_dir_3d: Vector3 = fwd
	var on_elevation_diff: bool = false
	var target_is_stunned: bool = false
	if soft_lock_target != null and is_instance_valid(soft_lock_target) and not is_low_ground:
		var sl_c: CombatComponent = _get_combat_component(soft_lock_target)
		target_is_stunned = sl_c != null and sl_c.current_state in [
			CombatEnums.CombatState.STUNNED,
			CombatEnums.CombatState.STRUCTURE_BROKEN,
			CombatEnums.CombatState.WALL_SLAMMED,
		]
		var dy_elev: float = soft_lock_target.global_position.y - owner_body.global_position.y
		if absf(dy_elev) > 0.14 or absf(_active_strike_aim_pitch_deg) > 8.0 or target_is_stunned:
			on_elevation_diff = absf(dy_elev) > 0.14 or absf(_active_strike_aim_pitch_deg) > 8.0
			var live_zone_pos: Vector3 = _compute_target_aim_zone_pos(soft_lock_target, active_attack.attack_height)
			_active_strike_aim_world_pos = live_zone_pos
			var to_zone: Vector3 = live_zone_pos - raw_socket_pos
			if to_zone.length_squared() > 0.002:
				strike_dir_3d = to_zone.normalized()
	elif absf(_active_strike_aim_pitch_deg) > 6.0:
		var p_rad: float = deg_to_rad(_active_strike_aim_pitch_deg)
		strike_dir_3d = (fwd * cos(p_rad) + Vector3(0.0, sin(p_rad), 0.0)).normalized()

	# Puños y pies: solo cuenta el volumen real de nudillos/empeine, sin alargar el brazo de forma invisible
	var is_bare_limb: bool = not is_wep and not is_low_ground and sock_name in [&"hand_l", &"hand_r", &"foot_l", &"foot_r"]
	var is_foot: bool = sock_name in [&"foot_l", &"foot_r"]
	if is_bare_limb:
		tip_len = 0.11 if is_foot else 0.09
		y_bias = 0.0
		if _strike_reach_active:
			strike_dir_3d = _strike_travel_dir

	var tip_offset: Vector3 = strike_dir_3d * tip_len + Vector3(0.0, y_bias, 0.0)
	var cur_pos: Vector3 = raw_socket_pos + tip_offset
	var prev_pos: Vector3 = _prev_strike_socket_pos + tip_offset
	var tick: float = maxf(0.004, get_physics_process_delta_time())
	_strike_peak_speed = maxf(_strike_peak_speed, raw_socket_pos.distance_to(_prev_strike_socket_pos) / tick)
	_prev_strike_socket_pos = raw_socket_pos

	# Física de impacto: empujar props RigidBody3D (`env_throwable`) solo si el puño/arma pasa cerca
	for prop_node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if prop_node is RigidBody3D:
			var rb: RigidBody3D = prop_node as RigidBody3D
			if rb.global_position.distance_to(cur_pos) <= (0.55 if is_wep else 0.38):
				rb.apply_central_impulse((fwd + Vector3(0.0, 0.25, 0.0)).normalized() * active_attack.knockback_force * 1.4)

	if _strike_query_sphere == null:
		_strike_query_sphere = SphereShape3D.new()
	_strike_query_sphere.radius = 0.30 if is_wep else (0.27 if (is_low_ground or is_low_kick) else (0.26 if (on_elevation_diff or target_is_stunned or is_hook_reach) else 0.24))

	if is_bare_limb:
		_strike_query_sphere.radius = 0.13 if is_foot else 0.085

	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = _strike_query_sphere
	q.collision_mask = HumanoidSkeletonDriver.HURTBOX_COLLISION_LAYER
	q.collide_with_areas = true
	q.collide_with_bodies = false

	# Barrer puntos a lo largo del recorrido real del puño/pie/rodilla/arma entre el frame anterior y el actual
	var best_per_victim: Dictionary = {}
	var sweep_steps: int = 5 if is_bare_limb else (4 if is_low_ground else 3)
	for step_i: int in range(sweep_steps):
		var t: float = float(step_i) / float(sweep_steps - 1)
		var sample_p: Vector3 = prev_pos.lerp(cur_pos, t)
		q.transform = Transform3D(Basis.IDENTITY, sample_p)
		var hits: Array[Dictionary] = space.intersect_shape(q, 16)
		for h: Dictionary in hits:
			var col_obj: Variant = h.get("collider", null)
			if not (col_obj is Area3D):
				continue
			var area: Area3D = col_obj as Area3D
			var v_var: Variant = area.get_meta(&"hurtbox_owner", null)
			if not (v_var is Node3D):
				continue
			var victim: Node3D = v_var as Node3D
			if victim == owner_body or not victim.is_in_group(target_group):
				continue
			if _hit_victims_this_attack.has(victim):
				continue
			if not has_clear_strike_path(victim):
				continue

			var raw_part: CombatEnums.BodyPart = area.get_meta(&"body_part", CombatEnums.BodyPart.TORSO) as CombatEnums.BodyPart
			var exact_part: CombatEnums.BodyPart = _refine_part_front_or_back(victim, raw_part, sample_p)
			var score: float = _score_hurtbox_match(victim, exact_part, area.global_position.distance_to(sample_p))
			var vid: int = victim.get_instance_id()
			if not best_per_victim.has(vid) or score > float((best_per_victim[vid] as Dictionary)["score"]):
				best_per_victim[vid] = {
					"victim": victim,
					"part": exact_part,
					"contact_pos": sample_p.lerp(area.global_position, 0.45),
					"score": score,
				}

	if best_per_victim.is_empty():
		return

	var hit_connected: bool = false
	for entry_v: Variant in best_per_victim.values():
		var entry: Dictionary = entry_v as Dictionary
		var victim: Node3D = entry["victim"] as Node3D
		var struck_part: CombatEnums.BodyPart = entry["part"] as CombatEnums.BodyPart
		var contact_pos: Vector3 = entry["contact_pos"] as Vector3

		var to_victim: Vector3 = victim.global_position - owner_body.global_position
		to_victim.y = 0.0
		var hit_dir: Vector3 = to_victim.normalized() if to_victim.length_squared() > 0.001 else fwd
		if not victim.has_method(&"receive_hit"):
			continue

		var strike_atk: AttackData = active_attack
		var pwr_mult: float = get_strike_power_multiplier(sock_name)
		var kb_stam_mult: float = get_stamina_knockback_multiplier()
		if not is_equal_approx(pwr_mult, 1.0) or not is_equal_approx(kb_stam_mult, 1.0):
			strike_atk = active_attack.duplicate() as AttackData
			strike_atk.hp_damage = active_attack.hp_damage * pwr_mult
			strike_atk.structure_damage = active_attack.structure_damage * lerpf(0.36, 1.15, clampf((pwr_mult - 0.30) / 0.85, 0.0, 1.0))
			strike_atk.knockback_force = active_attack.knockback_force * kb_stam_mult
			strike_atk.hitstop_duration = active_attack.hitstop_duration * lerpf(0.55, 1.0, clampf((pwr_mult - 0.30) / 0.70, 0.0, 1.0))

		# Datos físicos del contacto: hacia dónde viajaba el puño y a qué velocidad real llegó
		if is_bare_limb:
			strike_atk.set_meta(&"contact_travel_dir", _strike_travel_dir)
			strike_atk.set_meta(&"contact_speed_factor", clampf(_strike_peak_speed / 7.5, 0.75, 1.30))
		var landed: bool = bool(victim.call(&"receive_hit", owner_body, strike_atk, hit_dir, contact_pos, int(struck_part)))
		if is_bare_limb:
			strike_atk.remove_meta(&"contact_travel_dir")
			strike_atk.remove_meta(&"contact_speed_factor")
		_hit_victims_this_attack.append(victim)
		if landed:
			hit_connected = true
			# El rival frena al atacante: parte del impulso del paso se queda en el impacto
			_lunge_velocity *= 0.35
			var own_driver: HumanoidSkeletonDriver = _get_own_driver()
			if own_driver != null:
				own_driver.notify_strike_contact(_strike_travel_dir)
			var v_combat: CombatComponent = _get_combat_component(victim)
			var was_blocked: bool = v_combat != null and v_combat.is_guarding()
			var is_heavy_hit: bool = active_attack.attack_type in [CombatEnums.AttackType.HEAVY, CombatEnums.AttackType.COUNTER] or active_attack.is_ko_finisher
			var v_hp_r: float = (v_combat.current_hp / maxf(1.0, v_combat.max_hp)) if v_combat != null else 1.0
			var is_ko_now: bool = (v_combat != null and not v_combat.is_alive()) or active_attack.is_ko_finisher
			_spawn_contact_impact_fx(contact_pos, struck_part, was_blocked, hit_dir, is_heavy_hit, is_ko_now, v_hp_r)
			if not was_blocked:
				_combo_hits_landed += 1
				var is_raw_ko_hit: bool = bool(active_attack.get_meta(&"stationary_ko_strike", false))
				var refund: float = 2.5 if is_raw_ko_hit else (4.0 if active_attack.attack_type == CombatEnums.AttackType.HEAVY else 3.5)
				restore_stamina(refund)
			attack_landed.emit(victim, strike_atk, was_blocked)
			var is_ko_hit: bool = bool(strike_atk.get_meta(&"is_ko_strike", false))
			var caused_ko_or_fall: bool = (
				is_ko_hit
				and not was_blocked
				and v_combat != null
				and (not v_combat.is_alive() or v_combat.current_state == CombatEnums.CombatState.KNOCKED_DOWN or strike_atk.is_ko_finisher)
			)
			var kick: float = 0.78 if caused_ko_or_fall else (0.52 if is_ko_hit else (0.45 if active_attack.attack_type == CombatEnums.AttackType.HEAVY else 0.18))
			camera_impact_impulse.emit(kick * (0.45 if was_blocked else 1.0))
			if caused_ko_or_fall and target_group == &"enemies":
				_trigger_counter_slowmo(0.42, 0.30)
			elif active_attack.attack_type in [CombatEnums.AttackType.HEAVY, CombatEnums.AttackType.COUNTER] and active_attack.hitstop_duration > 0.0:
				_trigger_hitstop(active_attack.hitstop_duration * (0.85 if is_ko_hit else 0.65))
			if active_attack.attack_type == CombatEnums.AttackType.LIGHT:
				break

	if hit_connected and env_component != null and current_moveset != null and current_moveset.is_weapon_moveset:
		env_component.consume_weapon_durability(1)


func _compute_target_aim_zone_pos(target: Node3D, height: CombatEnums.AttackHeight) -> Vector3:
	if target == null or not is_instance_valid(target):
		return Vector3.ZERO
	var scale_y: float = 1.0
	var driver: HumanoidSkeletonDriver = null
	if target is FighterBase:
		var fb: FighterBase = target as FighterBase
		driver = fb.humanoid_driver
		if fb.stats != null:
			scale_y = clampf(fb.stats.visual_scale, 0.75, 1.45)
	if driver != null and driver.skeleton != null:
		match height:
			CombatEnums.AttackHeight.HIGH:
				return driver.get_bone_world_position("Head") + Vector3(0.0, 0.02 * scale_y, 0.0)
			CombatEnums.AttackHeight.MID:
				return driver.get_bone_world_position("Spine2")
			_:
				return (driver.get_bone_world_position("LeftUpLeg") + driver.get_bone_world_position("RightUpLeg")) * 0.5
	match height:
		CombatEnums.AttackHeight.HIGH:
			return target.global_position + Vector3(0.0, 1.54 * scale_y, 0.0)
		CombatEnums.AttackHeight.MID:
			return target.global_position + Vector3(0.0, 1.12 * scale_y, 0.0)
		_:
			return target.global_position + Vector3(0.0, 0.56 * scale_y, 0.0)


func _refine_part_front_or_back(victim: Node3D, raw_part: CombatEnums.BodyPart, contact_pos: Vector3) -> CombatEnums.BodyPart:
	if raw_part != CombatEnums.BodyPart.TORSO:
		return raw_part
	var v_vis: Node3D = victim.get_node_or_null("VisualRoot") as Node3D
	var v_fwd: Vector3 = -v_vis.global_transform.basis.z if v_vis != null else -victim.global_transform.basis.z
	v_fwd.y = 0.0
	v_fwd = v_fwd.normalized() if v_fwd.length_squared() > 0.001 else Vector3.FORWARD

	var from_victim_to_att: Vector3 = owner_body.global_position - victim.global_position
	from_victim_to_att.y = 0.0
	var from_victim_to_contact: Vector3 = contact_pos - victim.global_position
	from_victim_to_contact.y = 0.0
	var dot_att: float = v_fwd.dot(from_victim_to_att.normalized()) if from_victim_to_att.length_squared() > 0.001 else 1.0
	var dot_cnt: float = v_fwd.dot(from_victim_to_contact.normalized()) if from_victim_to_contact.length_squared() > 0.001 else 1.0
	if dot_att < -0.22 or dot_cnt < -0.25:
		return CombatEnums.BodyPart.BACK
	return CombatEnums.BodyPart.TORSO


func _score_hurtbox_match(victim: Node3D, part: CombatEnums.BodyPart, dist_to_bone: float) -> float:
	var score: float = 2.0 - dist_to_bone * 4.0
	var v_combat: CombatComponent = _get_combat_component(victim)
	if v_combat != null and v_combat.is_guarding():
		if part == CombatEnums.BodyPart.LEFT_ARM or part == CombatEnums.BodyPart.RIGHT_ARM:
			score += 1.6
	if active_attack != null:
		if active_attack.attack_height == CombatEnums.AttackHeight.HIGH and part == CombatEnums.BodyPart.HEAD:
			score += 1.35
		elif active_attack.attack_height == CombatEnums.AttackHeight.MID and (part == CombatEnums.BodyPart.TORSO or part == CombatEnums.BodyPart.BACK):
			score += 1.25
		elif active_attack.attack_height == CombatEnums.AttackHeight.LOW and part == CombatEnums.BodyPart.LEGS:
			score += 1.25
	return score


## Si un golpe terminó sin tocar ningún hurtbox 3D mientras el rival se agachó/inclinó físicamente fuera del camino,
## premia ese esquive físico real (sin impactos fantasma al aire).
func _check_physical_evade_miss_on_active_end() -> void:
	if not _hit_victims_this_attack.is_empty() or active_attack == null or owner_body == null or not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		var cand: Node3D = node as Node3D
		if owner_body.global_position.distance_to(cand.global_position) > 1.75:
			continue
		var cand_dodge: AdaptiveDodgeComponent = _get_dodge_component(cand)
		if cand_dodge != null and (cand_dodge.is_dodging or (cand_dodge.is_planted_stance and cand_dodge.planted_lean.length() > 0.35)):
			cand_dodge.notify_physical_evade_miss(owner_body, active_attack)
			break


static func _make_impact_quad(col: Color) -> QuadMesh:
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(0.045, 0.045)
	var smat: StandardMaterial3D = StandardMaterial3D.new()
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	smat.albedo_color = col
	qm.material = smat
	return qm


static func _get_impact_fx_meshes() -> Dictionary:
	if SettingsManager == null:
		return {}
	if SettingsManager.impact_fx_meshes.is_empty():
		SettingsManager.impact_fx_meshes[&"block"] = _make_impact_quad(Color(0.75, 0.90, 1.0, 0.85))
		SettingsManager.impact_fx_meshes[&"head"] = _make_impact_quad(Color(0.56, 0.015, 0.018, 0.94))
		SettingsManager.impact_fx_meshes[&"body"] = _make_impact_quad(Color(0.46, 0.012, 0.015, 0.90))
		SettingsManager.impact_fx_meshes[&"blood_heavy"] = _make_impact_quad(Color(0.36, 0.008, 0.010, 0.96))
	return SettingsManager.impact_fx_meshes


static func _ensure_impact_fx_pool(tree_root: Node) -> Array[CPUParticles3D]:
	var pool_holder: Node = tree_root.get_node_or_null("PooledImpactFXRoot")
	if pool_holder != null:
		var existing: Array[CPUParticles3D] = []
		for ch: Node in pool_holder.get_children():
			if ch is CPUParticles3D:
				existing.append(ch as CPUParticles3D)
		if not existing.is_empty():
			return existing

	var meshes: Dictionary = _get_impact_fx_meshes()
	var body_mesh: QuadMesh = meshes.get(&"body", null) as QuadMesh
	pool_holder = Node.new()
	pool_holder.name = "PooledImpactFXRoot"
	pool_holder.set_meta(&"fx_cursor", 0)
	tree_root.add_child(pool_holder)

	var created: Array[CPUParticles3D] = []
	for i: int in range(8):
		var p: CPUParticles3D = CPUParticles3D.new()
		p.name = "PooledImpactFX_%d" % i
		p.one_shot = true
		p.explosiveness = 0.96
		p.amount = 14
		p.lifetime = 0.34
		p.direction = Vector3(0.0, 0.35, 0.0)
		p.spread = 52.0
		p.initial_velocity_min = 2.0
		p.initial_velocity_max = 5.2
		p.gravity = Vector3(0.0, -11.5, 0.0)
		p.scale_amount_min = 0.45
		p.scale_amount_max = 1.35
		p.mesh = body_mesh
		p.emitting = false
		pool_holder.add_child(p)
		created.append(p)
	return created


static func _ensure_blood_splatter_pool(tree_root: Node) -> Array[MeshInstance3D]:
	var holder: Node = tree_root.get_node_or_null("PooledBloodSplatterRoot")
	if holder != null:
		var existing: Array[MeshInstance3D] = []
		for ch: Node in holder.get_children():
			if ch is MeshInstance3D:
				existing.append(ch as MeshInstance3D)
		if not existing.is_empty():
			return existing

	var sh: Shader = load("res://shaders/blood_splatter.gdshader") as Shader
	if sh == null:
		return []

	holder = Node.new()
	holder.name = "PooledBloodSplatterRoot"
	holder.set_meta(&"splatter_cursor", 0)
	tree_root.add_child(holder)

	var created: Array[MeshInstance3D] = []
	var max_decals: int = 18 if OS.has_feature("web") else 28
	for i: int in range(max_decals):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "BloodSplatter_%d" % i
		var pm: PlaneMesh = PlaneMesh.new()
		pm.size = Vector2(1.0, 1.0)
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter(&"seed", float(i) * 3.17 + 1.0)
		mat.set_shader_parameter(&"spread", 1.0)
		mat.set_shader_parameter(&"opacity", 0.90)
		mat.set_shader_parameter(&"is_puddle", 0.0)
		pm.material = mat
		mi.mesh = pm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		holder.add_child(mi)
		created.append(mi)
	return created


## Estampa salpicaduras o charcos de sangre brillantes sobre pisos, escalones y paredes cercanas (pool reciclable).
static func spawn_blood_splatter_on_surface(
	tree_root: Node,
	world_3d: World3D,
	origin_pos: Vector3,
	spray_dir: Vector3,
	is_heavy: bool = false,
	is_puddle: bool = false,
	custom_scale: float = -1.0
) -> void:
	if tree_root == null or world_3d == null:
		return
	var pool: Array[MeshInstance3D] = _ensure_blood_splatter_pool(tree_root)
	if pool.is_empty():
		return
	var holder: Node = tree_root.get_node_or_null("PooledBloodSplatterRoot")
	var space: PhysicsDirectSpaceState3D = world_3d.direct_space_state
	if space == null:
		return

	# 1. Proyección hacia el piso / escalón (Capa 1 + Capa 128 escalones reales)
	var floor_orig: Vector3 = origin_pos + Vector3(randf_range(-0.18, 0.18), 0.12, randf_range(-0.18, 0.18))
	if not is_puddle and spray_dir.length_squared() > 0.01:
		var flat_s: Vector3 = Vector3(spray_dir.x, 0.0, spray_dir.z).normalized()
		floor_orig += flat_s * randf_range(0.16, 0.58)
	var q_floor: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		floor_orig,
		floor_orig + Vector3(0.0, -2.4, 0.0),
		129
	)
	var hit_f: Dictionary = space.intersect_ray(q_floor)
	if not hit_f.is_empty():
		var f_pos: Vector3 = hit_f["position"] as Vector3
		var f_nrm: Vector3 = (hit_f["normal"] as Vector3).normalized()
		var sz_f: float = custom_scale if custom_scale > 0.0 else (randf_range(0.75, 1.05) if is_puddle else (randf_range(0.42, 0.68) if is_heavy else randf_range(0.24, 0.42)))
		_place_blood_decal_from_pool(tree_root, holder, pool, f_pos + f_nrm * 0.014, f_nrm, sz_f, is_puddle)

	# 2. En impactos fuertes o a la cabeza, también salpicar sangre sobre la pared/puerta detrás del rival
	if is_heavy and not is_puddle and spray_dir.length_squared() > 0.01:
		var s_dir: Vector3 = spray_dir.normalized()
		var q_wall: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			origin_pos,
			origin_pos + s_dir * 2.15,
			1
		)
		var hit_w: Dictionary = space.intersect_ray(q_wall)
		if not hit_w.is_empty():
			var w_pos: Vector3 = hit_w["position"] as Vector3
			var w_nrm: Vector3 = (hit_w["normal"] as Vector3).normalized()
			if absf(w_nrm.y) < 0.55:
				var sz_w: float = randf_range(0.45, 0.78)
				_place_blood_decal_from_pool(tree_root, holder, pool, w_pos + w_nrm * 0.015, w_nrm, sz_w, false)


static func _place_blood_decal_from_pool(
	tree_root: Node,
	holder: Node,
	pool: Array[MeshInstance3D],
	world_pos: Vector3,
	normal: Vector3,
	size_m: float,
	is_puddle: bool
) -> void:
	var cursor: int = int(holder.get_meta(&"splatter_cursor", 0)) if holder != null else 0
	var decal: MeshInstance3D = pool[cursor % pool.size()]
	if holder != null:
		holder.set_meta(&"splatter_cursor", (cursor + 1) % pool.size())
	if decal == null or not is_instance_valid(decal):
		return

	var up_n: Vector3 = normal.normalized()
	var ref_z: Vector3 = Vector3.FORWARD if absf(up_n.z) < 0.85 else Vector3.RIGHT
	var x_axis: Vector3 = up_n.cross(ref_z).normalized()
	var z_axis: Vector3 = x_axis.cross(up_n).normalized()
	var rot_basis: Basis = Basis(x_axis, up_n, z_axis).orthonormalized().rotated(up_n, randf_range(0.0, TAU))

	decal.global_transform = Transform3D(rot_basis, world_pos)
	decal.scale = Vector3(size_m, 1.0, size_m)
	decal.visible = true

	var pm: PlaneMesh = decal.mesh as PlaneMesh
	var mat: ShaderMaterial = pm.material as ShaderMaterial if pm != null else null
	if mat != null:
		mat.set_shader_parameter(&"seed", randf_range(0.5, 99.0))
		mat.set_shader_parameter(&"is_puddle", 1.0 if is_puddle else 0.0)
		mat.set_shader_parameter(&"opacity", 0.94 if is_puddle else randf_range(0.76, 0.94))
		if is_puddle:
			# Charco de sangre que se extiende progresivamente bajo el cuerpo derribado/KO
			mat.set_shader_parameter(&"spread", 0.16)
			var tw: Tween = tree_root.create_tween()
			tw.tween_method(func(v: float) -> void:
				if is_instance_valid(decal) and mat != null:
					mat.set_shader_parameter(&"spread", v)
			, 0.16, 1.0, 3.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		else:
			mat.set_shader_parameter(&"spread", 1.0)


func _spawn_contact_impact_fx(
	world_pos: Vector3,
	part: CombatEnums.BodyPart,
	was_blocked: bool,
	hit_dir: Vector3 = Vector3.FORWARD,
	is_heavy: bool = false,
	is_ko: bool = false,
	victim_hp_ratio: float = 1.0
) -> void:
	var tree_root: Node = get_tree().current_scene
	if tree_root == null:
		return
	var pool: Array[CPUParticles3D] = _ensure_impact_fx_pool(tree_root)
	if pool.is_empty():
		return
	var pool_holder: Node = tree_root.get_node_or_null("PooledImpactFXRoot")
	var cursor: int = int(pool_holder.get_meta(&"fx_cursor", 0)) if pool_holder != null else 0
	var particles: CPUParticles3D = pool[cursor % pool.size()]
	if pool_holder != null:
		pool_holder.set_meta(&"fx_cursor", (cursor + 1) % pool.size())
	if not is_instance_valid(particles):
		return

	var meshes: Dictionary = _get_impact_fx_meshes()
	var spray_d: Vector3 = Vector3(hit_dir.x, 0.34, hit_dir.z).normalized() if hit_dir.length_squared() > 0.01 else Vector3(0.0, 0.38, 0.0)
	if was_blocked:
		particles.mesh = meshes.get(&"block", null) as QuadMesh
		particles.direction = Vector3(0.0, 0.35, 0.0)
		particles.spread = 115.0
		particles.initial_velocity_min = 1.4
		particles.initial_velocity_max = 3.2
		particles.scale_amount_min = 0.55
		particles.scale_amount_max = 1.05
	else:
		var severe_bleed: bool = is_heavy or is_ko or part == CombatEnums.BodyPart.HEAD or victim_hp_ratio < 0.65
		if is_ko or is_heavy:
			particles.mesh = meshes.get(&"blood_heavy", null) as QuadMesh
		elif part == CombatEnums.BodyPart.HEAD:
			particles.mesh = meshes.get(&"head", null) as QuadMesh
		else:
			particles.mesh = meshes.get(&"body", null) as QuadMesh
		particles.direction = spray_d
		particles.spread = 42.0 if severe_bleed else 68.0
		particles.initial_velocity_min = 2.6 if severe_bleed else 1.5
		particles.initial_velocity_max = 6.2 if (is_heavy or is_ko) else (4.6 if severe_bleed else 3.2)
		particles.scale_amount_min = 0.50 if severe_bleed else 0.35
		particles.scale_amount_max = 1.55 if (is_heavy or is_ko) else (1.18 if severe_bleed else 0.85)

		# Salpicar sangre en piso/escalones y paredes cercanas en golpes limpios a cabeza, pesados o rivales heridos
		if severe_bleed and owner_body != null and owner_body.get_world_3d() != null:
			spawn_blood_splatter_on_surface(tree_root, owner_body.get_world_3d(), world_pos, hit_dir, is_heavy or is_ko, false)

	particles.global_position = world_pos
	particles.restart()
	particles.emitting = true


func _trigger_hitstop(duration: float) -> void:
	if _is_counter_slowmo_active or _is_lucidity_slowmo_active or Engine.time_scale < 0.85:
		return
	Engine.time_scale = 0.22
	get_tree().create_timer(clampf(duration, 0.02, 0.075), true, false, true).timeout.connect(func() -> void:
		if not _is_counter_slowmo_active and not _is_lucidity_slowmo_active and is_equal_approx(Engine.time_scale, 0.22):
			Engine.time_scale = 1.0
	)


func _trigger_counter_slowmo(target_scale: float = 0.36, real_duration: float = 0.55) -> void:
	var clamped_dur: float = clampf(real_duration, 0.30, 1.0)
	var clamped_scale: float = clampf(target_scale, 0.22, 0.75)

	if _slowmo_tween != null and _slowmo_tween.is_valid():
		_slowmo_tween.kill()

	_is_counter_slowmo_active = true
	_is_lucidity_slowmo_active = false
	counter_slowmo_triggered.emit(clamped_dur)

	var enter_t: float = 0.055
	var hold_t: float = clamped_dur * 0.52
	var exit_t: float = maxf(0.12, clamped_dur - enter_t - hold_t)

	_slowmo_tween = create_tween()
	_slowmo_tween.set_ignore_time_scale(true)
	_slowmo_tween.tween_method(_set_engine_time_scale, Engine.time_scale, clamped_scale, enter_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_slowmo_tween.tween_interval(hold_t)
	_slowmo_tween.tween_method(_set_engine_time_scale, clamped_scale, 1.0, exit_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_slowmo_tween.tween_callback(func() -> void:
		Engine.time_scale = 1.0
		_is_counter_slowmo_active = false
	)


## Momento de Lucidez por adrenalina: cuando el jugador está muy herido/desequilibrado y consigue un esquive limpio,
## despeja la visión/cámara en cámara lenta (~1.38s reales) para leer la pelea y potencia con rapidez explosiva su siguiente ataque.
func get_lucidity_focus_weight() -> float:
	if _lucidity_focus_timer <= 0.0 or _lucidity_focus_duration <= 0.01:
		return 0.0
	var elapsed: float = _lucidity_focus_duration - _lucidity_focus_timer
	var fade_in: float = clampf(elapsed / 0.14, 0.0, 1.0)
	var fade_out: float = clampf(_lucidity_focus_timer / 0.65, 0.0, 1.0)
	return minf(fade_in, fade_out)


func has_inspired_strike_ready() -> bool:
	return _inspired_strike_timer > 0.0


func get_inspiration_visual_weight() -> float:
	var focus_w: float = get_lucidity_focus_weight()
	var strike_w: float = 0.0
	if _inspired_strike_timer > 0.0:
		strike_w = clampf(_inspired_strike_timer / 0.55, 0.0, 1.0) * 0.62
	return clampf(maxf(focus_w, strike_w), 0.0, 1.0)


func trigger_practice_inspiration() -> void:
	if not is_alive():
		return
	_lucidity_cooldown_timer = 1.5
	_lucidity_focus_duration = 2.60
	_lucidity_focus_timer = _lucidity_focus_duration
	_inspired_strike_timer = 3.60
	_set_structure(current_structure + max_structure * 0.34)
	restore_stamina(30.0)
	_trigger_lucidity_slowmo(0.34, 1.45)
	lucidity_focus_triggered.emit(1.45, 3.60)
	camera_impact_impulse.emit(0.14)


func _try_trigger_critical_lucidity(had_threat: bool) -> bool:
	if target_group != &"enemies" or not is_alive():
		return false
	if _lucidity_cooldown_timer > 0.0:
		return false
	var hp_r: float = current_hp / maxf(1.0, max_hp)
	var wound_f: float = get_wound_difficulty_factor()
	var low_bal: bool = current_structure <= max_structure * 0.38 or _is_critical_recovery_dodge
	var is_wounded_crit: bool = (hp_r <= 0.54 or wound_f >= 0.32)
	if not is_wounded_crit and not (hp_r <= 0.68 and low_bal):
		return false
	if not had_threat and not low_bal:
		return false

	_lucidity_cooldown_timer = 7.5
	_lucidity_focus_duration = 2.30
	_lucidity_focus_timer = _lucidity_focus_duration
	_inspired_strike_timer = 3.25

	# Recuperación real de equilibrio y segundo aliento
	_set_structure(current_structure + max_structure * 0.34)
	restore_stamina(24.0)
	_trigger_lucidity_slowmo(0.32, 1.38)
	lucidity_focus_triggered.emit(1.38, 3.25)
	camera_impact_impulse.emit(0.14)
	return true


func _trigger_lucidity_slowmo(target_scale: float = 0.32, real_duration: float = 1.38) -> void:
	var clamped_dur: float = clampf(real_duration, 0.85, 1.80)
	var clamped_scale: float = clampf(target_scale, 0.24, 0.60)
	if _slowmo_tween != null and _slowmo_tween.is_valid():
		_slowmo_tween.kill()

	_is_counter_slowmo_active = true
	_is_lucidity_slowmo_active = true
	var enter_t: float = 0.09
	var hold_t: float = clamped_dur * 0.62
	var exit_t: float = maxf(0.28, clamped_dur - enter_t - hold_t)

	_slowmo_tween = create_tween()
	_slowmo_tween.set_ignore_time_scale(true)
	_slowmo_tween.tween_method(_set_engine_time_scale, Engine.time_scale, clamped_scale, enter_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_slowmo_tween.tween_interval(hold_t)
	_slowmo_tween.tween_method(_set_engine_time_scale, clamped_scale, 1.0, exit_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_slowmo_tween.tween_callback(func() -> void:
		Engine.time_scale = 1.0
		_is_counter_slowmo_active = false
		_is_lucidity_slowmo_active = false
	)


func _release_lucidity_slowmo_early(exit_duration: float = 0.18) -> void:
	if not _is_lucidity_slowmo_active:
		return
	if _slowmo_tween != null and _slowmo_tween.is_valid():
		_slowmo_tween.kill()
	_slowmo_tween = create_tween()
	_slowmo_tween.set_ignore_time_scale(true)
	_slowmo_tween.tween_method(_set_engine_time_scale, Engine.time_scale, 1.0, clampf(exit_duration, 0.10, 0.30)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_slowmo_tween.tween_callback(func() -> void:
		Engine.time_scale = 1.0
		_is_counter_slowmo_active = false
		_is_lucidity_slowmo_active = false
	)


func _set_engine_time_scale(value: float) -> void:
	Engine.time_scale = clampf(value, 0.15, 1.0)


func _perform_magnetic_lunge(target: Node3D, desired_distance: float, duration: float, reach_mult: float = 1.0) -> void:
	if owner_body == null or target == null or not is_instance_valid(target):
		return
	var offset: Vector3 = target.global_position - owner_body.global_position
	offset.y = 0.0
	var current_dist: float = offset.length()
	if current_dist < 0.01 or current_dist > 6.2:
		return

	# Distancia física mínima garantizada (> 2 radios de cápsula = 0.76m) para jamás atravesar al rival ni al golpear por abajo
	var target_c: CombatComponent = _get_combat_component(target)
	var target_is_kd: bool = target_c != null and target_c.current_state == CombatEnums.CombatState.KNOCKED_DOWN
	var target_is_stunned: bool = target_c != null and target_c.current_state in [
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.WALL_SLAMMED,
	]
	var min_safe: float = 0.90 if target_is_kd else (0.80 if target_is_stunned else 0.84)
	var safe_dist: float = maxf(desired_distance, min_safe)
	var dir: Vector3 = offset / current_dist
	var dest: Vector3 = owner_body.global_position

	if current_dist < safe_dist - 0.08 and not target_is_stunned:
		# Si ya está pegado de más al rival: micro-reacomodo suave hacia atrás a la distancia realista de golpeo
		var back_step: float = minf(safe_dist - current_dist, 0.24)
		dest = owner_body.global_position - dir * back_step
	elif current_dist > safe_dist:
		var leg_lunge_scale: float = lerpf(0.68, 1.0, clampf(get_body_part_ratio(CombatEnums.BodyPart.LEGS) / 0.75, 0.0, 1.0))
		var stam_lunge_scale: float = lerpf(1.0, 0.62, get_stamina_fatigue_factor())
		var stun_reach_bonus: float = 1.22 if target_is_stunned else 1.0
		var eff_mult: float = clampf(reach_mult, 0.45, 1.45) * stun_reach_bonus
		var raw_step: float = minf(current_dist - safe_dist, magnetic_lunge_speed * stam_lunge_scale * eff_mult * maxf(0.14, duration))
		var move_dist: float = minf(raw_step, max_lunge_step * eff_mult * leg_lunge_scale * stam_lunge_scale)
		if move_dist < 0.04:
			return
		dest = owner_body.global_position + dir * move_dist
	else:
		return

	# Garantizar separación mínima (>= 0.80m frente al objetivo aturdido, >= 0.88m con terceros) sin traspasar cuerpos
	var tree: SceneTree = get_tree()
	if tree != null:
		for grp: StringName in [&"enemies", &"player"]:
			for node: Node in tree.get_nodes_in_group(grp):
				if node == owner_body or not (node is Node3D):
					continue
				var other_c: CombatComponent = _get_combat_component(node as Node3D)
				if other_c != null and not other_c.is_alive():
					continue
				var other_pos: Vector3 = (node as Node3D).global_position
				if absf(other_pos.y - owner_body.global_position.y) > 1.35:
					continue
				var sep: Vector3 = dest - other_pos
				sep.y = 0.0
				var sep_len: float = sep.length()
				var is_same_team_ally: bool = not node.is_in_group(target_group)
				var min_keep: float = 1.28 if is_same_team_ally else (0.90 if (other_c != null and other_c.current_state == CombatEnums.CombatState.KNOCKED_DOWN) else (0.80 if (node == target and target_is_stunned) else 0.86))
				if sep_len < min_keep:
					var push_dir: Vector3 = (sep / sep_len) if sep_len > 0.001 else -dir
					dest = Vector3(other_pos.x + push_dir.x * min_keep, owner_body.global_position.y, other_pos.z + push_dir.z * min_keep)

	var step_vec: Vector3 = dest - owner_body.global_position
	step_vec.y = 0.0
	if step_vec.length() < 0.03:
		return
	var step_dir: Vector3 = step_vec.normalized()

	# Verificar con raycast contra paredes/puertas (`env_wall`, capa 1) que no atravesamos arquitectura
	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var ray_from: Vector3 = owner_body.global_position + Vector3(0.0, 0.9, 0.0)
	var ray_to: Vector3 = dest + Vector3(0.0, 0.9, 0.0)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
	query.exclude = [owner_body.get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"] as Vector3
		dest = Vector3(hit_pos.x, owner_body.global_position.y, hit_pos.z) - step_dir * 0.45

	if _magnet_tween != null and _magnet_tween.is_valid():
		_magnet_tween.kill()
	# Impulso físico real (velocidad XZ) en lugar de teletransportar global_position:
	# así la gravedad y floor_snap mantienen los pies pegados a las escaleras al atacar bajando o subiendo.
	var step_dist_real: float = Vector2(dest.x - owner_body.global_position.x, dest.z - owner_body.global_position.z).length()
	if step_dist_real < 0.03:
		return
	var lunge_time: float = maxf(0.15, duration * 1.2)
	_lunge_velocity = step_dir * clampf(step_dist_real / lunge_time, 1.0, 5.6)
	_lunge_timer = lunge_time
	_lunge_total = lunge_time
	_lunge_target = target
	_lunge_stop_dist = safe_dist


## Paso atlético físico frontal al lanzar golpes sin objetivo fijado (100% pegado al suelo/escaleras vía move_and_slide).
func _perform_free_strike_step(step_dir_world: Vector3, step_dist: float, duration: float) -> void:
	if owner_body == null or step_dist < 0.04:
		return
	var dir: Vector3 = Vector3(step_dir_world.x, 0.0, step_dir_world.z)
	if dir.length_squared() < 0.001:
		return
	dir = dir.normalized()
	var leg_scale: float = lerpf(0.68, 1.0, clampf(get_body_part_ratio(CombatEnums.BodyPart.LEGS) / 0.75, 0.0, 1.0))
	var stam_scale: float = lerpf(1.0, 0.62, get_stamina_fatigue_factor())
	var dist: float = step_dist * leg_scale * stam_scale
	var dest: Vector3 = owner_body.global_position + dir * dist

	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var ray_from: Vector3 = owner_body.global_position + Vector3(0.0, 0.9, 0.0)
	var ray_to: Vector3 = dest + Vector3(0.0, 0.9, 0.0)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to, 1)
	query.exclude = [owner_body.get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"] as Vector3
		dest = Vector3(hit_pos.x, owner_body.global_position.y, hit_pos.z) - dir * 0.45
	var real_dist: float = Vector2(dest.x - owner_body.global_position.x, dest.z - owner_body.global_position.z).length()
	if real_dist < 0.04:
		return
	if _magnet_tween != null and _magnet_tween.is_valid():
		_magnet_tween.kill()
	var lunge_time: float = maxf(0.15, duration * 1.2)
	_lunge_velocity = dir * clampf(real_dist / lunge_time, 0.8, 4.2)
	_lunge_timer = lunge_time
	_lunge_total = lunge_time
	_lunge_target = null
	_lunge_stop_dist = 0.0


func is_slip_approaching() -> bool:
	return _slip_approach_active


func get_slip_approach_target() -> Node3D:
	return _slip_approach_target


func _begin_slip_approach(target: Node3D, is_heavy: bool, aimed_height: int, input_dir: Vector3) -> void:
	_slip_approach_active = true
	_slip_approach_target = target
	_slip_approach_is_heavy = is_heavy
	_slip_approach_aimed_height = aimed_height
	_slip_approach_input_dir = input_dir
	_slip_approach_timer = 0.95
	_slip_approach_phase = 0.0
	_slip_approach_side_sign = -_slip_approach_side_sign
	_slip_approach_whoosh_half = -1
	_set_slip_approach_anim(true, 0.0)


func cancel_slip_approach() -> void:
	if not _slip_approach_active:
		return
	_slip_approach_active = false
	_slip_approach_target = null
	_slip_approach_timer = 0.0
	_set_slip_approach_anim(false, 0.0)


func _set_slip_approach_anim(active: bool, slip_wave: float) -> void:
	if visual_root == null:
		return
	var anim: ProceduralStickmanAnimator = visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator
	if anim != null:
		anim.set_slip_approach_state(active, slip_wave)


func _process_slip_approach(delta: float) -> void:
	if not _slip_approach_active or owner_body == null:
		cancel_slip_approach()
		return
	if not is_alive() or not can_move() or _slip_approach_target == null or not is_instance_valid(_slip_approach_target):
		cancel_slip_approach()
		return
	var target_c: CombatComponent = _get_combat_component(_slip_approach_target)
	if target_c != null and not target_c.is_alive():
		cancel_slip_approach()
		return

	_slip_approach_timer -= delta
	var to_t: Vector3 = _slip_approach_target.global_position - owner_body.global_position
	var dy_t: float = absf(to_t.y)
	to_t.y = 0.0
	var dist_t: float = to_t.length()
	if _slip_approach_timer <= 0.0 or dist_t > 6.2 or dy_t > 2.6:
		cancel_slip_approach()
		return

	var is_wep: bool = current_moveset != null and current_moveset.is_weapon_moveset
	var strike_arrival_dist: float = 1.98 if is_wep else 1.72
	if dist_t <= strike_arrival_dist:
		var fin_target: Node3D = _slip_approach_target
		var fin_heavy: bool = _slip_approach_is_heavy
		var fin_h: int = _slip_approach_aimed_height
		var fin_dir: Vector3 = to_t.normalized() if dist_t > 0.01 else _slip_approach_input_dir
		cancel_slip_approach()
		if fin_heavy:
			request_heavy_attack(fin_dir, fin_h, fin_target)
		else:
			request_light_attack(fin_dir, fin_h, fin_target)
		return

	var dir_t: Vector3 = to_t / maxf(0.001, dist_t)
	var right_t: Vector3 = Vector3(-dir_t.z, 0.0, dir_t.x)

	# Verificar si una pared sólida corta el paso directo al rival
	var world_sa: World3D = owner_body.get_world_3d()
	if world_sa != null and world_sa.direct_space_state != null:
		var q_sa: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			owner_body.global_position + Vector3(0.0, 1.05, 0.0),
			owner_body.global_position + Vector3(0.0, 1.05, 0.0) + dir_t * minf(0.95, dist_t),
			1
		)
		q_sa.exclude = [owner_body.get_rid()]
		if not world_sa.direct_space_state.intersect_ray(q_sa).is_empty():
			cancel_slip_approach()
			return

	# Ritmo orgánico de slips izquierda <-> derecha mientras acorta distancia a velocidad humana realista (sin teletransporte)
	_slip_approach_phase += delta * 11.2
	var slip_wave: float = sin(_slip_approach_phase) * _slip_approach_side_sign
	var half_idx: int = int(floor(_slip_approach_phase / PI))
	if half_idx != _slip_approach_whoosh_half:
		_slip_approach_whoosh_half = half_idx
		SoundManager.play_sfx_3d(&"whoosh_light", owner_body.global_position + Vector3(0.0, 1.42, 0.0), -8.5, randf_range(0.92, 1.12), 140)

	var leg_m: float = get_leg_speed_multiplier()
	var stam_m: float = get_stamina_move_multiplier()
	var close_speed: float = clampf(4.95 * leg_m * stam_m, 2.8, 5.25)
	var weave_vel: Vector3 = dir_t * close_speed + right_t * (slip_wave * 0.92)
	owner_body.velocity.x = move_toward(owner_body.velocity.x, weave_vel.x, 22.0 * delta)
	owner_body.velocity.z = move_toward(owner_body.velocity.z, weave_vel.z, 22.0 * delta)
	_set_slip_approach_anim(true, slip_wave)


func has_active_lunge() -> bool:
	return _lunge_timer > 0.0


func has_active_knockback_or_rebound() -> bool:
	return _knockback_velocity.length_squared() > 0.04 or _wall_rebound_velocity.length_squared() > 0.04


func _apply_wall_slam_bonus(
	hp_bonus: float,
	structure_bonus: float,
	hard_slam: bool = true,
	wall_normal: Vector3 = Vector3.ZERO,
	hit_pos: Vector3 = Vector3.ZERO,
	impact_speed: float = 3.2,
	impact_dir: Vector3 = Vector3.ZERO
) -> void:
	if not is_alive():
		return
	var time_down: float = _state_timer
	_cancel_active_attack()
	_lunge_timer = 0.0
	_lunge_velocity = Vector3.ZERO
	_set_hp(current_hp - hp_bonus)
	_set_structure(current_structure - structure_bonus)
	_knockback_velocity = Vector3.ZERO

	# Rebote físico real desde la pared hacia afuera (tanto para jugador como para NPCs)
	var flat_n: Vector3 = Vector3(wall_normal.x, 0.0, wall_normal.z)
	if flat_n.length_squared() < 0.01:
		flat_n = Vector3(-impact_dir.x, 0.0, -impact_dir.z)
	flat_n = flat_n.normalized() if flat_n.length_squared() > 0.01 else _get_forward_dir()
	var bounce_dir: Vector3 = flat_n
	var flat_in: Vector3 = Vector3(impact_dir.x, 0.0, impact_dir.z)
	if flat_in.length_squared() > 0.01:
		var refl: Vector3 = flat_in.normalized().bounce(flat_n)
		refl.y = 0.0
		if refl.length_squared() > 0.01:
			bounce_dir = flat_n.lerp(refl.normalized(), 0.30).normalized()
	var bounce_spd: float = clampf(impact_speed * 0.58, 2.35, 4.45)
	_wall_rebound_velocity = bounce_dir * bounce_spd

	# Feedback sonoro, visual y de cámara del impacto + rebote contra la pared
	var fx_pos: Vector3 = hit_pos if hit_pos.length_squared() > 0.01 else (owner_body.global_position + Vector3(0.0, 1.15, 0.0) if owner_body != null else Vector3.ZERO)
	SoundManager.play_sfx_3d(&"wall_slam", fx_pos, 1.8 if hard_slam else -1.5, randf_range(0.86, 1.04), 90)
	SoundManager.play_sfx_3d(&"exert_heavy" if hard_slam else &"exert_light", fx_pos + Vector3(0.0, 0.35, 0.0), 0.0, randf_range(0.88, 1.08), 160)
	if owner_body != null and current_hp < max_hp * 0.65:
		var tree_b: SceneTree = get_tree()
		if tree_b != null and tree_b.current_scene != null and owner_body.get_world_3d() != null:
			spawn_blood_splatter_on_surface(tree_b.current_scene, owner_body.get_world_3d(), fx_pos, -flat_n, false, true, randf_range(0.28, 0.46))
	if dodge_component != null:
		dodge_component.show_counter_feedback_failure("¡CONTRA LA PARED!" if hard_slam else "¡REBOTE PARED!")

	camera_impact_impulse.emit(0.56 if hard_slam else 0.30)
	if current_hp <= 0.0:
		_handle_death()
		return
	# Un rival que choca con la pared mientras cae termina de caer: cualquier otro estado lo levantaba en el aire
	if target_group == &"player" and current_state == CombatEnums.CombatState.KNOCKED_DOWN:
		_state_timer = time_down
		return
	if current_structure <= 0.0:
		_set_state(CombatEnums.CombatState.STRUCTURE_BROKEN)
		_state_timer = structure_broken_duration
		structure_broken.emit(owner_body)
	else:
		# Micro-stun limpio tras el rebote contra la pared (simétrico para jugador y NPCs)
		var micro_stun: float = clampf(0.68 if hard_slam else 0.46, 0.38, wall_slam_stun_duration)
		_set_state(CombatEnums.CombatState.WALL_SLAMMED)
		_stun_total_duration = micro_stun
		_state_timer = micro_stun


func _cancel_active_attack() -> void:
	active_attack = null
	_state_timer = 0.0
	attack_phase_changed.emit(null, CombatEnums.CombatState.IDLE, 0.0)
	if _magnet_tween != null and _magnet_tween.is_valid():
		_magnet_tween.kill()


## Aplica daño de caída porcentual a la vida máxima según la altura superada tras `safe_height`:
## - `<= safe_height` (3.2m): 0% daño.
## - `safe_height .. lethal_height` (3.2m .. 11.5m): escala progresivamente de 6% a 100% de `max_hp`,
##   con daño localizado a piernas (`LEGS`), pérdida de estructura, sacudida de cámara y derribo en caídas fuertes.
func apply_fall_damage(
	fall_height: float,
	safe_height: float = 3.2,
	lethal_height: float = 11.5,
	impact_speed: float = 8.0
) -> Dictionary:
	if not is_alive() or _practice_revive_invuln_timer > 0.0:
		return {"damaged": false, "hp_loss": 0.0, "hp_pct": 0.0}
	if fall_height <= safe_height:
		return {"damaged": false, "hp_loss": 0.0, "hp_pct": 0.0}

	var span: float = maxf(0.5, lethal_height - safe_height)
	var ratio: float = clampf((fall_height - safe_height) / span, 0.0, 1.0)
	var hp_pct: float = clampf(lerpf(0.06, 1.0, pow(ratio, 1.25)), 0.06, 1.0)
	var hp_loss: float = max_hp * hp_pct
	var struct_loss: float = max_structure * clampf(hp_pct * 0.75, 0.08, 0.85)
	var impact_pos: Vector3 = owner_body.global_position if owner_body != null else Vector3.ZERO

	_damage_body_part(CombatEnums.BodyPart.LEGS, clampf(hp_pct * 85.0, 8.0, 82.0), impact_pos)
	if hp_pct >= 0.40:
		_damage_body_part(CombatEnums.BodyPart.BACK, clampf((hp_pct - 0.35) * 48.0, 0.0, 32.0), impact_pos + Vector3(0.0, 0.9, 0.0))

	_set_hp(current_hp - hp_loss)
	_set_structure(current_structure - struct_loss)
	camera_impact_impulse.emit(clampf(0.24 + hp_pct * 0.72, 0.24, 0.96))

	var is_heavy_fall: bool = hp_pct >= 0.38 or impact_speed >= 11.5
	SoundManager.play_sfx_3d(&"body_fall_wet" if is_heavy_fall else &"parkour_land_dry", impact_pos, clampf(hp_pct * 4.0 - 1.5, -2.0, 3.0), lerpf(0.96, 0.78, ratio), 70)
	if current_hp <= 0.0:
		SoundManager.play_sfx_3d(&"wall_slam", impact_pos, 0.5, 0.86, 80)
		SoundManager.play_sfx_3d(&"pain_ko", impact_pos + Vector3(0.0, 1.2, 0.0), 0.0, 1.0, 120)
		_handle_death()
		return {"damaged": true, "hp_loss": hp_loss, "hp_pct": hp_pct, "lethal": true}

	if is_heavy_fall:
		SoundManager.play_sfx_3d(&"pain_heavy", impact_pos + Vector3(0.0, 1.2, 0.0), -1.0, 1.0, 140)
		if current_state not in [CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.TAKEDOWN_VICTIM]:
			_cancel_active_attack()
			_set_state(CombatEnums.CombatState.KNOCKED_DOWN)
			_knockdown_total_duration = clampf(lerpf(1.35, 2.05, ratio), 1.35, 2.15)
			_state_timer = _knockdown_total_duration
			if dodge_component != null:
				dodge_component.show_counter_feedback_failure("¡CAÍDA DURA! -%d%%" % int(round(hp_pct * 100.0)))
	else:
		SoundManager.play_sfx_3d(&"pain_light", impact_pos + Vector3(0.0, 1.3, 0.0), -2.5, 1.0, 140)
		if hp_pct >= 0.15:
			leg_stumble_triggered.emit(clampf(0.45 + hp_pct, 0.45, 0.95))
			if dodge_component != null:
				dodge_component.show_counter_feedback_failure("CAÍDA -%d%%" % int(round(hp_pct * 100.0)))

	return {"damaged": true, "hp_loss": hp_loss, "hp_pct": hp_pct, "lethal": false}


func _handle_death() -> void:
	cancel_slip_approach()
	_cancel_active_attack()
	_knockback_velocity = Vector3.ZERO
	_wall_rebound_velocity = Vector3.ZERO
	if auto_revive_in_practice:
		revive_in_place(1.8)
		practice_revive_requested.emit(owner_body)
		return
	_set_state(CombatEnums.CombatState.DEAD)
	died.emit(owner_body)


## Revive inmediatamente al personaje en Modo Práctica al 100% sin reiniciar la escena ni perder construcciones.
func revive_in_place(invuln_duration: float = 1.8) -> void:
	cancel_slip_approach()
	_cancel_active_attack()
	_knockback_velocity = Vector3.ZERO
	_wall_rebound_velocity = Vector3.ZERO
	_state_timer = 0.0
	_stun_total_duration = 0.3
	_is_exhausted_state = false
	_pain_flank_bias = 0.0
	_leg_instability_accum = 0.0
	_practice_revive_invuln_timer = maxf(0.4, invuln_duration)

	var old_state: CombatEnums.CombatState = current_state
	current_state = CombatEnums.CombatState.IDLE
	if old_state != CombatEnums.CombatState.IDLE:
		state_changed.emit(old_state, CombatEnums.CombatState.IDLE)

	for part: CombatEnums.BodyPart in [
		CombatEnums.BodyPart.HEAD,
		CombatEnums.BodyPart.TORSO,
		CombatEnums.BodyPart.BACK,
		CombatEnums.BodyPart.LEFT_ARM,
		CombatEnums.BodyPart.RIGHT_ARM,
		CombatEnums.BodyPart.LEGS,
	]:
		body_integrity[part] = 100.0
		body_pain[part] = 0.0
		body_part_damaged.emit(part, 100.0, 100.0, owner_body.global_position if owner_body != null else Vector3.ZERO)
		pain_state_changed.emit(part, 0.0, CombatEnums.PainCategory.NONE, 0.0)

	_set_hp(max_hp)
	_set_stamina(max_stamina)
	_set_structure(max_structure)
	_refresh_damage_status()


func _set_state(new_state: CombatEnums.CombatState) -> void:
	if current_state == new_state:
		return
	# Un luchador muerto jamás puede revertir a IDLE / GUARDING / STUNNED por timers o callbacks asíncronos
	if current_state == CombatEnums.CombatState.DEAD:
		return
	var old_state: CombatEnums.CombatState = current_state
	current_state = new_state
	state_changed.emit(old_state, new_state)
	_refresh_damage_status()


## Segundos que faltan para que salga el golpe en curso; -1 si no está armando ninguno.
func get_startup_remaining() -> float:
	return _state_timer if current_state == CombatEnums.CombatState.STARTUP else -1.0


## Sube vida y equilibrio hasta como mínimo estas proporciones (0-1), sin tocar lesiones ni estado.
func raise_vitals(hp_ratio: float, structure_ratio: float) -> void:
	if not is_alive():
		return
	_set_hp(maxf(current_hp, max_hp * hp_ratio))
	_set_structure(maxf(current_structure, max_structure * structure_ratio))


## Baja las barras hasta como mucho estas proporciones (0-1). Para escenas guiadas; nunca cura ni mata.
func cap_vitals(hp_ratio: float, stamina_ratio: float, structure_ratio: float) -> void:
	if not is_alive():
		return
	_set_hp(minf(current_hp, maxf(1.0, max_hp * hp_ratio)))
	_set_stamina(minf(current_stamina, max_stamina * stamina_ratio))
	_set_structure(minf(current_structure, maxf(1.0, max_structure * structure_ratio)))


func _set_hp(value: float) -> void:
	current_hp = clampf(value, 0.0, max_hp)
	hp_changed.emit(current_hp, max_hp)
	_refresh_damage_status()


func _set_stamina(value: float) -> void:
	current_stamina = clampf(value, 0.0, max_stamina)
	stamina_changed.emit(current_stamina, max_stamina)


func _set_structure(value: float) -> void:
	current_structure = clampf(value, 0.0, max_structure)
	structure_changed.emit(current_structure, max_structure)


func _refresh_damage_status() -> void:
	var new_status: CombatEnums.DamageStatus = get_damage_status()
	if new_status != _last_damage_status:
		_last_damage_status = new_status
		damage_status_changed.emit(new_status)


func _face_target_instantly(target: Node3D) -> void:
	if visual_root == null or target == null:
		return
	var to_t: Vector3 = target.global_position - visual_root.global_position
	to_t.y = 0.0
	if to_t.length_squared() > 0.001:
		_face_direction_smoothly(to_t.normalized(), 0.075)


## Giro ultrarrápido suavizado por arco más corto (elimina saltos robóticos de 1 frame al cambiar de objetivo en combos).
func _face_direction_smoothly(world_flat_dir: Vector3, duration: float = 0.075) -> void:
	if visual_root == null or world_flat_dir.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(-world_flat_dir.x, -world_flat_dir.z)
	var start_yaw: float = visual_root.rotation.y
	var diff: float = angle_difference(start_yaw, target_yaw)
	if absf(diff) < 0.02:
		visual_root.rotation.y = target_yaw
		return
	if _face_tween != null and _face_tween.is_valid():
		_face_tween.kill()
	duration = maxf(duration, minf(absf(diff) / 14.0, 0.14)) # Un giro amplio necesita más tiempo que un ajuste
	_face_tween = create_tween()
	var end_yaw: float = start_yaw + diff
	_face_tween.tween_property(visual_root, "rotation:y", end_yaw, clampf(duration, 0.04, 0.14)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _get_hitbox_origin(socket_name: StringName) -> Vector3:
	if owner_body != null and owner_body.has_method(&"get_socket_global_position"):
		var pos_var: Variant = owner_body.call(&"get_socket_global_position", socket_name)
		if pos_var is Vector3:
			return pos_var as Vector3
	return owner_body.global_position + Vector3(0.0, 1.05, 0.0)


func _get_forward_dir() -> Vector3:
	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var fwd: Vector3 = -ref_basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD


## Verifica físicamente que NO haya pared, puerta cerrada ni cambio de piso bloqueando el golpe entre atacante y víctima.
func has_clear_strike_path(victim: Node3D) -> bool:
	if owner_body == null or victim == null or not is_instance_valid(victim):
		return false
	if absf(victim.global_position.y - owner_body.global_position.y) > 1.45:
		return false
	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var exclude_rids: Array[RID] = [owner_body.get_rid()]
	if victim is CollisionObject3D:
		exclude_rids.append((victim as CollisionObject3D).get_rid())
	for h: float in [1.15, 1.45]:
		var from_p: Vector3 = owner_body.global_position + Vector3(0.0, h, 0.0)
		var to_p: Vector3 = victim.global_position + Vector3(0.0, h, 0.0)
		if from_p.distance_squared_to(to_p) < 0.002:
			return true
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
		q.exclude = exclude_rids
		if space.intersect_ray(q).is_empty():
			return true
	return false


func _get_combat_component(node: Node) -> CombatComponent:
	if node == null:
		return null
	var direct: Node = node.get_node_or_null("Components/CombatComponent")
	if direct is CombatComponent:
		return direct as CombatComponent
	return null


func _is_node_boss(node: Node) -> bool:
	return node != null and is_instance_valid(node) and node is EnemyAIController and (node as EnemyAIController).is_boss


func _is_low_balance_boss(node: Node) -> bool:
	if not _is_node_boss(node):
		return false
	return (node as EnemyAIController).is_boss_low_balance()


func _is_healthy_boss(node: Node) -> bool:
	if not _is_node_boss(node):
		return false
	return not (node as EnemyAIController).is_boss_low_balance()


func _is_healthy_boss_attack(attacker: Node3D, attack_data: AttackData) -> bool:
	if attack_data != null and bool(attack_data.get_meta(&"boss_healthy_unblockable", false)):
		return true
	if attack_data != null and bool(attack_data.get_meta(&"boss_soft_low_balance_attack", false)):
		return false
	return _is_healthy_boss(attacker)


func _is_soft_boss_attack(attacker: Node3D, attack_data: AttackData) -> bool:
	if attack_data != null and bool(attack_data.get_meta(&"boss_soft_low_balance_attack", false)):
		return true
	return _is_low_balance_boss(attacker)


func _get_dodge_component(node: Node) -> AdaptiveDodgeComponent:
	if node == null:
		return null
	var direct: Node = node.get_node_or_null("Components/AdaptiveDodgeComponent")
	if direct is AdaptiveDodgeComponent:
		return direct as AdaptiveDodgeComponent
	return null


func _on_dodge_started(maneuver: CombatEnums.DodgeManeuver, is_perfect: bool, _attacker: Node3D) -> void:
	_recent_evade_maneuver = maneuver
	_recent_evade_timer = maxf(_recent_evade_timer, 0.85)
	_set_state(CombatEnums.CombatState.DODGING)
	if is_perfect or _is_critical_recovery_dodge:
		_try_trigger_critical_lucidity(true)


func _on_dodge_finished(maneuver: CombatEnums.DodgeManeuver) -> void:
	_is_critical_recovery_dodge = false
	_recent_evade_maneuver = maneuver
	_recent_evade_timer = 0.95
	if current_state == CombatEnums.CombatState.DODGING:
		_set_state(CombatEnums.CombatState.IDLE)


func _on_planted_evade_reward(maneuver: CombatEnums.DodgeManeuver, _attacker: Node3D) -> void:
	_recent_evade_maneuver = maneuver
	_recent_evade_timer = 1.15
	# Si el jugador está muy herido o recuperándose de desequilibrio, dispara el Momento de Lucidez (cámara lenta + ataque inspirado rápido)
	var triggered_lucidity: bool = _try_trigger_critical_lucidity(true)
	if triggered_lucidity:
		_is_critical_recovery_dodge = false
		return
	# Recompensa estándar por esquive limpio
	if _is_critical_recovery_dodge:
		_is_critical_recovery_dodge = false
		restore_stamina(22.0)
		_set_structure(current_structure + max_structure * 0.30)
		if target_group == &"enemies":
			_trigger_counter_slowmo(0.46, 0.30)
		camera_impact_impulse.emit(0.26)
	else:
		restore_stamina(16.0)
		_set_structure(current_structure + max_structure * 0.18)


func _on_weapon_equipped(_weapon_name: String, moveset: MovesetResource, _durability: int) -> void:
	if moveset != null:
		current_moveset = moveset
		_combo_step_light = 0
		_combo_step_heavy = 0
		moveset_changed.emit(current_moveset)


func _on_weapon_broken(_weapon_name: String) -> void:
	current_moveset = base_moveset
	_combo_step_light = 0
	_combo_step_heavy = 0
	moveset_changed.emit(current_moveset)


func _on_vault_started(_obstacle: Node) -> void:
	_cancel_active_attack()
	_set_state(CombatEnums.CombatState.VAULTING)


func _on_vault_finished(_obstacle: Node) -> void:
	_recent_evade_timer = 1.05
	_recent_vault_timer = 1.15
	if current_state == CombatEnums.CombatState.VAULTING:
		_set_state(CombatEnums.CombatState.IDLE)
