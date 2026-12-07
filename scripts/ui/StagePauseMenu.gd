class_name StagePauseMenu
extends CanvasLayer
## Overlay AAA Noir con fondo esmerilado en tiempo real (`ui_frosted_blur.gdshader`) para Pausa [ESC],
## Stage Completado y Derrota. Reutilizable automáticamente en todos los Stages y escenarios UGC.

@export var player_path: NodePath
@export var stage_manager_path: NodePath
@export var main_menu_scene_path: String = "res://scenes/ui/MainMenu.tscn"

var _overlay: Control = null
var _panel_style: StyleBoxFlat = null
var _top_accent: ColorRect = null
var _kicker_label: Label = null
var _title_label: Label = null
var _subtitle_label: Label = null
var _stats_label: Label = null
var _resume_btn: Button = null
var _next_stage_btn: Button = null
var _settings_btn: Button = null
var _retry_btn: Button = null
var _menu_btn: Button = null

var _stage_mgr: StageFlowManager = null
var _is_open: bool = false
var _is_end_screen: bool = false
var _next_stage_scene: String = ""


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()
	_overlay.visible = false

	var player: PlayerController = get_node_or_null(player_path) as PlayerController
	if player != null and player.combat_component != null:
		player.combat_component.died.connect(_on_player_died)

	_stage_mgr = get_node_or_null(stage_manager_path) as StageFlowManager
	if _stage_mgr != null:
		_stage_mgr.stage_completed.connect(_on_stage_completed)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		if SettingsManager != null and SettingsManager.is_open():
			get_viewport().set_input_as_handled()
			SettingsManager.close_settings()
			return
		if _is_end_screen:
			return
		get_viewport().set_input_as_handled()
		if _is_open:
			_close_pause()
		else:
			_open_pause()


func _open_pause() -> void:
	_is_open = true
	_is_end_screen = false
	_apply_overlay_theme(Color(0.55, 0.82, 0.90, 1.0))
	_kicker_label.text = "COMBATE EN PAUSA"
	_title_label.text = "PAUSA"
	_title_label.modulate = Color(0.96, 0.98, 1.0, 1.0)
	_subtitle_label.text = "Tómate un respiro o cambia de escenario desde el menú principal."
	_refresh_stats_line()
	_resume_btn.visible = true
	_next_stage_btn.visible = false
	_retry_btn.text = "REINICIAR STAGE"
	_overlay.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_pause() -> void:
	_is_open = false
	_overlay.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _on_stage_completed(_stage_id: StringName, next_scene: String) -> void:
	_next_stage_scene = next_scene
	get_tree().create_timer(1.4, true, false, true).timeout.connect(func() -> void:
		if not is_instance_valid(self):
			return
		_is_open = true
		_is_end_screen = true
		var green_accent: Color = Color(0.24, 0.94, 0.54, 1.0)
		_apply_overlay_theme(green_accent)
		_kicker_label.text = "OPERACIÓN COMPLETADA"
		_title_label.text = "ZONA DESPEJADA"
		_title_label.modulate = green_accent
		_subtitle_label.text = "Todos los hostiles neutralizados. Continúa al siguiente escenario o repite este combate."
		_refresh_stats_line()
		_resume_btn.visible = false
		_next_stage_btn.visible = (not _next_stage_scene.is_empty() and ResourceLoader.exists(_next_stage_scene))
		_retry_btn.text = "REPETIR STAGE"
		_overlay.visible = true
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)


func _on_player_died(_victim: Node3D) -> void:
	get_tree().create_timer(1.35, true, false, true).timeout.connect(func() -> void:
		if not is_instance_valid(self):
			return
		_is_open = true
		_is_end_screen = true
		var red_accent: Color = Color(1.0, 0.28, 0.24, 1.0)
		_apply_overlay_theme(red_accent)
		_kicker_label.text = "DERROTA"
		_title_label.text = "INCAPACITADO"
		_title_label.modulate = red_accent
		_subtitle_label.text = "Has caído en combate. Levántate y vuelve a intentarlo."
		_refresh_stats_line()
		_resume_btn.visible = false
		_next_stage_btn.visible = false
		_retry_btn.text = "REINTENTAR STAGE"
		_overlay.visible = true
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)


func _refresh_stats_line() -> void:
	if _stats_label == null:
		return
	if _stage_mgr != null:
		var stage_title: String = _stage_mgr.stage_config.stage_name if _stage_mgr.stage_config != null else "Stage"
		_stats_label.text = "%s   •   Neutralizados: %d / %d" % [
			stage_title.to_upper(),
			_stage_mgr.get_total_defeated(),
			_stage_mgr.get_total_expected(),
		]
		_stats_label.visible = true
	else:
		_stats_label.visible = false


func _apply_overlay_theme(accent: Color) -> void:
	if _top_accent != null:
		_top_accent.color = accent
	if _kicker_label != null:
		_kicker_label.modulate = accent.lightened(0.22)
	if _panel_style != null:
		_panel_style.border_color = Color(accent.r, accent.g, accent.b, 0.55)


func _on_retry_pressed() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if CombatDirector != null:
		CombatDirector.reset_encounter()
	var cur_path: String = get_tree().current_scene.scene_file_path if get_tree().current_scene != null else ""
	if SceneTransitionLoader != null and not cur_path.is_empty():
		var title_t: String = _stage_mgr.stage_config.stage_name if (_stage_mgr != null and _stage_mgr.stage_config != null) else "REINICIANDO STAGE"
		SceneTransitionLoader.load_scene(cur_path, title_t, "Recargando escenario y combatientes...", Color(0.32, 0.85, 0.96, 1.0), true)
	else:
		get_tree().reload_current_scene()


func _on_next_stage_pressed() -> void:
	if _next_stage_scene.is_empty() or not ResourceLoader.exists(_next_stage_scene):
		return
	get_tree().paused = false
	Engine.time_scale = 1.0
	if CombatDirector != null:
		CombatDirector.reset_encounter()
	if SceneTransitionLoader != null:
		SceneTransitionLoader.load_scene(_next_stage_scene, "SIGUIENTE OPERACIÓN", "Cargando nuevo escenario y efectos...", Color(0.24, 0.94, 0.54, 1.0), true)
	else:
		get_tree().change_scene_to_file(_next_stage_scene)


func _on_main_menu_pressed() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if CombatDirector != null:
		CombatDirector.reset_encounter()
	if ResourceLoader.exists(main_menu_scene_path):
		if SceneTransitionLoader != null:
			SceneTransitionLoader.load_scene(main_menu_scene_path, "MENÚ PRINCIPAL", "Volviendo a selección de escenarios...", Color(0.55, 0.82, 0.92, 1.0), false)
		else:
			get_tree().change_scene_to_file(main_menu_scene_path)


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	# Fondo desenfocado esmerilado en tiempo real sobre el 3D congelado
	var dimmer: ColorRect = ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var blur_res: Resource = load("res://shaders/ui_frosted_blur.gdshader")
	if blur_res is Shader:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = blur_res as Shader
		mat.set_shader_parameter(&"blur_lod", 2.5)
		mat.set_shader_parameter(&"tint_color", Color(0.018, 0.024, 0.036, 0.72))
		dimmer.material = mat
	dimmer.color = Color(0.02, 0.03, 0.045, 0.78)
	_overlay.add_child(dimmer)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	_panel_style = StyleBoxFlat.new()
	_panel_style.bg_color = Color(0.030, 0.042, 0.058, 0.90)
	_panel_style.border_color = Color(0.55, 0.82, 0.90, 0.55)
	_panel_style.border_width_left = 1
	_panel_style.border_width_top = 1
	_panel_style.border_width_right = 1
	_panel_style.border_width_bottom = 1
	_panel_style.corner_radius_top_left = 6
	_panel_style.corner_radius_top_right = 6
	_panel_style.corner_radius_bottom_left = 6
	_panel_style.corner_radius_bottom_right = 6
	_panel_style.content_margin_left = 28
	_panel_style.content_margin_right = 28
	_panel_style.content_margin_top = 22
	_panel_style.content_margin_bottom = 26
	_panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	_panel_style.shadow_size = 18
	panel.add_theme_stylebox_override("panel", _panel_style)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	_top_accent = ColorRect.new()
	_top_accent.custom_minimum_size = Vector2(0, 3)
	_top_accent.color = Color(0.55, 0.82, 0.90, 1.0)
	vbox.add_child(_top_accent)

	_kicker_label = Label.new()
	_kicker_label.text = "COMBATE EN PAUSA"
	_kicker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_kicker_label.add_theme_font_size_override("font_size", 11)
	vbox.add_child(_kicker_label)

	_title_label = Label.new()
	_title_label.text = "PAUSA"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 32)
	vbox.add_child(_title_label)

	_stats_label = Label.new()
	_stats_label.text = ""
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_label.add_theme_font_size_override("font_size", 12)
	_stats_label.modulate = Color(0.72, 0.82, 0.88, 0.88)
	vbox.add_child(_stats_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = ""
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 13)
	_subtitle_label.modulate = Color(0.72, 0.78, 0.85, 0.88)
	vbox.add_child(_subtitle_label)

	var div: ColorRect = ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(1.0, 1.0, 1.0, 0.12)
	vbox.add_child(div)

	_resume_btn = _make_menu_button("CONTINUAR COMBATE", Color(0.12, 0.44, 0.28, 0.92), Color(0.28, 0.92, 0.56, 0.82))
	_resume_btn.pressed.connect(_close_pause)
	vbox.add_child(_resume_btn)

	_next_stage_btn = _make_menu_button("SIGUIENTE STAGE  ▸", Color(0.56, 0.34, 0.10, 0.94), Color(1.0, 0.70, 0.24, 0.88))
	_next_stage_btn.visible = false
	_next_stage_btn.pressed.connect(_on_next_stage_pressed)
	vbox.add_child(_next_stage_btn)

	_retry_btn = _make_menu_button("REINICIAR STAGE", Color(0.10, 0.18, 0.28, 0.90), Color(0.40, 0.70, 0.94, 0.65))
	_retry_btn.pressed.connect(_on_retry_pressed)
	vbox.add_child(_retry_btn)

	_settings_btn = _make_menu_button("CONFIGURACIÓN", Color(0.11, 0.16, 0.24, 0.90), Color(0.42, 0.80, 0.92, 0.65))
	_settings_btn.pressed.connect(func() -> void:
		if SettingsManager != null:
			SettingsManager.open_settings()
	)
	vbox.add_child(_settings_btn)

	_menu_btn = _make_menu_button("VOLVER AL MENÚ PRINCIPAL", Color(0.14, 0.11, 0.14, 0.88), Color(0.68, 0.38, 0.40, 0.52))
	_menu_btn.pressed.connect(_on_main_menu_pressed)
	vbox.add_child(_menu_btn)


func _make_menu_button(label_text: String, bg_color: Color, border_color: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 46)
	btn.add_theme_font_size_override("font_size", 14)
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.border_color = border_color
	normal.border_width_left = 3
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.corner_radius_top_left = 5
	normal.corner_radius_top_right = 5
	normal.corner_radius_bottom_left = 5
	normal.corner_radius_bottom_right = 5
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_color.lightened(0.14)
	hover.border_color = border_color.lightened(0.22)
	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_color.darkened(0.16)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	return btn
