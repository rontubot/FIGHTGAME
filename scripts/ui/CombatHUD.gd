class_name CombatHUD
extends CanvasLayer
## HUD Minimalista Cinematográfico inspirado en la referencia visual:
## - Esquina superior izquierda: Rombo con silueta humana + barras finas de Salud (blanco), Estamina (verde salvia) y Equilibrio (Sekiro).
## - Pantalla limpia por defecto sin ruido debug; pulsa `[ F3 ]` para mostrar/ocultar telemetría técnica y controles.

@export var player_path: NodePath
@export var stage_manager_path: NodePath
@export var show_debug_telemetry: bool = false

@onready var legacy_top_left: Control = get_node_or_null("MarginContainer/TopLeftVBox") as Control
@onready var weapon_label: Label = get_node_or_null("MarginContainer/TopLeftVBox/WeaponLabel") as Label
@onready var threat_label: Label = get_node_or_null("MarginContainer/TopLeftVBox/ThreatLabel") as Label
@onready var situation_label: Label = get_node_or_null("MarginContainer/TopLeftVBox/SituationLabel") as Label
@onready var phase_label: Label = get_node_or_null("MarginContainer/TopCenterVBox/PhaseLabel") as Label
@onready var feedback_label: Label = get_node_or_null("MarginContainer/TopCenterVBox/FeedbackLabel") as Label
@onready var director_label: Label = get_node_or_null("MarginContainer/TopRightVBox/DirectorLabel") as Label
@onready var controls_hint: Label = get_node_or_null("MarginContainer/ControlsHint") as Label

var _diamond: PlayerSilhouetteDiamond = null
var _hp_bar: ProgressBar = null
var _hp_trail_bar: ProgressBar = null
var _stamina_bar: ProgressBar = null
var _balance_bar: ProgressBar = null
var _hp_fill: StyleBoxFlat = null
var _stamina_fill: StyleBoxFlat = null
var _balance_fill: StyleBoxFlat = null
var _weapon_badge: Label = null
var _weapon_pill: PanelContainer = null
var _stealth_pill: PanelContainer = null
var _stealth_badge: Label = null
var _noise_bar: ProgressBar = null
var _noise_fill: StyleBoxFlat = null
var _key_prompt_pill: PanelContainer = null
var _key_prompt_label: Label = null
var _key_prompt_suppressed: bool = false
var _stealth_prompt_enemy: EnemyAIController = null
var _f3_pill: PanelContainer = null
var _hp_trail_value: float = 100.0
var _hp_target_value: float = 100.0
var _stealth_key_ready: bool = false
var _interact_poll_timer: float = 0.0

## Barra minimalista superior-central para el Jefe Adaptativo (solo visible cuando inicia el duelo)
var _boss_plate: PanelContainer = null
var _boss_name_label: Label = null
var _boss_hp_bar: ProgressBar = null
var _boss_hp_trail_bar: ProgressBar = null
var _boss_balance_bar: ProgressBar = null
var _boss_hp_trail_val: float = 100.0
var _boss_hp_target_val: float = 100.0
var _active_boss: EnemyAIController = null

## Post-procesado global de visión borrosa / conmoción por cada golpe recibido (funciona en TODOS los Stages)
var _impact_blur_rect: ColorRect = null
var _impact_blur_mat: ShaderMaterial = null
var _target_zone_reticle: TargetZoneArcReticle = null
var _blur_intensity: float = 0.0
var _blur_chromatic: float = 0.0
var _blur_vignette: float = 0.0
var _blur_time: float = 0.0
var _low_hp_pulse_weight: float = 0.0
## Desenfoque de movimiento sutil (direccional + radial) sincronizado con velocidad, esquives, dashes, parkour y giros rápidos
var _motion_blur_vec: Vector2 = Vector2.ZERO
var _motion_blur_radial: float = 0.0
var _motion_blur_strength: float = 0.0
var _motion_burst_dir: Vector2 = Vector2.ZERO
var _motion_burst_strength: float = 0.0
var _motion_burst_radial: float = 0.0
var _prev_cam_fwd: Vector3 = Vector3.FORWARD
var _prev_cam_ready: bool = false

var _player: PlayerController = null
var _stage_manager: StageFlowManager = null
var _feedback_timer: float = 0.0
var _phase_banner_timer: float = 4.5
var _last_guard_formation: CombatEnums.GuardFormation = CombatEnums.GuardFormation.RELAXED
var _surround_summary: String = "Postura: RELAJADA"


func _ready() -> void:
	_build_impact_blur_overlay()
	_build_target_zone_reticle()
	_build_cinematic_top_left_hud()
	_apply_debug_visibility()

	_player = get_node_or_null(player_path) as PlayerController
	_stage_manager = get_node_or_null(stage_manager_path) as StageFlowManager

	if _player != null:
		if _target_zone_reticle != null:
			_target_zone_reticle.bind_player(_player)
		if _player.combat_component != null:
			_player.combat_component.hp_changed.connect(_on_hp_changed)
			_player.combat_component.stamina_changed.connect(_on_stamina_changed)
			_player.combat_component.structure_changed.connect(_on_structure_changed)
			_player.combat_component.balance_lost.connect(_on_player_balance_lost)
			_player.combat_component.body_part_damaged.connect(_on_player_body_part_damaged)
			_player.combat_component.pain_state_changed.connect(_on_player_pain_state_changed)
			_player.combat_component.parry_executed.connect(_on_player_parry_executed)
			_player.combat_component.critical_recovery_evade.connect(_on_player_critical_recovery_evade)
			_player.combat_component.hit_received.connect(_on_player_hit_received_blur)
			_player.combat_component.state_changed.connect(_on_player_state_changed_blur)
			_player.combat_component.damage_status_changed.connect(_on_damage_status_changed)
			_player.combat_component.moveset_changed.connect(_on_moveset_changed)
			_player.combat_component.attack_started.connect(_on_player_attack_started)
			_player.combat_component.attack_landed.connect(func(_v: Node3D, _a: AttackData, _b: bool) -> void:
				if _target_zone_reticle != null:
					_target_zone_reticle.notify_strike_pulse()
			)
			_player.combat_component.arkham_counter_executed.connect(_on_arkham_counter_executed)
			_player.combat_component.stealth_takedown_executed.connect(func(_a: Node3D, _v: Node3D) -> void:
				_show_feedback("★ NOQUEO SIGILOSO", Color(0.45, 0.96, 0.68, 1.0), 1.5)
			)
			_player.combat_component.blind_spot_hit_received.connect(func(_attacker: Node3D, _atk: AttackData) -> void:
				_show_feedback("¡GOLPE POR LA ESPALDA!", Color(1.0, 0.22, 0.24, 1.0), 1.4)
			)
			_player.combat_component.takedown_started.connect(func(_a: Node3D, _v: Node3D) -> void:
				trigger_motion_blur_burst(Vector2(0.95, -0.18), 0.56, 0.42)
				_show_feedback("★ GOLPE DE KO", Color(1.0, 0.85, 0.28, 1.0), 1.3)
			)
			_player.combat_component.lucidity_focus_triggered.connect(func(_rd: float, _id: float) -> void:
				_blur_intensity *= 0.12
				_blur_vignette *= 0.12
				_show_feedback("★ LUCIDEZ — CONTRAATAQUE RÁPIDO", Color(0.40, 0.98, 0.84, 1.0), 1.6)
			)
			_player.combat_component.lucidity_focus_triggered.connect(func(_r: float, _i: float) -> void:
				trigger_motion_blur_burst(Vector2.ZERO, 0.40, 0.52)
			)
			_player.combat_component.inspired_strike_executed.connect(func(atk: AttackData) -> void:
				var sx: float = -1.0 if (atk != null and atk.hitbox_socket in [&"hand_l", &"foot_l"]) else 1.0
				trigger_motion_blur_burst(Vector2(sx, -0.10), 0.48, 0.36)
			)
			_on_hp_changed(_player.combat_component.current_hp, _player.combat_component.max_hp)
			_on_stamina_changed(_player.combat_component.current_stamina, _player.combat_component.max_stamina)
			_on_structure_changed(_player.combat_component.current_structure, _player.combat_component.max_structure)
			_on_damage_status_changed(_player.combat_component.get_damage_status())
			if _player.combat_component.current_moveset != null:
				_on_moveset_changed(_player.combat_component.current_moveset)

		_player.stealth_state_changed.connect(_on_stealth_state_changed)
		_player.environment_action_performed.connect(func(act: StringName) -> void:
			if act == &"grab_small_prop":
				_show_feedback("AGARRADO — [LMB / E] LANZAR", Color(0.74, 0.94, 1.0, 1.0), 1.35)
			elif act == &"kick_medium":
				_show_feedback("EMPUJE DE OBJETO", Color(0.96, 0.78, 0.36, 1.0), 0.95)
		)

		if _player.threat_perception != null:
			_player.threat_perception.visible_threats_updated.connect(_on_visible_threats_updated)
			_player.threat_perception.surround_context_updated.connect(_on_surround_context_updated)

		if _player.situational_detector != null:
			_player.situational_detector.situation_updated.connect(_on_situation_updated)

		if _player.dodge_component != null:
			_player.dodge_component.dodge_started.connect(_on_player_dodge_started_motion)
			_player.dodge_component.dodge_failed.connect(_on_dodge_failed)
			_player.dodge_component.planted_evade_succeeded.connect(_on_planted_evade_succeeded)

		if _player.env_component != null:
			_player.env_component.weapon_equipped.connect(_on_weapon_equipped)
			_player.env_component.weapon_durability_changed.connect(_on_weapon_durability_changed)
			_player.env_component.weapon_broken.connect(_on_weapon_broken)
			_player.env_component.wall_slam_occurred.connect(_on_player_wall_slam_blur)
			_player.env_component.vault_started.connect(func(_obs: Node) -> void:
				trigger_motion_blur_burst(Vector2(0.0, -0.55), 0.44, 0.52)
				_show_feedback("VAULT", Color(0.65, 0.90, 1.0, 1.0), 0.9)
			)
			_player.env_component.ledge_throw_executed.connect(func(_a: Node3D, _v: Node3D, _l: Node) -> void:
				_show_feedback("¡LANZAMIENTO POR BORDE!", Color(1.0, 0.65, 0.25, 1.0), 1.35)
			)

	if _stage_manager != null:
		_stage_manager.phase_changed.connect(_on_phase_changed)
		_stage_manager.wave_spawned.connect(_on_wave_spawned)
		_stage_manager.boss_duel_activated.connect(_on_boss_duel_activated)

	CombatDirector.tokens_changed.connect(_on_tokens_changed)
	_on_tokens_changed(CombatDirector.get_active_token_count(), CombatDirector.max_attack_tokens, CombatDirector.get_active_enemy_count())


func _exit_tree() -> void:
	if CombatDirector != null and CombatDirector.tokens_changed.is_connected(_on_tokens_changed):
		CombatDirector.tokens_changed.disconnect(_on_tokens_changed)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo and ke.keycode == KEY_F3:
			show_debug_telemetry = not show_debug_telemetry
			_apply_debug_visibility()


func _process(delta: float) -> void:
	_update_impact_blur_overlay(delta)

	# Estela roja retrasada en barra de salud (estilo Sekiro / Sifu)
	if _hp_trail_bar != null:
		if _hp_trail_value > _hp_target_value:
			_hp_trail_value = move_toward(_hp_trail_value, _hp_target_value, maxf(18.0, (_hp_trail_value - _hp_target_value) * 3.4) * delta)
		else:
			_hp_trail_value = _hp_target_value
		_hp_trail_bar.value = _hp_trail_value

	# Estela roja retrasada en barra de salud del Jefe
	if _boss_plate != null and _boss_plate.visible and _boss_hp_trail_bar != null:
		if _boss_hp_trail_val > _boss_hp_target_val:
			_boss_hp_trail_val = move_toward(_boss_hp_trail_val, _boss_hp_target_val, maxf(24.0, (_boss_hp_trail_val - _boss_hp_target_val) * 3.0) * delta)
		else:
			_boss_hp_trail_val = _boss_hp_target_val
		_boss_hp_trail_bar.value = _boss_hp_trail_val

	if _feedback_timer > 0.0:
		_feedback_timer -= delta
		if _feedback_timer <= 0.0 and feedback_label != null:
			feedback_label.text = ""

	# Ocultar textos de fase en juego normal (solo visibles en modo Debug [F3])
	if phase_label != null:
		phase_label.visible = show_debug_telemetry
		if show_debug_telemetry:
			phase_label.modulate.a = 1.0

	_update_contextual_key_prompt(delta)
	_update_stealth_noise_indicator()


func _build_impact_blur_overlay() -> void:
	var shader_res: Resource = load("res://shaders/impact_hit_blur.gdshader")
	if not (shader_res is Shader):
		return
	_impact_blur_mat = ShaderMaterial.new()
	_impact_blur_mat.shader = shader_res as Shader
	_impact_blur_mat.set_shader_parameter(&"blur_intensity", 0.0)
	_impact_blur_mat.set_shader_parameter(&"chromatic_offset", 0.0)
	_impact_blur_mat.set_shader_parameter(&"vignette_strength", 0.0)
	_impact_blur_mat.set_shader_parameter(&"injury_severity", 0.0)
	_impact_blur_mat.set_shader_parameter(&"heartbeat_pulse", 0.0)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_vec", Vector2.ZERO)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_radial", 0.0)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_strength", 0.0)

	_impact_blur_rect = ColorRect.new()
	_impact_blur_rect.name = "ImpactHitBlurOverlay"
	_impact_blur_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_impact_blur_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_impact_blur_rect.material = _impact_blur_mat
	_impact_blur_rect.color = Color(1.0, 1.0, 1.0, 1.0)
	_impact_blur_rect.visible = false
	add_child(_impact_blur_rect)
	move_child(_impact_blur_rect, 0)


func _build_target_zone_reticle() -> void:
	_target_zone_reticle = TargetZoneArcReticle.new()
	_target_zone_reticle.name = "TargetZoneArcReticle"
	add_child(_target_zone_reticle)
	move_child(_target_zone_reticle, 1)


func trigger_impact_vision_blur(strength: float, chromatic: float = 0.008, vignette: float = 0.45) -> void:
	_blur_intensity = clampf(maxf(_blur_intensity, strength), 0.0, 1.0)
	_blur_chromatic = clampf(maxf(_blur_chromatic, chromatic), 0.0, 0.024)
	_blur_vignette = clampf(maxf(_blur_vignette, vignette), 0.0, 0.95)


func trigger_motion_blur_burst(screen_dir: Vector2, strength: float, radial: float = 0.18) -> void:
	if screen_dir.length_squared() > 0.001:
		_motion_burst_dir = screen_dir.normalized()
	_motion_burst_strength = clampf(maxf(_motion_burst_strength, strength), 0.0, 0.85)
	_motion_burst_radial = clampf(maxf(_motion_burst_radial, radial), 0.0, 0.85)


func _on_player_dodge_started_motion(maneuver: CombatEnums.DodgeManeuver, is_perfect_evade: bool, _threat_attacker: Node3D) -> void:
	var boost: float = 1.18 if is_perfect_evade else 1.0
	match maneuver:
		CombatEnums.DodgeManeuver.SLIP_LEFT:
			trigger_motion_blur_burst(Vector2(-1.0, 0.08), 0.46 * boost, 0.24 * boost)
		CombatEnums.DodgeManeuver.SLIP_RIGHT:
			trigger_motion_blur_burst(Vector2(1.0, 0.08), 0.46 * boost, 0.24 * boost)
		CombatEnums.DodgeManeuver.DUCK:
			trigger_motion_blur_burst(Vector2(0.0, 1.0), 0.42 * boost, 0.22 * boost)
		CombatEnums.DodgeManeuver.STEP_BACK:
			trigger_motion_blur_burst(Vector2(0.0, -0.35), 0.44 * boost, 0.44 * boost)
		_:
			trigger_motion_blur_burst(Vector2(0.75, 0.0), 0.36 * boost, 0.24 * boost)


func _update_impact_blur_overlay(delta: float) -> void:
	if _impact_blur_mat == null:
		return
	_blur_time += delta
	# Recuperación realista progresiva: cuando estás herido la conmoción tarda más en disiparse
	var injury_sev: float = 0.0
	var hb_pulse: float = 0.0
	var lucid_w: float = 0.0
	if _player != null and _player.combat_component != null and _player.combat_component.is_alive():
		injury_sev = _player.get_injury_intensity()
		hb_pulse = _player.get_heartbeat_pulse()
		lucid_w = _player.get_lucidity_weight()

	var real_dt: float = delta / maxf(0.05, Engine.time_scale)
	var decay_rate: float = lerpf(1.30, 0.62, clampf(_blur_intensity + injury_sev * 0.45, 0.0, 1.0)) * lerpf(1.0, 3.2, lucid_w)
	_blur_intensity = move_toward(_blur_intensity, 0.0, decay_rate * real_dt)
	_blur_chromatic = move_toward(_blur_chromatic, 0.0, 0.020 * real_dt)
	_blur_vignette = move_toward(_blur_vignette, 0.0, 0.62 * real_dt)

	_low_hp_pulse_weight = lerpf(_low_hp_pulse_weight, injury_sev, clampf(delta * 5.0, 0.0, 1.0))
	if injury_sev <= 0.001 and _low_hp_pulse_weight < 0.006:
		_low_hp_pulse_weight = 0.0

	# Sincronización 1:1 intensa con el latido cardíaco del protagonista (desenfoque, pulso y túnel dramáticos)
	var beat_drive: float = clampf(hb_pulse * _low_hp_pulse_weight, 0.0, 1.0)
	var eff_blur: float = clampf(maxf(_blur_intensity, _low_hp_pulse_weight * 0.42 + beat_drive * 0.38), 0.0, 0.96)
	var eff_chrom: float = clampf(maxf(_blur_chromatic, _low_hp_pulse_weight * 0.0065 + beat_drive * 0.014), 0.0, 0.032)
	var eff_vig: float = clampf(maxf(_blur_vignette, _low_hp_pulse_weight * 0.56 + beat_drive * 0.36), 0.0, 0.94)

	# Desenfoque de movimiento cinematográfico sutil (velocidad real, sprint, esquive, dash, parkour y giros rápidos de cámara)
	var target_mb_vec: Vector2 = Vector2.ZERO
	var target_mb_radial: float = 0.0
	var target_mb_strength: float = 0.0
	_motion_burst_strength = move_toward(_motion_burst_strength, 0.0, 2.75 * delta)
	_motion_burst_radial = move_toward(_motion_burst_radial, 0.0, 2.55 * delta)

	if _player != null and is_instance_valid(_player) and _player.combat_component != null and _player.combat_component.is_alive():
		var cam: Camera3D = _player.camera_3d if _player.camera_3d != null else get_viewport().get_camera_3d()
		var vel: Vector3 = _player.velocity
		var planar_spd: float = Vector2(vel.x, vel.z).length()
		var is_dash: bool = _player.stickman_animator != null and _player.stickman_animator.is_combat_dash_active()
		var is_vault: bool = _player.env_component != null and _player.env_component.is_vaulting
		var is_dodge_st: bool = _player.combat_component.current_state == CombatEnums.CombatState.DODGING

		# 1. Velocidad de desplazamiento y sprint -> estela radial sutil en periferia (centro nítido)
		var spd_w: float = smoothstep(3.15, 7.20, planar_spd)
		if _player.is_sprinting and planar_spd > 2.6:
			spd_w = maxf(spd_w, smoothstep(2.6, 5.4, planar_spd) * 0.44)
		if is_dash:
			spd_w = maxf(spd_w, 0.62)
		if is_vault:
			spd_w = maxf(spd_w, 0.56)
		target_mb_radial = maxf(spd_w * 0.68, _motion_burst_radial)

		# 2. Proyección direccional de la velocidad del jugador y del giro rápido de cámara al plano de pantalla
		if cam != null:
			var cam_b: Basis = cam.global_transform.basis.orthonormalized()
			var cam_fwd: Vector3 = -cam_b.z
			var cam_right: Vector3 = cam_b.x
			var cam_up: Vector3 = cam_b.y

			# Movimiento lateral/vertical rápido del personaje (dash lateral, esquive, carrera cruzada)
			if planar_spd > 2.8 or is_dash or is_dodge_st or is_vault:
				var vx_scr: float = cam_right.dot(vel)
				var vy_scr: float = -cam_up.dot(vel)
				var screen_vel: Vector2 = Vector2(vx_scr, vy_scr)
				var vel_scale: float = 0.0014 if (is_dash or is_dodge_st or is_vault) else 0.00055
				target_mb_vec += screen_vel * vel_scale

			# Giro rápido de cámara (whip pan sutil solo por encima de 1.8 rad/s)
			if _prev_cam_ready and delta > 0.0005:
				var cam_d: Vector3 = (cam_fwd - _prev_cam_fwd) / delta
				var yaw_rate: float = cam_d.dot(cam_right)
				var pitch_rate: float = -cam_d.dot(cam_up)
				var ang_v: Vector2 = Vector2(yaw_rate, pitch_rate)
				var ang_spd: float = ang_v.length()
				if ang_spd > 1.85:
					var pan_w: float = smoothstep(1.85, 8.5, ang_spd)
					target_mb_vec += (ang_v / ang_spd) * (pan_w * 0.0085)
			_prev_cam_fwd = cam_fwd
			_prev_cam_ready = true
		else:
			_prev_cam_ready = false

		# 3. Ráfaga direccional de esquive / slip / golpe rápido
		if _motion_burst_strength > 0.01:
			target_mb_vec += _motion_burst_dir * (_motion_burst_strength * 0.0145)

		if target_mb_vec.length() > 0.018:
			target_mb_vec = target_mb_vec.normalized() * 0.018

		var dir_strength: float = clampf(target_mb_vec.length() / 0.013, 0.0, 0.82)
		target_mb_strength = clampf(maxf(maxf(spd_w * 0.52, dir_strength), _motion_burst_strength), 0.0, 0.78)
		# Durante Inspiración / Lucidez: añadir desenfoque de movimiento radial leve y fluido en los bordes
		if lucid_w > 0.02:
			target_mb_radial = maxf(target_mb_radial, lucid_w * 0.44)
			target_mb_strength = maxf(target_mb_strength, lucid_w * 0.38)
	else:
		_prev_cam_ready = false

	var mb_alpha_dt: float = 1.0 - exp(-(18.0 if target_mb_strength > _motion_blur_strength else 11.5) * delta)
	_motion_blur_vec = _motion_blur_vec.lerp(target_mb_vec, mb_alpha_dt)
	_motion_blur_radial = lerpf(_motion_blur_radial, target_mb_radial, mb_alpha_dt)
	_motion_blur_strength = lerpf(_motion_blur_strength, target_mb_strength, mb_alpha_dt)
	if target_mb_strength <= 0.001 and _motion_blur_strength < 0.004:
		_motion_blur_strength = 0.0
		_motion_blur_radial = 0.0
		_motion_blur_vec = Vector2.ZERO

	var has_active_fx: bool = eff_blur > 0.003 or eff_vig > 0.003 or _low_hp_pulse_weight > 0.003 or _motion_blur_strength > 0.003 or lucid_w > 0.003
	if _impact_blur_rect != null:
		_impact_blur_rect.visible = has_active_fx
	if not has_active_fx:
		return

	_impact_blur_mat.set_shader_parameter(&"blur_intensity", eff_blur)
	_impact_blur_mat.set_shader_parameter(&"chromatic_offset", eff_chrom)
	_impact_blur_mat.set_shader_parameter(&"vignette_strength", eff_vig)
	_impact_blur_mat.set_shader_parameter(&"injury_severity", _low_hp_pulse_weight)
	_impact_blur_mat.set_shader_parameter(&"heartbeat_pulse", hb_pulse)
	_impact_blur_mat.set_shader_parameter(&"time_sec", _blur_time)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_vec", _motion_blur_vec)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_radial", _motion_blur_radial)
	_impact_blur_mat.set_shader_parameter(&"motion_blur_strength", _motion_blur_strength)
	_impact_blur_mat.set_shader_parameter(&"lucidity_focus", lucid_w)


func _on_player_hit_received_blur(_attacker: Node3D, attack_data: AttackData, hp_dmg: float, _st_dmg: float, was_blocked: bool) -> void:
	var injury_sev: float = _player.get_injury_intensity() if _player != null else 0.0
	if was_blocked:
		# Un bloqueo absorbe casi todo, aunque estando herido se siente más la sacudida
		trigger_impact_vision_blur(0.14 + injury_sev * 0.18, 0.002 + injury_sev * 0.004, 0.14 + injury_sev * 0.16)
		return
	var is_heavy: bool = (attack_data != null and attack_data.attack_type == CombatEnums.AttackType.HEAVY) or hp_dmg >= 16.0
	var strength: float = clampf(0.36 + hp_dmg * 0.028 + (0.24 if is_heavy else 0.0) + injury_sev * 0.26, 0.34, 1.0)
	var chrom: float = clampf(0.005 + strength * 0.016, 0.005, 0.028)
	var vig: float = clampf(0.32 + strength * 0.56, 0.30, 0.94)
	trigger_impact_vision_blur(strength, chrom, vig)
	if is_heavy and injury_sev >= 0.22:
		SoundManager.play_sfx(&"ear_ring", lerpf(-4.5, 1.5, injury_sev), randf_range(0.96, 1.04), 2000)


func _on_player_wall_slam_blur(_victim: Node3D, _wall_node: Node, _hp_bonus: float, _st_bonus: float) -> void:
	trigger_impact_vision_blur(0.90, 0.018, 0.86)


func _on_player_state_changed_blur(_old_state: CombatEnums.CombatState, new_state: CombatEnums.CombatState) -> void:
	if new_state == CombatEnums.CombatState.STRUCTURE_BROKEN:
		trigger_impact_vision_blur(0.84, 0.016, 0.78)
	elif new_state == CombatEnums.CombatState.KNOCKED_DOWN:
		trigger_impact_vision_blur(0.96, 0.020, 0.90)


## El tutorial ya enseña la tecla en grande: mientras tanto, la pastilla inferior se calla.
func set_key_prompt_suppressed(suppressed: bool) -> void:
	_key_prompt_suppressed = suppressed
	if suppressed and _key_prompt_pill != null:
		_key_prompt_pill.visible = false


func _update_contextual_key_prompt(delta: float) -> void:
	if _key_prompt_suppressed:
		return
	if _key_prompt_pill == null or _key_prompt_label == null or _player == null or not is_instance_valid(_player):
		return
	_interact_poll_timer -= delta
	if _interact_poll_timer > 0.0:
		return
	_interact_poll_timer = 0.14

	if _player.combat_component == null or not _player.combat_component.is_alive():
		if _stealth_prompt_enemy != null and is_instance_valid(_stealth_prompt_enemy):
			_stealth_prompt_enemy.set_stealth_finisher_prompt(false)
		_stealth_prompt_enemy = null
		_key_prompt_pill.visible = false
		return

	# Sincronizar el indicador flotante 3D [F] de Noqueo Sigiloso (misma línea gráfica Noir que [E])
	var stealth_cand: Node3D = _player.combat_component.find_stealth_takedown_candidate()
	var stealth_ai: EnemyAIController = stealth_cand as EnemyAIController if stealth_cand is EnemyAIController else null
	if _stealth_prompt_enemy != stealth_ai:
		if _stealth_prompt_enemy != null and is_instance_valid(_stealth_prompt_enemy):
			_stealth_prompt_enemy.set_stealth_finisher_prompt(false)
		_stealth_prompt_enemy = stealth_ai
	if _stealth_prompt_enemy != null and is_instance_valid(_stealth_prompt_enemy):
		_stealth_prompt_enemy.set_stealth_finisher_prompt(true)

	# Solo mostrar el botón mínimo accionable en ese instante ([F] o [E]), sin texto largo
	if _stealth_key_ready or _stealth_prompt_enemy != null:
		_set_key_prompt("F", Color(0.38, 0.96, 0.65, 1.0))
		return

	if _player.combat_component.find_takedown_candidate(Vector3.ZERO) != null:
		_set_key_prompt("F", Color(1.0, 0.82, 0.24, 1.0))
		return

	if _player.env_component != null:
		var has_incoming: bool = _player.dodge_component != null and _player.dodge_component.has_active_incoming_threat()
		if not has_incoming:
			if _player.env_component.has_held_small_prop():
				_set_key_prompt("LMB", Color(0.72, 0.94, 1.0, 0.96))
				return
			var cam: Camera3D = _player.camera_3d if _player.camera_3d != null else get_viewport().get_camera_3d()
			var cam_o: Vector3 = cam.global_position if cam != null else (_player.global_position + Vector3(0.0, 1.55, 0.0))
			var cam_f: Vector3 = (-cam.global_transform.basis.z.normalized()) if cam != null else Vector3.FORWARD
			var aimed_wep: bool = _player.env_component.find_aimed_weapon(cam_o, cam_f, _player.env_component.pickup_radius) != null
			var aimed_prop: bool = _player.env_component.find_aimed_small_prop(cam_o, cam_f, _player.env_component.pickup_radius) != null
			if aimed_wep or aimed_prop:
				_set_key_prompt("E", Color(0.82, 0.92, 1.0, 0.96))
				return
			var kick_hint: StringName = _player.env_component.find_kickable_object_hint()
			if kick_hint != &"":
				_set_key_prompt("Q", Color(0.96, 0.76, 0.34, 0.96))
				return

	_key_prompt_pill.visible = false


func _has_nearby_door() -> bool:
	if _player == null or _player.env_component == null:
		return false
	var r_sq: float = _player.env_component.door_interact_radius * _player.env_component.door_interact_radius
	for node: Node in get_tree().get_nodes_in_group(&"env_door"):
		if node is InteractiveDoor:
			if _player.global_position.distance_squared_to((node as InteractiveDoor).global_position) <= r_sq:
				return true
	return false


func _set_key_prompt(key_char: String, border_col: Color) -> void:
	_key_prompt_label.text = key_char
	_key_prompt_label.modulate = Color(0.98, 0.99, 1.0, 1.0)
	var sb: StyleBoxFlat = _key_prompt_pill.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.border_color = border_col
	_key_prompt_pill.visible = true


## Rectángulos en pantalla de vida, estamina y equilibrio (en ese orden), para señalarlos desde fuera.
func get_vital_bar_rects() -> Array[Rect2]:
	return [_hp_bar.get_global_rect(), _stamina_bar.get_global_rect(), _balance_bar.get_global_rect()]


func _build_cinematic_top_left_hud() -> void:
	# Ocultar las barras legacy grandes y sustituirlas por el HUD táctico Noir ahumado AAA
	if legacy_top_left != null:
		for child_name: String in ["HPLabel", "HPBar", "StaminaLabel", "StaminaBar", "StructureLabel", "StructureBar", "DamageStatusLabel"]:
			var n: Node = legacy_top_left.get_node_or_null(child_name)
			if n is Control:
				(n as Control).visible = false
	if feedback_label != null:
		feedback_label.visible = false

	# Contenedor cristal ahumado esquina superior izquierda
	var hud_plate: PanelContainer = PanelContainer.new()
	hud_plate.name = "MinimalistTopLeftHUD"
	hud_plate.position = Vector2(20.0, 18.0)
	hud_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate_sb: StyleBoxFlat = StyleBoxFlat.new()
	plate_sb.bg_color = Color(0.025, 0.035, 0.048, 0.64)
	plate_sb.border_color = Color(0.58, 0.72, 0.78, 0.30)
	plate_sb.border_width_left = 2
	plate_sb.border_width_top = 1
	plate_sb.border_width_right = 1
	plate_sb.border_width_bottom = 1
	plate_sb.corner_radius_top_left = 4
	plate_sb.corner_radius_top_right = 4
	plate_sb.corner_radius_bottom_left = 4
	plate_sb.corner_radius_bottom_right = 4
	plate_sb.content_margin_left = 10
	plate_sb.content_margin_right = 14
	plate_sb.content_margin_top = 8
	plate_sb.content_margin_bottom = 8
	plate_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	plate_sb.shadow_size = 8
	hud_plate.add_theme_stylebox_override("panel", plate_sb)
	add_child(hud_plate)

	var hud_anchor: HBoxContainer = HBoxContainer.new()
	hud_anchor.add_theme_constant_override("separation", 12)
	hud_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_plate.add_child(hud_anchor)

	_diamond = PlayerSilhouetteDiamond.new()
	hud_anchor.add_child(_diamond)

	var bars_vbox: VBoxContainer = VBoxContainer.new()
	bars_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bars_vbox.add_theme_constant_override("separation", 6)
	bars_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_anchor.add_child(bars_vbox)

	# Fila 1: SALUD con estela de daño retrasada (Sekiro/Sifu)
	var hp_holder: Control = Control.new()
	hp_holder.custom_minimum_size = Vector2(252.0, 12.0)
	hp_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bars_vbox.add_child(hp_holder)

	var trail_fill: StyleBoxFlat = _make_sleek_fill(Color(0.86, 0.22, 0.20, 0.85))
	_hp_trail_bar = _make_sleek_bar(252.0, 12.0, trail_fill, Color(0.55, 0.65, 0.72, 0.50))
	_hp_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_holder.add_child(_hp_trail_bar)

	_hp_fill = _make_sleek_fill(Color(0.94, 0.96, 0.98, 0.98))
	_hp_bar = _make_sleek_bar(252.0, 12.0, _hp_fill, Color(0.0, 0.0, 0.0, 0.0))
	var empty_bg: StyleBoxEmpty = StyleBoxEmpty.new()
	_hp_bar.add_theme_stylebox_override("background", empty_bg)
	_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_holder.add_child(_hp_bar)

	# Fila 2: ESTAMINA delgada en verde salvia luminoso
	_stamina_fill = _make_sleek_fill(Color(0.42, 0.88, 0.64, 0.96))
	_stamina_bar = _make_sleek_bar(188.0, 6.0, _stamina_fill, Color(0.35, 0.58, 0.48, 0.45))
	bars_vbox.add_child(_stamina_bar)

	# Fila 3: EQUILIBRIO (Sekiro) dorado -> naranja -> rojo
	_balance_fill = _make_sleek_fill(Color(0.96, 0.78, 0.26, 0.95))
	_balance_bar = _make_sleek_bar(148.0, 4.0, _balance_fill, Color(0.55, 0.46, 0.24, 0.45))
	bars_vbox.add_child(_balance_bar)

	# Cápsula compacta de arma equipada (oculta a mano limpia)
	_weapon_pill = PanelContainer.new()
	_weapon_pill.visible = false
	_weapon_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wp_sb: StyleBoxFlat = StyleBoxFlat.new()
	wp_sb.bg_color = Color(0.10, 0.14, 0.18, 0.82)
	wp_sb.border_color = Color(0.95, 0.74, 0.28, 0.65)
	wp_sb.border_width_left = 2
	wp_sb.corner_radius_top_left = 3
	wp_sb.corner_radius_top_right = 3
	wp_sb.corner_radius_bottom_left = 3
	wp_sb.corner_radius_bottom_right = 3
	wp_sb.content_margin_left = 6
	wp_sb.content_margin_right = 6
	wp_sb.content_margin_top = 2
	wp_sb.content_margin_bottom = 2
	_weapon_pill.add_theme_stylebox_override("panel", wp_sb)
	bars_vbox.add_child(_weapon_pill)

	_weapon_badge = Label.new()
	_weapon_badge.text = ""
	_weapon_badge.add_theme_font_size_override("font_size", 11)
	_weapon_badge.modulate = Color(0.96, 0.86, 0.55, 0.96)
	_weapon_pill.add_child(_weapon_badge)

	# Indicador compacto de Sigilo y Ruido de Pasos (visible en sigilo o al correr cerca de enemigos desprevenidos)
	_stealth_pill = PanelContainer.new()
	_stealth_pill.visible = false
	_stealth_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st_sb: StyleBoxFlat = StyleBoxFlat.new()
	st_sb.bg_color = Color(0.04, 0.08, 0.07, 0.82)
	st_sb.border_color = Color(0.36, 0.90, 0.62, 0.68)
	st_sb.border_width_left = 2
	st_sb.corner_radius_top_left = 3
	st_sb.corner_radius_top_right = 3
	st_sb.corner_radius_bottom_left = 3
	st_sb.corner_radius_bottom_right = 3
	st_sb.content_margin_left = 6
	st_sb.content_margin_right = 6
	st_sb.content_margin_top = 3
	st_sb.content_margin_bottom = 3
	_stealth_pill.add_theme_stylebox_override("panel", st_sb)
	bars_vbox.add_child(_stealth_pill)

	var st_hb: HBoxContainer = HBoxContainer.new()
	st_hb.add_theme_constant_override("separation", 6)
	st_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stealth_pill.add_child(st_hb)

	_stealth_badge = Label.new()
	_stealth_badge.text = "SIGILO"
	_stealth_badge.add_theme_font_size_override("font_size", 10)
	_stealth_badge.modulate = Color(0.45, 0.96, 0.68, 0.96)
	st_hb.add_child(_stealth_badge)

	_noise_fill = _make_sleek_fill(Color(0.38, 0.94, 0.64, 0.95))
	_noise_bar = _make_sleek_bar(72.0, 4.0, _noise_fill, Color(0.28, 0.44, 0.36, 0.45))
	_noise_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_noise_bar.value = 0.0
	st_hb.add_child(_noise_bar)

	# Botón minimalista contextual inferior-central (solo la tecla [E] o [F] cuando aplica, sin texto extra)
	_key_prompt_pill = PanelContainer.new()
	_key_prompt_pill.name = "MinimalKeyPrompt"
	_key_prompt_pill.visible = false
	_key_prompt_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_key_prompt_pill.anchor_left = 0.5
	_key_prompt_pill.anchor_top = 1.0
	_key_prompt_pill.anchor_right = 0.5
	_key_prompt_pill.anchor_bottom = 1.0
	_key_prompt_pill.offset_left = -19.0
	_key_prompt_pill.offset_top = -74.0
	_key_prompt_pill.offset_right = 19.0
	_key_prompt_pill.offset_bottom = -36.0
	var kp_sb: StyleBoxFlat = StyleBoxFlat.new()
	kp_sb.bg_color = Color(0.025, 0.036, 0.052, 0.88)
	kp_sb.border_color = Color(0.82, 0.90, 0.96, 0.92)
	kp_sb.border_width_left = 2
	kp_sb.border_width_top = 2
	kp_sb.border_width_right = 2
	kp_sb.border_width_bottom = 2
	kp_sb.corner_radius_top_left = 5
	kp_sb.corner_radius_top_right = 5
	kp_sb.corner_radius_bottom_left = 5
	kp_sb.corner_radius_bottom_right = 5
	_key_prompt_pill.add_theme_stylebox_override("panel", kp_sb)
	add_child(_key_prompt_pill)

	_key_prompt_label = Label.new()
	_key_prompt_label.text = "E"
	_key_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_key_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_key_prompt_label.add_theme_font_size_override("font_size", 20)
	_key_prompt_pill.add_child(_key_prompt_label)

	# Micro-recordatorio discreto en esquina inferior derecha
	_f3_pill = PanelContainer.new()
	_f3_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_f3_pill.anchor_left = 1.0
	_f3_pill.anchor_top = 1.0
	_f3_pill.anchor_right = 1.0
	_f3_pill.anchor_bottom = 1.0
	_f3_pill.offset_left = -134.0
	_f3_pill.offset_top = -34.0
	_f3_pill.offset_right = -16.0
	_f3_pill.offset_bottom = -10.0
	var f3_sb: StyleBoxFlat = StyleBoxFlat.new()
	f3_sb.bg_color = Color(0.025, 0.035, 0.048, 0.48)
	f3_sb.border_color = Color(0.55, 0.66, 0.74, 0.20)
	f3_sb.border_width_left = 1
	f3_sb.border_width_top = 1
	f3_sb.border_width_right = 1
	f3_sb.border_width_bottom = 1
	f3_sb.corner_radius_top_left = 4
	f3_sb.corner_radius_top_right = 4
	f3_sb.corner_radius_bottom_left = 4
	f3_sb.corner_radius_bottom_right = 4
	f3_sb.content_margin_left = 8
	f3_sb.content_margin_right = 8
	_f3_pill.add_theme_stylebox_override("panel", f3_sb)
	add_child(_f3_pill)

	var f3_lbl: Label = Label.new()
	f3_lbl.text = "[ESC]  ·  [F3]"
	f3_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	f3_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	f3_lbl.add_theme_font_size_override("font_size", 11)
	f3_lbl.modulate = Color(0.76, 0.84, 0.90, 0.62)
	_f3_pill.add_child(f3_lbl)

	# Barra minimalista superior-central para Duelo contra Jefe (oculta hasta que el Jefe entra en combate)
	_boss_plate = PanelContainer.new()
	_boss_plate.name = "BossMinimalHUD"
	_boss_plate.visible = false
	_boss_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_plate.anchor_left = 0.5
	_boss_plate.anchor_top = 0.0
	_boss_plate.anchor_right = 0.5
	_boss_plate.anchor_bottom = 0.0
	_boss_plate.offset_left = -182.0
	_boss_plate.offset_top = 18.0
	_boss_plate.offset_right = 182.0
	_boss_plate.offset_bottom = 66.0
	var b_sb: StyleBoxFlat = StyleBoxFlat.new()
	b_sb.bg_color = Color(0.03, 0.025, 0.032, 0.72)
	b_sb.border_color = Color(0.86, 0.24, 0.22, 0.45)
	b_sb.border_width_left = 1
	b_sb.border_width_top = 2
	b_sb.border_width_right = 1
	b_sb.border_width_bottom = 1
	b_sb.corner_radius_top_left = 4
	b_sb.corner_radius_top_right = 4
	b_sb.corner_radius_bottom_left = 4
	b_sb.corner_radius_bottom_right = 4
	b_sb.content_margin_left = 12
	b_sb.content_margin_right = 12
	b_sb.content_margin_top = 6
	b_sb.content_margin_bottom = 8
	_boss_plate.add_theme_stylebox_override("panel", b_sb)
	add_child(_boss_plate)

	var boss_vb: VBoxContainer = VBoxContainer.new()
	boss_vb.add_theme_constant_override("separation", 4)
	boss_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_plate.add_child(boss_vb)

	_boss_name_label = Label.new()
	_boss_name_label.text = "EL CARNICERO"
	_boss_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name_label.add_theme_font_size_override("font_size", 11)
	_boss_name_label.modulate = Color(0.95, 0.86, 0.84, 0.92)
	boss_vb.add_child(_boss_name_label)

	var bhp_holder: Control = Control.new()
	bhp_holder.custom_minimum_size = Vector2(338.0, 9.0)
	bhp_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_vb.add_child(bhp_holder)

	_boss_hp_trail_bar = _make_sleek_bar(338.0, 9.0, _make_sleek_fill(Color(0.98, 0.65, 0.25, 0.85)), Color(0.65, 0.30, 0.28, 0.55))
	_boss_hp_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bhp_holder.add_child(_boss_hp_trail_bar)

	_boss_hp_bar = _make_sleek_bar(338.0, 9.0, _make_sleek_fill(Color(0.88, 0.20, 0.20, 0.96)), Color(0.0, 0.0, 0.0, 0.0))
	_boss_hp_bar.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	_boss_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bhp_holder.add_child(_boss_hp_bar)

	_boss_balance_bar = _make_sleek_bar(338.0, 3.0, _make_sleek_fill(Color(0.96, 0.78, 0.28, 0.92)), Color(0.55, 0.45, 0.20, 0.38))
	boss_vb.add_child(_boss_balance_bar)


func _apply_debug_visibility() -> void:
	if legacy_top_left != null:
		legacy_top_left.visible = show_debug_telemetry
		legacy_top_left.position.y = 92.0
	if director_label != null:
		director_label.visible = show_debug_telemetry
	if controls_hint != null:
		controls_hint.visible = show_debug_telemetry
	if phase_label != null:
		phase_label.visible = show_debug_telemetry
		if show_debug_telemetry:
			phase_label.modulate.a = 1.0
	if feedback_label != null:
		feedback_label.visible = show_debug_telemetry


func _make_sleek_bar(width: float, height: float, fill_style: StyleBoxFlat, border_col: Color) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(width, height)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.06, 0.08, 0.74)
	bg.border_color = border_col
	bg.border_width_left = 1
	bg.border_width_top = 1
	bg.border_width_right = 1
	bg.border_width_bottom = 1
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill_style)
	return bar


func _make_sleek_fill(col: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = col
	return sb


func _show_feedback(message: String, color: Color, duration: float = 1.35) -> void:
	# En juego normal NO saturar la pantalla con texto; solo visible si el usuario activa Debug [F3]
	if not show_debug_telemetry:
		return
	_feedback_timer = duration
	if feedback_label != null:
		feedback_label.visible = true
		feedback_label.text = message
		feedback_label.modulate = color


func _on_hp_changed(current: float, maximum: float) -> void:
	var max_v: float = maxf(1.0, maximum)
	var cur_v: float = clampf(current, 0.0, max_v)
	_hp_target_value = cur_v
	if _hp_trail_bar != null:
		_hp_trail_bar.max_value = max_v
		if _hp_trail_value < cur_v:
			_hp_trail_value = cur_v
			_hp_trail_bar.value = cur_v
	if _hp_bar != null:
		_hp_bar.max_value = max_v
		_hp_bar.value = cur_v
		var r: float = cur_v / max_v
		if _hp_fill != null:
			_hp_fill.bg_color = Color(0.95, 0.30, 0.26, 0.98) if r <= 0.28 else Color(0.94, 0.96, 0.98, 0.98)


func _on_stamina_changed(current: float, maximum: float) -> void:
	if _stamina_bar != null:
		_stamina_bar.max_value = maxf(1.0, maximum)
		_stamina_bar.value = clampf(current, 0.0, maximum)
		var ratio: float = current / maxf(1.0, maximum)
		if _stamina_fill != null:
			_stamina_fill.bg_color = Color(0.96, 0.34, 0.26, 0.95) if ratio < 0.22 else Color(0.56, 0.80, 0.64, 0.95)


func _on_structure_changed(current: float, maximum: float) -> void:
	if _balance_bar != null:
		_balance_bar.max_value = maxf(1.0, maximum)
		_balance_bar.value = clampf(current, 0.0, maximum)
		var ratio: float = current / maxf(1.0, maximum)
		if _balance_fill != null:
			if ratio <= 0.30:
				_balance_fill.bg_color = Color(1.0, 0.24, 0.20, 0.98)
			elif ratio <= 0.60:
				_balance_fill.bg_color = Color(1.0, 0.58, 0.16, 0.95)
			else:
				_balance_fill.bg_color = Color(0.95, 0.80, 0.28, 0.92)


func _on_damage_status_changed(new_status: CombatEnums.DamageStatus) -> void:
	if _diamond != null:
		_diamond.set_damage_status(new_status)


func _on_player_balance_lost(direction: CombatEnums.BalanceLossDirection, caused_fall: bool) -> void:
	var dir_txt: String = "ATRÁS"
	match direction:
		CombatEnums.BalanceLossDirection.LEFT:
			dir_txt = "IZQUIERDA"
		CombatEnums.BalanceLossDirection.RIGHT:
			dir_txt = "DERECHA"
		CombatEnums.BalanceLossDirection.FORWARD:
			dir_txt = "ADELANTE"
	if caused_fall:
		_show_feedback("⚠ EQUILIBRIO ROTO — CAÍDA HACIA %s" % dir_txt, Color(1.0, 0.28, 0.24, 1.0), 1.5)
	else:
		_show_feedback("⚠ EQUILIBRIO CRÍTICO — [ESPACIO] Esquivar / [Q] Parry", Color(1.0, 0.72, 0.22, 1.0), 1.4)


func _on_player_body_part_damaged(part: CombatEnums.BodyPart, integrity: float, max_integrity: float, impact_pos: Vector3) -> void:
	var ratio: float = integrity / maxf(1.0, max_integrity)
	var is_hit: bool = impact_pos != Vector3.ZERO
	if _diamond != null:
		_diamond.set_body_part_integrity(part, ratio, is_hit)
	if is_hit and part == CombatEnums.BodyPart.HEAD and ratio < 0.72:
		# Cara/cabeza debilitada amplifica con fuerza la borrosidad y aberración al recibir más golpes faciales
		var head_sev: float = clampf((0.72 - ratio) / 0.72, 0.0, 1.0)
		trigger_impact_vision_blur(lerpf(0.42, 0.98, head_sev), lerpf(0.010, 0.022, head_sev), lerpf(0.55, 0.88, head_sev))
	if is_hit:
		_show_feedback("IMPACTO %s (%d%%)" % [CombatEnums.body_part_to_label(part), int(round(ratio * 100.0))], Color(1.0, 0.66, 0.34, 1.0), 0.95)


func _on_player_pain_state_changed(part: CombatEnums.BodyPart, pain_value: float, _category: CombatEnums.PainCategory, _overall_pain: float) -> void:
	if _diamond == null or _player == null or _player.combat_component == null:
		return
	var integ_r: float = _player.combat_component.get_body_part_ratio(part)
	var pain_r: float = clampf(pain_value / 100.0, 0.0, 1.0)
	var display_r: float = minf(integ_r, clampf(1.0 - pain_r * 0.88, 0.0, 1.0))
	_diamond.set_body_part_integrity(part, display_r, pain_value >= 24.0)


func _on_player_parry_executed(_attacker: Node3D, _attack_data: AttackData) -> void:
	# Un Parry perfecto aclara al instante la visión borrosa y devuelve el foco de combate
	_blur_intensity *= 0.22
	_blur_vignette *= 0.30
	_show_feedback("★ PARRY — ¡EQUILIBRIO RECUPERADO!", Color(0.40, 0.96, 1.0, 1.0), 1.2)


func _on_player_critical_recovery_evade(maneuver: CombatEnums.DodgeManeuver, _attacker: Node3D) -> void:
	_blur_intensity *= 0.28
	_blur_vignette *= 0.35
	var m_txt: String = CombatEnums.dodge_maneuver_to_string(maneuver)
	_show_feedback("★ ESQUIVE CRÍTICO (%s) — +EQUILIBRIO" % m_txt, Color(1.0, 0.84, 0.28, 1.0), 1.2)


func _on_planted_evade_succeeded(maneuver: CombatEnums.DodgeManeuver, _attacker: Node3D) -> void:
	_on_player_dodge_started_motion(maneuver, true, _attacker)
	var name_str: String = CombatEnums.dodge_maneuver_to_string(maneuver)
	_show_feedback("★ ESQUIVE LIMPIO (%s) — ¡CONTRA!" % name_str, Color(0.42, 0.98, 0.68, 1.0), 1.15)


func _on_moveset_changed(new_moveset: MovesetResource) -> void:
	if weapon_label != null and new_moveset != null and not new_moveset.is_weapon_moveset:
		weapon_label.text = "Estilo: %s" % new_moveset.display_name
	if _weapon_badge != null and new_moveset != null and not new_moveset.is_weapon_moveset:
		_weapon_badge.text = ""
	if _weapon_pill != null and new_moveset != null and not new_moveset.is_weapon_moveset:
		_weapon_pill.visible = false


func _on_player_attack_started(attack_data: AttackData, _target: Node3D) -> void:
	if attack_data == null:
		return
	var swing_x: float = -0.85 if attack_data.hitbox_socket in [&"hand_l", &"foot_l"] else 0.85
	var swing_str: float = 0.24 if attack_data.attack_type in [CombatEnums.AttackType.HEAVY, CombatEnums.AttackType.COUNTER] else 0.13
	trigger_motion_blur_burst(Vector2(swing_x, -0.15), swing_str, 0.12 if swing_str > 0.20 else 0.05)
	if not show_debug_telemetry:
		return
	var color: Color = Color(0.92, 0.95, 1.0, 1.0)
	if attack_data.attack_type == CombatEnums.AttackType.HEAVY:
		color = Color(1.0, 0.55, 0.25, 1.0)
	elif attack_data.attack_type == CombatEnums.AttackType.COUNTER:
		color = Color(0.3, 1.0, 0.6, 1.0)
	_show_feedback(attack_data.display_name, color, 0.55)


func _on_weapon_equipped(weapon_name: String, _moveset: MovesetResource, durability: int) -> void:
	if weapon_label != null:
		weapon_label.text = "Arma: %s (%d/%d)" % [weapon_name, durability, durability]
	if _weapon_badge != null:
		_weapon_badge.text = "▸ %s  %d/%d" % [weapon_name.to_upper(), durability, durability]
	if _weapon_pill != null:
		_weapon_pill.visible = true
	_show_feedback("Arma: %s" % weapon_name, Color(1.0, 0.80, 0.30, 1.0), 1.1)


func _on_weapon_durability_changed(weapon_name: String, remaining: int, max_durability: int) -> void:
	if weapon_label != null:
		weapon_label.text = "Arma: %s (%d/%d)" % [weapon_name, remaining, max_durability]
	if _weapon_badge != null:
		_weapon_badge.text = "▸ %s  %d/%d" % [weapon_name.to_upper(), remaining, max_durability]


func _on_weapon_broken(weapon_name: String) -> void:
	if _weapon_badge != null:
		_weapon_badge.text = ""
	if _weapon_pill != null:
		_weapon_pill.visible = false
	_show_feedback("%s rota" % weapon_name, Color(1.0, 0.48, 0.36, 1.0), 1.2)


func _on_phase_changed(_old_phase: CombatEnums.StagePhase, _new_phase: CombatEnums.StagePhase, banner_text: String) -> void:
	if phase_label != null:
		phase_label.text = banner_text
		phase_label.modulate.a = 1.0
		_phase_banner_timer = 4.2


func _on_wave_spawned(wave_name: String, spawned_count: int) -> void:
	_show_feedback("%s (+%d)" % [wave_name, spawned_count], Color(1.0, 0.56, 0.32, 1.0), 1.8)


func _on_boss_duel_activated(boss: EnemyAIController, _was_provoked_early: bool) -> void:
	if boss == null or not is_instance_valid(boss) or boss.combat_component == null:
		return
	_active_boss = boss
	if _boss_name_label != null and boss.stats != null:
		_boss_name_label.text = boss.stats.display_name.to_upper()
	var cc: CombatComponent = boss.combat_component
	_boss_hp_target_val = cc.current_hp
	_boss_hp_trail_val = cc.current_hp
	if _boss_hp_bar != null:
		_boss_hp_bar.max_value = maxf(1.0, cc.max_hp)
		_boss_hp_bar.value = cc.current_hp
	if _boss_hp_trail_bar != null:
		_boss_hp_trail_bar.max_value = maxf(1.0, cc.max_hp)
		_boss_hp_trail_bar.value = cc.current_hp
	if _boss_balance_bar != null:
		_boss_balance_bar.max_value = maxf(1.0, cc.max_structure)
		_boss_balance_bar.value = cc.current_structure
	if not cc.hp_changed.is_connected(_on_boss_hp_changed):
		cc.hp_changed.connect(_on_boss_hp_changed)
	if not cc.structure_changed.is_connected(_on_boss_structure_changed):
		cc.structure_changed.connect(_on_boss_structure_changed)
	if not cc.died.is_connected(_on_boss_died):
		cc.died.connect(_on_boss_died)
	if _boss_plate != null:
		_boss_plate.visible = true


func _on_boss_hp_changed(current: float, maximum: float) -> void:
	var max_v: float = maxf(1.0, maximum)
	var cur_v: float = clampf(current, 0.0, max_v)
	_boss_hp_target_val = cur_v
	if _boss_hp_trail_bar != null:
		_boss_hp_trail_bar.max_value = max_v
		if _boss_hp_trail_val < cur_v:
			_boss_hp_trail_val = cur_v
			_boss_hp_trail_bar.value = cur_v
	if _boss_hp_bar != null:
		_boss_hp_bar.max_value = max_v
		_boss_hp_bar.value = cur_v


func _on_boss_structure_changed(current: float, maximum: float) -> void:
	if _boss_balance_bar != null:
		var max_v: float = maxf(1.0, maximum)
		var cur_v: float = clampf(current, 0.0, max_v)
		_boss_balance_bar.max_value = max_v
		_boss_balance_bar.value = cur_v
		var fill_sb: StyleBoxFlat = _boss_balance_bar.get_theme_stylebox("fill") as StyleBoxFlat
		if fill_sb != null:
			var ratio: float = cur_v / max_v
			# Cuando el Jefe entra en bajo equilibrio (<= 38%), la barra cambia a cian luminoso (ataques suaves bloqueables)
			if ratio <= EnemyAIController.BOSS_LOW_BALANCE_THRESHOLD:
				fill_sb.bg_color = Color(0.32, 0.94, 1.0, 0.96)
			else:
				fill_sb.bg_color = Color(0.96, 0.78, 0.28, 0.92)


func _on_boss_died(_victim: Node3D) -> void:
	_active_boss = null
	if _boss_plate != null:
		_boss_plate.visible = false


func _on_tokens_changed(active_tokens: int, max_tokens: int, total_enemies: int) -> void:
	if director_label == null:
		return
	var defeated: int = _stage_manager.get_total_defeated() if _stage_manager != null else 0
	var expected: int = _stage_manager.get_total_expected() if _stage_manager != null else total_enemies
	director_label.text = "Tokens: %d / %d | Activos: %d | Derrotados: %d / %d" % [
		active_tokens,
		max_tokens,
		total_enemies,
		defeated,
		expected,
	]


func _on_visible_threats_updated(visible_count: int, primary_info: Dictionary) -> void:
	if threat_label == null:
		return
	if primary_info.is_empty():
		threat_label.text = "Amenaza: Ninguna (%d visibles)" % visible_count
		threat_label.modulate = Color(0.75, 0.8, 0.88, 0.85)
		return
	var target_name: String = str(primary_info.get("display_name", "Rival"))
	var tier: String = str(primary_info.get("threat_tier", "MEDIA"))
	var dist: float = float(primary_info.get("distance", 0.0))
	threat_label.text = "Fijado: %s [%s • %.1fm]" % [target_name, tier, dist]


func _on_dodge_failed(_maneuver: CombatEnums.DodgeManeuver, fail_reason: String) -> void:
	_show_feedback("✕ %s" % fail_reason, Color(1.0, 0.32, 0.28, 1.0), 1.0)


func _on_arkham_counter_executed(_target: Node3D, plan: Dictionary) -> void:
	var title: String = str(plan.get("title", "LLAVE"))
	var color: Color = plan.get("accent_color", Color(0.32, 0.94, 1.0, 1.0)) as Color
	_show_feedback("★ %s" % title, color, 1.15)


func _on_situation_updated(sit: Dictionary) -> void:
	if situation_label == null:
		return
	var l_txt: String = "IZQ ✓" if bool(sit.get("left_clear", true)) else "IZQ PARED"
	var r_txt: String = "DER ✓" if bool(sit.get("right_clear", true)) else "DER PARED"
	var b_txt: String = "ATRÁS ✓" if bool(sit.get("back_clear", true)) else "ATRÁS PARED"
	situation_label.text = "%s\nEspacio: %s • %s • %s" % [_surround_summary, l_txt, r_txt, b_txt]


func _on_surround_context_updated(context: Dictionary) -> void:
	var formation: CombatEnums.GuardFormation = context.get("formation", CombatEnums.GuardFormation.RELAXED) as CombatEnums.GuardFormation
	var nearby: int = int(context.get("nearby_count", 0))
	_surround_summary = "Postura: %s (%d cerca)" % [CombatEnums.guard_formation_to_label(formation), nearby]
	if formation == CombatEnums.GuardFormation.SURROUNDED_360 and _last_guard_formation != CombatEnums.GuardFormation.SURROUNDED_360:
		_show_feedback("⚠ RODEADO — Guardia 360°", Color(1.0, 0.64, 0.26, 1.0), 1.3)
	_last_guard_formation = formation


func _update_stealth_noise_indicator() -> void:
	if _stealth_pill == null or _player == null or not is_instance_valid(_player):
		return
	var in_combat: bool = CombatDirector != null and CombatDirector.get_active_enemy_count() > 0
	var noise_v: float = _player.get_noise_level()
	var show_ind: bool = (not in_combat) and (_player.is_stealthing or noise_v >= 0.48)
	_stealth_pill.visible = show_ind
	if not show_ind:
		return
	if _noise_bar != null:
		_noise_bar.value = clampf(noise_v * 100.0, 0.0, 100.0)
	if _stealth_badge != null and _noise_fill != null:
		if _player.is_stealthing:
			if _player.is_stealth_fast:
				_stealth_badge.text = "SIGILO RÁPIDO"
				_stealth_badge.modulate = Color(0.70, 0.96, 0.50, 0.98)
				_noise_fill.bg_color = Color(0.75, 0.92, 0.36, 0.95)
			else:
				_stealth_badge.text = "OCULTO"
				_stealth_badge.modulate = Color(0.40, 0.96, 0.68, 0.98)
				_noise_fill.bg_color = Color(0.36, 0.94, 0.64, 0.95)
		else:
			_stealth_badge.text = "RUIDO" if noise_v >= 0.80 else "PASOS"
			_stealth_badge.modulate = Color(1.0, 0.42, 0.28, 0.98) if noise_v >= 0.80 else Color(0.98, 0.80, 0.36, 0.96)
			_noise_fill.bg_color = Color(1.0, 0.34, 0.24, 0.96) if noise_v >= 0.80 else Color(0.98, 0.78, 0.30, 0.95)


func _on_stealth_state_changed(_is_stealth: bool, stealth_target_ready: bool) -> void:
	_stealth_key_ready = stealth_target_ready
