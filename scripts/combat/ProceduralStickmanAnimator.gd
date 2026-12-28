class_name ProceduralStickmanAnimator
extends Node3D

signal footstep_planted(is_left: bool, intensity: float)
## Rig biomecánico articulado de 19 joints con física Spring-Damper para personaje de palitos 3D.
## Características:
## - Silueta anatómica legible (pelvis, cintura, caja torácica ahusada, clavículas, vendajes y guantes con pulgar).
## - 6 animaciones orgánicas de reposo fuera de combate (`IDLE_WEIGHT_SHIFT`, `IDLE_NECK_CRACK`,
##   `IDLE_LOOK_AROUND`, `IDLE_SHOULDER_ROLL`, `IDLE_KNUCKLE_CHECK`, `IDLE_DEEP_BREATH`).
## - Transición orgánica de alerta (`combat_readiness 0 -> 1`): al detectar amenaza cercana sube la guardia,
##   baja el centro de gravedad y activa el ritmo y juego de pies de boxeador real.
## - Continuidad de pose y cadena cinética real: cada golpe nace desde la postura, altura e inercia
##   en la que se encuentra el cuerpo en ese instante (pie -> pelvis -> cintura -> pecho -> clavícula -> brazo -> pronación).

@export_group("Stickman Proportions")
@export var limb_thickness: float = 0.042
@export var torso_thickness: float = 0.068
@export var joint_radius: float = 0.050
@export var fist_radius: float = 0.094
@export var head_radius: float = 0.138

@export_group("Visual Colors")
@export var body_color: Color = Color(0.2, 0.52, 0.96, 1.0)
@export var joint_color: Color = Color(0.11, 0.13, 0.17, 1.0)
@export var wrap_color: Color = Color(0.92, 0.93, 0.96, 1.0)
@export var glove_color: Color = Color(0.95, 0.85, 0.25, 1.0)
@export var active_fist_glow: Color = Color(1.0, 0.88, 0.28, 1.0)

## 19 articulaciones reales del esqueleto procedural
var pelvis: Node3D = null
var waist: Node3D = null
var chest: Node3D = null
var neck: Node3D = null
var head: Node3D = null

var clavicle_l: Node3D = null
var shoulder_l: Node3D = null
var elbow_l: Node3D = null
var wrist_l: Node3D = null

var clavicle_r: Node3D = null
var shoulder_r: Node3D = null
var elbow_r: Node3D = null
var wrist_r: Node3D = null

var hip_l: Node3D = null
var knee_l: Node3D = null
var ankle_l: Node3D = null

var hip_r: Node3D = null
var knee_r: Node3D = null
var ankle_r: Node3D = null

var weapon_visual: Node3D = null

var _body_mat: StandardMaterial3D = null
var _jacket_mat: StandardMaterial3D = null
var _shirt_mat: StandardMaterial3D = null
var _pants_mat: StandardMaterial3D = null
var _skin_mat: StandardMaterial3D = null
var _hair_mat: StandardMaterial3D = null
var _shoe_mat: StandardMaterial3D = null
var _joint_mat: StandardMaterial3D = null
var _wrap_mat: StandardMaterial3D = null
var _glove_l_mat: StandardMaterial3D = null
var _glove_r_mat: StandardMaterial3D = null
var _base_body_color: Color = Color(0.16, 0.24, 0.38, 1.0)
var _base_glove_color: Color = Color(0.86, 0.72, 0.60, 1.0)
var _hair_mesh: MeshInstance3D = null
var _beanie_mesh: MeshInstance3D = null
var _hood_mesh: Node3D = null
var _procedural_meshes_hidden: bool = false

## Resortes físicos amortiguados (Spring-Damper) por articulación
var _springs: Dictionary = {}
var _dynamics: BodyImpactDynamics = BodyImpactDynamics.new()
var _contact_impulse_pending: bool = false
var _pelvis_pos_vel: Vector3 = Vector3.ZERO

var _built: bool = false
var _time: float = 0.0
var _step_phase: float = 0.0
var _arm_phase_prev: float = 0.0
var _step_phase_rate: float = 0.0 # rad/s, suavizada
var _prev_step_u_l: float = 0.0
var _prev_step_u_r: float = 0.5
var _brake_recoil: float = 0.0
var _prev_planar_speed: float = 0.0
var _local_velocity: Vector3 = Vector3.ZERO
var _smoothed_local_vel: Vector3 = Vector3.ZERO
var _prev_local_vel: Vector3 = Vector3.ZERO
var _local_accel: Vector3 = Vector3.ZERO
var _angular_vel_y: float = 0.0
var _smoothed_angular_vel: float = 0.0
var _max_move_speed: float = 4.6

## Física inercial secundaria de brazos (adelanto/atraso/apertura real según velocidad, giro y frenada)
## x = avance/retroceso hombro (deg), y = apertura/cierre lateral (deg), z = extensión/flexión codo (deg)
var _arm_inertia_l: Vector3 = Vector3.ZERO
var _arm_inertia_r: Vector3 = Vector3.ZERO
var _arm_inertia_vel_l: Vector3 = Vector3.ZERO
var _arm_inertia_vel_r: Vector3 = Vector3.ZERO

## Contexto espacial 360° de enemigos cercanos para variar la guardia y cubrir flancos
var _guard_formation: CombatEnums.GuardFormation = CombatEnums.GuardFormation.RELAXED
var _surround_intensity: float = 0.0
var _target_surround_intensity: float = 0.0
var _flank_left_w: float = 0.0
var _flank_right_w: float = 0.0
var _flank_back_w: float = 0.0
var _guard_bias_x: float = 0.0
var _target_flank_left: float = 0.0
var _target_flank_right: float = 0.0
var _target_flank_back: float = 0.0
var _target_guard_bias_x: float = 0.0
var _nearest_enemy_dist: float = 99.0
var _nearby_enemy_count: int = 0

## Estado de alerta, sigilo y conversación NPC
var _combat_readiness: float = 0.0
var _target_readiness: float = 0.0
var _aggression_intensity: float = 0.0
var _target_aggression: float = 0.0
var _is_stealth_mode: bool = false
var _is_sprinting: bool = false
var _has_weapon: bool = false
var _is_conversing: bool = false
var _is_suspicious: bool = false
var _talk_offset: float = 0.0

## Gestor de 6 movimientos orgánicos de reposo (fuera de combate)
var _idle_gesture_id: int = -1
var _idle_gesture_elapsed: float = 0.0
var _idle_gesture_duration: float = 1.6
var _idle_next_gesture_timer: float = 1.8
var _last_idle_gesture_id: int = -1

## Gestor de micro-amagues orgánicos de boxeador real en guardia
var _boxer_feint_id: int = -1
var _boxer_feint_elapsed: float = 0.0
var _boxer_feint_duration: float = 0.75
var _boxer_next_feint_timer: float = 1.4

## Estado de combate y continuidad de pose en golpes
var _combat_state: CombatEnums.CombatState = CombatEnums.CombatState.IDLE
var _current_stance: CombatEnums.Stance = CombatEnums.Stance.STANDING
var _active_dodge: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.NONE
var _active_attack_state: StringName = &""
var _active_attack_socket: StringName = &"hand_r"
var _active_attack_is_raw_ko: bool = false
var _active_attack_is_combo_ko: bool = false
var _attack_phase: CombatEnums.CombatState = CombatEnums.CombatState.IDLE
var _phase_elapsed: float = 0.0
var _phase_duration: float = 0.16
## Pose real capturada al instante de lanzar o cambiar fase de un golpe (continuidad desde el punto actual)
var _launch_pose: Dictionary = {}
var _launch_vel_local: Vector3 = Vector3.ZERO

var _counter_style: CombatEnums.CounterStyle = CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS
var _counter_phase: int = 0
var _counter_phase_elapsed: float = 0.0
var _grapple_victim_phase: int = 0
var _grapple_victim_elapsed: float = 0.0
var _is_planted_stance: bool = false
var _planted_lean: Vector2 = Vector2.ZERO
var _stamina_ratio: float = 1.0
var _hp_ratio: float = 1.0
var _damage_status: CombatEnums.DamageStatus = CombatEnums.DamageStatus.INTACT
var _part_integrity: Dictionary = {
	CombatEnums.BodyPart.HEAD: 1.0,
	CombatEnums.BodyPart.TORSO: 1.0,
	CombatEnums.BodyPart.BACK: 1.0,
	CombatEnums.BodyPart.LEFT_ARM: 1.0,
	CombatEnums.BodyPart.RIGHT_ARM: 1.0,
	CombatEnums.BodyPart.LEGS: 1.0,
}
var _part_pain: Dictionary = {
	CombatEnums.BodyPart.HEAD: 0.0,
	CombatEnums.BodyPart.TORSO: 0.0,
	CombatEnums.BodyPart.BACK: 0.0,
	CombatEnums.BodyPart.LEFT_ARM: 0.0,
	CombatEnums.BodyPart.RIGHT_ARM: 0.0,
	CombatEnums.BodyPart.LEGS: 0.0,
}

## Cross-fade continuo entre estados, curvas de esquive, retroceso de contacto, desvío de parry y mirada al rival
var _state_blend_from: Dictionary = {}
var _state_blend_elapsed: float = 1.0
var _state_blend_duration: float = 0.0
var _dodge_elapsed: float = 0.0
var _dodge_duration: float = 0.34
var _combat_dash_active: bool = false
var _combat_dash_local_dir: Vector2 = Vector2.ZERO
var _combat_dash_progress: float = 0.0
## Entrada rítmica haciendo slips (Peek-a-Boo) al acortar distancia hacia un rival lejano
var _slip_approach_active: bool = false
var _slip_approach_wave: float = 0.0
var _slip_approach_weight: float = 0.0
var _parry_snap_timer: float = 0.0
var _parry_snap_side: float = 1.0
var _strike_connected_this_swing: bool = false
var _strike_contact_recoil: float = 0.0
var _takedown_step_idx: int = -1
var _look_target_yaw_deg: float = 0.0
var _look_target_pitch_deg: float = 0.0
var _look_cur_yaw_deg: float = 0.0
var _look_cur_pitch_deg: float = 0.0
var _takedown_elapsed: float = 0.0
var _knockdown_elapsed: float = 0.0
var _knockdown_remaining: float = 0.0
var _knockdown_total: float = 2.65
var _knockdown_timing_synced: bool = false
var _getup_plant_side: float = 1.0 # -1 = planta pie izq primero, +1 = planta pie der primero
var _standup_recompose_elapsed: float = 99.0
var _standup_recompose_duration: float = 0.0
var _impact_stun_bias: Vector3 = Vector3.ZERO
var _impact_stun_decay: float = 0.0
var _impact_loss_dir: CombatEnums.BalanceLossDirection = CombatEnums.BalanceLossDirection.BACK
var _impact_balance_ratio: float = 1.0
var _confrontation_mode: int = 0 # 0=none, 1=threatening/pointing, 2=shove_ready
## Apoyo y empuje físico de puertas con el brazo/palma abierta (sin pulsar tecla)
var _door_push_target_weight: float = 0.0
var _door_push_weight: float = 0.0
var _door_push_side: float = 1.0 # -1 = brazo izq, +1 = brazo der
var _door_push_effort: float = 0.0
## Apoyo orgánico fuera de combate contra paredes y objetos por proximidad (1 mano más cercana o 2 manos de frente)
var _env_brace_target_l: float = 0.0
var _env_brace_target_r: float = 0.0
var _env_brace_weight_l: float = 0.0
var _env_brace_weight_r: float = 0.0
var _env_brace_local_l: Vector3 = Vector3.ZERO
var _env_brace_local_r: Vector3 = Vector3.ZERO
var _env_brace_top_l: bool = false
var _env_brace_top_r: bool = false
var _env_brace_dir_local: Vector3 = Vector3.ZERO
## Interacción física con armas y objetos del entorno (agacharse a recoger, patear del suelo, lanzar con una mano)
var _env_action_type: StringName = &""
var _env_action_elapsed: float = 0.0
var _env_action_duration: float = 0.28
## Mano que lleva sujetado un objeto pequeño (-1 = izq, 0 = ninguna, 1 = der)
var _held_prop_hand_side: int = 0
## Cinemática viva de locomoción real (empuje de arranque, giro en el sitio con pasos, vuelo y compresión de aterrizaje)
var _start_push_weight: float = 0.0
var _turn_step_weight: float = 0.0
var _turn_step_dir: float = 0.0
var _is_airborne: bool = false
var _airborne_vel_y: float = 0.0
var _landing_squash: float = 0.0
## Personalidad procedural única por luchador (estilo GTA 6: ningún NPC camina o espera igual a otro)
var _persona_seed: float = 0.0
var _persona_stride_bias: float = 1.0
var _persona_slouch_deg: float = 0.0
## Contexto ambiental continuo (paredes 360°, pendientes/escaleras, shoulder-dip en multitudes y reflejo ante golpes)
var _env_wall_l: float = 0.0
var _env_wall_r: float = 0.0
var _env_wall_f: float = 0.0
var _env_wall_b: float = 0.0
var _env_slope_pitch: float = 0.0
var _env_slope_roll: float = 0.0
var _env_crowd_side: float = 0.0
var _env_crowd_w: float = 0.0
var _env_flinch_w: float = 0.0
var _env_flinch_side: float = 0.0
## Temporizador de reacción Euphoria multi-fase tras recibir un impacto
var _stun_elapsed: float = 0.0
var _impact_hit_zone: CombatEnums.HitZone = CombatEnums.HitZone.HEAD
## Foot-IK real por escalón + inclinación vertical de golpes y guardia en desnivel (escaleras)
var _foot_step_l_y: float = 0.0
var _foot_step_r_y: float = 0.0
var _on_stair_steps: bool = false
var _stair_flat_w: float = 0.0
## Base de golpeo: 1 = pie adelantado clavado, pierna trasera empujando y tronco detrás del puño
var _strike_lunge_w: float = 0.0
var _strike_aim_pitch_deg: float = 0.0
var _guard_aim_pitch_deg: float = 0.0

## Locomoción procedural con pies plantados en el mundo + IK analítico de 2 huesos (cero patinaje real)
const LEG_THIGH_LEN: float = 0.43
const LEG_SHIN_LEN: float = 0.43
const FOOT_ANKLE_H: float = 0.02
const FOOT_HEEL_OFF: Vector3 = Vector3(0.0, -0.02, 0.055)
const FOOT_BALL_OFF: Vector3 = Vector3(0.0, -0.02, -0.125)
const LEG_IK_KEYS: Array[StringName] = [&"hip_l", &"knee_l", &"ankle_l", &"hip_r", &"knee_r", &"ankle_r"]
var _leg_ik_weight: float = 0.0
var _feet_ready: bool = false
var _ft_planted: Array[bool] = [true, true]
var _ft_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _ft_yaw: Array[float] = [0.0, 0.0]
var _ft_from: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _ft_from_yaw: Array[float] = [0.0, 0.0]
var _ft_target: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _ft_target_yaw: Array[float] = [0.0, 0.0]
var _ft_t: Array[float] = [1.0, 1.0]
var _ft_dur: Array[float] = [0.3, 0.3]
var _ft_lift: Array[float] = [0.08, 0.08]
var _ft_cyclic_swing: Array[bool] = [false, false]
var _ft_stance_time: Array[float] = [0.0, 0.0]
var _ft_pitch: Array[float] = [0.0, 0.0]
var _ik_pelvis_offset: float = 0.0
var _ik_pelvis_applied: float = 0.0
var _ft_reach_deficit: Array[float] = [0.0, 0.0]
var _gait_pelvis_bob: float = 0.0
var _authored_pelvis_y: float = 0.9
var _gait_run_w: float = 0.0
var _gait_duty: float = 0.62
var _gait_cycle_t: float = 1.0
var _gait_stride_len: float = 1.56
var _gait_cyclic: bool = false
var _gait_cyc_blend: float = 0.0
var _gait_stealth_w: float = 0.0
var _gait_sprint_w: float = 0.0
var _idle_step_cooldown: float = 0.0
var _leg_prev_rot: Dictionary = {}
var _prev_target_rot: Dictionary = {}


func _ready() -> void:
	_persona_seed = randf() * TAU
	_persona_stride_bias = randf_range(0.92, 1.08)
	_persona_slouch_deg = randf_range(-2.2, 2.8)
	ensure_rig_built()


func ensure_rig_built() -> void:
	if _built:
		return
	_built = true
	_base_body_color = body_color
	_base_glove_color = glove_color
	_create_materials()
	_build_stickman_hierarchy()
	_register_joint_springs()
	_idle_next_gesture_timer = randf_range(1.2, 2.6)
	_boxer_next_feint_timer = randf_range(0.9, 2.0)


func apply_character_palette(primary_color: Color, is_player: bool) -> void:
	var preset: CombatEnums.CharacterVisualPreset = CombatEnums.CharacterVisualPreset.PROTAGONIST if is_player else CombatEnums.CharacterVisualPreset.NPC_BRAWLER
	apply_character_preset(preset, primary_color)


func apply_character_preset(preset: CombatEnums.CharacterVisualPreset, accent_color: Color) -> void:
	ensure_rig_built()
	match preset:
		CombatEnums.CharacterVisualPreset.PROTAGONIST:
			_base_body_color = Color(0.11, 0.13, 0.11, 1.0) # Chaqueta urbana oscura con capucha bajo lluvia
			_shirt_mat.albedo_color = Color(0.15, 0.16, 0.18, 1.0)
			_pants_mat.albedo_color = Color(0.08, 0.10, 0.13, 1.0)
			_skin_mat.albedo_color = Color(0.84, 0.68, 0.56, 1.0)
			_hair_mat.albedo_color = Color(0.10, 0.09, 0.08, 1.0)
			_shoe_mat.albedo_color = Color(0.12, 0.12, 0.14, 1.0)
			_base_glove_color = Color(0.82, 0.78, 0.72, 1.0) # Nudillos vendados
			if _hair_mesh != null: _hair_mesh.visible = false
			if _beanie_mesh != null: _beanie_mesh.visible = false
			if _hood_mesh != null: _hood_mesh.visible = true
		CombatEnums.CharacterVisualPreset.NPC_RUSHER:
			_base_body_color = Color(0.24, 0.19, 0.13, 1.0) # Chaqueta marrón gastada urbana
			_shirt_mat.albedo_color = Color(0.14, 0.14, 0.16, 1.0)
			_pants_mat.albedo_color = Color(0.11, 0.13, 0.16, 1.0)
			_skin_mat.albedo_color = Color(0.78, 0.61, 0.48, 1.0)
			_hair_mat.albedo_color = Color(0.12, 0.11, 0.10, 1.0)
			_shoe_mat.albedo_color = Color(0.14, 0.14, 0.16, 1.0)
			_base_glove_color = Color(0.78, 0.61, 0.48, 1.0)
			if _hair_mesh != null: _hair_mesh.visible = true
			if _beanie_mesh != null: _beanie_mesh.visible = false
			if _hood_mesh != null: _hood_mesh.visible = false
		CombatEnums.CharacterVisualPreset.NPC_HEAVY:
			_base_body_color = Color(0.17, 0.19, 0.14, 1.0) # Parka verde oliva oscura con capucha
			_shirt_mat.albedo_color = Color(0.10, 0.11, 0.12, 1.0)
			_pants_mat.albedo_color = Color(0.09, 0.10, 0.12, 1.0)
			_skin_mat.albedo_color = Color(0.74, 0.58, 0.46, 1.0)
			_hair_mat.albedo_color = Color(0.15, 0.13, 0.12, 1.0)
			_shoe_mat.albedo_color = Color(0.09, 0.09, 0.10, 1.0)
			_base_glove_color = Color(0.18, 0.16, 0.15, 1.0)
			if _hair_mesh != null: _hair_mesh.visible = false
			if _beanie_mesh != null: _beanie_mesh.visible = false
			if _hood_mesh != null: _hood_mesh.visible = true
		_:
			# NPC_BRAWLER callejero (chaqueta cuero desgastado)
			_base_body_color = Color(0.22, 0.16, 0.12, 1.0).lerp(accent_color.darkened(0.58), 0.35)
			_shirt_mat.albedo_color = Color(0.18, 0.19, 0.20, 1.0)
			_pants_mat.albedo_color = Color(0.12, 0.14, 0.18, 1.0)
			_skin_mat.albedo_color = Color(0.82, 0.66, 0.54, 1.0)
			_hair_mat.albedo_color = Color(0.15, 0.13, 0.11, 1.0)
			_shoe_mat.albedo_color = Color(0.14, 0.13, 0.12, 1.0)
			_base_glove_color = Color(0.80, 0.64, 0.52, 1.0)
			if _hair_mesh != null: _hair_mesh.visible = true
			if _beanie_mesh != null: _beanie_mesh.visible = false
			if _hood_mesh != null: _hood_mesh.visible = false

	# Si hay un modelo humanoide 3D activo (`HumanoidSkeletonDriver`), jamás reactivar mallas placeholder (pelo/capucha)
	if _procedural_meshes_hidden:
		if _hair_mesh != null:
			_hair_mesh.visible = false
		if _beanie_mesh != null:
			_beanie_mesh.visible = false
		if _hood_mesh != null:
			_hood_mesh.visible = false

	if _body_mat != null:
		_body_mat.albedo_color = _base_body_color
	if _jacket_mat != null:
		_jacket_mat.albedo_color = _base_body_color
	if _glove_l_mat != null:
		_glove_l_mat.albedo_color = _base_glove_color
	if _glove_r_mat != null:
		_glove_r_mat.albedo_color = _base_glove_color


func set_body_tint_override(color: Color) -> void:
	if _jacket_mat != null:
		_jacket_mat.albedo_color = color
	elif _body_mat != null:
		_body_mat.albedo_color = color


func restore_base_tint() -> void:
	if _jacket_mat != null:
		_jacket_mat.albedo_color = _base_body_color
	if _body_mat != null:
		_body_mat.albedo_color = _base_body_color


## 1 sobre escalones reales (huella horizontal), 0 en suelo o rampa lisa (la suela sigue la pendiente).
func get_stair_flat_weight() -> float:
	return _stair_flat_w


func set_stealth_mode(enabled: bool) -> void:
	_is_stealth_mode = enabled


func set_sprinting(enabled: bool) -> void:
	_is_sprinting = enabled


func set_combat_dash_pose(active: bool, local_dir_2d: Vector2, progress: float) -> void:
	if active != _combat_dash_active:
		_begin_state_crossfade(0.06 if active else 0.11)
	_combat_dash_active = active
	_combat_dash_local_dir = local_dir_2d
	_combat_dash_progress = clampf(progress, 0.0, 1.0)


func is_combat_dash_active() -> bool:
	return _combat_dash_active


func set_slip_approach_state(active: bool, slip_wave: float) -> void:
	_slip_approach_active = active
	_slip_approach_wave = clampf(slip_wave, -1.0, 1.0)


func set_look_at_angles(yaw_deg: float, pitch_deg: float = 0.0) -> void:
	_look_target_yaw_deg = clampf(yaw_deg, -24.0, 24.0)
	_look_target_pitch_deg = clampf(pitch_deg, -28.0, 22.0)


func set_foot_step_ik(left_dy: float, right_dy: float, on_steps: bool) -> void:
	_foot_step_l_y = clampf(left_dy, -0.34, 0.36)
	_foot_step_r_y = clampf(right_dy, -0.34, 0.36)
	_on_stair_steps = on_steps


func set_strike_aim_pitch(pitch_deg: float) -> void:
	_strike_aim_pitch_deg = clampf(pitch_deg, -52.0, 38.0)


func set_guard_aim_pitch(pitch_deg: float) -> void:
	_guard_aim_pitch_deg = clampf(pitch_deg, -34.0, 24.0)


## Inyecta resistencia táctil real en el brazo y torso del atacante al conectar un golpe contra cuerpo o guardia.
func notify_strike_connected(was_blocked: bool, is_heavy: bool, socket_name: StringName = &"hand_r") -> void:
	if not _built:
		return
	_strike_connected_this_swing = true
	_strike_contact_recoil = 1.0 if was_blocked else (0.72 if is_heavy else 0.45)

	var is_kick: bool = socket_name == &"foot_l" or socket_name == &"foot_r"
	if is_kick:
		var k_key: StringName = &"knee_l" if socket_name == &"foot_l" else &"knee_r"
		var h_key: StringName = &"hip_l" if socket_name == &"foot_l" else &"hip_r"
		var recoil_k: float = 5.2 if was_blocked else 3.4
		_add_joint_impulse(k_key, Vector3(-recoil_k, 0.0, 0.0))
		_add_joint_impulse(h_key, Vector3(-recoil_k * 0.45, 0.0, 0.0))
		_pelvis_pos_vel += Vector3(0.0, -0.14, 0.36 if was_blocked else 0.22)
		return

	var is_right: bool = socket_name == &"hand_r" or socket_name == &"weapon_socket"
	var sgn: float = 1.0 if is_right else -1.0
	var sh_k: StringName = &"shoulder_r" if is_right else &"shoulder_l"
	var el_k: StringName = &"elbow_r" if is_right else &"elbow_l"
	var wr_k: StringName = &"wrist_r" if is_right else &"wrist_l"
	var cl_k: StringName = &"clavicle_r" if is_right else &"clavicle_l"

	if was_blocked:
		# Choque firme contra antebrazos/guardia: rebote claro de muñeca y codo con absorción de hombro
		var bounce: float = 6.8 if is_heavy else 4.8
		_add_joint_impulse(wr_k, Vector3(-bounce * 0.85, -sgn * bounce * 0.5, 0.0))
		_add_joint_impulse(el_k, Vector3(bounce * 1.15, 0.0, 0.0))
		_add_joint_impulse(sh_k, Vector3(-bounce * 0.65, -sgn * bounce * 0.35, sgn * bounce * 0.25))
		_add_joint_impulse(&"chest", Vector3(bounce * 0.32, -sgn * bounce * 0.35, 0.0))
		_pelvis_pos_vel += Vector3(-sgn * 0.16, -0.10, 0.42)
	else:
		# Conexión limpia contra carne/hueso: micro-compresión elástica y asentamiento del peso al frente
		var drive: float = 4.6 if is_heavy else 3.0
		_add_joint_impulse(el_k, Vector3(drive * 0.55, 0.0, 0.0))
		_add_joint_impulse(cl_k, Vector3(-drive * 0.25, sgn * drive * 0.42, 0.0))
		_add_joint_impulse(&"chest", Vector3(-drive * 0.32, sgn * drive * 0.36, 0.0))
		_add_joint_impulse(&"waist", Vector3(-drive * 0.20, sgn * drive * 0.22, 0.0))
		_pelvis_pos_vel += Vector3(0.0, -0.18 if is_heavy else -0.10, -0.14)


## Latigazo limpio de desvío de antebrazo cuando el luchador (jugador o Jefe) ejecuta un Parry Perfecto.
func notify_parry_deflection(attacker_from_right: bool = true) -> void:
	if not _built:
		return
	_parry_snap_timer = 0.24
	_parry_snap_side = 1.0 if attacker_from_right else -1.0
	var sgn: float = _parry_snap_side
	_begin_state_crossfade(0.08)
	_add_joint_impulse(&"waist", Vector3(-2.5, -sgn * 5.8, -sgn * 2.8))
	_add_joint_impulse(&"chest", Vector3(-3.0, -sgn * 7.6, -sgn * 3.4))
	_add_joint_impulse(&"clavicle_l" if sgn > 0.0 else &"clavicle_r", Vector3(0.0, sgn * 6.5, -sgn * 3.0))
	_add_joint_impulse(&"shoulder_l" if sgn > 0.0 else &"shoulder_r", Vector3(6.2, sgn * 8.4, sgn * 4.5))
	_add_joint_impulse(&"elbow_l" if sgn > 0.0 else &"elbow_r", Vector3(-5.5, 0.0, 0.0))
	_pelvis_pos_vel += Vector3(-sgn * 0.24, -0.16, 0.14)


func set_environment_motion_context(
	wall_l: float,
	wall_r: float,
	wall_f: float,
	wall_b: float,
	slope_pitch: float,
	slope_roll: float,
	crowd_side: float,
	crowd_w: float,
	flinch_w: float,
	flinch_side: float
) -> void:
	var sm: float = 0.28
	_env_wall_l = lerpf(_env_wall_l, clampf(wall_l, 0.0, 1.0), sm)
	_env_wall_r = lerpf(_env_wall_r, clampf(wall_r, 0.0, 1.0), sm)
	_env_wall_f = lerpf(_env_wall_f, clampf(wall_f, 0.0, 1.0), sm)
	_env_wall_b = lerpf(_env_wall_b, clampf(wall_b, 0.0, 1.0), sm)
	_env_slope_pitch = lerpf(_env_slope_pitch, clampf(slope_pitch, -0.65, 0.65), 0.24)
	_env_slope_roll = lerpf(_env_slope_roll, clampf(slope_roll, -0.50, 0.50), 0.24)
	_env_crowd_side = crowd_side
	_env_crowd_w = lerpf(_env_crowd_w, clampf(crowd_w, 0.0, 1.0), 0.25)
	_env_flinch_w = lerpf(_env_flinch_w, clampf(flinch_w, 0.0, 1.0), 0.35)
	_env_flinch_side = lerpf(_env_flinch_side, clampf(flinch_side, -1.0, 1.0), 0.32)


func set_door_push_pose(weight: float, arm_side: float, push_effort: float) -> void:
	_door_push_target_weight = clampf(weight, 0.0, 1.0)
	if weight > 0.08:
		_door_push_side = -1.0 if arm_side < 0.0 else 1.0
	_door_push_effort = clampf(push_effort, 0.0, 1.0)


func set_env_hand_brace(
	left_w: float,
	right_w: float,
	left_local_pos: Vector3,
	right_local_pos: Vector3,
	left_is_top: bool,
	right_is_top: bool,
	surface_dir_local: Vector3
) -> void:
	_env_brace_target_l = clampf(left_w, 0.0, 1.0)
	_env_brace_target_r = clampf(right_w, 0.0, 1.0)
	if left_w > 0.02:
		_env_brace_local_l = left_local_pos
		_env_brace_top_l = left_is_top
	if right_w > 0.02:
		_env_brace_local_r = right_local_pos
		_env_brace_top_r = right_is_top
	if left_w > 0.02 or right_w > 0.02:
		_env_brace_dir_local = surface_dir_local


func get_env_brace_weight(is_left: bool) -> float:
	return _env_brace_weight_l if is_left else _env_brace_weight_r


func get_wounded_weight() -> float:
	return _get_wounded_loco_weight()


func has_weapon_equipped() -> bool:
	return _has_weapon


func is_sprinting_active() -> bool:
	return _is_sprinting


func play_env_interaction(action_type: StringName, duration: float = 0.28) -> void:
	_env_action_type = action_type
	_env_action_elapsed = 0.0
	_env_action_duration = maxf(0.16, duration)
	_begin_state_crossfade(0.06)


func set_held_prop_hand(hand_side: int) -> void:
	_held_prop_hand_side = clampi(hand_side, -1, 1)


func get_door_push_weight() -> float:
	return _door_push_weight


func get_door_push_side() -> float:
	return _door_push_side


## Devuelve el nivel deseado de cierre de puño (0 = palma abierta, 0.18 = relajado natural, 1.0 = puño cerrado firme)
## para cada mano de forma independiente según combate, golpe activo, puertas, llaves o caída.
func get_hand_grip_target(is_left: bool) -> float:
	# Al empujar una puerta con esta mano: abrir palma completamente plana
	if _door_push_weight > 0.12:
		var push_is_left: bool = _door_push_side < 0.0
		if push_is_left == is_left:
			return lerpf(0.18, 0.0, _door_push_weight)
	# Al apoyar la mano contra una pared u objeto fuera de combate: abrir palma plana y orgánica
	var brace_w: float = _env_brace_weight_l if is_left else _env_brace_weight_r
	if brace_w > 0.14 and _combat_readiness < 0.44 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		return lerpf(0.16, 0.02, brace_w)
	# Interacción física con armas/objetos (abrir mano al bajar -> cerrar al sujetar; abrir al soltar tiro o apoyar en parkour)
	if _env_action_type != &"":
		var eu: float = clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0)
		if (_env_action_type == &"pickup_ground" or _env_action_type == &"pickup_mid") and not is_left:
			return 0.12 if eu < 0.48 else 0.96
		if (_env_action_type == &"prop_throw_r" and not is_left) or (_env_action_type == &"prop_throw_l" and is_left):
			return 0.92 if eu < 0.62 else 0.05
		if _env_action_type == &"parkour_kong_vault" or _env_action_type == &"parkour_back_vault" or _env_action_type == &"env_obstacle_bump":
			return 0.04 if eu < 0.78 else 0.72
		if (_env_action_type == &"parkour_speed_vault_r" or _env_action_type == &"parkour_side_slide_r") and not is_left:
			return 0.04 if eu < 0.75 else 0.72
		if (_env_action_type == &"parkour_speed_vault_l" or _env_action_type == &"parkour_side_slide_l") and is_left:
			return 0.04 if eu < 0.75 else 0.72
		if _env_action_type == &"parkour_combat_roll":
			return 0.18 if eu < 0.75 else 0.85
		if _env_action_type in [&"parkour_mantle_low", &"parkour_mantle_high", &"parkour_cornice_climb"]:
			if eu < 0.14:
				return 0.08 # Dedos abiertos alcanzando el borde de la cornisa
			if eu < 0.68:
				return 0.94 # Agarre firme enganchando los dedos sobre la cornisa durante la dominada
			return lerpf(0.14, lerpf(0.18, 0.88, _combat_readiness), smoothstep(0.68, 1.0, eu))
	# Si lleva un objeto pequeño agarrado en esta mano: dedos cerrados sujetándolo con firmeza
	if (_held_prop_hand_side < 0 and is_left) or (_held_prop_hand_side > 0 and not is_left):
		return 0.92
	# Muerto -> dedos relajados ligeramente curvados (nunca mano tiesa abierta); derribado -> semi-relajados
	if _combat_state == CombatEnums.CombatState.DEAD:
		return 0.34
	if _combat_state == CombatEnums.CombatState.KNOCKED_DOWN:
		var ru: float = _get_knockdown_rise_progress()
		if ru > 0.04 and ru < 0.78:
			return 0.06 # Palmas abiertas apoyadas contra el suelo al empujarse para levantarse
		if ru >= 0.78:
			return lerpf(0.18, 0.56, (ru - 0.78) / 0.22)
		return 0.22
	if _standup_recompose_duration > 0.01 and _standup_recompose_elapsed < _standup_recompose_duration and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		var rec_u: float = clampf(_standup_recompose_elapsed / _standup_recompose_duration, 0.0, 1.0)
		return lerpf(0.42, lerpf(0.16, 0.94, _combat_readiness), smoothstep(0.28, 0.92, rec_u))
	if _combat_state in [CombatEnums.CombatState.COUNTER_WHIFF, CombatEnums.CombatState.WALL_SLAMMED]:
		return 0.06
	# En llave de brazo o empujón al pecho -> manos abiertas sujetando/empujando
	if _combat_state == CombatEnums.CombatState.COUNTERING and _counter_phase <= 1:
		return 0.42
	if _active_attack_state == &"npc_chest_shove" and _combat_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
		return 0.04
	# Golpeando activamente -> puño apretado al máximo (1.0)
	if _combat_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
		return 1.0
	if _combat_state in [CombatEnums.CombatState.GUARDING, CombatEnums.CombatState.PLANTED_SLIP, CombatEnums.CombatState.DODGING]:
		return 0.94
	# Al estar herido fuera de guardia de combate: palma semi-abierta sujetando el abdomen (en combate mantiene puño cerrado)
	var w_loco: float = _get_wounded_loco_weight()
	if w_loco >= 0.25 and _combat_readiness < 0.50 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		var clutch_is_left: bool = _has_weapon
		if is_left == clutch_is_left:
			return 0.24
	# Al esprintar atléticamente: puños semicerrados con firmeza natural (referencia carrera)
	if _is_sprinting and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		return 0.72
	# En reposo/caminata: transición natural de mano relajada (0.36) -> puño cerrado en guardia (0.94)
	return lerpf(0.36, 0.94, _combat_readiness)


## Devuelve cuánto deben separarse (splay) los dedos (0 = juntos/puño, 1 = palma abierta empujando/expresiva).
func get_hand_splay_target(is_left: bool) -> float:
	if _door_push_weight > 0.12:
		var push_is_left: bool = _door_push_side < 0.0
		if push_is_left == is_left:
			return _door_push_weight * 0.85
	var brace_sw: float = _env_brace_weight_l if is_left else _env_brace_weight_r
	if brace_sw > 0.14 and _combat_readiness < 0.44 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		return lerpf(0.16, 0.62, brace_sw)
	if is_parkour_airborne() or _env_action_type == &"env_obstacle_bump":
		if _env_action_type in [&"parkour_mantle_low", &"parkour_mantle_high", &"parkour_cornice_climb"]:
			var eu_s: float = clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0)
			if eu_s < 0.15:
				return 0.72
			if eu_s < 0.68:
				return 0.08
			return 0.34
		return 0.78
	if _active_attack_state == &"npc_chest_shove" and _combat_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE]:
		return 0.80
	if _combat_state == CombatEnums.CombatState.DEAD:
		return 0.04
	if _combat_state == CombatEnums.CombatState.KNOCKED_DOWN:
		var ru_s: float = _get_knockdown_rise_progress()
		if ru_s > 0.04 and ru_s < 0.78:
			return 0.62 * sin(clampf((ru_s - 0.04) / 0.74, 0.0, 1.0) * PI)
		return 0.08
	if _combat_state == CombatEnums.CombatState.COUNTER_WHIFF:
		return 0.72
	var w_loco: float = _get_wounded_loco_weight()
	if w_loco >= 0.22 and _combat_readiness < 0.50 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		var clutch_is_left: bool = _has_weapon
		if is_left == clutch_is_left:
			return 0.28 * w_loco
	return 0.0


func set_conversation_mode(conversing: bool, suspicious: bool, talk_phase_offset: float = 0.0) -> void:
	_is_conversing = conversing
	_is_suspicious = suspicious
	_talk_offset = talk_phase_offset


func set_confrontation_mode(mode: int) -> void:
	_confrontation_mode = mode


func set_weapon_visible(show_weapon: bool) -> void:
	set_has_weapon(show_weapon)
	if weapon_visual != null:
		weapon_visual.visible = show_weapon and not _procedural_meshes_hidden


func set_has_weapon(armed: bool) -> void:
	if _has_weapon != armed:
		_begin_state_crossfade(0.16)
	_has_weapon = armed


func set_combat_readiness(readiness: float, aggression: float = 0.0) -> void:
	_target_readiness = clampf(readiness, 0.0, 1.0)
	_target_aggression = clampf(aggression, 0.0, 1.0)


func get_combat_readiness() -> float:
	return _combat_readiness


func is_parkour_airborne() -> bool:
	return _env_action_type in [
		&"parkour_speed_vault_l",
		&"parkour_speed_vault_r",
		&"parkour_kong_vault",
		&"parkour_combat_roll",
		&"parkour_side_slide_l",
		&"parkour_side_slide_r",
		&"parkour_back_vault",
		&"parkour_step_up",
		&"parkour_mantle_low",
		&"parkour_mantle_high",
		&"parkour_cornice_climb",
	]


func is_upright_grounded() -> bool:
	if is_parkour_airborne():
		return false
	return _combat_state not in [
		CombatEnums.CombatState.DEAD,
		CombatEnums.CombatState.KNOCKED_DOWN,
	]


## Devuelve el peso de apoyo real de cada pie contra el suelo (1.0 = plantado cargando peso, 0.0 = en vuelo/zancada/patada).
## Alimenta el solver IK analítico de 2 huesos y el anclaje anti-deslizamiento de HumanoidSkeletonDriver.
func get_foot_plant_weight(is_left: bool) -> float:
	if not is_upright_grounded() or _is_airborne:
		return 0.0
	# Con la locomoción IK de pies plantados: estado de apoyo real del planificador (exacto, sin estimar por fase)
	if _leg_ik_weight > 0.5 and _feet_ready:
		var fi: int = 0 if is_left else 1
		if _ft_planted[fi]:
			return 1.0
		return smoothstep(0.90, 1.0, _ft_t[fi])
	# Durante patadas o golpes aéreos, liberar el pie que patea mientras la pierna de apoyo queda 100% clavada al suelo
	if _combat_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY]:
		var anim_l: String = String(_active_attack_state).to_lower()
		var is_kick_a: bool = anim_l.contains("kick") or anim_l.contains("knee") or anim_l.contains("stomp") or _active_attack_socket in [&"foot_l", &"foot_r", &"knee_l", &"knee_r"]
		if is_kick_a:
			var kicks_left: bool = _active_attack_socket in [&"foot_l", &"knee_l"] or anim_l.ends_with("_l") or anim_l.contains("_l_")
			if (is_left and kicks_left) or (not is_left and not kicks_left):
				return 0.0
			return 1.0
		if anim_l.contains("superman"):
			return 0.0 if _combat_state == CombatEnums.CombatState.ACTIVE else 0.85
		return 1.0
	if _combat_state in [CombatEnums.CombatState.GUARDING, CombatEnums.CombatState.PLANTED_SLIP]:
		return 1.0
	if _combat_state == CombatEnums.CombatState.DODGING:
		return 0.65

	var planar_v: Vector2 = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z)
	var speed: float = planar_v.length()
	if speed < 0.07:
		if _turn_step_weight > 0.05:
			var tu_l: float = fposmod(_step_phase / TAU, 1.0)
			var tu: float = tu_l if is_left else fposmod(tu_l + 0.5, 1.0)
			var pivot_air: float = sin(clampf((tu - 0.52) / 0.48, 0.0, 1.0) * PI) if tu >= 0.52 else 0.0
			return clampf(1.0 - pivot_air * _turn_step_weight, 0.0, 1.0)
		return 1.0

	var fwd_comp: float = -planar_v.y / speed
	var u_base: float = fposmod(_step_phase / TAU, 1.0)
	var u_l: float = u_base if fwd_comp >= 0.0 else fposmod(1.0 - u_base, 1.0)
	var u: float = u_l if is_left else fposmod(u_l + 0.5, 1.0)

	# Fase de apoyo (0.00..0.34 en sprint / 0.00..0.44 en caminata).
	# IMPORTANTE: No activar plant antes de u=0.98 para que el pie en vuelo extienda completamente al frente!
	var stance_end: float = 0.30 if _is_sprinting else 0.44
	var liftoff_end: float = 0.44 if _is_sprinting else 0.56
	var plant_cycle: float = 1.0
	if u < stance_end:
		plant_cycle = 1.0
	elif u < liftoff_end:
		plant_cycle = 1.0 - smoothstep(stance_end, liftoff_end, u)
	elif u < 0.94:
		plant_cycle = 0.0
	else:
		plant_cycle = smoothstep(0.94, 1.0, u)

	var move_blend: float = smoothstep(0.06, 0.28, speed)
	return lerpf(1.0, plant_cycle, move_blend)


func can_pin_stance_feet() -> bool:
	if not is_upright_grounded() or _is_airborne:
		return false
	# Los pies del planificador IK ya están clavados en el mundo: el anclaje es seguro incluso al esprintar
	if _leg_ik_weight > 0.5 and _feet_ready:
		return true
	if _is_sprinting:
		return false
	if _combat_state not in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		return false
	# Solo fijar pies en caminata lenta/media o giro en el sitio (en sprint jamás frenar ni acortar la zancada!)
	var planar_v: Vector2 = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z)
	var spd: float = planar_v.length()
	return (spd >= 0.14 and spd <= 2.35) or _turn_step_weight > 0.12


## Oculta las mallas geométricas placeholder cuando hay un modelo 3D real (`HumanoidSkeletonDriver`),
## manteniendo vivos los 19 joints físicos que impulsan el esqueleto Mixamo.
func set_procedural_meshes_visible(visible_flag: bool) -> void:
	_procedural_meshes_hidden = not visible_flag
	_set_meshes_visible_recursive(self, visible_flag)
	if not visible_flag and _hood_mesh != null:
		_hood_mesh.visible = false


func _set_meshes_visible_recursive(node: Node, visible_flag: bool) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).visible = visible_flag
	for child: Node in node.get_children():
		_set_meshes_visible_recursive(child, visible_flag)


func set_locomotion(local_vel: Vector3, max_speed: float) -> void:
	_local_velocity = local_vel
	_max_move_speed = maxf(0.5, max_speed)


func set_body_angular_velocity(yaw_rate_rad: float) -> void:
	_angular_vel_y = clampf(yaw_rate_rad, -10.0, 10.0)


func set_airborne_motion(airborne: bool, vertical_vel: float = 0.0) -> void:
	_is_airborne = airborne
	_airborne_vel_y = clampf(vertical_vel, -14.0, 10.0)


func is_airborne_free() -> bool:
	return _is_airborne and not is_parkour_airborne()


func is_strike_active() -> bool:
	return _combat_state == CombatEnums.CombatState.ACTIVE


## Inyecta una compresión física completa de aterrizaje (rodillas, cadera, columna, hombros y brazos amortiguando el peso).
func notify_landing_impact(impact_speed: float) -> void:
	if not _built:
		return
	var s: float = clampf((impact_speed - 1.2) / 5.5, 0.25, 1.35)
	_landing_squash = maxf(_landing_squash, clampf(s * 0.85, 0.28, 1.0))
	_pelvis_pos_vel += Vector3(0.0, -1.15 * s, -0.14 * s)
	_add_joint_impulse(&"pelvis", Vector3(-1.4 * s, 0.0, 0.0))
	_add_joint_impulse(&"waist", Vector3(-2.8 * s, 0.0, 0.0))
	_add_joint_impulse(&"chest", Vector3(-2.4 * s, 0.0, 0.0))
	_add_joint_impulse(&"neck", Vector3(1.6 * s, 0.0, 0.0))
	_add_joint_impulse(&"head", Vector3(1.8 * s, 0.0, 0.0))
	_add_joint_impulse(&"hip_l", Vector3(2.8 * s, 0.0, 0.0))
	_add_joint_impulse(&"hip_r", Vector3(2.8 * s, 0.0, 0.0))
	_add_joint_impulse(&"knee_l", Vector3(-4.6 * s, 0.0, 0.0))
	_add_joint_impulse(&"knee_r", Vector3(-4.6 * s, 0.0, 0.0))
	_add_joint_impulse(&"ankle_l", Vector3(2.4 * s, 0.0, 0.0))
	_add_joint_impulse(&"ankle_r", Vector3(2.4 * s, 0.0, 0.0))
	_add_joint_impulse(&"clavicle_l", Vector3(-1.4 * s, 0.0, 1.8 * s))
	_add_joint_impulse(&"clavicle_r", Vector3(-1.4 * s, 0.0, -1.8 * s))
	_add_joint_impulse(&"shoulder_l", Vector3(1.6 * s, 0.0, -2.4 * s))
	_add_joint_impulse(&"shoulder_r", Vector3(1.6 * s, 0.0, 2.4 * s))
	_add_joint_impulse(&"elbow_l", Vector3(2.0 * s, 0.0, 0.0))
	_add_joint_impulse(&"elbow_r", Vector3(2.0 * s, 0.0, 0.0))


func set_surround_guard_context(context: Dictionary) -> void:
	if context.is_empty():
		_guard_formation = CombatEnums.GuardFormation.RELAXED
		_target_surround_intensity = 0.0
		_target_flank_left = 0.0
		_target_flank_right = 0.0
		_target_flank_back = 0.0
		_target_guard_bias_x = 0.0
		_nearest_enemy_dist = 99.0
		_nearby_enemy_count = 0
		return
	_guard_formation = context.get("formation", CombatEnums.GuardFormation.RELAXED) as CombatEnums.GuardFormation
	_target_surround_intensity = clampf(float(context.get("surround_intensity", 0.0)), 0.0, 1.0)
	_target_flank_left = clampf(float(context.get("left_pressure", 0.0)), 0.0, 1.4)
	_target_flank_right = clampf(float(context.get("right_pressure", 0.0)), 0.0, 1.4)
	_target_flank_back = clampf(float(context.get("back_pressure", 0.0)), 0.0, 1.4)
	_target_guard_bias_x = clampf(float(context.get("guard_bias_x", 0.0)), -1.0, 1.0)
	_nearest_enemy_dist = float(context.get("nearest_dist", 99.0))
	_nearby_enemy_count = int(context.get("nearby_count", 0))


func set_combat_state(new_state: CombatEnums.CombatState) -> void:
	if _combat_state == CombatEnums.CombatState.DEAD and new_state != CombatEnums.CombatState.DEAD:
		return
	var old_state: CombatEnums.CombatState = _combat_state
	_combat_state = new_state
	if new_state == CombatEnums.CombatState.DEAD:
		_env_action_type = &""
		_is_planted_stance = false
		_combat_dash_active = false
		_phase_elapsed = 0.0
	if new_state != CombatEnums.CombatState.DODGING:
		_combat_dash_active = false
	if old_state != new_state:
		var blend_dur: float = 0.15
		if new_state == CombatEnums.CombatState.DODGING:
			blend_dur = 0.09
			_dodge_elapsed = 0.0
		elif new_state == CombatEnums.CombatState.GUARDING:
			blend_dur = 0.12
		elif new_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.WALL_SLAMMED]:
			blend_dur = 0.07
		elif new_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
			if old_state == CombatEnums.CombatState.KNOCKED_DOWN:
				blend_dur = 0.26
			else:
				blend_dur = 0.20 if old_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.DODGING, CombatEnums.CombatState.GUARDING, CombatEnums.CombatState.STRUCTURE_BROKEN] else 0.14
		elif new_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY, CombatEnums.CombatState.COUNTERING]:
			blend_dur = 0.0
		if blend_dur > 0.0:
			_begin_state_crossfade(blend_dur)

	if new_state == CombatEnums.CombatState.TAKEDOWN_ATTACKER:
		_takedown_elapsed = 0.0
		_takedown_step_idx = -1
		_capture_launch_pose()
	elif new_state == CombatEnums.CombatState.KNOCKED_DOWN:
		_knockdown_elapsed = 0.0
		_standup_recompose_duration = 0.0
		_standup_recompose_elapsed = 99.0
		if _impact_loss_dir == CombatEnums.BalanceLossDirection.LEFT:
			_getup_plant_side = 1.0
		elif _impact_loss_dir == CombatEnums.BalanceLossDirection.RIGHT:
			_getup_plant_side = -1.0
		else:
			_getup_plant_side = -1.0 if randf() < 0.5 else 1.0
		_begin_state_crossfade(0.16)
	elif new_state == CombatEnums.CombatState.COUNTERING:
		_counter_phase_elapsed = 0.0
		_capture_launch_pose()
	elif new_state == CombatEnums.CombatState.IDLE or new_state == CombatEnums.CombatState.MOVING:
		_attack_phase = CombatEnums.CombatState.IDLE
		_active_attack_state = &""
		_set_fist_highlight(&"", false)
	elif new_state not in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		_standup_recompose_duration = 0.0
		_standup_recompose_elapsed = 99.0


func set_knockdown_timing(remaining: float, total: float) -> void:
	_knockdown_remaining = maxf(0.0, remaining)
	_knockdown_total = maxf(0.5, total)
	_knockdown_timing_synced = true


func notify_standup_recompose(duration: float = 1.15) -> void:
	var already_started: bool = (_standup_recompose_duration > 0.01 and _standup_recompose_elapsed < 0.05)
	_standup_recompose_duration = clampf(duration, 0.35, 1.85)
	_standup_recompose_elapsed = 0.0
	_knockdown_timing_synced = false
	if not already_started:
		_begin_state_crossfade(0.24)
		_pelvis_pos_vel += Vector3(0.0, -0.16, 0.0)


func get_knockdown_rise_progress() -> float:
	return _get_knockdown_rise_progress()


func _get_knockdown_rise_progress() -> float:
	if _combat_state != CombatEnums.CombatState.KNOCKED_DOWN:
		return 0.0
	var total_dur: float = maxf(1.0, _knockdown_total)
	var getup_window: float = minf(1.45, total_dur * 0.60)
	var rem: float = _knockdown_remaining if _knockdown_timing_synced else maxf(0.0, total_dur - _knockdown_elapsed)
	if rem >= getup_window:
		return 0.0
	return clampf(1.0 - (rem / maxf(0.20, getup_window)), 0.0, 1.0)


func set_stance(stance: CombatEnums.Stance) -> void:
	if _current_stance != stance:
		_begin_state_crossfade(0.14)
	_current_stance = stance


func set_dodge_maneuver(maneuver: CombatEnums.DodgeManeuver) -> void:
	if _active_dodge != maneuver and maneuver != CombatEnums.DodgeManeuver.NONE:
		_dodge_elapsed = 0.0
		_begin_state_crossfade(0.08)
	_active_dodge = maneuver


func set_planted_head_movement(active: bool, lean_vec: Vector2) -> void:
	_is_planted_stance = active
	_planted_lean = lean_vec


func set_grapple_victim_phase(phase: int) -> void:
	_grapple_victim_phase = phase
	_grapple_victim_elapsed = 0.0
	_capture_launch_pose()


func set_vital_condition(stamina_ratio: float, damage_status: CombatEnums.DamageStatus, hp_ratio: float = -1.0) -> void:
	_stamina_ratio = clampf(stamina_ratio, 0.0, 1.0)
	_damage_status = damage_status
	if hp_ratio >= 0.0:
		_hp_ratio = clampf(hp_ratio, 0.0, 1.0)
	else:
		match damage_status:
			CombatEnums.DamageStatus.INTACT:
				_hp_ratio = 1.0
			CombatEnums.DamageStatus.BRUISED:
				_hp_ratio = 0.70
			CombatEnums.DamageStatus.DAMAGED:
				_hp_ratio = 0.44
			_:
				_hp_ratio = 0.18


## Peso continuo (0..1) de la locomoción herida (sujetar costillas/abdomen, torso encorvado y cojera pesada).
## Se activa por debajo de 66% HP O cuando el torso/espalda está gravemente dañado (rojo/naranja con HP < 84%),
## y desaparece limpiamente al curarse casi a full salud.
func _get_wounded_loco_weight() -> float:
	var hp_w: float = clampf((0.66 - _hp_ratio) / 0.36, 0.0, 1.0)
	var torso_h: float = maxf(
		_get_part_hurt(CombatEnums.BodyPart.TORSO, 0.70),
		_get_part_hurt(CombatEnums.BodyPart.BACK, 0.70) * 0.75
	)
	var hp_gate: float = clampf((0.84 - _hp_ratio) / 0.24, 0.0, 1.0)
	var torso_w: float = clampf((torso_h - 0.22) / 0.58, 0.0, 1.0) * hp_gate * 0.90
	return clampf(maxf(hp_w, torso_w), 0.0, 1.0)


func set_body_part_integrity(part: CombatEnums.BodyPart, ratio: float) -> void:
	_part_integrity[part] = clampf(ratio, 0.0, 1.0)


func set_body_part_pain(part: CombatEnums.BodyPart, pain_ratio: float) -> void:
	_part_pain[part] = clampf(pain_ratio, 0.0, 1.0)


func _get_part_hurt(part: CombatEnums.BodyPart, threshold: float = 0.72) -> float:
	var r: float = float(_part_integrity.get(part, 1.0))
	var integ_hurt: float = clampf((threshold - r) / maxf(0.05, threshold), 0.0, 1.0) if r < threshold else 0.0
	var pain_r: float = clampf((float(_part_pain.get(part, 0.0)) - 0.16) / 0.84, 0.0, 1.0)
	return maxf(integ_hurt, pain_r)


func set_counter_choreography(style: CombatEnums.CounterStyle, phase: int) -> void:
	_counter_style = style
	_counter_phase = phase
	_counter_phase_elapsed = 0.0
	_capture_launch_pose()
	if phase == 1:
		_set_fist_highlight(&"hand_l", true, 0.9)
		_set_fist_highlight(&"hand_r", true, 0.9)
	elif phase == 2:
		var is_left_counter: bool = style in [
			CombatEnums.CounterStyle.SLIP_LEFT_CHECK_HOOK,
			CombatEnums.CounterStyle.PARRY_BODY_CRUSH,
		]
		_set_fist_highlight(&"hand_l" if is_left_counter else &"hand_r", true, 1.8)
	else:
		_set_fist_highlight(&"", false)


func notify_attack_phase(attack_data: AttackData, phase: CombatEnums.CombatState, phase_duration: float = 0.16) -> void:
	if attack_data == null:
		_attack_phase = CombatEnums.CombatState.IDLE
		_active_attack_state = &""
		_active_attack_is_raw_ko = false
		_active_attack_is_combo_ko = false
		_set_fist_highlight(&"", false)
		return
	_active_attack_state = attack_data.animation_state
	_active_attack_socket = attack_data.hitbox_socket
	_active_attack_is_raw_ko = bool(attack_data.get_meta(&"stationary_ko_strike", false))
	_active_attack_is_combo_ko = bool(attack_data.get_meta(&"is_combo_ko", false))
	_attack_phase = phase
	_phase_elapsed = 0.0
	_phase_duration = maxf(0.05, phase_duration)
	# Capturar exactamente en qué punto físico está el cuerpo para lanzar el golpe desde ahí
	_capture_launch_pose()
	_launch_vel_local = _smoothed_local_vel

	match phase:
		CombatEnums.CombatState.STARTUP:
			_combat_readiness = maxf(_combat_readiness, 0.85)
			_strike_connected_this_swing = false
			_strike_contact_recoil = 0.0
			_set_fist_highlight(_active_attack_socket, true, 0.55)
		CombatEnums.CombatState.ACTIVE:
			_strike_connected_this_swing = false
			_set_fist_highlight(_active_attack_socket, true, 1.9)
			_inject_punch_snap_impulse(attack_data)
		_:
			_set_fist_highlight(&"", false)


## Impulso físico (N·s) en el punto exacto del contacto. La reacción sale de `BodyImpactDynamics`
## (palanca, inercia y tono), no de una pose elegida por dirección.
func apply_contact_impulse(part: CombatEnums.BodyPart, world_point: Vector3, world_impulse: Vector3, was_blocked: bool) -> void:
	if not _built or _combat_state == CombatEnums.CombatState.DEAD:
		return
	var segment: StringName = _dynamics.resolve_segment(part, world_point)
	var strength: float = world_impulse.length()
	var tone_loss: float = clampf(strength / 72.0, 0.05, 0.74) * (0.35 if was_blocked else 1.0)
	_dynamics.apply_impulse(segment, world_point, world_impulse, tone_loss)
	# La cadera cede con la masa completa del cuerpo; las rodillas se hunden más cuanto más limpio es el golpe
	var local_j: Vector3 = global_transform.basis.orthonormalized().inverse() * world_impulse
	_pelvis_pos_vel += Vector3(local_j.x, 0.0, local_j.z) * 0.008
	_pelvis_pos_vel.y -= strength * (0.003 if was_blocked else 0.008)
	_contact_impulse_pending = true


## Empujón cuerpo a cuerpo sin daño (choques entre luchadores).
func apply_body_bump(world_impulse: Vector3) -> void:
	if not _built or not is_upright_grounded() or chest == null:
		return
	_dynamics.apply_impulse(&"chest", chest.global_position + Vector3(0.0, 0.12, 0.0), world_impulse * 0.65, 0.05)


func get_muscle_tone() -> float:
	return _dynamics.tone


## Coloca el cuerpo muscular directamente en la pose de suelo que corresponde a cómo quedó tendido tras una caída física.
func begin_getup_from_floor(face_up: bool) -> void:
	_impact_loss_dir = CombatEnums.BalanceLossDirection.BACK if face_up else CombatEnums.BalanceLossDirection.FORWARD
	_dynamics.reset()
	_state_blend_duration = 0.0
	var floor_pose: Dictionary = _pose_knocked_down_floor_rest()
	pelvis.position = floor_pose["pelvis_pos"] as Vector3
	_pelvis_pos_vel = Vector3.ZERO
	_ik_pelvis_applied = 0.0
	for key_var: Variant in _springs.keys():
		var entry: Dictionary = _springs[key_var] as Dictionary
		var deg: Vector3 = floor_pose.get(String(key_var), Vector3.ZERO) as Vector3
		(entry["node"] as Node3D).rotation = Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))
		entry["vel"] = Vector3.ZERO


## Posición mundial del tobillo según el planificador de pasos (fuente única de verdad para el IK del modelo 3D).
func get_planned_ankle_world(is_left: bool) -> Vector3:
	return _foot_ankle_world(0 if is_left else 1)


## Suela apoyada (punto del tobillo con el pie plano), giro y rodamiento planificados: el esqueleto real rueda sobre SU propia punta/talón.
func get_planned_foot_anchor(is_left: bool) -> Vector3:
	return _ft_pos[0 if is_left else 1]


func get_planned_foot_yaw(is_left: bool) -> float:
	return _ft_yaw[0 if is_left else 1]


func get_planned_foot_pitch(is_left: bool) -> float:
	return _ft_pitch[0 if is_left else 1]


## 1.0 mientras camina o corre con el ciclo de pasos activo.
func get_gait_blend() -> float:
	return _gait_cyc_blend * _leg_ik_weight


func has_planned_feet() -> bool:
	return _feet_ready and _leg_ik_weight > 0.5


## Respuesta física real proporcional a la magnitud de conexión, la zona exacta golpeada y el Equilibrio restante.
func apply_physical_impact(
	hit_zone: CombatEnums.HitZone,
	local_hit_dir: Vector3,
	connection_magnitude: float,
	was_blocked: bool,
	balance_ratio: float = 1.0,
	loss_dir: CombatEnums.BalanceLossDirection = CombatEnums.BalanceLossDirection.BACK
) -> void:
	if not _built:
		return
	if not was_blocked:
		_stun_elapsed = 0.0
		_impact_hit_zone = hit_zone

	var mag: float = clampf(connection_magnitude, 0.25, 2.6)
	var lat: float = clampf(local_hit_dir.x, -1.0, 1.0)
	var back_push: float = clampf(local_hit_dir.z, -0.5, 1.0)
	if absf(lat) < 0.15 and absf(back_push) < 0.15:
		back_push = 0.9

	var has_contact: bool = _contact_impulse_pending
	_contact_impulse_pending = false
	if was_blocked or hit_zone == CombatEnums.HitZone.GUARD:
		if has_contact:
			return
		var g_imp: float = 6.2 * mag
		_add_joint_impulse(&"chest", Vector3(g_imp * 0.55, -lat * g_imp * 0.45, -lat * g_imp * 0.3))
		_add_joint_impulse(&"shoulder_l", Vector3(-g_imp * 0.85, 0.0, 0.0))
		_add_joint_impulse(&"shoulder_r", Vector3(-g_imp * 0.85, 0.0, 0.0))
		_add_joint_impulse(&"head", Vector3(g_imp * 0.45, 0.0, 0.0))
		_pelvis_pos_vel += Vector3(lat * 0.35, -0.25, 0.55) * mag
		return

	_impact_balance_ratio = clampf(balance_ratio, 0.0, 1.0)
	_impact_loss_dir = loss_dir
	var unbalance_amp: float = 1.0 + (1.0 - _impact_balance_ratio) * 0.65
	var eff_mag: float = mag * unbalance_amp

	_impact_stun_decay = clampf(0.20 + eff_mag * 0.14, 0.20, 0.68)
	_impact_stun_bias = Vector3(back_push, lat, eff_mag)
	if has_contact:
		return # El impulso ya se aplicó en el punto real del contacto

	match hit_zone:
		CombatEnums.HitZone.HEAD:
			var head_snap: float = 17.5 * eff_mag
			_add_joint_impulse(&"head", Vector3(back_push * head_snap * 0.85, -lat * head_snap * 1.25, -lat * head_snap * 0.85))
			_add_joint_impulse(&"neck", Vector3(back_push * head_snap * 0.65, -lat * head_snap * 0.65, -lat * head_snap * 0.55))
			_add_joint_impulse(&"chest", Vector3(back_push * 8.5 * eff_mag, -lat * 8.2 * eff_mag, -lat * 6.5 * eff_mag))
			_add_joint_impulse(&"waist", Vector3(back_push * 5.0 * eff_mag, -lat * 4.5 * eff_mag, -lat * 5.5 * eff_mag))
			_add_joint_impulse(&"shoulder_l", Vector3(-4.0 * eff_mag, 0.0, -5.0 * eff_mag))
			_add_joint_impulse(&"shoulder_r", Vector3(-4.0 * eff_mag, 0.0, 5.0 * eff_mag))
			_pelvis_pos_vel += Vector3(lat * 0.85, -0.28, back_push * 0.85) * eff_mag

		CombatEnums.HitZone.CHIN_UP:
			var up_snap: float = 19.5 * eff_mag
			_add_joint_impulse(&"head", Vector3(up_snap * 1.25, -lat * 5.0 * eff_mag, 0.0))
			_add_joint_impulse(&"neck", Vector3(up_snap * 0.9, 0.0, 0.0))
			_add_joint_impulse(&"chest", Vector3(11.5 * eff_mag, -lat * 4.5 * eff_mag, 0.0))
			_add_joint_impulse(&"waist", Vector3(7.0 * eff_mag, 0.0, 0.0))
			_add_joint_impulse(&"shoulder_l", Vector3(-6.0 * eff_mag, 0.0, -6.5 * eff_mag))
			_add_joint_impulse(&"shoulder_r", Vector3(-6.0 * eff_mag, 0.0, 6.5 * eff_mag))
			_pelvis_pos_vel += Vector3(lat * 0.3, 0.95, 0.85) * eff_mag

		CombatEnums.HitZone.BODY:
			var body_fold: float = 15.0 * eff_mag
			_add_joint_impulse(&"waist", Vector3(-body_fold * 1.0, -lat * 5.5 * eff_mag, -lat * 6.5 * eff_mag))
			_add_joint_impulse(&"chest", Vector3(-body_fold * 0.9, -lat * 6.0 * eff_mag, -lat * 5.5 * eff_mag))
			_add_joint_impulse(&"neck", Vector3(-6.5 * eff_mag, 0.0, 0.0))
			_add_joint_impulse(&"head", Vector3(-9.0 * eff_mag, 0.0, 0.0))
			_add_joint_impulse(&"shoulder_l", Vector3(-5.0 * eff_mag, 4.0 * eff_mag, 4.0 * eff_mag))
			_add_joint_impulse(&"shoulder_r", Vector3(-5.0 * eff_mag, -4.0 * eff_mag, -4.0 * eff_mag))
			_pelvis_pos_vel += Vector3(lat * 0.45, -1.30, 0.45) * eff_mag


func trigger_hit_flinch(from_right: bool) -> void:
	apply_physical_impact(CombatEnums.HitZone.HEAD, Vector3(-0.7 if from_right else 0.7, 0.0, 0.7), 0.75, false)


func _process(delta: float) -> void:
	if not _built or pelvis == null:
		return
	if _combat_state == CombatEnums.CombatState.DEAD and _phase_elapsed > 2.2:
		return

	var dt: float = minf(delta, 0.033)
	_time += dt
	_phase_elapsed += dt
	_counter_phase_elapsed += dt
	_grapple_victim_elapsed += dt
	_dodge_elapsed += dt
	if _state_blend_duration > 0.0 and _state_blend_elapsed < _state_blend_duration:
		_state_blend_elapsed = minf(_state_blend_duration, _state_blend_elapsed + dt)
	if _parry_snap_timer > 0.0:
		_parry_snap_timer = maxf(0.0, _parry_snap_timer - dt)
	if _strike_contact_recoil > 0.0:
		_strike_contact_recoil = move_toward(_strike_contact_recoil, 0.0, 5.2 * dt)
	_look_cur_yaw_deg = lerpf(_look_cur_yaw_deg, _look_target_yaw_deg, clampf(dt * 8.5, 0.0, 1.0))
	_look_cur_pitch_deg = lerpf(_look_cur_pitch_deg, _look_target_pitch_deg, clampf(dt * 8.5, 0.0, 1.0))
	if _impact_stun_decay > 0.0:
		_impact_stun_decay = maxf(0.0, _impact_stun_decay - dt)

	# Suavizar velocidad local, aceleración física real y velocidad angular de giro del cuerpo
	_prev_local_vel = _smoothed_local_vel
	_smoothed_local_vel = _smoothed_local_vel.lerp(_local_velocity, clampf(dt * 10.0, 0.0, 1.0))
	# Al girar, la misma velocidad cambia de dirección vista desde el cuerpo: eso no es un empujón lateral
	var prev_seen: Vector3 = _prev_local_vel.rotated(Vector3.UP, -_smoothed_angular_vel * dt)
	var raw_accel: Vector3 = (_smoothed_local_vel - prev_seen) / maxf(0.008, dt)
	_local_accel = _local_accel.lerp(raw_accel.limit_length(14.0), clampf(dt * 8.5, 0.0, 1.0))
	_smoothed_angular_vel = lerpf(_smoothed_angular_vel, _angular_vel_y, clampf(dt * 11.0, 0.0, 1.0))

	# Suavizar transición orgánica de la guardia adaptativa 360° según enemigos alrededor
	var guard_adapt_rate: float = clampf(dt * 5.2, 0.0, 1.0)
	_surround_intensity = lerpf(_surround_intensity, _target_surround_intensity, guard_adapt_rate)
	_flank_left_w = lerpf(_flank_left_w, _target_flank_left, guard_adapt_rate)
	_flank_right_w = lerpf(_flank_right_w, _target_flank_right, guard_adapt_rate)
	_flank_back_w = lerpf(_flank_back_w, _target_flank_back, guard_adapt_rate)
	_guard_bias_x = lerpf(_guard_bias_x, _target_guard_bias_x, guard_adapt_rate)

	# Transición orgánica al subir la guardia al detectar amenaza (rápida al subir, pausada al bajar)
	var ready_rate: float = 4.6 if _target_readiness > _combat_readiness else 1.8
	_combat_readiness = move_toward(_combat_readiness, _target_readiness, ready_rate * dt)
	_aggression_intensity = move_toward(_aggression_intensity, _target_aggression, 3.0 * dt)

	var planar_speed: float = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z).length()
	var move_ratio: float = clampf(planar_speed / _max_move_speed, 0.0, 1.0)

	# Detectar arranque explosivo y frenada brusca para transmitir inercia real por toda la columna y piernas
	var speed_delta: float = planar_speed - _prev_planar_speed
	if speed_delta > 0.12 and _prev_planar_speed < 1.6:
		_start_push_weight = clampf(_start_push_weight + speed_delta * 1.15, 0.0, 1.0)
	_start_push_weight = move_toward(_start_push_weight, 0.0, 2.8 * dt)

	var decel_drop: float = _prev_planar_speed - planar_speed
	if decel_drop > 0.20 and _prev_planar_speed > 1.35:
		_brake_recoil = clampf(_brake_recoil + decel_drop * 0.72, 0.0, 1.0)
	_brake_recoil = move_toward(_brake_recoil, 0.0, 2.3 * dt)
	_landing_squash = move_toward(_landing_squash, 0.0, 3.0 * dt)
	_prev_planar_speed = planar_speed

	var abs_yaw_rate: float = absf(_smoothed_angular_vel)
	var is_turning_in_place: bool = (planar_speed <= 0.12 and abs_yaw_rate > 0.55 and not _is_airborne and is_upright_grounded())
	_gait_stealth_w = move_toward(_gait_stealth_w, 1.0 if _is_stealth_mode else 0.0, 4.2 * dt)
	_gait_sprint_w = move_toward(_gait_sprint_w, 1.0 if (_is_sprinting and move_ratio > 0.25) else 0.0, (5.5 if _is_sprinting else 4.0) * dt)
	var ik_owns_steps: bool = _leg_ik_weight > 0.5

	if planar_speed > 0.07:
		_turn_step_weight = move_toward(_turn_step_weight, 0.0, 6.5 * dt)
		# Cadencia biomecánica real: longitud de paso y tiempo de apoyo derivados de la velocidad (caminar/trotar/esprintar/sigilo)
		var stride_len: float = _compute_gait_stride(planar_speed)
		_step_phase = fposmod(_step_phase + (planar_speed * dt / stride_len) * TAU, TAU)
		var cur_u_l: float = fposmod(_step_phase / TAU, 1.0)
		var cur_u_r: float = fposmod(cur_u_l + 0.5, 1.0)
		var step_imp: float = _footstep_intensity(planar_speed, move_ratio)
		if not ik_owns_steps and cur_u_l < _prev_step_u_l and move_ratio > 0.14:
			footstep_planted.emit(true, step_imp)
			_apply_footstep_ground_impulse(true, step_imp)
		if not ik_owns_steps and cur_u_r < _prev_step_u_r and move_ratio > 0.14:
			footstep_planted.emit(false, step_imp)
			_apply_footstep_ground_impulse(false, step_imp)
		_prev_step_u_l = cur_u_l
		_prev_step_u_r = cur_u_r
	elif is_turning_in_place:
		# Pasos reales de pivote al girar en el sitio (adiós a rotar rígido como estatua)
		_turn_step_weight = move_toward(_turn_step_weight, clampf((abs_yaw_rate - 0.45) / 2.2, 0.25, 1.0), 7.5 * dt)
		_turn_step_dir = signf(_smoothed_angular_vel)
		_step_phase = fposmod(_step_phase + abs_yaw_rate * 2.15 * dt, TAU)
		var cur_u_lt: float = fposmod(_step_phase / TAU, 1.0)
		var cur_u_rt: float = fposmod(cur_u_lt + 0.5, 1.0)
		if not ik_owns_steps and cur_u_lt < _prev_step_u_l:
			footstep_planted.emit(true, 0.36 * _turn_step_weight)
			_apply_footstep_ground_impulse(true, 0.32 * _turn_step_weight)
		if not ik_owns_steps and cur_u_rt < _prev_step_u_r:
			footstep_planted.emit(false, 0.36 * _turn_step_weight)
			_apply_footstep_ground_impulse(false, 0.32 * _turn_step_weight)
		_prev_step_u_l = cur_u_lt
		_prev_step_u_r = cur_u_rt
	else:
		# Al detenerse, asentar ambos pies firmemente sobre el suelo sin patinaje residual
		_turn_step_weight = move_toward(_turn_step_weight, 0.0, 7.0 * dt)
		var target_rest_phase: float = roundf(_step_phase / PI) * PI
		_step_phase = lerpf(_step_phase, target_rest_phase, clampf(dt * 8.5, 0.0, 1.0))
		_prev_step_u_l = fposmod(_step_phase / TAU, 1.0)
		_prev_step_u_r = fposmod(_prev_step_u_l + 0.5, 1.0)

	_update_arm_inertia_physics(dt, move_ratio)
	_update_idle_and_feint_timers(dt, move_ratio)
	_stun_elapsed += dt
	if _standup_recompose_duration > 0.01 and _standup_recompose_elapsed < _standup_recompose_duration:
		_standup_recompose_elapsed += dt
		if _standup_recompose_elapsed >= _standup_recompose_duration:
			_standup_recompose_duration = 0.0
	_door_push_weight = lerpf(_door_push_weight, _door_push_target_weight, clampf(dt * 11.5, 0.0, 1.0))
	var brace_rate_l: float = 8.0 if _env_brace_target_l > _env_brace_weight_l else (16.0 if _combat_readiness > 0.40 else 10.5)
	var brace_rate_r: float = 8.0 if _env_brace_target_r > _env_brace_weight_r else (16.0 if _combat_readiness > 0.40 else 10.5)
	_env_brace_weight_l = lerpf(_env_brace_weight_l, _env_brace_target_l, 1.0 - exp(-brace_rate_l * dt))
	_env_brace_weight_r = lerpf(_env_brace_weight_r, _env_brace_target_r, 1.0 - exp(-brace_rate_r * dt))
	_slip_approach_weight = lerpf(_slip_approach_weight, 1.0 if _slip_approach_active else 0.0, clampf(dt * 14.0, 0.0, 1.0))
	if _env_action_type != &"":
		_env_action_elapsed += dt
		if _env_action_elapsed >= _env_action_duration:
			var ended_env: StringName = _env_action_type
			_env_action_type = &""
			# Normalizar rotación de pelvis tras volteretas 360° para que el resorte no rebote hacia atrás al aterrizar
			if ended_env in [&"parkour_combat_roll", &"parkour_back_vault"] and pelvis != null:
				pelvis.rotation.x = wrapf(pelvis.rotation.x, -PI, PI)
				if _springs.has(&"pelvis"):
					var pe: Dictionary = _springs[&"pelvis"] as Dictionary
					pe["vel"] = (pe["vel"] as Vector3) * 0.25
			_begin_state_crossfade(0.10)
	var phase_step: float = wrapf(_step_phase - _arm_phase_prev, -PI, PI)
	_arm_phase_prev = _step_phase
	_step_phase_rate = lerpf(_step_phase_rate, clampf(phase_step / maxf(0.004, dt), 0.0, 16.0), 1.0 - exp(-12.0 * dt))
	var target_pose: Dictionary = _compute_target_pose(move_ratio, dt)
	if is_upright_grounded() and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING]:
		_apply_expressive_kinetic_overlay(target_pose, move_ratio)
		_apply_gta6_environment_motion_overlay(target_pose, move_ratio)
		if _env_brace_weight_l > 0.015 or _env_brace_weight_r > 0.015:
			_apply_out_of_combat_surface_brace_overlay(target_pose, move_ratio)
		if _slip_approach_weight > 0.015:
			_apply_slip_approach_overlay(target_pose)
		if _combat_state != CombatEnums.CombatState.GUARDING and _standup_recompose_duration > 0.01 and _standup_recompose_elapsed < _standup_recompose_duration:
			_apply_standup_recompose_overlay(target_pose)
	if is_upright_grounded() and _combat_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.PLANTED_SLIP,
		CombatEnums.CombatState.STARTUP,
		CombatEnums.CombatState.ACTIVE,
		CombatEnums.CombatState.RECOVERY,
	]:
		_apply_stair_foot_step_ik(target_pose, move_ratio)
	if _parry_snap_timer > 0.0 and _combat_state not in [CombatEnums.CombatState.DEAD, CombatEnums.CombatState.KNOCKED_DOWN]:
		_apply_parry_deflection_overlay(target_pose)
	_apply_head_look_at_overlay(target_pose)
	if _state_blend_duration > 0.001 and _state_blend_elapsed < _state_blend_duration and not _state_blend_from.is_empty():
		var raw_u: float = clampf(_state_blend_elapsed / _state_blend_duration, 0.0, 1.0)
		target_pose = _blend_poses_organic(_state_blend_from, target_pose, raw_u)
	# Altura de pelvis: se restaura el estado propio del resorte antes de integrar (el ajuste IK se aplica después, sin retardo)
	if pelvis != null and absf(_ik_pelvis_applied) > 0.0:
		pelvis.position.y -= _ik_pelvis_applied
		_ik_pelvis_applied = 0.0
	_enforce_anatomical_pose_limits(target_pose)
	_dynamics.restore()
	_integrate_spring_physics(target_pose, dt)
	if is_upright_grounded() and not _is_airborne:
		_dynamics.apply_root_acceleration(_local_accel, dt)
	_dynamics.step_and_apply(dt)
	_update_leg_ik(dt, move_ratio)


## Onda cinética de apoyo en el suelo: cada pisada transmite compresión real a la rodilla/tobillo de apoyo,
## transferencia lateral de cadera, leve caída de clavículas/hombros y estabilización suave de cabeza.
func _apply_footstep_ground_impulse(is_left: bool, intensity: float) -> void:
	if not _built or not is_upright_grounded() or _is_airborne:
		return
	var s: float = clampf(intensity, 0.15, 1.35)
	var side_sgn: float = -1.0 if is_left else 1.0 # -1 = pie izq (-X), +1 = pie der (+X)
	_pelvis_pos_vel += Vector3(side_sgn * 0.04 * s, -0.34 * s * (1.0 - 0.70 * get_gait_blend()), 0.0)
	_add_joint_impulse(&"pelvis", Vector3(-0.32 * s, -side_sgn * 0.24 * s, side_sgn * 0.20 * s))
	_add_joint_impulse(&"waist", Vector3(-0.48 * s, side_sgn * 0.28 * s, -side_sgn * 0.18 * s))
	_add_joint_impulse(&"chest", Vector3(-0.40 * s, side_sgn * 0.34 * s, -side_sgn * 0.14 * s))
	_add_joint_impulse(&"head", Vector3(0.42 * s, -side_sgn * 0.22 * s, 0.0))
	_add_joint_impulse(&"clavicle_l", Vector3(-0.22 * s, 0.0, 0.18 * s))
	_add_joint_impulse(&"clavicle_r", Vector3(-0.22 * s, 0.0, -0.18 * s))
	_add_joint_impulse(&"shoulder_l", Vector3(-0.38 * s, 0.0, 0.0))
	_add_joint_impulse(&"shoulder_r", Vector3(-0.38 * s, 0.0, 0.0))
	_add_joint_impulse(&"elbow_l", Vector3(0.42 * s, 0.0, 0.0))
	_add_joint_impulse(&"elbow_r", Vector3(0.42 * s, 0.0, 0.0))
	var k_key: StringName = &"knee_l" if is_left else &"knee_r"
	var a_key: StringName = &"ankle_l" if is_left else &"ankle_r"
	_add_joint_impulse(k_key, Vector3(-1.55 * s, 0.0, 0.0))
	_add_joint_impulse(a_key, Vector3(0.95 * s, 0.0, 0.0))


## =====================================================================================
## LOCOMOCIÓN PROCEDURAL CON PIES PLANTADOS EN EL MUNDO + IK ANALÍTICO DE 2 HUESOS
## - Cada pie de apoyo queda clavado en coordenadas de mundo (cero patinaje por construcción).
## - El pie en vuelo viaja con trayectoria de mínimo jerk hacia el punto de aterrizaje predicho
##   (velocidad + giro del cuerpo), con despegue de punta, golpe de talón y rodilla alineada sobre el pie.
## - Cadencia, longitud de paso y fase de apoyo salen de la velocidad real (caminar, trotar, esprintar, sigilo, boxeo).
## - En reposo, giros en el sitio y frenadas: pasos discretos de equilibrio que reacomodan los pies.
## =====================================================================================

func get_leg_ik_weight() -> float:
	return _leg_ik_weight


func _footstep_intensity(speed: float, move_ratio: float) -> float:
	if _is_sprinting and move_ratio > 0.25:
		return 1.25
	if _is_stealth_mode:
		return clampf(0.18 + speed * 0.07, 0.18, 0.44)
	return clampf(move_ratio * 0.92, 0.34, 0.96)


## Modelo de marcha humana derivado de datos biomecánicos: longitud de paso ~ lineal con la velocidad,
## transición caminar -> trotar ~2.2 m/s, fase de apoyo 62% al caminar / 38% al trotar / 32% al esprintar.
func _compute_gait_stride(speed: float) -> float:
	var v: float = maxf(0.0, speed)
	var box_w: float = 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0)
	if _combat_state == CombatEnums.CombatState.GUARDING:
		box_w = 1.0
	var stealth_w: float = 0.0 if _is_sprinting else _gait_stealth_w
	var run_w: float = smoothstep(1.95, 2.9, v)
	if _is_sprinting:
		run_w = maxf(run_w, smoothstep(1.2, 2.2, v))
	var stand_step: float = lerpf(0.30 + 0.295 * v, 0.34 + 0.23 * v, run_w)
	var stand_duty: float = lerpf(0.60, lerpf(0.40, 0.28, smoothstep(3.0, 5.2, v)), run_w)
	var crouch_run_w: float = smoothstep(2.2, 3.6, v) * 0.5
	var crouch_step: float = 0.30 + 0.17 * v
	var crouch_duty: float = lerpf(0.62, 0.44, smoothstep(1.6, 3.4, v))
	var box_step: float = 0.30 + 0.16 * v
	var box_duty: float = 0.56

	var step_len: float = lerpf(stand_step, crouch_step, stealth_w)
	var duty: float = lerpf(stand_duty, crouch_duty, stealth_w)
	var rw: float = lerpf(run_w, crouch_run_w, stealth_w)
	step_len = lerpf(step_len, box_step, box_w)
	duty = lerpf(duty, box_duty, box_w)
	rw = lerpf(rw, 0.0, box_w)

	# Pasos laterales y de espaldas: más cortos y rápidos, con más tiempo de doble apoyo
	if v > 0.05:
		var dir2: Vector2 = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z)
		if dir2.length_squared() > 0.0001:
			dir2 = dir2.normalized()
			var lat_abs: float = absf(dir2.x)
			var back_w: float = clampf(dir2.y, 0.0, 1.0)
			step_len *= lerpf(1.0, lerpf(0.68, 0.82, box_w), lat_abs) * lerpf(1.0, 0.84, back_w)
			duty = lerpf(duty, minf(duty, 0.56), lat_abs)
			rw *= (1.0 - lat_abs * 0.6)

	var w_loco: float = _get_wounded_loco_weight()
	step_len *= lerpf(1.0, 0.76, w_loco) * _persona_stride_bias
	step_len = maxf(0.20, step_len)
	var gait_smooth: float = 1.0 - exp(-10.0 * (1.0 / 60.0))
	_gait_run_w = lerpf(_gait_run_w, clampf(rw, 0.0, 1.0), gait_smooth)
	_gait_duty = lerpf(_gait_duty, clampf(duty, 0.26, 0.70), gait_smooth)
	_gait_stride_len = lerpf(_gait_stride_len, step_len * 2.0, gait_smooth)
	_gait_cycle_t = _gait_stride_len / maxf(0.08, v)
	return _gait_stride_len


func _compute_leg_ik_target_weight() -> float:
	if not _built or _is_airborne or not is_upright_grounded():
		return 0.0
	if _env_action_type != &"":
		return 0.0
	if _is_planted_stance:
		return 1.0
	match _combat_state:
		CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING, CombatEnums.CombatState.PLANTED_SLIP:
			return 1.0
		CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY:
			var anim_l: String = String(_active_attack_state).to_lower()
			var is_leg_attack: bool = (
				anim_l.contains("kick") or anim_l.contains("knee") or anim_l.contains("stomp")
				or anim_l.contains("superman") or _active_attack_socket in [&"foot_l", &"foot_r", &"knee_l", &"knee_r"]
			)
			return 0.0 if is_leg_attack else 1.0
		CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.STRUCTURE_BROKEN, CombatEnums.CombatState.WALL_SLAMMED, CombatEnums.CombatState.DODGING, CombatEnums.CombatState.COUNTER_WHIFF:
			return 1.0 # Recibir, tambalearse o esquivar también ocurre con los pies en el suelo
	return 0.0


func _anim_world_yaw() -> float:
	var f: Vector3 = -global_transform.basis.z
	f.y = 0.0
	if f.length_squared() < 0.000001:
		return 0.0
	return atan2(-f.x, -f.z)


func _anim_world_scale() -> float:
	return maxf(0.05, global_transform.basis.get_scale().y)


## Postura neutra de pies (x, z, yaw) en el marco del personaje: relajado, sigilo agachado y guardia ortodoxa de boxeo.
func _rest_foot_local(i: int, speed: float) -> Vector3:
	var side: float = -1.0 if i == 0 else 1.0
	var box_w: float = 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0)
	if _combat_state == CombatEnums.CombatState.GUARDING:
		box_w = 1.0
	var stealth_w: float = 0.0 if _is_sprinting else _gait_stealth_w

	var rx: float = 0.108 * side
	var rz: float = 0.0 if i == 0 else 0.012
	var ryaw: float = deg_to_rad(-side * 7.0)
	var sx: float = 0.158 * side
	var sz: float = -0.09 if i == 0 else 0.06
	var syaw: float = deg_to_rad(6.0) if i == 0 else deg_to_rad(-14.0)
	var bx: float = -0.135 if i == 0 else 0.152
	var bz: float = -0.16 if i == 0 else 0.24
	var byaw: float = deg_to_rad(-18.0) if i == 0 else deg_to_rad(-38.0)

	var x: float = lerpf(rx, sx, stealth_w)
	var z: float = lerpf(rz, sz, stealth_w)
	var yaw: float = lerpf(ryaw, syaw, stealth_w)
	x = lerpf(x, bx, box_w)
	z = lerpf(z, bz, box_w)
	yaw = lerpf(yaw, byaw, box_w)

	# Al desplazarse, la base de apoyo se estrecha (las pisadas convergen hacia la línea media al trotar)
	var move_w: float = smoothstep(0.25, 1.4, speed) * (1.0 - box_w)
	x *= lerpf(1.0, lerpf(0.80, 0.50, _gait_run_w), move_w)
	z *= (1.0 - move_w * 0.85)
	# Avanzando en guardia los pies se escalonan menos: si no, el trasero queda estirado muy por detrás del cuerpo
	z *= 1.0 - 0.60 * box_w * smoothstep(0.35, 1.4, speed)
	yaw *= lerpf(1.0, 0.50, move_w * _gait_run_w)
	# Al golpear: el pie adelantado entra y el trasero se queda atrás empujando contra el suelo
	z = lerpf(z, -0.27 if i == 0 else 0.25, _strike_lunge_w)
	return Vector3(x, z, yaw)


## Puñetazo a mano limpia en curso (patadas, rodillazos, armas y golpes al suelo usan sus propios apoyos).
func _is_bare_punch_active() -> bool:
	if _has_weapon or not (_active_attack_socket in [&"hand_l", &"hand_r"]):
		return false
	var a: String = String(_active_attack_state)
	return not (a.contains("weapon") or a.contains("kick") or a.contains("knee") or a.contains("ground") or a.contains("stomp") or a.contains("shove") or a.contains("grab"))


func _update_strike_lunge(dt: float) -> void:
	var want: float = 0.0
	if _is_bare_punch_active():
		var u: float = clampf(_phase_elapsed / maxf(0.04, _phase_duration), 0.0, 1.0)
		match _combat_state:
			CombatEnums.CombatState.STARTUP:
				want = 0.55 + 0.45 * u
			CombatEnums.CombatState.ACTIVE:
				want = 1.0
			CombatEnums.CombatState.RECOVERY:
				want = 1.0 - smoothstep(0.35, 0.90, u)
	_strike_lunge_w = move_toward(_strike_lunge_w, want, (9.0 if want > _strike_lunge_w else 4.5) * dt)


func _ground_y_world_at_local(lp: Vector3, i: int, use_steps: bool) -> float:
	var gy: float = -lp.z * tan(_env_slope_pitch) + lp.x * tan(_env_slope_roll)
	if use_steps and (_on_stair_steps or absf(_foot_step_l_y) > 0.025 or absf(_foot_step_r_y) > 0.025):
		gy = _foot_step_l_y if i == 0 else _foot_step_r_y
	gy = clampf(gy, -0.45, 0.45)
	return (global_transform * Vector3(lp.x, gy, lp.z)).y


## Punto de aterrizaje predicho (mundo) para el pie `i`: posición del cuerpo al aterrizar + adelanto de media fase de apoyo.
func _compute_foot_target_world(i: int, t_remaining: float, lead_time: float, speed: float) -> Vector4:
	var rest: Vector3 = _rest_foot_local(i, speed)
	var dyaw: float = clampf(_angular_vel_y * t_remaining, -0.9, 0.9)
	var v_loc: Vector3 = Vector3(_local_velocity.x, 0.0, _local_velocity.z)
	var travel_t: float = t_remaining
	var landing_v: float = 1.0
	if speed > 0.05 and _uses_balance_steps():
		# El cuerpo empujado viene frenando: el pie va a donde estará de verdad, no a donde llegaría sin rozamiento
		var decel: float = clampf(-_local_accel.dot(v_loc) / speed, 0.0, 12.0)
		var t_brake: float = minf(t_remaining, speed / maxf(0.01, decel))
		travel_t = t_brake - 0.5 * decel * t_brake * t_brake / speed
		landing_v = clampf(1.0 - decel * t_remaining / speed, 0.0, 1.0)
	var disp: Vector3 = v_loc.rotated(Vector3.UP, dyaw * 0.5) * travel_t
	var lead: Vector3 = v_loc.rotated(Vector3.UP, dyaw) * lead_time * landing_v
	var max_lead: float = lerpf(0.50, 0.70, _gait_run_w) * lerpf(1.0, 0.80, _gait_stealth_w)
	if lead.length() > max_lead:
		lead = lead.normalized() * max_lead
	var rel_body: Vector3 = Vector3(rest.x, 0.0, rest.y) + lead.rotated(Vector3.UP, -dyaw)
	# Jamás cruzar las piernas: cada pie se mantiene en su carril lateral anatómico
	# (en guardia los pies nunca se juntan: se perdería la base)
	var lane: float = lerpf(0.035, 0.095, 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0))
	if i == 0:
		rel_body.x = clampf(rel_body.x, -0.42, -lane)
	else:
		rel_body.x = clampf(rel_body.x, lane, 0.42)
	var lp: Vector3 = disp + rel_body.rotated(Vector3.UP, dyaw)
	var wy: float = _ground_y_world_at_local(lp, i, false)
	var wp: Vector3 = global_transform * Vector3(lp.x, 0.0, lp.z)
	wp.y = wy + FOOT_ANKLE_H * _anim_world_scale()
	return Vector4(wp.x, wp.y, wp.z, _anim_world_yaw() + dyaw + rest.z)


func _init_feet_from_fk() -> void:
	var my_yaw: float = _anim_world_yaw()
	var sy: float = _anim_world_scale()
	for i: int in range(2):
		var ank: Node3D = ankle_l if i == 0 else ankle_r
		if ank == null:
			continue
		var p: Vector3 = ank.global_position
		var lp: Vector3 = to_local(p)
		var gy: float = _ground_y_world_at_local(lp, i, true)
		_ft_pos[i] = Vector3(p.x, gy + FOOT_ANKLE_H * sy, p.z)
		var f: Vector3 = -ank.global_transform.basis.z
		f.y = 0.0
		_ft_yaw[i] = atan2(-f.x, -f.z) if f.length_squared() > 0.0001 else my_yaw
		_ft_planted[i] = true
		_ft_t[i] = 1.0
		_ft_stance_time[i] = 0.30
		_ft_pitch[i] = 0.0
		_ft_from[i] = _ft_pos[i]
		_ft_target[i] = _ft_pos[i]
		_ft_target_yaw[i] = _ft_yaw[i]
		_ft_cyclic_swing[i] = false
	_idle_step_cooldown = 0.12
	_feet_ready = true


## Estados en los que el cuerpo es desplazado por una fuerza o un impulso y los pies deben perseguir al centro de masa.
func _uses_balance_steps() -> bool:
	return not _is_planted_stance and _combat_state in [
		CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY,
		CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.STRUCTURE_BROKEN, CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.DODGING, CombatEnums.CombatState.COUNTER_WHIFF,
	]


## Tiempo de adelanto del pie sobre el cuerpo. En pasos de equilibrio es el punto de captura del péndulo invertido:
## el pie debe caer a v·√(h/g) para que el centro de masa se detenga encima de él.
func _discrete_step_lead(speed: float) -> float:
	if _uses_balance_steps():
		return sqrt(0.92 / 9.8) * 0.36 * (1.0 - 0.75 * _strike_lunge_w)
	return clampf(speed / 0.30, 0.0, 1.0) * 0.12


func _begin_foot_swing(i: int, duration: float, lift: float, cyclic: bool, speed: float) -> void:
	_ft_planted[i] = false
	_ft_t[i] = 0.0
	_ft_dur[i] = clampf(duration, 0.10, 0.60)
	_ft_lift[i] = clampf(lift, 0.02, 0.42)
	_ft_cyclic_swing[i] = cyclic
	_ft_from[i] = _ft_pos[i]
	_ft_from_yaw[i] = _ft_yaw[i]
	var stance_dur: float = clampf(_gait_duty * _gait_cycle_t, 0.10, 1.2)
	var lead_t: float = stance_dur * _gait_lead_factor() if cyclic else _discrete_step_lead(speed)
	var tgt: Vector4 = _compute_foot_target_world(i, _ft_dur[i], lead_t, speed)
	_ft_target[i] = Vector3(tgt.x, tgt.y, tgt.z)
	_ft_target_yaw[i] = tgt.w


## Fracción del desplazamiento de apoyo que el pie aterriza POR DELANTE de la cadera
## (al caminar ~42%: el resto lo cubre el despegue de punta; al correr ~36%: se pisa bajo la cadera y se empuja largo atrás).
func _gait_lead_factor() -> float:
	var box_w: float = 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0)
	return lerpf(lerpf(0.485, 0.43, _gait_run_w), 0.46, box_w)


func _plant_foot(i: int, speed: float, move_ratio: float) -> void:
	_ft_planted[i] = true
	_ft_t[i] = 1.0
	_ft_stance_time[i] = 0.0
	_ft_pos[i] = _ft_target[i]
	_ft_yaw[i] = _ft_target_yaw[i]
	var imp: float = _footstep_intensity(speed, move_ratio) if _ft_cyclic_swing[i] else (0.26 if not _is_stealth_mode else 0.16)
	footstep_planted.emit(i == 0, imp)
	_apply_footstep_ground_impulse(i == 0, imp * (1.0 if _ft_cyclic_swing[i] else 0.55))


func _foot_rest_error_local(i: int, speed: float) -> float:
	var rest: Vector3 = _rest_foot_local(i, speed)
	var lp: Vector3 = to_local(_ft_pos[i])
	return Vector2(lp.x - rest.x, lp.z - rest.y).length()


static func _min_jerk(t: float) -> float:
	var tc: float = clampf(t, 0.0, 1.0)
	return tc * tc * tc * (10.0 + tc * (-15.0 + tc * 6.0))


func _update_foot_planner(dt: float, move_ratio: float) -> void:
	var speed: float = Vector2(_local_velocity.x, _local_velocity.z).length()
	var sy: float = _anim_world_scale()
	var my_yaw: float = _anim_world_yaw()
	var allow_steps: bool = _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING] and not _is_planted_stance
	_gait_cyclic = allow_steps and speed > (0.16 if _gait_cyclic else 0.26)
	_update_strike_lunge(dt)
	_stair_flat_w = move_toward(_stair_flat_w, 1.0 if _on_stair_steps else 0.0, 7.0 * dt)
	_gait_cyc_blend = move_toward(_gait_cyc_blend, 1.0 if _gait_cyclic else 0.0, (7.0 if _gait_cyclic else 4.0) * dt)
	if speed > 0.07:
		_compute_gait_stride(speed)
	var duty: float = _gait_duty
	var cyc_t: float = _gait_cycle_t
	var stance_dur: float = clampf(duty * cyc_t, 0.10, 1.2)
	var swing_dur: float = clampf((1.0 - duty) * cyc_t, 0.11, 0.50)
	var u_base: float = fposmod(_step_phase / TAU, 1.0)
	var box_w: float = 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0)
	var cyc_lift: float = lerpf(0.026 + 0.010 * speed, 0.12 + 0.032 * speed, _gait_run_w)
	cyc_lift = lerpf(cyc_lift, 0.055 + 0.015 * speed, _gait_stealth_w * (1.0 - _gait_sprint_w))
	cyc_lift = lerpf(cyc_lift, 0.05, box_w)
	var step_hold_lim: float = deg_to_rad(52.0)

	for i: int in range(2):
		var other: int = 1 - i
		var u: float = fposmod(u_base + (0.0 if i == 0 else 0.5), 1.0)
		if _ft_planted[i]:
			_ft_stance_time[i] += dt
			# En escalones físicos: la suela sigue la huella real medida bajo cada pie
			if _on_stair_steps or absf(_foot_step_l_y) > 0.025 or absf(_foot_step_r_y) > 0.025:
				var lp_s: Vector3 = to_local(_ft_pos[i])
				var gy_s: float = _ground_y_world_at_local(lp_s, i, true) + FOOT_ANKLE_H * sy
				_ft_pos[i].y = lerpf(_ft_pos[i].y, gy_s, 1.0 - exp(-12.0 * dt))
			# Pivote sobre la bola del pie si la cadera se tuerce más allá de lo anatómico
			var rel_yaw: float = wrapf(_ft_yaw[i] - my_yaw, -PI, PI)
			if absf(rel_yaw) > step_hold_lim:
				_ft_yaw[i] = my_yaw + clampf(rel_yaw, -step_hold_lim, step_hold_lim)
			if _gait_cyclic:
				var want_lift: bool = false
				var lift_dur: float = swing_dur
				if u >= duty and u < minf(0.995, duty + 0.32):
					if _ft_planted[other] or _gait_run_w > 0.35:
						want_lift = true
						lift_dur = clampf((1.0 - u) * cyc_t, 0.11, 0.50)
				if not want_lift and _ft_planted[other]:
					var stretch_lim: float = lerpf(0.70, 0.95, _gait_run_w) * lerpf(1.0, 0.82, _gait_stealth_w)
					if _foot_rest_error_local(i, speed) > stretch_lim:
						want_lift = true
						lift_dur = clampf(swing_dur * 0.8, 0.12, 0.30)
				# Solo cuenta como fuera de alcance si el cuerpo se aleja del pie (recién apoyado delante, el cuerpo ya va hacia él)
				var lp_f: Vector3 = to_local(_ft_pos[i])
				var trailing: bool = lp_f.x * _local_velocity.x + lp_f.z * _local_velocity.z < 0.0
				# La pierna trasera ya no alcanza el suelo: despega antes (nunca se arrastra ni se estira de forma imposible)
				if not want_lift and trailing and _ft_reach_deficit[i] > 0.035 and _ft_stance_time[i] > stance_dur * 0.55 and (_ft_planted[other] or _gait_run_w > 0.35):
					want_lift = true
					lift_dur = clampf(swing_dur, 0.11, 0.45)
				# Cambio brusco de dirección: el apoyo quedó fuera de alcance, sale ya aunque el otro pie esté por aterrizar
				if not want_lift and trailing and _ft_reach_deficit[i] > 0.05 and (_ft_planted[other] or _ft_t[other] > 0.45):
					want_lift = true
					lift_dur = 0.17
				if want_lift:
					_begin_foot_swing(i, lift_dur, cyc_lift, true, speed)
		else:
			var adv: float = dt / maxf(0.08, _ft_dur[i])
			# Re-sincronizar suavemente con la fase global si el pie se retrasó (sin jamás dar saltos bruscos de velocidad)
			if _gait_cyclic and _ft_cyclic_swing[i] and u < duty * 0.45 and _ft_t[i] > 0.35:
				adv *= 1.38
			# Al frenar, el pie que venía en el aire baja enseguida a buscar el suelo en vez de quedarse flotando
			if not _gait_cyclic and _ft_cyclic_swing[i]:
				adv *= 1.7
				_ft_lift[i] *= exp(-7.0 * dt)
			_ft_t[i] = minf(1.0, _ft_t[i] + adv)
			var t_rem: float = (1.0 - _ft_t[i]) * _ft_dur[i]
			var lead_t: float = stance_dur * _gait_lead_factor() if _gait_cyclic else _discrete_step_lead(speed)
			var tgt: Vector4 = _compute_foot_target_world(i, t_rem, lead_t, speed)
			var k_t: float = 1.0 - exp(-26.0 * dt)
			_ft_target[i] = _ft_target[i].lerp(Vector3(tgt.x, tgt.y, tgt.z), k_t)
			_ft_target_yaw[i] = lerp_angle(_ft_target_yaw[i], tgt.w, k_t)
			# Al despegar, el tobillo ya viene rodando hacia delante: el pie sale rápido y nunca se queda colgado detrás
			var s: float = _min_jerk(_ft_t[i])
			if _ft_cyclic_swing[i]:
				var t_w: float = pow(_ft_t[i], lerpf(0.90, 0.93, _gait_run_w))
				s = t_w * t_w * (3.0 - 2.0 * t_w)
			var pos: Vector3 = _ft_from[i].lerp(_ft_target[i], s)
			pos.y += _ft_lift[i] * sy * sin(PI * pow(_ft_t[i], 0.78))
			_ft_pos[i] = pos
			_ft_yaw[i] = lerp_angle(_ft_from_yaw[i], _ft_target_yaw[i], s)
			if _ft_t[i] >= 1.0:
				_plant_foot(i, speed, move_ratio)

	if _uses_balance_steps():
		_update_balance_steps(speed)

	# Pasos discretos de equilibrio: reposo, frenada, arrastre lento o giro en el sitio
	if not _gait_cyclic and allow_steps:
		_idle_step_cooldown = maxf(0.0, _idle_step_cooldown - dt)
		if _ft_planted[0] and _ft_planted[1] and _idle_step_cooldown <= 0.0:
			var best_i: int = -1
			var best_score: float = 1.0
			var best_err: float = 0.0
			for i2: int in range(2):
				var lead_t2: float = clampf(speed / 0.30, 0.0, 1.0) * 0.14
				var tg2: Vector4 = _compute_foot_target_world(i2, 0.25, lead_t2, speed)
				var lp_cur: Vector3 = to_local(_ft_pos[i2])
				var lp_tg: Vector3 = to_local(Vector3(tg2.x, tg2.y, tg2.z))
				var pos_err: float = Vector2(lp_cur.x - lp_tg.x, lp_cur.z - lp_tg.z).length()
				var yaw_err: float = absf(angle_difference(_ft_yaw[i2], tg2.w))
				var score: float = pos_err / 0.10 + yaw_err / deg_to_rad(24.0)
				if score > best_score:
					best_score = score
					best_i = i2
					best_err = pos_err
			if best_i >= 0:
				var d_err: float = clampf(best_err / 0.30, 0.0, 1.0)
				_begin_foot_swing(best_i, lerpf(0.24, 0.30, d_err), lerpf(0.045, 0.085, d_err), false, speed)
				_idle_step_cooldown = 0.04

	# Rodamiento talón -> planta -> punta (heel-strike, apoyo plano, despegue de punta)
	var run_w: float = _gait_run_w
	var strike_pitch: float = deg_to_rad(lerpf(lerpf(27.0, 5.0, run_w), 6.0, _gait_stealth_w)) * (1.0 - box_w * 0.7)
	var toe_pitch: float = deg_to_rad(lerpf(lerpf(56.0, 58.0, run_w), 34.0, _gait_stealth_w)) * (1.0 - box_w * 0.35)
	toe_pitch *= lerpf(0.55, 1.0, smoothstep(0.4, 1.4, speed)) * (1.0 - 0.75 * clampf(_local_velocity.z / maxf(0.3, speed), 0.0, 1.0))
	# En escalones se pisa con la planta entera, sin entrar de talón
	strike_pitch *= 1.0 - 0.85 * _stair_flat_w
	toe_pitch *= 1.0 - 0.35 * _stair_flat_w
	var rise_start: float = lerpf(0.46, 0.38, run_w)
	for i3: int in range(2):
		var target_pitch: float = 0.0
		if _ft_planted[i3]:
			var p: float = clampf(_ft_stance_time[i3] / stance_dur, 0.0, 1.0)
			if p < 0.14:
				target_pitch = strike_pitch * (1.0 - smoothstep(0.0, 0.14, p)) * (1.0 - run_w * 0.6)
			elif p > rise_start:
				# El talón se despega poco a poco y acelera hasta el empuje final de la punta
				var rise: float = clampf((p - rise_start) / (1.0 - rise_start), 0.0, 1.0)
				target_pitch = -toe_pitch * rise * rise * (1.6 - 0.6 * rise)
			target_pitch *= _gait_cyc_blend
		elif _ft_cyclic_swing[i3]:
			# Punta colgando tras el empuje, pie nivelado al pasar bajo la cadera y talón por delante al llegar
			var hang: float = -toe_pitch * lerpf(1.05, 1.45, run_w)
			target_pitch = lerpf(hang, strike_pitch, smoothstep(0.14, 0.86, _ft_t[i3])) * _gait_cyc_blend
		else:
			target_pitch = -0.10 * sin(PI * _ft_t[i3])
		# Al golpear, el talón trasero se levanta y empuja desde la punta: la cadera avanza sin hundirse
		if i3 == 1 and _strike_lunge_w > 0.0:
			target_pitch = lerpf(target_pitch, deg_to_rad(-34.0), _strike_lunge_w)
		_ft_pitch[i3] = lerpf(_ft_pitch[i3], target_pitch, 1.0 - exp(-42.0 * dt))

	# Péndulo invertido al caminar: la cadera baja en el doble apoyo y sube al pasar sobre la pierna casi recta.
	# Masa-resorte al correr: se hunde a mitad del apoyo y sube en la fase de vuelo.
	var bob: float = 0.0
	if _gait_cyclic:
		var ph: float = _step_phase
		var sp_w: float = clampf(speed / 1.6, 0.0, 1.15)
		var walk_bob: float = 0.004 - 0.002 * sp_w - 0.014 * sp_w * cos(2.0 * (ph - 0.05 * TAU))
		var run_bob: float = 0.026 - 0.026 * cos(2.0 * (ph - 0.5 * duty * TAU))
		bob = lerpf(walk_bob, run_bob, run_w)
		bob = lerpf(bob, -0.010 * cos(2.0 * (ph - 0.05 * TAU)), maxf(box_w, _gait_stealth_w * (1.0 - _gait_sprint_w)))
	_gait_pelvis_bob = lerpf(_gait_pelvis_bob, bob * _gait_cyc_blend, 1.0 - exp(-30.0 * dt))


## Pasos de recuperación: cuando el centro de masa se escapa de la base de apoyo, el pie más retrasado sale a buscarlo.
## La urgencia (velocidad del cuerpo) acorta el paso en el tiempo y permite solapar los dos pies al salir despedido.
func _update_balance_steps(speed: float) -> void:
	var urgency: float = clampf(speed / 3.6, 0.0, 1.0)
	var swing_t: float = lerpf(0.24, 0.12, urgency)
	# El paso del golpe va con el puño: el pie delantero pisa al impactar y el trasero recoge la distancia detrás
	var striking: bool = _strike_lunge_w > 0.3
	if striking:
		swing_t = minf(swing_t, 0.14)
	var worst: int = -1
	var worst_err: float = lerpf(0.13, 0.09, urgency)
	for i: int in range(2):
		if not _ft_planted[i]:
			continue
		var other: int = 1 - i
		if not _ft_planted[other] and ((urgency < 0.70 and not striking) or _ft_t[other] < (lerpf(0.85, 0.30, urgency) if striking else 0.55)):
			continue
		var tg: Vector4 = _compute_foot_target_world(i, swing_t, _discrete_step_lead(speed), speed)
		var err: float = Vector2(tg.x - _ft_pos[i].x, tg.z - _ft_pos[i].z).length()
		if err > worst_err:
			worst_err = err
			worst = i
			# Entrando a golpear abre el paso el pie delantero; el trasero empuja y recoge después
			if i == 0 and striking and _local_velocity.z < -0.4:
				break
	if worst >= 0:
		_begin_foot_swing(worst, swing_t, lerpf(0.05, 0.10, clampf(worst_err / 0.6, 0.0, 1.0)), false, speed)


## Posición final del tobillo (mundo) aplicando el rodamiento del pie sobre talón o bola según el pitch.
func _foot_ankle_world(i: int) -> Vector3:
	var anchor: Vector3 = _ft_pos[i]
	var pitch: float = _ft_pitch[i]
	if absf(pitch) < 0.0005:
		return anchor
	var s: float = _anim_world_scale()
	var yb: Basis = Basis(Vector3.UP, _ft_yaw[i])
	var pivot_local: Vector3 = FOOT_HEEL_OFF if pitch > 0.0 else FOOT_BALL_OFF
	var rot_rel: Vector3 = Basis(Vector3.RIGHT, pitch) * (-pivot_local)
	return anchor + yb * ((pivot_local + rot_rel) * s)


func _update_leg_ik(dt: float, move_ratio: float) -> void:
	if not _built or pelvis == null or hip_l == null or hip_r == null:
		return
	var target_w: float = _compute_leg_ik_target_weight()
	if target_w > 0.01 and not _feet_ready:
		_init_feet_from_fk()
	var w_rate: float = 9.0 if target_w > _leg_ik_weight else 12.0
	_leg_ik_weight = move_toward(_leg_ik_weight, target_w, w_rate * dt)
	if _leg_ik_weight <= 0.001:
		_feet_ready = false
		_ik_pelvis_offset = lerpf(_ik_pelvis_offset, 0.0, 1.0 - exp(-10.0 * dt))
		_gait_pelvis_bob = lerpf(_gait_pelvis_bob, 0.0, 1.0 - exp(-10.0 * dt))
		_leg_prev_rot.clear()
		return

	_update_foot_planner(dt, move_ratio)

	# Alcance real de las piernas plantadas: baja la pelvis lo justo para no estirar la rodilla de forma robótica
	var reach: float = (LEG_THIGH_LEN + LEG_SHIN_LEN) * 0.972
	var pel_b: Basis = pelvis.transform.basis.orthonormalized()
	var max_pel_y: float = INF
	var ankles_local: Array[Vector3] = []
	var box_w2: float = 0.0 if _is_sprinting else clampf(_combat_readiness, 0.0, 1.0)
	var max_drop: float = lerpf(0.12, lerpf(lerpf(0.05, 0.045, _gait_run_w), 0.10, _gait_stealth_w), _gait_cyc_blend)
	max_drop = lerpf(max_drop, 0.08, box_w2 * _gait_cyc_blend)
	for i: int in range(2):
		var a_loc: Vector3 = to_local(_foot_ankle_world(i))
		ankles_local.append(a_loc)
		_ft_reach_deficit[i] = 0.0
		var support: bool = _ft_planted[i] or _ft_t[i] > 0.86
		if not support:
			continue
		var hip_off: Vector3 = pel_b * (hip_l.position if i == 0 else hip_r.position)
		var hx: float = pelvis.position.x + hip_off.x - a_loc.x
		var hz: float = pelvis.position.z + hip_off.z - a_loc.z
		var vert: float = sqrt(maxf(0.0016, reach * reach - (hx * hx + hz * hz)))
		var need_pel_y: float = a_loc.y + vert - hip_off.y
		max_pel_y = minf(max_pel_y, need_pel_y)
		_ft_reach_deficit[i] = maxf(0.0, (pelvis.position.y - max_drop) - need_pel_y)
	var off_target: float = 0.0
	if max_pel_y < INF:
		# En marcha, el último ajuste de altura lo hace el esqueleto con el largo real de sus piernas (sin bajar dos veces)
		off_target = clampf(max_pel_y - pelvis.position.y, -max_drop * lerpf(1.0, 0.20, _gait_cyc_blend), 0.0)
	# Bajar es inmediato (la pierna de apoyo nunca se queda corta); recuperar altura es suave y orgánico
	var off_rate: float = 60.0 if off_target < _ik_pelvis_offset else 14.0
	_ik_pelvis_offset = lerpf(_ik_pelvis_offset, off_target, 1.0 - exp(-off_rate * dt))
	_ik_pelvis_applied = (_ik_pelvis_offset + _gait_pelvis_bob) * _leg_ik_weight
	pelvis.position.y += _ik_pelvis_applied

	var my_yaw: float = _anim_world_yaw()
	for i2: int in range(2):
		var rel_yaw: float = wrapf(_ft_yaw[i2] - my_yaw, -PI, PI)
		_solve_leg_ik(i2, ankles_local[i2], rel_yaw, _ft_pitch[i2], dt)


## IK analítico exacto de 2 huesos (cadera-rodilla-tobillo) con polo de rodilla alineado sobre la punta del pie.
func _solve_leg_ik(i: int, target_local: Vector3, foot_rel_yaw: float, foot_pitch: float, dt: float) -> void:
	var hip_n: Node3D = hip_l if i == 0 else hip_r
	var knee_n: Node3D = knee_l if i == 0 else knee_r
	var ankle_n: Node3D = ankle_l if i == 0 else ankle_r
	if hip_n == null or knee_n == null or ankle_n == null:
		return
	var side: float = -1.0 if i == 0 else 1.0
	var pel_b: Basis = pelvis.transform.basis.orthonormalized()
	var hip_pos: Vector3 = pelvis.transform * hip_n.position
	var d: Vector3 = target_local - hip_pos
	var dist: float = d.length()
	if dist < 0.0001:
		return
	var l1: float = LEG_THIGH_LEN
	var l2: float = LEG_SHIN_LEN
	var max_leg: float = l1 + l2
	var soft_start: float = max_leg * 0.935
	var soft_cap: float = max_leg * 0.992
	var dist_c: float = clampf(dist, 0.20, soft_cap)
	if dist > soft_start:
		var span: float = soft_cap - soft_start
		dist_c = soft_start + span * tanh((dist - soft_start) / span)
	var d_hat: Vector3 = d / dist
	var foot_fwd: Vector3 = Vector3(-sin(foot_rel_yaw), 0.0, -cos(foot_rel_yaw))
	var pole: Vector3 = (foot_fwd + Vector3(side * 0.10, 0.0, 0.0)).normalized()
	var n: Vector3 = d_hat.cross(pole)
	if n.length_squared() < 0.00001:
		n = pel_b.x
	n = n.normalized()
	var cos_a: float = clampf((l1 * l1 + dist_c * dist_c - l2 * l2) / (2.0 * l1 * dist_c), -1.0, 1.0)
	var thigh_dir: Vector3 = d_hat.rotated(n, acos(cos_a))
	var cos_k: float = clampf((l1 * l1 + l2 * l2 - dist_c * dist_c) / (2.0 * l1 * l2), -1.0, 1.0)
	var flex: float = PI - acos(cos_k)

	var y_ax: Vector3 = -thigh_dir
	var x_ax: Vector3 = (n - y_ax * n.dot(y_ax)).normalized()
	var z_ax: Vector3 = x_ax.cross(y_ax)
	var hip_global: Basis = Basis(x_ax, y_ax, z_ax)
	var hip_e: Vector3 = (pel_b.inverse() * hip_global).get_euler()
	hip_e.x = clampf(hip_e.x, deg_to_rad(-60.0), deg_to_rad(125.0))
	hip_e.y = clampf(hip_e.y, deg_to_rad(-55.0), deg_to_rad(55.0))
	hip_e.z = clampf(hip_e.z, deg_to_rad(-45.0), deg_to_rad(45.0))
	var knee_e: Vector3 = Vector3(-flex, 0.0, 0.0)
	var hip_applied: Basis = pel_b * Basis.from_euler(hip_e)
	var knee_global: Basis = hip_applied * Basis.from_euler(knee_e)
	var foot_b: Basis = Basis(Vector3.UP, foot_rel_yaw) * Basis(Vector3.RIGHT, foot_pitch)
	var ankle_e: Vector3 = (knee_global.inverse() * foot_b).get_euler()
	ankle_e.x = clampf(ankle_e.x, deg_to_rad(-55.0), deg_to_rad(58.0))
	ankle_e.y = clampf(ankle_e.y, deg_to_rad(-35.0), deg_to_rad(35.0))
	ankle_e.z = clampf(ankle_e.z, deg_to_rad(-28.0), deg_to_rad(28.0))

	var w: float = _leg_ik_weight
	var nodes: Array[Node3D] = [hip_n, knee_n, ankle_n]
	var eulers: Array[Vector3] = [hip_e, knee_e, ankle_e]
	var is_planted_leg: bool = _ft_planted[i]
	var land_lock: float = smoothstep(0.62, 0.94, _ft_t[i])
	var swing_alpha: float = lerpf(1.0 - exp(-40.0 * dt), 1.0, land_lock)
	for j: int in range(3):
		var key: StringName = LEG_IK_KEYS[i * 3 + j]
		var nd: Node3D = nodes[j]
		var sp: Vector3 = nd.rotation
		var ik: Vector3 = eulers[j]
		var out: Vector3 = Vector3(lerp_angle(sp.x, ik.x, w), lerp_angle(sp.y, ik.y, w), lerp_angle(sp.z, ik.z, w))
		var prev: Vector3 = _leg_prev_rot.get(key, out) as Vector3
		if not is_planted_leg and swing_alpha < 0.999:
			out = Vector3(lerp_angle(prev.x, out.x, swing_alpha), lerp_angle(prev.y, out.y, swing_alpha), lerp_angle(prev.z, out.z, swing_alpha))
		nd.rotation = out
		if _springs.has(key):
			var entry: Dictionary = _springs[key] as Dictionary
			entry["vel"] = ((out - prev) / maxf(0.004, dt)).limit_length(30.0)
		_leg_prev_rot[key] = out


## Overlay de acoplamiento físico completo al arrancar, frenar, girar, estar en el aire o absorber un aterrizaje.
func _apply_expressive_kinetic_overlay(p: Dictionary, move_ratio: float) -> void:
	# 1. Empuje real al arrancar desde quieto (cadera y pecho se inclinan hacia la aceleración)
	if _start_push_weight > 0.02:
		var sp: float = _start_push_weight
		var acc_fwd: float = clampf(-_local_accel.z / 7.0, -1.0, 1.0)
		var acc_lat: float = clampf(_local_accel.x / 7.0, -1.0, 1.0)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(acc_lat * 0.032 * sp, -0.026 * sp, -absf(acc_fwd) * 0.028 * sp)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-5.5 * acc_fwd * sp, 0.0, -4.5 * acc_lat * sp)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-4.5 * acc_fwd * sp, 0.0, -3.5 * acc_lat * sp)
		p["head"] = (p["head"] as Vector3) + Vector3(4.5 * acc_fwd * sp, 0.0, 2.5 * acc_lat * sp)

	# 2. Frenada física y asentamiento (flexión de rodillas, contra-inclinación y brazos equilibrando)
	if _brake_recoil > 0.02:
		var br: float = _brake_recoil
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.052 * br, 0.034 * br)
		p["waist"] = (p["waist"] as Vector3) + Vector3(3.0 * br, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(2.0 * br, 0.0, 0.0)
		p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(11.0 * br, 0.0, -3.0 * br)
		p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(8.0 * br, 0.0, 3.0 * br)
		p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-18.0 * br, 0.0, 0.0)
		p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-16.0 * br, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(2.0 * br, 0.0, -9.0 * br)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(2.0 * br, 0.0, 9.0 * br)

	# 3. En el aire (salto o caída desde escalón/borde): piernas anticipan suelo y brazos abren en equilibrio
	if _is_airborne and not is_parkour_airborne():
		var fall_w: float = clampf(-_airborne_vel_y / 5.0, -0.4, 1.0)
		var rise_w: float = clampf(_airborne_vel_y / 5.0, 0.0, 1.0)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-8.0 * maxf(0.0, fall_w) + 6.0 * rise_w, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-6.0 * maxf(0.0, fall_w) + 5.0 * rise_w, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(14.0, 0.0, -24.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(14.0, 0.0, 24.0)
		p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(18.0 + 20.0 * rise_w, 0.0, -4.0)
		p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-34.0 - 26.0 * rise_w, 0.0, 0.0)
		p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(10.0 + 14.0 * rise_w, 0.0, 4.0)
		p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-24.0 - 20.0 * rise_w, 0.0, 0.0)

	# 4. Compresión elástica de aterrizaje (absorbe el peso con cadera, rodillas, tobillos y brazos)
	if _landing_squash > 0.02:
		var ls: float = _landing_squash
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.14 * ls, -0.03 * ls)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-14.0 * ls, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-10.0 * ls, 0.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(10.0 * ls, 0.0, 0.0)
		p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(24.0 * ls, 4.0 * ls, -5.0 * ls)
		p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(22.0 * ls, -4.0 * ls, 5.0 * ls)
		p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-42.0 * ls, 0.0, 0.0)
		p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-40.0 * ls, 0.0, 0.0)
		p["ankle_l"] = (p["ankle_l"] as Vector3) + Vector3(18.0 * ls, 0.0, 0.0)
		p["ankle_r"] = (p["ankle_r"] as Vector3) + Vector3(18.0 * ls, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(10.0 * ls, 0.0, -14.0 * ls)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(10.0 * ls, 0.0, 14.0 * ls)

	# 5. Anticipación orgánica de cabeza y mirada al girar en el sitio
	if _turn_step_weight > 0.05 and move_ratio < 0.12:
		var tw: float = _turn_step_weight * _turn_step_dir
		p["chest"] = (p["chest"] as Vector3) + Vector3(0.0, tw * 3.0, 0.0)
		p["neck"] = (p["neck"] as Vector3) + Vector3(0.0, tw * 3.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(0.0, tw * 4.0, 0.0)


## Capa procedural estilo GTA 6 / RAGE 9:
## Adapta continuamente postura, balanceo, hombros y extremidades a escaleras/pendientes, paredes cercanas,
## evasión fluida de cuerpos ("shoulder-dip"), contraposto único de espera y micro-reflejo ante golpes entrantes.
func _apply_gta6_environment_motion_overlay(p: Dictionary, move_ratio: float) -> void:
	var w_loco: float = _get_wounded_loco_weight()
	var is_moving: bool = move_ratio > 0.10

	# 1. CONTRAPOSTO NATURAL Y PERSONALIDAD ÚNICA EN REPOSO (elimina rigidez de maniquí simétrico)
	if not is_moving and _combat_readiness < 0.35 and w_loco < 0.35 and not _is_stealth_mode:
		var shift_wave: float = sin(_time * 0.58 + _persona_seed) * 0.72 + sin(_time * 0.23 + _persona_seed * 1.7) * 0.28
		var relax_w: float = (1.0 - _combat_readiness * 2.4) * (1.0 - w_loco * 2.0)
		if relax_w > 0.05:
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(shift_wave * 0.032 * relax_w, -absf(shift_wave) * 0.012 * relax_w, 0.0)
			p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, shift_wave * 4.5 * relax_w, -shift_wave * 4.2 * relax_w)
			p["waist"] = (p["waist"] as Vector3) + Vector3(-_persona_slouch_deg * 0.55 * relax_w, -shift_wave * 3.2 * relax_w, shift_wave * 3.8 * relax_w)
			p["chest"] = (p["chest"] as Vector3) + Vector3(-_persona_slouch_deg * 0.45 * relax_w, -shift_wave * 2.5 * relax_w, shift_wave * 2.4 * relax_w)
			# Suavizar ligeramente la rodilla del lado descargado
			var soft_l: float = maxf(0.0, shift_wave) * relax_w
			var soft_r: float = maxf(0.0, -shift_wave) * relax_w
			p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(soft_l * 7.5, soft_l * 4.0, -soft_l * 3.0)
			p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-soft_l * 13.0, 0.0, 0.0)
			p["ankle_l"] = (p["ankle_l"] as Vector3) + Vector3(soft_l * 5.5, 0.0, 0.0)
			p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(soft_r * 7.5, -soft_r * 4.0, soft_r * 3.0)
			p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-soft_r * 13.0, 0.0, 0.0)
			p["ankle_r"] = (p["ankle_r"] as Vector3) + Vector3(soft_r * 5.5, 0.0, 0.0)

	# 2. CURVA A LA CARRERA: solo corriendo se carga un poco el cuerpo hacia dentro. Andando, en guardia o en el sitio se
	# gira erguido sobre el propio eje: el ratón mueve el cuerpo muy rápido y cualquier peralte ahí parece una caída
	if is_moving and _gait_sprint_w > 0.01:
		var curve: float = clampf(_smoothed_angular_vel * 1.1, -3.5, 3.5) * _gait_sprint_w * clampf(move_ratio, 0.0, 1.0)
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, 0.0, -curve * 0.6)
		p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, 0.0, -curve * 0.4)

	# 3. ADAPTACIÓN BIOMECÁNICA A ESCALERAS Y PENDIENTES REALES (`_env_slope_pitch`, `_env_slope_roll`)
	var sp: float = _env_slope_pitch
	var sr: float = _env_slope_roll
	if absf(sp) > 0.04 or absf(sr) > 0.04:
		var up_w: float = clampf(sp / 0.48, 0.0, 1.0)
		var dn_w: float = clampf(-sp / 0.48, 0.0, 1.0)
		# En rampas lisas inclinamos tobillos a la pendiente; en escalones planos (`_on_stair_steps`) la suela apoya horizontal
		if not _on_stair_steps:
			var slope_pitch_deg: float = clampf(rad_to_deg(sp) * 0.72, -18.0, 18.0)
			var slope_roll_deg: float = clampf(rad_to_deg(sr) * 0.55, -12.0, 12.0)
			p["ankle_l"] = (p["ankle_l"] as Vector3) + Vector3(slope_pitch_deg, 0.0, slope_roll_deg)
			p["ankle_r"] = (p["ankle_r"] as Vector3) + Vector3(slope_pitch_deg, 0.0, slope_roll_deg)
		# Subiendo escalera: fuerte impulso del tronco hacia la pendiente, rodillas altas, mirada arriba y braceo rítmico
		var free_arms_stairs: float = (1.0 - _combat_readiness) * clampf(move_ratio * 1.4, 0.0, 1.0)
		var stair_cyc: float = cos(_step_phase)
		var stair_step_bounce: float = absf(sin(_step_phase)) * clampf(move_ratio * 1.2, 0.0, 1.0)
		if up_w > 0.02:
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.018 * up_w + 0.022 * stair_step_bounce * up_w, -0.056 * up_w)
			p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(-4.0 * up_w, -stair_cyc * 6.0 * up_w * move_ratio, sin(_step_phase) * 4.0 * up_w * move_ratio)
			p["waist"] = (p["waist"] as Vector3) + Vector3(-10.0 * up_w, stair_cyc * 5.0 * up_w * move_ratio, 0.0)
			p["chest"] = (p["chest"] as Vector3) + Vector3(-6.0 * up_w, stair_cyc * 7.5 * up_w * move_ratio, 0.0)
			p["neck"] = (p["neck"] as Vector3) + Vector3(7.0 * up_w, 0.0, 0.0)
			p["head"] = (p["head"] as Vector3) + Vector3(5.0 * up_w, 0.0, 0.0)
			p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(26.0 * up_w, 0.0, 0.0)
			p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(26.0 * up_w, 0.0, 0.0)
			p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-32.0 * up_w, 0.0, 0.0)
			p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-32.0 * up_w, 0.0, 0.0)
			if free_arms_stairs > 0.08:
				p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3((6.0 - stair_cyc * 12.0) * up_w * free_arms_stairs, 0.0, -4.0 * up_w * free_arms_stairs)
				p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(14.0 * up_w * free_arms_stairs, 0.0, 0.0)
				if not _has_weapon:
					p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3((6.0 + stair_cyc * 12.0) * up_w * free_arms_stairs, 0.0, 4.0 * up_w * free_arms_stairs)
					p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(14.0 * up_w * free_arms_stairs, 0.0, 0.0)
		# Bajando escalera: cuerpo echado atrás con control, rodillas amortiguando con resorte y brazos equilibrando afuera
		if dn_w > 0.02:
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.082 * dn_w - 0.024 * stair_step_bounce * dn_w, 0.048 * dn_w)
			p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(6.0 * dn_w, 0.0, sin(_step_phase) * 3.5 * dn_w * move_ratio)
			p["waist"] = (p["waist"] as Vector3) + Vector3(14.5 * dn_w, 0.0, 0.0)
			p["chest"] = (p["chest"] as Vector3) + Vector3(10.5 * dn_w, 0.0, 0.0)
			p["neck"] = (p["neck"] as Vector3) + Vector3(-17.0 * dn_w, 0.0, 0.0)
			p["head"] = (p["head"] as Vector3) + Vector3(-15.0 * dn_w, 0.0, 0.0)
			p["knee_l"] = (p["knee_l"] as Vector3) + Vector3((-30.0 - 12.0 * stair_step_bounce) * dn_w, 0.0, 0.0)
			p["knee_r"] = (p["knee_r"] as Vector3) + Vector3((-30.0 - 12.0 * stair_step_bounce) * dn_w, 0.0, 0.0)
			if free_arms_stairs > 0.08:
				p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(-6.0 * dn_w * free_arms_stairs, 0.0, -14.0 * dn_w * free_arms_stairs)
				p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(20.0 * dn_w * free_arms_stairs, 0.0, 0.0)
				if not _has_weapon:
					p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(-6.0 * dn_w * free_arms_stairs, 0.0, 14.0 * dn_w * free_arms_stairs)
					p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(20.0 * dn_w * free_arms_stairs, 0.0, 0.0)

	# 4. CONCIENCIA DE PAREDES Y PASILLOS ESTRECHOS (evita clipping de brazos cuando no está apoyado fuera de combate)
	var wall_diff: float = _env_wall_r - _env_wall_l # +1 pared derecha, -1 pared izquierda
	var wall_side_max: float = maxf(_env_wall_l, _env_wall_r)
	var brace_any: float = maxf(_env_brace_weight_l, _env_brace_weight_r)
	if wall_side_max > 0.14 and _door_push_weight < 0.25 and brace_any < 0.22:
		# Inclina ligeramente el torso separándose de la pared y mete el codo del lado del muro
		p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, -wall_diff * 5.0, wall_diff * 5.5)
		p["chest"] = (p["chest"] as Vector3) + Vector3(0.0, -wall_diff * 6.5, wall_diff * 4.5)
		if _env_wall_l > 0.20:
			var wl: float = _env_wall_l
			p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(wl * 14.0, -wl * 10.0, wl * 11.0)
			p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(wl * 26.0, 0.0, 0.0)
		if _env_wall_r > 0.20 and not _has_weapon:
			var wr: float = _env_wall_r
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(wr * 14.0, wr * 10.0, -wr * 11.0)
			p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(wr * 26.0, 0.0, 0.0)

	# 5. SHOULDER-DIP FLUIDO AL PASAR JUNTO A OTROS PERSONAJES (fluidez GTA 6 entre NPCs)
	if _env_crowd_w > 0.12 and _combat_readiness < 0.60 and is_moving:
		var cw: float = _env_crowd_w * (1.0 - _combat_readiness * 0.7)
		var cs: float = _env_crowd_side # -1 persona a la izq, +1 persona a la der
		p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, cs * 13.0 * cw, cs * 5.0 * cw)
		p["chest"] = (p["chest"] as Vector3) + Vector3(0.0, cs * 18.0 * cw, cs * 6.0 * cw)
		p["neck"] = (p["neck"] as Vector3) + Vector3(0.0, -cs * 14.0 * cw, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(0.0, -cs * 16.0 * cw, 0.0)
		var tuck_sh: String = "shoulder_l" if cs < 0.0 else "shoulder_r"
		var tuck_el: String = "elbow_l" if cs < 0.0 else "elbow_r"
		p[tuck_sh] = (p[tuck_sh] as Vector3) + Vector3(8.0 * cw, cs * 12.0 * cw, -cs * 10.0 * cw)
		p[tuck_el] = (p[tuck_el] as Vector3) + Vector3(24.0 * cw, 0.0, 0.0)

	# 6. MICRO-REFLEJO HUMANO ANTE GOLPE ENTRANTE INMINENTE (tuck de mentón + subida defensiva de hombros)
	if _env_flinch_w > 0.14 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING]:
		var fw: float = _env_flinch_w
		var fs: float = _env_flinch_side
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(-fs * 0.032 * fw, -0.028 * fw, 0.020 * fw)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-4.5 * fw, -fs * 6.0 * fw, -fs * 5.5 * fw)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-5.0 * fw, -fs * 7.5 * fw, -fs * 5.5 * fw)
		p["neck"] = (p["neck"] as Vector3) + Vector3(-6.0 * fw, fs * 6.0 * fw, fs * 4.0 * fw)
		p["head"] = (p["head"] as Vector3) + Vector3(-8.5 * fw, fs * 7.0 * fw, fs * 4.5 * fw)
		p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(4.0 * fw, -4.0 * fw, -6.0 * fw)
		p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(4.0 * fw, 4.0 * fw, 6.0 * fw)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(10.0 * fw, -6.0 * fw, 6.0 * fw)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(14.0 * fw, 0.0, 0.0)
		if not _has_weapon:
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(10.0 * fw, 6.0 * fw, -6.0 * fw)
			p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(14.0 * fw, 0.0, 0.0)


## Foot-IK analítico real escalón por escalón:
## Baja la pelvis para que el pie inferior apoye firme en el escalón de abajo y flexiona cadera/rodilla del pie superior
## con tobillo horizontal para escalar y pisar cada escalón de forma independiente (tanto quieto como caminando/peleando).
func _apply_stair_foot_step_ik(p: Dictionary, move_ratio: float) -> void:
	if not _on_stair_steps and absf(_foot_step_l_y) < 0.025 and absf(_foot_step_r_y) < 0.025:
		return
	var sl: float = _foot_step_l_y
	var sr: float = _foot_step_r_y
	var min_step: float = minf(sl, sr)
	var pelvis_drop: float = minf(0.0, min_step) * 0.86
	p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, pelvis_drop, 0.0)

	var lift_l: float = clampf(sl - pelvis_drop, 0.0, 0.42)
	var lift_r: float = clampf(sr - pelvis_drop, 0.0, 0.42)

	# Al subir escalones en movimiento, elevar más la rodilla del pie en fase de avance para librar la contrahuella
	var climb_clear_l: float = 0.0
	var climb_clear_r: float = 0.0
	if _on_stair_steps and move_ratio > 0.12 and _env_slope_pitch > 0.08:
		var u_l: float = fposmod(_step_phase / TAU, 1.0)
		var u_r: float = fposmod(u_l + 0.5, 1.0)
		if u_l >= 0.54 and u_l <= 0.95:
			climb_clear_l = sin(((u_l - 0.54) / 0.41) * PI) * 0.22 * move_ratio
		if u_r >= 0.54 and u_r <= 0.95:
			climb_clear_r = sin(((u_r - 0.54) / 0.41) * PI) * 0.22 * move_ratio

	var tot_l: float = clampf(lift_l + climb_clear_l, 0.0, 0.46)
	var tot_r: float = clampf(lift_r + climb_clear_r, 0.0, 0.46)

	if tot_l > 0.008:
		var hl: Vector3 = p["hip_l"] as Vector3
		var kl: Vector3 = p["knee_l"] as Vector3
		var al: Vector3 = p["ankle_l"] as Vector3
		hl.x = clampf(hl.x + tot_l * 136.0, -35.0, 108.0)
		kl.x = clampf(kl.x - tot_l * 212.0, -124.0, -4.0)
		al.x = clampf(-(hl.x + kl.x) * 0.90, -28.0, 42.0)
		p["hip_l"] = hl
		p["knee_l"] = kl
		p["ankle_l"] = al

	if tot_r > 0.008:
		var hr: Vector3 = p["hip_r"] as Vector3
		var kr: Vector3 = p["knee_r"] as Vector3
		var ar: Vector3 = p["ankle_r"] as Vector3
		hr.x = clampf(hr.x + tot_r * 136.0, -35.0, 108.0)
		kr.x = clampf(kr.x - tot_r * 212.0, -124.0, -4.0)
		ar.x = clampf(-(hr.x + kr.x) * 0.90, -28.0, 42.0)
		p["hip_r"] = hr
		p["knee_r"] = kr
		p["ankle_r"] = ar


## Simulación de inercia física real (resorte de 2º orden) para los brazos:
## adelanta y atrasa cada brazo de forma natural según la dirección de movimiento, zancada, frenada y giro.
## 1 si se desplaza sin girar, 0 en pleno giro: mientras el cuerpo rota, la velocidad queda de lado unos instantes y
## no debe confundirse con un paso lateral que incline el tronco.
func _get_straight_travel_weight() -> float:
	return 1.0 - clampf((absf(_smoothed_angular_vel) - 0.4) / 1.4, 0.0, 1.0)


## Cuánto se adelanta la mirada al giro del cuerpo (grados, repartidos entre cuello y cabeza).
func _get_turn_lead_deg() -> float:
	return clampf(_smoothed_angular_vel * 3.0, -12.0, 12.0)


func _update_arm_inertia_physics(dt: float, move_ratio: float) -> void:
	var fwd_norm: float = clampf(-_smoothed_local_vel.z / _max_move_speed, -1.0, 1.0)
	var lat_norm: float = clampf(_smoothed_local_vel.x / _max_move_speed, -1.0, 1.0)
	var acc_fwd: float = clampf(-_local_accel.z / 8.0, -1.0, 1.0)
	var acc_lat: float = clampf(_local_accel.x / 8.0, -1.0, 1.0)
	var yaw_norm: float = clampf(_smoothed_angular_vel / 4.5, -1.0, 1.0)

	# Bombeo natural contrapuesto al paso de pies (cos(_step_phase)=+1 cuando pie IZQ avanza -> brazo DER equilibra adelante)
	var stride_wave: float = cos(_step_phase) * move_ratio
	var retreat_frame: float = clampf(-fwd_norm, 0.0, 1.0)
	var advance_probe: float = clampf(fwd_norm, 0.0, 1.0)

	# Brazo izquierdo: retrocede levemente al avanzar pie izq y avanza al avanzar pie der
	var target_l: Vector3 = Vector3(
		advance_probe * 9.0 + retreat_frame * 16.0 - stride_wave * 11.0 - acc_fwd * 9.0 + maxf(0.0, lat_norm) * 10.0 - yaw_norm * 8.0,
		-lat_norm * 9.0 - yaw_norm * 13.0 - acc_lat * 8.0,
		-advance_probe * 11.0 - retreat_frame * 24.0 + stride_wave * 12.0 + acc_fwd * 13.0 - maxf(0.0, lat_norm) * 11.0
	)

	# Brazo derecho: avanza en contrapeso cuando avanza pie izquierdo y se recoge cuando avanza pie derecho
	var target_r: Vector3 = Vector3(
		-advance_probe * 6.0 + retreat_frame * 5.0 + stride_wave * 11.0 - acc_fwd * 8.0 + maxf(0.0, -lat_norm) * 11.0 + yaw_norm * 8.0,
		-lat_norm * 9.0 - yaw_norm * 13.0 - acc_lat * 8.0,
		advance_probe * 6.0 + retreat_frame * 7.0 - stride_wave * 10.0 + acc_fwd * 11.0 - maxf(0.0, -lat_norm) * 13.0
	)

	# Integración física de 2º orden (con masa, arrastre y asentamiento natural sin cortes robóticos)
	var k_arm: float = 68.0
	var c_arm: float = 11.2
	var a_l: Vector3 = (target_l - _arm_inertia_l) * k_arm - _arm_inertia_vel_l * c_arm
	var a_r: Vector3 = (target_r - _arm_inertia_r) * k_arm - _arm_inertia_vel_r * c_arm
	_arm_inertia_vel_l += a_l * dt
	_arm_inertia_vel_r += a_r * dt
	_arm_inertia_l += _arm_inertia_vel_l * dt
	_arm_inertia_r += _arm_inertia_vel_r * dt


func _update_idle_and_feint_timers(dt: float, move_ratio: float) -> void:
	var is_quiet_idle: bool = (
		_combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]
		and move_ratio < 0.10
		and _current_stance == CombatEnums.Stance.STANDING
	)

	# 1. Gestos de reposo cuando está tranquilo (6 movimientos distintos); al girar se dejan para no torcer el cuello
	if is_quiet_idle and _combat_readiness < 0.35 and absf(_smoothed_angular_vel) < 0.8:
		if _idle_gesture_id >= 0:
			_idle_gesture_elapsed += dt
			if _idle_gesture_elapsed >= _idle_gesture_duration:
				_idle_gesture_id = -1
				_idle_next_gesture_timer = randf_range(2.2, 4.0)
		else:
			_idle_next_gesture_timer -= dt
			if _idle_next_gesture_timer <= 0.0:
				var next_id: int = randi() % 6
				if next_id == _last_idle_gesture_id:
					next_id = (next_id + 1) % 6
				_idle_gesture_id = next_id
				_last_idle_gesture_id = next_id
				_idle_gesture_elapsed = 0.0
				match next_id:
					0: _idle_gesture_duration = 2.4 # Weight shift
					1: _idle_gesture_duration = 1.9 # Neck crack
					2: _idle_gesture_duration = 2.6 # Look around
					3: _idle_gesture_duration = 1.8 # Shoulder roll
					4: _idle_gesture_duration = 1.7 # Knuckle check
					_: _idle_gesture_duration = 2.3 # Deep breath
	else:
		_idle_gesture_id = -1

	# 2. Micro-amagues orgánicos de boxeador real cuando está en guardia de combate
	if is_quiet_idle and _combat_readiness >= 0.65 and absf(_smoothed_angular_vel) < 0.8:
		if _boxer_feint_id >= 0:
			_boxer_feint_elapsed += dt
			if _boxer_feint_elapsed >= _boxer_feint_duration:
				_boxer_feint_id = -1
				_boxer_next_feint_timer = randf_range(1.0, 2.3) / (1.0 + _aggression_intensity * 0.45)
		else:
			_boxer_next_feint_timer -= dt
			if _boxer_next_feint_timer <= 0.0:
				_boxer_feint_id = randi() % 4
				_boxer_feint_elapsed = 0.0
				_boxer_feint_duration = randf_range(0.55, 0.90)
	else:
		_boxer_feint_id = -1


func _compute_target_pose(move_ratio: float, delta: float) -> Dictionary:
	# Transición continua y orgánica entre caminata callejera, sigilo agachado y guardia de combate:
	# 1) Pies y cadera bajan centro de gravedad -> 2) Torso y mentón se perfilan -> 3) Brazos suben en arco
	var relaxed_pose: Dictionary
	if _gait_stealth_w <= 0.005:
		relaxed_pose = _pose_relaxed_street(move_ratio)
	elif _gait_stealth_w >= 0.995:
		relaxed_pose = _pose_stealth_crouch(move_ratio)
	else:
		relaxed_pose = _blend_poses_organic(_pose_relaxed_street(move_ratio), _pose_stealth_crouch(move_ratio), _gait_stealth_w)
	var boxing_pose: Dictionary = _pose_real_boxer_stance(move_ratio)
	var base_pose: Dictionary = _blend_combat_readiness_staggered(relaxed_pose, boxing_pose, _combat_readiness)

	match _combat_state:
		CombatEnums.CombatState.DEAD:
			return _pose_ko_floor()

		CombatEnums.CombatState.KNOCKED_DOWN:
			_knockdown_elapsed += delta
			return _pose_knocked_down(_knockdown_elapsed)

		CombatEnums.CombatState.TAKEDOWN_ATTACKER:
			_takedown_elapsed += delta
			return _pose_takedown_flurry(_takedown_elapsed)

		CombatEnums.CombatState.TAKEDOWN_VICTIM:
			return _pose_staggered_victim()

		CombatEnums.CombatState.STRUCTURE_BROKEN:
			return _pose_structure_broken()

		CombatEnums.CombatState.WALL_SLAMMED:
			return _pose_wall_slammed()

		CombatEnums.CombatState.STUNNED:
			if _env_action_type == &"pain_leg_stumble":
				var st_pose: Dictionary = _pose_env_interaction(base_pose, _env_action_type, clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0))
				_apply_vital_condition_overlay(st_pose)
				return st_pose
			return _pose_hit_stun_grounded(move_ratio)

		CombatEnums.CombatState.COUNTERING:
			if _env_action_type in [&"env_slam_grab_carry", &"env_slam_wall", &"env_slam_table", &"env_slam_crate", &"env_slam_railing"]:
				var slam_pose: Dictionary = _pose_env_interaction(base_pose, _env_action_type, clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0))
				_apply_vital_condition_overlay(slam_pose)
				return slam_pose
			return _pose_batman_counter(_counter_style, _counter_phase)

		CombatEnums.CombatState.COUNTER_WHIFF:
			return _pose_counter_whiff()

		CombatEnums.CombatState.GRAPPLED_VICTIM:
			if _env_action_type in [&"env_victim_dragged", &"env_victim_slammed_wall", &"env_victim_slammed_table", &"env_victim_slammed_crate", &"env_victim_slammed_railing"]:
				var vic_pose: Dictionary = _pose_env_interaction(base_pose, _env_action_type, clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0))
				_apply_vital_condition_overlay(vic_pose)
				return vic_pose
			return _pose_grappled_victim(_grapple_victim_phase)

		CombatEnums.CombatState.PLANTED_SLIP:
			return _pose_planted_head_movement(_planted_lean)

		CombatEnums.CombatState.VAULTING:
			var vault_act: StringName = _env_action_type if is_parkour_airborne() else &"parkour_kong_vault"
			var vault_u: float = clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0)
			var vault_pose: Dictionary = _pose_env_interaction(base_pose, vault_act, vault_u)
			_apply_vital_condition_overlay(vault_pose)
			return vault_pose

		CombatEnums.CombatState.DODGING:
			if is_parkour_airborne() or _env_action_type == &"env_obstacle_bump":
				var pk_pose: Dictionary = _pose_env_interaction(base_pose, _env_action_type, clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0))
				_apply_vital_condition_overlay(pk_pose)
				return pk_pose
			if _combat_dash_active:
				return _pose_combat_step_dash(_combat_dash_local_dir, _combat_dash_progress)
			return _pose_boxing_evasion(_active_dodge)

		CombatEnums.CombatState.GUARDING:
			return _pose_high_guard(move_ratio)

		CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY:
			return _compute_continuous_boxing_punch(base_pose)

	if _is_planted_stance:
		return _pose_planted_head_movement(_planted_lean)

	if _env_action_type != &"" and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING]:
		var env_pose: Dictionary = _pose_env_interaction(base_pose, _env_action_type, clampf(_env_action_elapsed / maxf(0.10, _env_action_duration), 0.0, 1.0))
		_apply_vital_condition_overlay(env_pose)
		return env_pose

	if _current_stance == CombatEnums.Stance.CROUCHED:
		return _pose_boxing_evasion(CombatEnums.DodgeManeuver.DUCK)

	if _gait_sprint_w > 0.005 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		var sprint_pose: Dictionary = _pose_athletic_sprint(move_ratio)
		var blended_run: Dictionary = sprint_pose if _gait_sprint_w >= 0.995 else _blend_poses_organic(base_pose, sprint_pose, _gait_sprint_w)
		_apply_door_push_overlay(blended_run)
		_apply_held_prop_carry_overlay(blended_run)
		_apply_vital_condition_overlay(blended_run)
		return blended_run

	_apply_door_push_overlay(base_pose)
	_apply_held_prop_carry_overlay(base_pose)
	_apply_vital_condition_overlay(base_pose)
	return base_pose


## Apoya el brazo cercano y extiende la palma plana contra la puerta para empujarla físicamente al caminar/correr.
func _pose_env_interaction(base_pose: Dictionary, action_type: StringName, u: float) -> Dictionary:
	var p: Dictionary = base_pose.duplicate(true)
	var peak_env: float = sin(clampf(u, 0.0, 1.0) * PI)
	match action_type:
		&"pickup_ground":
			# Agacharse físicamente para tomar el arma del suelo con la mano derecha y levantarse en guardia
			var crouch_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			p["pelvis_pos"] = Vector3(0.03 * crouch_w, lerpf(0.88, 0.50, crouch_w), -0.10 * crouch_w)
			p["pelvis"] = Vector3(-10.0 * crouch_w, -18.0 * crouch_w, -4.0 * crouch_w)
			p["waist"] = Vector3(-34.0 * crouch_w, -10.0 * crouch_w, -6.0 * crouch_w)
			p["chest"] = Vector3(-28.0 * crouch_w, -12.0 * crouch_w, -6.0 * crouch_w)
			p["neck"] = Vector3(-14.0 * crouch_w, 12.0 * crouch_w, 0.0)
			p["head"] = Vector3(-20.0 * crouch_w, 14.0 * crouch_w, 0.0)
			# Mano derecha baja recta al piso a sujetar el mango; mano izquierda equilibra/protege
			p["clavicle_r"] = Vector3(-6.0 * crouch_w, 16.0 * crouch_w, 8.0 * crouch_w)
			p["shoulder_r"] = Vector3(lerpf(36.0, 48.0, crouch_w), lerpf(-12.0, 14.0, crouch_w), lerpf(-8.0, -4.0, crouch_w))
			p["elbow_r"] = Vector3(lerpf(84.0, 12.0, crouch_w), 0.0, 0.0)
			p["wrist_r"] = Vector3(-16.0 * crouch_w, 10.0 * crouch_w, 0.0)
			p["shoulder_l"] = Vector3(54.0, 18.0, 16.0)
			p["elbow_l"] = Vector3(98.0, 0.0, 0.0)
			p["hip_l"] = Vector3(lerpf(18.0, 68.0, crouch_w), 10.0, -10.0)
			p["knee_l"] = Vector3(lerpf(-22.0, -92.0, crouch_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(lerpf(6.0, 26.0, crouch_w), 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-10.0, 54.0, crouch_w), -10.0, 12.0)
			p["knee_r"] = Vector3(lerpf(-18.0, -86.0, crouch_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(lerpf(18.0, 32.0, crouch_w), 0.0, 0.0)
			return p

		&"pickup_mid":
			# Recoger arma apoyada en mesa/caja a altura media con alcance natural de mano derecha
			p["pelvis_pos"] = (p.get("pelvis_pos", Vector3(0.0, 0.88, 0.0)) as Vector3) + Vector3(0.0, -0.08 * peak_env, -0.09 * peak_env)
			p["waist"] = (p.get("waist", Vector3.ZERO) as Vector3) + Vector3(-14.0 * peak_env, -12.0 * peak_env, 0.0)
			p["chest"] = (p.get("chest", Vector3.ZERO) as Vector3) + Vector3(-12.0 * peak_env, -14.0 * peak_env, 0.0)
			p["head"] = (p.get("head", Vector3.ZERO) as Vector3) + Vector3(-10.0 * peak_env, 12.0 * peak_env, 0.0)
			p["shoulder_r"] = Vector3(lerpf(42.0, 74.0, peak_env), lerpf(-12.0, 8.0, peak_env), -6.0)
			p["elbow_r"] = Vector3(lerpf(86.0, 18.0, peak_env), 0.0, 0.0)
			p["wrist_r"] = Vector3(-10.0 * peak_env, 8.0 * peak_env, 0.0)
			return p

		&"prop_kick_r", &"prop_kick_l":
			# Patada rasante/puntapié explosivo para lanzar objetos apoyados en el suelo
			var is_left_kick: bool = (action_type == &"prop_kick_l")
			var sgn: float = -1.0 if is_left_kick else 1.0
			var k_hip: String = "hip_l" if is_left_kick else "hip_r"
			var k_knee: String = "knee_l" if is_left_kick else "knee_r"
			var k_ank: String = "ankle_l" if is_left_kick else "ankle_r"
			var s_hip: String = "hip_r" if is_left_kick else "hip_l"
			var s_knee: String = "knee_r" if is_left_kick else "knee_l"
			var k_sh: String = "shoulder_l" if is_left_kick else "shoulder_r"
			var k_el: String = "elbow_l" if is_left_kick else "elbow_r"
			if u < 0.42:
				var w: float = smoothstep(0.0, 1.0, u / 0.42)
				p["pelvis_pos"] = Vector3(-sgn * 0.06 * w, 0.88 - 0.03 * w, 0.05 * w)
				p["pelvis"] = Vector3(0.0, -sgn * 20.0 * w, -sgn * 6.0 * w)
				p["waist"] = Vector3(-10.0 * w, -sgn * 12.0 * w, -sgn * 4.0 * w)
				p["chest"] = Vector3(-10.0 * w, -sgn * 10.0 * w, -sgn * 4.0 * w)
				p[k_hip] = Vector3(lerpf(-10.0, -28.0, w), -sgn * 8.0, sgn * 10.0)
				p[k_knee] = Vector3(lerpf(-20.0, -76.0, w), 0.0, 0.0)
				p[k_ank] = Vector3(-14.0 * w, 0.0, 0.0)
				p[s_hip] = Vector3(18.0, sgn * 8.0, -sgn * 6.0)
				p[s_knee] = Vector3(-26.0, 0.0, 0.0)
			else:
				var snap: float = sin(clampf((u - 0.42) / 0.58, 0.0, 1.0) * PI)
				p["pelvis_pos"] = Vector3(-sgn * 0.04 * snap, 0.87 - 0.02 * snap, -0.09 * snap)
				p["pelvis"] = Vector3(4.0 * snap, sgn * 28.0 * snap, -sgn * 8.0 * snap)
				p["waist"] = Vector3(-6.0 * snap, sgn * 14.0 * snap, -sgn * 6.0 * snap)
				p["chest"] = Vector3(-8.0 * snap, -sgn * 12.0 * snap, -sgn * 4.0 * snap)
				p["head"] = Vector3(-8.0 * snap, sgn * 8.0 * snap, 0.0)
				p[k_hip] = Vector3(lerpf(12.0, 62.0, snap), sgn * 10.0 * snap, sgn * 6.0)
				p[k_knee] = Vector3(lerpf(-24.0, -10.0, snap), 0.0, 0.0)
				p[k_ank] = Vector3(-28.0 * snap, 0.0, 0.0)
				p[s_hip] = Vector3(16.0, sgn * 8.0, -sgn * 6.0)
				p[s_knee] = Vector3(-24.0, 0.0, 0.0)
				p[k_sh] = Vector3(-14.0 * snap, -sgn * 12.0, sgn * 26.0 * snap)
				p[k_el] = Vector3(40.0, 0.0, 0.0)
			return p

		&"prop_throw_r", &"prop_throw_l":
			# Lanzamiento atlético en 3 fases claras:
			# 1) Armado atrás sobre el hombro (u: 0..0.40) con el objeto viajando en la mano
			# 2) Latigazo explosivo hacia adelante hasta el punto exacto de suelta (u: 0.40..0.64 -> release en u=0.62)
			# 3) Acompañamiento / follow-through natural tras soltar (u: 0.64..1.0)
			var is_left_throw: bool = (action_type == &"prop_throw_l")
			var sgn: float = -1.0 if is_left_throw else 1.0
			var t_clav: String = "clavicle_l" if is_left_throw else "clavicle_r"
			var t_sh: String = "shoulder_l" if is_left_throw else "shoulder_r"
			var t_el: String = "elbow_l" if is_left_throw else "elbow_r"
			var t_wr: String = "wrist_l" if is_left_throw else "wrist_r"
			var o_sh: String = "shoulder_r" if is_left_throw else "shoulder_l"
			var o_el: String = "elbow_r" if is_left_throw else "elbow_l"
			if u < 0.40:
				var w: float = smoothstep(0.0, 1.0, u / 0.40)
				p["pelvis_pos"] = Vector3(sgn * 0.06 * w, 0.88 - 0.04 * w, 0.08 * w)
				p["pelvis"] = Vector3(2.0 * w, -sgn * 34.0 * w, -sgn * 5.0 * w)
				p["waist"] = Vector3(4.0 * w, -sgn * 26.0 * w, -sgn * 6.0 * w)
				p["chest"] = Vector3(6.0 * w, -sgn * 30.0 * w, -sgn * 7.0 * w)
				p["head"] = Vector3(-4.0 * w, sgn * 32.0 * w, 0.0)
				p[t_clav] = Vector3(6.0 * w, -sgn * 20.0 * w, sgn * 14.0 * w)
				p[t_sh] = Vector3(lerpf(36.0, 128.0, w), -sgn * 36.0 * w, sgn * 56.0 * w)
				p[t_el] = Vector3(lerpf(74.0, 108.0, w), 0.0, 0.0)
				p[t_wr] = Vector3(24.0 * w, -sgn * 14.0 * w, 0.0)
				p[o_sh] = Vector3(lerpf(28.0, 74.0, w), sgn * 16.0 * w, -sgn * 12.0 * w)
				p[o_el] = Vector3(lerpf(42.0, 48.0, w), 0.0, 0.0)
			elif u < 0.64:
				var f: float = smoothstep(0.0, 1.0, (u - 0.40) / 0.24)
				p["pelvis_pos"] = Vector3(lerpf(sgn * 0.06, -sgn * 0.06, f), lerpf(0.84, 0.83, f), lerpf(0.08, -0.14, f))
				p["pelvis"] = Vector3(lerpf(2.0, -6.0, f), lerpf(-sgn * 34.0, sgn * 28.0, f), lerpf(-sgn * 5.0, sgn * 5.0, f))
				p["waist"] = Vector3(lerpf(4.0, -14.0, f), lerpf(-sgn * 26.0, sgn * 26.0, f), lerpf(-sgn * 6.0, sgn * 6.0, f))
				p["chest"] = Vector3(lerpf(6.0, -18.0, f), lerpf(-sgn * 30.0, sgn * 32.0, f), lerpf(-sgn * 7.0, sgn * 7.0, f))
				p["head"] = Vector3(lerpf(-4.0, 8.0, f), lerpf(sgn * 32.0, -sgn * 28.0, f), 0.0)
				p[t_clav] = Vector3(lerpf(6.0, -4.0, f), lerpf(-sgn * 20.0, sgn * 28.0, f), lerpf(sgn * 14.0, sgn * 6.0, f))
				p[t_sh] = Vector3(lerpf(128.0, 92.0, f), lerpf(-sgn * 36.0, sgn * 20.0, f), lerpf(sgn * 56.0, -sgn * 6.0, f))
				p[t_el] = Vector3(lerpf(108.0, 10.0, f), 0.0, 0.0)
				p[t_wr] = Vector3(lerpf(24.0, -38.0, f), lerpf(-sgn * 14.0, sgn * 18.0, f), 0.0)
				p[o_sh] = Vector3(lerpf(74.0, 18.0, f), lerpf(sgn * 16.0, -sgn * 18.0, f), -sgn * 22.0)
				p[o_el] = Vector3(lerpf(48.0, 102.0, f), 0.0, 0.0)
			else:
				var ft: float = smoothstep(0.0, 1.0, (u - 0.64) / 0.36)
				p["pelvis_pos"] = Vector3(lerpf(-sgn * 0.06, 0.0, ft), lerpf(0.83, 0.90, ft), lerpf(-0.14, 0.0, ft))
				p["pelvis"] = Vector3(lerpf(-6.0, 0.0, ft), lerpf(sgn * 28.0, 0.0, ft), lerpf(sgn * 5.0, 0.0, ft))
				p["waist"] = Vector3(lerpf(-14.0, 0.0, ft), lerpf(sgn * 26.0, 0.0, ft), lerpf(sgn * 6.0, 0.0, ft))
				p["chest"] = Vector3(lerpf(-18.0, 0.0, ft), lerpf(sgn * 32.0, 0.0, ft), lerpf(sgn * 7.0, 0.0, ft))
				p["head"] = Vector3(lerpf(8.0, 0.0, ft), lerpf(-sgn * 28.0, 0.0, ft), 0.0)
				p[t_clav] = Vector3(lerpf(-4.0, 0.0, ft), lerpf(sgn * 28.0, 0.0, ft), lerpf(sgn * 6.0, 0.0, ft))
				p[t_sh] = Vector3(lerpf(92.0, 26.0, ft), lerpf(sgn * 20.0, -sgn * 12.0, ft), lerpf(-sgn * 6.0, -sgn * 10.0, ft))
				p[t_el] = Vector3(lerpf(10.0, 56.0, ft), 0.0, 0.0)
				p[t_wr] = Vector3(lerpf(-38.0, 0.0, ft), lerpf(sgn * 18.0, 0.0, ft), 0.0)
				p[o_sh] = Vector3(lerpf(18.0, 24.0, ft), lerpf(-sgn * 18.0, 0.0, ft), lerpf(-sgn * 22.0, -sgn * 6.0, ft))
				p[o_el] = Vector3(lerpf(102.0, 48.0, ft), 0.0, 0.0)
			return p

		&"parkour_speed_vault_r", &"parkour_speed_vault_l":
			# 1. SPEED VAULT (Salto Parkour a 1 mano: apoya palma en la caja y pasa ambas piernas de costado en vuelo)
			var use_left_hand: bool = (action_type == &"parkour_speed_vault_l")
			var sgn: float = -1.0 if use_left_hand else 1.0
			var h_sh: String = "shoulder_l" if use_left_hand else "shoulder_r"
			var h_el: String = "elbow_l" if use_left_hand else "elbow_r"
			var h_wr: String = "wrist_l" if use_left_hand else "wrist_r"
			var f_sh: String = "shoulder_r" if use_left_hand else "shoulder_l"
			var f_el: String = "elbow_r" if use_left_hand else "elbow_l"
			var air_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			var land_w: float = smoothstep(0.72, 1.0, u)
			p["pelvis_pos"] = Vector3(-sgn * 0.14 * air_w, lerpf(0.84, 0.96, air_w) - 0.16 * land_w, -0.08 * air_w)
			p["pelvis"] = Vector3(-34.0 * air_w, sgn * 36.0 * air_w, -sgn * 46.0 * air_w)
			p["waist"] = Vector3(-24.0 * air_w, -sgn * 18.0 * air_w, -sgn * 16.0 * air_w)
			p["chest"] = Vector3(-18.0 * air_w, -sgn * 14.0 * air_w, -sgn * 10.0 * air_w)
			p["neck"] = Vector3(18.0 * air_w, 0.0, sgn * 16.0 * air_w)
			p["head"] = Vector3(16.0 * air_w, 0.0, sgn * 18.0 * air_w)
			# Mano de apoyo plantada firme hacia la caja, brazo libre equilibrando arriba
			p[h_sh] = Vector3(lerpf(36.0, 26.0, air_w), -sgn * 14.0 * air_w, sgn * 28.0 * air_w)
			p[h_el] = Vector3(lerpf(72.0, 10.0, air_w), 0.0, 0.0)
			p[h_wr] = Vector3(-54.0 * air_w, 0.0, 0.0)
			p[f_sh] = Vector3(72.0 * air_w + 26.0 * (1.0 - air_w), sgn * 20.0 * air_w, -sgn * 54.0 * air_w)
			p[f_el] = Vector3(68.0, 0.0, 0.0)
			# Piernas recogidas cruzando en diagonal por encima de la superficie
			p["hip_l"] = Vector3(lerpf(22.0, 76.0, air_w), -sgn * 22.0 * air_w, -sgn * 28.0 * air_w)
			p["knee_l"] = Vector3(lerpf(-28.0, -98.0, air_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(-18.0 * air_w, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-10.0, 62.0, air_w), -sgn * 26.0 * air_w, -sgn * 24.0 * air_w)
			p["knee_r"] = Vector3(lerpf(-24.0, -106.0, air_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(-14.0 * air_w, 0.0, 0.0)
			return p

		&"parkour_kong_vault":
			# 2. KONG / DIVE VAULT (Salto de tigre explosivo a 2 manos con rodillas recogidas entre los brazos)
			var dive_w: float = smoothstep(0.0, 0.34, u) * (1.0 - smoothstep(0.36, 0.72, u))
			var tuck_w: float = sin(clampf((u - 0.16) / 0.74, 0.0, 1.0) * PI)
			var land_w: float = smoothstep(0.74, 1.0, u)
			p["pelvis_pos"] = Vector3(0.0, 0.88 + 0.12 * tuck_w - 0.22 * land_w, -0.14 * dive_w)
			p["pelvis"] = Vector3(-62.0 * dive_w - 22.0 * tuck_w, 0.0, 0.0)
			p["waist"] = Vector3(-28.0 * (dive_w + tuck_w * 0.6), 0.0, 0.0)
			p["chest"] = Vector3(-24.0 * (dive_w + tuck_w * 0.5), 0.0, 0.0)
			p["neck"] = Vector3(26.0 * (dive_w + tuck_w * 0.4), 0.0, 0.0)
			p["head"] = Vector3(24.0 * (dive_w + tuck_w * 0.4), 0.0, 0.0)
			# Ambas manos empujan fuerte hacia abajo y atrás sobre el borde superior
			var arm_pitch: float = lerpf(86.0, -18.0, smoothstep(0.28, 0.72, u))
			p["shoulder_l"] = Vector3(arm_pitch, 10.0, -14.0)
			p["elbow_l"] = Vector3(lerpf(14.0, 62.0, land_w), 0.0, 0.0)
			p["wrist_l"] = Vector3(-56.0 * dive_w, 0.0, 0.0)
			p["shoulder_r"] = Vector3(arm_pitch, -10.0, 14.0)
			p["elbow_r"] = Vector3(lerpf(14.0, 62.0, land_w), 0.0, 0.0)
			p["wrist_r"] = Vector3(-56.0 * dive_w, 0.0, 0.0)
			# Piernas primero atrás en plancha (dive) -> luego rodillas pegadas al pecho (tuck) -> aterrizaje elástico
			var hip_ang: float = lerpf(-38.0, 108.0, smoothstep(0.20, 0.58, u))
			hip_ang = lerpf(hip_ang, 48.0, land_w)
			var knee_ang: float = lerpf(-34.0, -124.0, tuck_w)
			p["hip_l"] = Vector3(hip_ang, 6.0, -10.0)
			p["knee_l"] = Vector3(knee_ang, 0.0, 0.0)
			p["ankle_l"] = Vector3(14.0 * land_w - 16.0 * tuck_w, 0.0, 0.0)
			p["hip_r"] = Vector3(hip_ang - 6.0, -6.0, 10.0)
			p["knee_r"] = Vector3(knee_ang, 0.0, 0.0)
			p["ankle_r"] = Vector3(14.0 * land_w - 16.0 * tuck_w, 0.0, 0.0)
			return p

		&"parkour_combat_roll":
			# 3. COMBAT PARKOUR ROLL (Voltereta / rueda diagonal 360° sobre la caja o caída táctica en guardia)
			var roll_u: float = smoothstep(0.06, 0.90, u)
			var tuck_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			var roll_deg: float = -360.0 * roll_u
			p["pelvis_pos"] = Vector3(0.06 * tuck_w, lerpf(0.84, 0.56, tuck_w), -0.06 * tuck_w)
			p["pelvis"] = Vector3(roll_deg, 16.0 * tuck_w, 22.0 * tuck_w)
			p["waist"] = Vector3(-34.0 * tuck_w, 8.0 * tuck_w, 10.0 * tuck_w)
			p["chest"] = Vector3(-30.0 * tuck_w, 10.0 * tuck_w, 12.0 * tuck_w)
			p["neck"] = Vector3(-28.0 * tuck_w, -14.0 * tuck_w, 0.0)
			p["head"] = Vector3(-32.0 * tuck_w, -16.0 * tuck_w, 0.0)
			p["shoulder_l"] = Vector3(lerpf(56.0, 96.0, tuck_w), 26.0 * tuck_w, -16.0)
			p["elbow_l"] = Vector3(lerpf(92.0, 118.0, tuck_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(48.0, 74.0, tuck_w), -22.0 * tuck_w, 18.0)
			p["elbow_r"] = Vector3(lerpf(86.0, 104.0, tuck_w), 0.0, 0.0)
			p["hip_l"] = Vector3(lerpf(22.0, 106.0, tuck_w), 8.0, -10.0)
			p["knee_l"] = Vector3(lerpf(-26.0, -124.0, tuck_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(-16.0 * tuck_w, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(14.0, 98.0, tuck_w), -8.0, 10.0)
			p["knee_r"] = Vector3(lerpf(-22.0, -118.0, tuck_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(-16.0 * tuck_w, 0.0, 0.0)
			return p

		&"parkour_side_slide_r", &"parkour_side_slide_l":
			# 4. LAZY / SIDE SLIDE VAULT (Deslizamiento lateral de cadera manteniendo la mirada al combate)
			var to_right: bool = (action_type == &"parkour_side_slide_r")
			var sgn: float = 1.0 if to_right else -1.0
			var plant_sh: String = "shoulder_r" if to_right else "shoulder_l"
			var plant_el: String = "elbow_r" if to_right else "elbow_l"
			var plant_wr: String = "wrist_r" if to_right else "wrist_l"
			var guard_sh: String = "shoulder_l" if to_right else "shoulder_r"
			var guard_el: String = "elbow_l" if to_right else "elbow_r"
			var slide_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			p["pelvis_pos"] = Vector3(sgn * 0.14 * slide_w, 0.86 + 0.06 * slide_w, -0.04 * slide_w)
			p["pelvis"] = Vector3(10.0 * slide_w, -sgn * 28.0 * slide_w, sgn * 38.0 * slide_w)
			p["waist"] = Vector3(-12.0 * slide_w, sgn * 16.0 * slide_w, -sgn * 14.0 * slide_w)
			p["chest"] = Vector3(-10.0 * slide_w, sgn * 18.0 * slide_w, -sgn * 12.0 * slide_w)
			p["head"] = Vector3(-6.0 * slide_w, -sgn * 14.0 * slide_w, -sgn * 10.0 * slide_w)
			p[plant_sh] = Vector3(32.0, -sgn * 18.0 * slide_w, sgn * 48.0 * slide_w)
			p[plant_el] = Vector3(lerpf(74.0, 12.0, slide_w), 0.0, 0.0)
			p[plant_wr] = Vector3(-48.0 * slide_w, 0.0, 0.0)
			p[guard_sh] = Vector3(68.0, sgn * 14.0, -sgn * 16.0)
			p[guard_el] = Vector3(102.0, 0.0, 0.0)
			# Ambas piernas barren juntas por encima de la caja hacia el flanco
			p["hip_l"] = Vector3(lerpf(18.0, 74.0, slide_w), sgn * 18.0 * slide_w, sgn * 32.0 * slide_w)
			p["knee_l"] = Vector3(lerpf(-24.0, -78.0, slide_w), 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(10.0, 66.0, slide_w), sgn * 22.0 * slide_w, sgn * 28.0 * slide_w)
			p["knee_r"] = Vector3(lerpf(-20.0, -86.0, slide_w), 0.0, 0.0)
			return p

		&"parkour_back_vault":
			# 5. BACK-VAULT / MONTE DE ESPALDAS + VUELTA HACIA ATRÁS:
			# Se monta de espaldas sobre el objeto, apoya manos atrás y da la vuelta/rodada hacia atrás
			# aterrizando del otro lado con la vista y la guardia listas hacia el combate.
			var mount_w: float = smoothstep(0.0, 0.28, u) * (1.0 - smoothstep(0.28, 0.50, u))
			var flip_u: float = smoothstep(0.18, 0.88, u)
			var tuck_w: float = sin(clampf((u - 0.12) / 0.78, 0.0, 1.0) * PI)
			var land_w: float = smoothstep(0.76, 1.0, u)
			var back_roll_deg: float = 360.0 * flip_u
			p["pelvis_pos"] = Vector3(0.0, 0.86 + 0.08 * mount_w - 0.18 * land_w, 0.12 * mount_w)
			p["pelvis"] = Vector3(back_roll_deg, 18.0 * tuck_w, -14.0 * tuck_w)
			p["waist"] = Vector3(18.0 * mount_w - 22.0 * tuck_w, 10.0 * tuck_w, 0.0)
			p["chest"] = Vector3(14.0 * mount_w - 20.0 * tuck_w, 12.0 * tuck_w, 0.0)
			p["neck"] = Vector3(-18.0 * tuck_w, 0.0, 0.0)
			p["head"] = Vector3(-22.0 * tuck_w, 0.0, 0.0)
			# Manos se apoyan detrás de la cadera al montarse y luego empujan para completar la vuelta atrás
			var sh_x: float = lerpf(-34.0, 68.0, smoothstep(0.26, 0.84, u))
			p["shoulder_l"] = Vector3(sh_x, 12.0, -24.0 * (1.0 - land_w))
			p["elbow_l"] = Vector3(lerpf(18.0, 96.0, land_w), 0.0, 0.0)
			p["wrist_l"] = Vector3(-42.0 * mount_w, 0.0, 0.0)
			p["shoulder_r"] = Vector3(sh_x, -12.0, 24.0 * (1.0 - land_w))
			p["elbow_r"] = Vector3(lerpf(18.0, 96.0, land_w), 0.0, 0.0)
			p["wrist_r"] = Vector3(-42.0 * mount_w, 0.0, 0.0)
			# Rodillas se elevan al pecho al girar hacia atrás y aterrizan flexionadas en guardia
			p["hip_l"] = Vector3(lerpf(36.0, 104.0, tuck_w), 8.0, -10.0)
			p["knee_l"] = Vector3(lerpf(-44.0, -118.0, tuck_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(-12.0 * tuck_w + 14.0 * land_w, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(28.0, 98.0, tuck_w), -8.0, 10.0)
			p["knee_r"] = Vector3(lerpf(-40.0, -114.0, tuck_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(-12.0 * tuck_w + 14.0 * land_w, 0.0, 0.0)
			return p

		&"parkour_step_up":
			# Paso natural con los pies subiendo un escalón o plataforma baja (0.14m .. 0.62m)
			var lift_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			var step_w: float = smoothstep(0.0, 0.52, u) * (1.0 - smoothstep(0.60, 1.0, u))
			var trail_w: float = smoothstep(0.42, 0.88, u) * (1.0 - smoothstep(0.88, 1.0, u))
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.84, 0.80, lift_w), -0.04 * lift_w)
			p["pelvis"] = Vector3(-12.0 * lift_w, 6.0 * step_w - 6.0 * trail_w, 0.0)
			p["waist"] = Vector3(-16.0 * lift_w, 0.0, 0.0)
			p["chest"] = Vector3(-10.0 * lift_w, 0.0, 0.0)
			p["head"] = Vector3(10.0 * lift_w, 0.0, 0.0)
			# Brazos compensan el equilibrio de forma natural
			p["shoulder_l"] = Vector3(24.0 + 18.0 * trail_w, 8.0, -8.0)
			p["elbow_l"] = Vector3(44.0 + 16.0 * lift_w, 0.0, 0.0)
			p["shoulder_r"] = Vector3(24.0 + 20.0 * step_w, -8.0, 8.0)
			p["elbow_r"] = Vector3(44.0 + 16.0 * lift_w, 0.0, 0.0)
			# Pie guía sube rodilla alta para plantar sobre la superficie, luego el pie trasero alcanza
			p["hip_l"] = Vector3(lerpf(12.0, 86.0, step_w), 6.0, -6.0)
			p["knee_l"] = Vector3(lerpf(-18.0, -102.0, step_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(16.0 * step_w, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-12.0, 62.0, trail_w), -6.0, 6.0)
			p["knee_r"] = Vector3(lerpf(-20.0, -84.0, trail_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(14.0 * trail_w, 0.0, 0.0)
			return p

		&"parkour_mantle_low":
			# Trepado rápido sobre borde bajo/medio (0.62..1.15m): manos clavan en el borde, rodilla sube y acomoda firme
			var reach_w: float = sin(clampf(u, 0.0, 0.50) / 0.50 * PI)
			var hoist_w: float = smoothstep(0.20, 0.72, u) * (1.0 - smoothstep(0.76, 1.0, u))
			var land_dip: float = sin(clampf((u - 0.74) / 0.22, 0.0, 1.0) * PI) if (u >= 0.74 and u <= 0.96) else 0.0
			var stand_w: float = smoothstep(0.74, 1.0, u)
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.72, 0.89, stand_w) - 0.15 * hoist_w - 0.09 * land_dip, -0.08 * reach_w)
			p["pelvis"] = Vector3(-26.0 * reach_w - 18.0 * hoist_w - 10.0 * land_dip, 10.0 * hoist_w, 0.0)
			p["waist"] = Vector3(-36.0 * reach_w - 24.0 * hoist_w - 14.0 * land_dip, -6.0 * hoist_w, 0.0)
			p["chest"] = Vector3(-22.0 * reach_w - 16.0 * hoist_w - 8.0 * land_dip, 0.0, 0.0)
			p["head"] = Vector3(26.0 * reach_w + 14.0 * hoist_w + 8.0 * land_dip, 0.0, 0.0)
			p["shoulder_l"] = Vector3(lerpf(108.0, 22.0, smoothstep(0.28, 0.92, u)), 14.0, -16.0 - 10.0 * land_dip)
			p["elbow_l"] = Vector3(lerpf(26.0, 96.0, hoist_w) + 22.0 * land_dip, 0.0, 0.0)
			p["wrist_l"] = Vector3(-56.0 * (1.0 - stand_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(104.0, 20.0, smoothstep(0.30, 0.92, u)), -14.0, 16.0 + 10.0 * land_dip)
			p["elbow_r"] = Vector3(lerpf(28.0, 92.0, hoist_w) + 22.0 * land_dip, 0.0, 0.0)
			p["wrist_r"] = Vector3(-56.0 * (1.0 - stand_w), 0.0, 0.0)
			p["hip_l"] = Vector3(lerpf(106.0, 18.0, stand_w) + 22.0 * land_dip, 10.0, -8.0)
			p["knee_l"] = Vector3(lerpf(-118.0, -20.0, stand_w) - 34.0 * land_dip, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-20.0, 82.0, smoothstep(0.32, 0.76, u)) * (1.0 - stand_w * 0.78) + 18.0 * land_dip, -8.0, 8.0)
			p["knee_r"] = Vector3(lerpf(-32.0, -104.0, hoist_w) - 30.0 * land_dip, 0.0, 0.0)
			return p

		&"parkour_mantle_high":
			# Agarre rápido de borde alto (1.15..1.72m): salto explosivo, manos clavadas al borde, dominada y acomodo arriba
			var grab_w: float = smoothstep(0.0, 0.22, u) * (1.0 - smoothstep(0.42, 0.70, u))
			var pull_w: float = smoothstep(0.24, 0.62, u) * (1.0 - smoothstep(0.68, 0.96, u))
			var mount_w: float = smoothstep(0.58, 0.86, u)
			var land_dip: float = sin(clampf((u - 0.76) / 0.22, 0.0, 1.0) * PI) if (u >= 0.76 and u <= 0.98) else 0.0
			var stand_w: float = smoothstep(0.82, 1.0, u)
			var scramble: float = sin(u * PI * 4.5) * pull_w
			p["pelvis_pos"] = Vector3(0.04 * scramble, lerpf(0.78, 0.62, pull_w) + 0.26 * stand_w - 0.11 * land_dip, -0.10 * grab_w)
			p["pelvis"] = Vector3(lerpf(-10.0, -36.0, mount_w) * (1.0 - stand_w) - 12.0 * land_dip, 14.0 * scramble, 7.0 * scramble)
			p["waist"] = Vector3(lerpf(12.0, -48.0, mount_w) * (1.0 - stand_w) - 16.0 * land_dip, -10.0 * scramble, 0.0)
			p["chest"] = Vector3(lerpf(16.0, -30.0, mount_w) * (1.0 - stand_w) - 10.0 * land_dip, 0.0, 0.0)
			p["head"] = Vector3(lerpf(36.0, 14.0, mount_w) * (1.0 - stand_w) + 12.0 * land_dip, 0.0, 0.0)
			# Brazos: alcance rápido arriba (162°), tirón fuerte doblando codos (122°) y empuje final + equilibrio al aterrizar
			var arm_pitch: float = lerpf(162.0, 42.0, smoothstep(0.24, 0.80, u))
			var elbow_bend: float = lerpf(20.0, 122.0, pull_w) * (1.0 - stand_w * 0.45) + 34.0 * mount_w + 26.0 * land_dip
			p["shoulder_l"] = Vector3(arm_pitch, 16.0, -18.0 * grab_w - 16.0 * land_dip)
			p["elbow_l"] = Vector3(elbow_bend, 0.0, 0.0)
			p["wrist_l"] = Vector3(-52.0 * (grab_w + mount_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(arm_pitch, -16.0, 18.0 * grab_w + 16.0 * land_dip)
			p["elbow_r"] = Vector3(elbow_bend, 0.0, 0.0)
			p["wrist_r"] = Vector3(-52.0 * (grab_w + mount_w), 0.0, 0.0)
			# Piernas: empuje contra pared, montaje de rodilla y recepción amortiguada arriba
			p["hip_l"] = Vector3(lerpf(22.0, 112.0, smoothstep(0.42, 0.78, u)) * (1.0 - stand_w * 0.82) + 18.0 * scramble + 28.0 * land_dip, 10.0, -10.0)
			p["knee_l"] = Vector3(lerpf(-42.0, -124.0, mount_w) - 24.0 * maxf(0.0, scramble) - 42.0 * land_dip, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-10.0, 92.0, smoothstep(0.54, 0.84, u)) * (1.0 - stand_w * 0.82) - 18.0 * scramble + 22.0 * land_dip, -10.0, 10.0)
			p["knee_r"] = Vector3(lerpf(-32.0, -110.0, mount_w) - 24.0 * maxf(0.0, -scramble) - 36.0 * land_dip, 0.0, 0.0)
			return p

		&"parkour_cornice_climb":
			# ESCALADA EXPLOSIVA DE CORNISA / MURO ALTO (1.72m .. 3.20m):
			# 0.00..0.24 Patada de muro + alcance veloz arriba a 2 manos sobre la cornisa
			# 0.24..0.64 Agarre firme con IK real en la cornisa + dominada potente (muscle-up) con empuje de pies contra pared
			# 0.64..0.84 Empuje de palmas, gancho de rodilla sobre el borde y paso del centro de gravedad arriba
			# 0.84..1.00 Caída controlada en cuclillas, balance de brazos y acomodo erguido listo para correr/pelear!
			var kick_w: float = sin(clampf(u / 0.26, 0.0, 1.0) * PI) if u <= 0.26 else 0.0
			var hang_w: float = smoothstep(0.10, 0.24, u) * (1.0 - smoothstep(0.46, 0.72, u))
			var pull_w: float = smoothstep(0.24, 0.62, u) * (1.0 - smoothstep(0.68, 0.92, u))
			var press_w: float = smoothstep(0.56, 0.82, u) * (1.0 - smoothstep(0.84, 1.0, u))
			var settle_dip: float = sin(clampf((u - 0.76) / 0.22, 0.0, 1.0) * PI) if (u >= 0.76 and u <= 0.98) else 0.0
			var stand_w: float = smoothstep(0.84, 1.0, u)
			var wall_steps: float = sin(u * PI * 5.5) * pull_w

			p["pelvis_pos"] = Vector3(
				0.045 * wall_steps,
				lerpf(0.84, 0.60, pull_w) + 0.28 * stand_w - 0.14 * settle_dip,
				-0.12 * hang_w - 0.06 * press_w
			)
			p["pelvis"] = Vector3(
				10.0 * kick_w - 14.0 * hang_w - 40.0 * press_w - 14.0 * settle_dip,
				16.0 * wall_steps - 14.0 * kick_w,
				8.0 * wall_steps
			)
			p["waist"] = Vector3(
				18.0 * kick_w + 10.0 * hang_w - 50.0 * press_w - 18.0 * settle_dip,
				-12.0 * wall_steps + 10.0 * kick_w,
				-5.0 * wall_steps
			)
			p["chest"] = Vector3(
				14.0 * kick_w + 14.0 * hang_w - 34.0 * press_w - 12.0 * settle_dip,
				-8.0 * wall_steps,
				0.0
			)
			p["neck"] = Vector3(22.0 * (kick_w + hang_w) + 12.0 * press_w + 8.0 * settle_dip, 0.0, 0.0)
			p["head"] = Vector3(20.0 * (kick_w + hang_w) + 14.0 * press_w + 10.0 * settle_dip, 0.0, 0.0)

			# Brazos: disparo veloz sobre la cabeza (168°), dominada explosiva (codos 126°), empuje sobre borde y balanceo de acomodo
			var arm_p: float = lerpf(168.0, 32.0, smoothstep(0.24, 0.84, u))
			var el_b: float = lerpf(14.0, 126.0, pull_w) * (1.0 - stand_w * 0.55) + 38.0 * press_w + 34.0 * settle_dip
			p["clavicle_l"] = Vector3(10.0 * hang_w, -14.0 * pull_w, -18.0 * hang_w - 8.0 * settle_dip)
			p["shoulder_l"] = Vector3(arm_p, 18.0 * hang_w, -20.0 * hang_w - 22.0 * settle_dip)
			p["elbow_l"] = Vector3(el_b, 0.0, 0.0)
			p["wrist_l"] = Vector3(-54.0 * (hang_w + press_w), 0.0, 0.0)
			p["clavicle_r"] = Vector3(10.0 * hang_w, 14.0 * pull_w, 18.0 * hang_w + 8.0 * settle_dip)
			p["shoulder_r"] = Vector3(arm_p, -18.0 * hang_w, 20.0 * hang_w + 22.0 * settle_dip)
			p["elbow_r"] = Vector3(el_b, 0.0, 0.0)
			p["wrist_r"] = Vector3(-54.0 * (hang_w + press_w), 0.0, 0.0)

			# Piernas: patada derecha potente contra el muro -> pasos rápidos escalando -> rodilla izq monta el borde -> caída firme y acomodo
			var hip_l_val: float = lerpf(-18.0, 114.0, smoothstep(0.46, 0.78, u)) * (1.0 - stand_w * 0.84) + 24.0 * wall_steps + 34.0 * settle_dip
			var knee_l_val: float = lerpf(-28.0, -126.0, press_w) - 32.0 * maxf(0.0, wall_steps) - 52.0 * settle_dip
			var hip_r_val: float = 76.0 * kick_w + lerpf(8.0, 96.0, smoothstep(0.56, 0.84, u)) * (1.0 - stand_w * 0.84) - 24.0 * wall_steps + 28.0 * settle_dip
			var knee_r_val: float = -96.0 * kick_w + lerpf(-26.0, -112.0, press_w) - 32.0 * maxf(0.0, -wall_steps) - 46.0 * settle_dip
			p["hip_l"] = Vector3(clampf(hip_l_val, -28.0, 116.0), 10.0, -10.0)
			p["knee_l"] = Vector3(clampf(knee_l_val, -128.0, -12.0), 0.0, 0.0)
			p["ankle_l"] = Vector3(24.0 * settle_dip - 16.0 * kick_w, 0.0, 0.0)
			p["hip_r"] = Vector3(clampf(hip_r_val, -28.0, 112.0), -10.0, 10.0)
			p["knee_r"] = Vector3(clampf(knee_r_val, -128.0, -12.0), 0.0, 0.0)
			p["ankle_r"] = Vector3(24.0 * settle_dip + 18.0 * kick_w, 0.0, 0.0)
			return p

		&"env_obstacle_bump":
			# Choque/tropiezo físico contra caja/mesa (amortigua el golpe con manos y hombro y rebota el torso)
			var hit_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			p["pelvis_pos"] = (p.get("pelvis_pos", Vector3(0.0, 0.86, 0.0)) as Vector3) + Vector3(0.04 * hit_w, -0.10 * hit_w, 0.14 * hit_w)
			p["pelvis"] = Vector3(12.0 * hit_w, -14.0 * hit_w, 10.0 * hit_w)
			p["waist"] = Vector3(18.0 * hit_w, -10.0 * hit_w, 8.0 * hit_w)
			p["chest"] = Vector3(14.0 * hit_w, -12.0 * hit_w, 6.0 * hit_w)
			p["head"] = Vector3(-16.0 * hit_w, 10.0 * hit_w, 0.0)
			p["shoulder_l"] = Vector3(74.0, 16.0, -24.0 * hit_w)
			p["elbow_l"] = Vector3(lerpf(86.0, 32.0, hit_w), 0.0, 0.0)
			p["wrist_l"] = Vector3(-42.0 * hit_w, 0.0, 0.0)
			p["shoulder_r"] = Vector3(68.0, -16.0, 24.0 * hit_w)
			p["elbow_r"] = Vector3(lerpf(86.0, 28.0, hit_w), 0.0, 0.0)
			p["wrist_r"] = Vector3(-42.0 * hit_w, 0.0, 0.0)
			p["hip_l"] = Vector3(36.0 * hit_w + 14.0, 6.0, -8.0)
			p["knee_l"] = Vector3(-56.0 * hit_w - 22.0, 0.0, 0.0)
			p["hip_r"] = Vector3(24.0 * hit_w - 8.0, -6.0, 8.0)
			p["knee_r"] = Vector3(-48.0 * hit_w - 18.0, 0.0, 0.0)
			return p

		&"env_slam_grab_carry":
			# Fase 1: Agarrar al rival por cuello/hombros y empujarlo corriendo hacia la pared/mesa/caja/barandal
			var drive_cyc: float = sin(u * PI * 3.0)
			var lean_w: float = smoothstep(0.0, 0.25, u)
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.84, 0.78, lean_w), -0.08 * lean_w)
			p["pelvis"] = Vector3(-18.0 * lean_w, 10.0 * drive_cyc, 0.0)
			p["waist"] = Vector3(-24.0 * lean_w, -8.0 * drive_cyc, 0.0)
			p["chest"] = Vector3(-16.0 * lean_w, -10.0 * drive_cyc, 0.0)
			p["head"] = Vector3(18.0 * lean_w, 0.0, 0.0)
			# Brazos extendidos hacia adelante sujetando firmemente el cuello y hombro del rival
			p["shoulder_l"] = Vector3(lerpf(62.0, 96.0, lean_w), 18.0, -14.0)
			p["elbow_l"] = Vector3(lerpf(64.0, 42.0, lean_w), 0.0, 0.0)
			p["wrist_l"] = Vector3(-20.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(68.0, 102.0, lean_w), -18.0, 14.0)
			p["elbow_r"] = Vector3(lerpf(64.0, 38.0, lean_w), 0.0, 0.0)
			p["wrist_r"] = Vector3(-20.0, 0.0, 0.0)
			# Zancadas potentes de empuje
			p["hip_l"] = Vector3(26.0 + 34.0 * drive_cyc, 6.0, -8.0)
			p["knee_l"] = Vector3(-36.0 - 26.0 * maxf(0.0, drive_cyc), 0.0, 0.0)
			p["hip_r"] = Vector3(26.0 - 34.0 * drive_cyc, -6.0, 8.0)
			p["knee_r"] = Vector3(-36.0 - 26.0 * maxf(0.0, -drive_cyc), 0.0, 0.0)
			return p

		&"env_slam_wall":
			# Fase 2 (Pared/Pilar): Empuje explosivo con todo el cuerpo estampando al rival contra la pared
			var thrust_w: float = smoothstep(0.0, 0.34, u) * (1.0 - smoothstep(0.62, 1.0, u))
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.84, 0.76, thrust_w), -0.18 * thrust_w)
			p["pelvis"] = Vector3(-16.0 * thrust_w, -18.0 * thrust_w, 0.0)
			p["waist"] = Vector3(-22.0 * thrust_w, -14.0 * thrust_w, 0.0)
			p["chest"] = Vector3(-18.0 * thrust_w, -10.0 * thrust_w, 0.0)
			p["head"] = Vector3(16.0 * thrust_w, 10.0 * thrust_w, 0.0)
			p["shoulder_l"] = Vector3(lerpf(92.0, 118.0, thrust_w), 12.0, -10.0)
			p["elbow_l"] = Vector3(lerpf(56.0, 14.0, thrust_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(96.0, 122.0, thrust_w), -12.0, 10.0)
			p["elbow_r"] = Vector3(lerpf(52.0, 12.0, thrust_w), 0.0, 0.0)
			p["hip_l"] = Vector3(42.0 * thrust_w + 10.0, 8.0, -8.0)
			p["knee_l"] = Vector3(-52.0 * thrust_w - 18.0, 0.0, 0.0)
			p["hip_r"] = Vector3(-28.0 * thrust_w, -6.0, 8.0)
			p["knee_r"] = Vector3(-18.0, 0.0, 0.0)
			return p

		&"env_slam_table":
			# Fase 2 (Mesa): Elevación breve y martillazo violento hacia ABAJO estampando la cara del rival contra la mesa
			var lift_w: float = smoothstep(0.0, 0.22, u) * (1.0 - smoothstep(0.22, 0.44, u))
			var smash_w: float = smoothstep(0.24, 0.48, u) * (1.0 - smoothstep(0.76, 1.0, u))
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.86, 0.64, smash_w) + 0.06 * lift_w, -0.14 * smash_w)
			p["pelvis"] = Vector3(12.0 * lift_w - 34.0 * smash_w, -10.0 * smash_w, 0.0)
			p["waist"] = Vector3(16.0 * lift_w - 46.0 * smash_w, -8.0 * smash_w, 0.0)
			p["chest"] = Vector3(10.0 * lift_w - 32.0 * smash_w, 0.0, 0.0)
			p["head"] = Vector3(-8.0 * lift_w + 20.0 * smash_w, 0.0, 0.0)
			var arm_p: float = lerpf(124.0, 44.0, smoothstep(0.20, 0.50, u))
			p["shoulder_l"] = Vector3(arm_p, 16.0, -14.0)
			p["elbow_l"] = Vector3(lerpf(56.0, 26.0, smash_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(arm_p + 6.0, -16.0, 14.0)
			p["elbow_r"] = Vector3(lerpf(56.0, 22.0, smash_w), 0.0, 0.0)
			p["hip_l"] = Vector3(54.0 * smash_w + 14.0, 8.0, -8.0)
			p["knee_l"] = Vector3(-76.0 * smash_w - 22.0, 0.0, 0.0)
			p["hip_r"] = Vector3(36.0 * smash_w, -8.0, 8.0)
			p["knee_r"] = Vector3(-54.0 * smash_w - 18.0, 0.0, 0.0)
			return p

		&"env_slam_crate":
			# Fase 2 (Caja): Giro lateral de cadera lanzando al rival de costado/espaldas contra el borde de la caja
			var wind_w: float = smoothstep(0.0, 0.24, u) * (1.0 - smoothstep(0.24, 0.46, u))
			var slam_w: float = smoothstep(0.26, 0.54, u) * (1.0 - smoothstep(0.78, 1.0, u))
			var twist: float = lerpf(32.0, -48.0, smoothstep(0.20, 0.56, u)) * (1.0 - smoothstep(0.76, 1.0, u))
			p["pelvis_pos"] = Vector3(-0.08 * slam_w, lerpf(0.84, 0.72, slam_w), -0.14 * slam_w)
			p["pelvis"] = Vector3(-22.0 * slam_w, twist * 0.55, -8.0 * slam_w)
			p["waist"] = Vector3(-28.0 * slam_w, twist * 0.70, 0.0)
			p["chest"] = Vector3(-20.0 * slam_w, twist * 0.85, 0.0)
			p["head"] = Vector3(14.0 * slam_w, -twist * 0.45, 0.0)
			p["shoulder_l"] = Vector3(lerpf(76.0, 88.0, slam_w) + 18.0 * wind_w, 22.0, -20.0 * slam_w)
			p["elbow_l"] = Vector3(lerpf(62.0, 24.0, slam_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(82.0, 62.0, slam_w) + 22.0 * wind_w, -20.0, 18.0 * slam_w)
			p["elbow_r"] = Vector3(lerpf(62.0, 22.0, slam_w), 0.0, 0.0)
			p["hip_l"] = Vector3(44.0 * slam_w + 12.0, 12.0, -10.0)
			p["knee_l"] = Vector3(-62.0 * slam_w - 20.0, 0.0, 0.0)
			p["hip_r"] = Vector3(18.0 * slam_w - 8.0, -10.0, 10.0)
			p["knee_r"] = Vector3(-34.0 * slam_w - 16.0, 0.0, 0.0)
			return p

		&"env_slam_railing":
			# Fase 2 (Barandal): Estampa y doblado violento del rival sobre la barra del barandal
			var ram_w: float = smoothstep(0.0, 0.42, u) * (1.0 - smoothstep(0.72, 1.0, u))
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.84, 0.74, ram_w), -0.16 * ram_w)
			p["pelvis"] = Vector3(-24.0 * ram_w, -12.0 * ram_w, 0.0)
			p["waist"] = Vector3(-34.0 * ram_w, -10.0 * ram_w, 0.0)
			p["chest"] = Vector3(-26.0 * ram_w, 0.0, 0.0)
			p["head"] = Vector3(20.0 * ram_w, 0.0, 0.0)
			p["shoulder_l"] = Vector3(lerpf(98.0, 68.0, ram_w), 14.0, -16.0)
			p["elbow_l"] = Vector3(lerpf(48.0, 20.0, ram_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(lerpf(104.0, 72.0, ram_w), -14.0, 16.0)
			p["elbow_r"] = Vector3(lerpf(48.0, 18.0, ram_w), 0.0, 0.0)
			p["hip_l"] = Vector3(46.0 * ram_w + 10.0, 8.0, -8.0)
			p["knee_l"] = Vector3(-58.0 * ram_w - 18.0, 0.0, 0.0)
			p["hip_r"] = Vector3(-24.0 * ram_w, -6.0, 8.0)
			p["knee_r"] = Vector3(-22.0, 0.0, 0.0)
			return p

		&"env_victim_dragged":
			# Víctima agarrada y arrastrada sin control hacia el objeto
			var stumb: float = sin(u * PI * 4.0)
			p["pelvis_pos"] = Vector3(0.04 * stumb, 0.78, 0.06)
			p["pelvis"] = Vector3(16.0, 12.0 * stumb, 6.0 * stumb)
			p["waist"] = Vector3(22.0, -10.0 * stumb, 8.0 * stumb)
			p["chest"] = Vector3(18.0, 0.0, 0.0)
			p["head"] = Vector3(-24.0, 12.0 * stumb, 10.0 * stumb)
			p["shoulder_l"] = Vector3(58.0, 26.0, -34.0)
			p["elbow_l"] = Vector3(72.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(54.0, -26.0, 34.0)
			p["elbow_r"] = Vector3(68.0, 0.0, 0.0)
			p["hip_l"] = Vector3(14.0 + 28.0 * stumb, 8.0, -10.0)
			p["knee_l"] = Vector3(-44.0 - 20.0 * maxf(0.0, stumb), 0.0, 0.0)
			p["hip_r"] = Vector3(14.0 - 28.0 * stumb, -8.0, 10.0)
			p["knee_r"] = Vector3(-44.0 - 20.0 * maxf(0.0, -stumb), 0.0, 0.0)
			return p

		&"env_victim_slammed_wall":
			# Víctima estampada de golpe contra la pared (espalda/cabeza achatada contra el muro y rebote)
			var imp_w: float = smoothstep(0.0, 0.28, u)
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.82, 0.70, imp_w), 0.14 * imp_w)
			p["pelvis"] = Vector3(26.0 * imp_w, 0.0, 8.0 * imp_w)
			p["waist"] = Vector3(32.0 * imp_w, 0.0, 0.0)
			p["chest"] = Vector3(24.0 * imp_w, 0.0, 0.0)
			p["head"] = Vector3(-38.0 * imp_w, 16.0 * imp_w, 14.0 * imp_w)
			p["shoulder_l"] = Vector3(24.0, 36.0, -56.0 * imp_w)
			p["elbow_l"] = Vector3(44.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(20.0, -36.0, 56.0 * imp_w)
			p["elbow_r"] = Vector3(44.0, 0.0, 0.0)
			p["hip_l"] = Vector3(34.0 * imp_w, 10.0, -12.0)
			p["knee_l"] = Vector3(-58.0 * imp_w, 0.0, 0.0)
			p["hip_r"] = Vector3(26.0 * imp_w, -10.0, 12.0)
			p["knee_r"] = Vector3(-52.0 * imp_w, 0.0, 0.0)
			return p

		&"env_victim_slammed_table", &"env_victim_slammed_crate", &"env_victim_slammed_railing":
			# Víctima estampada boca abajo / doblada brutalmente sobre la mesa, caja o barandal
			var bend_w: float = smoothstep(0.0, 0.30, u)
			var low_y: float = 0.54 if action_type == &"env_victim_slammed_table" else 0.62
			p["pelvis_pos"] = Vector3(0.0, lerpf(0.82, low_y, bend_w), -0.12 * bend_w)
			p["pelvis"] = Vector3(-42.0 * bend_w, 8.0 * bend_w, 0.0)
			p["waist"] = Vector3(-58.0 * bend_w, 0.0, 10.0 * bend_w)
			p["chest"] = Vector3(-46.0 * bend_w, 0.0, 0.0)
			p["head"] = Vector3(-24.0 * bend_w, 22.0 * bend_w, 18.0 * bend_w)
			p["shoulder_l"] = Vector3(84.0 * bend_w, 24.0, -38.0 * bend_w)
			p["elbow_l"] = Vector3(38.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(78.0 * bend_w, -24.0, 38.0 * bend_w)
			p["elbow_r"] = Vector3(38.0, 0.0, 0.0)
			p["hip_l"] = Vector3(48.0 * bend_w, 10.0, -10.0)
			p["knee_l"] = Vector3(-68.0 * bend_w, 0.0, 0.0)
			p["hip_r"] = Vector3(38.0 * bend_w, -10.0, 10.0)
			p["knee_r"] = Vector3(-56.0 * bend_w, 0.0, 0.0)
			return p

		&"pain_leg_stumble":
			# Tropiezo / fallo físico de rodilla por dolor severo en piernas: la rodilla cede, cae el peso al frente
			# y ambos brazos se abren instintivamente para recuperar el equilibrio sin caerse.
			var buck_w: float = sin(clampf(u, 0.0, 1.0) * PI)
			var drop_w: float = smoothstep(0.0, 0.38, u) * (1.0 - smoothstep(0.42, 1.0, u))
			p["pelvis_pos"] = Vector3(0.10 * buck_w, lerpf(0.86, 0.54, drop_w), -0.14 * buck_w)
			p["pelvis"] = Vector3(-16.0 * drop_w, -18.0 * buck_w, -16.0 * buck_w)
			p["waist"] = Vector3(-28.0 * drop_w, 12.0 * buck_w, -10.0 * buck_w)
			p["chest"] = Vector3(-22.0 * drop_w, 14.0 * buck_w, -8.0 * buck_w)
			p["head"] = Vector3(14.0 * drop_w, -12.0 * buck_w, 10.0 * buck_w)
			p["shoulder_l"] = Vector3(42.0, 16.0, -48.0 * buck_w)
			p["elbow_l"] = Vector3(lerpf(82.0, 34.0, buck_w), 0.0, 0.0)
			p["shoulder_r"] = Vector3(34.0, -14.0, 52.0 * buck_w)
			p["elbow_r"] = Vector3(lerpf(82.0, 28.0, buck_w), 0.0, 0.0)
			p["hip_l"] = Vector3(lerpf(22.0, 74.0, drop_w), 10.0, -14.0)
			p["knee_l"] = Vector3(lerpf(-26.0, -108.0, drop_w), 0.0, 0.0)
			p["ankle_l"] = Vector3(24.0 * drop_w, 0.0, 0.0)
			p["hip_r"] = Vector3(lerpf(-8.0, 42.0, drop_w), -12.0, 16.0)
			p["knee_r"] = Vector3(lerpf(-20.0, -76.0, drop_w), 0.0, 0.0)
			p["ankle_r"] = Vector3(18.0 * drop_w, 0.0, 0.0)
			return p
	return p


## Postura natural de llevar un objeto pequeño sujetado en la mano (sin clipear la pierna).
func _apply_held_prop_carry_overlay(p: Dictionary) -> void:
	if _held_prop_hand_side == 0 or _env_action_type != &"":
		return
	if _combat_state not in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		return
	var is_left: bool = (_held_prop_hand_side < 0)
	var sgn: float = -1.0 if is_left else 1.0
	var sh_k: String = "shoulder_l" if is_left else "shoulder_r"
	var el_k: String = "elbow_l" if is_left else "elbow_r"
	var wr_k: String = "wrist_l" if is_left else "wrist_r"
	var cur_sh: Vector3 = p.get(sh_k, Vector3.ZERO) as Vector3
	var cur_el: Vector3 = p.get(el_k, Vector3.ZERO) as Vector3
	var cur_wr: Vector3 = p.get(wr_k, Vector3.ZERO) as Vector3
	var carry_sh: Vector3 = Vector3(34.0 if _combat_readiness > 0.35 else 24.0, -sgn * 10.0, sgn * 15.0)
	var carry_el: Vector3 = Vector3(82.0 if _combat_readiness > 0.35 else 66.0, 0.0, 0.0)
	var carry_wr: Vector3 = Vector3(8.0, -sgn * 6.0, 0.0)
	var blend_w: float = 0.78 if not _is_sprinting else 0.62
	p[sh_k] = cur_sh.lerp(carry_sh, blend_w)
	p[el_k] = cur_el.lerp(carry_el, blend_w)
	p[wr_k] = cur_wr.lerp(carry_wr, blend_w)


func _apply_door_push_overlay(p: Dictionary) -> void:
	if _door_push_weight <= 0.02:
		return
	var w: float = _door_push_weight
	var ef: float = _door_push_effort
	var is_left: bool = _door_push_side < 0.0
	# Si está herido sujetándose el abdomen con la mano derecha (o izquierda con arma), empujar la puerta con el brazo libre
	if _get_wounded_loco_weight() >= 0.30 and _combat_readiness < 0.55:
		is_left = not _has_weapon
		w *= 0.78
	var sgn: float = -1.0 if is_left else 1.0

	var clav_k: String = "clavicle_l" if is_left else "clavicle_r"
	var sh_k: String = "shoulder_l" if is_left else "shoulder_r"
	var el_k: String = "elbow_l" if is_left else "elbow_r"
	var wr_k: String = "wrist_l" if is_left else "wrist_r"

	# Pequeña inclinación orgánica del torso metiendo el hombro del lado que empuja la puerta
	var cur_chest: Vector3 = p.get("chest", Vector3.ZERO) as Vector3
	p["chest"] = cur_chest + Vector3(-4.5 * w * (0.4 + ef * 0.6), -sgn * 8.5 * w, 0.0)

	# Brazo se eleva a altura de pecho/hoja de puerta y presiona con la palma extendida (Y hacia adentro para no abrir el codo afuera)
	var target_clav: Vector3 = Vector3(2.0, sgn * 10.0, -sgn * 4.0)
	var target_sh: Vector3 = Vector3(64.0 + ef * 12.0, sgn * (8.0 + ef * 4.0), -sgn * 6.0)
	var target_el: Vector3 = Vector3(44.0 - ef * 18.0, 0.0, 0.0)
	var target_wr: Vector3 = Vector3(-42.0 - ef * 12.0, sgn * 8.0, 0.0)

	p[clav_k] = (p.get(clav_k, Vector3.ZERO) as Vector3).lerp(target_clav, w)
	p[sh_k] = (p.get(sh_k, Vector3.ZERO) as Vector3).lerp(target_sh, w)
	p[el_k] = (p.get(el_k, Vector3.ZERO) as Vector3).lerp(target_el, w)
	p[wr_k] = (p.get(wr_k, Vector3.ZERO) as Vector3).lerp(target_wr, w)


## Apoyo físico e inmersivo contra paredes, barandillas, mesas y cajas fuera de combate (1 mano más cercana o 2 manos de frente).
## Cuando el personaje está herido o agotado, descarga su peso corporal real sobre la pared/objeto con jadeo y cabeza caída.
func _apply_out_of_combat_surface_brace_overlay(p: Dictionary, move_ratio: float) -> void:
	if _combat_state == CombatEnums.CombatState.GUARDING or _is_sprinting or _is_stealth_mode or _door_push_weight > 0.35 or _env_action_type != &"":
		return
	var out_w: float = smoothstep(0.46, 0.12, _combat_readiness)
	if out_w <= 0.02:
		return

	var wl: float = _env_brace_weight_l * out_w
	var wr: float = _env_brace_weight_r * out_w
	var w_max: float = maxf(wl, wr)
	if w_max <= 0.02:
		return

	var both_w: float = minf(wl, wr)
	var wound_w: float = _get_wounded_loco_weight()
	var fatigue_w: float = clampf((0.42 - _stamina_ratio) / 0.42, 0.0, 1.0) * 0.55
	var strain: float = clampf(maxf(wound_w, fatigue_w), 0.0, 1.0)
	var stand_w: float = 1.0 - smoothstep(0.08, 0.45, move_ratio)
	var heave: float = sin(_time * (4.2 + strain * 1.7)) * strain

	if both_w > 0.10:
		# APOYO A DOS MANOS DE FRENTE (pared, mesa, barandilla o caja):
		# Siempre retrocede ligeramente la cadera (+Z) para mantener el pecho/cabeza fuera del muro y que los brazos carguen el peso real.
		var is_low: bool = _env_brace_top_l or _env_brace_top_r
		var front_dist: float = clampf(minf(-_env_brace_local_l.z, -_env_brace_local_r.z), 0.32, 0.95)
		var front_room: float = smoothstep(0.42, 0.66, front_dist)
		var pitch_waist: float = lerpf(-4.5, -16.0, strain) * lerpf(0.45, 1.0, front_room) if not is_low else lerpf(-10.0, -24.0, strain)
		var pitch_chest: float = lerpf(-3.0, -12.0, strain) * lerpf(0.45, 1.0, front_room) if not is_low else lerpf(-8.0, -18.0, strain)
		var pelvis_drop: float = lerpf(-0.010, -0.052, strain) if not is_low else lerpf(-0.020, -0.066, strain)
		var pelvis_back: float = lerpf(0.036, 0.078, strain) + (1.0 - front_room) * 0.045
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, pelvis_drop * both_w, pelvis_back * both_w)
		p["waist"] = (p["waist"] as Vector3) + Vector3(pitch_waist * both_w, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3((pitch_chest + heave * 3.2) * both_w, 0.0, 0.0)
		p["neck"] = (p["neck"] as Vector3) + Vector3(lerpf(3.0, -9.0, strain) * both_w, 0.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3((lerpf(2.0, -14.0, strain) - heave * 2.0) * both_w, 0.0, 0.0)
		p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(1.5 * both_w, -4.5 * both_w, 3.0 * strain * both_w)
		p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(1.5 * both_w, 4.5 * both_w, -3.0 * strain * both_w)
		if stand_w > 0.05 and strain > 0.08:
			p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-11.0 * strain * both_w * stand_w, 0.0, 0.0)
			p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-11.0 * strain * both_w * stand_w, 0.0, 0.0)
	else:
		# APOYO CON LA MANO MÁS CERCANA:
		# NUNCA empujar hombro/cabeza dentro de la pared: comprobar holgura real lateral antes de inclinar el torso.
		var is_left: bool = wl >= wr
		var sgn: float = -1.0 if is_left else 1.0
		var w1: float = wl if is_left else wr
		var is_top: bool = _env_brace_top_l if is_left else _env_brace_top_r
		var local_pt: Vector3 = _env_brace_local_l if is_left else _env_brace_local_r
		var side_dist: float = absf(local_pt.x)
		# Si el muro está muy pegado al costado (< 0.56m), separar suavemente la pelvis hacia afuera para cero clipping de hombro/cabeza
		var side_room: float = smoothstep(0.48, 0.72, side_dist)
		var push_away_x: float = -sgn * clampf((0.52 - side_dist) * 0.45, 0.0, 0.065) * w1
		var lean_into_x: float = sgn * lerpf(0.008, 0.032, strain) * side_room * w1
		var lat_shift: float = push_away_x + lean_into_x
		var drop_y: float = lerpf(-0.006, -0.042, strain) * w1

		# Inclinación lateral estrictamente proporcional al espacio libre real (0° si está pegado al muro -> jamás atraviesa la pared)
		var roll_lean: float = -sgn * lerpf(1.5, 6.2 + (2.5 if is_top else 0.0), strain) * side_room * w1
		var pitch_lean: float = lerpf(-1.5, -10.0 - (4.5 if is_top else 0.0), strain) * w1
		var yaw_turn: float = -sgn * lerpf(2.0, 5.5, strain) * side_room * w1

		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(lat_shift, drop_y, 0.0)
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, yaw_turn * 0.30, -roll_lean * 0.25)
		p["waist"] = (p["waist"] as Vector3) + Vector3(pitch_lean * 0.55, yaw_turn * 0.40, roll_lean * 0.50)
		p["chest"] = (p["chest"] as Vector3) + Vector3((pitch_lean * 0.45 + heave * 2.6 * w1), yaw_turn * 0.50, roll_lean * 0.40)
		p["neck"] = (p["neck"] as Vector3) + Vector3(lerpf(0.0, -6.5, strain) * w1, -yaw_turn * 0.40, -roll_lean * 0.35)
		p["head"] = (p["head"] as Vector3) + Vector3((lerpf(0.0, -10.5, strain) - heave * 1.8) * w1, -yaw_turn * 0.45, -roll_lean * 0.35)
		var clav_k: String = "clavicle_l" if is_left else "clavicle_r"
		p[clav_k] = (p[clav_k] as Vector3) + Vector3(1.5 * w1, sgn * 5.0 * w1, -sgn * (1.8 + 3.0 * strain) * w1)
		if stand_w > 0.05 and strain > 0.08:
			var knee_k: String = "knee_l" if is_left else "knee_r"
			p[knee_k] = (p[knee_k] as Vector3) + Vector3(-10.0 * strain * w1 * stand_w, 0.0, 0.0)

	# Pre-posicionar los brazos FK hacia el objetivo de contacto (prepara clavícula/hombro de forma orgánica antes del IK exacto)
	if wl > 0.02:
		_blend_env_brace_arm_fk(p, true, wl, _env_brace_local_l, _env_brace_top_l, strain)
	if wr > 0.02:
		_blend_env_brace_arm_fk(p, false, wr, _env_brace_local_r, _env_brace_top_r, strain)


func _blend_env_brace_arm_fk(p: Dictionary, is_left: bool, w: float, local_pt: Vector3, is_top: bool, strain: float) -> void:
	var sgn: float = -1.0 if is_left else 1.0
	var sh_k: String = "shoulder_l" if is_left else "shoulder_r"
	var el_k: String = "elbow_l" if is_left else "elbow_r"
	var wr_k: String = "wrist_l" if is_left else "wrist_r"

	var sh_ref: Vector3 = Vector3(sgn * 0.18, 1.36 - strain * 0.08, -0.02)
	var rel: Vector3 = local_pt - sh_ref
	var fwd_amt: float = clampf(-rel.z / 0.58, -0.25, 1.0)
	var out_amt: float = clampf((rel.x * sgn) / 0.52, -0.15, 1.0)
	var dist_3d: float = clampf(rel.length(), 0.22, 0.68)

	var target_sh_x: float = (lerpf(22.0, 62.0, clampf(fwd_amt, 0.0, 1.0)) if not is_top else lerpf(24.0, 48.0, clampf(fwd_amt, 0.0, 1.0))) + strain * 6.0
	var target_sh_y: float = sgn * lerpf(-4.0, 12.0, clampf(fwd_amt, 0.0, 1.0))
	var target_sh_z: float = sgn * lerpf(6.0, 38.0, clampf(out_amt, 0.0, 1.0))
	var target_el_x: float = lerpf(64.0, 24.0, clampf((dist_3d - 0.24) / 0.42, 0.0, 1.0))
	var target_wr_x: float = -34.0 if is_top else -48.0

	p[sh_k] = (p.get(sh_k, Vector3.ZERO) as Vector3).lerp(Vector3(target_sh_x, target_sh_y, target_sh_z), w)
	p[el_k] = (p.get(el_k, Vector3.ZERO) as Vector3).lerp(Vector3(target_el_x, 0.0, 0.0), w)
	p[wr_k] = (p.get(wr_k, Vector3.ZERO) as Vector3).lerp(Vector3(target_wr_x, sgn * 8.0, 0.0), w)


## Mezcla escalonada realista al entrar/salir de combate (piernas -> torso -> brazos).
## Si está herido, unifica la transición para que no se mezclen poses rotas al salir de amenaza.
func _blend_combat_readiness_staggered(relaxed_p: Dictionary, boxing_p: Dictionary, r: float) -> Dictionary:
	var rc: float = clampf(r, 0.0, 1.0)
	if rc <= 0.001:
		return relaxed_p
	if rc >= 0.999:
		return boxing_p

	var w_wound: float = _get_wounded_loco_weight()
	var w_sync: float = smoothstep(0.06, 0.94, rc)
	var w_legs: float = lerpf(smoothstep(0.0, 0.56, rc), w_sync, w_wound)
	var w_torso: float = lerpf(smoothstep(0.14, 0.78, rc), w_sync, w_wound)
	var w_arms: float = lerpf(smoothstep(0.24, 1.0, rc), w_sync, w_wound)

	var out: Dictionary = {}
	var pos_a: Vector3 = relaxed_p.get("pelvis_pos", Vector3(0.0, 0.92, 0.0)) as Vector3
	var pos_b: Vector3 = boxing_p.get("pelvis_pos", Vector3(0.0, 0.87, 0.0)) as Vector3
	out["pelvis_pos"] = pos_a.lerp(pos_b, w_legs)

	for k: String in ["pelvis", "hip_l", "knee_l", "ankle_l", "hip_r", "knee_r", "ankle_r"]:
		out[k] = (relaxed_p.get(k, Vector3.ZERO) as Vector3).lerp(boxing_p.get(k, Vector3.ZERO) as Vector3, w_legs)
	for k: String in ["waist", "chest", "neck", "head"]:
		out[k] = (relaxed_p.get(k, Vector3.ZERO) as Vector3).lerp(boxing_p.get(k, Vector3.ZERO) as Vector3, w_torso)
	for k: String in ["clavicle_l", "shoulder_l", "elbow_l", "wrist_l", "clavicle_r", "shoulder_r", "elbow_r", "wrist_r"]:
		out[k] = (relaxed_p.get(k, Vector3.ZERO) as Vector3).lerp(boxing_p.get(k, Vector3.ZERO) as Vector3, w_arms)
	return out


## Carrera atlética explosiva inclinada hacia adelante (`[ Shift ]`, fiel a referencia):
## - Fuerte impulso frontal del torso (~40°), mirada nivelada al frente, rodillas altas y zancada larga.
## - Braceo cerrado a 90°–112° subiendo hasta el pecho en oposición exacta a las piernas.
## - Si está herido (< 60% HP): corre/trota encorvado sujetándose las costillas/estómago con cojera pesada.
## Fase con la que hay que ordenar el braceo para que el brazo LLEGUE adelante a la vez que el muslo contrario.
## `thigh_peak_u` = punto del ciclo en que el muslo izquierdo está más alto. El resto compensa lo que tardan en
## responder el resorte del hombro y el suavizado del esqueleto, que a cadencia de carrera es un cuarto de ciclo.
func _get_arm_swing_phase(thigh_peak_u: float) -> float:
	var r: float = _step_phase_rate / 14.0
	var spring_lag: float = atan2(1.84 * r, 1.0 - r * r)
	var skeleton_lag: float = atan(_step_phase_rate / 34.0)
	return _step_phase + (1.0 - thigh_peak_u) * TAU + spring_lag + skeleton_lag


func _pose_athletic_sprint(move_ratio: float) -> Dictionary:
	var planar_speed: float = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z).length()
	var run_presence: float = clampf(planar_speed / 3.95, 0.42, 1.0)
	var w_loco: float = _get_wounded_loco_weight()
	# run_c = +1 cuando la PIERNA IZQUIERDA va adelante -> BRAZO DERECHO adelante y BRAZO IZQUIERDO atrás
	var arm_phase: float = _get_arm_swing_phase(0.77)
	var run_c: float = cos(arm_phase) * run_presence
	var waist_lag: float = cos(arm_phase - 0.10) * run_presence
	var chest_lag: float = cos(arm_phase - 0.18) * run_presence
	var elbow_lag: float = cos(arm_phase - 0.30) * run_presence
	var wrist_lag: float = cos(arm_phase - 0.50) * run_presence
	var hip_roll: float = sin(_step_phase) * run_presence
	var bounce_y: float = (absf(sin(_step_phase)) - 0.46) * 0.084 * run_presence * lerpf(1.0, 0.62, w_loco)
	var lat_norm: float = clampf(_smoothed_local_vel.x / maxf(1.0, _max_move_speed), -1.0, 1.0)
	var lat_lean: float = lat_norm * _get_straight_travel_weight()
	var turn_lead: float = _get_turn_lead_deg()
	var acc_lean: float = clampf(-_local_accel.z * 1.15 + _start_push_weight * 8.5, -7.5, 13.0)

	var l_fwd_drive: float = clampf(-run_c, 0.0, 1.0)
	var r_fwd_drive: float = clampf(run_c, 0.0, 1.0)

	# Carrera explosiva con peso real: torso inclinado al frente, bombeo frontal de brazos (mejilla-cadera) y pisadas rectas
	var p: Dictionary = {
		"pelvis_pos": Vector3(-hip_roll * 0.022, 0.850 + bounce_y * (1.0 - get_gait_blend()) - _brake_recoil * 0.068, -0.095),
		"pelvis": Vector3(-9.5 - _start_push_weight * 5.0, -run_c * 14.0, hip_roll * 4.8 - lat_lean * 5.5),
		"waist": Vector3(-23.5 - acc_lean * 0.62 + _brake_recoil * 18.0, waist_lag * 12.5, -hip_roll * 4.2 - lat_lean * 4.6),
		"chest": Vector3(-19.5 - acc_lean * 0.48 + bounce_y * 32.0 + _brake_recoil * 14.0, chest_lag * 17.0, -hip_roll * 2.6 - lat_lean * 3.0),
		"neck": Vector3(21.0 + acc_lean * 0.42 - _brake_recoil * 12.0, -chest_lag * 9.5 + turn_lead * 0.4, 0.0),
		"head": Vector3(17.5 + acc_lean * 0.30 - _brake_recoil * 10.0, -chest_lag * 8.5 + turn_lead * 0.6, 0.0),
		"clavicle_l": Vector3(3.0, chest_lag * 9.5, -2.0 - hip_roll * 2.2),
		"shoulder_l": Vector3(44.0 - run_c * 74.0, -5.0 - l_fwd_drive * 10.0, -5.2 - r_fwd_drive * 2.8),
		"elbow_l": Vector3(92.0 + maxf(0.0, -elbow_lag) * 26.0 - maxf(0.0, elbow_lag) * 18.0, 0.0, 0.0),
		"wrist_l": Vector3(-wrist_lag * 10.0, -8.0 - wrist_lag * 6.0, 0.0),
		"clavicle_r": Vector3(3.0, chest_lag * 9.5, 2.0 + hip_roll * 2.2),
		"shoulder_r": Vector3(44.0 + run_c * 74.0, 5.0 + r_fwd_drive * 10.0, 5.2 + l_fwd_drive * 2.8),
		"elbow_r": Vector3(92.0 + maxf(0.0, elbow_lag) * 26.0 - maxf(0.0, -elbow_lag) * 18.0, 0.0, 0.0),
		"wrist_r": Vector3(wrist_lag * 10.0, 8.0 + wrist_lag * 6.0, 0.0),
		"hip_l": Vector3(8.0, 0.0, 1.5),
		"knee_l": Vector3(-16.0, 0.0, 0.0),
		"ankle_l": Vector3(6.0, 0.0, 0.0),
		"hip_r": Vector3(-8.0, 0.0, -1.5),
		"knee_r": Vector3(-16.0, 0.0, 0.0),
		"ankle_r": Vector3(6.0, 0.0, 0.0),
	}

	var eff_stride: float = lerpf(74.0, 42.0, w_loco)
	var eff_lift: float = lerpf(118.0, 74.0, w_loco)
	_apply_true_directional_legs(p, maxf(move_ratio, run_presence), 8.0, -8.0, -14.0, -14.0, eff_stride, eff_lift, 9.5, true)
	# Al correr con tubo/arma en mano derecha: brazo armado firme a un costado sin atravesar el pecho
	if _has_weapon:
		p["shoulder_r"] = Vector3(12.0 + run_c * 24.0, -7.0, 11.0)
		p["elbow_r"] = Vector3(66.0 + maxf(0.0, elbow_lag) * 18.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-14.0, 4.0, 0.0)
	# Al correr estando HERIDO: se encorva más protegiendo el abdomen con una mano mientras trota cojeando
	if w_loco > 0.05:
		_apply_wounded_clutch_pose(p, w_loco * 0.92, run_presence, true)
	return p


## Ciclo biomecánico humano de zancada AMPLIA (apertura y extensión real de piernas en caminata y sprint):
## - En sprint: rodilla delantera sube alta y adelantada (+82°), pantorrilla se extiende al frente antes del contacto,
##   y la pierna trasera empuja completamente estirada detrás del cuerpo (-58°) creando una tijera atlética real.
## - En caminata: paso abierto talón-punta (+48° adelante / -44° atrás) con extensión limpia de pierna.
## Devuelve Vector4(hip_x_deg, knee_x_deg, ankle_x_deg, pelvis_vault_y_meters).
func _sample_human_leg_cycle(u: float, stride_deg: float, swing_knee_deg: float, is_sprint: bool) -> Vector4:
	var uc: float = fposmod(u, 1.0)
	var hip_x: float = 0.0
	var knee_x: float = -8.0
	var ankle_x: float = 0.0
	var vault_y: float = 0.0

	if is_sprint:
		# SPRINT ATLÉTICO REAL DE TIJERA ABIERTA (frente +78° extendido / atrás -54° real tras resorte):
		var peak_front_hip: float = stride_deg * 1.15 # ~85° muslo muy arriba y adelante!
		var strike_hip: float = stride_deg * 0.96     # ~71° pierna abierta bien adelantada al pisar
		var back_push_hip: float = -stride_deg * 0.95 # ~-70° objetivo -> alcanza -52° real estirado atrás!
		var peak_swing_knee: float = maxf(swing_knee_deg, 114.0)
		if uc < 0.12:
			# 1. CONTACTO FRONTAL -> CARGA: pierna entra ABIERTA y extendida al frente y absorbe el impacto
			var t: float = smoothstep(0.0, 1.0, uc / 0.12)
			hip_x = lerpf(strike_hip, stride_deg * 0.24, t)
			knee_x = lerpf(-12.0, -34.0, t)
			ankle_x = lerpf(16.0, -6.0, t)
			vault_y = lerpf(0.0, -0.056, t)
		elif uc < 0.42:
			# 2. EMPUJE TRASERO POTENTE: la pierna barre rápido atrás y se estira completa detrás del cuerpo!
			var t: float = clampf((uc - 0.12) / 0.30, 0.0, 1.0)
			var push_t: float = pow(t, 0.72)
			hip_x = lerpf(stride_deg * 0.24, back_push_hip, push_t)
			knee_x = lerpf(-34.0, -10.0, smoothstep(0.0, 0.70, t))
			ankle_x = lerpf(-6.0, -42.0, smoothstep(0.28, 1.0, t))
			vault_y = lerpf(-0.056, 0.048, sin(t * PI * 0.72))
		elif uc < 0.52:
			# 3. MESETA DE EXTENSIÓN TRASERA + DESPEGUE: sostiene el empuje estirado atrás para que el resorte abra toda la tijera
			var t: float = smoothstep(0.0, 1.0, (uc - 0.42) / 0.10)
			hip_x = lerpf(back_push_hip, back_push_hip * 0.82, t)
			knee_x = lerpf(-10.0, -68.0, t)
			ankle_x = lerpf(-42.0, -16.0, t)
			vault_y = lerpf(0.036, 0.0, t)
		elif uc < 0.74:
			# 4. IMPULSO ALTO DE RODILLA AL FRENTE (HIGH-KNEE DRIVE): el muslo sube explosivo adelante!
			var t: float = clampf((uc - 0.52) / 0.22, 0.0, 1.0)
			var drive_t: float = pow(t, 0.54)
			hip_x = lerpf(back_push_hip * 0.82, peak_front_hip, drive_t)
			knee_x = lerpf(-68.0, -peak_swing_knee, sin(t * PI * 0.65))
			ankle_x = lerpf(-16.0, 8.0, t)
			vault_y = 0.0
		else:
			# 5. EXTENSIÓN FRONTAL TEMPRANA (u=0.74..1.00): la pantorrilla se despliega al frente con tiempo real
			# para que la pierna completa llegue ABIERTA Y EXTENDIDA antes de pisar el suelo!
			var t: float = clampf((uc - 0.74) / 0.26, 0.0, 1.0)
			var whip_t: float = pow(t, 0.65)
			hip_x = lerpf(peak_front_hip, strike_hip, smoothstep(0.0, 1.0, t))
			knee_x = lerpf(-peak_swing_knee * 0.92, -12.0, whip_t)
			ankle_x = lerpf(8.0, 16.0, t)
			vault_y = 0.0
		return Vector4(hip_x, knee_x, ankle_x, vault_y)

	# CAMINATA ABIERTA Y HUMANA (zancada amplia talón-punta, rodilla limpia y extensión trasera completa):
	var load_knee: float = -24.0
	var mid_knee: float = -7.0
	var break_knee: float = -48.0
	var peak_swing_knee_w: float = maxf(swing_knee_deg, 76.0)
	var load_vault: float = -0.042
	var peak_vault: float = 0.026
	var mid_end_vault: float = lerpf(load_vault, peak_vault, sin(0.65 * PI))
	var toe_off_ankle: float = -30.0

	if uc < 0.14:
		# 1. HEEL-STRIKE -> CARGA: pierna entra bien extendida adelante (+48°) y la rodilla absorbe el paso
		var t: float = smoothstep(0.0, 1.0, uc / 0.14)
		hip_x = lerpf(stride_deg * 1.04, stride_deg * 0.52, t)
		knee_x = lerpf(-5.0, load_knee, t)
		ankle_x = lerpf(20.0, -4.0, t)
		vault_y = lerpf(0.0, load_vault, t)
	elif uc < 0.45:
		# 2. APOYO MEDIO -> EXTENSIÓN TRASERA: el cuerpo pasa sobre la pierna y la extiende firme hacia atrás
		var t: float = smoothstep(0.0, 1.0, (uc - 0.14) / 0.31)
		hip_x = lerpf(stride_deg * 0.52, -stride_deg * 0.88, t)
		knee_x = lerpf(load_knee, mid_knee, t)
		ankle_x = lerpf(-4.0, 12.0, t)
		vault_y = lerpf(load_vault, peak_vault, sin(t * PI * 0.65))
	elif uc < 0.57:
		# 3. EMPUJE DE PUNTA (TOE-OFF): pierna trasera completamente atrás empuja y quiebra la rodilla
		var t: float = smoothstep(0.0, 1.0, (uc - 0.45) / 0.12)
		hip_x = lerpf(-stride_deg * 0.88, -stride_deg * 0.94, t)
		knee_x = lerpf(mid_knee, break_knee, t)
		ankle_x = lerpf(12.0, toe_off_ankle, t)
		vault_y = lerpf(mid_end_vault, 0.0, t)
	elif uc < 0.81:
		# 4. VUELO DELANTERO TEMPRANO: el muslo cruza rápido hacia adelante para abrir claramente la zancada
		var t: float = clampf((uc - 0.57) / 0.24, 0.0, 1.0)
		var drive_w: float = pow(t, 0.68)
		hip_x = lerpf(-stride_deg * 0.94, stride_deg * 0.98, drive_w)
		knee_x = lerpf(break_knee, -peak_swing_knee_w, sin(t * PI))
		ankle_x = lerpf(toe_off_ankle, 6.0, t)
		vault_y = 0.0
	else:
		# 5. EXTENSIÓN TERMINAL: la pantorrilla se estira al frente preparando el apoyo largo de talón
		var t: float = smoothstep(0.0, 1.0, (uc - 0.81) / 0.19)
		hip_x = lerpf(stride_deg * 0.98, stride_deg * 1.04, t)
		knee_x = lerpf(break_knee * 0.85, -5.0, t)
		ankle_x = lerpf(6.0, 20.0, t)
		vault_y = 0.0

	return Vector4(hip_x, knee_x, ankle_x, vault_y)


## Aplica zancadas humanas biomecánicas 100% coherentes con la dirección 2D real (adelante, atrás, lateral y diagonales)
## con tracking anatómico de rodillas hacia fuera y nivelación limpia de tobillos.
func _apply_true_directional_legs(
	p: Dictionary,
	move_ratio: float,
	base_hip_l_x: float,
	base_hip_r_x: float,
	base_knee_l: float,
	base_knee_r: float,
	stride_deg: float,
	lift_deg: float,
	lateral_deg: float,
	is_sprint: bool = false
) -> void:
	var planar_v: Vector2 = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z)
	var speed: float = planar_v.length()
	var brake_knee: float = -_brake_recoil * 24.0
	var leg_limp: float = maxf(_get_part_hurt(CombatEnums.BodyPart.LEGS, 0.72), _get_wounded_loco_weight() * 0.82)
	if speed < 0.06 or move_ratio < 0.04:
		# Si está girando en el sitio, levantar y plantar los pies en pasos reales de pivote
		if _turn_step_weight > 0.05:
			var tu_l: float = fposmod(_step_phase / TAU, 1.0)
			var tu_r: float = fposmod(tu_l + 0.5, 1.0)
			var lift_l: float = sin(clampf((tu_l - 0.55) / 0.45, 0.0, 1.0) * PI) if tu_l >= 0.55 else 0.0
			var lift_r: float = sin(clampf((tu_r - 0.55) / 0.45, 0.0, 1.0) * PI) if tu_r >= 0.55 else 0.0
			var tw: float = _turn_step_weight
			var t_hip_l: float = base_hip_l_x + lift_l * 15.0 * tw
			var t_hip_r: float = base_hip_r_x + lift_r * 15.0 * tw
			var t_knee_l: float = base_knee_l - lift_l * 26.0 * tw - (1.0 - lift_l) * 4.0 * tw
			var t_knee_r: float = base_knee_r - lift_r * 26.0 * tw - (1.0 - lift_r) * 4.0 * tw
			p["hip_l"] = Vector3(t_hip_l, (p["hip_l"] as Vector3).y + _turn_step_dir * 6.0 * tw, clampf((p["hip_l"] as Vector3).z - lift_l * 3.0 * tw, -10.0, 4.0))
			p["hip_r"] = Vector3(t_hip_r, (p["hip_r"] as Vector3).y + _turn_step_dir * 6.0 * tw, clampf((p["hip_r"] as Vector3).z + lift_r * 3.0 * tw, -4.0, 10.0))
			p["knee_l"] = Vector3(t_knee_l, 0.0, 0.0)
			p["knee_r"] = Vector3(t_knee_r, 0.0, 0.0)
			p["ankle_l"] = Vector3(-(t_hip_l + t_knee_l) * 0.90, 0.0, 0.0)
			p["ankle_r"] = Vector3(-(t_hip_r + t_knee_r) * 0.90, 0.0, 0.0)
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3((lift_l - lift_r) * 0.018 * tw, -0.012 * tw, 0.0)
			return
		var k_l: float = base_knee_l + brake_knee
		var k_r: float = base_knee_r + brake_knee - leg_limp * 18.0
		var track_l: float = clampf(absf(k_l) * 0.14, 0.0, 10.0)
		var track_r: float = clampf(absf(k_r) * 0.14, 0.0, 10.0)
		p["hip_l"] = Vector3(base_hip_l_x, maxf((p["hip_l"] as Vector3).y, track_l), (p["hip_l"] as Vector3).z)
		p["hip_r"] = Vector3(base_hip_r_x + leg_limp * 10.0, minf((p["hip_r"] as Vector3).y, -track_r), (p["hip_r"] as Vector3).z + leg_limp * 5.0)
		p["knee_l"] = Vector3(k_l, 0.0, 0.0)
		p["knee_r"] = Vector3(k_r, 0.0, 0.0)
		p["ankle_l"] = Vector3(-(base_hip_l_x + k_l) * 0.94, 0.0, -(p["hip_l"] as Vector3).z * 0.45)
		p["ankle_r"] = Vector3(-(base_hip_r_x + leg_limp * 10.0 + k_r) * 0.94, 0.0, -(p["hip_r"] as Vector3).z * 0.45)
		if leg_limp > 0.05:
			# Descarga el peso sobre la pierna sana inclinando ligeramente la cadera y el tronco
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(-0.052 * leg_limp, -0.028 * leg_limp, 0.0)
			p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, 0.0, 6.5 * leg_limp)
			p["waist"] = (p["waist"] as Vector3) + Vector3(-3.0 * leg_limp, 0.0, -5.5 * leg_limp)
		return

	var dir2: Vector2 = planar_v / speed
	var fwd_comp: float = -dir2.y # +1 adelante (-Z), -1 atrás (+Z)
	var lat_comp: float = dir2.x  # +1 derecha (+X), -1 izquierda (-X)
	var fwd_abs: float = absf(fwd_comp)

	# Si retrocede, invertimos la dirección del ciclo para pisar de punta hacia atrás con naturalidad
	var u_base: float = fposmod(_step_phase / TAU, 1.0)
	var u_l: float = u_base if fwd_comp >= 0.0 else fposmod(1.0 - u_base, 1.0)
	var u_r: float = fposmod(u_l + 0.5, 1.0)

	# COJERA BIOMECÁNICA REAL y fluida cuando las piernas o el cuerpo recibieron daño (sin tirones bruscos)
	var stride_r: float = stride_deg * lerpf(1.0, 0.66, leg_limp)
	var lift_r: float = maxf(20.0, maxf(26.0, lift_deg) * lerpf(1.0, 0.68, leg_limp))
	var leg_l: Vector4 = _sample_human_leg_cycle(u_l, stride_deg * lerpf(1.0, 0.90, leg_limp), maxf(26.0, lift_deg), is_sprint)
	var leg_r: Vector4 = _sample_human_leg_cycle(u_r, stride_r, lift_r, is_sprint)

	var weight_m: float = smoothstep(0.04, 0.72, move_ratio)
	var fwd_sign: float = 1.0 if fwd_comp >= 0.0 else -0.82

	# Mezclar limpio hacia el ciclo de zancada abierta y compensar la inclinación frontal de la pelvis
	# (si la pelvis inclina -10° adelante, sin compensación las piernas quedarían 10° atrás!)
	var pelvis_pitch_comp: float = clampf(-(p["pelvis"] as Vector3).x, 0.0, 18.0) * weight_m
	var lat_abs: float = absf(lat_comp)
	var hip_l_x: float = lerpf(base_hip_l_x, base_hip_l_x * 0.10 + leg_l.x * fwd_sign, weight_m * clampf(fwd_abs + 0.45, 0.0, 1.0)) + pelvis_pitch_comp
	var hip_r_x: float = lerpf(base_hip_r_x, base_hip_r_x * 0.10 + leg_r.x * fwd_sign, weight_m * clampf(fwd_abs + 0.45, 0.0, 1.0)) + pelvis_pitch_comp

	# En paso lateral (A/D): elevación discreta y limpia de rodilla sin abrir piernas de más
	var lat_lift_l: float = (sin(clampf((u_l - 0.55) / 0.45, 0.0, 1.0) * PI) if u_l >= 0.55 else 0.0) * lat_abs * weight_m
	var lat_lift_r: float = (sin(clampf((u_r - 0.55) / 0.45, 0.0, 1.0) * PI) if u_r >= 0.55 else 0.0) * lat_abs * weight_m
	hip_l_x += lat_lift_l * 14.0
	hip_r_x += lat_lift_r * 14.0

	# Abducción/aducción compensada con el balanceo de pelvis:
	# al caminar o correr recto (adelante/atrás), las piernas compensan pelvis.z y pelvis.y para avanzar en línea recta sin abrirse a los costados.
	var pel_rot: Vector3 = p["pelvis"] as Vector3
	var pel_roll_comp: float = -clampf(pel_rot.z, -10.0, 10.0) * 0.90 * fwd_abs * weight_m
	var pel_yaw_comp: float = -clampf(pel_rot.y, -15.0, 15.0) * 0.85 * fwd_abs * weight_m
	var straight_track_adduct: float = 2.4 * fwd_abs * weight_m * (1.0 - lat_abs * 0.85)
	var lat_wave: float = sin(_step_phase) * weight_m * lat_comp
	var base_lz: float = (p["hip_l"] as Vector3).z
	var base_rz: float = (p["hip_r"] as Vector3).z
	var safe_lat: float = minf(lateral_deg, 11.0)
	var hip_l_z: float = clampf(base_lz * (1.0 - weight_m * 0.65) + pel_roll_comp + straight_track_adduct + lat_wave * safe_lat - maxf(0.0, -lat_comp) * 4.5 * weight_m, -11.5, 8.5)
	var hip_r_z: float = clampf(base_rz * (1.0 - weight_m * 0.65) + pel_roll_comp - straight_track_adduct - lat_wave * safe_lat + maxf(0.0, lat_comp) * 4.5 * weight_m + leg_limp * 5.0 * weight_m, -8.5, 11.5)

	var knee_l_x: float = lerpf(base_knee_l, leg_l.y, weight_m) - lat_lift_l * 22.0 + brake_knee * 0.65
	var knee_r_x: float = lerpf(base_knee_r, leg_r.y, weight_m) - lat_lift_r * 22.0 + brake_knee * 0.65 - leg_limp * 7.0 * weight_m

	# Rodillas y pies alineados rectos al frente compensando el giro de pelvis (zancada 100% hacia delante y hacia atrás)
	var knee_out_l: float = maxf(0.0, -lat_comp) * 4.5 * weight_m
	var knee_out_r: float = maxf(0.0, lat_comp) * 4.5 * weight_m + leg_limp * 4.5 * weight_m
	var hip_l_y: float = clampf(lerpf((p["hip_l"] as Vector3).y, knee_out_l + pel_yaw_comp, weight_m * 0.90), -14.0, 14.0)
	var hip_r_y: float = clampf(lerpf((p["hip_r"] as Vector3).y, -knee_out_r + pel_yaw_comp, weight_m * 0.90), -14.0, 14.0)

	# Tobillo con talón/punta realista y articulación limpia en cada pisada
	var ankle_l_x: float = lerpf(-(hip_l_x + knee_l_x) * 0.88, leg_l.z, weight_m * clampf(fwd_abs + 0.30, 0.0, 1.0))
	var ankle_r_x: float = lerpf(-(hip_r_x + knee_r_x) * 0.88, leg_r.z, weight_m * clampf(fwd_abs + 0.30, 0.0, 1.0))

	# Bóveda vertical y transferencia lateral sutil de peso sobre la pierna de apoyo (sin bamboleo exagerado)
	# Con el ciclo de pasos IK activo, la altura de la cadera la pone el péndulo del planificador
	var vault_sum: float = (leg_l.w + leg_r.w) * weight_m * (1.0 - get_gait_blend())
	var stance_shift_x: float = (-cos(_step_phase) * 0.015 * weight_m) * clampf(fwd_abs, 0.35, 1.0)
	var limp_dip: float = 0.0
	if leg_limp > 0.04:
		var injured_stance: float = sin(clampf(u_r / 0.58, 0.0, 1.0) * PI) if u_r < 0.58 else 0.0
		limp_dip = injured_stance * leg_limp * weight_m
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(-2.5 * limp_dip, 3.0 * limp_dip, -4.5 * limp_dip)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-3.5 * limp_dip, -2.5 * limp_dip, -5.5 * limp_dip)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-2.5 * limp_dip, -3.0 * limp_dip, -4.0 * limp_dip)
		stance_shift_x += 0.024 * limp_dip - 0.014 * leg_limp * weight_m
	var cur_ppos: Vector3 = p["pelvis_pos"] as Vector3
	p["pelvis_pos"] = cur_ppos + Vector3(stance_shift_x, vault_sum - _brake_recoil * 0.020 - limp_dip * 0.032, 0.0)

	p["hip_l"] = Vector3(hip_l_x, hip_l_y, hip_l_z)
	p["hip_r"] = Vector3(hip_r_x, hip_r_y, hip_r_z)
	p["knee_l"] = Vector3(knee_l_x, 0.0, 0.0)
	p["knee_r"] = Vector3(knee_r_x, 0.0, 0.0)
	p["ankle_l"] = Vector3(ankle_l_x, 0.0, -(pel_rot.z + hip_l_z) * 0.55)
	p["ankle_r"] = Vector3(ankle_r_x, 0.0, -(pel_rot.z + hip_r_z) * 0.55)


## Postura de Sigilo agachado ágil, fluido y rápido (rodillas flexionadas, torso perfilado y zancadas fluidas con balanceo natural).
func _pose_stealth_crouch(move_ratio: float) -> Dictionary:
	var breath: float = sin(_time * 2.8) * 0.008
	var planar_spd: float = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z).length()
	var stalk_presence: float = clampf(planar_spd / 2.4, 0.0, 1.25)
	var lat_norm: float = clampf(_smoothed_local_vel.x / maxf(1.6, _max_move_speed * 0.72), -1.0, 1.0)
	var fwd_norm: float = clampf(-_smoothed_local_vel.z / maxf(1.6, _max_move_speed * 0.72), -1.0, 1.0)
	var step_c: float = cos(_step_phase) * minf(1.0, stalk_presence)
	var fast_lean: float = clampf((planar_spd - 2.3) / 1.3, 0.0, 1.0)
	var p: Dictionary = {
		"pelvis_pos": Vector3(lat_norm * 0.05, 0.715 + breath - absf(sin(_step_phase)) * 0.022 * minf(1.0, stalk_presence) - fast_lean * 0.025, -0.05 - fwd_norm * 0.03),
		"pelvis": Vector3(-7.0 - fast_lean * 5.0, -6.0 - step_c * 7.5, -lat_norm * 5.0 + sin(_step_phase) * 2.2 * minf(1.0, stalk_presence)),
		"waist": Vector3(-16.0 - fast_lean * 7.0, -3.0 + step_c * 6.5, -lat_norm * 4.5),
		"chest": Vector3(-14.0 - fast_lean * 5.0, -3.0 + step_c * 8.5, 0.0),
		"neck": Vector3(13.0 + fast_lean * 4.0, 4.0 - step_c * 4.5, 0.0),
		"head": Vector3(14.0 + fast_lean * 4.0, 4.0 - step_c * 4.0, 0.0),
		# Brazos atléticos equilibrando el sigilo rápido (acompañan la zancada sin perder perfil bajo)
		"clavicle_l": Vector3(0.0, 6.0, -3.0),
		"shoulder_l": Vector3(32.0 - step_c * 18.0, 12.0, 8.0),
		"elbow_l": Vector3(72.0 - clampf(-step_c, 0.0, 1.0) * 14.0, 0.0, 0.0),
		"wrist_l": Vector3(0.0, 0.0, 0.0),
		"clavicle_r": Vector3(0.0, -6.0, 3.0),
		"shoulder_r": Vector3(32.0 + step_c * 18.0, -12.0, -8.0),
		"elbow_r": Vector3(76.0 - clampf(step_c, 0.0, 1.0) * 14.0, 0.0, 0.0),
		"wrist_r": Vector3(0.0, 0.0, 0.0),
		"hip_l": Vector3(48.0, 4.0, -4.5),
		"knee_l": Vector3(-70.0, 0.0, 0.0),
		"ankle_l": Vector3(22.0, 0.0, 0.0),
		"hip_r": Vector3(36.0, -4.0, 4.5),
		"knee_r": Vector3(-64.0, 0.0, 0.0),
		"ankle_r": Vector3(26.0, 0.0, 0.0),
	}
	var stride_amp: float = clampf(move_ratio * 1.15, 0.0, 1.25)
	_apply_true_directional_legs(p, stride_amp, 48.0, 34.0, -70.0, -62.0, 26.0 + fast_lean * 8.0, 38.0 + fast_lean * 10.0, 11.0)
	return p


## Postura y caminata humana expresiva (adiós rigidez robótica):
## fuerte caída pélvica y transferencia de peso, onda espinal con contra-rotación marcada de hombros,
## braceo pendular amplio con codos sueltos y cabeza estabilizada hacia donde miras.
func _pose_relaxed_street(move_ratio: float) -> Dictionary:
	var breath: float = sin(_time * 1.95) * 0.65 + sin(_time * 3.18) * 0.35
	var planar_speed: float = Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z).length()
	# Normalizar presencia de caminata contra la velocidad real de caminar (~1.45 m/s) para que cada paso respire peso
	var walk_presence: float = clampf(planar_speed / 1.42, 0.0, 1.0)
	var fwd_comp: float = clampf(-_smoothed_local_vel.z / maxf(1.2, planar_speed), -1.0, 1.0) if planar_speed > 0.08 else 0.0
	var lat_comp: float = clampf(_smoothed_local_vel.x / maxf(1.2, planar_speed), -1.0, 1.0) if planar_speed > 0.08 else 0.0
	var dir_sign: float = 1.0 if fwd_comp >= -0.15 else -0.72

	# walk_c = +1 con la PIERNA IZQUIERDA adelante -> BRAZO DERECHO adelante, BRAZO IZQUIERDO atrás
	var arm_phase: float = _get_arm_swing_phase(0.93)
	var walk_c: float = cos(arm_phase) * walk_presence * dir_sign
	var waist_lag_c: float = cos(arm_phase - 0.12) * walk_presence * dir_sign
	var chest_lag_c: float = cos(arm_phase - 0.20) * walk_presence * dir_sign
	var elbow_lag_c: float = cos(arm_phase - 0.35) * walk_presence * dir_sign
	var wrist_lag_c: float = cos(arm_phase - 0.55) * walk_presence * dir_sign
	var pelvic_drop: float = sin(_step_phase) * 4.4 * walk_presence
	var lat_lean: float = lat_comp * _get_straight_travel_weight()
	var turn_lead: float = _get_turn_lead_deg()
	var acc_lean: float = clampf(-_local_accel.z * 0.90 + _start_push_weight * 6.0, -6.5, 9.5)

	var l_fwd_swing: float = clampf(-walk_c, 0.0, 1.0)
	var r_fwd_swing: float = clampf(walk_c, 0.0, 1.0)
	var w_loco: float = _get_wounded_loco_weight()

	# Caminata humana natural en plano sagital: brazos y pies oscilan limpiamente hacia delante y atrás, pegados al cuerpo
	var p: Dictionary = {
		"pelvis_pos": Vector3(0.0, 0.920 - 0.010 * walk_presence + breath * 0.004, -fwd_comp * 0.020 * walk_presence),
		"pelvis": Vector3(-1.5 * walk_presence, -walk_c * 8.0, pelvic_drop - lat_lean * 4.0),
		"waist": Vector3(-3.2 - acc_lean * 0.52 - walk_presence * 0.6 + _brake_recoil * 7.0, waist_lag_c * 7.5, -pelvic_drop * 0.95 - lat_lean * 3.8),
		"chest": Vector3(-1.8 - acc_lean * 0.38 + breath * 1.8 + _brake_recoil * 5.0, chest_lag_c * 11.5, -pelvic_drop * 0.42),
		"neck": Vector3(2.4 - breath * 0.6, -chest_lag_c * 6.0 + turn_lead * 0.4 + lat_lean * 4.2 * walk_presence, pelvic_drop * 0.18),
		"head": Vector3(-1.0 - breath * 0.8, -chest_lag_c * 5.0 + turn_lead * 0.6 + lat_lean * 5.0 * walk_presence, -pelvic_drop * 0.14),
		"clavicle_l": Vector3(0.5, chest_lag_c * 4.0, 0.6 - breath * 0.7 + pelvic_drop * 0.22),
		"shoulder_l": Vector3(2.0 + walk_presence * 4.0 - walk_c * 23.0 + _brake_recoil * 3.0, -1.5 - l_fwd_swing * 3.0 - lat_comp * 2.0, -5.0 - walk_presence * 3.0 - l_fwd_swing * 4.0),
		"elbow_l": Vector3(17.0 + maxf(0.0, -elbow_lag_c) * 15.0 - maxf(0.0, elbow_lag_c) * 6.0 + _brake_recoil * 14.0, 0.0, 0.0),
		"wrist_l": Vector3(-wrist_lag_c * 7.5, -3.0 - wrist_lag_c * 5.0, 0.0),
		"clavicle_r": Vector3(0.5, chest_lag_c * 4.0, -0.6 + breath * 0.7 - pelvic_drop * 0.22),
		"shoulder_r": Vector3(2.0 + walk_presence * 4.0 + walk_c * 23.0 + _brake_recoil * 3.0, 1.5 + r_fwd_swing * 3.0 - lat_comp * 2.0, 5.0 + walk_presence * 3.0 + r_fwd_swing * 4.0),
		"elbow_r": Vector3(17.0 + maxf(0.0, elbow_lag_c) * 15.0 - maxf(0.0, -elbow_lag_c) * 6.0 + _brake_recoil * 14.0, 0.0, 0.0),
		"wrist_r": Vector3(wrist_lag_c * 7.5, 3.0 + wrist_lag_c * 5.0, 0.0),
		"hip_l": Vector3(2.0, 0.0, 1.8),
		"knee_l": Vector3(-5.5, 0.0, 0.0),
		"ankle_l": Vector3(3.5, 0.0, 0.0),
		"hip_r": Vector3(-2.0, 0.0, -1.8),
		"knee_r": Vector3(-5.5, 0.0, 0.0),
		"ankle_r": Vector3(4.5, 0.0, 0.0),
	}

	var walk_stride: float = lerpf(37.5, 25.0, w_loco)
	var walk_lift: float = lerpf(64.0, 44.0, w_loco)
	_apply_true_directional_legs(p, maxf(move_ratio, walk_presence), 2.0, -2.0, -6.0, -6.0, walk_stride, walk_lift, 9.0, false)

	# Si lleva un arma (tubo/palo) fuera de combate: brazo relajado cerca de la cadera acompañando el paso con naturalidad
	if _has_weapon:
		p["shoulder_r"] = Vector3(5.0 + walk_c * 11.0, -4.0, 5.0)
		p["elbow_r"] = Vector3(22.0 + maxf(0.0, elbow_lag_c) * 9.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-14.0, 4.0, 0.0)

	# Si está HERIDO (< 60% HP): encorvamiento profundo, mano sujetando costillas/estómago y brazo libre colgando (ref. 00:05-00:09)
	if w_loco > 0.05:
		_apply_wounded_clutch_pose(p, w_loco, walk_presence, false)

	if _confrontation_mode > 0:
		_apply_npc_confrontation_posture(p, move_ratio)
	elif move_ratio < 0.12 and w_loco < 0.35:
		if _is_suspicious:
			_apply_suspicious_posture(p)
		elif _is_conversing:
			_apply_npc_conversation_gesture(p)
		elif _idle_gesture_id >= 0:
			_apply_relaxed_idle_gesture(p)

	return p


## Postura herida cinematográfica fiel a la referencia (00:05-00:09):
## - Torso profundamente encorvado y protegido hacia el costado herido con jadeo visible de pecho.
## - Mano derecha (o izquierda si lleva arma en la derecha) cruzada apretando el abdomen/costillas.
## - Brazo opuesto cayendo pesado hacia abajo para equilibrar cada paso cojeante.
## - Rodillas dobladas y centro de gravedad bajo incluso quieto.
func _apply_wounded_clutch_pose(p: Dictionary, w: float, move_presence: float, is_jog: bool) -> void:
	var cw: float = clampf(w, 0.0, 1.0)
	if cw <= 0.02:
		return
	var gasp: float = sin(_time * (4.1 + cw * 1.8)) * cw
	var step_heave: float = absf(sin(_step_phase)) * move_presence * cw
	var clutch_left: bool = _has_weapon
	# Si está herido apoyando la mano derecha contra una pared u objeto, pasar el sostén del abdomen a la mano izquierda libre
	if not _has_weapon and _env_brace_weight_r > 0.22 and _env_brace_weight_l < 0.20:
		clutch_left = true
	var both_brace: float = minf(_env_brace_weight_l, _env_brace_weight_r)
	var clutch_arm_w: float = cw * (1.0 - smoothstep(0.10, 0.55, both_brace))
	var sgn: float = -1.0 if clutch_left else 1.0 # +1 = mano derecha cruza al abdomen, -1 = mano izquierda

	# 1. Centro de gravedad bajo, torso ligeramente encorvado (anatómico, sin enterrar el brazo en el abdomen)
	var cur_pp: Vector3 = p["pelvis_pos"] as Vector3
	var target_py: float = lerpf(cur_pp.y, (0.835 if not is_jog else 0.815) - step_heave * 0.024 + gasp * 0.008, cw)
	p["pelvis_pos"] = Vector3(cur_pp.x + sgn * 0.015 * cw, target_py, cur_pp.z - 0.025 * cw)
	p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(-4.0 * cw, -sgn * 4.0 * cw, sgn * 3.0 * cw)
	p["waist"] = (p["waist"] as Vector3).lerp(Vector3((-15.0 if not is_jog else -17.0) - step_heave * 3.0, -sgn * 5.0, sgn * 4.5), cw)
	p["chest"] = (p["chest"] as Vector3).lerp(Vector3((-12.0 if not is_jog else -14.0) + gasp * 3.2 - step_heave * 2.0, -sgn * 6.0, sgn * 3.5), cw)
	p["neck"] = (p["neck"] as Vector3).lerp(Vector3(12.0 - gasp * 1.2, sgn * 6.0, -sgn * 3.0), cw)
	p["head"] = (p["head"] as Vector3).lerp(Vector3(5.0 - gasp * 1.5, sgn * 5.0, -sgn * 3.0), cw)

	# 2. Brazo que sujeta las costillas/abdomen SIN atravesar el pecho:
	# El codo se mantiene ligeramente ABIERTO hacia afuera (+Z en derecho, -Z en izquierdo) y adelantado (+X),
	# para que el antebrazo cruce por DELANTE del torso/chaqueta en vez de hundirse dentro del cuerpo.
	var c_clav: String = "clavicle_l" if clutch_left else "clavicle_r"
	var c_sh: String = "shoulder_l" if clutch_left else "shoulder_r"
	var c_el: String = "elbow_l" if clutch_left else "elbow_r"
	var c_wr: String = "wrist_l" if clutch_left else "wrist_r"
	if clutch_arm_w > 0.02:
		p[c_clav] = (p[c_clav] as Vector3).lerp(Vector3(2.0, sgn * 6.0, sgn * 4.0), clutch_arm_w)
		p[c_sh] = (p[c_sh] as Vector3).lerp(Vector3(36.0 + gasp * 2.0, sgn * 20.0, sgn * 15.0), clutch_arm_w)
		p[c_el] = (p[c_el] as Vector3).lerp(Vector3(88.0 + step_heave * 4.0, 0.0, 0.0), clutch_arm_w)
		p[c_wr] = (p[c_wr] as Vector3).lerp(Vector3(-8.0, sgn * 12.0, -sgn * 4.0), clutch_arm_w)

	# 3. Brazo libre colgando verticalmente con gravedad delante del muslo (compensa la inclinación del torso)
	if not clutch_left and _env_brace_weight_l < 0.20 and both_brace < 0.20:
		var free_swing: float = cos(_step_phase) * 11.0 * move_presence
		p["clavicle_l"] = (p["clavicle_l"] as Vector3).lerp(Vector3(-1.0, 2.0, 3.0), cw)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(25.0 - free_swing, -2.0, -10.0 - step_heave * 2.0), cw)
		p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(24.0 + step_heave * 7.0, 0.0, 0.0), cw)
		p["wrist_l"] = (p["wrist_l"] as Vector3).lerp(Vector3(-4.0, 4.0, 0.0), cw)

	# 4. Quieto estando herido (referencia 00:05): piernas firmes con rodillas ligeramente flexionadas sosteniendo el peso
	if move_presence < 0.10:
		p["hip_l"] = (p["hip_l"] as Vector3).lerp(Vector3(16.0, 6.0, -7.0), cw)
		p["knee_l"] = (p["knee_l"] as Vector3).lerp(Vector3(-26.0, 0.0, 0.0), cw)
		p["ankle_l"] = (p["ankle_l"] as Vector3).lerp(Vector3(10.0, 0.0, 3.0), cw)
		p["hip_r"] = (p["hip_r"] as Vector3).lerp(Vector3(-4.0, -7.0, 8.0), cw)
		p["knee_r"] = (p["knee_r"] as Vector3).lerp(Vector3(-20.0, 0.0, 0.0), cw)
		p["ankle_r"] = (p["ankle_r"] as Vector3).lerp(Vector3(18.0, 0.0, -3.0), cw)


## Postura de intimidación / amenaza callejera del NPC antes de soltar puños:
## saca pecho, señala amenazante y levanta las palmas listo para empujar.
func _apply_npc_confrontation_posture(p: Dictionary, move_ratio: float) -> void:
	var wave: float = sin(_time * 4.2 + _talk_offset)
	if _confrontation_mode == 1:
		# Amenaza verbal y gestual cara a cara (saca pecho, señala con la mano derecha)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.02, -0.03)
		p["chest"] = (p["chest"] as Vector3) + Vector3(6.0, -8.0, wave * 3.0)
		p["head"] = (p["head"] as Vector3) + Vector3(5.0, 8.0, wave * 5.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(56.0 + wave * 12.0, -10.0, 14.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(34.0 - wave * 14.0, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(24.0, 14.0, -24.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(44.0, 0.0, 0.0)
	else:
		# Tensión previa al empujón al pecho (ambos brazos altos y abiertos listos para empujar)
		var pulse: float = sin(_time * 5.5) * 6.0
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.04, -0.04)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-8.0, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-6.0, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(62.0 + pulse, 18.0, 14.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(72.0, 0.0, 0.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(62.0 + pulse, -18.0, -14.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(72.0, 0.0, 0.0)
	if move_ratio < 0.08:
		p["hip_l"] = Vector3(16.0, 8.0, -8.0)
		p["knee_l"] = Vector3(-22.0, 0.0, 0.0)
		p["hip_r"] = Vector3(-12.0, -8.0, 10.0)
		p["knee_r"] = Vector3(-18.0, 0.0, 0.0)


func _apply_npc_conversation_gesture(p: Dictionary) -> void:
	# Conversación natural callejera: gesticulación con manos/antebrazos y asentimiento de cabeza
	var t_talk: float = _time + _talk_offset
	var speaking_wave: float = clampf(sin(t_talk * 0.85), 0.0, 1.0)
	var hand_gest: float = sin(t_talk * 3.4) * speaking_wave
	var nod: float = sin(t_talk * 2.2) * (1.0 - speaking_wave * 0.5)

	p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(sin(t_talk * 0.7) * 0.035, 0.0, 0.0)
	p["chest"] = (p["chest"] as Vector3) + Vector3(-3.0, sin(t_talk * 1.1) * 7.0, 0.0)
	p["head"] = (p["head"] as Vector3) + Vector3(-nod * 7.0, sin(t_talk * 1.3) * 8.0, sin(t_talk * 0.9) * 5.0)
	p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(speaking_wave * 34.0 + hand_gest * 14.0, -10.0 * speaking_wave, 12.0 * speaking_wave)
	p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(speaking_wave * 62.0 - hand_gest * 14.0, 0.0, 0.0)
	p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(speaking_wave * 20.0 - hand_gest * 10.0, 8.0 * speaking_wave, -8.0 * speaking_wave)
	p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(speaking_wave * 44.0, 0.0, 0.0)


func _apply_suspicious_posture(p: Dictionary) -> void:
	# Postura de sospecha [?]: deja de hablar, se inclina ligeramente mirando el punto sospechoso
	p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.05, 0.0)
	p["waist"] = (p["waist"] as Vector3) + Vector3(-8.0, 0.0, 0.0)
	p["chest"] = (p["chest"] as Vector3) + Vector3(-6.0, 0.0, 0.0)
	p["head"] = (p["head"] as Vector3) + Vector3(8.0, sin(_time * 2.4) * 5.0, 6.0)
	p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(24.0, 8.0, 8.0)
	p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(44.0, 0.0, 0.0)
	p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(26.0, -8.0, -8.0)
	p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(48.0, 0.0, 0.0)
	p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-16.0, 0.0, 0.0)
	p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-16.0, 0.0, 0.0)


func _apply_relaxed_idle_gesture(p: Dictionary) -> void:
	var u: float = clampf(_idle_gesture_elapsed / maxf(0.1, _idle_gesture_duration), 0.0, 1.0)
	# Envolvente suave de campana (entra y sale con fluidez orgánica)
	var env: float = sin(u * PI)
	var wave: float = sin(u * TAU)

	match _idle_gesture_id:
		0:
			# 1. IDLE_WEIGHT_SHIFT: cambia el peso de una cadera a la otra
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(wave * 0.09, -absf(wave) * 0.025, 0.0)
			p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, wave * 8.0, -wave * 5.0)
			p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, -wave * 4.0, wave * 6.0)
			p["head"] = (p["head"] as Vector3) + Vector3(0.0, -wave * 6.0, -wave * 4.0)
			p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-maxf(0.0, -wave) * 14.0, 0.0, 0.0)
			p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-maxf(0.0, wave) * 14.0, 0.0, 0.0)
		1:
			# 2. IDLE_NECK_CRACK: estira y cruje el cuello a ambos lados
			p["neck"] = (p["neck"] as Vector3) + Vector3(env * 4.0, wave * 14.0, wave * 24.0)
			p["head"] = (p["head"] as Vector3) + Vector3(-env * 4.0, wave * 12.0, wave * 18.0)
			p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(0.0, 0.0, -env * 8.0)
			p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(0.0, 0.0, env * 8.0)
		2:
			# 3. IDLE_LOOK_AROUND: escanea el callejón vigilando izquierda y derecha
			p["chest"] = (p["chest"] as Vector3) + Vector3(0.0, wave * 16.0, 0.0)
			p["neck"] = (p["neck"] as Vector3) + Vector3(0.0, wave * 20.0, 0.0)
			p["head"] = (p["head"] as Vector3) + Vector3(-env * 3.0, wave * 24.0, -wave * 4.0)
		3:
			# 4. IDLE_SHOULDER_ROLL: rota los hombros hacia atrás aflojando los brazos
			var roll_x: float = sin(u * TAU * 1.5) * env
			var roll_y: float = cos(u * TAU * 1.5) * env
			p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(roll_x * 10.0, roll_y * 12.0, -env * 12.0)
			p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(-roll_x * 10.0, -roll_y * 12.0, env * 12.0)
			p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(roll_x * 14.0, 0.0, -env * 8.0)
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(-roll_x * 14.0, 0.0, env * 8.0)
			p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(env * 18.0, 0.0, 0.0)
			p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(env * 18.0, 0.0, 0.0)
		4:
			# 5. IDLE_KNUCKLE_CHECK: sube los puños, ajusta nudillos y vuelve a bajarlos
			p["chest"] = (p["chest"] as Vector3) + Vector3(-env * 5.0, 0.0, 0.0)
			p["head"] = (p["head"] as Vector3) + Vector3(-env * 10.0, 0.0, 0.0)
			p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(env * 46.0, env * 22.0, env * 18.0)
			p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(env * 78.0, 0.0, 0.0)
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(env * 46.0, -env * 22.0, -env * 18.0)
			p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(env * 78.0, 0.0, 0.0)
		_:
			# 6. IDLE_DEEP_BREATH: inhalación profunda de pecho y exhalación
			var inhale: float = pow(sin(u * PI), 1.4)
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, inhale * 0.022, 0.0)
			p["chest"] = (p["chest"] as Vector3) + Vector3(inhale * 7.0, 0.0, 0.0)
			p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(0.0, 0.0, -inhale * 11.0)
			p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(0.0, 0.0, inhale * 11.0)
			p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(-inhale * 4.0, 0.0, -inhale * 5.0)
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(-inhale * 4.0, 0.0, inhale * 5.0)


## Postura y juego de pies de boxeador real vivo con transferencia de peso orgánica multi-armónica.
func _pose_real_boxer_stance(move_ratio: float) -> Dictionary:
	var aggr: float = _aggression_intensity
	# Dos frecuencias armónicas irracionales para que el ritmo vivo nunca parezca un loop mecánico
	var wave_a: float = sin(_time * (2.15 + aggr * 0.85))
	var wave_b: float = sin(_time * (3.47 + aggr * 1.15) + 1.1)
	var breath: float = wave_a * 0.62 + wave_b * 0.38
	var weight_shift: float = sin(_time * (1.58 + aggr * 0.55)) * (1.0 - move_ratio * 0.65)
	var bounce: float = (0.5 + 0.5 * sin(_time * (4.35 + aggr * 1.4))) * (0.018 + aggr * 0.011) * (1.0 - move_ratio * 0.5)
	var weave_x: float = (wave_a * 0.028 + wave_b * 0.016) * (1.0 + aggr * 0.55)
	var weave_roll: float = (wave_a * 3.8 + wave_b * 2.4) * (1.0 + aggr * 0.6)

	var fwd_norm: float = clampf(-_smoothed_local_vel.z / _max_move_speed, -1.0, 1.0)
	var lat_norm: float = clampf(_smoothed_local_vel.x / _max_move_speed, -1.0, 1.0)
	var lat_lean: float = lat_norm * _get_straight_travel_weight()
	var turn_lead: float = _get_turn_lead_deg()

	var p: Dictionary = {
		"pelvis_pos": Vector3(weave_x + lat_norm * 0.042, 0.878 - aggr * 0.024 + bounce - move_ratio * 0.008, -fwd_norm * 0.032 + weight_shift * 0.025),
		"pelvis": Vector3(-2.0, -22.0 - aggr * 4.0 + weight_shift * 3.5, -lat_lean * 3.8),
		"waist": Vector3(-7.0 - aggr * 3.5 - fwd_norm * 4.5 + breath * 1.5, -7.0 - weight_shift * 2.0, -weave_roll * 0.52 - lat_lean * 6.0),
		"chest": Vector3(-7.5 - aggr * 4.5 + breath * 1.6, -9.0 - weight_shift * 2.5, -weave_roll * 0.64 - lat_lean * 4.2),
		"neck": Vector3(6.5 + aggr * 2.5 - breath * 1.2, 18.0 + turn_lead * 0.4 - weight_shift * 2.0, weave_roll * 0.45),
		"head": Vector3(5.5 - aggr * 3.0 - breath * 1.2, 22.0 + turn_lead * 0.6 + weight_shift * 2.5, -weave_roll * 0.30),
		"clavicle_l": Vector3(2.0, -4.0 - aggr * 3.0 + wave_b * 2.4, -5.0 - aggr * 2.0 - breath * 1.4),
		"shoulder_l": Vector3(60.0 + aggr * 8.0 + wave_a * 3.6 + wave_b * 2.0, -6.0 + wave_b * 2.2, -6.0),
		"elbow_l": Vector3(96.0 + aggr * 8.0 - wave_a * 4.0, 0.0, 0.0),
		"wrist_l": Vector3(-6.0 + wave_a * 4.0, -10.0 + wave_b * 5.0, 0.0),
		"clavicle_r": Vector3(2.0, 5.0 + aggr * 3.0 - wave_a * 2.0, 5.0 + aggr * 2.0 + breath * 1.4),
		"shoulder_r": Vector3(58.0 + aggr * 8.0 - wave_b * 2.8, 8.0 - wave_a * 2.0, 6.0),
		"elbow_r": Vector3(114.0 + aggr * 6.0 + wave_b * 3.2, 0.0, 0.0),
		"wrist_r": Vector3(-5.0 - wave_b * 4.0, 10.0 - wave_a * 5.0, 0.0),
		"hip_l": Vector3(16.0 + weight_shift * 3.5, 5.0, -4.5),
		"knee_l": Vector3(-20.0 - aggr * 4.0 - maxf(0.0, -weight_shift) * 4.0, 0.0, 0.0),
		"ankle_l": Vector3(6.0, 0.0, 0.0),
		"hip_r": Vector3(-11.0 + weight_shift * 3.5, -5.0, 5.5),
		"knee_r": Vector3(-17.0 - aggr * 4.0 - maxf(0.0, weight_shift) * 4.0, 0.0, 0.0),
		"ankle_r": Vector3(22.0, 0.0, 0.0),
	}

	_apply_true_directional_legs(p, move_ratio, 16.0 + weight_shift * 3.5, -11.0 + weight_shift * 3.5, -20.0 - aggr * 4.0, -17.0 - aggr * 4.0, 31.0, 64.0, 10.0, false)

	# Si empuña un arma (tubo/palo/bate): postura compacta y natural de peleador con bastón (sin abrir el brazo como espantapájaros)
	if _has_weapon:
		var wep_bob: float = sin(_time * (2.5 + aggr * 0.85))
		p["clavicle_r"] = Vector3(0.0, 6.0, 6.0)
		p["shoulder_r"] = Vector3(42.0 + aggr * 8.0 + wep_bob * 3.5, -14.0, 8.0)
		p["elbow_r"] = Vector3(88.0 + wep_bob * 4.5, 0.0, 0.0)
		p["wrist_r"] = Vector3(-6.0 + wep_bob * 4.0, -8.0, 0.0)
		p["shoulder_l"] = Vector3(60.0 + aggr * 6.0 + wave_a * 3.0, 18.0, 14.0)
		p["elbow_l"] = Vector3(94.0 - wave_a * 4.0, 0.0, 0.0)

	# Aplicar inercia física y guardia adaptativa SOLO en proporción a la alerta activa (evita mezclas raras al salir de amenaza)
	var w_combat: float = _get_wounded_loco_weight()
	var combat_active_w: float = clampf(_combat_readiness * (1.0 - w_combat * 0.55), 0.0, 1.0)
	if combat_active_w > 0.08:
		_apply_fluid_inertial_arms(p, combat_active_w)
	if _combat_readiness > 0.35 and w_combat < 0.72:
		_apply_adaptive_surround_guard(p, false)

	if _boxer_feint_id >= 0 and move_ratio < 0.14 and _surround_intensity < 0.45 and w_combat < 0.30 and _combat_readiness >= 0.75:
		_apply_live_boxer_feint(p)

	# Si está gravemente herido en posición de combate: guardia baja y pesada de boxeador herido
	# (encorvado protegiendo costillas/abdomen con la mano trasera y manteniendo la guardia alta lista, sin abrir los brazos)
	if w_combat > 0.08 and _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		_apply_wounded_combat_guard(p, w_combat)

	return p


## Guardia de combate herida realista: cuando el peleador está muy lastimado frente a un rival,
## baja su centro de gravedad, encorva ligeramente el torso, protege el abdomen/costillas con la mano trasera
## y mantiene la mano adelantada en guardia pesada (nunca se dobla 90° ni abre los brazos hacia afuera).
func _apply_wounded_combat_guard(p: Dictionary, w: float) -> void:
	var cw: float = clampf(w, 0.0, 1.0)
	if cw <= 0.02:
		return
	var gasp: float = sin(_time * (4.2 + cw * 1.8)) * cw
	var cur_pp: Vector3 = p["pelvis_pos"] as Vector3
	p["pelvis_pos"] = Vector3(cur_pp.x, lerpf(cur_pp.y, 0.815 + gasp * 0.009, cw * 0.80), cur_pp.z - 0.022 * cw)
	p["pelvis"] = (p["pelvis"] as Vector3).lerp(Vector3(-4.0, -24.0, 3.0), cw * 0.65)
	p["waist"] = (p["waist"] as Vector3).lerp(Vector3(-17.0, -8.0, 4.0), cw * 0.82)
	p["chest"] = (p["chest"] as Vector3).lerp(Vector3(-15.0 + gasp * 3.2, -10.0, 3.5), cw * 0.82)
	p["neck"] = (p["neck"] as Vector3).lerp(Vector3(14.0 - gasp * 1.2, 18.0, -2.0), cw * 0.82)
	p["head"] = (p["head"] as Vector3).lerp(Vector3(8.0 - gasp * 1.5, 22.0, -2.5), cw * 0.82)

	# Mano adelantada (izquierda): guardia baja/pesada con codo por fuera de las costillas (sin cruzar en X)
	p["clavicle_l"] = (p["clavicle_l"] as Vector3).lerp(Vector3(1.0, -4.0, -4.0), cw * 0.72)
	p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(50.0 + gasp * 2.5, -6.0, -8.0), cw * 0.78)
	p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(96.0, 0.0, 0.0), cw * 0.78)

	# Mano trasera (derecha, salvo si lleva arma): protege costillas/mandíbula con codo por fuera (+Z) sin enterrarse en el pecho
	if not _has_weapon:
		p["clavicle_r"] = (p["clavicle_r"] as Vector3).lerp(Vector3(2.0, 6.0, 4.0), cw * 0.78)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3).lerp(Vector3(44.0 + gasp * 2.0, 14.0, 10.0), cw * 0.84)
		p["elbow_r"] = (p["elbow_r"] as Vector3).lerp(Vector3(104.0, 0.0, 0.0), cw * 0.84)
		p["wrist_r"] = (p["wrist_r"] as Vector3).lerp(Vector3(-5.0, 10.0, -4.0), cw * 0.84)


## Acopla la física inercial real de brazos y clavículas (adelanto/atraso/arrastre de giro) a la pose actual.
func _apply_fluid_inertial_arms(p: Dictionary, scale_factor: float = 1.0) -> void:
	var sf: float = clampf(scale_factor, 0.0, 1.3)
	var yaw_lag: float = clampf(_smoothed_angular_vel * 1.6, -6.0, 6.0) * sf
	var acc_lean_x: float = clampf(-_local_accel.z * 0.9, -7.0, 7.0) * sf
	var acc_lean_z: float = clampf(-_local_accel.x * 1.1, -9.0, 9.0) * sf

	# Inercia orgánica del torso al girar o cambiar de dirección
	p["waist"] = (p["waist"] as Vector3) + Vector3(acc_lean_x * 0.55, -yaw_lag * 0.42, acc_lean_z * 0.65)
	p["chest"] = (p["chest"] as Vector3) + Vector3(acc_lean_x * 0.65, -yaw_lag * 0.65, acc_lean_z * 0.55)
	p["head"] = (p["head"] as Vector3) + Vector3(0.0, yaw_lag * 0.55, -acc_lean_z * 0.35)

	# Clavículas acompañan el adelanto/retroceso de cada brazo
	p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(0.0, -_arm_inertia_l.x * 0.45 * sf, -absf(_arm_inertia_l.x) * 0.12 * sf)
	p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(0.0, _arm_inertia_r.x * 0.45 * sf, absf(_arm_inertia_r.x) * 0.12 * sf)

	# Hombros, codos y muñecas se adelantan, retrasan y pronan con peso físico real
	p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(_arm_inertia_l.x * sf, _arm_inertia_l.y * 0.65 * sf, _arm_inertia_l.y * 0.35 * sf)
	var el_l: Vector3 = (p["elbow_l"] as Vector3) + Vector3(_arm_inertia_l.z * sf, 0.0, 0.0)
	el_l.x = clampf(el_l.x, 18.0, 142.0)
	p["elbow_l"] = el_l
	p["wrist_l"] = (p["wrist_l"] as Vector3) + Vector3(0.0, -_arm_inertia_l.x * 0.8 * sf, 0.0)

	p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(_arm_inertia_r.x * sf, _arm_inertia_r.y * 0.65 * sf, _arm_inertia_r.y * 0.35 * sf)
	var el_r: Vector3 = (p["elbow_r"] as Vector3) + Vector3(_arm_inertia_r.z * sf, 0.0, 0.0)
	el_r.x = clampf(el_r.x, 18.0, 142.0)
	p["elbow_r"] = el_r
	p["wrist_r"] = (p["wrist_r"] as Vector3) + Vector3(0.0, _arm_inertia_r.x * 0.8 * sf, 0.0)


## Adapta dinámicamente la guardia, postura de piernas, ángulo de hombros y escaneo de cabeza
## según quién está cerca alrededor en 360° (Duelo frontal, Flanco Izq/Der, Espalda o Rodeado).
func _apply_adaptive_surround_guard(p: Dictionary, is_active_guard: bool) -> void:
	if _nearby_enemy_count <= 0 and not is_active_guard:
		return

	var boost: float = 1.32 if is_active_guard else 1.0

	# 1. Ajuste por distancia al rival más cercano (cierra guardia vertical limpia sin cruzar codos en X)
	if _nearest_enemy_dist < 5.0:
		var close_t: float = clampf((3.1 - _nearest_enemy_dist) / 1.5, 0.0, 1.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(close_t * 8.0, -close_t * 2.5, 0.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(close_t * 10.0, 0.0, 0.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(close_t * 6.0, close_t * 2.5, 0.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(close_t * 6.0, 0.0, 0.0)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -close_t * 0.025, 0.0)

	# 2. Cobertura específica de FLANCO IZQUIERDO (sube guardia izquierda sobre sien izquierda sin cruzar al centro)
	var fl_w: float = clampf(_flank_left_w * 0.78, 0.0, 1.0) * boost
	if fl_w > 0.05:
		p["waist"] = (p["waist"] as Vector3) + Vector3(-fl_w * 3.0, fl_w * 10.0, fl_w * 5.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-fl_w * 4.0, fl_w * 12.0, fl_w * 6.0)
		p["head"] = (p["head"] as Vector3) + Vector3(-fl_w * 3.0, fl_w * 14.0, 0.0)
		p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(fl_w * 3.0, -fl_w * 4.0, -fl_w * 5.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(fl_w * 12.0, -fl_w * 4.0, -fl_w * 3.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(fl_w * 14.0, 0.0, 0.0)

	# 3. Cobertura específica de FLANCO DERECHO (sube escudo derecho sobre sien/costillas derechas)
	var fr_w: float = clampf(_flank_right_w * 0.78, 0.0, 1.0) * boost
	if fr_w > 0.05:
		p["waist"] = (p["waist"] as Vector3) + Vector3(-fr_w * 3.0, -fr_w * 10.0, -fr_w * 5.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-fr_w * 4.0, -fr_w * 12.0, -fr_w * 6.0)
		p["head"] = (p["head"] as Vector3) + Vector3(-fr_w * 3.0, -fr_w * 14.0, 0.0)
		p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(fr_w * 3.0, fr_w * 4.0, fr_w * 5.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(fr_w * 12.0, fr_w * 4.0, fr_w * 3.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(fr_w * 12.0, 0.0, 0.0)

	# 4. Alerta por la ESPALDA (baja gravedad, abre ligeramente perfil listo para pivotar 180°)
	var bk_w: float = clampf(_flank_back_w * 0.8, 0.0, 1.0) * boost
	if bk_w > 0.05:
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -bk_w * 0.04, 0.0)
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, bk_w * 14.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(0.0, sin(_time * 2.1) * 16.0 * bk_w, 0.0)

	# 5. MODO RODEADO 360° (2+ enemigos en múltiples flancos):
	# Base más baja y ancha, hombros cuadrados y guardia doble viva barriendo flancos
	var sur: float = clampf(_surround_intensity, 0.0, 1.0)
	if sur > 0.08:
		var sweep: float = sin(_time * 2.6) * sur
		var bias: float = _guard_bias_x * sur
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(sweep * 0.035, -sur * 0.055, 0.0)
		# Cuadrar la cadera/torso para no dar la espalda lateral completa a ningún flanco
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(0.0, sur * 18.0, -sweep * 4.0)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-sur * 6.0, sur * 6.0 - bias * 10.0 + sweep * 8.0, -bias * 6.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-sur * 7.0, sur * 8.0 - bias * 12.0 + sweep * 10.0, -bias * 6.0)
		# Escaneo activo de cabeza vigilando a los rivales que rodean
		p["neck"] = (p["neck"] as Vector3) + Vector3(-sur * 4.0, -sur * 10.0 + sweep * 12.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(-sur * 5.0, -sur * 12.0 + sweep * 18.0 - bias * 12.0, 0.0)
		# Doble escudo alto móvil paralelo (codos por fuera de las costillas, sin cruzarse al centro)
		p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(sur * 3.0, -sur * 4.0, -sur * 4.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(sur * 10.0 + maxf(0.0, -sweep) * 6.0, -sur * 4.0, -sur * 3.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(sur * 12.0, 0.0, 0.0)
		p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(sur * 3.0, sur * 4.0, sur * 4.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(sur * 10.0 + maxf(0.0, sweep) * 6.0, sur * 4.0, sur * 3.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(sur * 10.0, 0.0, 0.0)
		# Base de piernas más ancha y estable para girar rápido hacia cualquier ángulo
		p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(sur * 8.0, 0.0, -sur * 6.0)
		p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-sur * 14.0, 0.0, 0.0)
		p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(sur * 8.0, 0.0, sur * 6.0)
		p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-sur * 14.0, 0.0, 0.0)

	# Clampear codos para mantener siempre anatomía creíble
	var clamped_el_l: Vector3 = p["elbow_l"] as Vector3
	clamped_el_l.x = clampf(clamped_el_l.x, 16.0, 144.0)
	p["elbow_l"] = clamped_el_l
	var clamped_el_r: Vector3 = p["elbow_r"] as Vector3
	clamped_el_r.x = clampf(clamped_el_r.x, 16.0, 144.0)
	p["elbow_r"] = clamped_el_r


func _apply_live_boxer_feint(p: Dictionary) -> void:
	var u: float = clampf(_boxer_feint_elapsed / maxf(0.1, _boxer_feint_duration), 0.0, 1.0)
	var env: float = sin(u * PI)
	match _boxer_feint_id:
		0:
			# Amague corto de Jab izquierdo midiendo distancia
			p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(0.0, -env * 12.0, 0.0)
			p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(env * 18.0, 0.0, 0.0)
			p["elbow_l"] = (p["elbow_l"] as Vector3) - Vector3(env * 38.0, 0.0, 0.0)
		1:
			# Slip rítmico sutil de cabeza a la izquierda
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(-env * 0.08, -env * 0.04, 0.0)
			p["waist"] = (p["waist"] as Vector3) + Vector3(-env * 6.0, 0.0, env * 12.0)
			p["chest"] = (p["chest"] as Vector3) + Vector3(-env * 6.0, 0.0, env * 10.0)
		2:
			# Slip rítmico sutil de cabeza a la derecha
			p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(env * 0.08, -env * 0.04, 0.0)
			p["waist"] = (p["waist"] as Vector3) + Vector3(-env * 6.0, 0.0, -env * 12.0)
			p["chest"] = (p["chest"] as Vector3) + Vector3(-env * 6.0, 0.0, -env * 10.0)
		_:
			# Amague de hombro derecho cargando amenaza
			p["chest"] = (p["chest"] as Vector3) + Vector3(0.0, -env * 12.0, 0.0)
			p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(-env * 10.0, -env * 8.0, 0.0)


## Golpes continuos con cadena cinética real, arcos curvos anatómicos y seguimiento vivo tras el impacto.
func _compute_continuous_boxing_punch(return_base_pose: Dictionary) -> Dictionary:
	var t: float = clampf(_phase_elapsed / maxf(0.04, _phase_duration), 0.0, 1.0)
	var windup_pose: Dictionary = _pose_boxing_attack_key(_active_attack_state, true)
	var apex_pose: Dictionary = _pose_boxing_attack_key(_active_attack_state, false)

	# Conservar parte del momentum lateral/frontal del jugador al golpear (movimiento fluido continuo)
	var mom_lat: float = clampf(_launch_vel_local.x / _max_move_speed, -1.0, 1.0)
	var mom_fwd: float = clampf(-_launch_vel_local.z / _max_move_speed, -1.0, 1.0)
	var launch: Dictionary = _launch_pose if not _launch_pose.is_empty() else return_base_pose
	var anim_s: String = String(_active_attack_state).to_lower()
	var is_weapon_anim: bool = anim_s.begins_with("weapon_pipe_")
	var is_kick: bool = anim_s.contains("kick") or anim_s.contains("stomp")
	var is_knee: bool = anim_s.contains("knee_strike")
	var is_ground_pound: bool = anim_s.contains("ground_pound") or anim_s.contains("ground_weapon_smash")
	var is_hook: bool = anim_s.contains("hook")
	var is_upper: bool = anim_s.contains("uppercut") or anim_s.contains("gazelle")
	var is_overhand: bool = anim_s.contains("overhand") or anim_s.contains("haymaker")
	var is_spin_backfist: bool = anim_s.contains("spinning_backfist")
	var is_superman: bool = anim_s.contains("superman")
	var is_right_strike: bool = _active_attack_socket == &"hand_r" or _active_attack_socket == &"weapon_socket" or _active_attack_socket == &"foot_r" or _active_attack_socket == &"knee_r" or anim_s.ends_with("_r")

	match _attack_phase:
		CombatEnums.CombatState.STARTUP:
			# Curva suave con anticipación elástica; en Raw KO (solo clic derecho) carga peso profundo y telegrafiado
			var ease_body: float = smoothstep(0.0, 0.88, t)
			var ease_arm: float = smoothstep(0.06, 1.0, t)
			var blended_w: Dictionary = _blend_poses(launch, windup_pose, ease_body)
			for k: String in ["shoulder_l", "elbow_l", "wrist_l", "shoulder_r", "elbow_r", "wrist_r"]:
				blended_w[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(windup_pose.get(k, Vector3.ZERO) as Vector3, ease_arm)
			blended_w["waist"] = (blended_w["waist"] as Vector3) + Vector3(-mom_fwd * 4.0, 0.0, -mom_lat * 5.5)
			if _active_attack_is_raw_ko and not is_kick and not is_ground_pound:
				# Carga pesada visible del golpe en frío: hunde caderas, tuerce el torso atrás y retrae el hombro
				var load_w: float = sin(clampf(t, 0.0, 1.0) * PI * 0.82)
				var sgn_w: float = 1.0 if is_right_strike else -1.0
				var sh_w: String = "shoulder_r" if is_right_strike else "shoulder_l"
				# Gancho y directo cargan hundiéndose y girando, sin ladear el tronco ni echar la cadera atrás
				var is_bare_punch: bool = (is_hook or anim_s.contains("cross")) and not is_weapon_anim
				var roll_w: float = 0.15 if is_bare_punch else 1.0
				var yaw_w: float = 0.60 if is_bare_punch else 1.0
				blended_w["pelvis_pos"] = (blended_w["pelvis_pos"] as Vector3) + Vector3(sgn_w * 0.055 * load_w, -0.065 * load_w, 0.055 * roll_w * load_w)
				blended_w["pelvis"] = (blended_w["pelvis"] as Vector3) + Vector3(0.0, -sgn_w * 16.0 * yaw_w * load_w, -sgn_w * 4.0 * roll_w * load_w)
				blended_w["waist"] = (blended_w["waist"] as Vector3) + Vector3(-5.0 * load_w, -sgn_w * 14.0 * yaw_w * load_w, -sgn_w * 7.0 * roll_w * load_w)
				blended_w["chest"] = (blended_w["chest"] as Vector3) + Vector3(-4.0 * load_w, -sgn_w * 14.0 * yaw_w * load_w, -sgn_w * 6.0 * roll_w * load_w)
				blended_w[sh_w] = (blended_w[sh_w] as Vector3) + Vector3(-16.0 * load_w, -sgn_w * 14.0 * load_w, sgn_w * 16.0 * load_w)
			if not is_kick and not is_knee and not is_ground_pound and absf(_strike_aim_pitch_deg) > 2.5:
				_apply_strike_elevation_pitch(blended_w, is_right_strike, ease_body * 0.65)
			return blended_w

		CombatEnums.CombatState.ACTIVE:
			# Cadena cinética explosiva de boxeo profesional (Suelo/Talón -> Cadera -> Torso -> Hombro -> Puño -> Pronación):
			# Curva látigo (ease-out cúbica) para que el puño explote al 100% justo en la ventana de impacto (~45%)
			var punch_fat: float = clampf((0.55 - _stamina_ratio) / 0.55, 0.0, 1.0)
			var snap_boost: float = (0.82 if _active_attack_is_combo_ko else 1.0) * lerpf(1.0, 1.24, punch_fat)
			var u_legs: float = clampf(t / maxf(0.08, 0.24 * snap_boost), 0.0, 1.0)
			var u_torso: float = clampf((t - 0.01 * snap_boost) / maxf(0.08, 0.28 * snap_boost), 0.0, 1.0)
			var u_arm: float = clampf((t - 0.02 * snap_boost) / maxf(0.08, 0.28 * snap_boost), 0.0, 1.0)
			var u_wrist: float = clampf((t - 0.12 * snap_boost) / maxf(0.08, 0.30 * snap_boost), 0.0, 1.0)
			var t_legs: float = 1.0 - pow(1.0 - u_legs, 2.8)
			var t_torso: float = 1.0 - pow(1.0 - u_torso, 3.0)
			var t_arm: float = 1.0 - pow(1.0 - u_arm, 3.6)
			var t_wrist: float = 1.0 - pow(1.0 - u_wrist, 2.8)
			var mid_arc: float = sin(clampf(t / 0.62, 0.0, 1.0) * PI)
			var follow_u: float = smoothstep(0.56, 1.0, t)

			var res: Dictionary = {}
			var drive: float = t_torso if _is_bare_punch_active() else 0.0
			var start_p: Vector3 = launch.get("pelvis_pos", Vector3(0.0, 0.88, 0.0)) as Vector3
			var end_p: Vector3 = apex_pose.get("pelvis_pos", Vector3(0.0, 0.88, 0.0)) as Vector3
			# Al conectar, el peso se clava en el suelo transmitiendo masa real al impacto
			var contact_pull: float = _strike_contact_recoil * 0.038
			res["pelvis_pos"] = start_p.lerp(end_p, t_legs) + Vector3(mom_lat * 0.042, -follow_u * 0.016, -mom_fwd * 0.038 + contact_pull)

			for k: String in ["pelvis", "hip_l", "knee_l", "ankle_l", "hip_r", "knee_r", "ankle_r"]:
				res[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(apex_pose.get(k, Vector3.ZERO) as Vector3, t_legs)
			for k: String in ["waist", "chest", "neck", "head", "clavicle_l", "clavicle_r"]:
				res[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(apex_pose.get(k, Vector3.ZERO) as Vector3, t_torso)
			for k: String in ["shoulder_l", "elbow_l", "shoulder_r", "elbow_r"]:
				res[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(apex_pose.get(k, Vector3.ZERO) as Vector3, t_arm)
			for k: String in ["wrist_l", "wrist_r"]:
				res[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(apex_pose.get(k, Vector3.ZERO) as Vector3, t_wrist)

			# El peso entra detrás del puño: cadera baja y adelantada, tronco inclinado hacia el rival y mirada al frente
			res["pelvis_pos"] = (res["pelvis_pos"] as Vector3) + Vector3(0.0, -0.010, -0.045) * drive
			res["waist"] = (res["waist"] as Vector3) + Vector3(-9.0 * drive, 0.0, 0.0)
			res["chest"] = (res["chest"] as Vector3) + Vector3(-6.0 * drive, 0.0, 0.0)
			res["neck"] = (res["neck"] as Vector3) + Vector3(6.0 * drive, 0.0, 0.0)
			res["head"] = (res["head"] as Vector3) + Vector3(5.0 * drive, 0.0, 0.0)

			# ARCOS CURVOS ANATÓMICOS REALES (rompen la interpolación en línea recta)
			if is_knee:
				res["hip_r"] = (res["hip_r"] as Vector3) + Vector3(mid_arc * 18.0, 0.0, 0.0)
				res["knee_r"] = (res["knee_r"] as Vector3) + Vector3(-mid_arc * 16.0, 0.0, 0.0)
				res["pelvis"] = (res["pelvis"] as Vector3) + Vector3(mid_arc * 8.0, 0.0, 0.0)
			elif is_kick:
				var k_key: String = "knee_r" if is_right_strike else "knee_l"
				var h_key: String = "hip_r" if is_right_strike else "hip_l"
				var chamber_w: float = sin(clampf(t / 0.52, 0.0, 1.0) * PI)
				var snap_ext: float = smoothstep(0.28, 0.76, t)
				var start_k: Vector3 = launch.get(k_key, Vector3(-20.0, 0.0, 0.0)) as Vector3
				var apex_k: Vector3 = apex_pose.get(k_key, Vector3(-8.0, 0.0, 0.0)) as Vector3
				res[k_key] = start_k.lerp(apex_k, snap_ext) + Vector3(-chamber_w * (26.0 if anim_s.contains("stomp") else 42.0), 0.0, 0.0)
				res[h_key] = (res[h_key] as Vector3) + Vector3(chamber_w * 10.0, 0.0, 0.0)
				var swing_sh: String = "shoulder_r" if is_right_strike else "shoulder_l"
				var sgn_k: float = 1.0 if is_right_strike else -1.0
				res[swing_sh] = (res[swing_sh] as Vector3) + Vector3(-mid_arc * 16.0, 0.0, sgn_k * mid_arc * 14.0)
			else:
				var sgn: float = 1.0 if is_right_strike else -1.0
				var sh_k: String = "shoulder_r" if is_right_strike else "shoulder_l"
				var el_k: String = "elbow_r" if is_right_strike else "elbow_l"
				var off_sh_k: String = "shoulder_l" if is_right_strike else "shoulder_r"
				var off_el_k: String = "elbow_l" if is_right_strike else "elbow_r"

				if is_weapon_anim:
					if anim_s.contains("slash") or anim_s.contains("spin_smash") or anim_s.contains("swing"):
						res["shoulder_r"] = (res["shoulder_r"] as Vector3) + Vector3(mid_arc * 10.0, -mid_arc * 16.0, mid_arc * 24.0)
						res["wrist_r"] = (res["wrist_r"] as Vector3) + Vector3(-mid_arc * 18.0, mid_arc * 22.0, 0.0)
					elif anim_s.contains("backhand"):
						res["shoulder_r"] = (res["shoulder_r"] as Vector3) + Vector3(mid_arc * 8.0, mid_arc * 18.0, -mid_arc * 20.0)
						res["wrist_r"] = (res["wrist_r"] as Vector3) + Vector3(-mid_arc * 16.0, -mid_arc * 24.0, 0.0)
					elif anim_s.contains("low_sweep"):
						res["shoulder_r"] = (res["shoulder_r"] as Vector3) + Vector3(-mid_arc * 12.0, -mid_arc * 14.0, mid_arc * 26.0)
						res["waist"] = (res["waist"] as Vector3) + Vector3(-mid_arc * 8.0, 0.0, 0.0)
					elif anim_s.contains("overhead"):
						res["shoulder_r"] = (res["shoulder_r"] as Vector3) + Vector3(mid_arc * 22.0, 0.0, mid_arc * 8.0)
						res["wrist_r"] = (res["wrist_r"] as Vector3) + Vector3(-mid_arc * 22.0, 0.0, 0.0)
					elif anim_s.contains("rising_upper"):
						res["shoulder_r"] = (res["shoulder_r"] as Vector3) + Vector3(-mid_arc * 20.0, mid_arc * 12.0, mid_arc * 14.0)
						res["wrist_r"] = (res["wrist_r"] as Vector3) + Vector3(mid_arc * 18.0, -mid_arc * 20.0, 0.0)
					else:
						res["chest"] = (res["chest"] as Vector3) + Vector3(-follow_u * 3.0, follow_u * 6.0, 0.0)
				elif is_ground_pound:
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(mid_arc * 16.0, -sgn * mid_arc * 10.0, sgn * mid_arc * 14.0)
					res[el_k] = (res[el_k] as Vector3) + Vector3(mid_arc * 18.0, 0.0, 0.0)
					res["waist"] = (res["waist"] as Vector3) + Vector3(-follow_u * 6.0, sgn * follow_u * 4.0, 0.0)
				elif is_spin_backfist:
					# Convertido a Cruzado Derecho de Boxeo (derecha -> izquierda) para garantizar técnica 100% boxística
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(4.0 * mid_arc, -mid_arc * 14.0, mid_arc * 24.0)
				elif is_superman:
					# Convertido a Directo de Entrada de Boxeo (Step-In Power Cross): empuje limpio hacia el frente sin salto MMA
					res["chest"] = (res["chest"] as Vector3) + Vector3(-follow_u * 4.0, follow_u * 8.0, 0.0)
				elif is_hook:
					# Cruzado / Gancho de boxeo: el puño describe arco horizontal limpio de afuera hacia adentro (derecha -> izquierda para mano derecha)
					var is_body_h: bool = anim_s.contains("body")
					res[sh_k] = (res[sh_k] as Vector3) + Vector3((-3.0 if is_body_h else 4.0) * mid_arc, -sgn * mid_arc * 16.0, sgn * mid_arc * (14.0 if is_body_h else 26.0))
				elif is_upper:
					# Uppercut largo ascendente: proyecta el brazo extendido hacia adelante y arriba sin encoger el codo
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(-mid_arc * 16.0, sgn * mid_arc * 6.0, sgn * mid_arc * 4.0)
					if anim_s.contains("gazelle"):
						res["pelvis_pos"] = (res["pelvis_pos"] as Vector3) + Vector3(0.0, mid_arc * 0.11, -mid_arc * 0.11)
				elif is_overhand:
					# Volea Overhand profesional: cabeza sale de la línea central y puño cae en parábola letal sobre la guardia
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(mid_arc * 22.0, -sgn * mid_arc * 12.0, sgn * mid_arc * 26.0)
				else:
					# Recto (Jab / Cross): trayectoria láser con extensión de hombro protegiendo el mentón y remate de pecho
					res["chest"] = (res["chest"] as Vector3) + Vector3(-follow_u * 3.2, sgn * follow_u * 6.5, 0.0)

				# Al conectar con carne/guardia: compresión mínima para atravesar el blanco sin acortar visualmente el golpe
				if _strike_connected_this_swing:
					res[el_k] = (res[el_k] as Vector3) + Vector3(4.5 * _strike_contact_recoil, 0.0, 0.0)
					res["chest"] = (res["chest"] as Vector3) + Vector3(2.5 * _strike_contact_recoil, -sgn * 3.0 * _strike_contact_recoil, 0.0)
				else:
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(follow_u * 3.5, sgn * follow_u * 3.5, 0.0)

				# Mano que NO golpea en guardia limpia a la mandíbula (sin cruzar codo hacia el centro)
				res[off_sh_k] = (res[off_sh_k] as Vector3) + Vector3(mid_arc * 4.0, -sgn * mid_arc * 2.5, -sgn * mid_arc * 2.0)
				res[off_el_k] = (res[off_el_k] as Vector3) + Vector3(mid_arc * 5.0, 0.0, 0.0)

				# Si ataca cansado / sin estamina: brazos más pesados y caídos
				if punch_fat > 0.20:
					var droop: float = (punch_fat - 0.20) / 0.80
					res[sh_k] = (res[sh_k] as Vector3) + Vector3(-droop * 14.0, 0.0, 0.0)
					res[el_k] = (res[el_k] as Vector3) + Vector3(droop * 16.0, 0.0, 0.0)
					res[off_sh_k] = (res[off_sh_k] as Vector3) + Vector3(-droop * 16.0, 0.0, 0.0)
					res["pelvis_pos"] = (res["pelvis_pos"] as Vector3) + Vector3(0.0, -droop * 0.028, droop * 0.022)

				# Inclinación 3D exacta del golpe hacia la altura del rival / radar del mouse (escaleras arriba o abajo)
				if not is_ground_pound and absf(_strike_aim_pitch_deg) > 2.5:
					_apply_strike_elevation_pitch(res, is_right_strike, clampf(0.42 + t_arm * 0.62, 0.0, 1.0))

			return res

		_:
			# RECOVERY: mantiene brevemente la extensión máxima visible (~18%) antes de recoger el puño limpio a la guardia
			var rec_fat: float = clampf((0.55 - _stamina_ratio) / 0.55, 0.0, 1.0)
			var raw_lag: float = 0.18 + (0.10 if _active_attack_is_raw_ko else 0.0) + rec_fat * 0.12
			var t_arm_ret: float = smoothstep(raw_lag, minf(0.96, 0.66 + raw_lag), t)
			var t_torso_ret: float = smoothstep(0.14 + raw_lag * 0.5, 0.90, t)
			var t_legs_ret: float = smoothstep(0.18, 0.98, t)
			var rec: Dictionary = _blend_poses(launch, return_base_pose, t_legs_ret)
			for k: String in ["waist", "chest", "neck", "head", "clavicle_l", "clavicle_r"]:
				rec[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(return_base_pose.get(k, Vector3.ZERO) as Vector3, t_torso_ret)
			for k: String in ["shoulder_l", "elbow_l", "wrist_l", "shoulder_r", "elbow_r", "wrist_r"]:
				rec[k] = (launch.get(k, Vector3.ZERO) as Vector3).lerp(return_base_pose.get(k, Vector3.ZERO) as Vector3, t_arm_ret)
			if not is_kick and not is_knee and not is_ground_pound and absf(_strike_aim_pitch_deg) > 2.5:
				_apply_strike_elevation_pitch(rec, is_right_strike, (1.0 - t_arm_ret) * 0.65)
			return rec


## Inclina la columna, mirada y brazo golpeador en 3D hacia la altura exacta del rival (ej. golpear hacia abajo
## en una escalera justo donde apunta el radar del mouse, o hacia arriba contra un enemigo en un escalón superior).
func _apply_strike_elevation_pitch(p: Dictionary, is_right_strike: bool, weight: float) -> void:
	var w: float = clampf(weight, 0.0, 1.0)
	if w <= 0.01:
		return
	var pitch: float = clampf(_strike_aim_pitch_deg, -52.0, 38.0)
	var sh_k: String = "shoulder_r" if is_right_strike else "shoulder_l"
	var cl_k: String = "clavicle_r" if is_right_strike else "clavicle_l"

	if pitch < 0.0:
		# Golpeando HACIA ABAJO (tú en escalón superior, rival abajo): inclina tronco y dispara el puño en picada exacta
		var down_ratio: float = clampf(-pitch / 45.0, 0.0, 1.0)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.068 * down_ratio * w, -0.032 * down_ratio * w)
		p["waist"] = (p["waist"] as Vector3) + Vector3(pitch * 0.34 * w, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(pitch * 0.30 * w, 0.0, 0.0)
		p["neck"] = (p["neck"] as Vector3) + Vector3(pitch * 0.14 * w, 0.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(pitch * 0.22 * w, 0.0, 0.0)
		p[cl_k] = (p[cl_k] as Vector3) + Vector3(pitch * 0.18 * w, 0.0, 0.0)
		p[sh_k] = (p[sh_k] as Vector3) + Vector3(pitch * 0.88 * w, 0.0, 0.0)
		p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(12.0 * down_ratio * w, 0.0, 0.0)
		p["knee_l"] = (p["knee_l"] as Vector3) + Vector3(-16.0 * down_ratio * w, 0.0, 0.0)
	else:
		# Golpeando HACIA ARRIBA (tú en escalón inferior, rival arriba): sube el torso y proyecta el puño hacia su rostro/guardia
		p["waist"] = (p["waist"] as Vector3) + Vector3(pitch * 0.22 * w, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(pitch * 0.24 * w, 0.0, 0.0)
		p["neck"] = (p["neck"] as Vector3) + Vector3(pitch * 0.16 * w, 0.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(pitch * 0.18 * w, 0.0, 0.0)
		p[cl_k] = (p[cl_k] as Vector3) + Vector3(pitch * 0.16 * w, 0.0, 0.0)
		p[sh_k] = (p[sh_k] as Vector3) + Vector3(pitch * 0.86 * w, 0.0, 0.0)


func _pose_high_guard(move_ratio: float) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(move_ratio * 0.45)
	p["pelvis_pos"] = (p["pelvis_pos"] as Vector3).lerp(Vector3(0.0, 0.85, 0.03), 0.72)
	p["waist"] = Vector3(-9.0, -10.0, 0.0)
	p["chest"] = Vector3(-11.0, -10.0, 0.0)
	p["neck"] = Vector3(-6.0, 10.0, 0.0)
	p["head"] = Vector3(-10.0, 14.0, 0.0)
	p["clavicle_l"] = Vector3(3.0, -6.0, -6.0)
	p["shoulder_l"] = Vector3(74.0, -8.0, -5.0)
	p["elbow_l"] = Vector3(122.0, 0.0, 0.0)
	p["clavicle_r"] = Vector3(3.0, 6.0, 6.0)
	p["shoulder_r"] = Vector3(74.0, 8.0, 5.0)
	p["elbow_r"] = Vector3(122.0, 0.0, 0.0)
	# Si el atacante está más ABAJO (escaleras): inclina y baja ligeramente los antebrazos para cubrir cuerpo y costillas
	if _guard_aim_pitch_deg < -6.0:
		var dn_g: float = clampf((-_guard_aim_pitch_deg - 6.0) / 26.0, 0.0, 1.0)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-8.5 * dn_g, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-7.0 * dn_g, 0.0, 0.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3) + Vector3(-16.0 * dn_g, 0.0, 0.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3) + Vector3(-16.0 * dn_g, 0.0, 0.0)
		p["elbow_l"] = (p["elbow_l"] as Vector3) + Vector3(-10.0 * dn_g, 0.0, 0.0)
		p["elbow_r"] = (p["elbow_r"] as Vector3) + Vector3(-10.0 * dn_g, 0.0, 0.0)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.05 * dn_g, 0.0)
	# Mantener inercia sutil al caminar cubierto + preparar la guardia contra los flancos rodeados
	_apply_fluid_inertial_arms(p, 0.42)
	_apply_adaptive_surround_guard(p, true)
	return p


func _pose_boxing_evasion(maneuver: CombatEnums.DodgeManeuver) -> Dictionary:
	var stance: Dictionary = _pose_real_boxer_stance(0.0)
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	var u: float = clampf(_dodge_elapsed / maxf(0.18, _dodge_duration), 0.0, 1.0)
	match maneuver:
		CombatEnums.DodgeManeuver.SLIP_LEFT:
			# Slip profundo estilo Peek-a-Boo hacia la izquierda: baja fuertemente la cadera/hombros con quiebre lateral marcado
			var sl_step: float = sin(clampf(u / 0.55, 0.0, 1.0) * PI) if u <= 0.55 else 0.0
			var sl_trail: float = sin(clampf((u - 0.52) / 0.44, 0.0, 1.0) * PI) if u >= 0.52 else 0.0
			p["pelvis_pos"] = Vector3(-0.32, 0.49 + sl_step * 0.020, -0.09)
			p["pelvis"] = Vector3(-12.0, -4.0, 16.0 - sl_step * 4.0)
			p["waist"] = Vector3(-34.0, -34.0, 36.0)
			p["chest"] = Vector3(-30.0, -36.0, 38.0)
			p["neck"] = Vector3(22.0, 32.0, -24.0)
			p["head"] = Vector3(24.0, 34.0, -24.0)
			p["clavicle_l"] = Vector3(4.0, -6.0, -6.0)
			p["shoulder_l"] = Vector3(76.0, -8.0, -5.0)
			p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
			p["wrist_l"] = Vector3(-4.0, -12.0, 0.0)
			p["clavicle_r"] = Vector3(4.0, 6.0, 6.0)
			p["shoulder_r"] = Vector3(78.0, 9.0, 5.0)
			p["elbow_r"] = Vector3(126.0, 0.0, 0.0)
			p["wrist_r"] = Vector3(-4.0, 12.0, 0.0)
			p["hip_l"] = Vector3(78.0 + sl_step * 18.0, 18.0, -24.0 - sl_step * 8.0)
			p["knee_l"] = Vector3(-106.0 - sl_step * 22.0, 0.0, 0.0)
			p["ankle_l"] = Vector3(28.0 - sl_step * 10.0, 0.0, 8.0)
			p["hip_r"] = Vector3(46.0 + sl_trail * 18.0, -14.0, 16.0 - sl_trail * 6.0)
			p["knee_r"] = Vector3(-90.0 - sl_trail * 24.0, 0.0, 0.0)
			p["ankle_r"] = Vector3(42.0 - sl_trail * 12.0, 0.0, -6.0)

		CombatEnums.DodgeManeuver.SLIP_RIGHT:
			# Slip profundo estilo Peek-a-Boo hacia la derecha: baja fuertemente la cadera/hombros cargando la pierna derecha
			var sr_step: float = sin(clampf(u / 0.55, 0.0, 1.0) * PI) if u <= 0.55 else 0.0
			var sr_trail: float = sin(clampf((u - 0.52) / 0.44, 0.0, 1.0) * PI) if u >= 0.52 else 0.0
			p["pelvis_pos"] = Vector3(0.32, 0.49 + sr_step * 0.020, -0.09)
			p["pelvis"] = Vector3(-12.0, -44.0, -16.0 + sr_step * 4.0)
			p["waist"] = Vector3(-34.0, 34.0, -36.0)
			p["chest"] = Vector3(-30.0, 36.0, -38.0)
			p["neck"] = Vector3(22.0, 2.0, 24.0)
			p["head"] = Vector3(24.0, 4.0, 24.0)
			p["clavicle_l"] = Vector3(4.0, -6.0, -6.0)
			p["shoulder_l"] = Vector3(78.0, -9.0, -5.0)
			p["elbow_l"] = Vector3(126.0, 0.0, 0.0)
			p["wrist_l"] = Vector3(-4.0, -12.0, 0.0)
			p["clavicle_r"] = Vector3(4.0, 6.0, 6.0)
			p["shoulder_r"] = Vector3(76.0, 8.0, 5.0)
			p["elbow_r"] = Vector3(124.0, 0.0, 0.0)
			p["wrist_r"] = Vector3(-4.0, 12.0, 0.0)
			p["hip_l"] = Vector3(58.0 + sr_trail * 18.0, 14.0, -16.0 + sr_trail * 6.0)
			p["knee_l"] = Vector3(-92.0 - sr_trail * 24.0, 0.0, 0.0)
			p["ankle_l"] = Vector3(32.0 - sr_trail * 10.0, 0.0, 6.0)
			p["hip_r"] = Vector3(74.0 + sr_step * 18.0, -18.0, 24.0 + sr_step * 8.0)
			p["knee_r"] = Vector3(-108.0 - sr_step * 22.0, 0.0, 0.0)
			p["ankle_r"] = Vector3(36.0 - sr_step * 10.0, 0.0, -8.0)

		CombatEnums.DodgeManeuver.DUCK:
			# Agachada profunda de boxeo (Bob & Weave estilo Peek-a-Boo): baja muchísimo el centro de gravedad
			# pasando por debajo de ganchos/rectos con ligera onda en U y vista clavada arriba hacia el rival
			var weave_u: float = sin(u * PI * 1.35)
			p["pelvis_pos"] = Vector3(weave_u * 0.14, 0.50, -0.12)
			p["pelvis"] = Vector3(-16.0, -20.0 - weave_u * 12.0, -weave_u * 8.0)
			p["waist"] = Vector3(-42.0, -8.0 + weave_u * 12.0, -weave_u * 16.0)
			p["chest"] = Vector3(-36.0, -8.0 + weave_u * 14.0, -weave_u * 16.0)
			p["neck"] = Vector3(28.0, 14.0 - weave_u * 8.0, weave_u * 10.0)
			p["head"] = Vector3(30.0, 14.0 - weave_u * 8.0, weave_u * 10.0)
			p["clavicle_l"] = Vector3(4.0, -6.0, -6.0)
			p["shoulder_l"] = Vector3(80.0, -8.0, -5.0)
			p["elbow_l"] = Vector3(126.0, 0.0, 0.0)
			p["wrist_l"] = Vector3(-4.0, -12.0, 0.0)
			p["clavicle_r"] = Vector3(4.0, 6.0, 6.0)
			p["shoulder_r"] = Vector3(78.0, 8.0, 5.0)
			p["elbow_r"] = Vector3(126.0, 0.0, 0.0)
			p["wrist_r"] = Vector3(-4.0, 12.0, 0.0)
			p["hip_l"] = Vector3(94.0, 16.0, -18.0)
			p["knee_l"] = Vector3(-126.0, 0.0, 0.0)
			p["ankle_l"] = Vector3(38.0, 0.0, 0.0)
			p["hip_r"] = Vector3(84.0, -16.0, 18.0)
			p["knee_r"] = Vector3(-122.0, 0.0, 0.0)
			p["ankle_r"] = Vector3(40.0, 0.0, 0.0)

		CombatEnums.DodgeManeuver.STEP_BACK:
			# Pull-back bajo y ágil de boxeador: hunde la base y saca el mentón atrás con guardia lista
			p["pelvis_pos"] = Vector3(0.05, 0.72, 0.18)
			p["pelvis"] = Vector3(4.0, -28.0, 0.0)
			p["waist"] = Vector3(14.0, -14.0, 0.0)
			p["chest"] = Vector3(18.0, -12.0, 0.0)
			p["neck"] = Vector3(-12.0, 24.0, 0.0)
			p["head"] = Vector3(-12.0, 24.0, 0.0)
			p["shoulder_l"] = Vector3(60.0, -12.0, 12.0)
			p["elbow_l"] = Vector3(96.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(58.0, 18.0, -20.0)
			p["elbow_r"] = Vector3(128.0, 0.0, 0.0)
			p["hip_l"] = Vector3(42.0, 10.0, -8.0)
			p["knee_l"] = Vector3(-46.0, 0.0, 0.0)
			p["ankle_l"] = Vector3(4.0, 0.0, 0.0)
			p["hip_r"] = Vector3(-18.0, -12.0, 12.0)
			p["knee_r"] = Vector3(-62.0, 0.0, 0.0)
			p["ankle_r"] = Vector3(54.0, 0.0, 0.0)

		CombatEnums.DodgeManeuver.PARRY:
			p["pelvis_pos"] = Vector3(-0.04, 0.80, 0.04)
			p["pelvis"] = Vector3(0.0, -34.0, 0.0)
			p["waist"] = Vector3(-6.0, -16.0, -6.0)
			p["chest"] = Vector3(-8.0, -18.0, -8.0)
			p["neck"] = Vector3(-4.0, 26.0, 4.0)
			p["head"] = Vector3(-4.0, 28.0, 4.0)
			p["clavicle_l"] = Vector3(0.0, -16.0, -16.0)
			p["shoulder_l"] = Vector3(84.0, -26.0, 24.0)
			p["elbow_l"] = Vector3(70.0, 0.0, 0.0)
			p["clavicle_r"] = Vector3(0.0, 12.0, 10.0)
			p["shoulder_r"] = Vector3(68.0, 20.0, -24.0)
			p["elbow_r"] = Vector3(128.0, 0.0, 0.0)
			p["hip_l"] = Vector3(34.0, 10.0, -8.0)
			p["knee_l"] = Vector3(-48.0, 0.0, 0.0)
			p["ankle_l"] = Vector3(14.0, 0.0, 0.0)
			p["hip_r"] = Vector3(-14.0, -10.0, 10.0)
			p["knee_r"] = Vector3(-42.0, 0.0, 0.0)
			p["ankle_r"] = Vector3(44.0, 0.0, 0.0)

	# Si lleva arma, conservar agarre natural del brazo derecho durante el slip/duck
	if _has_weapon:
		p["shoulder_r"] = Vector3(48.0, -16.0, 8.0)
		p["elbow_r"] = Vector3(96.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-6.0, -8.0, 0.0)

	# Curva elástica explosiva de boxeador (bajada relámpago -> aguante profundo en el pico -> retorno ágil)
	if _combat_state == CombatEnums.CombatState.DODGING:
		var env: float = 1.0
		if u < 0.14:
			env = smoothstep(0.0, 1.0, u / 0.14)
		elif u > 0.78:
			env = 1.0 - smoothstep(0.0, 1.0, (u - 0.78) / 0.22) * 0.36
		return _blend_poses(stance, p, env)
	return p


## Paso real en 2 tiempos de boxeador en posición de combate (`[Shift]` un solo toque):
## 1) Impulso desde el pie trasero y elevación/zancada clara del pie guía hacia la dirección del slip.
## 2) Apoyo firme del pie guía + recogida visible del pie trasero con quiebre de cintura y guardia Peek-a-Boo.
func _pose_combat_step_dash(dir_2d: Vector2, progress: float) -> Dictionary:
	var stance: Dictionary = _pose_real_boxer_stance(0.0)
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	var u: float = clampf(progress, 0.0, 1.0)
	# Envolvente orgánica del torso: entra rápido en el slip y se asienta al plantar ambos pies
	var burst: float = sin(clampf(u / 0.26, 0.0, 1.0) * PI * 0.5) * (1.0 - smoothstep(0.68, 1.0, u) * 0.52)

	var dx: float = clampf(dir_2d.x, -1.0, 1.0) # -1 izquierda, +1 derecha
	var dy: float = clampf(dir_2d.y, -1.0, 1.0) # +1 adelante, -1 atrás
	var fwd: float = maxf(0.0, dy)
	var back: float = maxf(0.0, -dy)
	var right: float = maxf(0.0, dx)
	var left: float = maxf(0.0, -dx)
	var side_amt: float = absf(dx)

	# Determinar cuál es el PIE GUÍA (da el 1er paso) y cuál el PIE TRASERO (empuja y luego recoge)
	var lead_is_left: bool = (left > 0.25) or (side_amt <= 0.25 and back <= 0.25)
	# Tiempo 1 (0.04..0.52): el pie guía se levanta claramente del suelo, avanza y planta
	var lead_u: float = clampf((u - 0.04) / 0.46, 0.0, 1.0)
	var lead_lift: float = sin(lead_u * PI) if (u >= 0.04 and u <= 0.50) else 0.0
	var lead_reach: float = smoothstep(0.04, 0.44, u) * (1.0 - smoothstep(0.62, 1.0, u) * 0.65)
	var lead_plant: float = sin(clampf((u - 0.42) / 0.24, 0.0, 1.0) * PI) if (u >= 0.42 and u <= 0.66) else 0.0
	# Tiempo 2 (0.46..0.94): el pie trasero empuja al inicio y luego levanta la rodilla para cerrarse en guardia
	var push_off: float = sin(clampf(u / 0.36, 0.0, 1.0) * PI) if u <= 0.36 else 0.0
	var trail_u: float = clampf((u - 0.46) / 0.46, 0.0, 1.0)
	var trail_lift: float = sin(trail_u * PI) if (u >= 0.46 and u <= 0.92) else 0.0

	# Oscilación vertical explosiva de zancada: caída baja potente al entrar en el dash-slip y amortiguación firme
	var step_bob: float = (lead_lift * 0.030 + trail_lift * 0.020) - (lead_plant * 0.064 + push_off * 0.032)
	var drop_y: float = (0.17 + fwd * 0.05 + side_amt * 0.05 - back * 0.05) * burst - step_bob
	var slip_bias_x: float = dx if side_amt > 0.15 else (0.58 * fwd)
	var shift_x: float = slip_bias_x * 0.20 * burst
	var shift_z: float = (-fwd * 0.19 + back * 0.18) * burst
	p["pelvis_pos"] = Vector3(shift_x, maxf(0.58, 0.85 - drop_y), shift_z)

	# Pelvis, cintura y pecho: latigazo explosivo de dash acompañado por la transferencia de peso entre pasos
	var weight_roll: float = (lead_lift * 7.0 - trail_lift * 5.5) * (-1.0 if lead_is_left else 1.0)
	var pelvis_yaw: float = -24.0 - slip_bias_x * 24.0 * burst + fwd * 8.0 * burst + (lead_reach - trail_lift) * (9.5 if lead_is_left else -9.5)
	var pelvis_roll: float = -slip_bias_x * 18.0 * burst + weight_roll
	p["pelvis"] = Vector3((-15.0 * fwd - 13.0 * side_amt + 7.0 * back) * burst, pelvis_yaw, pelvis_roll)

	var waist_pitch: float = -10.0 - fwd * 14.0 * burst - side_amt * 12.0 * burst + back * 18.0 * burst
	var chest_pitch: float = -10.0 - fwd * 12.0 * burst - side_amt * 10.0 * burst + back * 18.0 * burst
	var side_lean_roll: float = -slip_bias_x * 20.0 * burst
	var side_counter_yaw: float = slip_bias_x * 20.0 * burst
	p["waist"] = Vector3(waist_pitch, -8.0 + side_counter_yaw * 0.85, side_lean_roll)
	p["chest"] = Vector3(chest_pitch, -10.0 + side_counter_yaw, side_lean_roll * 0.96)

	# Mentón metido detrás de los guantes, ojos clavados arriba hacia el rival
	var head_pitch_comp: float = 6.0 + fwd * 11.0 * burst + side_amt * 8.0 * burst - back * 10.0 * burst
	p["neck"] = Vector3(head_pitch_comp * 0.62, 16.0 - side_counter_yaw * 0.72, -side_lean_roll * 0.65)
	p["head"] = Vector3(head_pitch_comp, 18.0 - side_counter_yaw * 0.80, -side_lean_roll * 0.62)

	# Guardia cerrada Peek-a-Boo pegada a los pómulos durante todo el paso-slip
	if _has_weapon:
		p["clavicle_l"] = Vector3(5.0, -12.0, -15.0)
		p["shoulder_l"] = Vector3(78.0 - back * 6.0 * burst, 26.0, 22.0)
		p["elbow_l"] = Vector3(130.0 - back * 16.0 * burst, 0.0, 0.0)
		p["wrist_l"] = Vector3(-4.0, 16.0, 0.0)
		p["clavicle_r"] = Vector3(2.0, 10.0, 8.0)
		p["shoulder_r"] = Vector3(50.0 + fwd * 8.0 * burst - back * 4.0 * burst, -16.0, 8.0)
		p["elbow_r"] = Vector3(98.0 + fwd * 10.0 * burst, 0.0, 0.0)
		p["wrist_r"] = Vector3(-6.0, -8.0, 0.0)
	else:
		p["clavicle_l"] = Vector3(4.0, -6.0 - slip_bias_x * 4.0 * burst, -6.0)
		p["shoulder_l"] = Vector3(74.0 + fwd * 6.0 * burst - back * 8.0 * burst, -8.0 + back * 3.0 * burst, -5.0)
		p["elbow_l"] = Vector3(122.0 + fwd * 4.0 * burst - back * 16.0 * burst, 0.0, 0.0)
		p["wrist_l"] = Vector3(-4.0, -12.0, 0.0)
		p["clavicle_r"] = Vector3(4.0, 6.0 - slip_bias_x * 4.0 * burst, 6.0)
		p["shoulder_r"] = Vector3(74.0 + fwd * 6.0 * burst - back * 4.0 * burst, 8.0, 5.0)
		p["elbow_r"] = Vector3(122.0 + fwd * 4.0 * burst, 0.0, 0.0)
		p["wrist_r"] = Vector3(-4.0, 12.0, 0.0)

	# JUEGO DE PIES REAL EN 2 TIEMPOS: se ve claramente el pie guía levantarse/pisar y el pie trasero empujar/recoger
	var l_lift: float = lead_lift if lead_is_left else trail_lift
	var r_lift: float = trail_lift if lead_is_left else lead_lift
	var l_push: float = push_off if not lead_is_left else 0.0
	var r_push: float = push_off if lead_is_left else 0.0

	# Cadera X (zancada explosiva adelante/atrás + elevación alta de muslo al dar cada paso)
	var hip_l_x: float = 28.0 + fwd * (44.0 * lead_reach - 14.0 * l_push) - back * (24.0 * lead_reach + 16.0 * l_push) + side_amt * (26.0 * lead_reach) + l_lift * 34.0
	var hip_r_x: float = -14.0 + fwd * (28.0 * (1.0 - r_push) - 26.0 * r_push) - back * (34.0 * lead_reach) + side_amt * (22.0 * lead_reach) + r_lift * 32.0

	# Abducción lateral Z (apertura visible al dar el paso lateral hacia A/D y recogida del pie trasero)
	var hip_l_z: float = -11.0 - left * (30.0 * lead_reach + 12.0 * l_lift) + right * (14.0 * l_push - 10.0 * l_lift)
	var hip_r_z: float = 13.0 + right * (30.0 * lead_reach + 12.0 * r_lift) - left * (14.0 * r_push - 10.0 * r_lift)

	# Rodillas: flexión profunda explosiva durante todo el dash-slip
	var knee_l_x: float = -58.0 - l_lift * 52.0 - lead_plant * (32.0 if lead_is_left else 16.0) - (fwd * 28.0 + side_amt * 24.0) * burst + l_push * 14.0
	var knee_r_x: float = -54.0 - r_lift * 52.0 - lead_plant * (16.0 if lead_is_left else 32.0) - (fwd * 24.0 + side_amt * 24.0) * burst + r_push * 14.0

	# Tobillos: talón despega al empujar (plantarflexión), punta recoge al dar el paso y apoya limpio al plantar
	var ankle_l_x: float = clampf(-(hip_l_x + knee_l_x) * 0.72 + l_push * 28.0 - l_lift * 18.0, -34.0, 46.0)
	var ankle_r_x: float = clampf(-(hip_r_x + knee_r_x) * 0.72 + r_push * 28.0 - r_lift * 18.0, -34.0, 46.0)

	p["hip_l"] = Vector3(hip_l_x, 14.0 + left * 16.0 * lead_reach - right * 6.0 * l_lift, hip_l_z)
	p["knee_l"] = Vector3(clampf(knee_l_x, -124.0, -8.0), 0.0, 0.0)
	p["ankle_l"] = Vector3(ankle_l_x, 0.0, -hip_l_z * 0.45)
	p["hip_r"] = Vector3(hip_r_x, -14.0 - right * 16.0 * lead_reach + left * 6.0 * r_lift, hip_r_z)
	p["knee_r"] = Vector3(clampf(knee_r_x, -124.0, -8.0), 0.0, 0.0)
	p["ankle_r"] = Vector3(ankle_r_x, 0.0, -hip_r_z * 0.45)

	_apply_vital_condition_overlay(p)
	return _blend_poses(stance, p, clampf(burst * 1.15 + (l_lift + r_lift) * 0.45, 0.0, 1.0))


## Modo Plantado de Boxeo (`[ ESPACIO ]` mantenido + `WASD`):
## Los pies quedan anclados estáticamente en el suelo mientras cadera, rodillas, cintura, pecho y cabeza
## ejecutan profundos Duck/Bob&Weave y Slips de boxeador en 360°.
func _pose_planted_head_movement(lean: Vector2) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	var lx: float = clampf(lean.x, -1.0, 1.0) # -1 Izquierda (A), +1 Derecha (D)
	var ly: float = clampf(lean.y, -1.0, 1.0) # -1 Abajo/Duck (W), +1 Atrás/Pull-Back (S)

	var duck_amt: float = clampf(-ly, 0.0, 1.0)
	var pull_amt: float = clampf(ly, 0.0, 1.0)
	var side_amt: float = absf(lx)

	# Agachada profunda en Duck (baja hasta 0.37m) y caída muy marcada de cadera y torso en Slips laterales (hasta 0.49m)
	var drop_y: float = clampf(duck_amt * 0.48 + side_amt * 0.36 + pull_amt * 0.10, 0.0, 0.49)
	var shift_x: float = lx * 0.34
	var shift_z: float = -duck_amt * 0.13 - side_amt * 0.05 + pull_amt * 0.19

	p["pelvis_pos"] = Vector3(shift_x, 0.85 - drop_y, shift_z)
	p["pelvis"] = Vector3(-duck_amt * 14.0 - side_amt * 11.0, -24.0 - lx * 22.0, -lx * 16.0)

	# Encorvado y torsión de boxeador real (quiebre profundo de cintura + rotación dramática del hombro contrario)
	var waist_x: float = -12.0 - duck_amt * 36.0 + pull_amt * 20.0 - side_amt * 24.0
	var chest_x: float = -12.0 - duck_amt * 30.0 + pull_amt * 24.0 - side_amt * 20.0
	var waist_z: float = -lx * 38.0
	var chest_z: float = -lx * 40.0
	var waist_y: float = -8.0 + lx * 32.0
	var chest_y: float = -10.0 + lx * 36.0

	p["waist"] = Vector3(waist_x, waist_y, waist_z)
	p["chest"] = Vector3(chest_x, chest_y, chest_z)

	# Mentón metido y ojos fijos al rival mirando por encima de los guantes
	p["neck"] = Vector3(0.0 + duck_amt * 28.0 + side_amt * 18.0 - pull_amt * 12.0, 14.0 - lx * 24.0, lx * 26.0)
	p["head"] = Vector3(-2.0 + duck_amt * 30.0 + side_amt * 20.0 - pull_amt * 12.0, 16.0 - lx * 24.0, lx * 26.0)

	# Guardia cerrada tipo Peek-a-Boo / Shell limpia (codos paralelos por fuera de las costillas, cero cruce en X)
	p["clavicle_l"] = Vector3(4.0, -6.0 - lx * 5.0, -6.0)
	p["shoulder_l"] = Vector3(74.0 + duck_amt * 8.0 - pull_amt * 6.0, -8.0, -5.0)
	p["elbow_l"] = Vector3(122.0 + duck_amt * 4.0 - pull_amt * 10.0, 0.0, 0.0)
	p["wrist_l"] = Vector3(-4.0, -12.0, 0.0)
	p["clavicle_r"] = Vector3(4.0, 6.0 - lx * 5.0, 6.0)
	p["shoulder_r"] = Vector3(74.0 + duck_amt * 8.0 - pull_amt * 6.0, 8.0, 5.0)
	p["elbow_r"] = Vector3(122.0 + duck_amt * 4.0 - pull_amt * 10.0, 0.0, 0.0)
	p["wrist_r"] = Vector3(-4.0, 12.0, 0.0)

	# Piernas firmemente plantadas con flexión profunda absorbiendo el peso en las rodillas
	var load_l: float = clampf(-lx, 0.0, 1.0)
	var load_r: float = clampf(lx, 0.0, 1.0)
	var hip_l_x: float = 36.0 + duck_amt * 60.0 + load_l * 46.0 + load_r * 26.0 + pull_amt * 10.0
	var knee_l_x: float = clampf(-44.0 - duck_amt * 84.0 - load_l * 68.0 - load_r * 46.0 + pull_amt * 4.0, -130.0, -12.0)
	var hip_r_x: float = -4.0 + duck_amt * 84.0 + load_r * 66.0 + load_l * 38.0 - pull_amt * 10.0
	var knee_r_x: float = clampf(-38.0 - duck_amt * 84.0 - load_r * 72.0 - load_l * 48.0 - pull_amt * 20.0, -130.0, -12.0)

	p["hip_l"] = Vector3(hip_l_x, 14.0, -12.0 - load_l * 6.0)
	p["knee_l"] = Vector3(knee_l_x, 0.0, 0.0)
	p["ankle_l"] = Vector3(-(hip_l_x + knee_l_x) * 0.85, 0.0, 0.0)
	p["hip_r"] = Vector3(hip_r_x, -12.0, 14.0 + load_r * 6.0)
	p["knee_r"] = Vector3(knee_r_x, 0.0, 0.0)
	p["ankle_r"] = Vector3(-(hip_r_x + knee_r_x) * 0.85, 0.0, 0.0)

	# En Guardia Plantada, preparar cobertura extra hacia flancos ocupados/rodeados sin romper la inclinación WASD
	_apply_adaptive_surround_guard(p, true)

	return p


## Overlay de fatiga y DAÑO LOCALIZADO por zona del cuerpo (Cabeza mareada, Torso encorvado, Brazos pesados).
## Usa pesos unificados (maxf en vez de apilar sumas) para no doblar jamás la columna > 50° ni abrir brazos hacia afuera.
func _apply_vital_condition_overlay(p: Dictionary) -> void:
	var wounded_pose_active: float = _get_wounded_loco_weight() if _combat_state in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING] else 0.0
	var in_active_combat_move: bool = _combat_state in [
		CombatEnums.CombatState.DODGING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.PLANTED_SLIP,
	]
	var spine_damp: float = clampf((1.0 - wounded_pose_active * 0.88) * (0.35 if in_active_combat_move else 1.0), 0.0, 1.0)
	var arm_damp: float = clampf((1.0 - wounded_pose_active * 0.90) * (0.28 if (in_active_combat_move or _combat_readiness > 0.45) else 1.0), 0.0, 1.0)

	var fatigue: float = clampf(1.0 - _stamina_ratio, 0.0, 1.0)
	var stam_heavy: float = clampf((0.55 - _stamina_ratio) / 0.55, 0.0, 1.0)
	var dmg_weight: float = 0.0
	match _damage_status:
		CombatEnums.DamageStatus.BRUISED:
			dmg_weight = 0.25
		CombatEnums.DamageStatus.DAMAGED:
			dmg_weight = 0.58
		CombatEnums.DamageStatus.CRITICAL:
			dmg_weight = 1.0
		_:
			dmg_weight = 0.0

	var torso_hurt: float = _get_part_hurt(CombatEnums.BodyPart.TORSO, 0.76)
	var back_hurt: float = _get_part_hurt(CombatEnums.BodyPart.BACK, 0.76)
	var body_hurt: float = maxf(torso_hurt, back_hurt)

	# 1. Encorvamiento y jadeo UNIFICADOS (nunca suma fatiga + estamina + torso por separado para evitar doblarse en 90°)
	var unified_strain: float = clampf(maxf(maxf(fatigue * 0.55 + dmg_weight * 0.55, stam_heavy * 0.88), body_hurt), 0.0, 1.0)
	if unified_strain >= 0.08:
		var pant: float = sin(_time * (3.8 + unified_strain * 2.6)) * unified_strain
		var s_w: float = unified_strain * spine_damp
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.036 * s_w + pant * 0.008, 0.022 * torso_hurt * spine_damp)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-13.5 * s_w, 0.0, 2.5 * body_hurt * spine_damp)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-11.5 * s_w + pant * 3.4, 0.0, 2.0 * body_hurt * spine_damp)
		p["neck"] = (p["neck"] as Vector3) + Vector3(7.0 * s_w, 0.0, 0.0)
		p["head"] = (p["head"] as Vector3) + Vector3(-3.0 * s_w - pant * 1.4, 0.0, 0.0)

		# Brazos ligeramente más pesados/caídos hacia abajo y pegados al cuerpo (JAMÁS abiertos hacia afuera en Z)
		var arm_drop: float = maxf(stam_heavy, dmg_weight * 0.65) * arm_damp
		if arm_drop > 0.04:
			p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(-2.5 * arm_drop + pant * 1.6, 0.0, 3.5 * arm_drop)
			p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(-2.5 * arm_drop + pant * 1.6, 0.0, -3.5 * arm_drop)
			var sh_l: Vector3 = p["shoulder_l"] as Vector3
			var sh_r: Vector3 = p["shoulder_r"] as Vector3
			sh_l.x = maxf(6.0, sh_l.x - 11.0 * arm_drop)
			sh_r.x = maxf(6.0, sh_r.x - 11.0 * arm_drop)
			p["shoulder_l"] = sh_l
			p["shoulder_r"] = sh_r

	# 2. DAÑO EN CABEZA -> cabeceo de mareo/conmoción y mentón caído
	var head_hurt: float = _get_part_hurt(CombatEnums.BodyPart.HEAD, 0.72)
	if head_hurt > 0.02:
		var dizzy_yaw: float = sin(_time * 2.4) * 5.5 * head_hurt
		var dizzy_roll: float = cos(_time * 1.9) * 4.5 * head_hurt
		p["neck"] = (p["neck"] as Vector3) + Vector3(-3.0 * head_hurt * spine_damp, dizzy_yaw * 0.45, dizzy_roll * 0.45)
		p["head"] = (p["head"] as Vector3) + Vector3(-5.0 * head_hurt * spine_damp, dizzy_yaw * 0.55, dizzy_roll * 0.55)

	# 3. DOLOR EN BRAZO IZQUIERDO O DERECHO -> deja caer ligeramente el brazo adolorido sin hundirlo en el torso
	var arm_l_hurt: float = _get_part_hurt(CombatEnums.BodyPart.LEFT_ARM, 0.76) * arm_damp
	if arm_l_hurt > 0.02:
		var trem_l: float = sin(_time * 18.0) * 1.4 * arm_l_hurt * arm_l_hurt
		p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, 2.5 * arm_l_hurt, -3.0 * arm_l_hurt)
		p["clavicle_l"] = (p["clavicle_l"] as Vector3) + Vector3(-2.0 * arm_l_hurt, 2.0 * arm_l_hurt, 3.5 * arm_l_hurt)
		var sh_lh: Vector3 = p["shoulder_l"] as Vector3
		sh_lh.x = maxf(10.0, sh_lh.x - 9.0 * arm_l_hurt) + trem_l
		sh_lh.z = minf(sh_lh.z, -4.0)
		p["shoulder_l"] = sh_lh

	var arm_r_hurt: float = _get_part_hurt(CombatEnums.BodyPart.RIGHT_ARM, 0.76) * arm_damp
	if arm_r_hurt > 0.02:
		var trem_r: float = cos(_time * 17.5) * 1.4 * arm_r_hurt * arm_r_hurt
		p["waist"] = (p["waist"] as Vector3) + Vector3(0.0, -2.5 * arm_r_hurt, 3.0 * arm_r_hurt)
		p["clavicle_r"] = (p["clavicle_r"] as Vector3) + Vector3(-2.0 * arm_r_hurt, -2.0 * arm_r_hurt, -3.5 * arm_r_hurt)
		var sh_rh: Vector3 = p["shoulder_r"] as Vector3
		sh_rh.x = maxf(10.0, sh_rh.x - 9.0 * arm_r_hurt) + trem_r
		sh_rh.z = maxf(sh_rh.z, 4.0)
		p["shoulder_r"] = sh_rh

	# 4. DOLOR EN PIERNAS -> cojera adicional suave (atenuada cuando _apply_true_directional_legs ya aplica leg_limp)
	var leg_hurt: float = _get_part_hurt(CombatEnums.BodyPart.LEGS, 0.76) * (1.0 - wounded_pose_active * 0.75)
	if leg_hurt > 0.04:
		var spd_limp: float = clampf(Vector2(_smoothed_local_vel.x, _smoothed_local_vel.z).length() / 2.2, 0.15, 1.0)
		var limp_wave: float = maxf(0.0, sin(_step_phase)) * leg_hurt * spd_limp
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.022 * limp_wave, -0.022 * leg_hurt - 0.022 * limp_wave, 0.0)
		p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(-2.0 * leg_hurt, 0.0, -3.5 * limp_wave - 1.5 * leg_hurt)
		p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(5.0 * leg_hurt + 6.0 * limp_wave, 0.0, 0.0)
		p["knee_r"] = (p["knee_r"] as Vector3) + Vector3(-9.0 * leg_hurt - 10.0 * limp_wave, 0.0, 0.0)


## Coreografía fluida en 3 FASES de Llave de Brazo / Contraataque:
## Fase 0: Atrapa la muñeca/antebrazo del rival saliendo de la línea del golpe.
## Fase 1: Torsión / palanca de brazo aplicando presión con cadera y codos.
## Fase 2: Resolución fluida (empuje/separación controlada, o remate si estaba muy dañado).
func _pose_batman_counter(style: CombatEnums.CounterStyle, phase: int) -> Dictionary:
	var target: Dictionary = _pose_real_boxer_stance(0.0)
	var mirror: float = -1.0 if style == CombatEnums.CounterStyle.SLIP_LEFT_CHECK_HOOK else 1.0

	if phase == 0:
		# FASE 0: Atrape fluido del brazo atacante (desliza ligeramente el torso y cierra ambas manos sobre el antebrazo)
		target["pelvis_pos"] = Vector3(mirror * 0.11, 0.82, -0.08)
		target["pelvis"] = Vector3(0.0, -20.0 * mirror, -mirror * 6.0)
		target["waist"] = Vector3(-11.0, 12.0 * mirror, -mirror * 12.0)
		target["chest"] = Vector3(-12.0, 16.0 * mirror, -mirror * 12.0)
		target["neck"] = Vector3(6.0, -10.0 * mirror, mirror * 8.0)
		target["head"] = Vector3(8.0, -10.0 * mirror, mirror * 8.0)
		# Mano adelantada atrapa muñeca, mano trasera sujeta el codo del rival
		target["clavicle_l"] = Vector3(0.0, 18.0, -10.0)
		target["shoulder_l"] = Vector3(84.0, 20.0, 14.0)
		target["elbow_l"] = Vector3(44.0, 0.0, 0.0)
		target["clavicle_r"] = Vector3(0.0, -16.0, 10.0)
		target["shoulder_r"] = Vector3(82.0, -18.0, -14.0)
		target["elbow_r"] = Vector3(52.0, 0.0, 0.0)
		target["hip_l"] = Vector3(36.0, 10.0, -10.0)
		target["knee_l"] = Vector3(-48.0, 0.0, 0.0)
		target["ankle_l"] = Vector3(12.0, 0.0, 0.0)
		target["hip_r"] = Vector3(-12.0, -10.0, 12.0)
		target["knee_r"] = Vector3(-38.0, 0.0, 0.0)
		target["ankle_r"] = Vector3(42.0, 0.0, 0.0)
		var t0: float = smoothstep(0.0, 1.0, clampf(_counter_phase_elapsed / 0.15, 0.0, 1.0))
		return _blend_poses(_launch_pose if not _launch_pose.is_empty() else target, target, t0)

	if phase == 1:
		# FASE 1: Palanca / torsión de brazo — baja centro de gravedad, rota cadera y tuerce el brazo del rival
		target["pelvis_pos"] = Vector3(-mirror * 0.07, 0.75, -0.11)
		target["pelvis"] = Vector3(0.0, -40.0 * mirror, mirror * 6.0)
		target["waist"] = Vector3(-18.0, -24.0 * mirror, mirror * 16.0)
		target["chest"] = Vector3(-16.0, -28.0 * mirror, mirror * 16.0)
		target["neck"] = Vector3(10.0, 26.0 * mirror, -mirror * 10.0)
		target["head"] = Vector3(12.0, 28.0 * mirror, -mirror * 10.0)
		# Brazos firmemente acoplados haciendo palanca sobre muñeca y codo
		target["clavicle_l"] = Vector3(0.0, 22.0, -14.0)
		target["shoulder_l"] = Vector3(76.0, 34.0, 22.0)
		target["elbow_l"] = Vector3(88.0, 0.0, 0.0)
		target["wrist_l"] = Vector3(0.0, 40.0, 0.0)
		target["clavicle_r"] = Vector3(0.0, -20.0, 14.0)
		target["shoulder_r"] = Vector3(68.0, -32.0, -20.0)
		target["elbow_r"] = Vector3(94.0, 0.0, 0.0)
		target["wrist_r"] = Vector3(0.0, -45.0, 0.0)
		target["hip_l"] = Vector3(48.0, 8.0, -12.0)
		target["knee_l"] = Vector3(-68.0, 0.0, 0.0)
		target["ankle_l"] = Vector3(20.0, 0.0, 0.0)
		target["hip_r"] = Vector3(12.0, -14.0, 14.0)
		target["knee_r"] = Vector3(-56.0, 0.0, 0.0)
		target["ankle_r"] = Vector3(36.0, 0.0, 0.0)
		var t1: float = smoothstep(0.0, 1.0, clampf(_counter_phase_elapsed / 0.17, 0.0, 1.0))
		return _blend_poses(_launch_pose if not _launch_pose.is_empty() else target, target, t1)

	# FASE 2: Resolución — empuje/separación táctica con palanca, o remate limpio si aplica KO
	match style:
		CombatEnums.CounterStyle.FINISHER_KO_COMBO, CombatEnums.CounterStyle.DUCK_UPPERCUT:
			target = _pose_boxing_attack_key(&"boxing_uppercut_r", false)
		CombatEnums.CounterStyle.SLIP_LEFT_CHECK_HOOK:
			target = _pose_boxing_attack_key(&"boxing_hook_l", false)
		CombatEnums.CounterStyle.PARRY_BODY_CRUSH:
			target = _pose_boxing_attack_key(&"boxing_body_hook_l", false)
		_:
			# Empuje / proyección desde la llave de brazo con extensión completa de cadera y brazos
			target["pelvis_pos"] = Vector3(0.0, 0.84, -0.17)
			target["pelvis"] = Vector3(0.0, 22.0 * mirror, 0.0)
			target["waist"] = Vector3(-14.0, 20.0 * mirror, -mirror * 8.0)
			target["chest"] = Vector3(-16.0, 22.0 * mirror, -mirror * 8.0)
			target["neck"] = Vector3(8.0, -24.0 * mirror, 0.0)
			target["head"] = Vector3(10.0, -26.0 * mirror, 0.0)
			target["clavicle_l"] = Vector3(0.0, -16.0, -8.0)
			target["shoulder_l"] = Vector3(92.0, -6.0, 10.0)
			target["elbow_l"] = Vector3(14.0, 0.0, 0.0)
			target["clavicle_r"] = Vector3(0.0, 16.0, 8.0)
			target["shoulder_r"] = Vector3(96.0, 8.0, -10.0)
			target["elbow_r"] = Vector3(12.0, 0.0, 0.0)
			target["hip_l"] = Vector3(42.0, 8.0, -8.0)
			target["knee_l"] = Vector3(-46.0, 0.0, 0.0)
			target["ankle_l"] = Vector3(4.0, 0.0, 0.0)
			target["hip_r"] = Vector3(-28.0, 12.0, 8.0)
			target["knee_r"] = Vector3(-18.0, 0.0, 0.0)
			target["ankle_r"] = Vector3(38.0, 0.0, 0.0)

	var t2: float = smoothstep(0.0, 1.0, clampf(_counter_phase_elapsed / 0.16, 0.0, 1.0))
	return _blend_poses(_launch_pose if not _launch_pose.is_empty() else target, target, t2)


## Respuesta sincronizada de la VÍCTIMA mientras le aplican la llave de brazo (`GRAPPLED_VICTIM`).
func _pose_grappled_victim(phase: int) -> Dictionary:
	var target: Dictionary = _pose_real_boxer_stance(0.0)
	match phase:
		0:
			# Fase 0: Su brazo derecho quedó extendido y atrapado por el defensor
			target["pelvis_pos"] = Vector3(0.0, 0.86, -0.06)
			target["pelvis"] = Vector3(0.0, 18.0, 0.0)
			target["waist"] = Vector3(-10.0, 22.0, 8.0)
			target["chest"] = Vector3(-12.0, 26.0, 10.0)
			target["neck"] = Vector3(6.0, -18.0, -8.0)
			target["head"] = Vector3(8.0, -20.0, -8.0)
			target["shoulder_r"] = Vector3(94.0, 10.0, -6.0)
			target["elbow_r"] = Vector3(10.0, 0.0, 0.0)
			target["shoulder_l"] = Vector3(40.0, -14.0, -22.0)
			target["elbow_l"] = Vector3(74.0, 0.0, 0.0)
		1:
			# Fase 1: Torsión dolorosa de la llave — se encorva hacia abajo y gira el hombro atrapado
			target["pelvis_pos"] = Vector3(0.08, 0.72, 0.04)
			target["pelvis"] = Vector3(0.0, -26.0, -10.0)
			target["waist"] = Vector3(-26.0, -22.0, -20.0)
			target["chest"] = Vector3(-24.0, -32.0, -22.0)
			target["neck"] = Vector3(14.0, 18.0, 16.0)
			target["head"] = Vector3(18.0, 24.0, 18.0)
			target["clavicle_r"] = Vector3(0.0, 24.0, 18.0)
			target["shoulder_r"] = Vector3(72.0, 44.0, 26.0)
			target["elbow_r"] = Vector3(78.0, 0.0, 0.0)
			target["wrist_r"] = Vector3(0.0, 75.0, 0.0)
			target["shoulder_l"] = Vector3(26.0, -28.0, -48.0)
			target["elbow_l"] = Vector3(44.0, 0.0, 0.0)
			target["hip_l"] = Vector3(48.0, 10.0, -12.0)
			target["knee_l"] = Vector3(-72.0, 0.0, 0.0)
			target["ankle_l"] = Vector3(24.0, 0.0, 0.0)
			target["hip_r"] = Vector3(36.0, -10.0, 12.0)
			target["knee_r"] = Vector3(-66.0, 0.0, 0.0)
			target["ankle_r"] = Vector3(28.0, 0.0, 0.0)
		_:
			# Fase 2: Empujado / proyectado hacia atrás al soltarse la llave
			target["pelvis_pos"] = Vector3(0.0, 0.80, 0.18)
			target["waist"] = Vector3(18.0, -14.0, -10.0)
			target["chest"] = Vector3(22.0, -18.0, -12.0)
			target["neck"] = Vector3(14.0, 12.0, 0.0)
			target["head"] = Vector3(18.0, 14.0, 0.0)
			target["shoulder_r"] = Vector3(42.0, -24.0, 46.0)
			target["elbow_r"] = Vector3(34.0, 0.0, 0.0)
			target["shoulder_l"] = Vector3(36.0, 20.0, -42.0)
			target["elbow_l"] = Vector3(40.0, 0.0, 0.0)
			target["hip_l"] = Vector3(28.0, 8.0, -8.0)
			target["knee_l"] = Vector3(-44.0, 0.0, 0.0)
			target["ankle_l"] = Vector3(16.0, 0.0, 0.0)
			target["hip_r"] = Vector3(-22.0, -8.0, 10.0)
			target["knee_r"] = Vector3(-48.0, 0.0, 0.0)
			target["ankle_r"] = Vector3(54.0, 0.0, 0.0)

	var t: float = smoothstep(0.0, 1.0, clampf(_grapple_victim_elapsed / 0.15, 0.0, 1.0))
	return _blend_poses(_launch_pose if not _launch_pose.is_empty() else target, target, t)


## Pose breve de fallo cuando el jugador spamea `[ E ]` al vacío sin amenaza entrante.
func _pose_counter_whiff() -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	p["pelvis_pos"] = Vector3(0.0, 0.85, -0.07)
	p["waist"] = Vector3(-12.0, 8.0, 0.0)
	p["chest"] = Vector3(-14.0, 10.0, 0.0)
	p["shoulder_l"] = Vector3(78.0, 12.0, 6.0)
	p["elbow_l"] = Vector3(28.0, 0.0, 0.0)
	p["shoulder_r"] = Vector3(74.0, -10.0, -6.0)
	p["elbow_r"] = Vector3(34.0, 0.0, 0.0)
	return p


func _pose_boxing_attack_key(anim_state: StringName, is_windup: bool) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	match anim_state:
		&"weapon_pipe_slash_r", &"weapon_pipe_swing_r":
			# Tajo diagonal fluido de derecha a izquierda (estilo escrima / bastón experto)
			if is_windup:
				p["pelvis_pos"] = Vector3(0.08, 0.84, 0.04)
				p["pelvis"] = Vector3(0.0, -40.0, -5.0)
				p["waist"] = Vector3(-8.0, -24.0, -12.0)
				p["chest"] = Vector3(-6.0, -28.0, -12.0)
				p["head"] = Vector3(4.0, 32.0, 4.0)
				p["clavicle_r"] = Vector3(2.0, -20.0, 14.0)
				p["shoulder_r"] = Vector3(96.0, -34.0, 56.0)
				p["elbow_r"] = Vector3(72.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(12.0, -28.0, 0.0)
				p["shoulder_l"] = Vector3(64.0, 24.0, 18.0)
				p["elbow_l"] = Vector3(94.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.08, 0.83, -0.14)
				p["pelvis"] = Vector3(0.0, 34.0, 5.0)
				p["waist"] = Vector3(-14.0, 28.0, 12.0)
				p["chest"] = Vector3(-14.0, 34.0, 12.0)
				p["neck"] = Vector3(6.0, -30.0, -6.0)
				p["head"] = Vector3(8.0, -34.0, -6.0)
				p["clavicle_r"] = Vector3(-2.0, 28.0, 14.0)
				p["shoulder_r"] = Vector3(72.0, 54.0, -26.0)
				p["elbow_r"] = Vector3(18.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-26.0, 56.0, 0.0)
				p["shoulder_l"] = Vector3(52.0, 14.0, -18.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["hip_l"] = Vector3(42.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-48.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-26.0, 22.0, 8.0)
				p["knee_r"] = Vector3(-22.0, 0.0, 0.0)
			return p

		&"weapon_pipe_backhand_l":
			# Revés rápido cruzado de izquierda a derecha (encadena directo desde el tajo anterior)
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.08, 0.84, 0.02)
				p["pelvis"] = Vector3(0.0, 26.0, 5.0)
				p["waist"] = Vector3(-10.0, 24.0, 12.0)
				p["chest"] = Vector3(-10.0, 28.0, 12.0)
				p["head"] = Vector3(4.0, -24.0, -4.0)
				p["clavicle_r"] = Vector3(0.0, 26.0, 12.0)
				p["shoulder_r"] = Vector3(76.0, 56.0, -24.0)
				p["elbow_r"] = Vector3(92.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-12.0, 42.0, 0.0)
				p["shoulder_l"] = Vector3(54.0, 18.0, 16.0)
				p["elbow_l"] = Vector3(118.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.09, 0.84, -0.12)
				p["pelvis"] = Vector3(0.0, -42.0, -5.0)
				p["waist"] = Vector3(-12.0, -28.0, -12.0)
				p["chest"] = Vector3(-12.0, -32.0, -12.0)
				p["neck"] = Vector3(6.0, 34.0, 6.0)
				p["head"] = Vector3(8.0, 38.0, 6.0)
				p["clavicle_r"] = Vector3(-2.0, -22.0, 12.0)
				p["shoulder_r"] = Vector3(82.0, -44.0, 48.0)
				p["elbow_r"] = Vector3(16.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-22.0, -52.0, 0.0)
				p["shoulder_l"] = Vector3(64.0, 24.0, 22.0)
				p["elbow_l"] = Vector3(122.0, 0.0, 0.0)
				p["hip_l"] = Vector3(36.0, -14.0, -8.0)
				p["knee_l"] = Vector3(-44.0, 0.0, 0.0)
			return p

		&"weapon_pipe_low_sweep_r":
			# Barrido bajo a las piernas/rodillas para abrir rivales que bloquean arriba
			if is_windup:
				p["pelvis_pos"] = Vector3(0.08, 0.72, 0.04)
				p["pelvis"] = Vector3(-8.0, -42.0, -6.0)
				p["waist"] = Vector3(-20.0, -22.0, -14.0)
				p["chest"] = Vector3(-18.0, -24.0, -12.0)
				p["head"] = Vector3(-6.0, 28.0, 0.0)
				p["shoulder_r"] = Vector3(18.0, -34.0, 48.0)
				p["elbow_r"] = Vector3(58.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-10.0, -24.0, 0.0)
				p["hip_l"] = Vector3(56.0, 12.0, -12.0)
				p["knee_l"] = Vector3(-76.0, 0.0, 0.0)
				p["hip_r"] = Vector3(32.0, -12.0, 12.0)
				p["knee_r"] = Vector3(-68.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.08, 0.68, -0.14)
				p["pelvis"] = Vector3(-12.0, 36.0, 6.0)
				p["waist"] = Vector3(-26.0, 28.0, 12.0)
				p["chest"] = Vector3(-24.0, 32.0, 12.0)
				p["neck"] = Vector3(-4.0, -28.0, -4.0)
				p["head"] = Vector3(-8.0, -32.0, -4.0)
				p["clavicle_r"] = Vector3(-4.0, 26.0, 12.0)
				p["shoulder_r"] = Vector3(44.0, 52.0, -18.0)
				p["elbow_r"] = Vector3(14.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-28.0, 44.0, 0.0)
				p["shoulder_l"] = Vector3(56.0, 20.0, 18.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["hip_l"] = Vector3(64.0, 10.0, -12.0)
				p["knee_l"] = Vector3(-84.0, 0.0, 0.0)
				p["hip_r"] = Vector3(18.0, 18.0, 10.0)
				p["knee_r"] = Vector3(-56.0, 0.0, 0.0)
			return p

		&"weapon_pipe_thrust_mid":
			# Estocada lineal profunda al plexo/estómago aprovechando el alcance del arma (ideal en pasillos)
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.82, 0.08)
				p["pelvis"] = Vector3(0.0, -34.0, -4.0)
				p["waist"] = Vector3(-10.0, -18.0, -8.0)
				p["chest"] = Vector3(-10.0, -20.0, -8.0)
				p["clavicle_r"] = Vector3(0.0, -18.0, 10.0)
				p["shoulder_r"] = Vector3(12.0, -14.0, 12.0)
				p["elbow_r"] = Vector3(106.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-34.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(68.0, 16.0, 14.0)
				p["elbow_l"] = Vector3(84.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.06, 0.80, -0.20)
				p["pelvis"] = Vector3(0.0, 26.0, 4.0)
				p["waist"] = Vector3(-16.0, 24.0, 8.0)
				p["chest"] = Vector3(-16.0, 28.0, 8.0)
				p["neck"] = Vector3(8.0, -28.0, -4.0)
				p["head"] = Vector3(10.0, -30.0, -4.0)
				p["clavicle_r"] = Vector3(0.0, 32.0, 14.0)
				p["shoulder_r"] = Vector3(88.0, 8.0, -6.0)
				p["elbow_r"] = Vector3(6.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-42.0, 24.0, 0.0)
				p["shoulder_l"] = Vector3(44.0, 14.0, -24.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["hip_l"] = Vector3(48.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-56.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-32.0, 18.0, 8.0)
				p["knee_r"] = Vector3(-18.0, 0.0, 0.0)
			return p

		&"weapon_pipe_overhead":
			# Aplastamiento vertical por arriba (rompe-guardia brutal, seguro en pasillos estrechos)
			if is_windup:
				p["pelvis_pos"] = Vector3(0.02, 0.90, 0.06)
				p["pelvis"] = Vector3(6.0, -24.0, -4.0)
				p["waist"] = Vector3(10.0, -12.0, -6.0)
				p["chest"] = Vector3(14.0, -14.0, -6.0)
				p["neck"] = Vector3(-8.0, 14.0, 0.0)
				p["head"] = Vector3(-10.0, 16.0, 0.0)
				p["clavicle_r"] = Vector3(8.0, -12.0, 16.0)
				p["shoulder_r"] = Vector3(148.0, -14.0, 22.0)
				p["elbow_r"] = Vector3(74.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(24.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(82.0, 22.0, 16.0)
				p["elbow_l"] = Vector3(92.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.76, -0.18)
				p["pelvis"] = Vector3(-10.0, 22.0, 4.0)
				p["waist"] = Vector3(-28.0, 18.0, 6.0)
				p["chest"] = Vector3(-26.0, 22.0, 6.0)
				p["neck"] = Vector3(10.0, -20.0, 0.0)
				p["head"] = Vector3(12.0, -22.0, 0.0)
				p["clavicle_r"] = Vector3(-6.0, 22.0, 10.0)
				p["shoulder_r"] = Vector3(76.0, 14.0, -8.0)
				p["elbow_r"] = Vector3(12.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-36.0, 18.0, 0.0)
				p["shoulder_l"] = Vector3(46.0, 16.0, -20.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["hip_l"] = Vector3(52.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-64.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-24.0, 16.0, 8.0)
				p["knee_r"] = Vector3(-26.0, 0.0, 0.0)
			return p

		&"weapon_pipe_rising_upper":
			# Golpe ascendente explosivo desde abajo al mentón (ideal tras agacharse / Duck o contra rival doblado)
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.66, 0.04)
				p["pelvis"] = Vector3(-8.0, -34.0, -6.0)
				p["waist"] = Vector3(-24.0, -16.0, -14.0)
				p["chest"] = Vector3(-22.0, -18.0, -12.0)
				p["shoulder_r"] = Vector3(-22.0, -16.0, 24.0)
				p["elbow_r"] = Vector3(54.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-12.0, -26.0, 0.0)
				p["hip_l"] = Vector3(64.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-88.0, 0.0, 0.0)
				p["hip_r"] = Vector3(42.0, -10.0, 12.0)
				p["knee_r"] = Vector3(-78.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.94, -0.14)
				p["pelvis"] = Vector3(4.0, 28.0, 4.0)
				p["waist"] = Vector3(8.0, 22.0, 10.0)
				p["chest"] = Vector3(10.0, 26.0, 10.0)
				p["neck"] = Vector3(-6.0, -26.0, -4.0)
				p["head"] = Vector3(-8.0, -28.0, -4.0)
				p["clavicle_r"] = Vector3(6.0, 24.0, 16.0)
				p["shoulder_r"] = Vector3(124.0, 24.0, -14.0)
				p["elbow_r"] = Vector3(28.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(18.0, -44.0, 0.0)
				p["shoulder_l"] = Vector3(56.0, 20.0, 20.0)
				p["elbow_l"] = Vector3(118.0, 0.0, 0.0)
				p["hip_l"] = Vector3(16.0, 8.0, -6.0)
				p["knee_l"] = Vector3(-12.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-20.0, 14.0, 8.0)
				p["knee_r"] = Vector3(-10.0, 0.0, 0.0)
			return p

		&"weapon_pipe_pommel_jab":
			# Golpe corto y veloz con la empuñadura/codo en distancia pegada (infighting)
			if is_windup:
				p["pelvis_pos"] = Vector3(0.04, 0.84, 0.04)
				p["waist"] = Vector3(-10.0, -14.0, -4.0)
				p["chest"] = Vector3(-10.0, -16.0, -4.0)
				p["shoulder_r"] = Vector3(46.0, -12.0, 16.0)
				p["elbow_r"] = Vector3(122.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(14.0, -18.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.83, -0.14)
				p["pelvis"] = Vector3(0.0, 24.0, 4.0)
				p["waist"] = Vector3(-14.0, 22.0, 8.0)
				p["chest"] = Vector3(-14.0, 26.0, 8.0)
				p["head"] = Vector3(8.0, -24.0, -4.0)
				p["clavicle_r"] = Vector3(0.0, 24.0, 12.0)
				p["shoulder_r"] = Vector3(86.0, 18.0, 10.0)
				p["elbow_r"] = Vector3(72.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(22.0, 26.0, 0.0)
				p["shoulder_l"] = Vector3(64.0, 22.0, 18.0)
				p["elbow_l"] = Vector3(120.0, 0.0, 0.0)
			return p

		&"weapon_pipe_spin_smash":
			# Batazo cruzado pesado de máxima potencia con gran rotación de caderas y hombros
			if is_windup:
				p["pelvis_pos"] = Vector3(0.10, 0.80, 0.06)
				p["pelvis"] = Vector3(0.0, -52.0, -6.0)
				p["waist"] = Vector3(-6.0, -28.0, -14.0)
				p["chest"] = Vector3(-4.0, -32.0, -14.0)
				p["head"] = Vector3(4.0, 40.0, 4.0)
				p["clavicle_r"] = Vector3(2.0, -22.0, 16.0)
				p["shoulder_r"] = Vector3(82.0, -44.0, 68.0)
				p["elbow_r"] = Vector3(64.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(10.0, -36.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.10, 0.79, -0.18)
				p["pelvis"] = Vector3(0.0, 44.0, 6.0)
				p["waist"] = Vector3(-16.0, 32.0, 14.0)
				p["chest"] = Vector3(-16.0, 38.0, 14.0)
				p["neck"] = Vector3(8.0, -36.0, -6.0)
				p["head"] = Vector3(10.0, -40.0, -6.0)
				p["clavicle_r"] = Vector3(-2.0, 30.0, 14.0)
				p["shoulder_r"] = Vector3(84.0, 62.0, -28.0)
				p["elbow_r"] = Vector3(10.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-26.0, 68.0, 0.0)
				p["shoulder_l"] = Vector3(44.0, 10.0, -28.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["hip_l"] = Vector3(48.0, 8.0, -10.0)
				p["knee_l"] = Vector3(-56.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-32.0, 26.0, 8.0)
				p["knee_r"] = Vector3(-22.0, 0.0, 0.0)
			return p

		&"ground_pound_r":
			# Se agacha encima del rival en la lona y martilla violentamente hacia abajo con el puño derecho
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.56, -0.06)
				p["pelvis"] = Vector3(-16.0, -28.0, -6.0)
				p["waist"] = Vector3(-28.0, -18.0, -10.0)
				p["chest"] = Vector3(-24.0, -20.0, -8.0)
				p["neck"] = Vector3(-14.0, 18.0, 0.0)
				p["head"] = Vector3(-18.0, 20.0, 0.0)
				p["clavicle_r"] = Vector3(4.0, -18.0, 14.0)
				p["shoulder_r"] = Vector3(112.0, -26.0, 42.0)
				p["elbow_r"] = Vector3(92.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(58.0, 22.0, 16.0)
				p["elbow_l"] = Vector3(82.0, 0.0, 0.0)
				p["hip_l"] = Vector3(72.0, 14.0, -14.0)
				p["knee_l"] = Vector3(-102.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(28.0, 0.0, 0.0)
				p["hip_r"] = Vector3(52.0, -14.0, 14.0)
				p["knee_r"] = Vector3(-92.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(36.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.48, -0.14)
				p["pelvis"] = Vector3(-22.0, 24.0, 6.0)
				p["waist"] = Vector3(-42.0, 22.0, 10.0)
				p["chest"] = Vector3(-38.0, 26.0, 10.0)
				p["neck"] = Vector3(-18.0, -20.0, 0.0)
				p["head"] = Vector3(-22.0, -22.0, 0.0)
				p["clavicle_r"] = Vector3(-6.0, 24.0, 12.0)
				p["shoulder_r"] = Vector3(46.0, 14.0, -12.0)
				p["elbow_r"] = Vector3(14.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(0.0, 65.0, 0.0)
				p["shoulder_l"] = Vector3(44.0, -14.0, -28.0)
				p["elbow_l"] = Vector3(96.0, 0.0, 0.0)
				p["hip_l"] = Vector3(84.0, 14.0, -14.0)
				p["knee_l"] = Vector3(-114.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(30.0, 0.0, 0.0)
				p["hip_r"] = Vector3(64.0, -12.0, 14.0)
				p["knee_r"] = Vector3(-104.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(36.0, 0.0, 0.0)
			return p

		&"ground_pound_l":
			# Alternancia brutal hacia el suelo con puño izquierdo encima del rival caído
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.06, 0.56, -0.06)
				p["pelvis"] = Vector3(-16.0, 24.0, 6.0)
				p["waist"] = Vector3(-28.0, 16.0, 10.0)
				p["chest"] = Vector3(-24.0, 18.0, 8.0)
				p["neck"] = Vector3(-14.0, -16.0, 0.0)
				p["head"] = Vector3(-18.0, -18.0, 0.0)
				p["clavicle_l"] = Vector3(4.0, 18.0, -14.0)
				p["shoulder_l"] = Vector3(112.0, 26.0, -42.0)
				p["elbow_l"] = Vector3(92.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(58.0, -22.0, -16.0)
				p["elbow_r"] = Vector3(82.0, 0.0, 0.0)
				p["hip_l"] = Vector3(64.0, 12.0, -14.0)
				p["knee_l"] = Vector3(-100.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(32.0, 0.0, 0.0)
				p["hip_r"] = Vector3(68.0, -14.0, 14.0)
				p["knee_r"] = Vector3(-102.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(32.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.04, 0.48, -0.14)
				p["pelvis"] = Vector3(-22.0, -28.0, -6.0)
				p["waist"] = Vector3(-42.0, -22.0, -10.0)
				p["chest"] = Vector3(-38.0, -26.0, -10.0)
				p["neck"] = Vector3(-18.0, 20.0, 0.0)
				p["head"] = Vector3(-22.0, 22.0, 0.0)
				p["clavicle_l"] = Vector3(-6.0, -24.0, -12.0)
				p["shoulder_l"] = Vector3(46.0, -14.0, 12.0)
				p["elbow_l"] = Vector3(14.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(0.0, -65.0, 0.0)
				p["shoulder_r"] = Vector3(44.0, 14.0, 28.0)
				p["elbow_r"] = Vector3(96.0, 0.0, 0.0)
				p["hip_l"] = Vector3(70.0, 14.0, -14.0)
				p["knee_l"] = Vector3(-106.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(34.0, 0.0, 0.0)
				p["hip_r"] = Vector3(82.0, -14.0, 14.0)
				p["knee_r"] = Vector3(-114.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(30.0, 0.0, 0.0)
			return p

		&"ground_stomp_r":
			# Pisotón vertical devastador al pecho/costillas del rival en el suelo
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.06, 0.92, 0.04)
				p["pelvis"] = Vector3(4.0, 8.0, -6.0)
				p["waist"] = Vector3(-12.0, 4.0, -4.0)
				p["chest"] = Vector3(-14.0, 4.0, -4.0)
				p["neck"] = Vector3(-16.0, 0.0, 0.0)
				p["head"] = Vector3(-22.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(42.0, 14.0, -18.0)
				p["elbow_l"] = Vector3(72.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(32.0, -14.0, 24.0)
				p["elbow_r"] = Vector3(64.0, 0.0, 0.0)
				p["hip_r"] = Vector3(94.0, -4.0, 6.0)
				p["knee_r"] = Vector3(-112.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(12.0, 0.0, 0.0)
				p["hip_l"] = Vector3(12.0, 6.0, -4.0)
				p["knee_l"] = Vector3(-16.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.03, 0.80, -0.10)
				p["pelvis"] = Vector3(-8.0, -10.0, -4.0)
				p["waist"] = Vector3(-22.0, -6.0, -2.0)
				p["chest"] = Vector3(-24.0, -6.0, -2.0)
				p["neck"] = Vector3(-16.0, 6.0, 0.0)
				p["head"] = Vector3(-24.0, 6.0, 0.0)
				p["shoulder_r"] = Vector3(-14.0, -10.0, 26.0)
				p["elbow_r"] = Vector3(46.0, 0.0, 0.0)
				p["hip_r"] = Vector3(36.0, -2.0, 2.0)
				p["knee_r"] = Vector3(-12.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(-18.0, 0.0, 0.0)
				p["hip_l"] = Vector3(26.0, 6.0, -6.0)
				p["knee_l"] = Vector3(-36.0, 0.0, 0.0)
			return p

		&"ground_soccer_kick_l":
			# Patada baja rasante a ras del suelo contra el rival en la lona
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.88, 0.06)
				p["pelvis"] = Vector3(-4.0, 20.0, 6.0)
				p["waist"] = Vector3(-14.0, 12.0, 4.0)
				p["chest"] = Vector3(-14.0, 12.0, 4.0)
				p["head"] = Vector3(-18.0, -10.0, 0.0)
				p["hip_l"] = Vector3(-28.0, 10.0, -12.0)
				p["knee_l"] = Vector3(-76.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-14.0, 0.0, 0.0)
				p["hip_r"] = Vector3(18.0, -6.0, 6.0)
				p["knee_r"] = Vector3(-28.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.02, 0.85, -0.10)
				p["pelvis"] = Vector3(-2.0, -28.0, 8.0)
				p["waist"] = Vector3(-16.0, -14.0, 6.0)
				p["chest"] = Vector3(-14.0, 10.0, 4.0)
				p["head"] = Vector3(-18.0, 12.0, 0.0)
				p["shoulder_l"] = Vector3(-18.0, 12.0, -28.0)
				p["elbow_l"] = Vector3(42.0, 0.0, 0.0)
				p["hip_l"] = Vector3(58.0, -14.0, -8.0)
				p["knee_l"] = Vector3(-12.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-28.0, 0.0, 0.0)
				p["hip_r"] = Vector3(16.0, -8.0, 6.0)
				p["knee_r"] = Vector3(-24.0, 0.0, 0.0)
			return p

		&"ground_weapon_smash_r":
			# Batazo/tubazo picado descendente hacia el suelo sobre el enemigo caído
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.84, 0.04)
				p["pelvis"] = Vector3(0.0, -34.0, -4.0)
				p["waist"] = Vector3(-8.0, -20.0, -10.0)
				p["chest"] = Vector3(-6.0, -24.0, -10.0)
				p["head"] = Vector3(-16.0, 22.0, 0.0)
				p["shoulder_r"] = Vector3(132.0, -28.0, 32.0)
				p["elbow_r"] = Vector3(76.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(68.0, 24.0, 16.0)
				p["elbow_l"] = Vector3(84.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.60, -0.14)
				p["pelvis"] = Vector3(-16.0, 24.0, 4.0)
				p["waist"] = Vector3(-36.0, 22.0, 8.0)
				p["chest"] = Vector3(-34.0, 24.0, 8.0)
				p["head"] = Vector3(-22.0, -22.0, 0.0)
				p["shoulder_r"] = Vector3(54.0, 18.0, -10.0)
				p["elbow_r"] = Vector3(14.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(-24.0, 40.0, 0.0)
				p["hip_l"] = Vector3(64.0, 12.0, -10.0)
				p["knee_l"] = Vector3(-88.0, 0.0, 0.0)
				p["hip_r"] = Vector3(44.0, -10.0, 12.0)
				p["knee_r"] = Vector3(-76.0, 0.0, 0.0)
			return p

		&"low_rising_uppercut_r":
			# Uppercut bajo explosivo directo al mentón de un rival arrodillado, sentado o levantándose
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.58, 0.02)
				p["pelvis"] = Vector3(-8.0, -32.0, -4.0)
				p["waist"] = Vector3(-26.0, -16.0, -12.0)
				p["chest"] = Vector3(-24.0, -16.0, -10.0)
				p["head"] = Vector3(-10.0, 18.0, 0.0)
				p["shoulder_r"] = Vector3(-22.0, -10.0, 14.0)
				p["elbow_r"] = Vector3(84.0, 0.0, 0.0)
				p["hip_l"] = Vector3(72.0, 10.0, -12.0)
				p["knee_l"] = Vector3(-102.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(28.0, 0.0, 0.0)
				p["hip_r"] = Vector3(54.0, -12.0, 12.0)
				p["knee_r"] = Vector3(-92.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(34.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.88, -0.14)
				p["pelvis"] = Vector3(0.0, 26.0, 0.0)
				p["waist"] = Vector3(-4.0, 20.0, 8.0)
				p["chest"] = Vector3(-2.0, 22.0, 8.0)
				p["neck"] = Vector3(-6.0, -24.0, -4.0)
				p["head"] = Vector3(-10.0, -26.0, -4.0)
				p["clavicle_r"] = Vector3(0.0, 24.0, 14.0)
				p["shoulder_r"] = Vector3(92.0, 12.0, -12.0)
				p["elbow_r"] = Vector3(76.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(0.0, -78.0, 0.0)
				p["shoulder_l"] = Vector3(58.0, 22.0, 22.0)
				p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
				p["hip_l"] = Vector3(24.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-24.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-16.0, 14.0, 6.0)
				p["knee_r"] = Vector3(-14.0, 0.0, 0.0)
			return p

		&"knee_strike_r":
			# Rodillazo ascendente brutal a la cara/pecho del rival doblado, sentado o arrodillado
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.04, 0.84, 0.04)
				p["waist"] = Vector3(-14.0, 6.0, 0.0)
				p["chest"] = Vector3(-14.0, 8.0, 0.0)
				p["shoulder_l"] = Vector3(84.0, 16.0, 12.0)
				p["elbow_l"] = Vector3(44.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(84.0, -16.0, -12.0)
				p["elbow_r"] = Vector3(44.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-18.0, -6.0, 6.0)
				p["knee_r"] = Vector3(-42.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.90, -0.14)
				p["pelvis"] = Vector3(14.0, -12.0, -6.0)
				p["waist"] = Vector3(8.0, -8.0, -4.0)
				p["chest"] = Vector3(6.0, -6.0, -4.0)
				p["head"] = Vector3(-14.0, 8.0, 0.0)
				# Brazos jalan hacia la cadera como sujetando nuca/hombros al clavar la rodilla
				p["shoulder_l"] = Vector3(36.0, 18.0, 16.0)
				p["elbow_l"] = Vector3(96.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(36.0, -18.0, -16.0)
				p["elbow_r"] = Vector3(96.0, 0.0, 0.0)
				p["hip_r"] = Vector3(106.0, -4.0, 4.0)
				p["knee_r"] = Vector3(-124.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(-24.0, 0.0, 0.0)
				p["hip_l"] = Vector3(8.0, 8.0, -4.0)
				p["knee_l"] = Vector3(-14.0, 0.0, 0.0)
			return p

		&"downward_cross_r":
			# Recto derecho picado en diagonal hacia abajo para conectar en rivales sentados, agachados o levantándose
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.74, 0.02)
				p["pelvis"] = Vector3(-8.0, -34.0, -4.0)
				p["waist"] = Vector3(-22.0, -16.0, -10.0)
				p["chest"] = Vector3(-20.0, -18.0, -10.0)
				p["head"] = Vector3(-14.0, 18.0, 0.0)
				p["shoulder_r"] = Vector3(44.0, -20.0, -14.0)
				p["elbow_r"] = Vector3(116.0, 0.0, 0.0)
				p["hip_l"] = Vector3(48.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-68.0, 0.0, 0.0)
				p["hip_r"] = Vector3(24.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-54.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.06, 0.68, -0.14)
				p["pelvis"] = Vector3(-14.0, 26.0, 4.0)
				p["waist"] = Vector3(-30.0, 22.0, 10.0)
				p["chest"] = Vector3(-28.0, 26.0, 10.0)
				p["neck"] = Vector3(-10.0, -24.0, -4.0)
				p["head"] = Vector3(-16.0, -26.0, -4.0)
				p["clavicle_r"] = Vector3(-4.0, 28.0, 12.0)
				p["shoulder_r"] = Vector3(68.0, 8.0, -8.0)
				p["elbow_r"] = Vector3(8.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(0.0, 82.0, 0.0)
				p["shoulder_l"] = Vector3(62.0, 22.0, 20.0)
				p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
				p["hip_l"] = Vector3(58.0, 8.0, -10.0)
				p["knee_l"] = Vector3(-76.0, 0.0, 0.0)
				p["hip_r"] = Vector3(14.0, 14.0, 8.0)
				p["knee_r"] = Vector3(-48.0, 0.0, 0.0)
			return p

		&"downward_hook_l":
			# Gancho izquierdo inclinado hacia abajo para conectar en rivales sentados, agachados o levantándose
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.08, 0.74, 0.02)
				p["pelvis"] = Vector3(-8.0, 18.0, 4.0)
				p["waist"] = Vector3(-22.0, 16.0, 12.0)
				p["chest"] = Vector3(-20.0, 18.0, 12.0)
				p["head"] = Vector3(-14.0, -16.0, 0.0)
				p["shoulder_l"] = Vector3(54.0, 28.0, -46.0)
				p["elbow_l"] = Vector3(84.0, 0.0, 0.0)
				p["hip_l"] = Vector3(48.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-68.0, 0.0, 0.0)
				p["hip_r"] = Vector3(26.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-56.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.06, 0.68, -0.11)
				p["pelvis"] = Vector3(-14.0, -34.0, -4.0)
				p["waist"] = Vector3(-28.0, -24.0, -10.0)
				p["chest"] = Vector3(-26.0, -28.0, -10.0)
				p["neck"] = Vector3(-10.0, 32.0, 6.0)
				p["head"] = Vector3(-16.0, 34.0, 6.0)
				p["clavicle_l"] = Vector3(-4.0, -22.0, -10.0)
				p["shoulder_l"] = Vector3(66.0, -38.0, -22.0)
				p["elbow_l"] = Vector3(78.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(0.0, -35.0, 0.0)
				p["shoulder_r"] = Vector3(62.0, -22.0, -22.0)
				p["elbow_r"] = Vector3(124.0, 0.0, 0.0)
				p["hip_l"] = Vector3(52.0, -16.0, -10.0)
				p["knee_l"] = Vector3(-72.0, 0.0, 0.0)
				p["hip_r"] = Vector3(22.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-54.0, 0.0, 0.0)
			return p

		&"player_low_kick_r":
			# Low kick derecho rápido de Muay Thai / Kickboxing al muslo/pantorrilla
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.05, 0.87, 0.03)
				p["pelvis"] = Vector3(2.0, -28.0, -6.0)
				p["waist"] = Vector3(-4.0, -14.0, -4.0)
				p["chest"] = Vector3(-6.0, -10.0, -4.0)
				p["hip_r"] = Vector3(34.0, -24.0, 22.0)
				p["knee_r"] = Vector3(-84.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(-16.0, 0.0, 0.0)
				p["hip_l"] = Vector3(16.0, 8.0, -6.0)
				p["knee_l"] = Vector3(-24.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.86, -0.10)
				p["pelvis"] = Vector3(4.0, 34.0, -10.0)
				p["waist"] = Vector3(-4.0, 18.0, -8.0)
				p["chest"] = Vector3(-6.0, -12.0, -6.0)
				p["head"] = Vector3(-6.0, -14.0, 4.0)
				p["shoulder_r"] = Vector3(-16.0, -14.0, 28.0)
				p["elbow_r"] = Vector3(44.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(72.0, 22.0, 20.0)
				p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
				p["hip_r"] = Vector3(48.0, 20.0, 16.0)
				p["knee_r"] = Vector3(-12.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(-32.0, 0.0, 0.0)
				p["hip_l"] = Vector3(14.0, 12.0, -6.0)
				p["knee_l"] = Vector3(-18.0, 0.0, 0.0)
			return p

		&"player_low_kick_l", &"player_low_sweep_kick_l":
			# Switch low kick izquierdo / barrido fuerte a la tibia/muslo manteniendo guardia alta derecha
			var is_sweep_heavy: bool = (anim_state == &"player_low_sweep_kick_l")
			if is_windup:
				p["pelvis_pos"] = Vector3(0.05, 0.86, 0.04)
				p["pelvis"] = Vector3(2.0, 26.0, 6.0)
				p["waist"] = Vector3(-4.0, 14.0, 4.0)
				p["chest"] = Vector3(-6.0, 12.0, 4.0)
				p["hip_l"] = Vector3(40.0 if is_sweep_heavy else 32.0, 22.0, -24.0)
				p["knee_l"] = Vector3(-90.0 if is_sweep_heavy else -82.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-18.0, 0.0, 0.0)
				p["hip_r"] = Vector3(16.0, -6.0, 6.0)
				p["knee_r"] = Vector3(-24.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.03, 0.85, -0.11)
				p["pelvis"] = Vector3(4.0, -38.0 if is_sweep_heavy else -30.0, 10.0)
				p["waist"] = Vector3(-4.0, -18.0, 8.0)
				p["chest"] = Vector3(-6.0, 14.0, 6.0)
				p["head"] = Vector3(-6.0, 14.0, -4.0)
				p["shoulder_l"] = Vector3(-16.0, 14.0, -28.0)
				p["elbow_l"] = Vector3(42.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(72.0, -22.0, -20.0)
				p["elbow_r"] = Vector3(124.0, 0.0, 0.0)
				p["hip_l"] = Vector3(54.0 if is_sweep_heavy else 46.0, -18.0, -16.0)
				p["knee_l"] = Vector3(-10.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-34.0, 0.0, 0.0)
				p["hip_r"] = Vector3(14.0, -10.0, 6.0)
				p["knee_r"] = Vector3(-18.0, 0.0, 0.0)
			return p

		&"player_low_oblique_kick_r":
			# Patada oblicua / pisada frontal rápida a la rodilla/muslo (detiene avance y rompe postura)
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.04, 0.88, 0.05)
				p["pelvis"] = Vector3(6.0, 10.0, -6.0)
				p["waist"] = Vector3(6.0, 6.0, -4.0)
				p["chest"] = Vector3(4.0, 4.0, -4.0)
				p["hip_r"] = Vector3(76.0, -6.0, 6.0)
				p["knee_r"] = Vector3(-104.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(18.0, 0.0, 0.0)
				p["hip_l"] = Vector3(14.0, 6.0, -4.0)
				p["knee_l"] = Vector3(-22.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.88, -0.12)
				p["pelvis"] = Vector3(14.0, -12.0, -8.0)
				p["waist"] = Vector3(12.0, -8.0, -6.0)
				p["chest"] = Vector3(8.0, -6.0, -4.0)
				p["neck"] = Vector3(-10.0, 6.0, 4.0)
				p["head"] = Vector3(-10.0, 8.0, 4.0)
				p["shoulder_r"] = Vector3(-16.0, -12.0, 24.0)
				p["elbow_r"] = Vector3(44.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(70.0, 20.0, 18.0)
				p["elbow_l"] = Vector3(122.0, 0.0, 0.0)
				p["hip_r"] = Vector3(64.0, -4.0, 6.0)
				p["knee_r"] = Vector3(-8.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(22.0, 0.0, 0.0)
				p["hip_l"] = Vector3(10.0, 8.0, -4.0)
				p["knee_l"] = Vector3(-16.0, 0.0, 0.0)
			return p

		&"boss_front_kick_r":
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.04, 0.89, 0.06)
				p["pelvis"] = Vector3(6.0, 12.0, -6.0)
				p["waist"] = Vector3(8.0, 8.0, -4.0)
				p["chest"] = Vector3(6.0, 6.0, -4.0)
				p["hip_r"] = Vector3(86.0, -4.0, 4.0)
				p["knee_r"] = Vector3(-116.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(14.0, 0.0, 0.0)
				p["hip_l"] = Vector3(14.0, 6.0, -4.0)
				p["knee_l"] = Vector3(-22.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.05, 0.90, -0.14)
				p["pelvis"] = Vector3(16.0, -10.0, -8.0)
				p["waist"] = Vector3(14.0, -8.0, -6.0)
				p["chest"] = Vector3(10.0, -6.0, -4.0)
				p["neck"] = Vector3(-12.0, 6.0, 4.0)
				p["head"] = Vector3(-10.0, 8.0, 4.0)
				p["shoulder_r"] = Vector3(-22.0, -14.0, 26.0)
				p["elbow_r"] = Vector3(38.0, 0.0, 0.0)
				p["hip_r"] = Vector3(94.0, -2.0, 2.0)
				p["knee_r"] = Vector3(-6.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(-26.0, 0.0, 0.0)
				p["hip_l"] = Vector3(8.0, 8.0, -4.0)
				p["knee_l"] = Vector3(-14.0, 0.0, 0.0)
			return p
		&"boss_low_kick_l":
			if is_windup:
				p["pelvis_pos"] = Vector3(0.05, 0.87, 0.04)
				p["pelvis"] = Vector3(2.0, 26.0, 6.0)
				p["waist"] = Vector3(-4.0, 14.0, 4.0)
				p["hip_l"] = Vector3(44.0, 22.0, -24.0)
				p["knee_l"] = Vector3(-92.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-18.0, 0.0, 0.0)
				p["hip_r"] = Vector3(14.0, -6.0, 4.0)
				p["knee_r"] = Vector3(-24.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.02, 0.86, -0.12)
				p["pelvis"] = Vector3(4.0, -34.0, 10.0)
				p["waist"] = Vector3(-4.0, -16.0, 8.0)
				p["chest"] = Vector3(-6.0, 14.0, 6.0)
				p["shoulder_l"] = Vector3(-16.0, 14.0, -28.0)
				p["elbow_l"] = Vector3(42.0, 0.0, 0.0)
				p["hip_l"] = Vector3(52.0, -18.0, -16.0)
				p["knee_l"] = Vector3(-10.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(-34.0, 0.0, 0.0)
				p["hip_r"] = Vector3(12.0, -10.0, 4.0)
				p["knee_r"] = Vector3(-18.0, 0.0, 0.0)
			return p
		&"boxing_jab_l", &"light_jab_l":
			# JAB PROFESIONAL (1): salida en línea recta explosiva con máxima extensión de brazo y clavícula,
			# hombro izquierdo sube protegiendo el mentón y mano derecha en guardia limpia sin cruzar el pecho.
			if is_windup:
				p["pelvis_pos"] = Vector3(0.0, 0.86, 0.01)
				p["pelvis"] = Vector3(0.0, -18.0, 0.0)
				p["waist"] = Vector3(-8.0, -4.0, 2.0)
				p["chest"] = Vector3(-9.0, -4.0, 3.0)
				p["clavicle_l"] = Vector3(2.0, 2.0, -6.0)
				p["shoulder_l"] = Vector3(64.0, -4.0, -6.0)
				p["elbow_l"] = Vector3(96.0, 0.0, 0.0)
				p["clavicle_r"] = Vector3(2.0, 6.0, 5.0)
				p["shoulder_r"] = Vector3(62.0, 8.0, 6.0)
				p["elbow_r"] = Vector3(118.0, 0.0, 0.0)
			else:
				# 1 — JAB RECTO: torso perfilado (-32°), brazo izquierdo compensa (+38°) para salir 100% recto al frente (-Z)
				p["pelvis_pos"] = Vector3(-0.03, 0.825, -0.15)
				p["pelvis"] = Vector3(0.0, -32.0, -2.0)
				p["waist"] = Vector3(-9.0, -14.0, -3.0)
				p["chest"] = Vector3(-10.0, -16.0, -3.0)
				p["neck"] = Vector3(4.0, 28.0, 2.0)
				p["head"] = Vector3(2.0, 30.0, 2.0) # Mirada recta al objetivo
				p["clavicle_l"] = Vector3(3.0, -8.0, -5.0)
				p["shoulder_l"] = Vector3(90.0, 60.0, 0.0) # Suma acumulada ~0°: puño sale recto como pistón al frente
				p["elbow_l"] = Vector3(6.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(4.0, -78.0, 0.0) # Pronación en sacacorchos al impacto
				p["clavicle_r"] = Vector3(2.0, 6.0, 5.0)
				p["shoulder_r"] = Vector3(64.0, 9.0, 6.0) # Mano derecha protegiendo la mandíbula
				p["elbow_r"] = Vector3(120.0, 0.0, 0.0)
				p["hip_l"] = Vector3(34.0, 8.0, -6.0)
				p["knee_l"] = Vector3(-40.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(6.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-20.0, -6.0, 8.0)
				p["knee_r"] = Vector3(-20.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(40.0, 0.0, 0.0)
			return p

		&"boxing_cross_r", &"boxing_counter_pull_cross_r", &"boxing_counter_step_in_cross_r", &"light_cross_r":
			# RECTO DERECHO (2 — POWER CROSS): pivote explosivo de talón trasero, giro total de cadera y hombros,
			# extensión total al 100% del brazo derecho con pronación en sacacorchos y mano izquierda en sien izquierda.
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.820, 0.0)
				p["pelvis"] = Vector3(-3.0, -32.0, -2.0)
				p["waist"] = Vector3(-12.0, -13.0, -3.0)
				p["chest"] = Vector3(-10.0, -14.0, -2.0)
				p["neck"] = Vector3(5.0, 26.0, 2.0)
				p["head"] = Vector3(3.0, 30.0, 2.0)
				p["clavicle_r"] = Vector3(2.0, -12.0, 5.0)
				p["shoulder_r"] = Vector3(46.0, 6.0, 8.0)
				p["elbow_r"] = Vector3(114.0, 0.0, 0.0)
				p["clavicle_l"] = Vector3(2.0, -6.0, -5.0)
				p["shoulder_l"] = Vector3(64.0, -6.0, -6.0)
				p["elbow_l"] = Vector3(112.0, 0.0, 0.0)
			else:
				# 2 — CROSS DERECHO (RECTO): cadera/pecho giran (+32°), brazo derecho compensa (-38°) para disparar recto al frente (-Z)
				p["pelvis_pos"] = Vector3(-0.055, 0.805, -0.17)
				p["pelvis"] = Vector3(0.0, 14.0, 3.0)
				p["waist"] = Vector3(-11.0, 8.0, 6.0)
				p["chest"] = Vector3(-11.0, 10.0, 7.0)
				p["neck"] = Vector3(5.0, -16.0, -4.0)
				p["head"] = Vector3(2.0, -16.0, -4.0) # Mirada fija al blanco con mentón cubierto
				p["clavicle_r"] = Vector3(3.0, 8.0, 6.0)
				p["shoulder_r"] = Vector3(90.0, -38.0, 0.0) # Suma acumulada ~0°: puño derecho dispara recto al frente
				p["elbow_r"] = Vector3(6.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(4.0, 80.0, 0.0) # Pronación total en impacto
				p["clavicle_l"] = Vector3(0.0, 10.0, -5.0)
				p["shoulder_l"] = Vector3(62.0, -8.0, -6.0) # Puño izq. limpio en la mandíbula
				p["elbow_l"] = Vector3(120.0, 0.0, 0.0)
				p["hip_l"] = Vector3(38.0, 6.0, -6.0)
				p["knee_l"] = Vector3(-44.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(6.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-24.0, 22.0, 8.0) # Pivote interno real de pierna trasera
				p["knee_r"] = Vector3(-22.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(44.0, 0.0, 0.0)
			return p

		&"boxing_hook_l", &"boxing_counter_check_hook_l", &"counter_hook_l":
			# CRUZADO IZQUIERDO (3 — LEAD HOOK): arco circular amplio de codo a ~82° con látigo de cadera.
			if is_windup:
				# Carga por giro y flexión: con el tronco casi de perfil, un roll grande se convertiría en caerse hacia atrás
				p["pelvis_pos"] = Vector3(-0.06, 0.815, -0.02)
				p["pelvis"] = Vector3(-3.0, 18.0, 2.0)
				p["waist"] = Vector3(-13.0, 14.0, 3.0)
				p["chest"] = Vector3(-11.0, 16.0, 2.0)
				p["neck"] = Vector3(5.0, -20.0, -2.0)
				p["head"] = Vector3(3.0, -24.0, -2.0)
				p["clavicle_l"] = Vector3(2.0, 12.0, -5.0)
				p["shoulder_l"] = Vector3(72.0, 18.0, -50.0)
				p["elbow_l"] = Vector3(82.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(64.0, 9.0, 6.0)
				p["elbow_r"] = Vector3(120.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.055, 0.815, -0.14)
				p["pelvis"] = Vector3(0.0, -24.0, -3.0)
				p["waist"] = Vector3(-10.0, -12.0, -8.0)
				p["chest"] = Vector3(-10.0, -14.0, -8.0)
				p["neck"] = Vector3(4.0, 24.0, 5.0)
				p["head"] = Vector3(3.0, 26.0, 5.0)
				p["clavicle_l"] = Vector3(3.0, -10.0, -6.0)
				p["shoulder_l"] = Vector3(88.0, 22.0, -14.0) # Cruzado en arco claro distinto del Jab recto
				p["elbow_l"] = Vector3(58.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(4.0, -42.0, 0.0)
				p["clavicle_r"] = Vector3(2.0, 6.0, 6.0)
				p["shoulder_r"] = Vector3(64.0, 9.0, 6.0) # Guardia derecha limpia en la mejilla
				p["elbow_r"] = Vector3(120.0, 0.0, 0.0)
				p["hip_l"] = Vector3(32.0, -20.0, -8.0) # Pivote explosivo de pie delantero
				p["knee_l"] = Vector3(-40.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(16.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-18.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-26.0, 0.0, 0.0)
			return p

		&"boxing_hook_r":
			# CRUZADO DERECHO (4 — REAR HOOK): carga a la derecha y barre en arco horizontal limpio de DERECHA a IZQUIERDA con pivote de talón trasero.
			if is_windup:
				p["pelvis_pos"] = Vector3(0.06, 0.815, 0.0)
				p["pelvis"] = Vector3(-3.0, -32.0, -2.0)
				p["waist"] = Vector3(-13.0, -13.0, -3.0)
				p["chest"] = Vector3(-11.0, -14.0, -2.0)
				p["neck"] = Vector3(5.0, 26.0, 2.0)
				p["head"] = Vector3(3.0, 30.0, 2.0)
				p["clavicle_r"] = Vector3(2.0, -12.0, 5.0)
				p["shoulder_r"] = Vector3(72.0, -18.0, 50.0)
				p["elbow_r"] = Vector3(82.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(64.0, -8.0, -6.0)
				p["elbow_l"] = Vector3(120.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.06, 0.810, -0.15)
				p["pelvis"] = Vector3(0.0, 28.0, 3.0)
				p["waist"] = Vector3(-10.0, 14.0, 8.0)
				p["chest"] = Vector3(-10.0, 16.0, 8.0)
				p["neck"] = Vector3(4.0, -26.0, -5.0)
				p["head"] = Vector3(3.0, -28.0, -5.0)
				p["clavicle_r"] = Vector3(3.0, 12.0, 6.0)
				p["shoulder_r"] = Vector3(86.0, -20.0, 38.0)
				p["elbow_r"] = Vector3(64.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(4.0, 42.0, 0.0)
				p["clavicle_l"] = Vector3(2.0, -6.0, -6.0)
				p["shoulder_l"] = Vector3(64.0, -8.0, -6.0)
				p["elbow_l"] = Vector3(120.0, 0.0, 0.0)
				p["hip_l"] = Vector3(36.0, 8.0, -6.0)
				p["knee_l"] = Vector3(-44.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(8.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-22.0, 22.0, 8.0)
				p["knee_r"] = Vector3(-22.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(44.0, 0.0, 0.0)
			return p

		&"boxing_body_hook_r":
			if is_windup:
				p["pelvis_pos"] = Vector3(0.08, 0.74, 0.02)
				p["pelvis"] = Vector3(0.0, -36.0, 0.0)
				p["waist"] = Vector3(-14.0, -16.0, -14.0)
				p["chest"] = Vector3(-12.0, -16.0, -12.0)
				p["shoulder_r"] = Vector3(34.0, -22.0, 40.0)
				p["elbow_r"] = Vector3(94.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(66.0, -24.0, 18.0)
				p["elbow_l"] = Vector3(132.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.05, 0.76, -0.14)
				p["pelvis"] = Vector3(0.0, 34.0, 4.0)
				p["waist"] = Vector3(-15.0, 24.0, 8.0)
				p["chest"] = Vector3(-14.0, 24.0, 8.0)
				p["neck"] = Vector3(6.0, -32.0, -4.0)
				p["head"] = Vector3(4.0, -34.0, -4.0)
				p["clavicle_r"] = Vector3(3.0, 18.0, 6.0)
				p["shoulder_r"] = Vector3(76.0, 22.0, 12.0)
				p["elbow_r"] = Vector3(46.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(4.0, 30.0, 0.0)
				p["shoulder_l"] = Vector3(66.0, -24.0, 18.0)
				p["elbow_l"] = Vector3(132.0, 0.0, 0.0)
				p["hip_l"] = Vector3(44.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-54.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(12.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-20.0, 22.0, 8.0)
				p["ankle_r"] = Vector3(42.0, 0.0, 0.0)
			return p

		&"boxing_body_hook_l", &"light_body_hook_l":
			# GANCHO AL HÍGADO (LIVER SHOT): cambio de nivel profundo entrando en 45° ascendente bajo el codo rival
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.085, 0.72, 0.015)
				p["pelvis"] = Vector3(0.0, 18.0, 4.0)
				p["waist"] = Vector3(-14.0, 16.0, 16.0)
				p["chest"] = Vector3(-12.0, 16.0, 14.0)
				p["shoulder_l"] = Vector3(26.0, 20.0, -40.0)
				p["elbow_l"] = Vector3(96.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(66.0, 26.0, -18.0)
				p["elbow_r"] = Vector3(134.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.045, 0.78, -0.14)
				p["pelvis"] = Vector3(0.0, -36.0, -4.0)
				p["waist"] = Vector3(-14.0, -24.0, -8.0)
				p["chest"] = Vector3(-13.0, -26.0, -8.0)
				p["neck"] = Vector3(6.0, 34.0, 4.0)
				p["head"] = Vector3(4.0, 36.0, 4.0)
				p["clavicle_l"] = Vector3(3.0, -18.0, -6.0)
				p["shoulder_l"] = Vector3(78.0, -22.0, -12.0)
				p["elbow_l"] = Vector3(46.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(4.0, -30.0, 0.0)
				p["shoulder_r"] = Vector3(66.0, 26.0, -18.0)
				p["elbow_r"] = Vector3(134.0, 0.0, 0.0)
				p["hip_l"] = Vector3(42.0, -16.0, -8.0)
				p["knee_l"] = Vector3(-50.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(12.0, 0.0, 0.0)
			return p

		&"boxing_overhand_r", &"heavy_haymaker_r":
			# VOLEA OVERHAND PROFESIONAL: cabeza sale de la línea central a la izquierda mientras el puño derecho cae en arco de DERECHA a IZQUIERDA
			if is_windup:
				p["pelvis_pos"] = Vector3(0.08, 0.78, 0.06)
				p["pelvis"] = Vector3(0.0, -44.0, -4.0)
				p["waist"] = Vector3(-8.0, -20.0, -12.0)
				p["chest"] = Vector3(-6.0, -22.0, -12.0)
				p["clavicle_r"] = Vector3(2.0, -16.0, 10.0)
				p["shoulder_r"] = Vector3(34.0, -26.0, 52.0)
				p["elbow_r"] = Vector3(76.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(62.0, -10.0, -6.0)
				p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.085, 0.78, -0.17)
				p["pelvis"] = Vector3(0.0, 28.0, 4.0)
				p["waist"] = Vector3(-15.0, 16.0, 10.0)
				p["chest"] = Vector3(-15.0, 18.0, 10.0)
				p["neck"] = Vector3(7.0, -30.0, -6.0)
				p["head"] = Vector3(5.0, -32.0, -6.0)
				p["clavicle_r"] = Vector3(4.0, 12.0, 8.0)
				p["shoulder_r"] = Vector3(94.0, -46.0, 18.0)
				p["elbow_r"] = Vector3(20.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(6.0, 82.0, 0.0)
				p["clavicle_l"] = Vector3(0.0, 8.0, -6.0)
				p["shoulder_l"] = Vector3(60.0, -10.0, -6.0)
				p["elbow_l"] = Vector3(124.0, 0.0, 0.0)
				p["hip_l"] = Vector3(42.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-50.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(8.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-28.0, 26.0, 8.0)
				p["ankle_r"] = Vector3(48.0, 0.0, 0.0)
			return p

		&"boxing_uppercut_r", &"boxing_counter_uppercut_r", &"counter_uppercut_r":
			# UPPERCUT DERECHO: resorte explosivo desde las piernas + giro de cadera, codo compacto a 80° y supinación letal
			if is_windup:
				p["pelvis_pos"] = Vector3(0.07, 0.66, 0.04)
				p["pelvis"] = Vector3(0.0, -34.0, -4.0)
				p["waist"] = Vector3(-18.0, -16.0, -14.0)
				p["chest"] = Vector3(-16.0, -16.0, -12.0)
				p["shoulder_r"] = Vector3(-18.0, 8.0, 10.0)
				p["elbow_r"] = Vector3(92.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(64.0, -24.0, 18.0)
				p["elbow_l"] = Vector3(132.0, 0.0, 0.0)
				p["hip_l"] = Vector3(60.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-82.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(22.0, 0.0, 0.0)
				p["hip_r"] = Vector3(40.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-74.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(36.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.04, 0.90, -0.15)
				p["pelvis"] = Vector3(0.0, 28.0, 3.0)
				p["waist"] = Vector3(2.0, 20.0, 8.0)
				p["chest"] = Vector3(4.0, 22.0, 8.0)
				p["neck"] = Vector3(-2.0, -28.0, -4.0)
				p["head"] = Vector3(-4.0, -32.0, -4.0)
				p["clavicle_r"] = Vector3(4.0, 18.0, 8.0)
				p["shoulder_r"] = Vector3(98.0, 8.0, -4.0)
				p["elbow_r"] = Vector3(44.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(0.0, -76.0, 0.0) # Supinación completa (palma mirando al rostro)
				p["shoulder_l"] = Vector3(64.0, -26.0, 18.0)
				p["elbow_l"] = Vector3(134.0, 0.0, 0.0)
				p["hip_l"] = Vector3(18.0, 6.0, -6.0)
				p["knee_l"] = Vector3(-20.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(2.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-16.0, 18.0, 6.0)
				p["knee_r"] = Vector3(-16.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(32.0, 0.0, 0.0)
			return p

		&"boxing_uppercut_l":
			if is_windup:
				p["pelvis_pos"] = Vector3(-0.07, 0.67, 0.03)
				p["pelvis"] = Vector3(0.0, 18.0, 4.0)
				p["waist"] = Vector3(-16.0, 14.0, 14.0)
				p["chest"] = Vector3(-16.0, 14.0, 12.0)
				p["shoulder_l"] = Vector3(-16.0, -8.0, -10.0)
				p["elbow_l"] = Vector3(92.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(64.0, 26.0, -18.0)
				p["elbow_r"] = Vector3(132.0, 0.0, 0.0)
				p["hip_l"] = Vector3(56.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-78.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(22.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.04, 0.90, -0.15)
				p["pelvis"] = Vector3(0.0, -28.0, -3.0)
				p["waist"] = Vector3(2.0, -20.0, -8.0)
				p["chest"] = Vector3(4.0, -22.0, -8.0)
				p["neck"] = Vector3(-2.0, 28.0, 4.0)
				p["head"] = Vector3(-4.0, 32.0, 4.0)
				p["clavicle_l"] = Vector3(4.0, -18.0, -8.0)
				p["shoulder_l"] = Vector3(98.0, -8.0, 4.0)
				p["elbow_l"] = Vector3(44.0, 0.0, 0.0)
				p["wrist_l"] = Vector3(0.0, 76.0, 0.0)
				p["shoulder_r"] = Vector3(66.0, 26.0, -18.0)
				p["elbow_r"] = Vector3(134.0, 0.0, 0.0)
				p["hip_l"] = Vector3(18.0, -10.0, -6.0)
				p["knee_l"] = Vector3(-20.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(2.0, 0.0, 0.0)
			return p

		&"boxing_spinning_backfist_r":
			# Alias heredado redirigido a Cruzado Derecho de Boxeo (derecha -> izquierda): nunca lanza la mano derecha hacia afuera a la derecha
			return _pose_boxing_attack_key(&"boxing_hook_r", is_windup)

		&"boxing_superman_ko_r":
			# Alias heredado redirigido a Directo Derecho de Entrada de Boxeo (Step-In Power Cross)
			return _pose_boxing_attack_key(&"boxing_cross_r", is_windup)

		&"boxing_gazelle_ko_r":
			# Gazelle Punch / Uppercut Blitz KO (L->L->L->R / Duck->R): resorte profundo ascendente con máximo torque
			if is_windup:
				p["pelvis_pos"] = Vector3(0.07, 0.64, 0.04)
				p["pelvis"] = Vector3(4.0, -34.0, -4.0)
				p["waist"] = Vector3(-20.0, -18.0, -14.0)
				p["chest"] = Vector3(-18.0, -18.0, -12.0)
				p["shoulder_r"] = Vector3(-18.0, -16.0, 16.0)
				p["elbow_r"] = Vector3(94.0, 0.0, 0.0)
				p["hip_l"] = Vector3(64.0, 10.0, -10.0)
				p["knee_l"] = Vector3(-88.0, 0.0, 0.0)
				p["ankle_l"] = Vector3(24.0, 0.0, 0.0)
				p["hip_r"] = Vector3(46.0, -10.0, 10.0)
				p["knee_r"] = Vector3(-82.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(36.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(-0.07, 1.01, -0.20)
				p["pelvis"] = Vector3(-6.0, 32.0, 6.0)
				p["waist"] = Vector3(10.0, 24.0, 12.0)
				p["chest"] = Vector3(12.0, 28.0, 12.0)
				p["neck"] = Vector3(-6.0, -32.0, -6.0)
				p["head"] = Vector3(-8.0, -34.0, -6.0)
				p["clavicle_r"] = Vector3(0.0, 28.0, 18.0)
				p["shoulder_r"] = Vector3(126.0, 16.0, -16.0)
				p["elbow_r"] = Vector3(64.0, 0.0, 0.0)
				p["wrist_r"] = Vector3(0.0, -82.0, 0.0)
				p["shoulder_l"] = Vector3(52.0, 24.0, 24.0)
				p["elbow_l"] = Vector3(128.0, 0.0, 0.0)
				p["hip_l"] = Vector3(16.0, 6.0, -6.0)
				p["knee_l"] = Vector3(-8.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-26.0, 18.0, 6.0)
				p["knee_r"] = Vector3(-12.0, 0.0, 0.0)
				p["ankle_r"] = Vector3(38.0, 0.0, 0.0)
			return p

		&"npc_chest_shove":
			# Empujón callejero realista al pecho con ambas manos
			if is_windup:
				p["pelvis_pos"] = Vector3(0.0, 0.84, 0.08)
				p["waist"] = Vector3(4.0, 0.0, 0.0)
				p["chest"] = Vector3(6.0, 0.0, 0.0)
				p["shoulder_l"] = Vector3(58.0, 22.0, 18.0)
				p["elbow_l"] = Vector3(114.0, 0.0, 0.0)
				p["shoulder_r"] = Vector3(58.0, -22.0, -18.0)
				p["elbow_r"] = Vector3(114.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.0, 0.85, -0.18)
				p["waist"] = Vector3(-16.0, 0.0, 0.0)
				p["chest"] = Vector3(-14.0, 0.0, 0.0)
				p["head"] = Vector3(10.0, 0.0, 0.0)
				p["clavicle_l"] = Vector3(0.0, -18.0, -8.0)
				p["shoulder_l"] = Vector3(94.0, -6.0, 8.0)
				p["elbow_l"] = Vector3(10.0, 0.0, 0.0)
				p["clavicle_r"] = Vector3(0.0, 18.0, 8.0)
				p["shoulder_r"] = Vector3(94.0, 6.0, -8.0)
				p["elbow_r"] = Vector3(10.0, 0.0, 0.0)
				p["hip_l"] = Vector3(40.0, 8.0, -8.0)
				p["knee_l"] = Vector3(-44.0, 0.0, 0.0)
				p["hip_r"] = Vector3(-28.0, -8.0, 8.0)
				p["knee_r"] = Vector3(-16.0, 0.0, 0.0)
			return p

		_:
			if is_windup:
				p["chest"] = Vector3(-8.0, -26.0, -8.0)
				p["shoulder_r"] = Vector3(54.0, -36.0, 46.0)
				p["elbow_r"] = Vector3(66.0, 0.0, 0.0)
			else:
				p["pelvis_pos"] = Vector3(0.0, 0.87, -0.14)
				p["waist"] = Vector3(-10.0, 22.0, 6.0)
				p["chest"] = Vector3(-12.0, 26.0, 8.0)
				p["shoulder_r"] = Vector3(92.0, 34.0, -10.0)
				p["elbow_r"] = Vector3(12.0, 0.0, 0.0)
			return p


func _pose_takedown_flurry(elapsed: float) -> Dictionary:
	# Remate KO rápido, seco y conciso (0.38s total): carga explosiva con mano guía + derechazo/gancho fulminante a la mandíbula
	var step_idx: int = 0 if elapsed < 0.13 else 1
	if step_idx != _takedown_step_idx:
		_takedown_step_idx = step_idx
		_capture_launch_pose()
	var target: Dictionary
	var local_t: float = 0.0
	if step_idx == 0:
		# Fase 0 (0.00-0.13s): carga tensa compacta con paso corto y torsión de cadera preparando el golpe definitivo
		_set_fist_highlight(&"hand_r", true, 2.0)
		target = _pose_boxing_attack_key(&"boxing_overhand_r", true)
		local_t = clampf(elapsed / 0.11, 0.0, 1.0)
	else:
		# Fase 1 (0.13-0.38s): descarga brutal y limpia de golpe KO directo a la mandíbula con giro completo de hombros
		_set_fist_highlight(&"hand_r", true, 2.8)
		target = _pose_boxing_attack_key(&"boxing_cross_r", false)
		target["chest"] = (target.get("chest", Vector3.ZERO) as Vector3) + Vector3(-8.0, 18.0, -6.0)
		target["pelvis"] = (target.get("pelvis", Vector3.ZERO) as Vector3) + Vector3(0.0, 14.0, 0.0)
		local_t = clampf((elapsed - 0.13) / 0.09, 0.0, 1.0)
	var ease_t: float = smoothstep(0.0, 1.0, local_t)
	return _blend_poses(_launch_pose if not _launch_pose.is_empty() else target, target, ease_t)


func _pose_structure_broken() -> Dictionary:
	var sway: float = sin(_time * 6.8) * 10.0
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	match _impact_loss_dir:
		CombatEnums.BalanceLossDirection.LEFT:
			p["pelvis_pos"] = Vector3(-0.18 + sin(_time * 4.0) * 0.04, 0.74, 0.02)
			p["pelvis"] = Vector3(0.0, -12.0, 14.0 + sway * 0.4)
			p["waist"] = Vector3(-10.0, -14.0, 22.0 + sway * 0.5)
			p["chest"] = Vector3(-10.0, -16.0, 24.0 + sway * 0.6)
			p["head"] = Vector3(-12.0, 12.0, -14.0)
			p["shoulder_l"] = Vector3(28.0, -8.0, -22.0)
			p["elbow_l"] = Vector3(54.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(44.0, 16.0, 14.0)
			p["elbow_r"] = Vector3(68.0, 0.0, 0.0)
			p["hip_l"] = Vector3(52.0, 12.0, -18.0)
			p["knee_l"] = Vector3(-78.0, 0.0, 0.0)
			p["hip_r"] = Vector3(18.0, -8.0, 12.0)
			p["knee_r"] = Vector3(-38.0, 0.0, 0.0)
		CombatEnums.BalanceLossDirection.RIGHT:
			p["pelvis_pos"] = Vector3(0.18 + sin(_time * 4.0) * 0.04, 0.74, 0.02)
			p["pelvis"] = Vector3(0.0, 12.0, -14.0 + sway * 0.4)
			p["waist"] = Vector3(-10.0, 14.0, -22.0 + sway * 0.5)
			p["chest"] = Vector3(-10.0, 16.0, -24.0 + sway * 0.6)
			p["head"] = Vector3(-12.0, -12.0, 14.0)
			p["shoulder_r"] = Vector3(28.0, 8.0, 22.0)
			p["elbow_r"] = Vector3(54.0, 0.0, 0.0)
			p["shoulder_l"] = Vector3(44.0, -16.0, -14.0)
			p["elbow_l"] = Vector3(68.0, 0.0, 0.0)
			p["hip_r"] = Vector3(52.0, -12.0, 18.0)
			p["knee_r"] = Vector3(-78.0, 0.0, 0.0)
			p["hip_l"] = Vector3(18.0, 8.0, -12.0)
			p["knee_l"] = Vector3(-38.0, 0.0, 0.0)
		CombatEnums.BalanceLossDirection.FORWARD:
			p["pelvis_pos"] = Vector3(sin(_time * 4.2) * 0.03, 0.74, -0.06)
			p["waist"] = Vector3(-24.0, 0.0, sway * 0.35)
			p["chest"] = Vector3(-20.0, 0.0, sway * 0.45)
			p["neck"] = Vector3(8.0, 0.0, 0.0)
			p["head"] = Vector3(-8.0, sway * 0.6, 0.0)
			p["shoulder_l"] = Vector3(40.0, -26.0, 16.0)
			p["elbow_l"] = Vector3(102.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(40.0, 26.0, -16.0)
			p["elbow_r"] = Vector3(102.0, 0.0, 0.0)
			p["hip_l"] = Vector3(48.0, 8.0, -10.0)
			p["knee_l"] = Vector3(-74.0, 0.0, 0.0)
			p["hip_r"] = Vector3(42.0, -8.0, 10.0)
			p["knee_r"] = Vector3(-68.0, 0.0, 0.0)
		_:
			# Tambaleo crítico realista ("rocked"): rodillas flojas, hombros caídos y cabeza colgando expuesta (sin doblarse hacia atrás fuera de alcance)
			p["pelvis_pos"] = Vector3(sin(_time * 3.8) * 0.04, 0.77, 0.03)
			p["pelvis"] = Vector3(-4.0, sway * 0.45, sway * 0.35)
			p["waist"] = Vector3(-6.0, 0.0, sway * 0.45)
			p["chest"] = Vector3(-8.0, 0.0, sway * 0.55)
			p["neck"] = Vector3(6.0, sway * 0.45, 0.0)
			p["head"] = Vector3(8.0, sway * 0.85, 0.0)
			p["shoulder_l"] = Vector3(26.0, -8.0, -18.0)
			p["elbow_l"] = Vector3(54.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(26.0, 8.0, 18.0)
			p["elbow_r"] = Vector3(54.0, 0.0, 0.0)
			p["hip_l"] = Vector3(38.0, 8.0, -10.0)
			p["knee_l"] = Vector3(-60.0, 0.0, 0.0)
			p["hip_r"] = Vector3(24.0, -8.0, 10.0)
			p["knee_r"] = Vector3(-54.0, 0.0, 0.0)
	return p


## Stun realista estilo Euphoria / GTA 6 en 3 fases físicas dinámicas:
## 1) Latigazo inmediato de cabeza/cuello según el ángulo del golpe (0..0.14s).
## 2) Transferencia pesada al torso, encogimiento abdominal si fue al cuerpo y pasos desesperados de recuperación.
## 3) Reflejo de apoyo contra pared cercana (wall-catch) y recuperación vestibular buscando de nuevo al atacante.
## Aturdimiento sin poses direccionales: esta función solo describe la INTENCIÓN muscular (guardia que se afloja,
## rodillas que ceden, protegerse el abdomen). Hacia dónde se va el cuerpo lo deciden el impulso real y los pasos.
func _pose_hit_stun_grounded(move_ratio: float = 0.0) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(move_ratio)
	var mag: float = clampf(_impact_stun_bias.z, 0.45, 2.2)
	var unbal: float = clampf(1.0 - _impact_balance_ratio, 0.0, 1.0)
	var severity: float = clampf(mag * 0.55 + unbal * 0.55, 0.30, 1.45)
	var slack: float = clampf(1.0 - _dynamics.tone, 0.0, 1.0)
	var onset: float = smoothstep(0.0, 0.14, _stun_elapsed)

	# Rodillas y cadera pierden sostén en proporción al tono perdido
	var pp: Vector3 = p["pelvis_pos"] as Vector3
	p["pelvis_pos"] = Vector3(pp.x, pp.y - (0.030 * severity + 0.105 * slack) * onset, pp.z)
	# La guardia se cae: brazos más bajos y abiertos cuanto menos tono queda
	var drop: float = clampf(slack * 1.05, 0.0, 0.85) * onset
	p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(26.0, -6.0, -15.0), drop)
	p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(58.0, 0.0, 0.0), drop)
	p["shoulder_r"] = (p["shoulder_r"] as Vector3).lerp(Vector3(24.0, 6.0, 15.0), drop)
	p["elbow_r"] = (p["elbow_r"] as Vector3).lerp(Vector3(62.0, 0.0, 0.0), drop)
	p["neck"] = (p["neck"] as Vector3) + Vector3(-7.0 * slack, 0.0, 0.0)

	if _impact_hit_zone == CombatEnums.HitZone.BODY:
		# Reflejo tras el golpe al cuerpo: llega un instante después (~0.05 s), encoge el abdomen y baja los codos a las costillas
		var curl: float = smoothstep(0.03, 0.17, _stun_elapsed) * clampf(severity, 0.35, 1.2)
		p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(0.0, -0.045 * curl, 0.035 * curl)
		p["waist"] = (p["waist"] as Vector3) + Vector3(-24.0 * curl, 0.0, 0.0)
		p["chest"] = (p["chest"] as Vector3) + Vector3(-17.0 * curl, 0.0, 0.0)
		var cover: float = clampf(curl * 0.75, 0.0, 0.8)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(34.0, 14.0, 2.0), cover)
		p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(104.0, 0.0, 0.0), cover)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3).lerp(Vector3(34.0, -14.0, -2.0), cover)
		p["elbow_r"] = (p["elbow_r"] as Vector3).lerp(Vector3(104.0, 0.0, 0.0), cover)

	# REFLEJO EUPHORIA WALL-CATCH: si pierde el equilibrio cerca de un muro, extiende el brazo cercano para apoyarse
	if _env_wall_l > 0.34:
		var wl: float = clampf((_env_wall_l - 0.34) / 0.55, 0.0, 1.0)
		p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(44.0, 12.0, -24.0), wl * 0.80)
		p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(42.0, 0.0, 0.0), wl * 0.80)
		p["wrist_l"] = (p["wrist_l"] as Vector3).lerp(Vector3(-42.0, 0.0, 0.0), wl * 0.80)
	elif _env_wall_r > 0.34 and not _has_weapon:
		var wr: float = clampf((_env_wall_r - 0.34) / 0.55, 0.0, 1.0)
		p["shoulder_r"] = (p["shoulder_r"] as Vector3).lerp(Vector3(44.0, -12.0, 24.0), wr * 0.80)
		p["elbow_r"] = (p["elbow_r"] as Vector3).lerp(Vector3(42.0, 0.0, 0.0), wr * 0.80)
		p["wrist_r"] = (p["wrist_r"] as Vector3).lerp(Vector3(-42.0, 0.0, 0.0), wr * 0.80)

	return p


func _pose_wall_slammed() -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	p["pelvis_pos"] = Vector3(0.0, 0.76, 0.03)
	p["waist"] = Vector3(7.0, 0.0, 0.0)
	p["chest"] = Vector3(9.0, 0.0, 0.0)
	p["neck"] = Vector3(-14.0, 0.0, 0.0)
	p["head"] = Vector3(-18.0, 0.0, 0.0)
	p["shoulder_l"] = Vector3(20.0, -24.0, -56.0)
	p["elbow_l"] = Vector3(24.0, 0.0, 0.0)
	p["shoulder_r"] = Vector3(20.0, 24.0, 56.0)
	p["elbow_r"] = Vector3(24.0, 0.0, 0.0)
	p["hip_l"] = Vector3(44.0, 8.0, -10.0)
	p["knee_l"] = Vector3(-68.0, 0.0, 0.0)
	p["ankle_l"] = Vector3(24.0, 0.0, 0.0)
	p["hip_r"] = Vector3(40.0, -8.0, 10.0)
	p["knee_r"] = Vector3(-64.0, 0.0, 0.0)
	p["ankle_r"] = Vector3(24.0, 0.0, 0.0)
	return p


func _pose_staggered_victim() -> Dictionary:
	var p: Dictionary = _pose_hit_stun_grounded()
	var shake: float = sin(_time * 24.0) * 14.0
	p["chest"] = Vector3(18.0, shake, -shake * 0.5)
	p["head"] = Vector3(24.0, shake * 1.3, 0.0)
	return p


## Caída direccional en 4 sentidos al perder completamente el Equilibrio (`KNOCKED_DOWN`),
## seguida de una secuencia biomecánica realista de 5 fases para levantarse con peso real:
## 0) Impacto y reposo jadeante en el suelo -> 1) Giro sobre cadera y apoyo de palmas ->
## 2) Media rodilla / trípode plantando pie adelantado -> 3) Empuje pesado desde cuclillas ->
## 4) Llegada de pie inestable lista para reincorporar la guardia.
func _pose_knocked_down(_elapsed: float) -> Dictionary:
	var floor_p: Dictionary = _pose_knocked_down_floor_rest()
	var rise_u: float = _get_knockdown_rise_progress()
	if rise_u <= 0.001:
		return floor_p

	var side: float = _getup_plant_side
	var p_palms: Dictionary = _pose_getup_roll_and_palms(side)
	var p_kneel: Dictionary = _pose_getup_half_kneel(side)
	var p_push: Dictionary = _pose_getup_heavy_crouch_push(side)
	var p_arrive: Dictionary = _pose_getup_standing_arrival(side)

	if rise_u < 0.28:
		var u1: float = smoothstep(0.0, 1.0, rise_u / 0.28)
		return _blend_poses_organic(floor_p, p_palms, u1)
	elif rise_u < 0.58:
		var u2: float = smoothstep(0.0, 1.0, (rise_u - 0.28) / 0.30)
		return _blend_poses_organic(p_palms, p_kneel, u2)
	elif rise_u < 0.84:
		var u3: float = smoothstep(0.0, 1.0, (rise_u - 0.58) / 0.26)
		return _blend_poses_organic(p_kneel, p_push, u3)
	else:
		var u4: float = smoothstep(0.0, 1.0, (rise_u - 0.84) / 0.16)
		return _blend_poses_organic(p_push, p_arrive, u4)


func _pose_knocked_down_floor_rest() -> Dictionary:
	var p: Dictionary = _pose_ko_floor()
	var groan: float = sin(_time * 4.4 + _persona_seed)
	match _impact_loss_dir:
		CombatEnums.BalanceLossDirection.LEFT:
			p["pelvis_pos"] = Vector3(-0.30, 0.19, 0.05)
			p["pelvis"] = Vector3(14.0, -16.0, 84.0)
			p["waist"] = Vector3(-12.0 + groan * 2.5, 0.0, 8.0)
			p["chest"] = Vector3(-10.0 + groan * 3.0, 12.0, 8.0)
			p["head"] = Vector3(-8.0, 20.0 + groan * 4.0, -18.0)
			p["shoulder_l"] = Vector3(38.0, 14.0, -52.0)
			p["elbow_l"] = Vector3(64.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(54.0, -28.0, 22.0)
			p["elbow_r"] = Vector3(84.0, 0.0, 0.0)
			p["hip_l"] = Vector3(44.0, 0.0, -10.0)
			p["knee_l"] = Vector3(-76.0, 0.0, 0.0)
			p["hip_r"] = Vector3(58.0, 0.0, 14.0)
			p["knee_r"] = Vector3(-88.0, 0.0, 0.0)
		CombatEnums.BalanceLossDirection.RIGHT:
			p["pelvis_pos"] = Vector3(0.30, 0.19, 0.05)
			p["pelvis"] = Vector3(14.0, 16.0, -84.0)
			p["waist"] = Vector3(-12.0 + groan * 2.5, 0.0, -8.0)
			p["chest"] = Vector3(-10.0 + groan * 3.0, -12.0, -8.0)
			p["head"] = Vector3(-8.0, -20.0 - groan * 4.0, 18.0)
			p["shoulder_r"] = Vector3(38.0, -14.0, 52.0)
			p["elbow_r"] = Vector3(64.0, 0.0, 0.0)
			p["shoulder_l"] = Vector3(54.0, 28.0, -22.0)
			p["elbow_l"] = Vector3(84.0, 0.0, 0.0)
			p["hip_r"] = Vector3(44.0, 0.0, 10.0)
			p["knee_r"] = Vector3(-76.0, 0.0, 0.0)
			p["hip_l"] = Vector3(58.0, 0.0, -14.0)
			p["knee_l"] = Vector3(-88.0, 0.0, 0.0)
		CombatEnums.BalanceLossDirection.FORWARD:
			p["pelvis_pos"] = Vector3(0.0, 0.36, -0.14)
			p["pelvis"] = Vector3(-28.0, 0.0, 0.0)
			p["waist"] = Vector3(-34.0 + groan * 2.5, 0.0, 0.0)
			p["chest"] = Vector3(-28.0 + groan * 3.0, 0.0, 0.0)
			p["neck"] = Vector3(-16.0, 0.0, 0.0)
			p["head"] = Vector3(-18.0, groan * 5.0, 0.0)
			p["shoulder_l"] = Vector3(72.0, -8.0, -14.0)
			p["elbow_l"] = Vector3(42.0, 0.0, 0.0)
			p["wrist_l"] = Vector3(-42.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(72.0, 8.0, 14.0)
			p["elbow_r"] = Vector3(42.0, 0.0, 0.0)
			p["wrist_r"] = Vector3(-42.0, 0.0, 0.0)
			p["hip_l"] = Vector3(68.0, 6.0, -12.0)
			p["knee_l"] = Vector3(-118.0, 0.0, 0.0)
			p["hip_r"] = Vector3(64.0, -6.0, 12.0)
			p["knee_r"] = Vector3(-114.0, 0.0, 0.0)
		_:
			p["waist"] = Vector3(-4.0 + groan * 2.0, 0.0, 3.0)
			p["chest"] = Vector3(-16.0 + groan * 3.0, 0.0, 3.0)
			p["head"] = Vector3(-22.0, groan * 6.0, 4.0)
			p["shoulder_l"] = Vector3(42.0, 12.0, -28.0)
			p["elbow_l"] = Vector3(68.0, 0.0, 0.0)
			p["shoulder_r"] = Vector3(42.0, -12.0, 28.0)
			p["elbow_r"] = Vector3(68.0, 0.0, 0.0)
			p["hip_l"] = Vector3(38.0, 0.0, -12.0)
			p["knee_l"] = Vector3(-68.0, 0.0, 0.0)
			p["hip_r"] = Vector3(28.0, 0.0, 14.0)
			p["knee_r"] = Vector3(-54.0, 0.0, 0.0)
	return p


## Fase 1 del levantamiento: gira hacia la cadera, recoge rodillas y apoya ambas palmas en el suelo.
func _pose_getup_roll_and_palms(side: float) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	p["pelvis_pos"] = Vector3(side * 0.09, 0.34, 0.04)
	p["pelvis"] = Vector3(-28.0, side * 14.0, side * 14.0)
	p["waist"] = Vector3(-26.0, -side * 10.0, -side * 8.0)
	p["chest"] = Vector3(-20.0, -side * 8.0, -side * 6.0)
	p["neck"] = Vector3(14.0, 0.0, 0.0)
	p["head"] = Vector3(18.0, -side * 8.0, 0.0)
	p["clavicle_l"] = Vector3(4.0, 0.0, -4.0)
	p["clavicle_r"] = Vector3(4.0, 0.0, 4.0)
	if side >= 0.0:
		p["shoulder_l"] = Vector3(68.0, -6.0, -14.0)
		p["elbow_l"] = Vector3(22.0, 0.0, 0.0)
		p["wrist_l"] = Vector3(-50.0, 0.0, 0.0)
		p["shoulder_r"] = Vector3(58.0, 8.0, 18.0)
		p["elbow_r"] = Vector3(46.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-44.0, 0.0, 0.0)
	else:
		p["shoulder_r"] = Vector3(68.0, 6.0, 14.0)
		p["elbow_r"] = Vector3(22.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-50.0, 0.0, 0.0)
		p["shoulder_l"] = Vector3(58.0, -8.0, -18.0)
		p["elbow_l"] = Vector3(46.0, 0.0, 0.0)
		p["wrist_l"] = Vector3(-44.0, 0.0, 0.0)
	p["hip_l"] = Vector3(72.0, 6.0, -12.0)
	p["knee_l"] = Vector3(-118.0, 0.0, 0.0)
	p["ankle_l"] = Vector3(-24.0, 0.0, 0.0)
	p["hip_r"] = Vector3(64.0, -6.0, 12.0)
	p["knee_r"] = Vector3(-114.0, 0.0, 0.0)
	p["ankle_r"] = Vector3(-24.0, 0.0, 0.0)
	return p


## Fase 2: planta firmemente un pie adelante (media rodilla) y apoya una mano en el muslo mientras la otra despega del suelo.
func _pose_getup_half_kneel(side: float) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	p["pelvis_pos"] = Vector3(side * 0.04, 0.54, -0.02)
	p["pelvis"] = Vector3(-14.0, -side * 8.0, side * 5.0)
	p["waist"] = Vector3(-24.0, side * 6.0, -side * 4.0)
	p["chest"] = Vector3(-18.0, side * 5.0, -side * 3.0)
	p["neck"] = Vector3(14.0, 0.0, 0.0)
	p["head"] = Vector3(20.0, 0.0, 0.0)
	p["clavicle_l"] = Vector3(2.0, 0.0, -3.0)
	p["clavicle_r"] = Vector3(2.0, 0.0, 3.0)
	if side >= 0.0:
		# Pie derecho plantado adelante + mano derecha apoyada en el muslo; brazo izq empuja desde el suelo
		p["hip_r"] = Vector3(92.0, -6.0, 10.0)
		p["knee_r"] = Vector3(-102.0, 0.0, 0.0)
		p["ankle_r"] = Vector3(20.0, 0.0, 0.0)
		p["hip_l"] = Vector3(24.0, 6.0, -10.0)
		p["knee_l"] = Vector3(-104.0, 0.0, 0.0)
		p["ankle_l"] = Vector3(-22.0, 0.0, 0.0)
		p["shoulder_r"] = Vector3(44.0, 4.0, 12.0)
		p["elbow_r"] = Vector3(58.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-24.0, 0.0, 0.0)
		p["shoulder_l"] = Vector3(52.0, -6.0, -16.0)
		p["elbow_l"] = Vector3(18.0, 0.0, 0.0)
		p["wrist_l"] = Vector3(-42.0, 0.0, 0.0)
	else:
		# Pie izquierdo plantado adelante + mano izquierda apoyada en el muslo; brazo der empuja desde el suelo
		p["hip_l"] = Vector3(92.0, 6.0, -10.0)
		p["knee_l"] = Vector3(-102.0, 0.0, 0.0)
		p["ankle_l"] = Vector3(20.0, 0.0, 0.0)
		p["hip_r"] = Vector3(24.0, -6.0, 10.0)
		p["knee_r"] = Vector3(-104.0, 0.0, 0.0)
		p["ankle_r"] = Vector3(-22.0, 0.0, 0.0)
		p["shoulder_l"] = Vector3(44.0, -4.0, -12.0)
		p["elbow_l"] = Vector3(58.0, 0.0, 0.0)
		p["wrist_l"] = Vector3(-24.0, 0.0, 0.0)
		p["shoulder_r"] = Vector3(52.0, 6.0, 16.0)
		p["elbow_r"] = Vector3(18.0, 0.0, 0.0)
		p["wrist_r"] = Vector3(-42.0, 0.0, 0.0)
	return p


## Fase 3: empuje pesado desde cuclillas profundas con ambos pies plantados y balanceo real de peso.
func _pose_getup_heavy_crouch_push(side: float) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	var sway: float = sin(_time * 6.5) * 3.5
	p["pelvis_pos"] = Vector3(side * 0.025, 0.72, -0.01)
	p["pelvis"] = Vector3(-9.0, -side * 5.0, sway * 0.5)
	p["waist"] = Vector3(-18.0, side * 4.0, -sway * 0.4)
	p["chest"] = Vector3(-14.0, side * 3.0, -sway * 0.3)
	p["neck"] = Vector3(10.0, 0.0, 0.0)
	p["head"] = Vector3(14.0, 0.0, 0.0)
	p["shoulder_l"] = Vector3(26.0, -4.0, -14.0)
	p["elbow_l"] = Vector3(68.0, 0.0, 0.0)
	p["wrist_l"] = Vector3(-8.0, 0.0, 0.0)
	p["shoulder_r"] = Vector3(24.0, 4.0, 14.0)
	p["elbow_r"] = Vector3(66.0, 0.0, 0.0)
	p["wrist_r"] = Vector3(-8.0, 0.0, 0.0)
	p["hip_l"] = Vector3(52.0 if side < 0.0 else 42.0, 6.0, -9.0)
	p["knee_l"] = Vector3(-76.0 if side < 0.0 else -66.0, 0.0, 0.0)
	p["ankle_l"] = Vector3(20.0, 0.0, 0.0)
	p["hip_r"] = Vector3(52.0 if side >= 0.0 else 42.0, -6.0, 9.0)
	p["knee_r"] = Vector3(-76.0 if side >= 0.0 else -66.0, 0.0, 0.0)
	p["ankle_r"] = Vector3(20.0, 0.0, 0.0)
	return p


## Fase 4: llega a posición erguida aún levemente encorvado y con manos bajas, justo antes de reincorporar la guardia.
func _pose_getup_standing_arrival(side: float) -> Dictionary:
	var p: Dictionary = _pose_real_boxer_stance(0.0)
	p["pelvis_pos"] = Vector3(0.0, 0.85, 0.01)
	p["pelvis"] = Vector3(-4.0, -side * 4.0, 0.0)
	p["waist"] = Vector3(-10.0, 2.0, 0.0)
	p["chest"] = Vector3(-8.0, 2.0, 0.0)
	p["neck"] = Vector3(5.0, 0.0, 0.0)
	p["head"] = Vector3(6.0, side * 5.0, 0.0)
	p["shoulder_l"] = Vector3(36.0, -6.0, -12.0)
	p["elbow_l"] = Vector3(84.0, 0.0, 0.0)
	p["shoulder_r"] = Vector3(34.0, 6.0, 12.0)
	p["elbow_r"] = Vector3(82.0, 0.0, 0.0)
	p["hip_l"] = Vector3(26.0, 6.0, -7.0)
	p["knee_l"] = Vector3(-34.0, 0.0, 0.0)
	p["ankle_l"] = Vector3(10.0, 0.0, 0.0)
	p["hip_r"] = Vector3(20.0, -6.0, 7.0)
	p["knee_r"] = Vector3(-30.0, 0.0, 0.0)
	p["ankle_r"] = Vector3(10.0, 0.0, 0.0)
	return p


## Overlay visible de reincorporación tras levantarse del suelo (~0.6-1.2s):
## respira hondo, sacude levemente la cabeza para despejar el aturdimiento, asienta el peso en los pies
## y vuelve a subir los puños en arco deliberado hacia la guardia de combate.
## Overlay de entrada táctica haciendo slips (Peek-a-Boo): cabeza y hombros esquivan izquierda/derecha
## con guardia alta cerrada mientras las piernas caminan/avanzan de forma realista y plantada en el suelo.
func _apply_slip_approach_overlay(p: Dictionary) -> void:
	var w: float = clampf(_slip_approach_weight, 0.0, 1.0)
	var sw: float = _slip_approach_wave
	var bob: float = absf(sw)
	p["pelvis_pos"] = (p["pelvis_pos"] as Vector3) + Vector3(sw * 0.14 * w, (-0.16 - bob * 0.08) * w, -0.045 * w)
	p["pelvis"] = (p["pelvis"] as Vector3) + Vector3(-8.5 * w, -sw * 16.0 * w, -sw * 11.0 * w)
	p["waist"] = (p["waist"] as Vector3) + Vector3((-22.0 - bob * 10.0) * w, sw * 22.0 * w, -sw * 28.0 * w)
	p["chest"] = (p["chest"] as Vector3) + Vector3((-18.0 - bob * 8.0) * w, sw * 24.0 * w, -sw * 30.0 * w)
	p["neck"] = (p["neck"] as Vector3) + Vector3(16.0 * w, -sw * 18.0 * w, sw * 20.0 * w)
	p["head"] = (p["head"] as Vector3) + Vector3(16.0 * w, -sw * 18.0 * w, sw * 20.0 * w)
	p["hip_l"] = (p["hip_l"] as Vector3) + Vector3(22.0 * w, 0.0, -4.0 * w)
	p["knee_l"] = (p["knee_l"] as Vector3) + Vector3((-34.0 - bob * 12.0) * w, 0.0, 0.0)
	p["hip_r"] = (p["hip_r"] as Vector3) + Vector3(22.0 * w, 0.0, 4.0 * w)
	p["knee_r"] = (p["knee_r"] as Vector3) + Vector3((-34.0 - bob * 12.0) * w, 0.0, 0.0)
	# Guardia alta cerrada tipo Peek-a-Boo pegada a los pómulos durante el acercamiento con slips
	p["clavicle_l"] = (p["clavicle_l"] as Vector3).lerp(Vector3(3.0, -6.0, -6.0), w * 0.85)
	p["shoulder_l"] = (p["shoulder_l"] as Vector3).lerp(Vector3(70.0 + bob * 4.0, -8.0, -5.0), w * 0.88)
	p["elbow_l"] = (p["elbow_l"] as Vector3).lerp(Vector3(122.0, 0.0, 0.0), w * 0.88)
	p["clavicle_r"] = (p["clavicle_r"] as Vector3).lerp(Vector3(3.0, 6.0, 6.0), w * 0.85)
	p["shoulder_r"] = (p["shoulder_r"] as Vector3).lerp(Vector3(70.0 + bob * 4.0, 8.0, 5.0), w * 0.88)
	p["elbow_r"] = (p["elbow_r"] as Vector3).lerp(Vector3(124.0, 0.0, 0.0), w * 0.88)


func _apply_standup_recompose_overlay(p: Dictionary) -> void:
	var u: float = clampf(_standup_recompose_elapsed / maxf(0.15, _standup_recompose_duration), 0.0, 1.0)
	var fade_out: float = 1.0 - smoothstep(0.0, 1.0, u)
	if fade_out <= 0.01:
		return

	# Respiración profunda al recuperar el aliento + sacudida sutil de cabeza en la primera mitad
	var breath_arc: float = sin(u * PI)
	var head_shake: float = sin(u * PI * 3.0) * 13.5 * clampf(1.0 - u * 1.25, 0.0, 1.0)

	p["pelvis_pos"] = (p.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3) + Vector3(0.0, -0.048 * fade_out, 0.018 * fade_out)
	p["waist"] = (p.get("waist", Vector3.ZERO) as Vector3) + Vector3(-9.5 * fade_out + 2.5 * breath_arc, 0.0, 0.0)
	p["chest"] = (p.get("chest", Vector3.ZERO) as Vector3) + Vector3(-7.5 * fade_out + 3.5 * breath_arc, 0.0, 0.0)
	p["clavicle_l"] = (p.get("clavicle_l", Vector3.ZERO) as Vector3) + Vector3(0.0, 0.0, -4.5 * breath_arc)
	p["clavicle_r"] = (p.get("clavicle_r", Vector3.ZERO) as Vector3) + Vector3(0.0, 0.0, 4.5 * breath_arc)
	p["neck"] = (p.get("neck", Vector3.ZERO) as Vector3) + Vector3(4.0 * fade_out, head_shake * 0.40, 0.0)
	p["head"] = (p.get("head", Vector3.ZERO) as Vector3) + Vector3(5.0 * fade_out - 3.0 * breath_arc, head_shake * 0.60, -head_shake * 0.18)

	# Los brazos empiezan abajo cerca del plexo/costillas y suben gradualmente en arco hacia la guardia
	var arm_lower_w: float = 1.0 - smoothstep(0.18, 0.88, u)
	if arm_lower_w > 0.01:
		var low_sh_l: Vector3 = Vector3(32.0, -6.0, -13.0)
		var low_el_l: Vector3 = Vector3(78.0, 0.0, 0.0)
		var low_sh_r: Vector3 = Vector3(30.0, 6.0, 13.0)
		var low_el_r: Vector3 = Vector3(76.0, 0.0, 0.0)
		p["shoulder_l"] = (p.get("shoulder_l", Vector3.ZERO) as Vector3).lerp(low_sh_l, arm_lower_w * 0.85)
		p["elbow_l"] = (p.get("elbow_l", Vector3.ZERO) as Vector3).lerp(low_el_l, arm_lower_w * 0.80)
		p["shoulder_r"] = (p.get("shoulder_r", Vector3.ZERO) as Vector3).lerp(low_sh_r, arm_lower_w * 0.85)
		p["elbow_r"] = (p.get("elbow_r", Vector3.ZERO) as Vector3).lerp(low_el_r, arm_lower_w * 0.80)

	# Rodillas ligeramente más cargadas asentando el equilibrio en las botas
	p["hip_l"] = (p.get("hip_l", Vector3.ZERO) as Vector3) + Vector3(8.0 * fade_out, 0.0, -2.0 * fade_out)
	p["knee_l"] = (p.get("knee_l", Vector3.ZERO) as Vector3) + Vector3(-12.0 * fade_out, 0.0, 0.0)
	p["hip_r"] = (p.get("hip_r", Vector3.ZERO) as Vector3) + Vector3(7.0 * fade_out, 0.0, 2.0 * fade_out)
	p["knee_r"] = (p.get("knee_r", Vector3.ZERO) as Vector3) + Vector3(-11.0 * fade_out, 0.0, 0.0)


func _pose_ko_floor() -> Dictionary:
	return {
		"pelvis_pos": Vector3(0.0, 0.13, 0.24),
		"pelvis": Vector3(89.0, 0.0, 5.0),
		"waist": Vector3(-2.0, 0.0, 3.0),
		"chest": Vector3(-2.0, 0.0, 4.0),
		"neck": Vector3(-4.0, 14.0, 0.0),
		"head": Vector3(-6.0, 22.0, 8.0),
		"clavicle_l": Vector3(-4.0, 0.0, 4.0),
		"shoulder_l": Vector3(-12.0, -14.0, -46.0),
		"elbow_l": Vector3(18.0, 0.0, 0.0),
		"wrist_l": Vector3(0.0, -12.0, 0.0),
		"clavicle_r": Vector3(-4.0, 0.0, -4.0),
		"shoulder_r": Vector3(-10.0, 16.0, 52.0),
		"elbow_r": Vector3(22.0, 0.0, 0.0),
		"wrist_r": Vector3(0.0, 14.0, 0.0),
		"hip_l": Vector3(-4.0, 8.0, -13.0),
		"knee_l": Vector3(-10.0, 0.0, 0.0),
		"ankle_l": Vector3(-14.0, 0.0, 0.0),
		"hip_r": Vector3(-6.0, -10.0, 16.0),
		"knee_r": Vector3(-8.0, 0.0, 0.0),
		"ankle_r": Vector3(-16.0, 0.0, 0.0),
	}


func _begin_state_crossfade(duration: float) -> void:
	if not _built or pelvis == null:
		return
	var snap: Dictionary = {"pelvis_pos": pelvis.position}
	for key_var: Variant in _springs.keys():
		var key: StringName = key_var as StringName
		var entry: Dictionary = _springs[key] as Dictionary
		var node: Node3D = entry["node"] as Node3D
		if node != null:
			snap[String(key)] = Vector3(
				rad_to_deg(node.rotation.x),
				rad_to_deg(node.rotation.y),
				rad_to_deg(node.rotation.z)
			)
	_state_blend_from = snap
	_state_blend_elapsed = 0.0
	_state_blend_duration = maxf(0.04, duration)


## Mezcla biomecánica orgánica entre estados: pelvis/piernas guían la transición y torso/brazos siguen con fluidez.
func _blend_poses_organic(pose_a: Dictionary, pose_b: Dictionary, raw_u: float) -> Dictionary:
	var u: float = clampf(raw_u, 0.0, 1.0)
	if u <= 0.001:
		return pose_a
	if u >= 0.999:
		return pose_b
	var w_core: float = smoothstep(0.0, 0.85, u)
	var w_torso: float = smoothstep(0.06, 0.94, u)
	var w_limbs: float = smoothstep(0.10, 1.0, u)
	var out: Dictionary = {}
	var pos_a: Vector3 = pose_a.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3
	var pos_b: Vector3 = pose_b.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3
	out["pelvis_pos"] = pos_a.lerp(pos_b, w_core)
	for k: String in ["pelvis", "hip_l", "knee_l", "ankle_l", "hip_r", "knee_r", "ankle_r"]:
		out[k] = (pose_a.get(k, Vector3.ZERO) as Vector3).lerp(pose_b.get(k, Vector3.ZERO) as Vector3, w_core)
	for k: String in ["waist", "chest", "neck", "head"]:
		out[k] = (pose_a.get(k, Vector3.ZERO) as Vector3).lerp(pose_b.get(k, Vector3.ZERO) as Vector3, w_torso)
	for k: String in ["clavicle_l", "shoulder_l", "elbow_l", "wrist_l", "clavicle_r", "shoulder_r", "elbow_r", "wrist_r"]:
		out[k] = (pose_a.get(k, Vector3.ZERO) as Vector3).lerp(pose_b.get(k, Vector3.ZERO) as Vector3, w_limbs)
	return out


## Overlay de desvío de antebrazo al ejecutar un Parry Perfecto (visible en jugador y en Jefes).
func _apply_parry_deflection_overlay(p: Dictionary) -> void:
	var env: float = sin(clampf(_parry_snap_timer / 0.24, 0.0, 1.0) * PI)
	if env <= 0.01:
		return
	var sgn: float = _parry_snap_side
	var sh_k: String = "shoulder_l" if sgn > 0.0 else "shoulder_r"
	var el_k: String = "elbow_l" if sgn > 0.0 else "elbow_r"
	var cl_k: String = "clavicle_l" if sgn > 0.0 else "clavicle_r"
	p["waist"] = (p.get("waist", Vector3.ZERO) as Vector3) + Vector3(-4.0 * env, -sgn * 14.0 * env, -sgn * 6.0 * env)
	p["chest"] = (p.get("chest", Vector3.ZERO) as Vector3) + Vector3(-5.0 * env, -sgn * 18.0 * env, -sgn * 7.0 * env)
	p[cl_k] = (p.get(cl_k, Vector3.ZERO) as Vector3) + Vector3(0.0, sgn * 16.0 * env, -sgn * 8.0 * env)
	p[sh_k] = (p.get(sh_k, Vector3.ZERO) as Vector3).lerp(Vector3(82.0, sgn * 36.0, sgn * 24.0), env * 0.85)
	p[el_k] = (p.get(el_k, Vector3.ZERO) as Vector3).lerp(Vector3(64.0, 0.0, 0.0), env * 0.85)


## Mirada viva hacia el rival durante el combate, esquives, juego de pies y al levantarse del suelo.
func _apply_head_look_at_overlay(p: Dictionary) -> void:
	if _combat_state in [CombatEnums.CombatState.DEAD, CombatEnums.CombatState.STUNNED]:
		return
	var scale_w: float = 0.45 if _combat_state in [CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.COUNTERING] else 1.0
	if _combat_state == CombatEnums.CombatState.KNOCKED_DOWN:
		var ru_look: float = _get_knockdown_rise_progress()
		if ru_look < 0.30:
			return
		scale_w = clampf((ru_look - 0.30) / 0.50, 0.0, 0.72)
	if absf(_look_cur_yaw_deg) < 0.25 and absf(_look_cur_pitch_deg) < 0.25:
		return
	p["neck"] = (p.get("neck", Vector3.ZERO) as Vector3) + Vector3(_look_cur_pitch_deg * 0.42 * scale_w, _look_cur_yaw_deg * 0.42 * scale_w, 0.0)
	p["head"] = (p.get("head", Vector3.ZERO) as Vector3) + Vector3(_look_cur_pitch_deg * 0.58 * scale_w, _look_cur_yaw_deg * 0.58 * scale_w, 0.0)


func _capture_launch_pose() -> void:
	if not _built or pelvis == null:
		return
	var snap: Dictionary = {"pelvis_pos": pelvis.position}
	for key_var: Variant in _springs.keys():
		var key: StringName = key_var as StringName
		var entry: Dictionary = _springs[key] as Dictionary
		var node: Node3D = entry["node"] as Node3D
		if node != null:
			snap[String(key)] = Vector3(
				rad_to_deg(node.rotation.x),
				rad_to_deg(node.rotation.y),
				rad_to_deg(node.rotation.z)
			)
	_launch_pose = snap


func _blend_poses(pose_a: Dictionary, pose_b: Dictionary, weight: float) -> Dictionary:
	var w: float = clampf(weight, 0.0, 1.0)
	if w <= 0.001:
		return pose_a
	if w >= 0.999:
		return pose_b
	var out: Dictionary = {}
	var pos_a: Vector3 = pose_a.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3
	var pos_b: Vector3 = pose_b.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3
	out["pelvis_pos"] = pos_a.lerp(pos_b, w)
	for key_var: Variant in _springs.keys():
		var k: String = String(key_var)
		var va: Vector3 = pose_a.get(k, Vector3.ZERO) as Vector3
		var vb: Vector3 = pose_b.get(k, Vector3.ZERO) as Vector3
		out[k] = va.lerp(vb, w)
	return out


func _inject_punch_snap_impulse(attack_data: AttackData) -> void:
	if attack_data.hitbox_socket == &"knee_r" or attack_data.hitbox_socket == &"foot_r" or attack_data.hitbox_socket == &"foot_l":
		var leg_power: float = lerpf(0.45, 1.0, clampf(float(_part_integrity.get(CombatEnums.BodyPart.LEGS, 1.0)) / 0.72, 0.0, 1.0))
		var kick_snap: float = (7.8 if attack_data.attack_type == CombatEnums.AttackType.HEAVY else 5.4) * leg_power
		var is_r_leg: bool = attack_data.hitbox_socket != &"foot_l"
		_add_joint_impulse(&"hip_r" if is_r_leg else &"hip_l", Vector3(kick_snap * 0.95, 0.0, 0.0))
		_add_joint_impulse(&"knee_r" if is_r_leg else &"knee_l", Vector3(-kick_snap * 0.65 if attack_data.hitbox_socket == &"knee_r" else kick_snap * 0.85, 0.0, 0.0))
		_pelvis_pos_vel += Vector3(0.0, -0.16, -0.32) * leg_power
		return
	var is_right: bool = attack_data.hitbox_socket == &"hand_r" or attack_data.hitbox_socket == &"weapon_socket"
	var limb_part: CombatEnums.BodyPart = CombatEnums.BodyPart.RIGHT_ARM if is_right else CombatEnums.BodyPart.LEFT_ARM
	var limb_power: float = lerpf(0.45, 1.0, clampf(float(_part_integrity.get(limb_part, 1.0)) / 0.72, 0.0, 1.0))
	var snap: float = (9.6 if attack_data.attack_type == CombatEnums.AttackType.HEAVY else 6.8) * limb_power
	var yaw_sign: float = 1.0 if is_right else -1.0
	var anim_lo: String = String(attack_data.animation_state).to_lower()
	var is_hook_snap: bool = anim_lo.contains("hook")
	# Cadena cinética completa real: cadera -> cintura -> pecho -> clavícula -> hombro -> latigazo de codo -> pronación
	_add_joint_impulse(&"pelvis", Vector3(0.0, yaw_sign * snap * (0.92 if is_hook_snap else 0.68), yaw_sign * snap * 0.18))
	_add_joint_impulse(&"waist", Vector3(-snap * 0.22, yaw_sign * snap * (1.05 if is_hook_snap else 0.88), yaw_sign * snap * 0.28))
	_add_joint_impulse(&"chest", Vector3(-snap * 0.28, yaw_sign * snap * (1.20 if is_hook_snap else 1.08), yaw_sign * snap * 0.30))
	_add_joint_impulse(&"clavicle_r" if is_right else &"clavicle_l", Vector3(0.0, yaw_sign * snap * 1.05, 0.0))
	_add_joint_impulse(&"shoulder_r" if is_right else &"shoulder_l", Vector3(snap * (0.55 if is_hook_snap else 1.15), yaw_sign * snap * (1.25 if is_hook_snap else 0.45), 0.0))
	if not is_hook_snap and not anim_lo.contains("uppercut"):
		_add_joint_impulse(&"elbow_r" if is_right else &"elbow_l", Vector3(-snap * 1.35, 0.0, 0.0))
	_pelvis_pos_vel += Vector3(-yaw_sign * 0.14, -0.10, -0.34) * limb_power
	_add_joint_impulse(&"shoulder_r" if is_right else &"shoulder_l", Vector3(snap * 1.05, 0.0, 0.0))
	_add_joint_impulse(&"elbow_r" if is_right else &"elbow_l", Vector3(-snap * 0.85, 0.0, 0.0))
	_add_joint_impulse(&"wrist_r" if is_right else &"wrist_l", Vector3(0.0, yaw_sign * snap * 0.9, 0.0))
	_pelvis_pos_vel += Vector3(-yaw_sign * 0.32, -0.18, -0.45) * (1.2 if attack_data.attack_type == CombatEnums.AttackType.HEAVY else 0.75)


## Salvaguarda biomecánica universal: impide que la suma de overlays de daño/fatiga/esquive
## doble jamás la columna en 90° ni abra los brazos en "T / avión" en posturas de pie o combate.
func _enforce_anatomical_pose_limits(p: Dictionary) -> void:
	if _combat_state in [
		CombatEnums.CombatState.DEAD,
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.VAULTING,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
	] or is_parkour_airborne() or _env_action_type == &"pickup_ground":
		return

	var pel: Vector3 = p.get("pelvis", Vector3.ZERO) as Vector3
	var wst: Vector3 = p.get("waist", Vector3.ZERO) as Vector3
	var chs: Vector3 = p.get("chest", Vector3.ZERO) as Vector3
	pel.x = clampf(pel.x, -16.0, 16.0)
	wst.x = clampf(wst.x, -30.0, 20.0)
	chs.x = clampf(chs.x, -26.0, 22.0)

	# Límite global de flexión acumulada de la columna (pelvis + cintura + pecho >= -54° salvo agachada profunda)
	var max_fwd_bend: float = -62.0 if (_combat_state == CombatEnums.CombatState.PLANTED_SLIP or _current_stance == CombatEnums.Stance.CROUCHED) else -52.0
	var total_spine_x: float = pel.x + wst.x + chs.x
	if total_spine_x < max_fwd_bend:
		var scale_back: float = max_fwd_bend / minf(-0.001, total_spine_x)
		pel.x *= scale_back
		wst.x *= scale_back
		chs.x *= scale_back
	p["pelvis"] = pel
	p["waist"] = wst
	p["chest"] = chs

	# Evitar que los brazos se abran en cruz ("avión") o roten hacia afuera en reposo/combate/herido
	if _combat_state in [
		CombatEnums.CombatState.IDLE,
		CombatEnums.CombatState.MOVING,
		CombatEnums.CombatState.GUARDING,
		CombatEnums.CombatState.STUNNED,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
	]:
		var cl_l: Vector3 = p.get("clavicle_l", Vector3.ZERO) as Vector3
		var cl_r: Vector3 = p.get("clavicle_r", Vector3.ZERO) as Vector3
		cl_l.y = clampf(cl_l.y, -22.0, 16.0)
		cl_r.y = clampf(cl_r.y, -16.0, 22.0)
		p["clavicle_l"] = cl_l
		p["clavicle_r"] = cl_r

		var sh_l: Vector3 = p.get("shoulder_l", Vector3.ZERO) as Vector3
		var sh_r: Vector3 = p.get("shoulder_r", Vector3.ZERO) as Vector3
		var min_sh_x: float = -52.0 if _is_sprinting else -38.0
		sh_l.x = clampf(sh_l.x, min_sh_x, 115.0)
		sh_r.x = clampf(sh_r.x, min_sh_x, 115.0)
		# Mantener codos fuera de las costillas (sh_l.z <= +4°, sh_r.z >= -4°) y evitar cruce en X de antebrazos
		sh_l.y = clampf(sh_l.y, -24.0, 18.0)
		sh_r.y = clampf(sh_r.y, -18.0, 24.0)
		sh_l.z = clampf(sh_l.z, -38.0, 4.0)
		sh_r.z = clampf(sh_r.z, -4.0, 38.0)
		p["shoulder_l"] = sh_l
		p["shoulder_r"] = sh_r

	# Protección anatómica global de clavículas y desplazamiento frontal de cadera (evita romper el skinning Mixamo)
	var gcl_l: Vector3 = p.get("clavicle_l", Vector3.ZERO) as Vector3
	var gcl_r: Vector3 = p.get("clavicle_r", Vector3.ZERO) as Vector3
	gcl_l.x = clampf(gcl_l.x, -12.0, 14.0)
	gcl_l.y = clampf(gcl_l.y, -22.0, 22.0)
	gcl_l.z = clampf(gcl_l.z, -14.0, 14.0)
	gcl_r.x = clampf(gcl_r.x, -12.0, 14.0)
	gcl_r.y = clampf(gcl_r.y, -22.0, 22.0)
	gcl_r.z = clampf(gcl_r.z, -14.0, 14.0)
	p["clavicle_l"] = gcl_l
	p["clavicle_r"] = gcl_r

	if _combat_state in [CombatEnums.CombatState.STARTUP, CombatEnums.CombatState.ACTIVE, CombatEnums.CombatState.RECOVERY]:
		var pp_lim: Vector3 = p.get("pelvis_pos", Vector3(0.0, 0.86, 0.0)) as Vector3
		pp_lim.z = clampf(pp_lim.z, -0.20, 0.16)
		p["pelvis_pos"] = pp_lim


func _integrate_spring_physics(target_pose: Dictionary, dt: float) -> void:
	var target_pos: Vector3 = target_pose.get("pelvis_pos", Vector3(0.0, 0.90, 0.0)) as Vector3
	var is_active_strike: bool = (_combat_state == CombatEnums.CombatState.ACTIVE)
	var is_slip_active: bool = (_combat_state == CombatEnums.CombatState.DODGING or _is_planted_stance or _combat_dash_active)
	var pos_k: float = 240.0 if is_slip_active else (175.0 if is_active_strike else (142.0 if _combat_state != CombatEnums.CombatState.DEAD else 88.0))
	var pos_c: float = 31.0 if is_slip_active else (26.5 if is_active_strike else (22.0 if _combat_state != CombatEnums.CombatState.DEAD else 15.5))
	var sub_dt: float = dt * 0.5
	for _s_p: int in range(2):
		var pos_accel: Vector3 = (target_pos - pelvis.position) * pos_k - _pelvis_pos_vel * pos_c
		_pelvis_pos_vel += pos_accel * sub_dt
		pelvis.position += _pelvis_pos_vel * sub_dt
	pelvis.position.y = maxf(0.11, pelvis.position.y)

	var stiffness_scale: float = 1.0
	if _combat_state == CombatEnums.CombatState.VAULTING or is_parkour_airborne():
		stiffness_scale = 1.75
	elif _combat_state == CombatEnums.CombatState.ACTIVE or _combat_state == CombatEnums.CombatState.COUNTERING:
		stiffness_scale = 2.05
	elif is_slip_active:
		stiffness_scale = 2.05
	elif _combat_state == CombatEnums.CombatState.STARTUP:
		stiffness_scale = 1.65
	elif _combat_state == CombatEnums.CombatState.DEAD:
		stiffness_scale = 0.45

	for key_var: Variant in _springs.keys():
		var key: StringName = key_var as StringName
		var entry: Dictionary = _springs[key] as Dictionary
		var node: Node3D = entry["node"] as Node3D
		if node == null:
			continue

		var target_deg: Vector3 = target_pose.get(String(key), Vector3.ZERO) as Vector3
		var target_rad: Vector3 = Vector3(
			deg_to_rad(target_deg.x),
			deg_to_rad(target_deg.y),
			deg_to_rad(target_deg.z)
		)

		var vel: Vector3 = entry["vel"] as Vector3
		var joint_scale: float = stiffness_scale
		# En golpes activos, amortiguación crítica limpia y estable (2 subpasos) para estirar el brazo al frente sin rebote ni romper el modelo
		if is_active_strike and key in [&"shoulder_l", &"elbow_l", &"wrist_l", &"shoulder_r", &"elbow_r", &"wrist_r"]:
			# El brazo libre vuelve a la guardia a su ritmo: solo el que golpea va a latigazo
			var is_free_arm: bool = _is_bare_punch_active() and String(key).ends_with("_l") != (_active_attack_socket == &"hand_l")
			joint_scale = 1.15 if is_free_arm else 2.45
		elif is_active_strike and key in [&"clavicle_l", &"clavicle_r"]:
			joint_scale = 1.65
		elif is_upright_grounded() and key in [&"knee_l", &"knee_r"]:
			joint_scale = maxf(joint_scale, 2.75 if _is_sprinting else 2.35)
		elif is_upright_grounded() and key in [&"hip_l", &"hip_r", &"ankle_l", &"ankle_r"]:
			joint_scale = maxf(joint_scale, 2.65 if _is_sprinting else 2.15)
		var is_leg_joint: bool = key in [&"hip_l", &"hip_r", &"knee_l", &"knee_r", &"ankle_l", &"ankle_r"]
		var k_cap: float = 540.0 if is_leg_joint else 360.0
		var k: float = minf(float(entry["stiffness"]) * joint_scale, k_cap)
		var crit_c: float = 2.05 * sqrt(k)
		var c: float = maxf(float(entry["damping"]) * sqrt(joint_scale), crit_c if is_active_strike else crit_c * 0.90)

		var max_ang_vel: float = 44.0 if (is_leg_joint or _combat_state == CombatEnums.CombatState.VAULTING or is_parkour_airborne()) else 24.0
		for _s_j: int in range(2):
			var accel: Vector3 = (target_rad - node.rotation) * k - vel * c
			vel += accel * sub_dt
			if vel.length_squared() > max_ang_vel * max_ang_vel:
				vel = vel.normalized() * max_ang_vel
			node.rotation += vel * sub_dt

		# Límites anatómicos estrictos: rodillas y codos jamás se hiperextienden al revés tras un impacto o resorte
		if key == &"knee_l" or key == &"knee_r":
			var min_k: float = deg_to_rad(-138.0)
			var max_k: float = deg_to_rad(1.5)
			if node.rotation.x > max_k:
				node.rotation.x = max_k
				if vel.x > 0.0:
					vel.x = 0.0
			elif node.rotation.x < min_k:
				node.rotation.x = min_k
				if vel.x < 0.0:
					vel.x = 0.0
		elif key == &"elbow_l" or key == &"elbow_r":
			var min_e: float = deg_to_rad(4.0)
			var max_e: float = deg_to_rad(148.0)
			if node.rotation.x < min_e:
				node.rotation.x = min_e
				if vel.x < 0.0:
					vel.x = 0.0
			elif node.rotation.x > max_e:
				node.rotation.x = max_e
				if vel.x > 0.0:
					vel.x = 0.0

		entry["vel"] = vel


func _add_joint_impulse(key: StringName, angular_impulse_rad: Vector3) -> void:
	if not _springs.has(key):
		return
	var entry: Dictionary = _springs[key] as Dictionary
	var vel: Vector3 = entry["vel"] as Vector3
	entry["vel"] = vel + angular_impulse_rad


func _set_fist_highlight(socket_name: StringName, enabled: bool, energy: float = 1.2) -> void:
	if _glove_l_mat != null:
		var glow_l: bool = enabled and socket_name == &"hand_l"
		_glove_l_mat.emission_enabled = glow_l
		_glove_l_mat.emission = active_fist_glow
		_glove_l_mat.emission_energy_multiplier = energy if glow_l else 0.0
	if _glove_r_mat != null:
		var glow_r: bool = enabled and (socket_name == &"hand_r" or socket_name == &"weapon_socket")
		_glove_r_mat.emission_enabled = glow_r
		_glove_r_mat.emission = active_fist_glow
		_glove_r_mat.emission_energy_multiplier = energy if glow_r else 0.0


func _create_materials() -> void:
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = _base_body_color
	_body_mat.roughness = 0.36
	_body_mat.clearcoat_enabled = true
	_body_mat.clearcoat = 0.42
	_body_mat.clearcoat_roughness = 0.24

	_jacket_mat = StandardMaterial3D.new()
	_jacket_mat.albedo_color = _base_body_color
	_jacket_mat.roughness = 0.32
	_jacket_mat.metallic_specular = 0.72
	_jacket_mat.clearcoat_enabled = true
	_jacket_mat.clearcoat = 0.48
	_jacket_mat.clearcoat_roughness = 0.22

	_shirt_mat = StandardMaterial3D.new()
	_shirt_mat.albedo_color = Color(0.84, 0.86, 0.89, 1.0)
	_shirt_mat.roughness = 0.62

	_pants_mat = StandardMaterial3D.new()
	_pants_mat.albedo_color = Color(0.12, 0.14, 0.18, 1.0)
	_pants_mat.roughness = 0.44
	_pants_mat.clearcoat_enabled = true
	_pants_mat.clearcoat = 0.25
	_pants_mat.clearcoat_roughness = 0.32

	_skin_mat = StandardMaterial3D.new()
	_skin_mat.albedo_color = Color(0.84, 0.68, 0.56, 1.0)
	_skin_mat.roughness = 0.42
	_skin_mat.clearcoat_enabled = true
	_skin_mat.clearcoat = 0.22
	_skin_mat.clearcoat_roughness = 0.28

	_hair_mat = StandardMaterial3D.new()
	_hair_mat.albedo_color = Color(0.14, 0.11, 0.09, 1.0)
	_hair_mat.roughness = 0.52

	_shoe_mat = StandardMaterial3D.new()
	_shoe_mat.albedo_color = Color(0.14, 0.14, 0.16, 1.0)
	_shoe_mat.roughness = 0.28
	_shoe_mat.clearcoat_enabled = true
	_shoe_mat.clearcoat = 0.45
	_shoe_mat.clearcoat_roughness = 0.20

	_joint_mat = StandardMaterial3D.new()
	_joint_mat.albedo_color = joint_color
	_joint_mat.roughness = 0.72

	_wrap_mat = StandardMaterial3D.new()
	_wrap_mat.albedo_color = wrap_color
	_wrap_mat.roughness = 0.78

	_glove_l_mat = StandardMaterial3D.new()
	_glove_l_mat.albedo_color = _base_glove_color
	_glove_l_mat.roughness = 0.45

	_glove_r_mat = StandardMaterial3D.new()
	_glove_r_mat.albedo_color = _base_glove_color
	_glove_r_mat.roughness = 0.45


func _build_stickman_hierarchy() -> void:
	# 1. PELVIS / CINTURÓN Y CADERA VESTIDA
	pelvis = _create_joint("Pelvis", self, Vector3(0.0, 0.92, 0.0))
	_add_box(pelvis, Vector3(0.0, 0.0, 0.0), Vector3(0.32, 0.14, 0.20), _pants_mat)
	_add_box(pelvis, Vector3(0.0, 0.065, 0.0), Vector3(0.33, 0.035, 0.21), _joint_mat) # Cinturón

	# 2. CINTURA / ABDOMEN (Camiseta + Solapas de chaqueta)
	waist = _create_joint("Waist", pelvis, Vector3(0.0, 0.07, 0.0))
	_add_box(waist, Vector3(0.0, 0.11, 0.0), Vector3(0.28, 0.23, 0.18), _shirt_mat)
	_add_box(waist, Vector3(-0.11, 0.11, 0.01), Vector3(0.09, 0.23, 0.19), _jacket_mat)
	_add_box(waist, Vector3(0.11, 0.11, 0.01), Vector3(0.09, 0.23, 0.19), _jacket_mat)
	_add_box(waist, Vector3(0.0, 0.11, 0.07), Vector3(0.29, 0.23, 0.08), _jacket_mat)

	# 3. PECHO / CHAQUETA EN V CON CUELLO ALZADO
	chest = _create_joint("Chest", waist, Vector3(0.0, 0.22, 0.0))
	_add_box(chest, Vector3(0.0, 0.14, -0.02), Vector3(0.22, 0.28, 0.19), _shirt_mat)
	_add_box(chest, Vector3(-0.135, 0.15, 0.0), Vector3(0.14, 0.30, 0.215), _jacket_mat)
	_add_box(chest, Vector3(0.135, 0.15, 0.0), Vector3(0.14, 0.30, 0.215), _jacket_mat)
	_add_box(chest, Vector3(0.0, 0.15, 0.07), Vector3(0.40, 0.30, 0.10), _jacket_mat)
	_add_box(chest, Vector3(0.0, 0.30, 0.03), Vector3(0.24, 0.07, 0.14), _jacket_mat) # Cuello de chaqueta

	# 4. CUELLO + CABEZA HUMANOIDE ESTILIZADA (Piel + Mandíbula + Pelo / Gorro)
	neck = _create_joint("Neck", chest, Vector3(0.0, 0.31, 0.0))
	_add_tapered_cylinder(neck, Vector3(0.0, 0.055, 0.0), 0.052, 0.060, 0.12, _skin_mat)

	head = _create_joint("Head", neck, Vector3(0.0, 0.15, 0.0))
	_add_sphere(head, Vector3(0.0, 0.01, 0.0), head_radius * 0.94, _skin_mat)
	_add_box(head, Vector3(0.0, -0.065, -0.045), Vector3(0.13, 0.085, 0.14), _skin_mat) # Mandíbula
	# Ceño y ojos sutiles para leer con claridad hacia dónde mira
	_add_box(head, Vector3(0.0, 0.028, -head_radius * 0.86), Vector3(0.16, 0.024, 0.04), _hair_mat)
	_add_box(head, Vector3(0.0, -0.01, -head_radius * 0.92), Vector3(0.032, 0.048, 0.04), _skin_mat) # Nariz
	# Pelo estilizado (Protagonista / Brawler)
	_hair_mesh = _add_box(head, Vector3(0.0, 0.09, 0.02), Vector3(0.24, 0.11, 0.25), _hair_mat)
	_hair_mesh.name = "HairMesh"
	# Gorro urbano (Rusher / Heavy)
	_beanie_mesh = _add_sphere(head, Vector3(0.0, 0.07, 0.01), head_radius * 1.02, _joint_mat)
	_beanie_mesh.name = "BeanieMesh"
	_beanie_mesh.visible = false
	# Capucha urbana (Protagonista / Heavy — silueta fiel a la referencia nocturna)
	_hood_mesh = Node3D.new()
	_hood_mesh.name = "HoodMesh"
	head.add_child(_hood_mesh)
	_add_sphere(_hood_mesh, Vector3(0.0, 0.02, 0.032), head_radius * 1.16, _jacket_mat)
	_add_box(_hood_mesh, Vector3(0.0, -0.05, 0.075), Vector3(0.28, 0.18, 0.16), _jacket_mat)
	_hood_mesh.visible = false

	# 5. BRAZO IZQUIERDO (Manga de chaqueta -> Codo -> Antebrazo piel/manga -> Vendaje -> Puño)
	clavicle_l = _create_joint("ClavicleL", chest, Vector3(-0.07, 0.25, 0.0))
	shoulder_l = _create_joint("ShoulderL", clavicle_l, Vector3(-0.20, 0.0, 0.0))
	_add_sphere(shoulder_l, Vector3.ZERO, 0.072, _jacket_mat)
	_add_tapered_cylinder(shoulder_l, Vector3(0.0, -0.145, 0.0), 0.064, 0.054, 0.29, _jacket_mat)

	elbow_l = _create_joint("ElbowL", shoulder_l, Vector3(0.0, -0.29, 0.0))
	_add_sphere(elbow_l, Vector3.ZERO, 0.054, _jacket_mat)
	_add_tapered_cylinder(elbow_l, Vector3(0.0, -0.07, 0.0), 0.054, 0.048, 0.14, _jacket_mat) # Manga arremangada
	_add_tapered_cylinder(elbow_l, Vector3(0.0, -0.185, 0.0), 0.045, 0.038, 0.13, _skin_mat) # Antebrazo
	_add_tapered_cylinder(elbow_l, Vector3(0.0, -0.255, 0.0), 0.042, 0.040, 0.06, _wrap_mat) # Vendaje

	wrist_l = _create_joint("WristL", elbow_l, Vector3(0.0, -0.285, 0.0))
	_add_box(wrist_l, Vector3(0.0, -0.01, -0.01), Vector3(0.095, 0.105, 0.105), _glove_l_mat)
	_add_box(wrist_l, Vector3(0.055, -0.01, -0.025), Vector3(0.045, 0.055, 0.075), _glove_l_mat)
	_add_marker(wrist_l, &"hand_l", Vector3.ZERO)

	# 6. BRAZO DERECHO
	clavicle_r = _create_joint("ClavicleR", chest, Vector3(0.07, 0.25, 0.0))
	shoulder_r = _create_joint("ShoulderR", clavicle_r, Vector3(0.20, 0.0, 0.0))
	_add_sphere(shoulder_r, Vector3.ZERO, 0.072, _jacket_mat)
	_add_tapered_cylinder(shoulder_r, Vector3(0.0, -0.145, 0.0), 0.064, 0.054, 0.29, _jacket_mat)

	elbow_r = _create_joint("ElbowR", shoulder_r, Vector3(0.0, -0.29, 0.0))
	_add_sphere(elbow_r, Vector3.ZERO, 0.054, _jacket_mat)
	_add_tapered_cylinder(elbow_r, Vector3(0.0, -0.07, 0.0), 0.054, 0.048, 0.14, _jacket_mat)
	_add_tapered_cylinder(elbow_r, Vector3(0.0, -0.185, 0.0), 0.045, 0.038, 0.13, _skin_mat)
	_add_tapered_cylinder(elbow_r, Vector3(0.0, -0.255, 0.0), 0.042, 0.040, 0.06, _wrap_mat)

	wrist_r = _create_joint("WristR", elbow_r, Vector3(0.0, -0.285, 0.0))
	_add_box(wrist_r, Vector3(0.0, -0.01, -0.01), Vector3(0.095, 0.105, 0.105), _glove_r_mat)
	_add_box(wrist_r, Vector3(-0.055, -0.01, -0.025), Vector3(0.045, 0.055, 0.075), _glove_r_mat)
	_add_marker(wrist_r, &"hand_r", Vector3.ZERO)

	var weapon_socket: Marker3D = _add_marker(wrist_r, &"weapon_socket", Vector3(0.0, -0.05, -0.08))
	var pipe_mat: StandardMaterial3D = StandardMaterial3D.new()
	pipe_mat.albedo_color = Color(0.85, 0.60, 0.22, 1.0)
	pipe_mat.metallic = 0.65
	pipe_mat.roughness = 0.35
	var pipe_mesh_inst: MeshInstance3D = _add_tapered_cylinder(weapon_socket, Vector3(0.0, -0.38, 0.0), 0.036, 0.036, 0.85, pipe_mat)
	pipe_mesh_inst.name = "WeaponVisual"
	pipe_mesh_inst.visible = false
	weapon_visual = pipe_mesh_inst

	# 7. PIERNA IZQUIERDA (Pantalón -> Rodilla -> Pantorrilla -> Zapatilla/Bota)
	hip_l = _create_joint("HipL", pelvis, Vector3(-0.13, -0.04, 0.0))
	_add_sphere(hip_l, Vector3.ZERO, 0.078, _pants_mat)
	_add_tapered_cylinder(hip_l, Vector3(0.0, -0.215, 0.0), 0.078, 0.062, 0.43, _pants_mat)

	knee_l = _create_joint("KneeL", hip_l, Vector3(0.0, -0.43, 0.0))
	_add_sphere(knee_l, Vector3.ZERO, 0.062, _pants_mat)
	_add_tapered_cylinder(knee_l, Vector3(0.0, -0.215, 0.0), 0.060, 0.048, 0.43, _pants_mat)

	ankle_l = _create_joint("AnkleL", knee_l, Vector3(0.0, -0.43, 0.0))
	_add_box(ankle_l, Vector3(0.0, 0.02, -0.065), Vector3(0.115, 0.08, 0.26), _shoe_mat)
	_add_marker(ankle_l, &"foot_l", Vector3(0.0, 0.02, -0.15))

	# 8. PIERNA DERECHA
	hip_r = _create_joint("HipR", pelvis, Vector3(0.13, -0.04, 0.0))
	_add_sphere(hip_r, Vector3.ZERO, 0.078, _pants_mat)
	_add_tapered_cylinder(hip_r, Vector3(0.0, -0.215, 0.0), 0.078, 0.062, 0.43, _pants_mat)

	knee_r = _create_joint("KneeR", hip_r, Vector3(0.0, -0.43, 0.0))
	_add_sphere(knee_r, Vector3.ZERO, 0.062, _pants_mat)
	_add_tapered_cylinder(knee_r, Vector3(0.0, -0.215, 0.0), 0.060, 0.048, 0.43, _pants_mat)

	ankle_r = _create_joint("AnkleR", knee_r, Vector3(0.0, -0.43, 0.0))
	_add_box(ankle_r, Vector3(0.0, 0.02, -0.065), Vector3(0.115, 0.08, 0.26), _shoe_mat)
	_add_marker(ankle_r, &"foot_r", Vector3(0.0, 0.02, -0.15))


func _register_joint_springs() -> void:
	_dynamics.setup(self, {
		&"pelvis": pelvis, &"waist": waist, &"chest": chest, &"neck": neck, &"head": head,
		&"clavicle_l": clavicle_l, &"shoulder_l": shoulder_l, &"elbow_l": elbow_l,
		&"clavicle_r": clavicle_r, &"shoulder_r": shoulder_r, &"elbow_r": elbow_r,
	})
	_springs.clear()
	# Jerarquía orgánica con superposición natural (overlap): caderas precisas, columna y cabeza con seguimiento fluido, brazos ágiles sin rigidez de pistón
	_add_spring(&"pelvis", pelvis, 168.0, 22.8)
	_add_spring(&"waist", waist, 148.0, 19.6)
	_add_spring(&"chest", chest, 152.0, 19.8)
	_add_spring(&"neck", neck, 128.0, 16.5)
	_add_spring(&"head", head, 120.0, 15.8)

	_add_spring(&"clavicle_l", clavicle_l, 182.0, 22.0)
	_add_spring(&"shoulder_l", shoulder_l, 196.0, 23.0)
	_add_spring(&"elbow_l", elbow_l, 222.0, 24.8)
	_add_spring(&"wrist_l", wrist_l, 188.0, 22.2)

	_add_spring(&"clavicle_r", clavicle_r, 182.0, 22.0)
	_add_spring(&"shoulder_r", shoulder_r, 196.0, 23.0)
	_add_spring(&"elbow_r", elbow_r, 222.0, 24.8)
	_add_spring(&"wrist_r", wrist_r, 188.0, 22.2)

	_add_spring(&"hip_l", hip_l, 245.0, 30.2)
	_add_spring(&"knee_l", knee_l, 272.0, 32.2)
	_add_spring(&"ankle_l", ankle_l, 250.0, 30.2)

	_add_spring(&"hip_r", hip_r, 245.0, 30.2)
	_add_spring(&"knee_r", knee_r, 272.0, 32.2)
	_add_spring(&"ankle_r", ankle_r, 250.0, 30.2)


func _add_spring(key: StringName, node: Node3D, stiffness: float, damping: float) -> void:
	_springs[key] = {
		"node": node,
		"vel": Vector3.ZERO,
		"stiffness": stiffness,
		"damping": damping,
	}


func _create_joint(joint_name: String, parent_node: Node3D, local_pos: Vector3) -> Node3D:
	var j: Node3D = Node3D.new()
	j.name = joint_name
	j.position = local_pos
	parent_node.add_child(j)
	return j


func _add_marker(parent_node: Node3D, marker_name: StringName, local_pos: Vector3) -> Marker3D:
	var m: Marker3D = Marker3D.new()
	m.name = String(marker_name)
	m.position = local_pos
	parent_node.add_child(m)
	return m


func _add_tapered_cylinder(parent_node: Node3D, local_pos: Vector3, top_r: float, bottom_r: float, height: float, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = top_r
	cyl.bottom_radius = bottom_r
	cyl.height = height
	cyl.radial_segments = 12
	cyl.rings = 1
	cyl.material = mat
	mi.mesh = cyl
	mi.position = local_pos
	parent_node.add_child(mi)
	return mi


func _add_sphere(parent_node: Node3D, local_pos: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sph: SphereMesh = SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 12
	sph.rings = 6
	sph.material = mat
	mi.mesh = sph
	mi.position = local_pos
	parent_node.add_child(mi)
	return mi


func _add_box(parent_node: Node3D, local_pos: Vector3, box_size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box_size
	bm.material = mat
	mi.mesh = bm
	mi.position = local_pos
	parent_node.add_child(mi)
	return mi
