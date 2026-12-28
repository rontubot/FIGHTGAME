class_name FloatingDefensePrompt3D
extends Node3D
## Indicador flotante 3D minimalista (estética Noir vidrio ahumado + barra fina) para contraataques [E].
## Muestra únicamente el botón [E] y una barra de tiempo fluida sin texto saturado en pantalla.

var _viewport: SubViewport = null
var _sprite: Sprite3D = null
var _key_panel: PanelContainer = null
var _key_style: StyleBoxFlat = null
var _key_label: Label = null
var _timer_bar: ProgressBar = null
var _timer_fill: StyleBoxFlat = null

var _owner_body: Node3D = null
var _tracked_attacker: Node3D = null
var _active: bool = false
var _is_result_flash: bool = false
var _is_persistent: bool = false
var _remaining: float = 0.0
var _total_duration: float = 0.50
var _pulse_time: float = 0.0
var _last_drawn_bar_val: float = -1.0


## Con true no se muestra el aviso de contraataque (el tutorial aún no lo ha explicado o no toca usarlo).
var muted: bool = false:
	set(v):
		muted = v
		if v:
			hide_prompt()


func _ready() -> void:
	top_level = true
	visible = false
	set_process(false)
	_build_widget()


func bind_owner(body: Node3D) -> void:
	_owner_body = body


func is_showing_result_flash() -> bool:
	return _active and _is_result_flash


func show_counter_opportunity(attacker: Node3D, plan: Dictionary, window_duration: float) -> void:
	if muted:
		return
	_tracked_attacker = attacker
	_active = true
	_is_result_flash = false
	_is_persistent = false
	_total_duration = maxf(0.14, window_duration)
	_remaining = _total_duration
	_pulse_time = 0.0
	visible = true

	var accent: Color = plan.get("accent_color", Color(0.28, 0.90, 1.0, 1.0)) as Color
	var is_critical_evade: bool = bool(plan.get("is_critical_recovery", false))
	var raw_key: String = str(plan.get("prompt_key", "")).strip_edges().replace("[", "").replace("]", "").strip_edges()
	var key_txt: String = "ESPACIO" if is_critical_evade else (raw_key if not raw_key.is_empty() else "E")
	var is_wide_pill: bool = key_txt.length() >= 3
	if _key_panel != null:
		if key_txt == "ESPACIO":
			_key_panel.custom_minimum_size = Vector2(94.0, 34.0)
		elif is_wide_pill:
			_key_panel.custom_minimum_size = Vector2(72.0, 34.0)
		else:
			_key_panel.custom_minimum_size = Vector2(38.0, 38.0)
	if _key_label != null:
		_key_label.text = key_txt
		_key_label.add_theme_font_size_override("font_size", 13 if key_txt == "ESPACIO" else (15 if is_wide_pill else 20))
		_key_label.modulate = Color(0.98, 0.99, 1.0, 1.0)
	if _key_style != null:
		_key_style.border_color = accent
		_key_style.bg_color = Color(0.025, 0.036, 0.052, 0.88)
	if _timer_bar != null:
		_timer_bar.visible = true
		_timer_bar.max_value = 100.0
		_timer_bar.value = 100.0
	if _timer_fill != null:
		_timer_fill.bg_color = accent
	if _sprite != null:
		_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)

	scale = Vector3.ONE
	set_process(true)
	_last_drawn_bar_val = 100.0
	_request_viewport_redraw()
	_update_world_position()


## Muestra el botón de finalización / remate [F] con la MISMA línea gráfica exacta que [E]
## (cápsula Noir vidrio ahumado 38x38, borde brillante, pulso vivo y barrita fina de tiempo).
func show_finisher_prompt(target_body: Node3D, key_char: String = "F", accent: Color = Color(1.0, 0.82, 0.24, 1.0), window_duration: float = 0.0) -> void:
	_tracked_attacker = target_body
	_active = true
	_is_result_flash = false
	_is_persistent = (window_duration <= 0.0)
	_total_duration = maxf(0.20, window_duration) if not _is_persistent else 1.0
	_remaining = _total_duration
	_pulse_time = 0.0
	visible = true

	if _key_panel != null:
		_key_panel.custom_minimum_size = Vector2(38.0, 38.0)
	if _key_label != null:
		_key_label.text = key_char
		_key_label.add_theme_font_size_override("font_size", 20)
		_key_label.modulate = Color(0.98, 0.99, 1.0, 1.0)
	if _key_style != null:
		_key_style.border_color = accent
		_key_style.bg_color = Color(0.025, 0.036, 0.052, 0.88)
	if _timer_bar != null:
		_timer_bar.visible = not _is_persistent
		_timer_bar.max_value = 100.0
		_timer_bar.value = 100.0
	if _timer_fill != null:
		_timer_fill.bg_color = accent
	if _sprite != null:
		_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)

	scale = Vector3.ONE
	set_process(true)
	_last_drawn_bar_val = 100.0
	_request_viewport_redraw()
	_update_world_position()


func show_executed_flash(attacker: Node3D, _label_text: String, accent: Color, duration: float = 0.36) -> void:
	_tracked_attacker = attacker
	_active = true
	_is_result_flash = true
	_is_persistent = false
	_total_duration = clampf(duration, 0.22, 0.42)
	_remaining = _total_duration
	visible = true

	if _key_panel != null:
		_key_panel.custom_minimum_size = Vector2(38.0, 38.0)
	if _key_label != null:
		_key_label.text = "★"
		_key_label.add_theme_font_size_override("font_size", 20)
		_key_label.modulate = accent
	if _key_style != null:
		_key_style.border_color = accent
		_key_style.bg_color = Color(accent.r * 0.16, accent.g * 0.16, accent.b * 0.16, 0.88)
	if _timer_bar != null:
		_timer_bar.visible = false
	scale = Vector3.ONE * 1.06
	set_process(true)
	_request_viewport_redraw()
	_update_world_position()


func show_failure_flash(_reason_text: String, duration: float = 0.34) -> void:
	_active = true
	_is_result_flash = true
	_total_duration = clampf(duration, 0.22, 0.38)
	_remaining = _total_duration
	visible = true

	var red: Color = Color(1.0, 0.28, 0.24, 1.0)
	if _key_panel != null:
		_key_panel.custom_minimum_size = Vector2(38.0, 38.0)
	if _key_label != null:
		_key_label.text = "✕"
		_key_label.add_theme_font_size_override("font_size", 20)
		_key_label.modulate = red
	if _key_style != null:
		_key_style.border_color = red
		_key_style.bg_color = Color(0.18, 0.04, 0.04, 0.88)
	if _timer_bar != null:
		_timer_bar.visible = false
	scale = Vector3.ONE
	set_process(true)
	_last_drawn_bar_val = 100.0
	_request_viewport_redraw()
	_update_world_position()


func hide_prompt() -> void:
	_active = false
	_is_result_flash = false
	_is_persistent = false
	_tracked_attacker = null
	visible = false
	set_process(false)
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _request_viewport_redraw() -> void:
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	if not _active:
		return

	_pulse_time += delta
	if not _is_persistent:
		_remaining -= delta
		if _remaining <= 0.0:
			hide_prompt()
			return

	_update_world_position()
	var ratio: float = 1.0 if _is_persistent else clampf(_remaining / maxf(0.05, _total_duration), 0.0, 1.0)
	if _is_result_flash:
		if _sprite != null:
			_sprite.modulate.a = clampf(ratio * 1.4, 0.0, 1.0)
	else:
		if _timer_bar != null and _timer_bar.visible:
			var new_val: float = ratio * 100.0
			if absf(new_val - _last_drawn_bar_val) >= 1.8:
				_last_drawn_bar_val = new_val
				_timer_bar.value = new_val
				_request_viewport_redraw()
		var urgency: float = 0.35 if _is_persistent else (1.0 - ratio)
		var pulse: float = 1.0 + sin(_pulse_time * (14.0 + urgency * 14.0)) * (0.045 + urgency * 0.04)
		scale = Vector3.ONE * pulse


func _update_world_position() -> void:
	if _owner_body == null or not is_instance_valid(_owner_body):
		return
	var base_pos: Vector3 = _owner_body.global_position + Vector3(0.0, 2.02, 0.0)
	if _tracked_attacker != null and is_instance_valid(_tracked_attacker):
		var anchor: Vector3 = _owner_body.global_position.lerp(_tracked_attacker.global_position, 0.72)
		base_pos = anchor + Vector3(0.0, 1.98, 0.0)
	global_position = base_pos


func _build_widget() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "PromptViewport"
	_viewport.size = Vector2i(136, 62)
	_viewport.transparent_bg = true
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport.add_child(center)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 5)
	center.add_child(vbox)

	# Cápsula minimalista de tecla [ E ]
	_key_panel = PanelContainer.new()
	_key_panel.custom_minimum_size = Vector2(38, 38)
	_key_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_key_style = StyleBoxFlat.new()
	_key_style.bg_color = Color(0.025, 0.036, 0.052, 0.88)
	_key_style.border_color = Color(0.28, 0.90, 1.0, 1.0)
	_key_style.border_width_left = 2
	_key_style.border_width_top = 2
	_key_style.border_width_right = 2
	_key_style.border_width_bottom = 2
	_key_style.corner_radius_top_left = 5
	_key_style.corner_radius_top_right = 5
	_key_style.corner_radius_bottom_left = 5
	_key_style.corner_radius_bottom_right = 5
	_key_panel.add_theme_stylebox_override("panel", _key_style)
	vbox.add_child(_key_panel)

	_key_label = Label.new()
	_key_label.text = "E"
	_key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_key_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_key_label.add_theme_font_size_override("font_size", 20)
	_key_panel.add_child(_key_label)

	# Barrita fina fluida (misma estética exacta del HUD principal)
	_timer_bar = ProgressBar.new()
	_timer_bar.custom_minimum_size = Vector2(96, 6)
	_timer_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_timer_bar.show_percentage = false
	_timer_bar.max_value = 100.0
	_timer_bar.value = 100.0

	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.04, 0.05, 0.07, 0.85)
	bar_bg.border_color = Color(0.65, 0.76, 0.84, 0.35)
	bar_bg.border_width_left = 1
	bar_bg.border_width_top = 1
	bar_bg.border_width_right = 1
	bar_bg.border_width_bottom = 1
	bar_bg.corner_radius_top_left = 2
	bar_bg.corner_radius_top_right = 2
	bar_bg.corner_radius_bottom_left = 2
	bar_bg.corner_radius_bottom_right = 2

	_timer_fill = StyleBoxFlat.new()
	_timer_fill.bg_color = Color(0.28, 0.90, 1.0, 1.0)
	_timer_fill.corner_radius_top_left = 2
	_timer_fill.corner_radius_top_right = 2
	_timer_fill.corner_radius_bottom_left = 2
	_timer_fill.corner_radius_bottom_right = 2

	_timer_bar.add_theme_stylebox_override("background", bar_bg)
	_timer_bar.add_theme_stylebox_override("fill", _timer_fill)
	vbox.add_child(_timer_bar)

	_sprite = Sprite3D.new()
	_sprite.name = "PromptSprite3D"
	_sprite.texture = _viewport.get_texture()
	_sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.no_depth_test = true
	_sprite.pixel_size = 0.0031
	_sprite.transparent = true
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	_sprite.shaded = false
	_sprite.layers = PlanarReflection.LAYER_HIDDEN # sin reflejo en los charcos
	add_child(_sprite)
