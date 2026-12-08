class_name TargetZoneArcReticle
extends Control
## Señalización táctica minimalista en los costados izquierdo y derecho del rival seleccionado:
## Dos arcos curvos `(`  `)` proyectados sobre los huesos 3D reales del objetivo que suben y bajan
## con fluidez entre Cabeza (HIGH), Cuerpo (MID) y Piernas (LOW) según dónde apunte el mouse.

var _player: PlayerController = null
var _current_target: Node3D = null
var _last_zone: CombatEnums.AttackHeight = CombatEnums.AttackHeight.HIGH

var _alpha: float = 0.0
var _smoothed_world_pos: Vector3 = Vector3.ZERO
var _smoothed_world_radius: float = 0.24
var _smoothed_color: Color = Color(1.0, 0.88, 0.45, 1.0)
var _pos_initialized: bool = false
var _zone_snap_pulse: float = 0.0
var _strike_pulse: float = 0.0

var _screen_center: Vector2 = Vector2.ZERO
var _screen_radius_x: float = 34.0
var _screen_radius_y: float = 34.0
var _visible_on_screen: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func bind_player(player: PlayerController) -> void:
	_player = player


func notify_strike_pulse() -> void:
	_strike_pulse = 1.0


func _process(delta: float) -> void:
	var dt: float = minf(delta, 0.05)
	_zone_snap_pulse = move_toward(_zone_snap_pulse, 0.0, 4.8 * dt)
	_strike_pulse = move_toward(_strike_pulse, 0.0, 5.5 * dt)

	var target: Node3D = null
	var zone: CombatEnums.AttackHeight = CombatEnums.AttackHeight.HIGH
	var cam: Camera3D = null
	if _player != null and is_instance_valid(_player) and _player.combat_component != null and _player.combat_component.is_alive():
		target = _player.get_aim_selected_target()
		zone = _player.get_aim_selected_height()
		cam = _player.camera_3d

	if target == null or cam == null or not is_instance_valid(target):
		if _alpha <= 0.01 and not _visible_on_screen:
			return
		_alpha = move_toward(_alpha, 0.0, 8.5 * dt)
		if _alpha <= 0.01:
			_visible_on_screen = false
			_current_target = null
			_pos_initialized = false
		queue_redraw()
		return

	if target != _current_target:
		_current_target = target
		_pos_initialized = false
		_zone_snap_pulse = 0.85

	if zone != _last_zone:
		_last_zone = zone
		_zone_snap_pulse = 1.0

	var desired_world_pos: Vector3 = _compute_target_zone_world_pos(target, zone)
	var desired_radius: float = _get_zone_world_radius(target, zone)
	var desired_color: Color = _get_zone_color(zone)

	if not _pos_initialized:
		_smoothed_world_pos = desired_world_pos
		_smoothed_world_radius = desired_radius
		_smoothed_color = desired_color
		_pos_initialized = true
	else:
		var smooth_alpha: float = 1.0 - exp(-20.0 * dt)
		_smoothed_world_pos = _smoothed_world_pos.lerp(desired_world_pos, smooth_alpha)
		_smoothed_world_radius = lerpf(_smoothed_world_radius, desired_radius, smooth_alpha)
		_smoothed_color = _smoothed_color.lerp(desired_color, clampf(14.0 * dt, 0.0, 1.0))

	if cam.is_position_behind(_smoothed_world_pos):
		if _alpha <= 0.01 and not _visible_on_screen:
			return
		_alpha = move_toward(_alpha, 0.0, 10.0 * dt)
		_visible_on_screen = false
		queue_redraw()
		return

	var cam_right: Vector3 = cam.global_transform.basis.x.normalized()
	var cam_up: Vector3 = cam.global_transform.basis.y.normalized()
	var sc_center: Vector2 = cam.unproject_position(_smoothed_world_pos)
	var sc_right: Vector2 = cam.unproject_position(_smoothed_world_pos + cam_right * _smoothed_world_radius)
	var sc_up: Vector2 = cam.unproject_position(_smoothed_world_pos + cam_up * (_smoothed_world_radius * 0.92))

	_screen_center = sc_center
	_screen_radius_x = clampf(sc_center.distance_to(sc_right), 18.0, 130.0)
	_screen_radius_y = clampf(sc_center.distance_to(sc_up), 16.0, 118.0)
	_alpha = move_toward(_alpha, 1.0, 9.5 * dt)
	_visible_on_screen = _alpha > 0.02
	queue_redraw()


func _draw() -> void:
	if not _visible_on_screen or _alpha <= 0.01:
		return

	var pulse_expand: float = _zone_snap_pulse * 5.5 + _strike_pulse * 7.5
	var rx: float = _screen_radius_x + pulse_expand
	var ry: float = _screen_radius_y + pulse_expand * 0.65
	var base_r: float = (rx + ry) * 0.5
	var stretch_x: float = rx / maxf(1.0, base_r)
	var stretch_y: float = ry / maxf(1.0, base_r)

	# Ángulo de cada arco lateral: paréntesis elegante en los costados izquierdo y derecho del objetivo
	var half_span: float = deg_to_rad(46.0 + _zone_snap_pulse * 5.0)
	var core_col: Color = Color(_smoothed_color.r, _smoothed_color.g, _smoothed_color.b, _alpha * 0.94)
	var glow_col: Color = Color(_smoothed_color.r, _smoothed_color.g, _smoothed_color.b, _alpha * 0.28)
	var shadow_col: Color = Color(0.02, 0.03, 0.05, _alpha * 0.55)

	draw_set_transform(_screen_center, 0.0, Vector2(stretch_x, stretch_y))

	# Arco derecho `)` alrededor de 0 rad
	draw_arc(Vector2.ZERO, base_r, -half_span, half_span, 24, shadow_col, 5.2, true)
	draw_arc(Vector2.ZERO, base_r, -half_span, half_span, 24, glow_col, 6.2, true)
	draw_arc(Vector2.ZERO, base_r, -half_span, half_span, 24, core_col, 2.4, true)

	# Arco izquierdo `(` alrededor de PI rad
	draw_arc(Vector2.ZERO, base_r, PI - half_span, PI + half_span, 24, shadow_col, 5.2, true)
	draw_arc(Vector2.ZERO, base_r, PI - half_span, PI + half_span, 24, glow_col, 6.2, true)
	draw_arc(Vector2.ZERO, base_r, PI - half_span, PI + half_span, 24, core_col, 2.4, true)

	# Pequeñas muescas interiores en el ecuador izquierdo y derecho indicando el punto de impacto exacto
	var tick_in: float = clampf(base_r * 0.16, 4.0, 9.0)
	draw_line(Vector2(base_r + 1.0, 0.0), Vector2(base_r - tick_in, 0.0), shadow_col, 3.6, true)
	draw_line(Vector2(base_r + 1.0, 0.0), Vector2(base_r - tick_in, 0.0), core_col, 2.0, true)
	draw_line(Vector2(-base_r - 1.0, 0.0), Vector2(-base_r + tick_in, 0.0), shadow_col, 3.6, true)
	draw_line(Vector2(-base_r - 1.0, 0.0), Vector2(-base_r + tick_in, 0.0), core_col, 2.0, true)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _compute_target_zone_world_pos(target: Node3D, zone: CombatEnums.AttackHeight) -> Vector3:
	var target_scale: float = 1.0
	var driver: HumanoidSkeletonDriver = null
	if target is FighterBase:
		var fb: FighterBase = target as FighterBase
		driver = fb.humanoid_driver
		if fb.stats != null:
			target_scale = clampf(fb.stats.visual_scale, 0.75, 1.45)

	if driver != null and driver.skeleton != null:
		match zone:
			CombatEnums.AttackHeight.HIGH:
				return driver.get_bone_world_position("Head") + Vector3(0.0, 0.06 * target_scale, 0.0)
			CombatEnums.AttackHeight.MID:
				var sp1: Vector3 = driver.get_bone_world_position("Spine1")
				var sp2: Vector3 = driver.get_bone_world_position("Spine2")
				return sp1.lerp(sp2, 0.45)
			_:
				var leg_l: Vector3 = driver.get_bone_world_position("LeftLeg")
				var leg_r: Vector3 = driver.get_bone_world_position("RightLeg")
				return leg_l.lerp(leg_r, 0.5)

	match zone:
		CombatEnums.AttackHeight.HIGH:
			return target.global_position + Vector3(0.0, 1.54 * target_scale, 0.0)
		CombatEnums.AttackHeight.MID:
			return target.global_position + Vector3(0.0, 1.04 * target_scale, 0.0)
		_:
			return target.global_position + Vector3(0.0, 0.48 * target_scale, 0.0)


func _get_zone_world_radius(target: Node3D, zone: CombatEnums.AttackHeight) -> float:
	var target_scale: float = 1.0
	if target is FighterBase and (target as FighterBase).stats != null:
		target_scale = clampf((target as FighterBase).stats.visual_scale, 0.75, 1.45)
	match zone:
		CombatEnums.AttackHeight.HIGH:
			return 0.23 * target_scale
		CombatEnums.AttackHeight.MID:
			return 0.36 * target_scale
		_:
			return 0.31 * target_scale


func _get_zone_color(zone: CombatEnums.AttackHeight) -> Color:
	match zone:
		CombatEnums.AttackHeight.HIGH:
			return Color(1.0, 0.86, 0.42, 1.0)
		CombatEnums.AttackHeight.MID:
			return Color(0.76, 0.95, 1.0, 1.0)
		_:
			return Color(1.0, 0.56, 0.24, 1.0)
