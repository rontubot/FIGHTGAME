class_name FighterBase
extends CharacterBody3D
## Clase base modular para todo luchador 3D (Protagonista y Enemigos).
## Conecta los 3 componentes de combate y expone los sockets 3D (`Marker3D`),
## `ProceduralStickmanAnimator` (Greybox articulado), `AnimationTree` y `PhysicalBoneSimulator3D`.

@export var stats: CharacterStatsResource = null
@export var actor_group: StringName = &"enemies"
@export var opponent_group: StringName = &"player"

@export_group("3D Art Integration Paths (Optional in Greybox)")
@export var animation_tree_path: NodePath
@export var physical_bone_simulator_path: NodePath

@export_group("Fall Damage")
@export var fall_damage_safe_height: float = 3.2
@export var fall_damage_lethal_height: float = 11.5

@onready var visual_root: Node3D = $VisualRoot
@onready var combat_component: CombatComponent = $Components/CombatComponent
@onready var dodge_component: AdaptiveDodgeComponent = $Components/AdaptiveDodgeComponent
@onready var env_component: EnvironmentInteractionComponent = $Components/EnvironmentInteractionComponent
@onready var threat_perception: ThreatPerceptionComponent = get_node_or_null("Components/ThreatPerceptionComponent") as ThreatPerceptionComponent
@onready var situational_detector: SituationalCombatDetector = get_node_or_null("Components/SituationalCombatDetector") as SituationalCombatDetector
@onready var floating_prompt: FloatingDefensePrompt3D = get_node_or_null("FloatingDefensePrompt3D") as FloatingDefensePrompt3D
@onready var status_card: FloatingFighterStatusCard3D = get_node_or_null("FloatingFighterStatusCard3D") as FloatingFighterStatusCard3D

var stickman_animator: ProceduralStickmanAnimator = null
var humanoid_driver: HumanoidSkeletonDriver = null
var animation_tree: AnimationTree = null
var physical_bone_simulator: Node = null
var is_stealthing: bool = false
var is_unaware_for_stealth: bool = false

var _sockets: Dictionary = {}
var _body_mesh: MeshInstance3D = null
var _weapon_visual: Node3D = null
var _base_tint: Color = Color(0.7, 0.7, 0.7, 1.0)
var _gravity: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
var _prev_visual_yaw: float = 0.0
var _voice_pitch_mult: float = 1.0
var voice: FighterVoice = null
var _winded_timer: float = 2.0
var _prev_planted_lean_mag: float = 0.0
var _was_on_floor_prev: bool = true
var _air_peak_fall_speed: float = 0.0
var _air_peak_y: float = 0.0
var _last_hit_world_dir: Vector3 = Vector3.ZERO
var _last_hit_impulse_strength: float = 1.0
var _last_hit_bone_suffix: String = "Spine2"
## Sensores ambientales GTA 6 / RAGE 9 (paredes cercanas, pendientes/escaleras, evasión de cuerpos y reflejo ante golpes)
## Locomoción con inercia: aceleración actual de las piernas y velocidad de giro del cuerpo.
const DRIVE_MAX_ACCEL: float = 11.5
const DRIVE_MAX_BRAKE: float = 13.0
const DRIVE_JERK: float = 170.0
const TURN_MAX_SPEED: float = 11.0
const TURN_MAX_ACCEL: float = 120.0
var _drive_accel: Vector3 = Vector3.ZERO
var _drive_frame: int = -10
var _turn_speed: float = 0.0
var _turn_frame: int = -10
var _body_bump_cooldown: float = 0.0

var _env_sense_accum: float = 0.0
var _env_wall_l: float = 0.0
var _env_wall_r: float = 0.0
var _env_wall_f: float = 0.0
var _env_wall_b: float = 0.0
var _env_crowd_side: float = 0.0
var _env_crowd_weight: float = 0.0
var _env_flinch_weight: float = 0.0
var _env_flinch_side: float = 0.0
var _env_floor_normal: Vector3 = Vector3.UP
## Sensor de apoyo manual fuera de combate contra paredes y objetos cercanos (1 mano más cercana o 2 manos de frente)
var _env_brace_sense_accum: float = 0.0
var _env_brace_pref_side: int = 0 # -1 izq, +1 der (histéresis para evitar parpadeo en esquinas)
var _env_brace_w_l: float = 0.0
var _env_brace_w_r: float = 0.0
var _env_brace_world_l: Vector3 = Vector3.ZERO
var _env_brace_world_r: Vector3 = Vector3.ZERO
var _env_brace_norm_l: Vector3 = Vector3.BACK
var _env_brace_norm_r: Vector3 = Vector3.BACK
var _env_brace_top_l: bool = false
var _env_brace_top_r: bool = false
var _env_brace_dir_local: Vector3 = Vector3.ZERO
var _foot_step_l_y: float = 0.0
var _foot_step_r_y: float = 0.0
var _on_stair_steps: bool = false
var _stair_step_sense_accum: float = 0.0
var _knockdown_cue_stage: int = 0
var _blood_drip_timer: float = 2.2

const STAIR_STEP_COLLISION_MASK: int = 129 # Capa 1 (suelo/rampas) | Capa 128 (escalones individuales reales)


func _ready() -> void:
	floor_max_angle = deg_to_rad(56.0)
	floor_snap_length = 0.56
	# Evitar que pisar props pequeños (botellas/vasos/tablas) o cuerpos dinámicos lance jamás al luchador al vacío
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	platform_floor_layers = 1
	collision_mask = collision_mask & (~8)
	if actor_group == &"player":
		# El jugador siempre colisiona con Layer 7 (bit 64: PlayerBlocker) para no entrar a pasillos oscuros ni salir del mapa
		collision_mask = collision_mask | 64
	else:
		# Los NPCs atraviesan libremente Layer 7 (bit 64) para salir de los pasillos oscuros de refuerzo
		collision_mask = collision_mask & (~64)
	add_to_group(actor_group)
	_cache_visual_nodes()
	_cache_sockets()
	_resolve_art_nodes()
	_initialize_components()


## El protagonista tiene su voz; los rivales se reparten dos, y los líderes usan siempre la del veterano.
func _setup_voice() -> void:
	var voice_cast: StringName = &"joven"
	if actor_group != &"player":
		var is_leader: bool = stats.archetype == CombatEnums.EnemyArchetype.HEAVY_LEADER
		voice_cast = &"veterano" if is_leader or get_instance_id() % 3 == 0 else &"duro"
	voice = FighterVoice.new()
	voice.name = "Voice"
	add_child(voice)
	voice.setup(voice_cast, _voice_pitch_mult)


## Toda la voz del personaje pasa por aquí: quejidos, esfuerzos y frases.
func speak(kind: StringName, volume_offset_db: float = 0.0) -> bool:
	if voice == null:
		return false
	if kind != &"pain_ko" and combat_component != null and not combat_component.is_alive():
		return false
	return voice.speak(kind, volume_offset_db)


## Rival agotado o malherido: se le oye recuperar el aire entre golpe y golpe.
func _update_winded_breath(delta: float) -> void:
	_winded_timer -= delta
	if _winded_timer > 0.0 or combat_component == null or not combat_component.is_alive():
		return
	_winded_timer = randf_range(2.4, 4.2)
	var hurt: float = 1.0 - combat_component.current_hp / maxf(1.0, combat_component.max_hp)
	if hurt > 0.45 or combat_component.get_stamina_fatigue_factor() > 0.45:
		speak(&"breath_rival", lerpf(-5.0, 0.0, clampf(hurt, 0.0, 1.0)))


func _is_alive_and_standing() -> bool:
	return combat_component != null and combat_component.is_alive() and combat_component.current_state != CombatEnums.CombatState.KNOCKED_DOWN


func _initialize_components() -> void:
	if stats == null:
		stats = CharacterStatsResource.new()

	_base_tint = stats.visual_tint
	if actor_group == &"player":
		_voice_pitch_mult = 1.0
	elif stats.archetype == CombatEnums.EnemyArchetype.RUSHER:
		_voice_pitch_mult = randf_range(1.03, 1.08)
	elif stats.archetype == CombatEnums.EnemyArchetype.HEAVY_LEADER:
		_voice_pitch_mult = randf_range(0.90, 0.94)
	else:
		_voice_pitch_mult = randf_range(0.95, 1.03)
	_setup_voice()
	if stickman_animator != null:
		var preset: CombatEnums.CharacterVisualPreset = CombatEnums.CharacterVisualPreset.NPC_BRAWLER
		if actor_group == &"player":
			preset = CombatEnums.CharacterVisualPreset.PROTAGONIST
		elif stats.archetype == CombatEnums.EnemyArchetype.RUSHER:
			preset = CombatEnums.CharacterVisualPreset.NPC_RUSHER
		elif stats.archetype == CombatEnums.EnemyArchetype.HEAVY_LEADER:
			preset = CombatEnums.CharacterVisualPreset.NPC_HEAVY
		stickman_animator.apply_character_preset(preset, _base_tint)
	else:
		_apply_body_tint(_base_tint)

	if visual_root != null and not is_equal_approx(stats.visual_scale, 1.0):
		visual_root.scale = Vector3.ONE * stats.visual_scale

	if situational_detector != null:
		situational_detector.setup(self, visual_root)

	if dodge_component != null:
		dodge_component.setup(self, visual_root)
		if situational_detector != null:
			dodge_component.bind_situational_detector(situational_detector)
		if floating_prompt != null:
			dodge_component.bind_floating_prompt(floating_prompt)
		dodge_component.dodge_started.connect(_on_dodge_started)
		dodge_component.dodge_finished.connect(_on_dodge_finished)
		dodge_component.stance_changed.connect(_on_stance_changed)
		dodge_component.planted_stance_changed.connect(_on_planted_stance_changed)
		if animation_tree != null:
			dodge_component.bind_animation_tree(animation_tree)
		if physical_bone_simulator != null:
			dodge_component.bind_physical_bone_simulator(physical_bone_simulator)

	if env_component != null:
		env_component.setup(self, visual_root)
		env_component.weapon_equipped.connect(_on_weapon_equipped)
		env_component.weapon_broken.connect(_on_weapon_broken)

	if threat_perception != null:
		threat_perception.setup(self, visual_root, opponent_group)
		threat_perception.surround_context_updated.connect(_on_surround_context_updated)
	if visual_root != null:
		_prev_visual_yaw = visual_root.rotation.y

	if status_card != null:
		status_card.bind_fighter(self, stats.display_name, actor_group == &"player")

	if combat_component != null:
		combat_component.setup(self, visual_root, stats, dodge_component, env_component, opponent_group)
		if threat_perception != null and actor_group == &"player":
			combat_component.bind_threat_perception(threat_perception)
		if situational_detector != null:
			combat_component.bind_situational_detector(situational_detector)
		combat_component.hp_changed.connect(_on_vitals_updated)
		combat_component.stamina_changed.connect(_on_vitals_updated)
		combat_component.structure_changed.connect(_on_vitals_updated)
		combat_component.damage_status_changed.connect(_on_damage_status_changed)
		combat_component.body_part_damaged.connect(_on_body_part_damaged_visual)
		combat_component.pain_state_changed.connect(_on_pain_state_changed_visual)
		combat_component.attack_started.connect(_on_attack_started)
		combat_component.attack_phase_changed.connect(_on_attack_phase_changed)
		combat_component.attack_landed.connect(_on_attack_landed)
		combat_component.parry_executed.connect(_on_parry_executed_visual)
		combat_component.hit_received.connect(_on_hit_received)
		combat_component.physical_impact_applied.connect(_on_physical_impact_applied)
		combat_component.counter_choreography_phase.connect(_on_counter_choreography_phase)
		combat_component.grapple_victim_phase_changed.connect(_on_grapple_victim_phase_changed)
		combat_component.state_changed.connect(_on_combat_state_changed)
		combat_component.died.connect(_on_fighter_died)
		_sync_status_card_vitals()
		_on_damage_status_changed(combat_component.get_damage_status())


func get_threat_profile() -> Dictionary:
	var alive: bool = combat_component != null and combat_component.is_alive()
	var state: CombatEnums.CombatState = combat_component.current_state if combat_component != null else CombatEnums.CombatState.IDLE
	var has_wep: bool = env_component != null and env_component.has_weapon_equipped()
	var hp_ratio: float = 1.0
	var structure_ratio: float = 1.0
	if combat_component != null:
		hp_ratio = combat_component.current_hp / maxf(1.0, combat_component.max_hp)
		structure_ratio = combat_component.current_structure / maxf(1.0, combat_component.max_structure)
	var planar_speed: float = Vector2(velocity.x, velocity.z).length()
	var sprinting_val: Variant = get(&"is_sprinting")
	var stealth_fast_val: Variant = get(&"is_stealth_fast")
	return {
		"alive": alive,
		"display_name": stats.display_name if stats != null else name,
		"visual_scale": stats.visual_scale if stats != null else 1.0,
		"weight": stats.weight if stats != null else 75.0,
		"aggression_level": stats.aggression_level if stats != null else 1.0,
		"threat_weight_multiplier": stats.threat_weight_multiplier if stats != null else 1.0,
		"is_attacking": state == CombatEnums.CombatState.STARTUP or state == CombatEnums.CombatState.ACTIVE,
		"has_attack_token": CombatDirector.has_attack_token(self),
		"has_weapon": has_wep,
		"is_structure_broken": state == CombatEnums.CombatState.STRUCTURE_BROKEN,
		"hp_ratio": hp_ratio,
		"structure_ratio": structure_ratio,
		"is_stealthing": is_stealthing,
		"is_stealth_fast": bool(stealth_fast_val) if stealth_fast_val != null else false,
		"is_sprinting": bool(sprinting_val) if sprinting_val != null else false,
		"is_unaware_for_stealth": is_unaware_for_stealth,
		"current_speed": planar_speed,
	}


func receive_hit(
	attacker: Node3D,
	attack_data: AttackData,
	hit_direction: Vector3,
	impact_world_pos: Vector3 = Vector3.ZERO,
	forced_body_part: int = -1
) -> bool:
	if combat_component == null:
		return false
	if hit_direction.length_squared() > 0.001:
		_last_hit_world_dir = hit_direction.normalized()
	elif attacker != null and is_instance_valid(attacker):
		var d_att: Vector3 = global_position - attacker.global_position
		d_att.y = 0.0
		if d_att.length_squared() > 0.001:
			_last_hit_world_dir = d_att.normalized()
	if attack_data != null:
		var is_heavy_or_ko: bool = attack_data.is_ko_finisher or attack_data.attack_type == CombatEnums.AttackType.HEAVY
		_last_hit_impulse_strength = 1.15 if attack_data.is_ko_finisher else (0.90 if is_heavy_or_ko else 0.68)
		match attack_data.attack_height:
			CombatEnums.AttackHeight.HIGH:
				_last_hit_bone_suffix = "Head"
			CombatEnums.AttackHeight.LOW:
				_last_hit_bone_suffix = "Hips"
			_:
				_last_hit_bone_suffix = "Spine2"
	if forced_body_part == CombatEnums.BodyPart.HEAD:
		_last_hit_bone_suffix = "Head"
	elif forced_body_part == CombatEnums.BodyPart.LEGS:
		_last_hit_bone_suffix = "Hips"
	return combat_component.receive_hit(attacker, attack_data, hit_direction, impact_world_pos, forced_body_part)


func get_socket_global_position(socket_name: StringName) -> Vector3:
	if _sockets.has(socket_name):
		var marker: Variant = _sockets[socket_name]
		if marker is Node3D and is_instance_valid(marker):
			return (marker as Node3D).global_position
	if socket_name == &"knee_r" and stickman_animator != null and stickman_animator.knee_r != null:
		return stickman_animator.knee_r.global_position
	if socket_name == &"knee_l" and stickman_animator != null and stickman_animator.knee_l != null:
		return stickman_animator.knee_l.global_position
	return global_position + Vector3(0.0, 1.05, 0.0)


func get_socket_world_position(socket_name: StringName) -> Vector3:
	return get_socket_global_position(socket_name)


func get_socket_global_transform(socket_name: StringName) -> Transform3D:
	if _sockets.has(socket_name):
		var marker: Variant = _sockets[socket_name]
		if marker is Node3D and is_instance_valid(marker):
			var xf: Transform3D = (marker as Node3D).global_transform
			return Transform3D(xf.basis.orthonormalized(), xf.origin)
	return Transform3D(visual_root.global_transform.basis.orthonormalized() if visual_root != null else global_transform.basis.orthonormalized(), get_socket_global_position(socket_name))


func apply_gravity(delta: float) -> void:
	# Durante parkour/escalada controlada (vault/cornisa), no acumular altura ni velocidad de caída
	if env_component != null and env_component.is_vaulting:
		_air_peak_fall_speed = 0.0
		_air_peak_y = global_position.y
		_was_on_floor_prev = true
		if stickman_animator != null:
			stickman_animator.set_airborne_motion(false, 0.0)
		return

	var on_floor_now: bool = is_on_floor()
	if not on_floor_now:
		if _was_on_floor_prev:
			_air_peak_y = global_position.y
		else:
			_air_peak_y = maxf(_air_peak_y, global_position.y)
		velocity.y -= _gravity * delta
		_air_peak_fall_speed = maxf(_air_peak_fall_speed, maxf(0.0, -velocity.y))
	else:
		if not _was_on_floor_prev:
			var fall_height: float = maxf(0.0, _air_peak_y - global_position.y)
			var took_fall_dmg: bool = false
			if fall_height > fall_damage_safe_height and combat_component != null and combat_component.is_alive():
				var fall_res: Dictionary = combat_component.apply_fall_damage(
					fall_height,
					fall_damage_safe_height,
					fall_damage_lethal_height,
					_air_peak_fall_speed
				)
				took_fall_dmg = bool(fall_res.get("damaged", false))
			if _air_peak_fall_speed >= 1.85:
				if stickman_animator != null:
					stickman_animator.notify_landing_impact(_air_peak_fall_speed * (1.25 if took_fall_dmg else 1.0))
				if not took_fall_dmg:
					SoundManager.play_sfx_3d(&"parkour_land_dry", global_position, clampf(_air_peak_fall_speed * 0.40 - 2.4, -3.5, 1.5), 0.96, 90)
				if actor_group == &"player" and CombatDirector != null:
					var land_rad: float = clampf(3.8 + _air_peak_fall_speed * 0.85, 4.5, 11.5) * (0.58 if is_stealthing else 1.0)
					CombatDirector.emit_noise(global_position, land_rad, clampf(_air_peak_fall_speed * 0.16, 0.45, 1.25), self, &"landing")
		_air_peak_fall_speed = 0.0
		_air_peak_y = global_position.y
		velocity.y = 0.0
	_was_on_floor_prev = on_floor_now
	if stickman_animator != null:
		stickman_animator.set_airborne_motion(not on_floor_now, velocity.y)


## Mueve el cuerpo como una masa empujada por las piernas: la velocidad cambia como vector (no eje por eje),
## con aceleración limitada por el agarre del suelo y transición suave de esfuerzo (jerk).
func drive_planar(target_velocity: Vector3, rate: float, delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	if frame - _drive_frame > 1:
		_drive_accel = Vector3.ZERO
	_drive_frame = frame
	var cur: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var want: Vector3 = Vector3(target_velocity.x, 0.0, target_velocity.z)
	var gap: Vector3 = want - cur
	var braking: bool = want.length_squared() < cur.length_squared() or want.dot(cur) < 0.0
	var max_a: float = minf(rate, DRIVE_MAX_BRAKE if braking else DRIVE_MAX_ACCEL)
	_drive_accel = _drive_accel.move_toward((gap / maxf(0.001, delta)).limit_length(max_a), DRIVE_JERK * delta)
	var next: Vector3 = cur + _drive_accel * delta
	if gap.length_squared() < 0.000001 or (want - next).dot(gap) <= 0.0:
		next = want
		_drive_accel = Vector3.ZERO
	velocity.x = next.x
	velocity.z = next.z


## Giro con inercia angular: acelera, gira y frena al llegar, sin saltos de velocidad.
func turn_visual_to_yaw(target_yaw: float, response: float, delta: float) -> void:
	var frame: int = Engine.get_physics_frames()
	if frame - _turn_frame > 1:
		_turn_speed = 0.0
	_turn_frame = frame
	var dt: float = maxf(0.001, delta)
	var diff: float = angle_difference(visual_root.rotation.y, target_yaw)
	var top: float = minf(TURN_MAX_SPEED, sqrt(1.4 * TURN_MAX_ACCEL * absf(diff)))
	var wanted: float = clampf(diff * minf(response, 0.8 / dt), -top, top)
	_turn_speed = move_toward(_turn_speed, wanted, TURN_MAX_ACCEL * dt)
	visual_root.rotation.y = wrapf(visual_root.rotation.y + _turn_speed * dt, -PI, PI)


func rotate_visual_toward(direction: Vector3, delta: float) -> void:
	if visual_root == null:
		return
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(-flat.x, -flat.z)
	var rot_speed: float = stats.rotation_speed if stats != null else 14.0
	var tick: float = maxf(0.001, get_physics_process_delta_time())
	turn_visual_to_yaw(target_yaw, rot_speed * delta / tick, tick)


func update_locomotion_animation(world_velocity: Vector3) -> void:
	if visual_root == null:
		return
	var max_spd: float = maxf(0.1, stats.move_speed if stats != null else 5.0)
	var local_vel: Vector3 = visual_root.global_transform.basis.inverse() * world_velocity
	var dt: float = maxf(0.008, get_physics_process_delta_time())
	var yaw_rate: float = angle_difference(_prev_visual_yaw, visual_root.rotation.y) / dt
	_prev_visual_yaw = visual_root.rotation.y
	if actor_group != &"player":
		_update_winded_breath(dt)

	if stickman_animator != null:
		stickman_animator.set_locomotion(local_vel, max_spd)
		stickman_animator.set_body_angular_velocity(yaw_rate)
		if combat_component != null and combat_component.current_state == CombatEnums.CombatState.KNOCKED_DOWN:
			var kd_rem: float = combat_component.get_knockdown_remaining()
			var kd_tot: float = combat_component.get_knockdown_total()
			stickman_animator.set_knockdown_timing(kd_rem, kd_tot)
			if humanoid_driver != null and humanoid_driver.is_living_fall() and stickman_animator.get_knockdown_rise_progress() > 0.0:
				# Terminó la caída física: levantarse desde la postura exacta en la que quedó tendido
				stickman_animator.begin_getup_from_floor(humanoid_driver.end_living_fall())
			# Audios físicos sutiles al apoyar manos/rodillas para incorporarse y al plantar el pie para ponerse de pie
			if kd_rem <= 1.28 and _knockdown_cue_stage < 1:
				_knockdown_cue_stage = 1
				speak(&"exert_light", -3.5)
				SoundManager.play_sfx_3d(&"footstep_wet", global_position + Vector3(0.0, 0.08, 0.0), -6.5, 0.76, 120)
			elif kd_rem <= 0.56 and _knockdown_cue_stage < 2:
				_knockdown_cue_stage = 2
				SoundManager.play_sfx_3d(&"footstep_wet", global_position + Vector3(0.0, 0.08, 0.0), -4.5, 0.88, 120)
		_update_environment_motion_sensors(world_velocity, dt)
		_update_head_look_at_target()

	# Goteo pasivo de sangre al piso/escaleras cuando el luchador está gravemente herido (< 55% HP)
	if combat_component != null and combat_component.is_alive():
		var hp_r_drip: float = combat_component.current_hp / maxf(1.0, combat_component.max_hp)
		if hp_r_drip < 0.55:
			_blood_drip_timer -= dt
			if _blood_drip_timer <= 0.0:
				_blood_drip_timer = lerpf(1.35, 3.40, clampf(hp_r_drip / 0.55, 0.0, 1.0))
				var drip_origin: Vector3 = global_position + Vector3(0.0, 1.25, 0.0)
				if humanoid_driver != null and humanoid_driver.skeleton != null:
					drip_origin = humanoid_driver.get_bone_world_position("Head")
				var tree_d: SceneTree = get_tree()
				if tree_d != null and tree_d.current_scene != null and get_world_3d() != null:
					CombatComponent.spawn_blood_splatter_on_surface(tree_d.current_scene, get_world_3d(), drip_origin, Vector3.ZERO, false, false, randf_range(0.16, 0.28))

	if animation_tree != null and animation_tree.active:
		var blend_vec: Vector2 = Vector2(
			clampf(local_vel.x / max_spd, -1.0, 1.0),
			clampf(-local_vel.z / max_spd, -1.0, 1.0)
		)
		animation_tree.set("parameters/locomotion/blend_position", blend_vec)


func set_combat_readiness(readiness: float, aggression: float = 0.0) -> void:
	if stickman_animator != null:
		stickman_animator.set_combat_readiness(readiness, aggression)


## Detecta puertas físicas cercanas (`InteractiveDoor`), apoya automáticamente el brazo más cómodo sobre la hoja
## y empuja la puerta en proporción exacta a tu velocidad y dirección de movimiento (sin pulsar [E]).
func update_door_push_interaction(intended_world_vel: Vector3, delta: float) -> void:
	if stickman_animator == null or not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	if combat_component == null or not combat_component.is_alive() or not combat_component.can_move():
		stickman_animator.set_door_push_pose(0.0, 1.0, 0.0)
		return

	var best_door: InteractiveDoor = null
	var best_panel_pt: Vector3 = Vector3.ZERO
	var best_dist: float = 1.18

	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else global_transform.basis
	var fwd: Vector3 = -ref_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD

	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if not (node is InteractiveDoor):
			continue
		var door: InteractiveDoor = node as InteractiveDoor
		if absf(door.global_position.y - global_position.y) > 1.55:
			continue
		var panel_pt: Vector3 = door.get_closest_point_on_panel(global_position)
		var to_panel: Vector3 = panel_pt - global_position
		to_panel.y = 0.0
		var dist: float = to_panel.length()
		if dist < best_dist:
			# Solo apoyar el brazo si la puerta está delante o a un costado frontal (no detrás de la espalda)
			var align: float = fwd.dot(to_panel / maxf(0.01, dist))
			if align > 0.05:
				best_dist = dist
				best_door = door
				best_panel_pt = panel_pt

	if best_door == null:
		stickman_animator.set_door_push_pose(0.0, 1.0, 0.0)
		return

	var local_panel: Vector3 = ref_basis.inverse() * (best_panel_pt - global_position)
	var arm_side: float = -1.0 if local_panel.x < -0.05 else 1.0
	var brace_w: float = clampf((1.15 - best_dist) / 0.52, 0.0, 1.0)
	var pushed: bool = false
	if best_dist < 0.96 and intended_world_vel.length_squared() > 0.04:
		pushed = best_door.push_by_actor(global_position, intended_world_vel, delta)
	var push_effort: float = clampf(intended_world_vel.length() / 2.2, 0.25, 1.0) if pushed else 0.15
	stickman_animator.set_door_push_pose(brace_w, arm_side, push_effort)


## Sistema nervioso ambiental estilo GTA 6 / RAGE 9:
## - Detecta inclinación real del suelo/escaleras (`get_floor_normal`).
## - Raycasts ligeros a ~15 Hz hacia paredes/obstáculos Izq/Der/Frente/Atrás para rozar/apoyar brazo y evitar clipping.
## - Detecta cercanía de otros cuerpos al caminar para hacer "shoulder-dip" fluido al pasar.
## - Detecta golpes entrantes inminentes (< 2.45m) para micro-reflejo humano de protección.
func _update_environment_motion_sensors(world_velocity: Vector3, dt: float) -> void:
	if visual_root == null or stickman_animator == null or not is_inside_tree():
		return
	var target_fn: Vector3 = get_floor_normal() if is_on_floor() else Vector3.UP
	if target_fn.length_squared() < 0.01:
		target_fn = Vector3.UP
	_env_floor_normal = _env_floor_normal.lerp(target_fn.normalized(), clampf(dt * 12.0, 0.0, 1.0)).normalized()
	if humanoid_driver != null:
		humanoid_driver.set_floor_normal(_env_floor_normal)

	var basis_inv: Basis = visual_root.global_transform.basis.inverse()
	var local_fn: Vector3 = (basis_inv * _env_floor_normal).normalized()
	# +slope_pitch = subiendo escalera/cuesta (normal apunta hacia +Z atrás), -slope_pitch = bajando
	var slope_pitch: float = clampf(asin(clampf(local_fn.z, -0.75, 0.75)), -0.65, 0.65)
	var slope_roll: float = clampf(asin(clampf(-local_fn.x, -0.60, 0.60)), -0.50, 0.50)

	_env_sense_accum += dt
	var sense_interval: float = 0.065 if actor_group == &"player" else 0.11
	if _env_sense_accum >= sense_interval:
		_env_sense_accum = 0.0
		var world3d: World3D = get_world_3d()
		var dss: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null
		var ref_basis: Basis = visual_root.global_transform.basis
		var right_w: Vector3 = ref_basis.x
		right_w.y = 0.0
		right_w = right_w.normalized() if right_w.length_squared() > 0.001 else Vector3.RIGHT
		var fwd_w: Vector3 = -ref_basis.z
		fwd_w.y = 0.0
		fwd_w = fwd_w.normalized() if fwd_w.length_squared() > 0.001 else Vector3.FORWARD

		var wl: float = 0.0
		var wr: float = 0.0
		var wf: float = 0.0
		var wb: float = 0.0
		if dss != null:
			var chest_orig: Vector3 = global_position + Vector3(0.0, 1.06, 0.0)
			var probe_r: float = 0.96
			var dirs: Array[Vector3] = [-right_w, right_w, fwd_w, -fwd_w]
			var vals: Array[float] = [0.0, 0.0, 0.0, 0.0]
			for di: int in range(4):
				var qp: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(chest_orig, chest_orig + dirs[di] * probe_r, 1)
				qp.exclude = [get_rid()]
				var hit: Dictionary = dss.intersect_ray(qp)
				if not hit.is_empty():
					var dist_h: float = chest_orig.distance_to(hit["position"] as Vector3)
					vals[di] = clampf((probe_r - dist_h) / (probe_r - 0.34), 0.0, 1.0)
			wl = vals[0]
			wr = vals[1]
			wf = vals[2]
			wb = vals[3]
		_env_wall_l = wl
		_env_wall_r = wr
		_env_wall_f = wf
		_env_wall_b = wb

		# Evasión fluida de hombros al pasar cerca de otros personajes + reflejo ante golpes inminentes
		var best_crowd_w: float = 0.0
		var best_crowd_side: float = 0.0
		var best_flinch_w: float = 0.0
		var best_flinch_side: float = 0.0
		var speed_h: float = Vector2(world_velocity.x, world_velocity.z).length()
		var tree: SceneTree = get_tree()
		if tree != null:
			for grp: StringName in [&"player", &"enemies"]:
				for node: Node in tree.get_nodes_in_group(grp):
					if node == self or not (node is FighterBase):
						continue
					var other: FighterBase = node as FighterBase
					if other.combat_component == null or not other.combat_component.is_alive():
						continue
					var diff: Vector3 = other.global_position - global_position
					if absf(diff.y) > 1.4:
						continue
					var d_flat: float = Vector2(diff.x, diff.z).length()
					if d_flat > 2.55 or d_flat < 0.15:
						continue
					var local_d: Vector3 = basis_inv * diff
					# 1. Shoulder-dip al pasar caminando pegado a otro cuerpo
					if speed_h > 0.35 and d_flat < 1.38 and local_d.z < 0.25 and local_d.z > -1.30:
						var cw: float = clampf((1.38 - d_flat) / 0.72, 0.0, 1.0)
						if cw > best_crowd_w:
							best_crowd_w = cw
							best_crowd_side = -1.0 if local_d.x < 0.0 else 1.0
					# 2. Micro-reflejo humano al percibir un golpe enemigo entrando muy cerca
					if grp == opponent_group and d_flat < 2.45:
						var o_st: CombatEnums.CombatState = other.combat_component.current_state
						if o_st == CombatEnums.CombatState.STARTUP or o_st == CombatEnums.CombatState.ACTIVE:
							var other_fwd: Vector3 = -other.visual_root.global_transform.basis.z if other.visual_root != null else Vector3.FORWARD
							other_fwd.y = 0.0
							var to_me: Vector3 = (-diff)
							to_me.y = 0.0
							if other_fwd.length_squared() > 0.001 and to_me.length_squared() > 0.001:
								if other_fwd.normalized().dot(to_me.normalized()) > 0.48:
									var fw: float = clampf((2.45 - d_flat) / 1.35, 0.25, 1.0)
									if o_st == CombatEnums.CombatState.ACTIVE:
										fw = minf(1.0, fw * 1.25)
									if fw > best_flinch_w:
										best_flinch_w = fw
										best_flinch_side = clampf(local_d.x / maxf(0.35, d_flat), -1.0, 1.0)
		_env_crowd_weight = best_crowd_w
		_env_crowd_side = best_crowd_side
		_env_flinch_weight = best_flinch_w
		_env_flinch_side = best_flinch_side

	stickman_animator.set_environment_motion_context(
		_env_wall_l, _env_wall_r, _env_wall_f, _env_wall_b,
		slope_pitch, slope_roll,
		_env_crowd_side, _env_crowd_weight,
		_env_flinch_weight, _env_flinch_side
	)

	# Sensor independiente pie izquierdo / pie derecho contra escalones físicos reales (Capa 128) + suelo (Capa 1)
	_stair_step_sense_accum += dt
	var step_interval: float = 0.025 if actor_group == &"player" else 0.065
	if _stair_step_sense_accum >= step_interval:
		_stair_step_sense_accum = 0.0
		var target_sl: float = 0.0
		var target_sr: float = 0.0
		var hit_real_step: bool = false
		if is_on_floor() and stickman_animator.is_upright_grounded():
			var world_s: World3D = get_world_3d()
			var dss_s: PhysicsDirectSpaceState3D = world_s.direct_space_state if world_s != null else null
			if dss_s != null:
				var foot_l_xz: Vector3 = stickman_animator.ankle_l.global_position if stickman_animator.ankle_l != null else (global_position - visual_root.global_transform.basis.x * 0.14)
				var foot_r_xz: Vector3 = stickman_animator.ankle_r.global_position if stickman_animator.ankle_r != null else (global_position + visual_root.global_transform.basis.x * 0.14)
				var ray_top_y: float = global_position.y + 0.72
				var ray_bot_y: float = global_position.y - 0.65

				var ql: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					Vector3(foot_l_xz.x, ray_top_y, foot_l_xz.z),
					Vector3(foot_l_xz.x, ray_bot_y, foot_l_xz.z),
					STAIR_STEP_COLLISION_MASK
				)
				ql.exclude = [get_rid()]
				var hl: Dictionary = dss_s.intersect_ray(ql)
				if not hl.is_empty():
					var hit_pos_l: Vector3 = hl["position"] as Vector3
					target_sl = clampf(hit_pos_l.y - global_position.y, -0.34, 0.36)
					var col_l: Variant = hl.get("collider", null)
					if col_l is Node and (col_l as Node).is_in_group(&"env_stair_step"):
						hit_real_step = true

				var qr: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					Vector3(foot_r_xz.x, ray_top_y, foot_r_xz.z),
					Vector3(foot_r_xz.x, ray_bot_y, foot_r_xz.z),
					STAIR_STEP_COLLISION_MASK
				)
				qr.exclude = [get_rid()]
				var hr: Dictionary = dss_s.intersect_ray(qr)
				if not hr.is_empty():
					var hit_pos_r: Vector3 = hr["position"] as Vector3
					target_sr = clampf(hit_pos_r.y - global_position.y, -0.34, 0.36)
					var col_r: Variant = hr.get("collider", null)
					if col_r is Node and (col_r as Node).is_in_group(&"env_stair_step"):
						hit_real_step = true

		if not hit_real_step and absf(target_sl) < 0.04 and absf(target_sr) < 0.04:
			target_sl = 0.0
			target_sr = 0.0
		_on_stair_steps = hit_real_step
		var step_alpha: float = clampf(step_interval * 24.0, 0.15, 0.85)
		_foot_step_l_y = lerpf(_foot_step_l_y, target_sl, step_alpha)
		_foot_step_r_y = lerpf(_foot_step_r_y, target_sr, step_alpha)

	stickman_animator.set_foot_step_ik(_foot_step_l_y, _foot_step_r_y, _on_stair_steps)
	if humanoid_driver != null:
		humanoid_driver.set_stair_step_heights(_foot_step_l_y, _foot_step_r_y, _on_stair_steps)

	_update_out_of_combat_surface_brace(world_velocity, dt)


## Detecta paredes, barandillas, mesas, cajas y objetos cercanos cuando el personaje está FUERA DE COMBATE
## (puños bajos, sin amenaza): apoya automáticamente la mano más cercana o ambas manos si está posicionado de frente.
func _update_out_of_combat_surface_brace(world_velocity: Vector3, dt: float) -> void:
	if stickman_animator == null or visual_root == null:
		return

	var allow_brace: bool = false
	if combat_component != null and combat_component.is_alive() and is_on_floor():
		if not is_stealthing and stickman_animator.is_upright_grounded():
			if stickman_animator.get_combat_readiness() < 0.44 and stickman_animator.get_door_push_weight() < 0.25:
				if not stickman_animator.is_sprinting_active():
					if combat_component.current_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
						allow_brace = true

	var ref_xform: Transform3D = visual_root.global_transform
	var ref_inv: Transform3D = ref_xform.affine_inverse()

	if not allow_brace:
		_env_brace_w_l = 0.0
		_env_brace_w_r = 0.0
		_env_brace_dir_local = Vector3.ZERO
		stickman_animator.set_env_hand_brace(0.0, 0.0, Vector3.ZERO, Vector3.ZERO, false, false, Vector3.ZERO)
		if humanoid_driver != null:
			humanoid_driver.set_env_hand_ik_targets(0.0, _env_brace_world_l, _env_brace_norm_l, 0.0, _env_brace_world_r, _env_brace_norm_r)
		return

	_env_brace_sense_accum += dt
	var brace_interval: float = 0.055 if actor_group == &"player" else 0.12
	if _env_brace_sense_accum >= brace_interval:
		_env_brace_sense_accum = 0.0
		var world3d: World3D = get_world_3d()
		var dss: PhysicsDirectSpaceState3D = world3d.direct_space_state if world3d != null else null
		if dss == null:
			return

		var ref_basis: Basis = ref_xform.basis.orthonormalized()
		var right_w: Vector3 = ref_basis.x
		right_w.y = 0.0
		right_w = right_w.normalized() if right_w.length_squared() > 0.001 else Vector3.RIGHT
		var fwd_w: Vector3 = -ref_basis.z
		fwd_w.y = 0.0
		fwd_w = fwd_w.normalized() if fwd_w.length_squared() > 0.001 else Vector3.FORWARD

		var speed_h: float = Vector2(world_velocity.x, world_velocity.z).length()
		var wounded_w: float = stickman_animator.get_wounded_weight()
		var has_weapon_r: bool = stickman_animator.has_weapon_equipped()
		var max_reach: float = lerpf(0.84, 0.96, wounded_w)

		var next_w_l: float = 0.0
		var next_w_r: float = 0.0
		var next_pos_l: Vector3 = _env_brace_world_l
		var next_pos_r: Vector3 = _env_brace_world_r
		var next_norm_l: Vector3 = _env_brace_norm_l
		var next_norm_r: Vector3 = _env_brace_norm_r
		var next_top_l: bool = false
		var next_top_r: bool = false
		var next_dir_local: Vector3 = Vector3.ZERO

		# 1. Probar apoyo a DOS MANOS de frente (pared, barandilla, mesa o caja directamente delante de ambos hombros)
		var orig_fl: Vector3 = global_position - right_w * 0.21
		var orig_fr: Vector3 = global_position + right_w * 0.21
		var hit_fl: Dictionary = _probe_hand_surface(dss, orig_fl, fwd_w, max_reach, wounded_w)
		var hit_fr: Dictionary = _probe_hand_surface(dss, orig_fr, fwd_w, max_reach, wounded_w)
		var two_hand_speed_limit: float = lerpf(1.45, 2.05, wounded_w)
		var used_two_hands: bool = false

		if not has_weapon_r and speed_h < two_hand_speed_limit and bool(hit_fl.get("hit", false)) and bool(hit_fr.get("hit", false)):
			var dfl: float = float(hit_fl["dist"])
			var dfr: float = float(hit_fr["dist"])
			var nfl: Vector3 = hit_fl["normal"] as Vector3
			var nfr: Vector3 = hit_fr["normal"] as Vector3
			var top_fl: bool = bool(hit_fl["is_top"])
			var top_fr: bool = bool(hit_fr["is_top"])
			var facing_surf: bool = (top_fl and top_fr) or (nfl.dot(fwd_w) < -0.40 and nfr.dot(fwd_w) < -0.40)
			if absf(dfl - dfr) < 0.28 and facing_surf:
				used_two_hands = true
				var move_fade: float = clampf((two_hand_speed_limit - speed_h) / 0.85, 0.35, 1.0)
				next_w_l = smoothstep(max_reach, 0.42, dfl) * move_fade
				next_w_r = smoothstep(max_reach, 0.42, dfr) * move_fade
				next_pos_l = hit_fl["pos"] as Vector3
				next_pos_r = hit_fr["pos"] as Vector3
				if not top_fl and not top_fr:
					next_pos_r.y += 0.025 # Asimetría orgánica sutil para evitar pose robótica en espejo
				next_norm_l = nfl
				next_norm_r = nfr
				next_top_l = top_fl
				next_top_r = top_fr
				next_dir_local = Vector3(0.0, 0.0, -1.0)
				_env_brace_pref_side = 0

		# 2. Si no está de frente a dos manos: detectar el objeto/pared MÁS CERCANO y apoyar con la mano correspondiente
		if not used_two_hands:
			var orig_l: Vector3 = global_position - right_w * 0.14
			var orig_r: Vector3 = global_position + right_w * 0.14
			var best_l: Dictionary = {}
			var best_r: Dictionary = {}

			var left_dirs: Array[Vector3] = [
				(fwd_w * 0.56 - right_w * 0.83).normalized(),
				-right_w,
			]
			for ld: Vector3 in left_dirs:
				var h: Dictionary = _probe_hand_surface(dss, orig_l, ld, max_reach, wounded_w)
				if bool(h.get("hit", false)):
					if best_l.is_empty() or float(h["dist"]) < float(best_l["dist"]):
						best_l = h
			if bool(hit_fl.get("hit", false)):
				if best_l.is_empty() or float(hit_fl["dist"]) < float(best_l["dist"]):
					best_l = hit_fl

			if not has_weapon_r:
				var right_dirs: Array[Vector3] = [
					(fwd_w * 0.56 + right_w * 0.83).normalized(),
					right_w,
				]
				for rd: Vector3 in right_dirs:
					var h: Dictionary = _probe_hand_surface(dss, orig_r, rd, max_reach, wounded_w)
					if bool(h.get("hit", false)):
						if best_r.is_empty() or float(h["dist"]) < float(best_r["dist"]):
							best_r = h
				if bool(hit_fr.get("hit", false)):
					if best_r.is_empty() or float(hit_fr["dist"]) < float(best_r["dist"]):
						best_r = hit_fr

			var has_l: bool = not best_l.is_empty()
			var has_r: bool = not best_r.is_empty()
			var choose_left: bool = false
			var choose_right: bool = false
			if has_l and has_r:
				var dl: float = float(best_l["dist"])
				var dr: float = float(best_r["dist"])
				if _env_brace_pref_side < 0:
					dl -= 0.09
				elif _env_brace_pref_side > 0:
					dr -= 0.09
				if dl <= dr:
					choose_left = true
				else:
					choose_right = true
			elif has_l:
				choose_left = true
			elif has_r:
				choose_right = true

			var walk_atten: float = lerpf(1.0, 0.58 if wounded_w < 0.20 else 0.86, smoothstep(1.8, 3.6, speed_h))
			if choose_left:
				_env_brace_pref_side = -1
				var p_l: Vector3 = best_l["pos"] as Vector3
				var n_l: Vector3 = best_l["normal"] as Vector3
				var is_t_l: bool = bool(best_l["is_top"])
				if not is_t_l:
					# En pared lateral: adelantar la palma naturalmente ~0.24m al frente sobre la pared (jamás pegada a la axila)
					var fwd_t_l: Vector3 = fwd_w - n_l * fwd_w.dot(n_l)
					if fwd_t_l.length_squared() > 0.04:
						var lead_l: float = 0.24 + (clampf(speed_h * 0.04, 0.0, 0.10) if speed_h > 0.35 else 0.0)
						var cand_l: Vector3 = p_l + fwd_t_l.normalized() * lead_l
						var vq_l: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cand_l + n_l * 0.34, cand_l - n_l * 0.18, 9)
						vq_l.exclude = [get_rid()]
						var vh_l: Dictionary = dss.intersect_ray(vq_l)
						if not vh_l.is_empty():
							p_l = vh_l["position"] as Vector3
							p_l.y = (best_l["pos"] as Vector3).y
							n_l = (vh_l["normal"] as Vector3).normalized()
				next_w_l = smoothstep(max_reach, 0.42, float(best_l["dist"])) * walk_atten
				next_pos_l = p_l
				next_norm_l = n_l
				next_top_l = is_t_l
				var to_s_l: Vector3 = ref_basis.inverse() * (p_l - global_position)
				to_s_l.y = 0.0
				next_dir_local = to_s_l.normalized() if to_s_l.length_squared() > 0.001 else Vector3(-1.0, 0.0, 0.0)
			elif choose_right:
				_env_brace_pref_side = 1
				var p_r: Vector3 = best_r["pos"] as Vector3
				var n_r: Vector3 = best_r["normal"] as Vector3
				var is_t_r: bool = bool(best_r["is_top"])
				if not is_t_r:
					var fwd_t_r: Vector3 = fwd_w - n_r * fwd_w.dot(n_r)
					if fwd_t_r.length_squared() > 0.04:
						var lead_r: float = 0.24 + (clampf(speed_h * 0.04, 0.0, 0.10) if speed_h > 0.35 else 0.0)
						var cand_r: Vector3 = p_r + fwd_t_r.normalized() * lead_r
						var vq_r: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cand_r + n_r * 0.34, cand_r - n_r * 0.18, 9)
						vq_r.exclude = [get_rid()]
						var vh_r: Dictionary = dss.intersect_ray(vq_r)
						if not vh_r.is_empty():
							p_r = vh_r["position"] as Vector3
							p_r.y = (best_r["pos"] as Vector3).y
							n_r = (vh_r["normal"] as Vector3).normalized()
				next_w_r = smoothstep(max_reach, 0.42, float(best_r["dist"])) * walk_atten
				next_pos_r = p_r
				next_norm_r = n_r
				next_top_r = is_t_r
				var to_s_r: Vector3 = ref_basis.inverse() * (p_r - global_position)
				to_s_r.y = 0.0
				next_dir_local = to_s_r.normalized() if to_s_r.length_squared() > 0.001 else Vector3(1.0, 0.0, 0.0)
			else:
				_env_brace_pref_side = 0

		_env_brace_w_l = next_w_l
		_env_brace_w_r = next_w_r
		_env_brace_world_l = next_pos_l
		_env_brace_world_r = next_pos_r
		_env_brace_norm_l = next_norm_l
		_env_brace_norm_r = next_norm_r
		_env_brace_top_l = next_top_l
		_env_brace_top_r = next_top_r
		_env_brace_dir_local = next_dir_local

	var local_l: Vector3 = ref_inv * _env_brace_world_l if _env_brace_w_l > 0.01 else Vector3.ZERO
	var local_r: Vector3 = ref_inv * _env_brace_world_r if _env_brace_w_r > 0.01 else Vector3.ZERO
	stickman_animator.set_env_hand_brace(
		_env_brace_w_l,
		_env_brace_w_r,
		local_l,
		local_r,
		_env_brace_top_l,
		_env_brace_top_r,
		_env_brace_dir_local
	)
	if humanoid_driver != null:
		humanoid_driver.set_env_hand_ik_targets(
			_env_brace_w_l,
			_env_brace_world_l,
			_env_brace_norm_l,
			_env_brace_w_r,
			_env_brace_world_r,
			_env_brace_norm_r
		)


## Sondea una dirección para encontrar una pared vertical (altura de pecho) o un objeto bajo tipo mesa/caja/barandilla (altura de cintura + superficie superior).
func _probe_hand_surface(
	dss: PhysicsDirectSpaceState3D,
	base_origin_w: Vector3,
	dir_w: Vector3,
	max_dist: float,
	wounded_w: float
) -> Dictionary:
	var chest_y: float = lerpf(1.20, 1.06, wounded_w)
	var chest_orig: Vector3 = Vector3(base_origin_w.x, global_position.y + chest_y, base_origin_w.z)
	var q_chest: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(chest_orig, chest_orig + dir_w * max_dist, 9)
	q_chest.exclude = [get_rid()]
	var h_chest: Dictionary = dss.intersect_ray(q_chest)
	if not h_chest.is_empty():
		var col_c: Variant = h_chest.get("collider", null)
		var valid_col: bool = true
		if col_c is RigidBody3D and (col_c as RigidBody3D).mass < 8.0:
			valid_col = false
		if valid_col:
			var n_c: Vector3 = (h_chest["normal"] as Vector3).normalized()
			if absf(n_c.y) < 0.55:
				var p_c: Vector3 = h_chest["position"] as Vector3
				var horiz_d: float = Vector2(p_c.x - global_position.x, p_c.z - global_position.z).length()
				p_c.y = global_position.y + chest_y
				return {"hit": true, "pos": p_c, "normal": n_c, "dist": horiz_d, "is_top": false}

	# Si no hay muro a altura de pecho, sondear objetos bajos (mesas, cajas, barandillas, barriles) a altura de cintura
	var waist_y: float = 0.84
	var waist_orig: Vector3 = Vector3(base_origin_w.x, global_position.y + waist_y, base_origin_w.z)
	var q_waist: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(waist_orig, waist_orig + dir_w * max_dist, 9)
	q_waist.exclude = [get_rid()]
	var h_waist: Dictionary = dss.intersect_ray(q_waist)
	if not h_waist.is_empty():
		var col_w: Variant = h_waist.get("collider", null)
		if col_w is RigidBody3D and (col_w as RigidBody3D).mass < 8.0:
			return {"hit": false}
		var n_w: Vector3 = (h_waist["normal"] as Vector3).normalized()
		if absf(n_w.y) < 0.65:
			var p_w: Vector3 = h_waist["position"] as Vector3
			var horiz_dw: float = Vector2(p_w.x - global_position.x, p_w.z - global_position.z).length()
			# Sondear hacia abajo justo dentro del borde para apoyar la palma SOBRE la superficie superior del objeto
			var top_xz: Vector3 = p_w - Vector3(n_w.x, 0.0, n_w.z).normalized() * 0.09
			var q_top: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				Vector3(top_xz.x, global_position.y + 1.28, top_xz.z),
				Vector3(top_xz.x, global_position.y + 0.66, top_xz.z),
				9
			)
			q_top.exclude = [get_rid()]
			var h_top: Dictionary = dss.intersect_ray(q_top)
			if not h_top.is_empty():
				var n_t: Vector3 = (h_top["normal"] as Vector3).normalized()
				var p_t: Vector3 = h_top["position"] as Vector3
				var rel_ty: float = p_t.y - global_position.y
				if n_t.y > 0.72 and rel_ty >= 0.70 and rel_ty <= 1.15:
					return {"hit": true, "pos": p_t, "normal": n_t, "dist": horiz_dw, "is_top": true}
			p_w.y = global_position.y + clampf(waist_y + 0.08, 0.80, 1.05)
			return {"hit": true, "pos": p_w, "normal": n_w, "dist": horiz_dw, "is_top": false}

	return {"hit": false}


## Mantiene separación física realista entre cuerpos de luchadores vivos (de pie o en la lona)
## para que jamás se encimen ni se traspasen al golpear por abajo o al acercarse en combate cerrado.
func enforce_fighter_body_separation(delta: float, min_spacing: float = 0.86) -> void:
	if combat_component == null or not combat_component.is_alive():
		return
	if combat_component.current_state in [
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.DEAD,
	]:
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return

	_body_bump_cooldown = maxf(0.0, _body_bump_cooldown - delta)
	var push_total: Vector3 = Vector3.ZERO
	for grp: StringName in [&"enemies", &"player"]:
		for node: Node in tree.get_nodes_in_group(grp):
			if node == self or not (node is FighterBase):
				continue
			var other: FighterBase = node as FighterBase
			if other.combat_component == null or not other.combat_component.is_alive():
				continue
			if other.combat_component.current_state in [
				CombatEnums.CombatState.TAKEDOWN_ATTACKER,
				CombatEnums.CombatState.TAKEDOWN_VICTIM,
				CombatEnums.CombatState.COUNTERING,
				CombatEnums.CombatState.GRAPPLED_VICTIM,
			]:
				continue
			if absf(other.global_position.y - global_position.y) > 1.35:
				continue
			var diff: Vector3 = global_position - other.global_position
			diff.y = 0.0
			var dist: float = diff.length()
			var is_same_team: bool = (other.actor_group == actor_group)
			var other_kd: bool = other.combat_component.current_state == CombatEnums.CombatState.KNOCKED_DOWN
			var req_space: float = (1.02 if other_kd else maxf(min_spacing, 1.26)) if is_same_team else (maxf(min_spacing, 0.90) if other_kd else min_spacing)
			if dist < req_space:
				var push_dir: Vector3
				if dist > 0.001:
					push_dir = diff / dist
				else:
					push_dir = -(-visual_root.global_transform.basis.z if visual_root != null else Vector3.FORWARD)
					push_dir.y = 0.0
					push_dir = push_dir.normalized() if push_dir.length_squared() > 0.001 else Vector3.BACK
				if not other_kd:
					_exchange_body_momentum(other, push_dir)
				var penetration: float = req_space - dist
				push_total += push_dir * minf(penetration, 0.30 if is_same_team else 0.24)

	if push_total.length_squared() > 0.00001:
		var motion: Vector3 = push_total * clampf(delta * 16.0, 0.18, 0.65)
		motion.y = 0.0
		move_and_collide(motion)


## Choque inelástico entre dos cuerpos: quien llega con más masa y velocidad desplaza al otro y pierde esa velocidad.
func _exchange_body_momentum(other: FighterBase, away_dir: Vector3) -> void:
	if _body_bump_cooldown > 0.0 or other._body_bump_cooldown > 0.0:
		return
	if combat_component.has_active_lunge() or other.combat_component.has_active_lunge():
		return
	var closing: float = (other.velocity - velocity).dot(away_dir)
	if closing < 1.2:
		return
	var m_self: float = maxf(30.0, combat_component.weight)
	var m_other: float = maxf(30.0, other.combat_component.weight)
	var impulse: float = 1.15 * closing * m_self * m_other / (m_self + m_other)
	velocity += away_dir * (impulse / m_self)
	other.velocity -= away_dir * (impulse / m_other)
	_body_bump_cooldown = 0.35
	other._body_bump_cooldown = 0.35
	# Solo una parte del choque hace girar el tronco: el resto la absorben las piernas
	var torso_kick: Vector3 = away_dir * minf(impulse * 0.14, 16.0)
	if stickman_animator != null:
		stickman_animator.apply_body_bump(torso_kick)
	if other.stickman_animator != null:
		other.stickman_animator.apply_body_bump(-torso_kick)


## Hook preparado para Godot 4.3+ PhysicalBoneSimulator3D (reacciones físicas parciales o ragdoll al morir).
func trigger_physical_hit_reaction(bone_names: Array[StringName] = [], duration: float = 0.25) -> void:
	if physical_bone_simulator == null:
		return
	if physical_bone_simulator.has_method(&"physical_bones_start_simulation"):
		if bone_names.is_empty():
			physical_bone_simulator.call(&"physical_bones_start_simulation")
		else:
			physical_bone_simulator.call(&"physical_bones_start_simulation", bone_names)
		if duration > 0.0:
			get_tree().create_timer(duration).timeout.connect(func() -> void:
				if is_instance_valid(physical_bone_simulator) and combat_component != null and combat_component.is_alive():
					if physical_bone_simulator.has_method(&"physical_bones_stop_simulation"):
						physical_bone_simulator.call(&"physical_bones_stop_simulation")
			)


func _cache_visual_nodes() -> void:
	if visual_root == null:
		return
	stickman_animator = visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator
	if stickman_animator != null:
		stickman_animator.ensure_rig_built()

	humanoid_driver = visual_root.get_node_or_null("HumanoidModel") as HumanoidSkeletonDriver
	if humanoid_driver != null:
		humanoid_driver.ensure_initialized()

	_body_mesh = visual_root.get_node_or_null("BodyMesh") as MeshInstance3D
	_weapon_visual = visual_root.get_node_or_null("CombatSockets/weapon_socket/WeaponVisual") as Node3D
	if _weapon_visual != null:
		_weapon_visual.visible = false


func _cache_sockets() -> void:
	_sockets.clear()
	if visual_root == null:
		return
	# Priorizar los sockets reales del modelo 3D (`HumanoidModel` / BoneAttachment3D) cuando existe
	var search_roots: Array[Node] = []
	if humanoid_driver != null:
		search_roots.append(humanoid_driver)
	search_roots.append(visual_root)

	for root_n: Node in search_roots:
		var queue: Array[Node] = [root_n]
		while not queue.is_empty():
			var current: Node = queue.pop_front() as Node
			if current is Marker3D:
				var key: StringName = StringName(current.name.to_lower())
				if not _sockets.has(key):
					_sockets[key] = current
			for child: Node in current.get_children():
				queue.append(child)


func _resolve_art_nodes() -> void:
	if not animation_tree_path.is_empty():
		animation_tree = get_node_or_null(animation_tree_path) as AnimationTree
	elif visual_root != null:
		animation_tree = visual_root.get_node_or_null("AnimationTree") as AnimationTree

	if not physical_bone_simulator_path.is_empty():
		physical_bone_simulator = get_node_or_null(physical_bone_simulator_path)


func _apply_body_tint(color: Color) -> void:
	if stickman_animator != null:
		stickman_animator.set_body_tint_override(color)
		return
	if _body_mesh == null:
		return
	var mat: Material = _body_mesh.get_active_material(0)
	if mat is StandardMaterial3D:
		var dup_mat: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		dup_mat.albedo_color = color
		_body_mesh.set_surface_override_material(0, dup_mat)


func _flash_color(flash: Color, duration: float = 0.14) -> void:
	_apply_body_tint(flash)
	get_tree().create_timer(duration).timeout.connect(func() -> void:
		if not is_instance_valid(self) or combat_component == null:
			return
		if combat_component.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
			_apply_body_tint(Color(1.0, 0.85, 0.15, 1.0))
		elif combat_component.current_state == CombatEnums.CombatState.GUARDING:
			_apply_body_tint(_base_tint.lightened(0.32))
		elif combat_component.is_alive():
			if stickman_animator != null:
				stickman_animator.restore_base_tint()
			else:
				_apply_body_tint(_base_tint)
	)


func _on_attack_started(attack_data: AttackData, _target: Node3D) -> void:
	if animation_tree != null and animation_tree.active:
		var pb_var: Variant = animation_tree.get("parameters/playback")
		if pb_var is AnimationNodeStateMachinePlayback:
			(pb_var as AnimationNodeStateMachinePlayback).travel(attack_data.animation_state)

	# Si no hay stickman articulado (fallback cápsula), usar inclinación simple
	if stickman_animator == null:
		if attack_data.attack_type == CombatEnums.AttackType.HEAVY:
			_flash_color(Color(1.0, 0.42, 0.12, 1.0), attack_data.startup_time)
		else:
			_flash_color(Color(1.0, 0.92, 0.45, 1.0), attack_data.startup_time)
		if visual_root != null:
			var tween: Tween = create_tween()
			tween.tween_property(visual_root, "rotation:x", 0.22, 0.08)
			tween.tween_property(visual_root, "rotation:x", 0.0, 0.14)


func _on_attack_phase_changed(attack_data: AttackData, phase: CombatEnums.CombatState, phase_duration: float) -> void:
	if stickman_animator != null:
		if attack_data != null:
			var aim_pitch: float = float(attack_data.get_meta(&"strike_aim_pitch_deg", 0.0))
			stickman_animator.set_strike_aim_pitch(aim_pitch)
		elif phase == CombatEnums.CombatState.IDLE:
			stickman_animator.set_strike_aim_pitch(0.0)
		stickman_animator.notify_attack_phase(attack_data, phase, phase_duration)
	if attack_data == null:
		return
	var chest_pos: Vector3 = global_position + Vector3(0.0, 1.28, 0.0)
	var is_raw_ko: bool = bool(attack_data.get_meta(&"stationary_ko_strike", false))
	var is_combo_ko: bool = bool(attack_data.get_meta(&"is_combo_ko", false))
	var stam_fat: float = combat_component.get_stamina_fatigue_factor() if combat_component != null else 0.0
	var fat_db_drop: float = -3.4 * stam_fat
	var fat_pitch_drop: float = lerpf(1.0, 0.84, stam_fat)
	if phase == CombatEnums.CombatState.STARTUP and is_raw_ko:
		# Aviso sutil de carga de aire antes de soltar el golpe de nocaut pesado
		speak(&"exert_light", -4.5)
	elif phase == CombatEnums.CombatState.ACTIVE:
		_apply_strike_impulse_to_nearby_corpses(attack_data)
		var is_heavy: bool = attack_data.attack_type == CombatEnums.AttackType.HEAVY or attack_data.is_ko_finisher
		if is_raw_ko:
			SoundManager.play_sfx_3d(&"whoosh_heavy", chest_pos, 1.5 + fat_db_drop * 0.65, 0.84 * fat_pitch_drop, 65)
			speak(&"exert_heavy", 0.5)
		elif is_combo_ko:
			SoundManager.play_sfx_3d(&"whoosh_heavy", chest_pos, 1.5 + fat_db_drop * 0.75, 1.15 * fat_pitch_drop, 65)
			speak(&"exert_heavy", 0.0)
		else:
			SoundManager.play_sfx_3d(&"whoosh_heavy" if is_heavy else &"whoosh_light", chest_pos, fat_db_drop, fat_pitch_drop, 65)
			if is_heavy or stam_fat >= 0.62:
				speak(&"exert_heavy", -1.2 if not is_heavy else 0.0)
			elif randf() < 0.78:
				speak(&"exert_light", 0.0)


func _on_body_part_damaged_visual(part: CombatEnums.BodyPart, integrity: float, max_integrity: float, impact_pos: Vector3) -> void:
	var integ_ratio: float = clampf(integrity / maxf(1.0, max_integrity), 0.0, 1.0)
	if stickman_animator != null:
		stickman_animator.set_body_part_integrity(part, integ_ratio)
	if humanoid_driver != null:
		var dmg_ratio: float = 1.0 - integ_ratio
		var mark_sev: float = clampf(0.42 + dmg_ratio * 0.58 + (0.14 if part == CombatEnums.BodyPart.HEAD else 0.0), 0.40, 1.0)
		humanoid_driver.record_wound_impact(part, impact_pos, mark_sev)
		humanoid_driver.set_body_part_wound_ratio(part, dmg_ratio)


func _on_pain_state_changed_visual(part: CombatEnums.BodyPart, pain_value: float, _category: CombatEnums.PainCategory, _overall_pain: float) -> void:
	if stickman_animator != null:
		stickman_animator.set_body_part_pain(part, pain_value / 100.0)


func _on_attack_landed(_target: Node3D, attack_data: AttackData, was_blocked: bool) -> void:
	if attack_data == null:
		return
	var is_heavy: bool = attack_data.attack_type == CombatEnums.AttackType.HEAVY or attack_data.is_ko_finisher
	if stickman_animator != null:
		stickman_animator.notify_strike_connected(was_blocked, is_heavy, attack_data.hitbox_socket)
	# Nudillos ensangrentados tras conectar puñetazos limpios a mano limpia
	if not was_blocked and humanoid_driver != null and attack_data.hitbox_socket in [&"hand_l", &"hand_r"]:
		humanoid_driver.record_knuckle_blood(attack_data.hitbox_socket == &"hand_r", 0.24 if is_heavy else 0.14)


func _apply_strike_impulse_to_nearby_corpses(attack_data: AttackData) -> void:
	if not is_inside_tree() or visual_root == null:
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var fwd: Vector3 = -visual_root.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var strike_origin: Vector3 = global_position + fwd * 0.72 + Vector3(0.0, 0.30, 0.0)
	var is_heavy: bool = attack_data.attack_type == CombatEnums.AttackType.HEAVY or attack_data.is_ko_finisher
	var imp_vec: Vector3 = (fwd + Vector3(0.0, 0.28, 0.0)).normalized() * (18.0 if is_heavy else 10.5)
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node == self or not (node is FighterBase):
			continue
		var other: FighterBase = node as FighterBase
		if other.combat_component != null and other.combat_component.is_alive():
			continue
		if other.humanoid_driver != null and other.humanoid_driver.is_ragdoll_active():
			if other.global_position.distance_squared_to(global_position) < 9.0:
				other.humanoid_driver.apply_external_corpse_impulse(strike_origin, imp_vec, 1.15)


func _on_parry_executed_visual(attacker: Node3D, _attack_data: AttackData) -> void:
	if stickman_animator == null or visual_root == null:
		return
	var from_right: bool = true
	if attacker != null and is_instance_valid(attacker):
		var local_att: Vector3 = visual_root.global_transform.basis.inverse() * (attacker.global_position - global_position)
		from_right = local_att.x >= 0.0
	stickman_animator.notify_parry_deflection(from_right)


func _update_head_look_at_target() -> void:
	if stickman_animator == null or visual_root == null or combat_component == null or not combat_component.is_alive():
		return
	var look_target: Node3D = null
	if actor_group == &"player":
		if threat_perception != null and threat_perception.primary_threat != null and is_instance_valid(threat_perception.primary_threat):
			look_target = threat_perception.primary_threat
		elif combat_component.soft_lock_target != null and is_instance_valid(combat_component.soft_lock_target):
			look_target = combat_component.soft_lock_target
	elif CombatDirector != null and CombatDirector.player_target != null and is_instance_valid(CombatDirector.player_target):
		if stickman_animator.get_combat_readiness() >= 0.20:
			look_target = CombatDirector.player_target

	if look_target == null:
		stickman_animator.set_look_at_angles(0.0, 0.0)
		return

	var to_t: Vector3 = (look_target.global_position + Vector3(0.0, 1.52, 0.0)) - (global_position + Vector3(0.0, 1.55, 0.0))
	if to_t.length_squared() < 0.04 or to_t.length() > 11.0:
		stickman_animator.set_look_at_angles(0.0, 0.0)
		return
	var local_dir: Vector3 = visual_root.global_transform.basis.inverse() * to_t.normalized()
	# Solo girar cabeza si el objetivo está dentro del arco visual frontal/lateral
	if local_dir.z > 0.15:
		stickman_animator.set_look_at_angles(0.0, 0.0)
		return
	var yaw_deg: float = clampf(rad_to_deg(atan2(-local_dir.x, maxf(0.1, -local_dir.z))), -22.0, 22.0)
	var pitch_deg: float = clampf(rad_to_deg(asin(clampf(local_dir.y, -0.78, 0.78))), -34.0, 26.0)
	stickman_animator.set_look_at_angles(yaw_deg, pitch_deg)
	stickman_animator.set_guard_aim_pitch(pitch_deg)


func _on_hit_received(_attacker: Node3D, attack_data: AttackData, hp_dmg: float, _st_dmg: float, was_blocked: bool) -> void:
	var hit_pos: Vector3 = global_position + Vector3(0.0, 1.32, 0.0)
	var voice_pos: Vector3 = global_position + Vector3(0.0, 1.56, 0.0)
	if was_blocked:
		_flash_color(Color(0.45, 0.85, 1.0, 1.0), 0.12)
		SoundManager.play_sfx_3d(&"hit_block", hit_pos, 0.0, 1.0, 55)
		if randf() < 0.45:
			speak(&"exert_light", -2.5)
	else:
		_flash_color(Color(1.0, 0.15, 0.15, 1.0), 0.16)
		var is_shove: bool = attack_data != null and attack_data.attack_id == &"npc_chest_shove"
		var is_ko: bool = (attack_data != null and attack_data.is_ko_finisher) or (combat_component != null and not combat_component.is_alive())
		var is_heavy: bool = (attack_data != null and attack_data.attack_type == CombatEnums.AttackType.HEAVY) or hp_dmg >= 18.0
		if is_shove:
			SoundManager.play_sfx_3d(&"shove_impact", hit_pos, 0.0, 1.0, 70)
			speak(&"pain_light", -1.5)
		elif is_ko:
			SoundManager.play_sfx_3d(&"hit_ko_finisher", hit_pos, 0.0, 1.0, 90)
			speak(&"pain_ko", 0.0)
		elif is_heavy:
			SoundManager.play_sfx_3d(&"hit_heavy", hit_pos, 0.0, 1.0, 60)
			speak(&"pain_heavy", 0.0)
			trigger_physical_hit_reaction([&"Spine", &"Chest"], 0.22)
		else:
			SoundManager.play_sfx_3d(&"hit_light", hit_pos, 0.0, 1.0, 55)
			if randf() < 0.82:
				speak(&"pain_light", 0.0)
		if actor_group != &"player" and combat_component != null and combat_component.current_hp < combat_component.max_hp * 0.45 and randf() < 0.30:
			voice.speak_later(&"line_hurt", randf_range(0.7, 1.1), _is_alive_and_standing)


func _on_physical_impact_applied(
	hit_zone: CombatEnums.HitZone,
	local_hit_dir: Vector3,
	connection_magnitude: float,
	was_blocked: bool,
	balance_ratio: float,
	loss_dir: CombatEnums.BalanceLossDirection
) -> void:
	if stickman_animator != null:
		if combat_component != null and combat_component.last_contact_impulse != Vector3.ZERO:
			stickman_animator.apply_contact_impulse(combat_component.last_contact_part, combat_component.last_contact_point, combat_component.last_contact_impulse, was_blocked)
		stickman_animator.apply_physical_impact(hit_zone, local_hit_dir, connection_magnitude, was_blocked, balance_ratio, loss_dir)


func _on_counter_choreography_phase(style: CombatEnums.CounterStyle, phase: int) -> void:
	if stickman_animator != null:
		stickman_animator.set_counter_choreography(style, phase)
	var pos: Vector3 = global_position + Vector3(0.0, 1.35, 0.0)
	if phase == 1:
		SoundManager.play_sfx_3d(&"hit_counter_lock", pos, 0.5, 1.0, 80)
		speak(&"exert_heavy", 0.0)
	elif phase == 2:
		SoundManager.play_sfx_3d(&"whoosh_heavy", pos, 0.5, 1.06, 70)
		speak(&"aggro_shove", -1.0)


func _on_grapple_victim_phase_changed(phase: int) -> void:
	if stickman_animator != null:
		stickman_animator.set_grapple_victim_phase(phase)
	if phase == 1:
		speak(&"pain_light", 0.0)


func _on_planted_stance_changed(active: bool, lean_vec: Vector2) -> void:
	if stickman_animator != null:
		stickman_animator.set_planted_head_movement(active, lean_vec)
	var lean_mag: float = lean_vec.length() if active else 0.0
	if active and lean_mag >= 0.45 and _prev_planted_lean_mag < 0.35:
		var pos: Vector3 = global_position + Vector3(0.0, 1.32, 0.0)
		SoundManager.play_sfx_3d(&"dodge_slip", pos, -1.0, 1.05, 180)
		speak(&"exert_light", -2.5)
	_prev_planted_lean_mag = lean_mag


func _on_surround_context_updated(context: Dictionary) -> void:
	if stickman_animator != null:
		stickman_animator.set_surround_guard_context(context)


func _on_vitals_updated(_current: float, _maximum: float) -> void:
	_sync_status_card_vitals()


func _sync_status_card_vitals() -> void:
	if combat_component == null:
		return
	if status_card != null:
		status_card.update_vitals(
			combat_component.current_hp,
			combat_component.max_hp,
			combat_component.current_stamina,
			combat_component.max_stamina,
			combat_component.current_structure,
			combat_component.max_structure
		)
	if stickman_animator != null:
		var hp_r: float = clampf(combat_component.current_hp / maxf(1.0, combat_component.max_hp), 0.0, 1.0)
		stickman_animator.set_vital_condition(
			combat_component.get_stamina_ratio(),
			combat_component.get_damage_status(),
			hp_r
		)


func _on_damage_status_changed(new_status: CombatEnums.DamageStatus) -> void:
	if status_card != null:
		status_card.update_damage_status(new_status)
	if stickman_animator != null and combat_component != null:
		var hp_r: float = clampf(combat_component.current_hp / maxf(1.0, combat_component.max_hp), 0.0, 1.0)
		stickman_animator.set_vital_condition(combat_component.get_stamina_ratio(), new_status, hp_r)


func _on_combat_state_changed(old_state: CombatEnums.CombatState, new_state: CombatEnums.CombatState) -> void:
	if humanoid_driver != null:
		if new_state not in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
			humanoid_driver.end_strike_reach(0.18)
		if new_state == CombatEnums.CombatState.KNOCKED_DOWN and old_state != new_state and combat_component != null:
			humanoid_driver.begin_living_fall(combat_component.take_knockback_velocity(), _last_hit_world_dir, _last_hit_impulse_strength, _last_hit_bone_suffix)
		elif old_state == CombatEnums.CombatState.KNOCKED_DOWN and new_state != CombatEnums.CombatState.DEAD and humanoid_driver.is_living_fall():
			humanoid_driver.end_living_fall(0.25)
	if stickman_animator != null:
		if new_state == CombatEnums.CombatState.KNOCKED_DOWN and combat_component != null:
			_knockdown_cue_stage = 0
			stickman_animator.set_knockdown_timing(combat_component.get_knockdown_remaining(), combat_component.get_knockdown_total())
		stickman_animator.set_combat_state(new_state)
		if old_state == CombatEnums.CombatState.KNOCKED_DOWN and new_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
			var recompose_dur: float = 0.62 if actor_group == &"player" else 1.22
			stickman_animator.notify_standup_recompose(recompose_dur)
			speak(&"exert_light", -3.2)

	match new_state:
		CombatEnums.CombatState.KNOCKED_DOWN:
			SoundManager.play_sfx_3d(&"wall_slam", global_position + Vector3(0.0, 0.25, 0.0), -5.5, 0.76, 140)
			speak(&"pain_heavy", -1.5)
		CombatEnums.CombatState.STRUCTURE_BROKEN:
			_apply_body_tint(Color(1.0, 0.85, 0.15, 1.0))
			speak(&"pain_heavy", 0.5)
		CombatEnums.CombatState.WALL_SLAMMED:
			_flash_color(Color(1.0, 0.3, 0.9, 1.0), 0.35)
			trigger_physical_hit_reaction([&"Spine", &"Head"], 0.35)
			SoundManager.play_sfx_3d(&"wall_slam", global_position + Vector3(0.0, 1.2, 0.0), 0.0, 1.0, 100)
			speak(&"pain_heavy", 0.5)
			if get_tree() != null and get_tree().current_scene != null and get_world_3d() != null:
				CombatComponent.spawn_blood_splatter_on_surface(get_tree().current_scene, get_world_3d(), global_position + Vector3(0.0, 1.25, 0.0), _last_hit_world_dir, true, false)
		CombatEnums.CombatState.COUNTER_WHIFF:
			SoundManager.play_sfx_3d(&"whoosh_light", global_position + Vector3(0.0, 1.3, 0.0), -1.0, 0.92, 100)
		CombatEnums.CombatState.GUARDING:
			_apply_body_tint(_base_tint.lightened(0.32))
		CombatEnums.CombatState.IDLE:
			if stickman_animator != null:
				stickman_animator.restore_base_tint()
			else:
				_apply_body_tint(_base_tint)


func _on_dodge_started(maneuver: CombatEnums.DodgeManeuver, is_perfect: bool, _attacker: Node3D) -> void:
	if stickman_animator != null:
		stickman_animator.set_dodge_maneuver(maneuver)
	var pos: Vector3 = global_position + Vector3(0.0, 1.25, 0.0)
	SoundManager.play_sfx_3d(&"dodge_slip", pos, 1.8 if is_perfect else 0.0, 1.08 if is_perfect else 1.0, 120)
	if randf() < 0.65:
		speak(&"exert_light", -2.0)


func _on_dodge_finished(_maneuver: CombatEnums.DodgeManeuver) -> void:
	if stickman_animator != null:
		stickman_animator.set_dodge_maneuver(CombatEnums.DodgeManeuver.NONE)


func _on_stance_changed(new_stance: CombatEnums.Stance) -> void:
	if stickman_animator != null:
		stickman_animator.set_stance(new_stance)


func _on_weapon_equipped(_weapon_name: String, _moveset: MovesetResource, _durability: int) -> void:
	if humanoid_driver != null:
		humanoid_driver.set_weapon_visible(true)
	if stickman_animator != null:
		stickman_animator.set_weapon_visible(true)
	if _weapon_visual != null:
		_weapon_visual.visible = true


func _on_weapon_broken(_weapon_name: String) -> void:
	if humanoid_driver != null:
		humanoid_driver.set_weapon_visible(false)
	if stickman_animator != null:
		stickman_animator.set_weapon_visible(false)
	if _weapon_visual != null:
		_weapon_visual.visible = false


func _on_fighter_died(_victim: Node3D) -> void:
	speak(&"pain_ko", 0.0)
	if actor_group != &"player":
		var winner: FighterBase = get_tree().get_first_node_in_group("player") as FighterBase
		if winner != null and winner.voice != null and randf() < 0.25 and winner.global_position.distance_to(global_position) < 4.0:
			winner.voice.speak_later(&"line_player", 0.7, winner._is_alive_and_standing)
	trigger_physical_hit_reaction([], 0.0)
	collision_layer = 0
	collision_mask = 1
	velocity = Vector3.ZERO
	if stickman_animator != null:
		stickman_animator.set_combat_state(CombatEnums.CombatState.DEAD)
	if get_tree() != null and get_tree().current_scene != null and get_world_3d() != null:
		var ko_pool_pos: Vector3 = global_position + _last_hit_world_dir * 0.45 + Vector3(0.0, 0.55, 0.0)
		CombatComponent.spawn_blood_splatter_on_surface(get_tree().current_scene, get_world_3d(), ko_pool_pos, _last_hit_world_dir, true, true, randf_range(0.82, 1.15))
	if humanoid_driver != null:
		humanoid_driver.set_weapon_visible(false)
		humanoid_driver.record_wound_impact(CombatEnums.BodyPart.HEAD, global_position + Vector3(0.0, 1.52, 0.0), 1.0)
		humanoid_driver.activate_ragdoll_physics(_last_hit_world_dir, _last_hit_impulse_strength, _last_hit_bone_suffix)
	elif stickman_animator == null and visual_root != null:
		var tween: Tween = create_tween()
		tween.tween_property(visual_root, "rotation:x", -PI * 0.48, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.parallel().tween_property(visual_root, "position:y", -0.55, 0.28)
