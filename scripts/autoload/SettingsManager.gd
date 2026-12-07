extends CanvasLayer
## Gestor global simple de Configuración (Volumen General + Brillo) con guardado persistente (`user://settings.cfg`).
## Accesible desde el Menú Principal y desde el menú de Pausa [ESC] en todos los Stages y niveles UGC.

signal settings_closed()

const SETTINGS_PATH: String = "user://settings.cfg"

var master_volume: float = 1.0 # 0.0 .. 1.0
var brightness: float = 1.0    # 0.50 .. 1.75

var _is_open: bool = false
var _last_scene_id: int = 0
var _world_env_base_exposure: Dictionary = {}

var _overlay: Control = null
var _vol_slider: HSlider = null
var _vol_pct_lbl: Label = null
var _bright_slider: HSlider = null
var _bright_pct_lbl: Label = null
var _dim_fallback: ColorRect = null


func _ready() -> void:
	layer = 105
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()
	_build_ui()
	_overlay.visible = false
	_apply_audio_settings()
	_apply_brightness_settings.call_deferred()


func _process(_delta: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var sid: int = tree.current_scene.get_instance_id()
	if sid != _last_scene_id:
		_last_scene_id = sid
		_world_env_base_exposure.clear()
		_apply_brightness_settings.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if _is_open and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_settings()


func is_open() -> bool:
	return _is_open


func open_settings() -> void:
	_is_open = true
	_sync_sliders()
	_overlay.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_settings() -> void:
	if not _is_open:
		return
	_is_open = false
	_overlay.visible = false
	_save_settings()
	settings_closed.emit()


func set_master_volume(val: float) -> void:
	master_volume = clampf(val, 0.0, 1.0)
	_apply_audio_settings()
	_sync_sliders()
	_save_settings()


func set_brightness(val: float) -> void:
	brightness = clampf(val, 0.50, 1.75)
	_apply_brightness_settings()
	_sync_sliders()
	_save_settings()


func _apply_audio_settings() -> void:
	var bus_idx: int = AudioServer.get_bus_index("Master")
	if bus_idx < 0:
		return
	if master_volume <= 0.005:
		AudioServer.set_bus_mute(bus_idx, true)
		AudioServer.set_bus_volume_db(bus_idx, -80.0)
	else:
		AudioServer.set_bus_mute(bus_idx, false)
		AudioServer.set_bus_volume_db(bus_idx, linear_to_db(master_volume))


func _apply_brightness_settings() -> void:
	var tree: SceneTree = get_tree()
	var found_world_env: bool = false
	if tree != null and tree.current_scene != null:
		var envs: Array[WorldEnvironment] = []
		_collect_world_envs(tree.current_scene, envs)
		for we: WorldEnvironment in envs:
			if we.environment == null:
				continue
			found_world_env = true
			var env: Environment = we.environment
			var eid: int = we.get_instance_id()
			if not _world_env_base_exposure.has(eid):
				_world_env_base_exposure[eid] = env.tonemap_exposure
			var base_exp: float = float(_world_env_base_exposure[eid])
			# Escala exposición y brillo de forma natural en Forward+ y WebGL2 (gl_compatibility)
			env.tonemap_exposure = clampf(base_exp * brightness, 0.35, 3.2)
			env.adjustment_enabled = true
			env.adjustment_brightness = clampf(lerpf(0.68, 1.48, (brightness - 0.50) / 1.25), 0.55, 1.65)

	# Ajuste visual suave también en escenas 2D (o brillo muy bajo/alto)
	if _dim_fallback != null:
		if not found_world_env:
			if brightness < 0.99:
				_dim_fallback.visible = true
				_dim_fallback.color = Color(0.0, 0.0, 0.0, clampf((1.0 - brightness) * 0.85, 0.0, 0.55))
			elif brightness > 1.01:
				_dim_fallback.visible = true
				_dim_fallback.color = Color(1.0, 1.0, 1.0, clampf((brightness - 1.0) * 0.22, 0.0, 0.18))
			else:
				_dim_fallback.visible = false
		else:
			_dim_fallback.visible = false


func _collect_world_envs(node: Node, out_list: Array[WorldEnvironment]) -> void:
	if node is WorldEnvironment:
		out_list.append(node as WorldEnvironment)
	for child: Node in node.get_children():
		_collect_world_envs(child, out_list)


func _load_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		master_volume = clampf(float(cfg.get_value("audio", "master_volume", 1.0)), 0.0, 1.0)
		brightness = clampf(float(cfg.get_value("video", "brightness", 1.0)), 0.50, 1.75)


func _save_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("video", "brightness", brightness)
	cfg.save(SETTINGS_PATH)


func _sync_sliders() -> void:
	if _vol_slider != null:
		_vol_slider.set_value_no_signal(master_volume * 100.0)
	if _vol_pct_lbl != null:
		_vol_pct_lbl.text = "%d%%" % int(round(master_volume * 100.0))
	if _bright_slider != null:
		_bright_slider.set_value_no_signal(brightness * 100.0)
	if _bright_pct_lbl != null:
		_bright_pct_lbl.text = "%d%%" % int(round(brightness * 100.0))


func _build_ui() -> void:
	_dim_fallback = ColorRect.new()
	_dim_fallback.name = "BrightnessOverlay2D"
	_dim_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim_fallback.visible = false
	add_child(_dim_fallback)

	_overlay = Control.new()
	_overlay.name = "SettingsOverlay"
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.022, 0.034, 0.78)
	_overlay.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.032, 0.044, 0.062, 0.96)
	sb.border_color = Color(0.45, 0.78, 0.90, 0.55)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 7
	sb.corner_radius_top_right = 7
	sb.corner_radius_bottom_left = 7
	sb.corner_radius_bottom_right = 7
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 22
	sb.content_margin_bottom = 24
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.62)
	sb.shadow_size = 20
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	var top_bar: ColorRect = ColorRect.new()
	top_bar.custom_minimum_size = Vector2(0, 3)
	top_bar.color = Color(0.32, 0.86, 0.96, 1.0)
	vbox.add_child(top_bar)

	var title_box: VBoxContainer = VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 2)
	vbox.add_child(title_box)

	var kicker: Label = Label.new()
	kicker.text = "AJUSTES RÁPIDOS"
	kicker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kicker.add_theme_font_size_override("font_size", 11)
	kicker.modulate = Color(0.48, 0.86, 0.96, 0.90)
	title_box.add_child(kicker)

	var title: Label = Label.new()
	title.text = "CONFIGURACIÓN"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.modulate = Color(0.96, 0.98, 1.0, 1.0)
	title_box.add_child(title)

	var div1: ColorRect = ColorRect.new()
	div1.custom_minimum_size = Vector2(0, 1)
	div1.color = Color(1.0, 1.0, 1.0, 0.12)
	vbox.add_child(div1)

	# 1. VOLUMEN GENERAL
	var vol_group: VBoxContainer = VBoxContainer.new()
	vol_group.add_theme_constant_override("separation", 6)
	vbox.add_child(vol_group)

	var vol_head: HBoxContainer = HBoxContainer.new()
	vol_group.add_child(vol_head)

	var vol_lbl: Label = Label.new()
	vol_lbl.text = "VOLUMEN GENERAL"
	vol_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_lbl.add_theme_font_size_override("font_size", 13)
	vol_lbl.modulate = Color(0.86, 0.92, 0.96, 0.95)
	vol_head.add_child(vol_lbl)

	_vol_pct_lbl = Label.new()
	_vol_pct_lbl.text = "100%"
	_vol_pct_lbl.add_theme_font_size_override("font_size", 13)
	_vol_pct_lbl.modulate = Color(0.38, 0.94, 0.72, 1.0)
	vol_head.add_child(_vol_pct_lbl)

	_vol_slider = HSlider.new()
	_vol_slider.min_value = 0.0
	_vol_slider.max_value = 100.0
	_vol_slider.step = 1.0
	_vol_slider.value = master_volume * 100.0
	_vol_slider.value_changed.connect(func(v: float) -> void:
		master_volume = clampf(v / 100.0, 0.0, 1.0)
		_apply_audio_settings()
		if _vol_pct_lbl != null:
			_vol_pct_lbl.text = "%d%%" % int(round(v))
	)
	vol_group.add_child(_vol_slider)

	# 2. BRILLO
	var bright_group: VBoxContainer = VBoxContainer.new()
	bright_group.add_theme_constant_override("separation", 6)
	vbox.add_child(bright_group)

	var bright_head: HBoxContainer = HBoxContainer.new()
	bright_group.add_child(bright_head)

	var bright_lbl: Label = Label.new()
	bright_lbl.text = "BRILLO"
	bright_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bright_lbl.add_theme_font_size_override("font_size", 13)
	bright_lbl.modulate = Color(0.86, 0.92, 0.96, 0.95)
	bright_head.add_child(bright_lbl)

	_bright_pct_lbl = Label.new()
	_bright_pct_lbl.text = "100%"
	_bright_pct_lbl.add_theme_font_size_override("font_size", 13)
	_bright_pct_lbl.modulate = Color(1.0, 0.84, 0.36, 1.0)
	bright_head.add_child(_bright_pct_lbl)

	_bright_slider = HSlider.new()
	_bright_slider.min_value = 50.0
	_bright_slider.max_value = 175.0
	_bright_slider.step = 1.0
	_bright_slider.value = brightness * 100.0
	_bright_slider.value_changed.connect(func(v: float) -> void:
		brightness = clampf(v / 100.0, 0.50, 1.75)
		_apply_brightness_settings()
		if _bright_pct_lbl != null:
			_bright_pct_lbl.text = "%d%%" % int(round(v))
	)
	bright_group.add_child(_bright_slider)

	var div2: ColorRect = ColorRect.new()
	div2.custom_minimum_size = Vector2(0, 1)
	div2.color = Color(1.0, 1.0, 1.0, 0.12)
	vbox.add_child(div2)

	# Botones Restablecer y Cerrar
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var reset_btn: Button = _make_btn("RESTABLECER", Color(0.11, 0.15, 0.21, 0.92), Color(0.48, 0.62, 0.74, 0.55))
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(func() -> void:
		set_master_volume(1.0)
		set_brightness(1.0)
	)
	btn_row.add_child(reset_btn)

	var close_btn: Button = _make_btn("GUARDAR Y CERRAR", Color(0.12, 0.42, 0.30, 0.94), Color(0.28, 0.92, 0.60, 0.85))
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.pressed.connect(close_settings)
	btn_row.add_child(close_btn)

	_sync_sliders()


func _make_btn(label_text: String, bg_col: Color, border_col: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 44)
	btn.add_theme_font_size_override("font_size", 13)
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = bg_col
	normal.border_color = border_col
	normal.border_width_left = 3
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.corner_radius_top_left = 5
	normal.corner_radius_top_right = 5
	normal.corner_radius_bottom_left = 5
	normal.corner_radius_bottom_right = 5
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_col.lightened(0.14)
	hover.border_color = border_col.lightened(0.22)
	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_col.darkened(0.16)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn
