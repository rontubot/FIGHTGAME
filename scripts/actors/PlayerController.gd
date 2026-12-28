class_name PlayerController
extends FighterBase
## Controlador del protagonista (Simulador de Combate y Sigilo):
## - Cámara cercana inmersiva sobre el hombro/espalda con micro-sacudida física de impacto.
## - El cuerpo sigue siempre la orientación del mouse (juego de pies exacto y puntos ciegos).
## - Modo Sigilo (`C`/`Ctrl` cuando no estás detectado) + Noqueo Sigiloso (`F`) por la espalda.
## - Retroceso tambaleante defensivo en la ventana de recuperación de `STUNNED`.

signal environment_action_performed(action_group: StringName)
signal stealth_state_changed(is_stealth: bool, stealth_target_ready: bool)

@export_group("Immersive Over-the-Shoulder Camera")
@export var mouse_sensitivity: float = 0.0028
@export var min_pitch_deg: float = -58.0
@export var max_pitch_deg: float = 30.0
@export var body_follow_mouse_speed: float = 22.0
@export var proximity_focus_assist_strength: float = 1.55
@export var exploration_camera_distance: float = 2.42
@export var combat_camera_distance: float = 1.76

@export_group("Grounded Footwork & Stealth")
@export var acceleration: float = 18.0
@export var friction: float = 19.0
@export var combat_footwork_speed_scale: float = 0.86
@export var sprint_speed: float = 5.15
@export var sprint_stamina_cost_per_sec: float = 8.5
@export var stealth_move_speed: float = 2.65
@export var stealth_fast_speed: float = 3.55
@export var stagger_retreat_speed: float = 1.25

@export_group("Combat Directional Dash (Shift Tap)")
@export var combat_dash_speed: float = 6.45
@export var combat_dash_duration: float = 0.36
@export var combat_dash_cooldown: float = 0.38
@export var shift_sprint_hold_threshold: float = 0.24

@onready var camera_pivot: Node3D = $CameraPivot
@onready var spring_arm: SpringArm3D = $CameraPivot/SpringArm3D
@onready var camera_3d: Camera3D = $CameraPivot/SpringArm3D/Camera3D

var is_exploration_mode: bool = true
var is_sprinting: bool = false
var is_stealth_fast: bool = false
var _current_noise_level: float = 0.0
var _last_safe_grounded_pos: Vector3 = Vector3.ZERO
var _has_safe_grounded_pos: bool = false
var _camera_pitch: float = -0.18
var _camera_tween: Tween = null
var _fov_tween: Tween = null
var _base_camera_fov: float = 62.0
var _mouse_idle_timer: float = 0.0
var _situation_poll_timer: float = 0.0
var _camera_shake: float = 0.0
var _camera_base_offset: Vector3 = Vector3(0.32, 1.52, 0.0)
var _exploration_camera_offset: Vector3 = Vector3(0.32, 1.52, 0.0)
var _combat_camera_offset: Vector3 = Vector3(0.38, 1.48, 0.0)
var _aim_selected_target: Node3D = null
var _aim_selected_height: CombatEnums.AttackHeight = CombatEnums.AttackHeight.HIGH
var _breath_timer: float = 1.6
var _injury_intensity: float = 0.0
var _lucidity_weight: float = 0.0
var _cardiac_phase: float = 0.0
var _cardiac_lub_fired: bool = false
var _cardiac_dub_fired: bool = false
var _heartbeat_pulse: float = 0.0
var _wounded_sway_time: float = 0.0
var _space_hold_time: float = 0.0
var _shift_hold_time: float = 0.0
var _shift_started_in_combat: bool = false
var _combat_dash_timer: float = 0.0
var _combat_dash_duration_active: float = 0.34
var _combat_dash_cooldown_timer: float = 0.0
var _combat_dash_world_dir: Vector3 = Vector3.ZERO
var _combat_dash_local_dir: Vector2 = Vector2.ZERO
var _combat_dash_lead_step_done: bool = false
var _combat_dash_trail_step_done: bool = false
var input_blocked_by_ui: bool = false
var suppress_combat_actions: bool = false
## Escenas guiadas (tutorial): con `input_blocked_by_ui` activo, el cuerpo camina solo a esta velocidad y sigue a la cámara.
var scripted_walk_velocity: Vector3 = Vector3.ZERO
var scripted_control: bool = false
## Hacia dónde mira el cuerpo mientras va guiado; cero = hacia donde mira la cámara.
var scripted_facing: Vector3 = Vector3.ZERO
## Filtro opcional de acciones (`func(event) -> bool`): si devuelve false, esa pulsación se ignora. La cámara nunca se filtra.
var input_gate: Callable = Callable()
var _platform_push_timer: float = 0.0
var _sprint_cam_phase: float = 0.0
var _prev_visual_yaw_cam: float = 0.0
var _turn_cam_bank_deg: float = 0.0
var _shift_consumed_parkour: bool = false
var _shift_key_down: bool = false
var _shift_pressed_msec: int = 0


func _ready() -> void:
	actor_group = &"player"
	opponent_group = &"enemies"
	super._ready()
	CombatDirector.set_player(self)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if camera_pivot != null:
		_camera_base_offset = camera_pivot.position
		_exploration_camera_offset = camera_pivot.position
		_combat_camera_offset = Vector3(camera_pivot.position.x + 0.06, camera_pivot.position.y - 0.04, camera_pivot.position.z)
		camera_pivot.rotation.x = _camera_pitch
	if camera_3d != null:
		_base_camera_fov = camera_3d.fov
	if combat_component != null:
		combat_component.camera_impact_impulse.connect(_on_camera_impact_impulse)
		combat_component.counter_slowmo_triggered.connect(_on_counter_slowmo_triggered)
		combat_component.lucidity_focus_triggered.connect(_on_lucidity_focus_triggered)
		combat_component.leg_stumble_triggered.connect(_on_player_leg_stumble)
	if env_component != null:
		env_component.obstacle_bumped.connect(_on_obstacle_bumped)
	if stickman_animator != null and not stickman_animator.footstep_planted.is_connected(_on_player_footstep_noise):
		stickman_animator.footstep_planted.connect(_on_player_footstep_noise)
	_last_safe_grounded_pos = global_position
	_has_safe_grounded_pos = true


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_PAUSED,
		NOTIFICATION_UNPAUSED,
		NOTIFICATION_EXIT_TREE,
	]:
		_force_release_sprint_state(true)


func _input(event: InputEvent) -> void:
	# Rastrear estrictamente Shift en _input (antes de cualquier UI):
	# - Solo se activa al recibir una pulsación real de Shift (jamás se reactiva por eventos de mouse/modificadores viejos).
	# - Al soltar Shift o al llegar cualquier evento sin modificador Shift, corta sprint inmediatamente y libera la acción.
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.keycode == KEY_SHIFT or ke.physical_keycode == KEY_SHIFT or ke.is_action(&"sprint"):
			if ke.pressed:
				if not get_tree().paused and not input_blocked_by_ui:
					if not _shift_key_down:
						_shift_pressed_msec = Time.get_ticks_msec()
					_shift_key_down = true
			else:
				_shift_key_down = false
				is_sprinting = false
				if stickman_animator != null:
					stickman_animator.set_sprinting(false)
			return
	if event is InputEventWithModifiers:
		var mod_ev: InputEventWithModifiers = event as InputEventWithModifiers
		if not mod_ev.shift_pressed:
			var is_mouse_motion: bool = event is InputEventMouseMotion
			var recent_press: bool = is_mouse_motion and (Time.get_ticks_msec() - _shift_pressed_msec) < 60
			if not recent_press and (_shift_key_down or is_sprinting or Input.is_action_pressed(&"sprint")):
				_force_release_sprint_state(true)


func _force_release_sprint_state(clear_hold_time: bool = true) -> void:
	_shift_key_down = false
	is_sprinting = false
	_shift_consumed_parkour = false
	if clear_hold_time:
		_shift_hold_time = 0.0
		_shift_started_in_combat = false
	if Input.is_action_pressed(&"sprint"):
		Input.action_release(&"sprint")
	if stickman_animator != null:
		stickman_animator.set_sprinting(false)


func is_sprint_input_held() -> bool:
	return _is_sprint_held()


func _is_sprint_held() -> bool:
	if get_tree().paused or input_blocked_by_ui:
		if _shift_key_down or is_sprinting or Input.is_action_pressed(&"sprint"):
			_force_release_sprint_state(true)
		return false
	var phys_down: bool = Input.is_physical_key_pressed(KEY_SHIFT) and Input.is_key_pressed(KEY_SHIFT)
	var act_down: bool = Input.is_action_pressed(&"sprint")
	if not _shift_key_down or not phys_down or not act_down:
		if _shift_key_down or is_sprinting or act_down:
			_force_release_sprint_state(true)
		return false
	return true


func _unhandled_input(event: InputEvent) -> void:
	if get_tree().paused or input_blocked_by_ui:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if camera_pivot != null:
			camera_pivot.rotate_y(-mm.relative.x * mouse_sensitivity)
			_camera_pitch = clampf(
				_camera_pitch - mm.relative.y * mouse_sensitivity,
				deg_to_rad(min_pitch_deg),
				deg_to_rad(max_pitch_deg)
			)
			camera_pivot.rotation.x = _camera_pitch
			if mm.relative.length_squared() > 0.25:
				_mouse_idle_timer = 0.0

	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return

	if combat_component == null or not combat_component.is_alive():
		return
	if suppress_combat_actions:
		# Incluso en Modo Constructor [B], permitir subir plataformas con [Shift]
		if event.is_action_pressed(&"sprint") and not event.is_echo():
			_try_start_shift_parkour()
		return

	if input_gate.is_valid() and not bool(input_gate.call(event)):
		return

	var aim_dir: Vector3 = _get_mouse_look_forward()

	if event.is_action_pressed(&"attack_light"):
		_exit_stealth()
		if env_component != null and env_component.has_held_small_prop():
			env_component.try_throw_held_small_prop(_get_aim_target_world_position())
			environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_THROWABLE)
			return
		_update_mouse_aim_targeting()
		var strike_dir_l: Vector3 = (-camera_3d.global_transform.basis.z.normalized()) if camera_3d != null else aim_dir
		combat_component.request_light_attack(strike_dir_l, int(_aim_selected_height), _aim_selected_target)
	elif event.is_action_pressed(&"attack_heavy"):
		_exit_stealth()
		if env_component != null and env_component.has_held_small_prop():
			env_component.try_throw_held_small_prop(_get_aim_target_world_position())
			environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_THROWABLE)
			return
		_update_mouse_aim_targeting()
		var strike_dir_h: Vector3 = (-camera_3d.global_transform.basis.z.normalized()) if camera_3d != null else aim_dir
		combat_component.request_heavy_attack(strike_dir_h, int(_aim_selected_height), _aim_selected_target)
	elif event.is_action_pressed(&"throw_weapon"):
		# Ruedita del mouse: lanza el objeto pequeño agarrado, el arma equipada o patea/lanza si está muy cerca
		_exit_stealth()
		var target_pos: Vector3 = _get_aim_target_world_position()
		if env_component != null:
			if env_component.has_held_small_prop() and env_component.try_throw_held_small_prop(target_pos):
				environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_THROWABLE)
			elif env_component.try_throw_equipped_weapon(target_pos):
				environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_WEAPON)
			elif env_component.try_use_nearest_throwable_toward(target_pos):
				environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_THROWABLE)
	elif event.is_action_pressed(&"interact_pickup"):
		# PRIORIDAD 1: Contraataque `[E]` siempre gana en combate si un NPC ataca y el jugador pulsa [E] a tiempo.
		# (Solo en ese caso —si además hay un objeto/superficie adyacente— ejecutará el ataque ambiental con el entorno.)
		if not combat_component.try_arkham_counter():
			var visible_target: Node3D = combat_component.find_soft_lock_target(aim_dir, 7.0)
			if env_component != null and env_component.has_held_small_prop():
				env_component.try_throw_held_small_prop(_get_aim_target_world_position())
				environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_THROWABLE)
			else:
				var cam_orig: Vector3 = camera_3d.global_position if camera_3d != null else (global_position + Vector3(0.0, 1.55, 0.0))
				var cam_fwd: Vector3 = (-camera_3d.global_transform.basis.z.normalized()) if camera_3d != null else aim_dir
				var action: StringName = env_component.try_contextual_interact(visible_target, _get_camera_relative_input(), cam_orig, cam_fwd)
				if action != &"":
					environment_action_performed.emit(action)
				elif CombatDirector.get_active_enemy_count() > 0:
					# Penaliza spamear [E] al vacío en combate cuando no hay ataque entrante ni objeto apuntado
					combat_component.trigger_counter_whiff()
	elif event.is_action_pressed(&"dodge"):
		# Toque rápido de [ESPACIO]: esquive situacional de boxeo (Slip / Duck / Pull-Back).
		# Mantener [ESPACIO] > 0.22s entra suavemente en Guardia Plantada.
		if is_stealthing:
			_exit_stealth()
		_space_hold_time = 0.0
		var raw_wasd: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
		combat_component.request_smart_tap_dodge(raw_wasd)
	elif event.is_action_pressed(&"dodge_duck"):
		# Si no hay combate activo detectado, C/Ctrl alterna Modo Sigilo real;
		# en combate activo ejecuta Bob & Weave (Duck) de boxeo.
		if CombatDirector.get_active_enemy_count() == 0:
			set_stealth_enabled(not is_stealthing)
		else:
			combat_component.request_duck()
	elif event.is_action_pressed(&"sprint") and not event.is_echo():
		# [Shift] = Parkour / Escalada de cornisas (hasta 3.15m) + Dash explosivo (en combate o toque rápido en exploración):
		_shift_hold_time = 0.0
		_shift_started_in_combat = is_in_combat_posture()
		_shift_consumed_parkour = _try_start_shift_parkour()
		if not _shift_consumed_parkour:
			if _shift_started_in_combat:
				_try_start_combat_dash()
	elif event.is_action_released(&"sprint"):
		# En exploración, un toque rápido de [Shift] (< 0.22s) sin obstáculo lanza un Dash atlético explosivo!
		if not _shift_consumed_parkour and not _shift_started_in_combat and _shift_hold_time > 0.0 and _shift_hold_time < 0.22:
			_try_start_combat_dash()
		_force_release_sprint_state(true)
	elif event.is_action_pressed(&"takedown"):
		# Prioridad: Noqueo Sigiloso si hay un NPC desprevenido cerca; si no, Remate KO de combate
		if not combat_component.try_stealth_takedown():
			_exit_stealth()
			combat_component.try_takedown(aim_dir)


func _physics_process(delta: float) -> void:
	_mouse_idle_timer += delta
	_situation_poll_timer -= delta
	_combat_dash_cooldown_timer = maxf(0.0, _combat_dash_cooldown_timer - delta)
	_current_noise_level = move_toward(_current_noise_level, 0.0, 1.85 * delta)
	_update_wounded_cardiac_state(delta)
	_update_camera_shake(delta)
	_update_protagonist_breathing(delta)

	# Seguro anti-vacío global: si alguna física anómala arrojase al jugador al abismo, rescatarlo al último suelo firme
	if is_on_floor() and (env_component == null or not env_component.is_vaulting) and global_position.y > -1.2:
		_last_safe_grounded_pos = global_position
		_has_safe_grounded_pos = true
	elif global_position.y < -6.5 and _has_safe_grounded_pos:
		global_position = _last_safe_grounded_pos + Vector3(0.0, 0.28, 0.0)
		velocity = Vector3.ZERO

	if combat_component == null or not combat_component.is_alive():
		_force_release_sprint_state(true)
		_combat_dash_timer = 0.0
		if stickman_animator != null and stickman_animator.is_combat_dash_active():
			stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)
		apply_gravity(delta)
		move_and_slide()
		return

	if input_blocked_by_ui:
		_force_release_sprint_state(true)
		combat_component.set_guarding(false, false)
		if scripted_control:
			_update_combat_readiness()
			if combat_component.can_move():
				if scripted_facing.length_squared() > 0.001:
					turn_visual_to_yaw(atan2(-scripted_facing.x, -scripted_facing.z), body_follow_mouse_speed, delta)
				else:
					_align_body_to_mouse(delta)
			_update_combat_camera_zoom(delta)
		drive_planar(scripted_walk_velocity if scripted_control and combat_component.can_move() else Vector3.ZERO, 14.0, delta)
		apply_gravity(delta)
		move_and_slide()
		update_locomotion_animation(velocity)
		return

	# Si el combate se activó (nos detectaron), salir de sigilo automáticamente
	if is_stealthing and CombatDirector.get_active_enemy_count() > 0:
		_exit_stealth()

	# Control estricto de [Shift]: jamás permite que is_sprinting quede activo si Shift no está presionado ahora mismo
	var sprint_held_now: bool = _is_sprint_held()
	if sprint_held_now:
		_shift_hold_time += delta
	else:
		_shift_hold_time = 0.0
		_shift_started_in_combat = false
		if is_sprinting:
			is_sprinting = false
		if stickman_animator != null and stickman_animator.is_sprinting_active():
			stickman_animator.set_sprinting(false)

	# Si el paso rápido de combate fue interrumpido (golpe recibido, ataque encadenado, etc.), limpiar estado
	if _combat_dash_timer > 0.0 and combat_component.current_state != CombatEnums.CombatState.DODGING:
		_combat_dash_timer = 0.0
		if stickman_animator != null:
			stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)

	# Guardia alta de boxeo sostenida con Q (si no está ya en Guardia Plantada con Espacio)
	var plant_pressed: bool = Input.is_action_pressed(&"dodge")
	if plant_pressed:
		_space_hold_time += delta
	else:
		_space_hold_time = 0.0
	if combat_component.current_state not in [
		CombatEnums.CombatState.DODGING,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.COUNTER_WHIFF,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
	]:
		var guard_pressed: bool = (not suppress_combat_actions) and Input.is_action_pressed(&"guard") and not plant_pressed
		var guard_just_pressed: bool = (not suppress_combat_actions) and Input.is_action_just_pressed(&"guard") and not plant_pressed
		if guard_just_pressed and env_component != null and (dodge_component == null or not dodge_component.has_active_incoming_threat()):
			var aim_fwd_q: Vector3 = _get_mouse_look_forward()
			var lock_t_q: Node3D = combat_component.find_soft_lock_target(aim_fwd_q, 7.5)
			var kick_res: StringName = env_component.try_kick_nearby_object(_get_aim_target_world_position(), lock_t_q)
			if kick_res != &"":
				if is_stealthing:
					_exit_stealth()
				environment_action_performed.emit(kick_res)
				guard_pressed = false
				guard_just_pressed = false
		if guard_pressed and is_stealthing:
			_exit_stealth()
		combat_component.set_guarding(guard_pressed, guard_just_pressed)

	_apply_proximity_threat_focus_assist(delta)

	# El cuerpo del jugador sigue hacia donde apunta el mouse (salvo durante sprint, parkour frontal, llave o remate)
	var vault_locks_facing: bool = (
		env_component != null
		and env_component.is_vaulting
		and env_component.active_vault_style not in [&"parkour_back_vault", &"parkour_side_slide_l", &"parkour_side_slide_r"]
	)
	if not is_sprinting and not vault_locks_facing and combat_component.current_state not in [
		CombatEnums.CombatState.TAKEDOWN_ATTACKER,
		CombatEnums.CombatState.COUNTERING,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
	]:
		_align_body_to_mouse(delta)

	apply_gravity(delta)

	# MODO GUARDIA PLANTADA (`[ ESPACIO ]` mantenido >= 0.22s + `WASD`):
	# Un toque rápido ejecuta solo la finta/esquive situacional; mantenerlo planta los pies y cierra guardia.
	var holding_plant: bool = (
		plant_pressed
		and _space_hold_time >= 0.22
		and _combat_dash_timer <= 0.0
		and not is_stealthing
		and combat_component.can_move()
		and not env_component.is_vaulting
		and dodge_component != null
	)

	if holding_plant:
		is_sprinting = false
		if stickman_animator != null:
			stickman_animator.set_sprinting(false)
		combat_component.set_planted_slip_state(true)
		var raw_wasd: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
		var active_lean: bool = dodge_component.update_planted_stance(true, raw_wasd, delta)
		if active_lean:
			combat_component.drain_stamina(4.0 * delta)
		# Frenar pies en seco para mantener base firme estática
		drive_planar(Vector3.ZERO, friction * 1.8, delta)
		move_and_slide()
		update_locomotion_animation(Vector3.ZERO)
		_update_player_status_card_tag(true, dodge_component.planted_lean)
	else:
		if dodge_component != null and dodge_component.is_planted_stance:
			dodge_component.update_planted_stance(false, Vector2.ZERO, delta)
		combat_component.set_planted_slip_state(false)

		if _combat_dash_timer > 0.0 and not env_component.is_vaulting and combat_component.current_state == CombatEnums.CombatState.DODGING:
			# Paso real en 2 tiempos de boxeo (impulso -> zancada del pie adelantado -> recogida y frenada firme)
			is_sprinting = false
			_combat_dash_timer = maxf(0.0, _combat_dash_timer - delta)
			var dash_u: float = clampf(1.0 - (_combat_dash_timer / maxf(0.05, _combat_dash_duration_active)), 0.0, 1.0)
			# Curva biomecánica de pisada (adiós efecto patinaje en hielo):
			# 0.00-0.16 arranca empujando, 0.16-0.58 lleva el paso, 0.58-1.00 planta y frena en seco sobre los pies
			var speed_curve: float = 0.0
			if dash_u < 0.16:
				speed_curve = lerpf(0.28, 1.08, smoothstep(0.0, 1.0, dash_u / 0.16))
			elif dash_u < 0.58:
				speed_curve = lerpf(1.08, 0.84, smoothstep(0.0, 1.0, (dash_u - 0.16) / 0.42))
			else:
				speed_curve = lerpf(0.84, 0.06, pow((dash_u - 0.58) / 0.42, 1.25))

			var leg_mult: float = combat_component.get_leg_speed_multiplier()
			var stam_fat_dash: float = combat_component.get_stamina_fatigue_factor()
			var dash_leg_scale: float = lerpf(0.68, 1.0, clampf((leg_mult - 0.56) / 0.44, 0.0, 1.0))
			var dash_stam_scale: float = lerpf(1.0, 0.72, stam_fat_dash)
			var wound_dash_scale: float = lerpf(1.0, 0.84, _injury_intensity)
			var dir_scale: float = 0.90 if _combat_dash_local_dir.y < -0.5 else 1.0
			var dash_vel: Vector3 = _combat_dash_world_dir * (combat_dash_speed * speed_curve * dash_leg_scale * dash_stam_scale * wound_dash_scale * dir_scale)
			velocity.x = dash_vel.x
			velocity.z = dash_vel.z
			update_door_push_interaction(dash_vel, delta)
			move_and_slide()
			_handle_dynamic_object_collisions(dash_vel, true)
			update_locomotion_animation(velocity)
			if stickman_animator != null:
				stickman_animator.set_sprinting(false)
				stickman_animator.set_combat_dash_pose(_combat_dash_timer > 0.0, _combat_dash_local_dir, dash_u)
				# Sonido real de doble pisada (tap-tap) sincronizado con el apoyo del pie guía y el pie trasero
				if not _combat_dash_lead_step_done and dash_u >= 0.46:
					_combat_dash_lead_step_done = true
					var lead_is_left: bool = (_combat_dash_local_dir.x < -0.25) or (absf(_combat_dash_local_dir.x) <= 0.25 and _combat_dash_local_dir.y >= -0.25)
					stickman_animator.footstep_planted.emit(lead_is_left, 0.95)
				if not _combat_dash_trail_step_done and dash_u >= 0.80:
					_combat_dash_trail_step_done = true
					var trail_is_left: bool = not ((_combat_dash_local_dir.x < -0.25) or (absf(_combat_dash_local_dir.x) <= 0.25 and _combat_dash_local_dir.y >= -0.25))
					stickman_animator.footstep_planted.emit(trail_is_left, 0.65)
		else:
			if stickman_animator != null and stickman_animator.is_combat_dash_active():
				stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)

			if not combat_component.can_move() or env_component.is_vaulting:
				update_door_push_interaction(Vector3.ZERO, delta)

			if combat_component.can_move() and not env_component.is_vaulting:
				var move_dir: Vector3 = _get_camera_relative_input()
				if combat_component.is_slip_approaching():
					is_sprinting = false
					if stickman_animator != null:
						stickman_animator.set_sprinting(false)
					var sa_target: Node3D = combat_component.get_slip_approach_target()
					var cancelled_by_back: bool = false
					if sa_target != null and is_instance_valid(sa_target):
						var to_sa: Vector3 = sa_target.global_position - global_position
						to_sa.y = 0.0
						if to_sa.length_squared() > 0.01:
							var dir_sa: Vector3 = to_sa.normalized()
							if move_dir.length_squared() > 0.04 and move_dir.dot(dir_sa) < -0.55:
								combat_component.cancel_slip_approach()
								cancelled_by_back = true
							else:
								rotate_visual_toward(dir_sa, delta * 1.45)
					if not cancelled_by_back:
						update_door_push_interaction(velocity, delta)
						move_and_slide()
						_handle_dynamic_object_collisions(velocity, false)
						update_locomotion_animation(velocity)
				if not combat_component.is_slip_approaching():
					var look_fwd: Vector3 = _get_mouse_look_forward()
					var in_combat_stance: bool = _shift_started_in_combat or is_in_combat_posture()
					var shift_held_for_sprint: bool = (
						sprint_held_now
						and (not in_combat_stance or _shift_hold_time >= shift_sprint_hold_threshold)
					)
					var wants_fast_stalk: bool = (
						is_stealthing
						and sprint_held_now
						and move_dir.length_squared() > 0.01
						and combat_component.current_state != CombatEnums.CombatState.GUARDING
						and combat_component.has_stamina(3.0 if not is_stealth_fast else 0.4)
					)
					var wants_sprint: bool = (
						(not is_stealthing)
						and shift_held_for_sprint
						and move_dir.length_squared() > 0.01
						and combat_component.current_state != CombatEnums.CombatState.GUARDING
						and combat_component.has_stamina(5.0 if not is_sprinting else 0.5)
					)
					if wants_fast_stalk:
						is_stealth_fast = true
						is_sprinting = false
						combat_component.drain_stamina(sprint_stamina_cost_per_sec * 0.35 * delta)
					elif wants_sprint:
						is_stealth_fast = false
						is_sprinting = true
						combat_component.drain_stamina(sprint_stamina_cost_per_sec * lerpf(1.0, 1.36, _injury_intensity) * delta)
					else:
						is_stealth_fast = false
						is_sprinting = false

					if stickman_animator != null:
						stickman_animator.set_sprinting(is_sprinting)

					var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
					var stam_fat: float = combat_component.get_stamina_fatigue_factor() if combat_component != null else 0.0
					var stam_mv: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
					var target_speed: float = (sprint_speed * lerpf(0.62, 1.0, clampf((leg_mult - 0.56) / 0.44, 0.0, 1.0)) * lerpf(1.0, 0.72, stam_fat)) if is_sprinting else _get_active_move_speed()

					# Juego de pies ágil: en sigilo apenas penaliza retroceder para poder rodear cobertura con fluidez
					if not is_sprinting and move_dir.length_squared() > 0.01 and move_dir.dot(look_fwd) < -0.35:
						target_speed *= (0.90 if is_stealthing else 0.80)
					elif is_sprinting and move_dir.length_squared() > 0.01:
						# Al esprintar, el cuerpo gira orgánicamente hacia la dirección de carrera
						rotate_visual_toward(move_dir, delta * 1.15 * stam_mv)

					if combat_component.current_state == CombatEnums.CombatState.GUARDING:
						target_speed *= 0.45

					var desired_vel: Vector3 = move_dir * target_speed
					update_door_push_interaction(desired_vel, delta)
					# Respuesta ágil y precisa (especialmente en sigilo para control instantáneo detrás de cobertura)
					var heaviness_accel: float = lerpf(1.0, 0.56, stam_fat)
					var base_acc: float = 24.0 if is_stealthing else acceleration
					var base_fric: float = 23.0 if is_stealthing else friction
					var sprint_inertia: float = 0.90 if is_sprinting else 1.0
					var blend: float = (base_acc * heaviness_accel * sprint_inertia) if move_dir.length_squared() > 0.01 else (base_fric * lerpf(1.0, 0.70, stam_fat))
					drive_planar(desired_vel, blend, delta)

					var pre_slide_pos: Vector3 = global_position
					move_and_slide()
					_handle_dynamic_object_collisions(desired_vel, false)
					# Detección de superficie/cornisa/plataforma delante:
					# - Al topar contra escalón/plataforma baja o media (0.14..1.12m) sube automáticamente.
					# - Si mantienes [Shift] presionado, escala cornisas y bordes altos (hasta 2.95m) agarrándose con las 2 manos!
					var moved_planar: float = Vector2(global_position.x - pre_slide_pos.x, global_position.z - pre_slide_pos.z).length() / maxf(0.001, delta)
					var desired_planar: float = Vector2(desired_vel.x, desired_vel.z).length()
					var shift_held_climb: bool = sprint_held_now
					var blocked_forward: bool = move_dir.length_squared() > 0.18 and (is_on_wall() or (desired_planar > 0.6 and moved_planar < desired_planar * 0.62))
					if blocked_forward and env_component != null and not env_component.is_vaulting:
						_platform_push_timer += delta
						if _platform_push_timer >= (0.03 if shift_held_climb else 0.06):
							var auto_cl: Dictionary = env_component.try_platform_mantle(move_dir, shift_held_climb)
							if bool(auto_cl.get("climbed", false)):
								_platform_push_timer = 0.0
								var cl_rise: float = float(auto_cl.get("rise", 0.0))
								if cl_rise > 1.15:
									_exit_stealth()
								is_sprinting = false
								if stickman_animator != null:
									stickman_animator.set_sprinting(false)
								var cost_s: float = float(auto_cl.get("stamina_cost", 0.0))
								if cost_s > 0.0:
									combat_component.drain_stamina(cost_s)
								if CombatDirector != null:
									var m_rad: float = 2.8 if is_stealthing else (8.4 if cl_rise > 1.15 else 5.2)
									CombatDirector.emit_noise(global_position, m_rad, 0.35 if is_stealthing else 0.85, self, &"parkour")
					else:
						_platform_push_timer = 0.0
					update_locomotion_animation(velocity)
			elif combat_component.can_stagger_move() and not combat_component.has_active_knockback_or_rebound():
				is_sprinting = false
				if stickman_animator != null:
					stickman_animator.set_sprinting(false)
				# Momento de stun o equilibrio roto: permite tambalearse lentamente sin quedarse petrificado
				var move_dir: Vector3 = _get_camera_relative_input()
				var spd_mult: float = 0.68 if combat_component.current_state == CombatEnums.CombatState.STRUCTURE_BROKEN else 1.0
				var desired_vel: Vector3 = move_dir * (stagger_retreat_speed * spd_mult)
				drive_planar(desired_vel, 14.0, delta)
				move_and_slide()
				_handle_dynamic_object_collisions(desired_vel, false)
				update_locomotion_animation(velocity)
			else:
				is_sprinting = false
				if stickman_animator != null:
					stickman_animator.set_sprinting(false)
				if not combat_component.has_active_lunge() and not combat_component.has_active_knockback_or_rebound():
					drive_planar(Vector3.ZERO, friction * 1.25, delta)
				# Ejecutar siempre física real (gravedad + floor_snap + move_and_slide) salvo en saltos de parkour/remates:
				# evita por completo flotar en el aire al golpear avanzando por escaleras.
				var locked_cinematic: bool = env_component.is_vaulting or combat_component.current_state in [
					CombatEnums.CombatState.TAKEDOWN_ATTACKER,
					CombatEnums.CombatState.TAKEDOWN_VICTIM,
					CombatEnums.CombatState.COUNTERING,
					CombatEnums.CombatState.GRAPPLED_VICTIM,
				]
				if not locked_cinematic:
					move_and_slide()
				update_locomotion_animation(velocity)

		_update_player_status_card_tag(false, Vector2.ZERO)

	_update_combat_readiness()
	_update_combat_camera_zoom(delta)
	_update_mouse_aim_targeting()
	enforce_fighter_body_separation(delta, 0.86)

	if _situation_poll_timer <= 0.0:
		_situation_poll_timer = 0.1
		if situational_detector != null:
			var locked_target: Node3D = threat_perception.primary_threat if threat_perception != null else null
			var stance: CombatEnums.Stance = dodge_component.current_stance if dodge_component != null else CombatEnums.Stance.STANDING
			situational_detector.sample_situation(locked_target, velocity, stance)
		var stealth_ready: bool = combat_component.find_stealth_takedown_candidate() != null
		stealth_state_changed.emit(is_stealthing, stealth_ready)


func set_stealth_enabled(enabled: bool) -> void:
	is_stealthing = enabled
	if not enabled:
		is_stealth_fast = false
	if stickman_animator != null:
		stickman_animator.set_stealth_mode(enabled)
	var stealth_ready: bool = combat_component != null and combat_component.find_stealth_takedown_candidate() != null
	stealth_state_changed.emit(is_stealthing, stealth_ready)


func get_noise_level() -> float:
	return clampf(_current_noise_level, 0.0, 1.0)


func _on_player_footstep_noise(_is_left: bool, intensity: float) -> void:
	if CombatDirector == null or combat_component == null or not combat_component.is_alive():
		return
	var speed_h: float = Vector2(velocity.x, velocity.z).length()
	if speed_h < 0.25 and intensity < 0.30:
		return
	var radius: float = 5.8
	var loudness: float = 0.68
	var n_type: StringName = &"footstep"
	var hud_lvl: float = 0.45
	if is_sprinting or speed_h >= 4.1:
		radius = 12.5
		loudness = 1.35
		n_type = &"sprint_step"
		hud_lvl = 1.0
	elif is_stealthing:
		if is_stealth_fast:
			radius = 3.5
			loudness = 0.42
			n_type = &"stealth_fast_step"
			hud_lvl = 0.32
		else:
			radius = 1.55
			loudness = 0.14
			n_type = &"stealth_step"
			hud_lvl = 0.12
	else:
		var spd_f: float = clampf(speed_h / 3.2, 0.55, 1.15)
		radius = 5.8 * spd_f
		loudness = 0.65 * spd_f
		hud_lvl = 0.52 * spd_f
	_current_noise_level = maxf(_current_noise_level, hud_lvl)
	CombatDirector.emit_noise(global_position, radius, loudness, self, n_type)


func _exit_stealth() -> void:
	if is_stealthing:
		set_stealth_enabled(false)


func is_in_combat_posture() -> bool:
	if is_stealthing or combat_component == null or not combat_component.is_alive():
		return false
	if CombatDirector.get_active_enemy_count() > 0:
		return true
	if combat_component.is_guarding():
		return true
	if stickman_animator != null and stickman_animator.get_combat_readiness() >= 0.45:
		return true
	return false


## Intenta ejecutar Parkour / Voltereta con `[Shift]` sobre una caja o mesa cercana (en combate o exploración).
func _try_start_shift_parkour() -> bool:
	if env_component == null or env_component.is_vaulting or combat_component == null or not combat_component.is_alive():
		return false
	if not combat_component.can_move():
		return false
	var move_dir: Vector3 = _get_camera_relative_input()
	var look_fwd: Vector3 = _get_mouse_look_forward()
	var probe_dir: Vector3 = move_dir if move_dir.length_squared() > 0.02 else look_fwd
	if combat_component.has_stamina(4.5):
		var pk: Dictionary = env_component.try_parkour_vault(probe_dir, true, is_sprinting)
		if bool(pk.get("vaulted", false)):
			# Permitir saltar cobertura baja silenciosamente SIN perder el modo sigilo
			is_sprinting = false
			if stickman_animator != null:
				stickman_animator.set_sprinting(false)
			combat_component.drain_stamina(4.0 if is_stealthing else 5.5)
			_combat_dash_cooldown_timer = combat_dash_cooldown * lerpf(1.0, 1.35, _injury_intensity)
			if CombatDirector != null:
				CombatDirector.emit_noise(global_position, 3.0 if is_stealthing else 7.8, 0.32 if is_stealthing else 0.85, self, &"parkour")
			environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE)
			return true
		# Si no hubo salto sobre obstáculo bajo, detectar plataforma o borde alto para trepar (hasta 2.95m con [Shift])
		var cl: Dictionary = env_component.try_platform_mantle(probe_dir, true)
		if bool(cl.get("climbed", false)):
			var cl_rise_s: float = float(cl.get("rise", 0.0))
			if cl_rise_s > 1.15:
				_exit_stealth()
			is_sprinting = false
			if stickman_animator != null:
				stickman_animator.set_sprinting(false)
			var cl_cost: float = float(cl.get("stamina_cost", 10.0))
			if cl_cost > 0.0:
				combat_component.drain_stamina(cl_cost)
			_combat_dash_cooldown_timer = 0.34
			if CombatDirector != null:
				CombatDirector.emit_noise(global_position, 3.2 if is_stealthing else (8.6 if cl_rise_s > 1.15 else 5.5), 0.36 if is_stealthing else 0.92, self, &"parkour")
			environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE)
			return true
		if bool(pk.get("blocked", false)) and (dodge_component == null or not dodge_component.has_active_incoming_threat()):
			var blk_obs: Node3D = pk.get("obstacle", null) as Node3D
			var blk_dir: Vector3 = pk.get("dir", probe_dir) as Vector3
			if blk_obs != null and env_component.trigger_obstacle_bump(blk_obs, blk_dir, 1.15):
				_exit_stealth()
				is_sprinting = false
				combat_component.drain_stamina(4.0)
				_combat_dash_cooldown_timer = 0.34
				return true
	return false


## `fallback_dir`: hacia dónde ir si no se pulsa ninguna dirección (por defecto, adelante).
func start_combat_dash(fallback_dir: Vector3 = Vector3.ZERO) -> bool:
	return _try_start_combat_dash(fallback_dir)


func _try_start_combat_dash(fallback_dir: Vector3 = Vector3.ZERO) -> bool:
	if _combat_dash_cooldown_timer > 0.0 or _combat_dash_timer > 0.0:
		return false
	if combat_component == null or not combat_component.is_alive():
		return false
	if suppress_combat_actions:
		return false
	if env_component != null and env_component.is_vaulting:
		return false

	var move_dir: Vector3 = _get_camera_relative_input()
	var look_fwd: Vector3 = _get_mouse_look_forward()
	var dash_dir: Vector3 = move_dir if move_dir.length_squared() > 0.01 else (fallback_dir if fallback_dir.length_squared() > 0.01 else look_fwd)
	dash_dir.y = 0.0
	if dash_dir.length_squared() < 0.001:
		dash_dir = Vector3.FORWARD
	else:
		dash_dir = dash_dir.normalized()

	# Si hay una caja/mesa justo en la dirección del dodge [Shift] (adelante, costado o DE ESPALDAS):
	# ejecutar automáticamente el movimiento Parkour fluido (speed vault / roll / side slide / vuelta atrás)!
	if env_component != null and combat_component.has_stamina(5.0) and combat_component.can_move():
		var pk_dash: Dictionary = env_component.try_parkour_vault(dash_dir, true, is_sprinting)
		if bool(pk_dash.get("vaulted", false)):
			_exit_stealth()
			is_sprinting = false
			combat_component.drain_stamina(5.5)
			_combat_dash_cooldown_timer = combat_dash_cooldown * lerpf(1.0, 1.35, _injury_intensity)
			environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE)
			return true
		elif bool(pk_dash.get("blocked", false)) and (dodge_component == null or not dodge_component.has_active_incoming_threat()):
			var blk_obs: Node3D = pk_dash.get("obstacle", null) as Node3D
			var blk_dir: Vector3 = pk_dash.get("dir", dash_dir) as Vector3
			if blk_obs != null and env_component.trigger_obstacle_bump(blk_obs, blk_dir, 1.15):
				_exit_stealth()
				is_sprinting = false
				combat_component.drain_stamina(4.0)
				_combat_dash_cooldown_timer = 0.34
				return true

	var look_right: Vector3 = look_fwd.cross(Vector3.UP)
	if look_right.length_squared() < 0.001:
		look_right = Vector3.RIGHT
	else:
		look_right = look_right.normalized()

	var local_2d: Vector2 = Vector2(
		clampf(dash_dir.dot(look_right), -1.0, 1.0),
		clampf(dash_dir.dot(look_fwd), -1.0, 1.0)
	)
	if local_2d.length_squared() > 0.001:
		local_2d = local_2d.normalized()

	if not combat_component.request_combat_dash(local_2d, combat_dash_duration):
		return false

	_exit_stealth()
	is_sprinting = false
	_combat_dash_world_dir = dash_dir
	_combat_dash_local_dir = local_2d
	var dash_fat: float = combat_component.get_stamina_fatigue_factor()
	_combat_dash_duration_active = combat_dash_duration * lerpf(1.0, 1.16, dash_fat)
	_combat_dash_timer = _combat_dash_duration_active
	_combat_dash_lead_step_done = false
	_combat_dash_trail_step_done = false
	_combat_dash_cooldown_timer = combat_dash_cooldown * lerpf(1.0, 1.42, _injury_intensity) * lerpf(1.0, 1.45, dash_fat)
	if stickman_animator != null:
		stickman_animator.set_sprinting(false)
		stickman_animator.set_combat_dash_pose(true, local_2d, 0.0)
	SoundManager.play_sfx_3d(&"dodge_slip", global_position + Vector3(0.0, 1.15, 0.0), -1.5, 1.08, 85)
	return true


func _update_player_status_card_tag(is_planted: bool, lean_vec: Vector2) -> void:
	if status_card == null or combat_component == null:
		return
	var formation: CombatEnums.GuardFormation = CombatEnums.GuardFormation.RELAXED
	if threat_perception != null and not threat_perception.surround_context.is_empty():
		formation = threat_perception.surround_context.get("formation", CombatEnums.GuardFormation.RELAXED) as CombatEnums.GuardFormation
	var form_label: String = CombatEnums.guard_formation_to_label(formation)

	if is_planted:
		var dir_tag: String = "CENTRO"
		if lean_vec.y < -0.40:
			dir_tag = "DUCK / ABAJO"
		elif lean_vec.y > 0.40:
			dir_tag = "PULL-BACK"
		elif lean_vec.x < -0.35:
			dir_tag = "SLIP IZQ"
		elif lean_vec.x > 0.35:
			dir_tag = "SLIP DER"
		elif formation == CombatEnums.GuardFormation.SURROUNDED_360:
			dir_tag = "360°"
		status_card.set_extra_tag("GUARDIA PLANTADA • %s" % dir_tag, Color(0.32, 0.94, 1.0, 1.0))
	elif combat_component.current_state == CombatEnums.CombatState.COUNTERING:
		status_card.set_extra_tag("APLICANDO LLAVE", Color(1.0, 0.85, 0.25, 1.0))
	elif combat_component.current_state == CombatEnums.CombatState.COUNTER_WHIFF:
		status_card.set_extra_tag("AGARRE AL VACÍO", Color(1.0, 0.42, 0.32, 1.0))
	elif combat_component.current_state == CombatEnums.CombatState.GUARDING:
		var g_txt: String = "GUARDIA ALTA • %s" % form_label if formation != CombatEnums.GuardFormation.RELAXED else "GUARDIA ALTA"
		status_card.set_extra_tag(g_txt, Color(0.55, 0.85, 1.0, 1.0))
	elif is_sprinting:
		status_card.set_extra_tag("CORRIENDO • SPRINT", Color(0.42, 0.92, 1.0, 1.0))
	elif is_stealthing:
		status_card.set_extra_tag("MODO SIGILO", Color(0.45, 0.95, 0.62, 1.0))
	elif dodge_component != null and dodge_component.counter_ready:
		status_card.set_extra_tag("¡VENTANA CONTRA!", Color(0.35, 1.0, 0.65, 1.0))
	elif formation in [
		CombatEnums.GuardFormation.SURROUNDED_360,
		CombatEnums.GuardFormation.FLANK_LEFT_COVER,
		CombatEnums.GuardFormation.FLANK_RIGHT_COVER,
		CombatEnums.GuardFormation.REAR_ALERT,
	]:
		var alert_col: Color = Color(1.0, 0.56, 0.24, 1.0) if formation == CombatEnums.GuardFormation.SURROUNDED_360 else Color(0.96, 0.82, 0.32, 1.0)
		status_card.set_extra_tag(form_label, alert_col)
	else:
		status_card.set_extra_tag("")


func _update_combat_readiness() -> void:
	# En modo sigilo, mantiene postura baja sigilosa en vez de levantar guardia de boxeo
	if is_stealthing:
		set_combat_readiness(0.0, 0.0)
		return

	var target_ready: float = 0.0
	var target_aggr: float = 0.0

	if combat_component != null and combat_component.current_state not in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING]:
		target_ready = 1.0
		target_aggr = 0.75

	# Solo activa modo agresivo si hay enemigos en combate activo o amenaza cercana frente a ti
	var active_hostiles: int = CombatDirector.get_active_enemy_count()
	if active_hostiles > 0:
		target_ready = maxf(target_ready, 0.96)
		target_aggr = maxf(target_aggr, 0.50)

	if threat_perception != null and not threat_perception.visible_threats.is_empty():
		var top_threat: Dictionary = threat_perception.visible_threats[0]
		var dist: float = float(top_threat.get("distance", 99.0))
		var score: float = float(top_threat.get("threat_score", 0.0))
		# Transición limpia y decidida (evita quedarse atascado a 0.45 entre postura de combate y caminata herida)
		if active_hostiles > 0 or dist < 4.5:
			target_ready = 1.0
			var aggr_from_threat: float = clampf(score / 8.5, 0.28, 1.0)
			target_aggr = maxf(target_aggr, aggr_from_threat)

	set_combat_readiness(target_ready, target_aggr)


func is_combat_dashing() -> bool:
	return _combat_dash_timer > 0.0


## Gira la cámara (y con ella el cuerpo) hacia un punto del mundo. `weight` = 1 la coloca de golpe.
func aim_camera_at(world_pos: Vector3, weight: float = 1.0) -> void:
	var to: Vector3 = world_pos - global_position
	to.y = 0.0
	if camera_pivot == null or to.length_squared() < 0.04:
		return
	camera_pivot.rotation.y = lerp_angle(camera_pivot.rotation.y, atan2(-to.x, -to.z), clampf(weight, 0.0, 1.0))


func set_exploration_mode(enabled: bool) -> void:
	is_exploration_mode = enabled


func get_aim_selected_target() -> Node3D:
	if _aim_selected_target != null and is_instance_valid(_aim_selected_target):
		return _aim_selected_target
	return null


func get_aim_selected_height() -> CombatEnums.AttackHeight:
	return _aim_selected_height


## Acerca dinámicamente la cámara sobre el hombro durante el combate para nivelar con precisión
## la mira del mouse entre Cabeza (HIGH), Cuerpo (MID) y Piernas (LOW).
func _update_combat_camera_zoom(delta: float) -> void:
	if spring_arm == null:
		return
	var in_combat_cam: bool = is_in_combat_posture() and not is_sprinting
	var desired_offset: Vector3 = _combat_camera_offset if in_combat_cam else _exploration_camera_offset
	_camera_base_offset = _camera_base_offset.lerp(desired_offset, clampf(delta * 6.5, 0.0, 1.0))

	if _camera_tween != null and _camera_tween.is_valid():
		return
	var desired_len: float = combat_camera_distance if in_combat_cam else exploration_camera_distance
	spring_arm.spring_length = lerpf(spring_arm.spring_length, desired_len, clampf(delta * 6.0, 0.0, 1.0))


## Detecta a qué rival estás apuntando con el mouse y a qué zona exacta del cuerpo (Cabeza / Cuerpo / Piernas).
func _update_mouse_aim_targeting() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or camera_3d == null or combat_component == null or not combat_component.is_alive():
		_aim_selected_target = null
		return

	var cam_origin: Vector3 = camera_3d.global_position
	var cam_fwd: Vector3 = -camera_3d.global_transform.basis.z.normalized()
	var cam_fwd_flat: Vector3 = Vector3(cam_fwd.x, 0.0, cam_fwd.z)
	if cam_fwd_flat.length_squared() < 0.001:
		cam_fwd_flat = _get_mouse_look_forward()
	else:
		cam_fwd_flat = cam_fwd_flat.normalized()

	var max_aim_dist: float = 6.2 if is_in_combat_posture() else 4.8
	var best_enemy: Node3D = null
	var best_score: float = -999.0

	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy: Node3D = node as Node3D
		var e_combat: CombatComponent = enemy.get_node_or_null("Components/CombatComponent") as CombatComponent
		if e_combat != null and not e_combat.is_alive():
			continue
		var diff_player: Vector3 = enemy.global_position - global_position
		if absf(diff_player.y) > 3.2:
			continue
		var flat_dist: float = Vector2(diff_player.x, diff_player.z).length()
		if flat_dist < 0.25 or flat_dist > max_aim_dist:
			continue
		var to_e_flat: Vector3 = Vector3(diff_player.x, 0.0, diff_player.z) / maxf(0.01, flat_dist)
		var fwd_dot: float = cam_fwd_flat.dot(to_e_flat)
		if fwd_dot < 0.56:
			continue

		# Alineación 3D del rayo de cámara contra el centro del torso del rival + leve sesgo de cercanía
		var e_center: Vector3 = enemy.global_position + Vector3(0.0, 1.05, 0.0)
		var to_center: Vector3 = e_center - cam_origin
		var ray_dot: float = cam_fwd.dot(to_center.normalized())
		var score: float = ray_dot * 3.0 + fwd_dot * 1.4 - (flat_dist / max_aim_dist) * 0.65
		if enemy == _aim_selected_target:
			score += 0.14 # Histéresis sutil para no saltar bruscamente entre dos rivales pegados
		if score > best_score:
			best_score = score
			best_enemy = enemy

	_aim_selected_target = best_enemy

	if best_enemy != null:
		var e_combat_sel: CombatComponent = best_enemy.get_node_or_null("Components/CombatComponent") as CombatComponent
		if e_combat_sel != null and e_combat_sel.current_state == CombatEnums.CombatState.KNOCKED_DOWN:
			_aim_selected_height = CombatEnums.AttackHeight.LOW
			return

		# Intersección del rayo de cámara con el plano vertical del rival -> altura exacta apuntada
		var to_e_cam: Vector3 = best_enemy.global_position - cam_origin
		var horiz_dist: float = Vector2(to_e_cam.x, to_e_cam.z).length()
		var horiz_ray: float = maxf(0.20, Vector2(cam_fwd.x, cam_fwd.z).length())
		var ray_t: float = horiz_dist / horiz_ray
		var aim_world_y: float = cam_origin.y + cam_fwd.y * ray_t

		var target_scale: float = 1.0
		if best_enemy is FighterBase and (best_enemy as FighterBase).stats != null:
			target_scale = clampf((best_enemy as FighterBase).stats.visual_scale, 0.75, 1.45)
		var rel_h: float = (aim_world_y - best_enemy.global_position.y) / (1.72 * target_scale)

		# Umbrales ergonómicos precisos con histéresis:
		# - Cabeza / Arriba (HIGH): rectos y cruzados a la cabeza (>= 0.58)
		# - Cuerpo / Medio (MID): ganchos al cuerpo y uppercuts (0.28 .. 0.58)
		# - Piernas (LOW): patadas bajas ÚNICAMENTE al apuntar deliberadamente a las piernas del NPC (< 0.28)
		match _aim_selected_height:
			CombatEnums.AttackHeight.HIGH:
				if rel_h < 0.27:
					_aim_selected_height = CombatEnums.AttackHeight.LOW
				elif rel_h < 0.54:
					_aim_selected_height = CombatEnums.AttackHeight.MID
			CombatEnums.AttackHeight.MID:
				if rel_h >= 0.59:
					_aim_selected_height = CombatEnums.AttackHeight.HIGH
				elif rel_h < 0.28:
					_aim_selected_height = CombatEnums.AttackHeight.LOW
			_:
				if rel_h >= 0.59:
					_aim_selected_height = CombatEnums.AttackHeight.HIGH
				elif rel_h >= 0.33:
					_aim_selected_height = CombatEnums.AttackHeight.MID
	else:
		# Sin NPC en mira: jamás lanzar patadas al aire; solo puños arriba (HIGH) o al cuerpo (MID)
		if _camera_pitch >= -0.22:
			_aim_selected_height = CombatEnums.AttackHeight.HIGH
		else:
			_aim_selected_height = CombatEnums.AttackHeight.MID


func transition_camera_spring(target_length: float, duration: float = 0.75, target_pitch_deg: float = -11.0) -> void:
	if spring_arm == null:
		return
	if _camera_tween != null and _camera_tween.is_valid():
		_camera_tween.kill()
	# Mantener siempre la cámara cercana a la espalda para inmersión de simulador
	var clamped_len: float = clampf(target_length, 1.70, 2.90)
	_camera_tween = create_tween()
	_camera_tween.tween_property(spring_arm, "spring_length", clamped_len, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if camera_pivot != null:
		_camera_pitch = deg_to_rad(clampf(target_pitch_deg, -18.0, -6.0))
		_camera_tween.parallel().tween_property(camera_pivot, "rotation:x", _camera_pitch, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _on_camera_impact_impulse(strength: float) -> void:
	_camera_shake = maxf(_camera_shake, clampf(strength * 0.14, 0.02, 0.14))


func _on_obstacle_bumped(_obstacle: Node3D, _bump_dir: Vector3, obstacle_shattered: bool) -> void:
	_camera_shake = maxf(_camera_shake, 0.085 if obstacle_shattered else 0.048)


func _on_player_leg_stumble(_stumble_dir: Vector3, severe_buckle: bool) -> void:
	is_sprinting = false
	_combat_dash_timer = 0.0
	if stickman_animator != null:
		stickman_animator.set_sprinting(false)
		stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)
	_camera_shake = maxf(_camera_shake, 0.095 if severe_buckle else 0.055)


## Gestiona colisiones físicas en vivo al correr o hacer dodge contra cajas, mesas y props sueltos:
## - Si haces dodge [Shift] hacia una caja alcanzándola en movimiento -> salta/rueda/da la vuelta automáticamente sobre ella;
##   si el otro lado está bloqueado -> choque físico real que sacude/desliza el objeto.
## - Los props sueltos (`ThrowableProp`) se desplazan/patean levemente al rozarlos con los pies.
func _handle_dynamic_object_collisions(intended_vel: Vector3, is_combat_dash: bool) -> void:
	if env_component == null or env_component.is_vaulting:
		return
	var speed_h: float = Vector2(intended_vel.x, intended_vel.z).length()
	if speed_h < 0.45:
		return
	var move_dir: Vector3 = Vector3(intended_vel.x, 0.0, intended_vel.z) / maxf(0.01, speed_h)

	var count: int = get_slide_collision_count()
	for i: int in range(count):
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if not (collider is Node):
			continue
		var col_node: Node = collider as Node

		if col_node.is_in_group(EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE) and col_node is Node3D:
			var obs_node: Node3D = col_node as Node3D
			if is_combat_dash:
				# Alcanzó una caja a mitad del Shift-dodge: encadenar Parkour fluido sobre ella o chocar físicamente si está bloqueada
				var pk_mid: Dictionary = env_component.try_parkour_vault(move_dir, true, true)
				if bool(pk_mid.get("vaulted", false)):
					_combat_dash_timer = 0.0
					if stickman_animator != null:
						stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)
					environment_action_performed.emit(EnvironmentInteractionComponent.GROUP_LOW_OBSTACLE)
					return
				else:
					_combat_dash_timer = 0.0
					if stickman_animator != null:
						stickman_animator.set_combat_dash_pose(false, Vector2.ZERO, 0.0)
					env_component.trigger_obstacle_bump(obs_node, move_dir, 1.25)
					return
			elif is_sprinting and speed_h >= 2.2:
				var obs_ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(obs_node)
				if obs_ctrl != null:
					obs_ctrl.apply_physical_impact(move_dir, 0.52, 0.0)
				return

		elif col_node is ThrowableProp:
			var prop: ThrowableProp = col_node as ThrowableProp
			if not prop.is_thrown and not prop.freeze:
				var kick_str: float = clampf(speed_h * (1.25 if is_combat_dash else 0.72), 0.9, 4.4)
				prop.apply_central_impulse((move_dir + Vector3(0.0, 0.24, 0.0)).normalized() * kick_str)
				prop.apply_torque_impulse(Vector3(randf_range(-2.2, 2.2), randf_range(-2.2, 2.2), randf_range(-2.2, 2.2)))


func _on_counter_slowmo_triggered(duration_sec: float) -> void:
	if camera_3d == null:
		return
	if _fov_tween != null and _fov_tween.is_valid():
		_fov_tween.kill()
	var target_fov: float = maxf(50.0, _base_camera_fov - 5.5)
	_fov_tween = create_tween()
	_fov_tween.set_ignore_time_scale(true)
	_fov_tween.tween_property(camera_3d, "fov", target_fov, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fov_tween.tween_interval(maxf(0.12, duration_sec * 0.45))
	_fov_tween.tween_property(camera_3d, "fov", _base_camera_fov, maxf(0.18, duration_sec * 0.48)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _on_lucidity_focus_triggered(real_duration: float, _inspiration_duration: float) -> void:
	# Inhalación firme de adrenalina + enfoque táctico suave de cámara (sin mareo) para ver claro qué hacer
	SoundManager.play_breath(&"breath_heavy", 0.5, _voice_pitch_mult * 1.06)
	SoundManager.play_sfx(&"whoosh_light", -2.5, 0.86, 120)
	if camera_3d == null:
		return
	if _fov_tween != null and _fov_tween.is_valid():
		_fov_tween.kill()
	var target_fov: float = maxf(52.0, _base_camera_fov - 4.6)
	_fov_tween = create_tween()
	_fov_tween.set_ignore_time_scale(true)
	_fov_tween.tween_property(camera_3d, "fov", target_fov, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fov_tween.tween_interval(maxf(0.35, real_duration * 0.62))
	_fov_tween.tween_property(camera_3d, "fov", _base_camera_fov, 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func get_injury_intensity() -> float:
	return _injury_intensity


func get_lucidity_weight() -> float:
	return _lucidity_weight


func get_heartbeat_pulse() -> float:
	return _heartbeat_pulse


func _update_wounded_cardiac_state(delta: float) -> void:
	_wounded_sway_time += delta
	if combat_component == null or not combat_component.is_alive():
		_injury_intensity = move_toward(_injury_intensity, 0.0, 3.0 * delta)
		_heartbeat_pulse = move_toward(_heartbeat_pulse, 0.0, 5.0 * delta)
		SoundManager.set_wounded_audio_intensity(0.0)
		return

	var hp_r: float = clampf(combat_component.current_hp / maxf(1.0, combat_component.max_hp), 0.0, 1.0)
	var head_r: float = combat_component.get_body_part_ratio(CombatEnums.BodyPart.HEAD)
	var torso_r: float = combat_component.get_body_part_ratio(CombatEnums.BodyPart.TORSO)
	var overall_pain: float = combat_component.get_overall_pain_ratio()
	var stam_r: float = combat_component.get_stamina_ratio()

	# Estado herido real sincronizado con la postura herida (< 65% HP o dolor fuerte en cabeza/torso):
	# activa progresivamente latidos cardíacos, respiración agitada, desenfoque y túnel visual.
	var target_sev: float = 0.0
	if hp_r < 0.65:
		var lin: float = clampf((0.65 - hp_r) / 0.65, 0.0, 1.0)
		var hp_gate: float = clampf((0.65 - hp_r) / 0.14, 0.0, 1.0)
		target_sev = pow(lin, 0.92)
		var body_amp: float = 0.0
		if overall_pain >= 0.25:
			body_amp = maxf(body_amp, clampf((overall_pain - 0.25) / 0.75, 0.0, 1.0) * 0.20)
		if head_r < 0.65:
			body_amp = maxf(body_amp, clampf((0.65 - head_r) / 0.65, 0.0, 1.0) * 0.22)
		if torso_r < 0.60:
			body_amp = maxf(body_amp, clampf((0.60 - torso_r) / 0.60, 0.0, 1.0) * 0.16)
		target_sev = clampf(target_sev + body_amp * hp_gate, 0.0, 1.0)
		if target_sev > 0.10 and stam_r < 0.30:
			target_sev = minf(1.0, target_sev + (0.30 - stam_r) * 0.25 * hp_gate)
	elif head_r < 0.45 or overall_pain >= 0.55:
		target_sev = clampf(maxf((0.45 - head_r) * 0.75, (overall_pain - 0.55) * 0.85), 0.0, 0.42)

	_injury_intensity = lerpf(_injury_intensity, target_sev, clampf(delta * (5.2 if target_sev < _injury_intensity else 4.8), 0.0, 1.0))
	if target_sev <= 0.001 and _injury_intensity < 0.008:
		_injury_intensity = 0.0

	# En Momento de Lucidez, el mareo y el audio amortiguado se despejan para dar claridad mental total
	var real_dt: float = delta / maxf(0.05, Engine.time_scale)
	var target_lucid: float = combat_component.get_inspiration_visual_weight() if combat_component != null else 0.0
	_lucidity_weight = lerpf(_lucidity_weight, target_lucid, clampf(real_dt * (12.0 if target_lucid > _lucidity_weight else 5.5), 0.0, 1.0))
	if target_lucid <= 0.001 and _lucidity_weight < 0.006:
		_lucidity_weight = 0.0
	var lucid_damp: float = 1.0 - _lucidity_weight * 0.88
	var eff_audio_sev: float = _injury_intensity * lucid_damp
	SoundManager.set_wounded_audio_intensity(eff_audio_sev)

	if eff_audio_sev > 0.05:
		# Ritmo cardíaco real "tuc - TUC ... tuc - TUC" (68 BPM herido -> 122 BPM crítico) en canal dedicado
		var bpm: float = lerpf(68.0, 122.0, eff_audio_sev)
		var beat_period: float = 60.0 / bpm
		_cardiac_phase += delta / beat_period
		if _cardiac_phase >= 1.0:
			_cardiac_phase -= 1.0
			_cardiac_lub_fired = false
			_cardiac_dub_fired = false

		var s2_phase: float = lerpf(0.27, 0.33, eff_audio_sev)
		if not _cardiac_lub_fired and _cardiac_phase >= 0.0:
			_cardiac_lub_fired = true
			_heartbeat_pulse = 0.88 * lucid_damp
			var lub_db: float = lerpf(-3.8, 3.0, eff_audio_sev)
			SoundManager.play_heartbeat(&"heartbeat_lub", lub_db, 1.0)
		elif not _cardiac_dub_fired and _cardiac_phase >= s2_phase:
			_cardiac_dub_fired = true
			_heartbeat_pulse = 1.0 * lucid_damp
			var dub_db: float = lerpf(-2.8, 3.8, eff_audio_sev)
			SoundManager.play_heartbeat(&"heartbeat_dub", dub_db, 1.0)

		_heartbeat_pulse = move_toward(_heartbeat_pulse, 0.0, lerpf(3.0, 4.6, eff_audio_sev) * delta)
	else:
		_cardiac_phase = 0.0
		_cardiac_lub_fired = false
		_cardiac_dub_fired = false
		_heartbeat_pulse = move_toward(_heartbeat_pulse, 0.0, 6.0 * real_dt)


func _update_protagonist_breathing(delta: float) -> void:
	if combat_component == null or not combat_component.is_alive():
		SoundManager.stop_breath(0.18)
		return

	var stam_fat: float = combat_component.get_stamina_fatigue_factor()
	var sev: float = _injury_intensity
	var effort: float = maxf(sev, stam_fat)

	# Si está sano y con buena estamina (>60%), mantener silencio limpio (no jadear al primer segundo de correr!)
	if effort < 0.22 and (not is_sprinting or stam_fat < 0.38):
		if SoundManager.is_breath_playing() and effort < 0.14:
			SoundManager.stop_breath(0.35)
		_breath_timer = minf(_breath_timer, 0.45)
		return

	# Jamás encimar dos grabaciones de respiración: esperar a que termine la toma humana actual antes de contar la pausa
	if SoundManager.is_breath_playing():
		return

	_breath_timer -= delta
	if _breath_timer > 0.0:
		return

	var rest_calm_slow: float = 1.25 if combat_component.is_resting_recovery_active() else 1.0
	if sev >= 0.16 or stam_fat >= 0.45:
		# Jadeo / respiración agitada humana claramente audible y sincronizada con la gravedad de las heridas
		var exhaust_vol: float = lerpf(-1.5, 4.2, effort)
		var pitch_m: float = _voice_pitch_mult * randf_range(0.95, 1.05)
		SoundManager.play_breath(&"breath_exhausted", exhaust_vol, pitch_m)
		_breath_timer = lerpf(0.88, 0.22, effort) * rest_calm_slow
	else:
		var heavy_vol: float = lerpf(-2.5, 2.2, maxf(effort, 0.28 if is_sprinting else 0.0))
		SoundManager.play_breath(&"breath_heavy", heavy_vol, _voice_pitch_mult * randf_range(0.95, 1.03))
		_breath_timer = lerpf(1.45, 0.65, effort) * rest_calm_slow


func _update_camera_shake(delta: float) -> void:
	if camera_pivot == null:
		return

	var sev: float = _injury_intensity * (1.0 - _lucidity_weight * 0.92)
	var hb: float = _heartbeat_pulse * (1.0 - _lucidity_weight * 0.90)
	var sway_offset: Vector3 = Vector3.ZERO
	if sev > 0.05:
		# Balanceo inestable de mareo + golpe sutil en cada latido del corazón
		var sway_amp: float = sev * 0.055 + sev * hb * 0.028
		sway_offset = Vector3(
			(sin(_wounded_sway_time * 2.1) * 0.68 + sin(_wounded_sway_time * 4.7) * 0.32) * sway_amp,
			(cos(_wounded_sway_time * 1.65) * 0.65 + sin(_wounded_sway_time * 3.8) * 0.35) * sway_amp * 0.82 - hb * sev * 0.022,
			0.0
		)
		# Micro-deriva real de la mira cuando estás gravemente herido (dificulta mantener el enfoque con calma)
		if sev > 0.30 and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			var drift_w: float = (sev - 0.30) / 0.70
			var yaw_drift: float = (cos(_wounded_sway_time * 1.85) * 0.22 + sin(_wounded_sway_time * 3.9) * 0.10) * drift_w * delta
			var pitch_drift: float = (sin(_wounded_sway_time * 1.45) * 0.16) * drift_w * delta
			camera_pivot.rotate_y(yaw_drift)
			_camera_pitch = clampf(_camera_pitch + pitch_drift, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
			camera_pivot.rotation.x = _camera_pitch

	# Sensación física real de agachada profunda y SLIP de boxeador en la cámara (baja altura + inclinación lateral marcada al esquivar)
	var dodge_cam_offset: Vector3 = Vector3.ZERO
	var dodge_cam_roll_deg: float = 0.0
	if _combat_dash_timer > 0.0:
		var dash_u: float = clampf(1.0 - (_combat_dash_timer / maxf(0.05, _combat_dash_duration_active)), 0.0, 1.0)
		var dash_env: float = sin(dash_u * PI)
		var slip_x: float = _combat_dash_local_dir.x if absf(_combat_dash_local_dir.x) > 0.15 else (0.50 * maxf(0.0, _combat_dash_local_dir.y))
		dodge_cam_offset = Vector3(slip_x * 0.22 * dash_env, -(0.34 + maxf(0.0, _combat_dash_local_dir.y) * 0.12) * dash_env, 0.0)
		dodge_cam_roll_deg = -slip_x * 6.0 * dash_env
	elif dodge_component != null:
		if dodge_component.is_planted_stance:
			var pl: Vector2 = dodge_component.planted_lean
			var p_duck: float = clampf(-pl.y, 0.0, 1.0)
			dodge_cam_offset = Vector3(pl.x * 0.24, -(p_duck * 0.48 + absf(pl.x) * 0.34), 0.0)
			dodge_cam_roll_deg = -pl.x * 6.4
		elif dodge_component.current_stance == CombatEnums.Stance.CROUCHED or (combat_component != null and combat_component.current_state == CombatEnums.CombatState.DODGING):
			match dodge_component.active_maneuver:
				CombatEnums.DodgeManeuver.DUCK:
					dodge_cam_offset = Vector3(0.0, -0.48, 0.0)
				CombatEnums.DodgeManeuver.SLIP_LEFT:
					dodge_cam_offset = Vector3(-0.24, -0.34, 0.0)
					dodge_cam_roll_deg = 6.4
				CombatEnums.DodgeManeuver.SLIP_RIGHT:
					dodge_cam_offset = Vector3(0.24, -0.34, 0.0)
					dodge_cam_roll_deg = -6.4
				CombatEnums.DodgeManeuver.STEP_BACK:
					dodge_cam_offset = Vector3(0.0, -0.14, 0.10)

	# Balanceo dinámico atlético en carrera y peralte de cámara al girar rápido
	var planar_spd_cam: float = Vector2(velocity.x, velocity.z).length()
	var run_cam_offset: Vector3 = Vector3.ZERO
	var run_cam_roll_deg: float = 0.0
	if visual_root != null:
		var yaw_delta: float = wrapf(visual_root.rotation.y - _prev_visual_yaw_cam, -PI, PI)
		_prev_visual_yaw_cam = visual_root.rotation.y
		var yaw_rate_cam: float = clampf(yaw_delta / maxf(0.004, delta), -8.0, 8.0)
		var speed_bank_w: float = smoothstep(1.8, 4.4, planar_spd_cam)
		var des_bank: float = clampf(yaw_rate_cam * 0.95 * speed_bank_w, -3.6, 3.6)
		_turn_cam_bank_deg = lerpf(_turn_cam_bank_deg, des_bank, clampf(10.0 * delta, 0.0, 1.0))
		run_cam_roll_deg = _turn_cam_bank_deg
	if is_sprinting and planar_spd_cam > 2.4 and (env_component == null or not env_component.is_vaulting):
		var sp_w: float = clampf((planar_spd_cam - 2.4) / 2.2, 0.0, 1.0)
		_sprint_cam_phase += delta * lerpf(9.0, 12.2, sp_w)
		run_cam_offset = Vector3(
			sin(_sprint_cam_phase) * 0.026 * sp_w,
			absf(cos(_sprint_cam_phase)) * 0.036 * sp_w - 0.018 * sp_w,
			0.0
		)
	else:
		_sprint_cam_phase = fmod(_sprint_cam_phase, TAU)

	var stealth_cam_offset: Vector3 = Vector3(0.0, -0.28, 0.08) if is_stealthing else Vector3.ZERO
	var target_pos: Vector3 = _camera_base_offset + sway_offset + dodge_cam_offset + run_cam_offset + stealth_cam_offset
	if _camera_shake > 0.001:
		camera_pivot.position = target_pos + Vector3(
			randf_range(-_camera_shake, _camera_shake),
			randf_range(-_camera_shake * 0.7, _camera_shake * 0.7),
			0.0
		)
		_camera_shake = move_toward(_camera_shake, 0.0, 0.75 * delta)
	else:
		camera_pivot.position = camera_pivot.position.lerp(target_pos, clampf(14.0 * delta, 0.0, 1.0))

	if camera_3d != null:
		# Inclinación lateral (Dutch roll) de vértigo + banco de slip/giro atlético + FOV dinámico de velocidad/dash/parkour
		var target_roll_deg: float = dodge_cam_roll_deg + run_cam_roll_deg
		if sev > 0.08:
			var roll_deg: float = (sin(_wounded_sway_time * 1.75) * 4.8 + cos(_wounded_sway_time * 3.3) * 1.9 + hb * 1.8 * signf(sin(_wounded_sway_time * 1.3))) * sev
			target_roll_deg += clampf(roll_deg, -7.8, 7.8)
		var target_roll: float = deg_to_rad(clampf(target_roll_deg, -11.0, 11.0))
		camera_3d.rotation.z = lerp_angle(camera_3d.rotation.z, target_roll, clampf(10.5 * delta, 0.0, 1.0))

		if _fov_tween == null or not _fov_tween.is_valid():
			var speed_fov_boost: float = smoothstep(2.4, 5.2, planar_spd_cam) * 6.8 + (4.5 if _combat_dash_timer > 0.0 else 0.0) + (4.2 if (env_component != null and env_component.is_vaulting) else 0.0)
			var target_fov: float = _base_camera_fov + speed_fov_boost - sev * 2.2 - hb * sev * 3.4
			camera_3d.fov = lerpf(camera_3d.fov, target_fov, clampf(10.5 * delta, 0.0, 1.0))


func _align_body_to_mouse(delta: float) -> void:
	if visual_root == null or camera_pivot == null:
		return
	var target_dir: Vector3 = _get_mouse_look_forward()
	if target_dir.length_squared() < 0.001:
		return
	var target_yaw: float = atan2(-target_dir.x, -target_dir.z)
	var turn_heavy: float = lerpf(1.0, 0.58, combat_component.get_stamina_fatigue_factor()) if combat_component != null else 1.0
	turn_visual_to_yaw(target_yaw, body_follow_mouse_speed * turn_heavy, delta)


func _apply_proximity_threat_focus_assist(delta: float) -> void:
	if is_exploration_mode or is_stealthing or camera_pivot == null or threat_perception == null:
		return
	if _mouse_idle_timer < 0.25:
		return
	var threat: Node3D = threat_perception.primary_threat
	if threat == null or not is_instance_valid(threat):
		return
	var dist: float = float(threat_perception.primary_threat_info.get("distance", 99.0))
	if dist > 4.2:
		return

	var to_threat: Vector3 = threat.global_position - global_position
	to_threat.y = 0.0
	if to_threat.length_squared() < 0.04:
		return

	var desired_yaw: float = atan2(-to_threat.x, -to_threat.z)
	var proximity_factor: float = clampf(1.0 - (dist / 4.2), 0.15, 1.0)
	camera_pivot.rotation.y = lerp_angle(
		camera_pivot.rotation.y,
		desired_yaw,
		clampf(proximity_focus_assist_strength * proximity_factor * delta, 0.0, 1.0)
	)


func _get_active_move_speed() -> float:
	var leg_mult: float = combat_component.get_leg_speed_multiplier() if combat_component != null else 1.0
	var stam_mult: float = combat_component.get_stamina_move_multiplier() if combat_component != null else 1.0
	var wound_mult: float = lerpf(1.0, 0.82, _injury_intensity)
	if is_stealthing:
		var s_spd: float = stealth_fast_speed if is_stealth_fast else stealth_move_speed
		return s_spd * leg_mult * lerpf(1.0, stam_mult, 0.5) * wound_mult
	if stats == null:
		return (3.0 if is_exploration_mode else 4.2) * leg_mult * stam_mult * wound_mult
	var base_s: float = stats.exploration_walk_speed if is_exploration_mode else (stats.move_speed * combat_footwork_speed_scale)
	return base_s * leg_mult * stam_mult * wound_mult


func _get_aim_target_world_position() -> Vector3:
	var aim_dir: Vector3 = _get_mouse_look_forward()
	var cam_origin: Vector3 = global_position + Vector3(0.0, 1.48, 0.0)
	var cam_fwd: Vector3 = aim_dir
	if camera_3d != null:
		cam_origin = camera_3d.global_position
		cam_fwd = -camera_3d.global_transform.basis.z.normalized()

	# 1. Priorizar enemigo vivo o prop alineado con la mira del jugador (precisión cómoda y realista en 3D)
	var best_enemy: Node3D = null
	var best_score: float = 0.78
	for node: Node in get_tree().get_nodes_in_group(&"enemies"):
		if not (node is Node3D):
			continue
		var enemy: Node3D = node as Node3D
		var e_combat: CombatComponent = enemy.get_node_or_null("Components/CombatComponent") as CombatComponent
		if e_combat != null and not e_combat.is_alive():
			continue
		var to_e: Vector3 = (enemy.global_position + Vector3(0.0, 1.15, 0.0)) - cam_origin
		var dist: float = to_e.length()
		if dist < 1.0 or dist > 16.0:
			continue
		var align: float = cam_fwd.dot(to_e / dist)
		if align > best_score:
			best_score = align
			best_enemy = enemy
	if best_enemy != null:
		return best_enemy.global_position

	# 2. Raycast directo desde la cámara al punto 3D exacto apuntado (objeto, puerta o pared)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam_origin, cam_origin + cam_fwd * 18.0, 1 | 4 | 8)
	query.exclude = [get_rid()]
	var hit: Dictionary = space.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"] as Vector3
		return Vector3(hit_pos.x, maxf(0.0, hit_pos.y - 0.85), hit_pos.z)

	return global_position + aim_dir * 12.0


func _get_mouse_look_forward() -> Vector3:
	if camera_pivot == null:
		return -global_transform.basis.z
	var fwd: Vector3 = -camera_pivot.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD


func _get_camera_relative_input() -> Vector3:
	var raw_input: Vector2 = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_backward")
	if raw_input.length_squared() < 0.001:
		return Vector3.ZERO
	var cam_basis: Basis = camera_pivot.global_transform.basis if camera_pivot != null else global_transform.basis
	var forward: Vector3 = cam_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right: Vector3 = cam_basis.x
	right.y = 0.0
	right = right.normalized()
	return (right * raw_input.x + forward * raw_input.y).normalized()
