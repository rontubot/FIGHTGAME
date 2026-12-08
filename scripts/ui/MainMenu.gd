class_name MainMenu
extends Control
## Menú Principal AAA Noir (100% Data-Driven y UGC-Ready).
## - Fondo animado por shader con lluvia nocturna y acento cromático dinámico según el Stage seleccionado
##   (Verde Neón "BirraVerde" en Stage 1 / Ámbar Pasillo "Daredevil Fight" en Stage 2).
## - Tarjetas de Stage estilo vidrio ahumado, dossier táctico, teclas en cápsulas modernas y navegación por teclado/mouse.

@export_file("*.json") var stages_catalog_path: String = "res://data/stages/stages_catalog.json"

var _stages: Array[Dictionary] = []
var _selected_index: int = 0
var _stage_buttons: Array[Button] = []

var _bg_mat: ShaderMaterial = null
var _accent_bar: ColorRect = null
var _right_panel_style: StyleBoxFlat = null
var _banner_strip: ColorRect = null
var _detail_kicker: Label = null
var _detail_title: Label = null
var _detail_subtitle: Label = null
var _detail_desc: Label = null
var _detail_diff_pill: Label = null
var _play_button: Button = null
var _status_label: Label = null
var _stage_list_vbox: VBoxContainer = null

var _current_accent: Color = Color(0.18, 0.92, 0.48, 1.0)
var _target_accent: Color = Color(0.18, 0.92, 0.48, 1.0)
var _current_secondary: Color = Color(0.10, 0.26, 0.38, 1.0)
var _target_secondary: Color = Color(0.10, 0.26, 0.38, 1.0)
var _shader_time: float = 0.0


func _ready() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if CombatDirector != null:
		CombatDirector.reset_encounter()
	if SoundManager != null:
		SoundManager.stop_alley_ambience()

	_load_stages_catalog()
	_build_ui()
	_populate_stage_cards()
	if not _stages.is_empty():
		_select_stage(0)


func _process(delta: float) -> void:
	_shader_time += delta
	_current_accent = _current_accent.lerp(_target_accent, clampf(delta * 5.0, 0.0, 1.0))
	_current_secondary = _current_secondary.lerp(_target_secondary, clampf(delta * 5.0, 0.0, 1.0))
	if _bg_mat != null:
		_bg_mat.set_shader_parameter(&"time_sec", _shader_time)
		_bg_mat.set_shader_parameter(&"accent_color", _current_accent)
		_bg_mat.set_shader_parameter(&"secondary_color", _current_secondary)
	if _accent_bar != null:
		_accent_bar.color = _current_accent
	if _banner_strip != null:
		_banner_strip.color = Color(_current_accent.r, _current_accent.g, _current_accent.b, 0.85)
	if _right_panel_style != null:
		_right_panel_style.border_color = Color(_current_accent.r, _current_accent.g, _current_accent.b, 0.52)


func _unhandled_input(event: InputEvent) -> void:
	if _stages.is_empty():
		return
	if event.is_action_pressed(&"ui_down"):
		_select_stage((_selected_index + 1) % _stages.size())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_up"):
		_select_stage((_selected_index - 1 + _stages.size()) % _stages.size())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_accept") and _play_button != null and not _play_button.disabled:
		_on_play_pressed()
		get_viewport().set_input_as_handled()


func _load_stages_catalog() -> void:
	_stages.clear()
	if FileAccess.file_exists(stages_catalog_path):
		var raw: String = FileAccess.get_file_as_string(stages_catalog_path)
		var parsed: Variant = JSON.parse_string(raw)
		if parsed is Dictionary:
			var list_var: Variant = (parsed as Dictionary).get("stages", [])
			if list_var is Array:
				for item: Variant in (list_var as Array):
					if item is Dictionary:
						_stages.append(item as Dictionary)

	if _stages.is_empty():
		_stages.append({
			"stage_id": "stage_01_alley",
			"stage_number": 1,
			"title": "El Callejón",
			"subtitle": "Sigilo, confrontación callejera y emboscada de banda",
			"description": "Stage 1 base.",
			"difficulty": "NORMAL",
			"scene_path": "res://scenes/stages/alley_stage_01.tscn",
			"unlocked": true,
		})


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# 1. Fondo cinematográfico Noir con lluvia animada y reflejos de neón/ámbar
	var bg: ColorRect = ColorRect.new()
	bg.name = "NoirAnimatedBackdrop"
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg_shader: Resource = load("res://shaders/noir_menu_bg.gdshader")
	if bg_shader is Shader:
		_bg_mat = ShaderMaterial.new()
		_bg_mat.shader = bg_shader as Shader
		_bg_mat.set_shader_parameter(&"accent_color", _current_accent)
		_bg_mat.set_shader_parameter(&"secondary_color", _current_secondary)
		bg.material = _bg_mat
	bg.color = Color(0.025, 0.032, 0.045, 1.0)
	add_child(bg)

	# Línea luminosa superior ultra-fina
	_accent_bar = ColorRect.new()
	_accent_bar.anchor_right = 1.0
	_accent_bar.offset_bottom = 3.0
	_accent_bar.color = _current_accent
	add_child(_accent_bar)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 52)
	margin.add_theme_constant_override("margin_right", 52)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 30)
	add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 22)
	margin.add_child(root_vbox)

	# 2. CABECERA MODERNA CON EMBLEMA ROMBOIDAL + IDENTIDAD VISUAL
	var header_row: HBoxContainer = HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 16)
	root_vbox.add_child(header_row)

	var emblem: PlayerSilhouetteDiamond = PlayerSilhouetteDiamond.new()
	emblem.custom_minimum_size = Vector2(58, 58)
	header_row.add_child(emblem)

	var title_col: VBoxContainer = VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_col.add_theme_constant_override("separation", 2)
	header_row.add_child(title_col)

	var brand_kicker: Label = Label.new()
	brand_kicker.text = "PROJECT ALLEYWAY  //  TACTICAL BRAWLER ENGINE"
	brand_kicker.add_theme_font_size_override("font_size", 11)
	brand_kicker.modulate = Color(0.62, 0.74, 0.78, 0.82)
	title_col.add_child(brand_kicker)

	var title_lbl: Label = Label.new()
	title_lbl.text = "NIGHTFALL BRAWLER"
	title_lbl.add_theme_font_size_override("font_size", 36)
	title_lbl.modulate = Color(0.96, 0.98, 0.99, 1.0)
	title_col.add_child(title_lbl)

	var engine_badge: PanelContainer = _make_pill_badge("FORWARD+  •  FÍSICA 3D  •  UGC READY", Color(0.10, 0.14, 0.18, 0.75), Color(0.42, 0.56, 0.64, 0.45))
	engine_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(engine_badge)

	# 3. CUERPO PRINCIPAL EN 2 COLUMNAS GLASSMORPHIC
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 24)
	root_vbox.add_child(split)

	# COLUMNA IZQUIERDA: Selector de Escenarios
	var left_panel: PanelContainer = _make_glass_panel(Color(0.035, 0.048, 0.066, 0.78), Color(0.32, 0.42, 0.50, 0.35))
	left_panel.custom_minimum_size = Vector2(390, 0)
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(left_panel)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 12)
	left_panel.add_child(left_vbox)

	var list_header_row: HBoxContainer = HBoxContainer.new()
	left_vbox.add_child(list_header_row)

	var list_heading: Label = Label.new()
	list_heading.text = "ESCENARIOS"
	list_heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_heading.add_theme_font_size_override("font_size", 14)
	list_heading.modulate = Color(0.76, 0.84, 0.90, 0.92)
	list_header_row.add_child(list_heading)

	var list_count: Label = Label.new()
	list_count.text = "%d STAGES" % _stages.size()
	list_count.add_theme_font_size_override("font_size", 11)
	list_count.modulate = Color(0.55, 0.66, 0.74, 0.75)
	list_header_row.add_child(list_count)

	var left_div: ColorRect = ColorRect.new()
	left_div.custom_minimum_size = Vector2(0, 1)
	left_div.color = Color(1.0, 1.0, 1.0, 0.10)
	left_vbox.add_child(left_div)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vbox.add_child(scroll)

	_stage_list_vbox = VBoxContainer.new()
	_stage_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_list_vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(_stage_list_vbox)

	var nav_hint: Label = Label.new()
	nav_hint.text = "↑ / ↓ Seleccionar   •   ENTER Iniciar"
	nav_hint.add_theme_font_size_override("font_size", 11)
	nav_hint.modulate = Color(0.56, 0.66, 0.74, 0.62)
	left_vbox.add_child(nav_hint)

	# COLUMNA DERECHA: Dossier del Stage Seleccionado + Controles + Botón Principal
	var right_panel: PanelContainer = _make_glass_panel(Color(0.032, 0.044, 0.060, 0.82), Color(0.18, 0.92, 0.48, 0.50))
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_panel_style = right_panel.get_theme_stylebox("panel") as StyleBoxFlat
	split.add_child(right_panel)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 14)
	right_panel.add_child(right_vbox)

	# Cabecera del Dossier con barra cromática del Stage
	var dossier_head: HBoxContainer = HBoxContainer.new()
	dossier_head.add_theme_constant_override("separation", 12)
	right_vbox.add_child(dossier_head)

	_banner_strip = ColorRect.new()
	_banner_strip.custom_minimum_size = Vector2(5, 62)
	_banner_strip.color = _current_accent
	dossier_head.add_child(_banner_strip)

	var dossier_titles: VBoxContainer = VBoxContainer.new()
	dossier_titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dossier_titles.add_theme_constant_override("separation", 2)
	dossier_head.add_child(dossier_titles)

	_detail_kicker = Label.new()
	_detail_kicker.add_theme_font_size_override("font_size", 12)
	_detail_kicker.modulate = Color(0.72, 0.84, 0.90, 0.88)
	dossier_titles.add_child(_detail_kicker)

	_detail_title = Label.new()
	_detail_title.add_theme_font_size_override("font_size", 32)
	_detail_title.modulate = Color(0.98, 0.99, 1.0, 1.0)
	dossier_titles.add_child(_detail_title)

	_detail_diff_pill = Label.new()
	_detail_diff_pill.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_detail_diff_pill.add_theme_font_size_override("font_size", 12)
	dossier_head.add_child(_detail_diff_pill)

	_detail_subtitle = Label.new()
	_detail_subtitle.add_theme_font_size_override("font_size", 15)
	_detail_subtitle.modulate = Color(0.74, 0.88, 0.94, 0.96)
	_detail_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vbox.add_child(_detail_subtitle)

	_detail_desc = Label.new()
	_detail_desc.add_theme_font_size_override("font_size", 13)
	_detail_desc.modulate = Color(0.78, 0.82, 0.88, 0.86)
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vbox.add_child(_detail_desc)

	var mid_div: ColorRect = ColorRect.new()
	mid_div.custom_minimum_size = Vector2(0, 1)
	mid_div.color = Color(1.0, 1.0, 1.0, 0.10)
	right_vbox.add_child(mid_div)

	# Cuadrícula moderna de Controles con cápsulas de tecla
	var ctrl_heading: Label = Label.new()
	ctrl_heading.text = "SISTEMA DE COMBATE Y ENTORNO"
	ctrl_heading.add_theme_font_size_override("font_size", 12)
	ctrl_heading.modulate = Color(0.68, 0.78, 0.85, 0.85)
	right_vbox.add_child(ctrl_heading)

	var controls_grid: GridContainer = GridContainer.new()
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("h_separation", 18)
	controls_grid.add_theme_constant_override("v_separation", 8)
	right_vbox.add_child(controls_grid)

	_add_control_chip(controls_grid, "WASD + SHIFT", "Juego de pies / Sprint")
	_add_control_chip(controls_grid, "ESPACIO + WASD", "Cubrirse + Slip / Duck")
	_add_control_chip(controls_grid, "CLIC IZQ / DER", "Boxeo ligero y pesado")
	_add_control_chip(controls_grid, "E", "Contra / Esquive aéreo / Puertas")
	_add_control_chip(controls_grid, "RUEDITA MOUSE", "Lanzar arma u objeto apuntado")
	_add_control_chip(controls_grid, "C  •  F  •  ESC", "Sigilo  •  Remate KO  •  Pausa")

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vbox.add_child(spacer)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.modulate = Color(1.0, 0.48, 0.36, 0.95)
	right_vbox.add_child(_status_label)

	# Fila inferior de botones CTA
	var actions_row: HBoxContainer = HBoxContainer.new()
	actions_row.add_theme_constant_override("separation", 12)
	right_vbox.add_child(actions_row)

	_play_button = Button.new()
	_play_button.text = "INICIAR STAGE"
	_play_button.custom_minimum_size = Vector2(220, 52)
	_play_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_button.add_theme_font_size_override("font_size", 17)
	_play_button.pressed.connect(_on_play_pressed)
	actions_row.add_child(_play_button)

	var settings_btn: Button = Button.new()
	settings_btn.text = "CONFIGURACIÓN"
	settings_btn.custom_minimum_size = Vector2(168, 52)
	settings_btn.add_theme_font_size_override("font_size", 14)
	_style_sleek_button(settings_btn, Color(0.10, 0.16, 0.24, 0.92), Color(0.38, 0.72, 0.92, 0.65))
	settings_btn.pressed.connect(func() -> void:
		if SettingsManager != null:
			SettingsManager.open_settings()
	)
	actions_row.add_child(settings_btn)

	var quit_btn: Button = Button.new()
	quit_btn.text = "SALIR"
	quit_btn.custom_minimum_size = Vector2(126, 52)
	quit_btn.add_theme_font_size_override("font_size", 14)
	_style_sleek_button(quit_btn, Color(0.11, 0.13, 0.17, 0.92), Color(0.45, 0.50, 0.58, 0.45))
	quit_btn.pressed.connect(func() -> void: get_tree().quit())
	quit_btn.visible = not OS.has_feature("web")
	actions_row.add_child(quit_btn)


func _populate_stage_cards() -> void:
	_stage_buttons.clear()
	for child: Node in _stage_list_vbox.get_children():
		child.queue_free()

	for i: int in range(_stages.size()):
		var stage: Dictionary = _stages[i]
		var num: int = int(stage.get("stage_number", i + 1))
		var title: String = str(stage.get("title", "Stage %d" % num))
		var diff: String = str(stage.get("difficulty", "NORMAL"))
		var unlocked: bool = bool(stage.get("unlocked", false))
		var scene_path: String = str(stage.get("scene_path", ""))
		var playable: bool = unlocked and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(0, 76)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 14)
		var state_tag: String = "● LISTO" if playable else "○ PRÓXIMAMENTE"
		btn.text = "  0%d  |  %s\n  %s   •   %s" % [num, title.to_upper(), state_tag, diff]
		var idx: int = i
		btn.pressed.connect(func() -> void: _select_stage(idx))
		_stage_list_vbox.add_child(btn)
		_stage_buttons.append(btn)


func _select_stage(index: int) -> void:
	if index < 0 or index >= _stages.size():
		return
	_selected_index = index
	var stage: Dictionary = _stages[index]
	var stage_id: String = str(stage.get("stage_id", ""))
	var num: int = int(stage.get("stage_number", index + 1))
	var title: String = str(stage.get("title", "Stage"))
	var subtitle: String = str(stage.get("subtitle", ""))
	var desc: String = str(stage.get("description", ""))
	var diff: String = str(stage.get("difficulty", "NORMAL"))
	var unlocked: bool = bool(stage.get("unlocked", false))
	var scene_path: String = str(stage.get("scene_path", ""))
	var playable: bool = unlocked and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

	# Acento atmosférico propio de cada escenario (Verde Neón Callejón / Ámbar Pasillo / Carmesí Escalera / Azul Puerto)
	if stage_id.contains("stairwell"):
		_target_accent = Color(0.96, 0.24, 0.18, 1.0)
		_target_secondary = Color(0.36, 0.08, 0.08, 1.0)
	elif stage_id.contains("daredevil"):
		_target_accent = Color(1.0, 0.66, 0.22, 1.0)
		_target_secondary = Color(0.45, 0.24, 0.08, 1.0)
	elif stage_id.contains("alley"):
		_target_accent = Color(0.18, 0.94, 0.50, 1.0)
		_target_secondary = Color(0.10, 0.28, 0.42, 1.0)
	else:
		_target_accent = Color(0.32, 0.72, 0.96, 1.0)
		_target_secondary = Color(0.12, 0.18, 0.30, 1.0)

	_detail_kicker.text = "OPERACIÓN 0%d  //  %s" % [num, "DISPONIBLE" if playable else "BLOQUEADO"]
	_detail_kicker.modulate = _target_accent.lightened(0.25)
	_detail_title.text = title.to_upper()
	_detail_subtitle.text = subtitle
	_detail_desc.text = desc
	_detail_diff_pill.text = "[ %s ]" % diff
	_detail_diff_pill.modulate = _target_accent

	_play_button.disabled = not playable
	_play_button.text = "INICIAR  —  %s" % title.to_upper() if playable else "ESCENARIO EN DESARROLLO"
	_style_sleek_button(_play_button, _target_accent.darkened(0.28) if playable else Color(0.12, 0.14, 0.18, 0.7), _target_accent)
	_status_label.text = "" if playable else "Añade la escena en stages_catalog.json para desbloquear este stage."

	for i: int in range(_stage_buttons.size()):
		var b: Button = _stage_buttons[i]
		var is_sel: bool = (i == _selected_index)
		var st_unlocked: bool = bool(_stages[i].get("unlocked", false))
		var bg_c: Color = Color(0.09, 0.13, 0.18, 0.94) if is_sel else (Color(0.05, 0.07, 0.10, 0.76) if st_unlocked else Color(0.035, 0.045, 0.06, 0.55))
		var brd_c: Color = _target_accent if is_sel else Color(0.26, 0.34, 0.42, 0.38)
		_style_stage_card_button(b, bg_c, brd_c, is_sel)


func _on_play_pressed() -> void:
	if _selected_index < 0 or _selected_index >= _stages.size():
		return
	var stage: Dictionary = _stages[_selected_index]
	var scene_path: String = str(stage.get("scene_path", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		_status_label.text = "No se encontró la escena del stage: %s" % scene_path
		return
	get_tree().paused = false
	Engine.time_scale = 1.0
	var title_txt: String = str(stage.get("title", "Escenario"))
	var sub_txt: String = str(stage.get("subtitle", "Cargando mapa y combatientes..."))
	if SceneTransitionLoader != null:
		SceneTransitionLoader.load_scene(scene_path, title_txt, sub_txt, _target_accent, true)
	else:
		if OS.has_feature("web"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_tree().change_scene_to_file(scene_path)


func _add_control_chip(grid: GridContainer, key_txt: String, desc_txt: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	grid.add_child(row)

	var key_pill: PanelContainer = _make_pill_badge(key_txt, Color(0.09, 0.13, 0.17, 0.92), Color(0.55, 0.68, 0.76, 0.42))
	key_pill.custom_minimum_size = Vector2(118, 26)
	row.add_child(key_pill)

	var desc: Label = Label.new()
	desc.text = desc_txt
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	desc.add_theme_font_size_override("font_size", 12)
	desc.modulate = Color(0.78, 0.84, 0.90, 0.90)
	row.add_child(desc)


func _make_pill_badge(text_val: String, bg_col: Color, border_col: Color) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 4
	sb.corner_radius_top_right = 4
	sb.corner_radius_bottom_left = 4
	sb.corner_radius_bottom_right = 4
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)

	var lbl: Label = Label.new()
	lbl.text = text_val
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.modulate = Color(0.90, 0.95, 0.98, 0.96)
	p.add_child(lbl)
	return p


func _make_glass_panel(bg_color: Color, border_color: Color) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	sb.shadow_size = 14
	p.add_theme_stylebox_override("panel", sb)
	return p


func _style_sleek_button(btn: Button, bg_color: Color, border_color: Color) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.border_color = Color(border_color.r, border_color.g, border_color.b, 0.85)
	normal.border_width_left = 2
	normal.border_width_top = 1
	normal.border_width_right = 2
	normal.border_width_bottom = 2
	normal.corner_radius_top_left = 5
	normal.corner_radius_top_right = 5
	normal.corner_radius_bottom_left = 5
	normal.corner_radius_bottom_right = 5
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_color.lightened(0.16)
	hover.border_color = border_color.lightened(0.22)
	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg_color.darkened(0.18)
	var disabled: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.08, 0.10, 0.13, 0.72)
	disabled.border_color = Color(0.24, 0.28, 0.34, 0.35)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)


func _style_stage_card_button(btn: Button, bg_color: Color, border_color: Color, selected: bool) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = bg_color
	normal.border_color = border_color
	normal.border_width_left = 4 if selected else 2
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.corner_radius_top_left = 5
	normal.corner_radius_top_right = 5
	normal.corner_radius_bottom_left = 5
	normal.corner_radius_bottom_right = 5
	normal.content_margin_left = 10
	normal.content_margin_right = 12
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg_color.lightened(0.08)
	hover.border_color = border_color.lightened(0.18)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
