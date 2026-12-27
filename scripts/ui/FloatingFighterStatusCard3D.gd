class_name FloatingFighterStatusCard3D
extends Node3D
## Barrita flotante 3D minimalista junto a cada rival (solo estado de vida + sutil hilo de equilibrio).
## Oculta en el protagonista (que ya tiene el rombo y barras en esquina superior izquierda) para mantener
## la pantalla cinematográfica, limpia y sin ruido visual.

@export var side_offset: float = 0.62
@export var vertical_offset: float = 1.56
@export var follow_smoothness: float = 12.0
@export var max_visible_distance: float = 10.5
@export var is_player_card: bool = false

var _owner_fighter: Node3D = null
var _viewport: SubViewport = null
var _sprite: Sprite3D = null
var _panel_style: StyleBoxFlat = null

var _hp_bar: ProgressBar = null
var _hp_trail_bar: ProgressBar = null
var _balance_bar: ProgressBar = null
var _hp_fill: StyleBoxFlat = null
var _balance_fill: StyleBoxFlat = null

var _hp_current: float = 100.0
var _hp_trail: float = 100.0
var _hp_max: float = 100.0
var _current_status: CombatEnums.DamageStatus = CombatEnums.DamageStatus.INTACT
var _built: bool = false


func _ready() -> void:
	top_level = true
	if is_player_card:
		visible = false
		set_process(false)
		return
	_build_bar_ui()


func bind_fighter(fighter: Node3D, _display_name: String, for_player: bool) -> void:
	_owner_fighter = fighter
	is_player_card = for_player
	# El protagonista usa exclusivamente el HUD minimalista superior izquierdo (sin SubViewport en 3D)
	if is_player_card:
		visible = false
		set_process(false)
		if _viewport != null:
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		return
	if not _built:
		_build_bar_ui()
	set_process(true)
	side_offset = 0.60
	vertical_offset = 1.54
	if _owner_fighter != null:
		global_position = _owner_fighter.global_position + Vector3(side_offset, vertical_offset, 0.0)
	_mark_viewport_dirty()


func update_vitals(hp: float, max_hp: float, _stamina: float, _max_stamina: float, structure: float, max_structure: float) -> void:
	if not _built or is_player_card:
		return
	_hp_max = maxf(1.0, max_hp)
	_hp_current = clampf(hp, 0.0, _hp_max)
	if _hp_trail < _hp_current:
		_hp_trail = _hp_current

	_hp_bar.max_value = _hp_max
	_hp_bar.value = _hp_current
	_hp_trail_bar.max_value = _hp_max

	_balance_bar.max_value = maxf(1.0, max_structure)
	_balance_bar.value = clampf(structure, 0.0, max_structure)
	var bal_ratio: float = structure / maxf(1.0, max_structure)
	if _balance_fill != null:
		if bal_ratio <= 0.30:
			_balance_fill.bg_color = Color(1.0, 0.24, 0.18, 0.95)
		elif bal_ratio <= 0.60:
			_balance_fill.bg_color = Color(1.0, 0.58, 0.16, 0.92)
		else:
			_balance_fill.bg_color = Color(0.96, 0.80, 0.28, 0.82)
	_mark_viewport_dirty()


func update_damage_status(status: CombatEnums.DamageStatus) -> void:
	_current_status = status
	if not _built or is_player_card:
		return
	var col: Color = Color(0.92, 0.95, 0.96, 0.95)
	match status:
		CombatEnums.DamageStatus.BRUISED:
			col = Color(0.96, 0.90, 0.52, 0.96)
		CombatEnums.DamageStatus.DAMAGED:
			col = Color(0.98, 0.56, 0.20, 0.98)
		CombatEnums.DamageStatus.CRITICAL:
			col = Color(1.0, 0.24, 0.20, 1.0)
	if _hp_fill != null:
		_hp_fill.bg_color = col
	if _panel_style != null:
		_panel_style.border_color = Color(col.r, col.g, col.b, 0.55)
	_mark_viewport_dirty()


func set_extra_tag(_tag_text: String, _tag_color: Color = Color(0.85, 0.9, 0.96, 0.92)) -> void:
	# Mantenido por compatibilidad de API; sin texto flotante para una vista cinematográfica limpia
	pass


func _process(delta: float) -> void:
	if is_player_card or _owner_fighter == null or not is_instance_valid(_owner_fighter):
		visible = false
		return

	if _hp_current <= 0.05:
		visible = false
		return

	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return

	var dist_to_cam: float = cam.global_position.distance_to(_owner_fighter.global_position)
	if dist_to_cam > max_visible_distance:
		visible = false
		return
	visible = true

	# Estela roja suave de daño reciente
	if _hp_trail > _hp_current:
		_hp_trail = move_toward(_hp_trail, _hp_current, maxf(20.0, (_hp_trail - _hp_current) * 3.8) * delta)
		if _hp_trail_bar != null:
			_hp_trail_bar.value = _hp_trail
		_mark_viewport_dirty()

	if _sprite != null:
		var fade_alpha: float = clampf(1.0 - maxf(0.0, (dist_to_cam - 6.5) / maxf(1.0, max_visible_distance - 6.5)), 0.0, 1.0)
		# Con el rival pegado a la cámara la barra taparía media pantalla: se desvanece al acercarse
		fade_alpha *= smoothstep(0.9, 1.6, cam.global_position.distance_to(global_position))
		_sprite.modulate.a = fade_alpha

	var cam_right: Vector3 = cam.global_transform.basis.x
	cam_right.y = 0.0
	cam_right = cam_right.normalized() if cam_right.length_squared() > 0.001 else Vector3.RIGHT

	var target_pos: Vector3 = _owner_fighter.global_position + cam_right * side_offset + Vector3(0.0, vertical_offset, 0.0)
	global_position = global_position.lerp(target_pos, clampf(follow_smoothness * delta, 0.0, 1.0))


func _build_bar_ui() -> void:
	if _built:
		return
	_built = true

	_viewport = SubViewport.new()
	_viewport.name = "MiniBarViewport"
	_viewport.size = Vector2i(132, 26)
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_viewport)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel_style = StyleBoxFlat.new()
	_panel_style.bg_color = Color(0.025, 0.036, 0.050, 0.72)
	_panel_style.border_color = Color(0.75, 0.84, 0.88, 0.45)
	_panel_style.border_width_left = 3
	_panel_style.border_width_top = 1
	_panel_style.border_width_right = 1
	_panel_style.border_width_bottom = 1
	_panel_style.corner_radius_top_left = 3
	_panel_style.corner_radius_top_right = 3
	_panel_style.corner_radius_bottom_left = 3
	_panel_style.corner_radius_bottom_right = 3
	_panel_style.content_margin_left = 5
	_panel_style.content_margin_right = 5
	_panel_style.content_margin_top = 4
	_panel_style.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", _panel_style)
	_viewport.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)

	# Barra fina de Vida con estela roja detrás
	var hp_holder: Control = Control.new()
	hp_holder.custom_minimum_size = Vector2(114, 8)
	hp_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(hp_holder)

	var trail_fill: StyleBoxFlat = _make_fill(Color(0.88, 0.22, 0.18, 0.88))
	_hp_trail_bar = _make_bar(8, trail_fill, true)
	_hp_trail_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_holder.add_child(_hp_trail_bar)

	_hp_fill = _make_fill(Color(0.92, 0.95, 0.96, 0.96))
	_hp_bar = _make_bar(8, _hp_fill, false)
	_hp_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	hp_holder.add_child(_hp_bar)

	# Hilo delgado de Equilibrio justo debajo
	_balance_fill = _make_fill(Color(0.96, 0.80, 0.28, 0.85))
	_balance_bar = _make_bar(3, _balance_fill, true)
	vbox.add_child(_balance_bar)

	_sprite = Sprite3D.new()
	_sprite.name = "BarSprite3D"
	_sprite.texture = _viewport.get_texture()
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.pixel_size = 0.0024
	_sprite.transparent = true
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_sprite.shaded = false
	_sprite.layers = PlanarReflection.LAYER_HIDDEN # sin reflejo en los charcos
	add_child(_sprite)


func _make_bar(bar_h: int, fill_style: StyleBoxFlat, with_bg: bool) -> ProgressBar:
	var bar: ProgressBar = ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.custom_minimum_size = Vector2(110, bar_h)
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	if with_bg:
		var bg: StyleBoxFlat = StyleBoxFlat.new()
		bg.bg_color = Color(0.08, 0.10, 0.14, 0.88)
		bg.corner_radius_top_left = 1
		bg.corner_radius_top_right = 1
		bg.corner_radius_bottom_left = 1
		bg.corner_radius_bottom_right = 1
		bar.add_theme_stylebox_override("background", bg)
	else:
		bar.add_theme_stylebox_override("background", StyleBoxEmpty.new())
	bar.add_theme_stylebox_override("fill", fill_style)
	return bar


func _mark_viewport_dirty() -> void:
	if _viewport != null and not is_player_card:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _make_fill(col: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = col
	sb.corner_radius_top_left = 1
	sb.corner_radius_top_right = 1
	sb.corner_radius_bottom_left = 1
	sb.corner_radius_bottom_right = 1
	return sb
