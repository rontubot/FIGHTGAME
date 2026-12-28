class_name MainMenu
extends Control
## Menú Principal Cinematográfico 3D ("THE LAST MAN STANDING"):
## - Escena 3D viva del callejón nocturno lluvioso con el protagonista de espaldas y el cartel de neón tubular 3D fallando.
## - Lista de menú minimalista inferior izquierda con corchetes de esquina verde neón animados (`⌜ JUGAR ⌝`).
## - Panel deslizable de Selección de Escenarios (100% Data-Driven desde `stages_catalog.json`), Controles y Opciones.

@export_file("*.json") var stages_catalog_path: String = "res://data/stages/stages_catalog.json"

## Corchetes de esquina luminosos en verde neón (`⌜ ⌝ ⌞ ⌟`) que siguen suavemente el botón seleccionado.
class NeonCornerBrackets:
	extends Control

	var glow_color: Color = Color(0.24, 1.0, 0.56, 1.0)
	var flicker_mult: float = 1.0

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w < 12.0 or h < 12.0:
			return
		var arm: float = minf(15.0, minf(w * 0.22, h * 0.36))
		var r: float = 5.0
		var col_outer: Color = Color(glow_color.r, glow_color.g, glow_color.b, 0.24 * flicker_mult)
		var col_mid: Color = Color(glow_color.r, glow_color.g, glow_color.b, 0.62 * flicker_mult)
		var col_core: Color = Color(0.86, 1.0, 0.92, 0.96 * flicker_mult)

		for pass_i: int in range(3):
			var col: Color = col_outer if pass_i == 0 else (col_mid if pass_i == 1 else col_core)
			var lw: float = 7.0 if pass_i == 0 else (3.6 if pass_i == 1 else 1.8)
			# Esquina superior izquierda
			draw_polyline(PackedVector2Array([
				Vector2(0.0, arm), Vector2(0.0, r), Vector2(r, 0.0), Vector2(arm, 0.0)
			]), col, lw, true)
			# Esquina superior derecha
			draw_polyline(PackedVector2Array([
				Vector2(w - arm, 0.0), Vector2(w - r, 0.0), Vector2(w, r), Vector2(w, arm)
			]), col, lw, true)
			# Esquina inferior izquierda
			draw_polyline(PackedVector2Array([
				Vector2(0.0, h - arm), Vector2(0.0, h - r), Vector2(r, h), Vector2(arm, h)
			]), col, lw, true)
			# Esquina inferior derecha
			draw_polyline(PackedVector2Array([
				Vector2(w - arm, h), Vector2(w - r, h), Vector2(w, h - r), Vector2(w, h - arm)
			]), col, lw, true)


var _stages: Array[Dictionary] = []
var _custom_creations: Array[Dictionary] = []
var _selected_stage_index: int = 0
var _selected_menu_index: int = 0
var _stage_drawer_open: bool = false
var _showing_creations_tab: bool = false
var _delete_confirm_path: String = ""

var _alley_backdrop: MainMenuAlleyBackdrop3D = null
var _menu_buttons: Array[Button] = []
var _brackets: NeonCornerBrackets = null
var _bracket_cur_pos: Vector2 = Vector2.ZERO
var _bracket_cur_size: Vector2 = Vector2(180.0, 48.0)
var _bracket_ready: bool = false

## Pregunta de JUGAR: tutorial o directo a la pelea
var _choice_root: Control = null
var _choice_buttons: Array[Button] = []
var _choice_index: int = 0

var _stage_drawer_root: Control = null
var _stage_list_vbox: VBoxContainer = null
var _stage_buttons: Array[Button] = []
var _tab_official_btn: Button = null
var _tab_creations_btn: Button = null
var _list_heading_lbl: Label = null
var _right_panel_style: StyleBoxFlat = null
var _banner_strip: ColorRect = null
var _detail_kicker: Label = null
var _detail_title: Label = null
var _detail_subtitle: Label = null
var _detail_desc: Label = null
var _detail_diff_pill: Label = null
var _creation_actions_row: HBoxContainer = null
var _edit_creation_button: Button = null
var _delete_creation_button: Button = null
var _play_stage_button: Button = null
var _status_label: Label = null

var _current_accent: Color = Color(0.18, 0.96, 0.50, 1.0)
var _target_accent: Color = Color(0.18, 0.96, 0.50, 1.0)


func _ready() -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if CombatDirector != null:
		CombatDirector.reset_encounter()
	if SoundManager != null:
		SoundManager.stop_alley_ambience()
	CustomStageStorage.clear_pending()

	_load_stages_catalog()
	_load_custom_creations()
	_build_3d_backdrop()
	_build_main_overlay_ui()
	_build_stage_selector_drawer()
	_set_drawer_category(false)
	_select_menu_item(0)
	_check_lobby_capture_arg()


func _check_lobby_capture_arg() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-lobby="):
			var out_path: String = arg.substr("--capture-lobby=".length())
			# Ocultar UI del menú y corchetes para capturar solo la escena 3D limpia del callejón + personaje + neón
			if _brackets != null:
				_brackets.queue_free()
				_brackets = null
			for ch: Node in get_children():
				if ch is Control:
					(ch as Control).visible = false
			get_tree().create_timer(1.6).timeout.connect(func() -> void:
				var img: Image = get_viewport().get_texture().get_image()
				if img != null:
					if out_path.to_lower().ends_with(".png"):
						img.save_png(out_path)
					else:
						img.save_jpg(out_path, 0.94)
				get_tree().quit(0)
			)
			return


func _process(delta: float) -> void:
	_current_accent = _current_accent.lerp(_target_accent, clampf(delta * 5.0, 0.0, 1.0))
	if _banner_strip != null:
		_banner_strip.color = Color(_current_accent.r, _current_accent.g, _current_accent.b, 0.88)
	if _right_panel_style != null:
		_right_panel_style.border_color = Color(_current_accent.r, _current_accent.g, _current_accent.b, 0.52)

	# Sincronizar el brillo de los corchetes verde neón con el botón activo y el parpadeo real del cartel 3D
	if _brackets != null and not _menu_buttons.is_empty():
		var show_brackets: bool = not _stage_drawer_open and not _is_choice_open()
		_brackets.visible = show_brackets
		if show_brackets:
			var target_btn: Button = _menu_buttons[clampi(_selected_menu_index, 0, _menu_buttons.size() - 1)]
			var text_w: float = _measure_button_text_width(target_btn)
			var pad_x: float = 18.0
			var pad_y: float = 5.0
			var des_pos: Vector2 = target_btn.global_position - Vector2(pad_x * 0.55, pad_y)
			var des_sz: Vector2 = Vector2(maxf(124.0, text_w + pad_x * 1.45), target_btn.size.y + pad_y * 2.0)
			if not _bracket_ready or target_btn.size.y <= 1.0:
				if target_btn.size.y > 1.0:
					_bracket_cur_pos = des_pos
					_bracket_cur_size = des_sz
					_bracket_ready = true
			else:
				var alpha: float = 1.0 - exp(-18.0 * delta)
				_bracket_cur_pos = _bracket_cur_pos.lerp(des_pos, alpha)
				_bracket_cur_size = _bracket_cur_size.lerp(des_sz, alpha)
			_brackets.global_position = _bracket_cur_pos
			_brackets.size = _bracket_cur_size
			var neon_p: float = 1.0
			if _alley_backdrop != null:
				neon_p = clampf(0.74 + _alley_backdrop.get_neon_power() * 0.26, 0.55, 1.12)
			_brackets.flicker_mult = neon_p
			_brackets.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _alley_backdrop != null:
		var vp_sz: Vector2 = get_viewport_rect().size
		if vp_sz.x > 1.0 and vp_sz.y > 1.0:
			var mp: Vector2 = (event as InputEventMouseMotion).position
			var norm_uv: Vector2 = Vector2((mp.x / vp_sz.x) * 2.0 - 1.0, (mp.y / vp_sz.y) * 2.0 - 1.0)
			_alley_backdrop.set_mouse_parallax(norm_uv)

	if SettingsManager != null and SettingsManager.is_open():
		return

	if _is_choice_open():
		if event.is_action_pressed(&"ui_cancel"):
			_choice_root.visible = false
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_accept"):
			get_viewport().set_input_as_handled()
			_choice_buttons[_choice_index].pressed.emit()
		else:
			for action: StringName in [&"ui_left", &"ui_right", &"ui_up", &"ui_down"]:
				if event.is_action_pressed(action):
					_select_choice(1 - _choice_index)
					get_viewport().set_input_as_handled()
		return

	if _stage_drawer_open:
		var active_list: Array[Dictionary] = _get_active_stage_list()
		if event.is_action_pressed(&"ui_cancel"):
			_set_stage_drawer_open(false)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_left") and _showing_creations_tab:
			_set_drawer_category(false)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_right") and not _showing_creations_tab:
			_set_drawer_category(true)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_down") and not active_list.is_empty():
			_select_stage((_selected_stage_index + 1) % active_list.size())
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_up") and not active_list.is_empty():
			_select_stage((_selected_stage_index - 1 + active_list.size()) % active_list.size())
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"ui_accept") and _play_stage_button != null and not _play_stage_button.disabled:
			_on_play_selected_stage()
			get_viewport().set_input_as_handled()
		return

	if _menu_buttons.is_empty():
		return
	if event.is_action_pressed(&"ui_down"):
		_select_menu_item((_selected_menu_index + 1) % _menu_buttons.size())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_up"):
		_select_menu_item((_selected_menu_index - 1 + _menu_buttons.size()) % _menu_buttons.size())
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_accept"):
		var active_btn: Button = _menu_buttons[_selected_menu_index]
		if active_btn != null and not active_btn.disabled:
			active_btn.emit_signal("pressed")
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


func _load_custom_creations() -> void:
	_custom_creations = CustomStageStorage.list_creations()


func _get_active_stage_list() -> Array[Dictionary]:
	return _custom_creations if _showing_creations_tab else _stages


func _build_3d_backdrop() -> void:
	_alley_backdrop = MainMenuAlleyBackdrop3D.new()
	_alley_backdrop.name = "MainMenuAlleyBackdrop3D"
	add_child(_alley_backdrop)


func _build_main_overlay_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# Sutil gradiente de contraste solo en la franja inferior izquierda para legibilidad perfecta sin tapar la escena 3D
	var scrim: TextureRect = TextureRect.new()
	scrim.name = "LowerLeftContrastScrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.36, 0.70, 1.0])
	grad.colors = PackedColorArray([
		Color(0.01, 0.02, 0.02, 0.62),
		Color(0.01, 0.02, 0.02, 0.24),
		Color(0.01, 0.02, 0.02, 0.00),
		Color(0.01, 0.02, 0.02, 0.00),
	])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.14, 0.78)
	gtex.fill_to = Vector2(0.68, 0.26)
	gtex.width = 256
	gtex.height = 144
	scrim.texture = gtex
	add_child(scrim)

	# Contenedor inferior izquierdo fiel a la composición de referencia (debajo del cartel neón 3D)
	var menu_anchor: MarginContainer = MarginContainer.new()
	menu_anchor.name = "MainMenuLeftColumn"
	menu_anchor.anchor_left = 0.0
	menu_anchor.anchor_top = 0.50
	menu_anchor.anchor_right = 0.46
	menu_anchor.anchor_bottom = 0.94
	menu_anchor.add_theme_constant_override("margin_left", 74)
	menu_anchor.add_theme_constant_override("margin_bottom", 32)
	add_child(menu_anchor)

	var menu_vbox: VBoxContainer = VBoxContainer.new()
	menu_vbox.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	menu_vbox.add_theme_constant_override("separation", 10)
	menu_anchor.add_child(menu_vbox)

	var entries: Array[Dictionary] = [
		{"label": "JUGAR", "action": Callable(self, "_on_quick_play_pressed")},
		{"label": "ESCENARIOS", "action": Callable(self, "_on_open_stage_drawer")},
		{"label": "MODO PRÁCTICA", "action": Callable(self, "_on_open_practice_mode")},
		{"label": "OPCIONES", "action": Callable(self, "_on_open_settings")},
	]
	if not OS.has_feature("web"):
		entries.append({"label": "SALIR", "action": Callable(self, "_on_quit_pressed")})

	_menu_buttons.clear()
	for i: int in range(entries.size()):
		var item: Dictionary = entries[i]
		var btn: Button = _create_reference_menu_button(str(item["label"]), i)
		btn.pressed.connect(item["action"] as Callable)
		menu_vbox.add_child(btn)
		_menu_buttons.append(btn)

	# Pie de pista sutil abajo a la izquierda
	var hint: Label = Label.new()
	hint.text = "↑ / ↓  NAVEGAR    •    ENTER  SELECCIONAR"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.66, 0.78, 0.72, 0.52))
	hint.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	var hint_spacer: Control = Control.new()
	hint_spacer.custom_minimum_size = Vector2(0, 10)
	menu_vbox.add_child(hint_spacer)
	menu_vbox.add_child(hint)

	# Corchetes de esquina luminosos en verde neón (`⌜ ⌝ ⌞ ⌟`) superpuestos sobre el botón activo
	_brackets = NeonCornerBrackets.new()
	_brackets.name = "NeonSelectionBrackets"
	_brackets.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brackets.top_level = true
	add_child(_brackets)


func _create_reference_menu_button(label_text: String, idx: int) -> Button:
	var btn: Button = Button.new()
	btn.text = label_text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(360, 46)
	btn.add_theme_font_size_override("font_size", 32)
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 0.94, 0.92))
	btn.add_theme_color_override("font_hover_color", Color(0.92, 1.0, 0.95, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.45, 1.0, 0.68, 1.0))
	btn.add_theme_color_override("font_outline_color", Color(0.08, 0.52, 0.26, 0.45))
	btn.add_theme_constant_override("outline_size", 2)

	var empty_sb: StyleBoxEmpty = StyleBoxEmpty.new()
	empty_sb.content_margin_left = 10
	empty_sb.content_margin_right = 10
	empty_sb.content_margin_top = 2
	empty_sb.content_margin_bottom = 2
	btn.add_theme_stylebox_override("normal", empty_sb)
	btn.add_theme_stylebox_override("hover", empty_sb)
	btn.add_theme_stylebox_override("pressed", empty_sb)
	btn.add_theme_stylebox_override("focus", empty_sb)

	var my_idx: int = idx
	btn.mouse_entered.connect(func() -> void: _select_menu_item(my_idx))
	return btn


func _select_menu_item(index: int) -> void:
	if _menu_buttons.is_empty():
		return
	_selected_menu_index = clampi(index, 0, _menu_buttons.size() - 1)
	for i: int in range(_menu_buttons.size()):
		var b: Button = _menu_buttons[i]
		var is_sel: bool = (i == _selected_menu_index)
		b.add_theme_color_override(
			"font_color",
			Color(0.92, 1.0, 0.94, 1.0) if is_sel else Color(0.86, 0.90, 0.88, 0.82)
		)
		b.add_theme_color_override(
			"font_outline_color",
			Color(0.16, 0.96, 0.48, 0.65) if is_sel else Color(0.02, 0.06, 0.04, 0.55)
		)
		b.add_theme_constant_override("outline_size", 4 if is_sel else 2)


func _measure_button_text_width(btn: Button) -> float:
	var fnt: Font = btn.get_theme_font("font")
	var fsz: int = btn.get_theme_font_size("font_size")
	if fnt != null:
		return fnt.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fsz).x
	return float(btn.text.length()) * 19.0


func _build_stage_selector_drawer() -> void:
	_stage_drawer_root = Control.new()
	_stage_drawer_root.name = "StageSelectorOverlay"
	_stage_drawer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_drawer_root.visible = false
	add_child(_stage_drawer_root)

	# Fondo semitransparente oscuro dejando entrever la lluvia y el neón detrás
	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.015, 0.022, 0.030, 0.72)
	_stage_drawer_root.add_child(dim)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_right", 56)
	margin.add_theme_constant_override("margin_top", 44)
	margin.add_theme_constant_override("margin_bottom", 40)
	_stage_drawer_root.add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 18)
	margin.add_child(root_vbox)

	# Cabecera del selector
	var head_row: HBoxContainer = HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 14)
	root_vbox.add_child(head_row)

	var back_btn: Button = Button.new()
	back_btn.text = "← VOLVER"
	back_btn.custom_minimum_size = Vector2(124, 42)
	back_btn.add_theme_font_size_override("font_size", 14)
	_style_sleek_button(back_btn, Color(0.08, 0.12, 0.15, 0.92), Color(0.32, 0.76, 0.52, 0.65))
	back_btn.pressed.connect(func() -> void: _set_stage_drawer_open(false))
	head_row.add_child(back_btn)

	var drawer_title: Label = Label.new()
	drawer_title.text = "THE LAST MAN STANDING   //   SELECCIÓN DE ESCENARIO"
	drawer_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	drawer_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	drawer_title.add_theme_font_size_override("font_size", 20)
	drawer_title.modulate = Color(0.92, 0.98, 0.95, 1.0)
	head_row.add_child(drawer_title)

	# Split de 2 columnas (Lista de Stages + Dossier y Controles)
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 22)
	root_vbox.add_child(split)

	var left_panel: PanelContainer = _make_glass_panel(Color(0.032, 0.044, 0.056, 0.86), Color(0.24, 0.44, 0.36, 0.48))
	left_panel.custom_minimum_size = Vector2(380, 0)
	left_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(left_panel)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.add_theme_constant_override("separation", 10)
	left_panel.add_child(left_vbox)

	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	left_vbox.add_child(tab_row)

	_tab_official_btn = Button.new()
	_tab_official_btn.text = "ESCENARIOS"
	_tab_official_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_official_btn.custom_minimum_size = Vector2(0, 36)
	_tab_official_btn.add_theme_font_size_override("font_size", 12)
	_tab_official_btn.pressed.connect(func() -> void: _set_drawer_category(false))
	tab_row.add_child(_tab_official_btn)

	_tab_creations_btn = Button.new()
	_tab_creations_btn.text = "MIS CREACIONES"
	_tab_creations_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_creations_btn.custom_minimum_size = Vector2(0, 36)
	_tab_creations_btn.add_theme_font_size_override("font_size", 12)
	_tab_creations_btn.pressed.connect(func() -> void: _set_drawer_category(true))
	tab_row.add_child(_tab_creations_btn)

	_list_heading_lbl = Label.new()
	_list_heading_lbl.text = "ESCENARIOS (%d)" % _stages.size()
	_list_heading_lbl.add_theme_font_size_override("font_size", 12)
	_list_heading_lbl.modulate = Color(0.72, 0.88, 0.80, 0.92)
	left_vbox.add_child(_list_heading_lbl)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vbox.add_child(scroll)

	_stage_list_vbox = VBoxContainer.new()
	_stage_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_list_vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(_stage_list_vbox)

	var right_panel: PanelContainer = _make_glass_panel(Color(0.028, 0.040, 0.052, 0.88), Color(0.18, 0.94, 0.50, 0.52))
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_right_panel_style = right_panel.get_theme_stylebox("panel") as StyleBoxFlat
	split.add_child(right_panel)

	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 14)
	right_panel.add_child(right_vbox)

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
	dossier_titles.add_child(_detail_kicker)

	_detail_title = Label.new()
	_detail_title.add_theme_font_size_override("font_size", 30)
	_detail_title.modulate = Color(0.98, 0.99, 1.0, 1.0)
	dossier_titles.add_child(_detail_title)

	_detail_diff_pill = Label.new()
	_detail_diff_pill.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_detail_diff_pill.add_theme_font_size_override("font_size", 12)
	dossier_head.add_child(_detail_diff_pill)

	_detail_subtitle = Label.new()
	_detail_subtitle.add_theme_font_size_override("font_size", 15)
	_detail_subtitle.modulate = Color(0.76, 0.90, 0.88, 0.96)
	_detail_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vbox.add_child(_detail_subtitle)

	_detail_desc = Label.new()
	_detail_desc.add_theme_font_size_override("font_size", 13)
	_detail_desc.modulate = Color(0.78, 0.84, 0.86, 0.88)
	_detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vbox.add_child(_detail_desc)

	var mid_div: ColorRect = ColorRect.new()
	mid_div.custom_minimum_size = Vector2(0, 1)
	mid_div.color = Color(1.0, 1.0, 1.0, 0.12)
	right_vbox.add_child(mid_div)

	var ctrl_heading: Label = Label.new()
	ctrl_heading.text = "CONTROLES DE COMBATE"
	ctrl_heading.add_theme_font_size_override("font_size", 12)
	ctrl_heading.modulate = Color(0.68, 0.80, 0.78, 0.88)
	right_vbox.add_child(ctrl_heading)

	var controls_grid: GridContainer = GridContainer.new()
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("h_separation", 18)
	controls_grid.add_theme_constant_override("v_separation", 8)
	right_vbox.add_child(controls_grid)

	_add_control_chip(controls_grid, "WASD + SHIFT", "Juego de pies / Sprint / Parkour")
	_add_control_chip(controls_grid, "ESPACIO + WASD", "Cubrirse + Slip / Duck")
	_add_control_chip(controls_grid, "CLIC IZQ / DER", "Boxeo ligero y pesado")
	_add_control_chip(controls_grid, "E", "Contra / Esquive / Puertas")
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

	_creation_actions_row = HBoxContainer.new()
	_creation_actions_row.add_theme_constant_override("separation", 10)
	_creation_actions_row.visible = false
	right_vbox.add_child(_creation_actions_row)

	_edit_creation_button = Button.new()
	_edit_creation_button.text = "EDITAR EN EDITOR 3D"
	_edit_creation_button.custom_minimum_size = Vector2(0, 40)
	_edit_creation_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_creation_button.add_theme_font_size_override("font_size", 13)
	_style_sleek_button(_edit_creation_button, Color(0.08, 0.16, 0.24, 0.92), Color(0.32, 0.78, 1.0, 0.78))
	_edit_creation_button.pressed.connect(_on_edit_selected_creation)
	_creation_actions_row.add_child(_edit_creation_button)

	_delete_creation_button = Button.new()
	_delete_creation_button.text = "ELIMINAR"
	_delete_creation_button.custom_minimum_size = Vector2(140, 40)
	_delete_creation_button.add_theme_font_size_override("font_size", 13)
	_style_sleek_button(_delete_creation_button, Color(0.24, 0.08, 0.10, 0.92), Color(0.95, 0.36, 0.36, 0.78))
	_delete_creation_button.pressed.connect(_on_delete_selected_creation)
	_creation_actions_row.add_child(_delete_creation_button)

	_play_stage_button = Button.new()
	_play_stage_button.text = "INICIAR STAGE"
	_play_stage_button.custom_minimum_size = Vector2(240, 52)
	_play_stage_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_stage_button.add_theme_font_size_override("font_size", 17)
	_play_stage_button.pressed.connect(_on_play_selected_stage)
	right_vbox.add_child(_play_stage_button)


func _set_stage_drawer_open(open_state: bool) -> void:
	_stage_drawer_open = open_state
	if _stage_drawer_root != null:
		_stage_drawer_root.visible = open_state
	if _brackets != null:
		_brackets.visible = not open_state


func _on_open_stage_drawer() -> void:
	_load_custom_creations()
	_set_drawer_category(_showing_creations_tab)
	_set_stage_drawer_open(true)


func _on_open_practice_mode() -> void:
	CustomStageStorage.clear_pending()
	_launch_scene(
		CustomStageStorage.PRACTICE_SCENE_PATH,
		"Modo Práctica / Editor",
		"Cuarto blanco cuadriculado infinito y editor de escenarios 3D...",
		Color(0.28, 0.86, 1.0, 1.0)
	)


func _on_quick_play_pressed() -> void:
	if _find_stage("tutorial").is_empty():
		_launch_stage(_find_stage("alley"))
		return
	if _choice_root == null:
		_build_choice_dialog()
	_select_choice(0)
	_choice_root.visible = true


func _is_choice_open() -> bool:
	return _choice_root != null and _choice_root.visible


## Primer escenario del catálogo cuyo id contiene `id_part` y cuya escena existe; vacío si no hay.
func _find_stage(id_part: String) -> Dictionary:
	for stage: Dictionary in _stages:
		if str(stage.get("stage_id", "")).contains(id_part) and ResourceLoader.exists(str(stage.get("scene_path", ""))):
			return stage
	return {}


func _launch_stage(stage: Dictionary) -> void:
	if stage.is_empty():
		return
	CustomStageStorage.clear_pending()
	_launch_scene(
		str(stage.get("scene_path", "")),
		str(stage.get("title", "Escenario")),
		str(stage.get("subtitle", "Cargando mapa y combatientes...")),
		Color(0.18, 0.96, 0.50, 1.0)
	)


func _build_choice_dialog() -> void:
	_choice_root = Control.new()
	_choice_root.name = "TutorialChoice"
	_choice_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_choice_root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.0, 0.008, 0.012, 0.66)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(center)
	var panel: PanelContainer = _make_glass_panel(Color(0.03, 0.045, 0.055, 0.96), Color(0.18, 0.96, 0.50, 0.45))
	center.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var title: Label = Label.new()
	title.text = "¿Quieres jugar el tutorial?"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	col.add_child(title)
	var body: Label = Label.new()
	body.text = "Un par de minutos en una plaza de noche para aprender a esquivar,\nrematar, contraatacar y curarte."
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_theme_font_size_override("font_size", 15)
	body.modulate = Color(0.82, 0.88, 0.88, 0.92)
	col.add_child(body)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)

	for item: Array in [["JUGAR TUTORIAL", "tutorial"], ["SALTARLO", "alley"]]:
		var btn: Button = Button.new()
		btn.text = item[0]
		btn.custom_minimum_size = Vector2(230.0, 52.0)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 17)
		var idx: int = _choice_buttons.size()
		btn.mouse_entered.connect(func() -> void: _select_choice(idx))
		btn.pressed.connect(func() -> void:
			_choice_root.visible = false
			_launch_stage(_find_stage(item[1]))
		)
		row.add_child(btn)
		_choice_buttons.append(btn)

	var hint: Label = Label.new()
	hint.text = "También está en ESCENARIOS por si quieres repetirlo.   ESC  volver"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.modulate = Color(0.66, 0.78, 0.72, 0.75)
	col.add_child(hint)


func _select_choice(index: int) -> void:
	_choice_index = index
	for i: int in range(_choice_buttons.size()):
		var on: bool = i == index
		_style_sleek_button(
			_choice_buttons[i],
			Color(0.07, 0.28, 0.17, 0.98) if on else Color(0.05, 0.07, 0.09, 0.85),
			Color(0.18, 0.96, 0.50, 1.0) if on else Color(0.30, 0.38, 0.40, 0.50)
		)


func _on_open_settings() -> void:
	if SettingsManager != null:
		SettingsManager.open_settings()


func _on_quit_pressed() -> void:
	get_tree().quit()


func _set_drawer_category(show_creations: bool) -> void:
	_showing_creations_tab = show_creations
	_delete_confirm_path = ""
	_update_drawer_tab_styles()
	_populate_stage_cards()
	var active_list: Array[Dictionary] = _get_active_stage_list()
	if active_list.is_empty():
		_selected_stage_index = -1
		_show_empty_creations_dossier()
	else:
		_select_stage(clampi(_selected_stage_index, 0, active_list.size() - 1))


func _update_drawer_tab_styles() -> void:
	if _tab_official_btn != null:
		_tab_official_btn.text = "ESCENARIOS (%d)" % _stages.size()
		var off_active: bool = not _showing_creations_tab
		_style_sleek_button(
			_tab_official_btn,
			Color(0.08, 0.22, 0.16, 0.95) if off_active else Color(0.05, 0.07, 0.09, 0.78),
			Color(0.18, 0.96, 0.50, 0.90) if off_active else Color(0.24, 0.34, 0.38, 0.40)
		)
	if _tab_creations_btn != null:
		_tab_creations_btn.text = "MIS CREACIONES (%d)" % _custom_creations.size()
		var cre_active: bool = _showing_creations_tab
		_style_sleek_button(
			_tab_creations_btn,
			Color(0.08, 0.18, 0.26, 0.95) if cre_active else Color(0.05, 0.07, 0.09, 0.78),
			Color(0.28, 0.86, 1.0, 0.92) if cre_active else Color(0.24, 0.34, 0.38, 0.40)
		)
	if _list_heading_lbl != null:
		if _showing_creations_tab:
			_list_heading_lbl.text = "MIS CREACIONES GUARDADAS (%d)" % _custom_creations.size()
		else:
			_list_heading_lbl.text = "ESCENARIOS OFICIALES (%d)" % _stages.size()


func _populate_stage_cards() -> void:
	_stage_buttons.clear()
	if _stage_list_vbox == null:
		return
	for child: Node in _stage_list_vbox.get_children():
		child.queue_free()

	var active_list: Array[Dictionary] = _get_active_stage_list()
	if active_list.is_empty():
		var empty_lbl: Label = Label.new()
		empty_lbl.text = "Aún no tienes escenarios guardados.\n\nEntra a MODO PRÁCTICA, construye o prueba tu arena en el Editor 3D ([TAB]) y guárdala para verla aquí."
		empty_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_lbl.add_theme_font_size_override("font_size", 13)
		empty_lbl.modulate = Color(0.72, 0.84, 0.90, 0.85)
		_stage_list_vbox.add_child(empty_lbl)
		return

	for i: int in range(active_list.size()):
		var stage: Dictionary = active_list[i]
		var is_custom: bool = bool(stage.get("is_custom_creation", false))
		var num: int = int(stage.get("stage_number", i + 1))
		var title: String = str(stage.get("title", "Stage %d" % num))
		var diff: String = str(stage.get("difficulty", "NORMAL"))
		var unlocked: bool = bool(stage.get("unlocked", false))
		var scene_path: String = str(stage.get("scene_path", ""))
		var playable: bool = unlocked and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(0, 74)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.add_theme_font_size_override("font_size", 14)
		if is_custom:
			var obj_cnt: int = int(stage.get("object_count", 0))
			var ene_cnt: int = int(stage.get("enemy_count", 0))
			btn.text = "  ★  |  %s\n  %d OBJETOS  •  %d ENEMIGOS  •  %s" % [title.to_upper(), obj_cnt, ene_cnt, diff]
		else:
			var state_tag: String = "● LISTO" if playable else "○ PRÓXIMAMENTE"
			btn.text = "  0%d  |  %s\n  %s   •   %s" % [num, title.to_upper(), state_tag, diff]
		var idx: int = i
		btn.pressed.connect(func() -> void: _select_stage(idx))
		_stage_list_vbox.add_child(btn)
		_stage_buttons.append(btn)


func _show_empty_creations_dossier() -> void:
	_target_accent = Color(0.28, 0.86, 1.0, 1.0)
	if _detail_kicker != null:
		_detail_kicker.text = "MIS CREACIONES  //  SIN NIVELES GUARDADOS"
		_detail_kicker.modulate = _target_accent.lightened(0.25)
	if _detail_title != null:
		_detail_title.text = "CREA TU PRIMER ESCENARIO"
	if _detail_subtitle != null:
		_detail_subtitle.text = "Cuarto blanco cuadriculado infinito + Editor de Escenarios 3D"
	if _detail_desc != null:
		_detail_desc.text = "Entra al Modo Práctica, coloca muros, plataformas, puertas, objetos arrojadizos y enemigos, y guárdalo en la pestaña GUARDAR. Todas tus creaciones aparecerán aquí listas para jugar o volver a editar."
	if _detail_diff_pill != null:
		_detail_diff_pill.text = "[ SANDBOX ]"
		_detail_diff_pill.modulate = _target_accent
	if _creation_actions_row != null:
		_creation_actions_row.visible = false
	if _play_stage_button != null:
		_play_stage_button.disabled = false
		_play_stage_button.text = "ABRIR MODO PRÁCTICA / EDITOR"
		_style_sleek_button(_play_stage_button, _target_accent.darkened(0.32), _target_accent)
	if _status_label != null:
		_status_label.text = ""


func _select_stage(index: int) -> void:
	var active_list: Array[Dictionary] = _get_active_stage_list()
	if index < 0 or index >= active_list.size():
		return
	_selected_stage_index = index
	_delete_confirm_path = ""
	if _delete_creation_button != null:
		_delete_creation_button.text = "ELIMINAR"

	var stage: Dictionary = active_list[index]
	var is_custom: bool = bool(stage.get("is_custom_creation", false))
	var stage_id: String = str(stage.get("stage_id", ""))
	var num: int = int(stage.get("stage_number", index + 1))
	var title: String = str(stage.get("title", "Stage"))
	var subtitle: String = str(stage.get("subtitle", ""))
	var desc: String = str(stage.get("description", ""))
	var diff: String = str(stage.get("difficulty", "NORMAL"))
	var unlocked: bool = bool(stage.get("unlocked", false))
	var scene_path: String = str(stage.get("scene_path", ""))
	var playable: bool = unlocked and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

	if is_custom:
		var theme_id: String = str(stage.get("theme", "white_grid"))
		if theme_id == "night_studio":
			_target_accent = Color(0.22, 0.96, 0.62, 1.0)
		elif theme_id == "warm_hall":
			_target_accent = Color(1.0, 0.68, 0.24, 1.0)
		else:
			_target_accent = Color(0.28, 0.86, 1.0, 1.0)
	elif stage_id.contains("practice"):
		_target_accent = Color(0.28, 0.86, 1.0, 1.0)
	elif stage_id.contains("tutorial"):
		_target_accent = Color(1.0, 0.78, 0.36, 1.0)
	elif stage_id.contains("cage"):
		_target_accent = Color(1.0, 0.44, 0.20, 1.0)
	elif stage_id.contains("stairwell"):
		_target_accent = Color(0.96, 0.24, 0.18, 1.0)
	elif stage_id.contains("daredevil"):
		_target_accent = Color(1.0, 0.66, 0.22, 1.0)
	elif stage_id.contains("alley"):
		_target_accent = Color(0.18, 0.96, 0.50, 1.0)
	else:
		_target_accent = Color(0.32, 0.72, 0.96, 1.0)

	if _detail_kicker != null:
		if is_custom:
			_detail_kicker.text = "MIS CREACIONES  //  NIVEL PERSONALIZADO"
		elif stage_id.contains("tutorial"):
			_detail_kicker.text = "PRIMEROS PASOS"
		else:
			_detail_kicker.text = "OPERACIÓN 0%d  //  %s" % [num, "DISPONIBLE" if playable else "BLOQUEADO"]
		_detail_kicker.modulate = _target_accent.lightened(0.25)
	if _detail_title != null:
		_detail_title.text = title.to_upper()
	if _detail_subtitle != null:
		_detail_subtitle.text = subtitle
	if _detail_desc != null:
		_detail_desc.text = desc
	if _detail_diff_pill != null:
		_detail_diff_pill.text = "[ %s ]" % diff
		_detail_diff_pill.modulate = _target_accent
	if _creation_actions_row != null:
		_creation_actions_row.visible = is_custom
	if _play_stage_button != null:
		_play_stage_button.disabled = not playable
		if is_custom:
			_play_stage_button.text = "JUGAR CREACIÓN  —  %s" % title.to_upper()
		else:
			_play_stage_button.text = "INICIAR  —  %s" % title.to_upper() if playable else "ESCENARIO EN DESARROLLO"
		_style_sleek_button(_play_stage_button, _target_accent.darkened(0.28) if playable else Color(0.12, 0.14, 0.18, 0.7), _target_accent)
	if _status_label != null:
		_status_label.text = "" if playable else "Añade la escena en stages_catalog.json para desbloquear este stage."

	for i: int in range(_stage_buttons.size()):
		var b: Button = _stage_buttons[i]
		var is_sel: bool = (i == _selected_stage_index)
		var st_unlocked: bool = bool(active_list[i].get("unlocked", false))
		var bg_c: Color = Color(0.08, 0.13, 0.15, 0.94) if is_sel else (Color(0.045, 0.065, 0.08, 0.78) if st_unlocked else Color(0.035, 0.045, 0.06, 0.55))
		var brd_c: Color = _target_accent if is_sel else Color(0.26, 0.36, 0.40, 0.38)
		_style_stage_card_button(b, bg_c, brd_c, is_sel)


func _on_play_selected_stage() -> void:
	var active_list: Array[Dictionary] = _get_active_stage_list()
	if _showing_creations_tab and active_list.is_empty():
		CustomStageStorage.pending_stage_path = ""
		CustomStageStorage.pending_open_editor = true
		_launch_scene(
			CustomStageStorage.PRACTICE_SCENE_PATH,
			"Modo Práctica / Editor",
			"Abriendo cuarto blanco cuadriculado infinito y editor 3D...",
			Color(0.28, 0.86, 1.0, 1.0)
		)
		return
	if _selected_stage_index < 0 or _selected_stage_index >= active_list.size():
		return
	var stage: Dictionary = active_list[_selected_stage_index]
	var scene_path: String = str(stage.get("scene_path", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		if _status_label != null:
			_status_label.text = "No se encontró la escena del stage: %s" % scene_path
		return
	if bool(stage.get("is_custom_creation", false)):
		CustomStageStorage.pending_stage_path = str(stage.get("file_path", ""))
		CustomStageStorage.pending_open_editor = false
	else:
		CustomStageStorage.clear_pending()
	var title_txt: String = str(stage.get("title", "Escenario"))
	var sub_txt: String = str(stage.get("subtitle", "Cargando mapa y combatientes..."))
	_launch_scene(scene_path, title_txt, sub_txt, _target_accent)


func _on_edit_selected_creation() -> void:
	if not _showing_creations_tab:
		return
	if _selected_stage_index < 0 or _selected_stage_index >= _custom_creations.size():
		return
	var stage: Dictionary = _custom_creations[_selected_stage_index]
	CustomStageStorage.pending_stage_path = str(stage.get("file_path", ""))
	CustomStageStorage.pending_open_editor = true
	_launch_scene(
		CustomStageStorage.PRACTICE_SCENE_PATH,
		str(stage.get("title", "Mi Creación")),
		"Abriendo escenario en el Editor 3D...",
		_target_accent
	)


func _on_delete_selected_creation() -> void:
	if not _showing_creations_tab:
		return
	if _selected_stage_index < 0 or _selected_stage_index >= _custom_creations.size():
		return
	var stage: Dictionary = _custom_creations[_selected_stage_index]
	var fpath: String = str(stage.get("file_path", ""))
	if fpath.is_empty():
		return
	if _delete_confirm_path != fpath:
		_delete_confirm_path = fpath
		if _delete_creation_button != null:
			_delete_creation_button.text = "¿CONFIRMAR?"
		if _status_label != null:
			_status_label.text = "Pulsa nuevamente ELIMINAR para borrar '%s'." % str(stage.get("title", ""))
		return
	if CustomStageStorage.delete_creation(fpath):
		_delete_confirm_path = ""
		_load_custom_creations()
		_set_drawer_category(true)
		if _status_label != null:
			_status_label.text = "Creación eliminada."


func _launch_scene(scene_path: String, title_txt: String, sub_txt: String, accent: Color) -> void:
	get_tree().paused = false
	Engine.time_scale = 1.0
	if SceneTransitionLoader != null:
		SceneTransitionLoader.load_scene(scene_path, title_txt, sub_txt, accent, true)
	else:
		if OS.has_feature("web"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_tree().change_scene_to_file(scene_path)


func _add_control_chip(grid: GridContainer, key_txt: String, desc_txt: String) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	grid.add_child(row)

	var key_pill: PanelContainer = _make_pill_badge(key_txt, Color(0.08, 0.12, 0.15, 0.92), Color(0.45, 0.74, 0.62, 0.45))
	key_pill.custom_minimum_size = Vector2(118, 26)
	row.add_child(key_pill)

	var desc: Label = Label.new()
	desc.text = desc_txt
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	desc.add_theme_font_size_override("font_size", 12)
	desc.modulate = Color(0.80, 0.86, 0.88, 0.92)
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
	lbl.modulate = Color(0.90, 0.96, 0.94, 0.96)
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
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 18
	sb.content_margin_bottom = 18
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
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
