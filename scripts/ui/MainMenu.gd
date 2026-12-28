class_name MainMenu
extends Control
## Menú Principal Cinematográfico 3D ("THE LAST MAN STANDING"):
## - Escena 3D viva del callejón nocturno lluvioso con el protagonista de espaldas y el cartel de neón tubular 3D fallando.
## - Menú, selector de escenarios y pregunta del tutorial hechos con tubos de neón (`scripts/ui/neon`).
## - Panel deslizable de Selección de Escenarios (100% Data-Driven desde `stages_catalog.json`), Controles y Opciones.

@export_file("*.json") var stages_catalog_path: String = "res://data/stages/stages_catalog.json"

var _stages: Array[Dictionary] = []
var _custom_creations: Array[Dictionary] = []
var _selected_stage_index: int = 0
var _selected_menu_index: int = 0
var _stage_drawer_open: bool = false
var _showing_creations_tab: bool = false
var _delete_confirm_path: String = ""

var _alley_backdrop: MainMenuAlleyBackdrop3D = null
var _menu_buttons: Array[NeonButton] = []
var _menu_column: Control = null
var _menu_hint: Label = null
var _pointer: NeonText = null
var _pointer_ready: bool = false

## Pregunta de JUGAR: tutorial o directo a la pelea
var _choice_root: Control = null
var _choice_title: NeonText = null
var _choice_buttons: Array[NeonButton] = []
var _choice_index: int = 0

var _stage_drawer_root: Control = null
var _stage_list_vbox: VBoxContainer = null
var _stage_scroll: ScrollContainer = null
var _stage_buttons: Array[NeonButton] = []
var _drawer_title: NeonText = null
var _tab_official_btn: NeonButton = null
var _tab_creations_btn: NeonButton = null
var _right_panel: PanelContainer = null
var _photo: TextureRect = null
var _detail_kicker: Label = null
var _detail_title: NeonText = null
var _detail_subtitle: Label = null
var _detail_desc: Label = null
var _detail_diff_pill: NeonText = null
var _creation_actions_row: HBoxContainer = null
var _edit_creation_button: NeonButton = null
var _delete_creation_button: NeonButton = null
var _play_stage_button: NeonButton = null
var _status_label: Label = null

var _target_accent: Color = NeonUI.GREEN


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
			# Ocultar UI del menú y flecha para capturar solo la escena 3D limpia del callejón + personaje + neón
			_pointer.queue_free()
			_pointer = null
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
	if _pointer == null or _menu_buttons.is_empty():
		return
	_pointer.visible = not _stage_drawer_open and not _is_choice_open()
	if not _pointer.visible:
		return
	# La flecha de neón se desliza hasta la opción elegida
	var target: NeonButton = _menu_buttons[clampi(_selected_menu_index, 0, _menu_buttons.size() - 1)]
	var want: Vector2 = target.global_position + Vector2(-34.0, (target.size.y - _pointer.size.y) * 0.5)
	if target.size.y > 1.0:
		_pointer.global_position = want if not _pointer_ready else _pointer.global_position.lerp(want, 1.0 - exp(-18.0 * delta))
		_pointer_ready = true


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

	# Sombra suave solo en la esquina del menú: el letrero y la calle quedan limpios
	var scrim: TextureRect = TextureRect.new()
	scrim.name = "LowerLeftContrastScrim"
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.40, 0.75, 1.0])
	grad.colors = PackedColorArray([
		Color(0.004, 0.010, 0.010, 0.84), Color(0.004, 0.010, 0.010, 0.50),
		Color(0.004, 0.010, 0.010, 0.0), Color(0.004, 0.010, 0.010, 0.0),
	])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.10, 0.80)
	gtex.fill_to = Vector2(0.58, 0.40)
	gtex.width = 256
	gtex.height = 144
	scrim.texture = gtex
	add_child(scrim)

	var menu_anchor: MarginContainer = MarginContainer.new()
	menu_anchor.name = "MainMenuLeftColumn"
	menu_anchor.anchor_top = 0.50
	menu_anchor.anchor_right = 0.46
	menu_anchor.anchor_bottom = 0.96
	menu_anchor.add_theme_constant_override("margin_left", 84)
	add_child(menu_anchor)
	_menu_column = menu_anchor

	var menu_vbox: VBoxContainer = VBoxContainer.new()
	menu_vbox.size_flags_vertical = Control.SIZE_SHRINK_END
	menu_vbox.add_theme_constant_override("separation", 3)
	menu_anchor.add_child(menu_vbox)

	var entries: Array[Dictionary] = [
		{"label": "JUGAR", "hint": "Tutorial o directo a la pelea", "action": _on_quick_play_pressed},
		{"label": "ESCENARIOS", "hint": "Elige dónde pelear", "action": _on_open_stage_drawer},
		{"label": "MODO PRÁCTICA", "hint": "Entrena o crea tu propia arena", "action": _on_open_practice_mode},
		{"label": "OPCIONES", "hint": "Volumen, brillo y calidad gráfica", "action": _on_open_settings},
	]
	if not OS.has_feature("web"):
		entries.append({"label": "SALIR", "hint": "Volver al escritorio", "accent": NeonUI.RED, "action": _on_quit_pressed})

	_menu_buttons.clear()
	for i: int in range(entries.size()):
		var item: Dictionary = entries[i]
		var btn: NeonButton = NeonButton.new(str(item["label"]), item.get("accent", NeonUI.GREEN) as Color, 25.0, false)
		btn.label.align = HORIZONTAL_ALIGNMENT_LEFT
		btn.text_margin = Vector2.ZERO
		btn.focus_mode = Control.FOCUS_NONE
		btn.lights_on_hover = false
		btn.custom_minimum_size = Vector2(380.0, 48.0)
		btn.set_meta(&"hint", str(item["hint"]))
		btn.pressed.connect(item["action"] as Callable)
		btn.mouse_entered.connect(_select_menu_item.bind(i))
		menu_vbox.add_child(btn)
		_menu_buttons.append(btn)

	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(0.0, 8.0)
	menu_vbox.add_child(gap)
	_menu_hint = NeonUI.body("", 14, NeonUI.INK)
	menu_vbox.add_child(_menu_hint)
	menu_vbox.add_child(NeonUI.caption("↑ ↓  NAVEGAR     ENTER  ELEGIR", 11, Color(NeonUI.INK_SOFT, 0.75)))

	_pointer = NeonText.new("▸", 20.0)
	_pointer.top_level = true
	add_child(_pointer)


func _select_menu_item(index: int) -> void:
	if _menu_buttons.is_empty():
		return
	var before: int = _selected_menu_index
	_selected_menu_index = clampi(index, 0, _menu_buttons.size() - 1)
	for i: int in range(_menu_buttons.size()):
		_menu_buttons[i].selected = i == _selected_menu_index
	var btn: NeonButton = _menu_buttons[_selected_menu_index]
	_menu_hint.text = str(btn.get_meta(&"hint"))
	_pointer.accent = btn.accent
	if before != _selected_menu_index:
		_pointer.ignite()
		NeonUI.click_sound(-5.0, randf_range(1.0, 1.15))


func _build_stage_selector_drawer() -> void:
	_stage_drawer_root = Control.new()
	_stage_drawer_root.name = "StageSelectorOverlay"
	_stage_drawer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage_drawer_root.visible = false
	add_child(_stage_drawer_root)

	var dim: ColorRect = ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.004, 0.010, 0.012, 0.92)
	_stage_drawer_root.add_child(dim)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 36)
	_stage_drawer_root.add_child(margin)

	var root_vbox: VBoxContainer = VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 22)
	margin.add_child(root_vbox)

	var head_row: HBoxContainer = HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 26)
	root_vbox.add_child(head_row)
	var back_btn: NeonButton = NeonButton.new("◂ VOLVER", NeonUI.GREEN, 12.0)
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.custom_minimum_size = Vector2(136.0, 40.0)
	back_btn.pressed.connect(func() -> void: _set_stage_drawer_open(false))
	head_row.add_child(back_btn)
	_drawer_title = NeonText.new("ELIGE ESCENARIO", 24.0)
	_drawer_title.faulty = true
	_drawer_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_row.add_child(_drawer_title)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 30)
	root_vbox.add_child(split)

	var left_vbox: VBoxContainer = VBoxContainer.new()
	left_vbox.custom_minimum_size = Vector2(408.0, 0.0)
	left_vbox.add_theme_constant_override("separation", 14)
	split.add_child(left_vbox)

	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 12)
	left_vbox.add_child(tab_row)
	_tab_official_btn = _make_tab(tab_row, NeonUI.GREEN, false)
	_tab_creations_btn = _make_tab(tab_row, NeonUI.CYAN, true)

	_stage_scroll = ScrollContainer.new()
	_stage_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vbox.add_child(_stage_scroll)
	_stage_list_vbox = VBoxContainer.new()
	_stage_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_list_vbox.add_theme_constant_override("separation", 8)
	_stage_scroll.add_child(_stage_list_vbox)
	# El resplandor de las tarjetas se sale de la lista: solo se recorta si hay que desplazarse
	_stage_list_vbox.resized.connect(_update_list_clip)
	_stage_scroll.resized.connect(_update_list_clip)

	_right_panel = NeonUI.panel(NeonUI.GREEN, Vector2(22.0, 20.0))
	_right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(_right_panel)
	var right_vbox: VBoxContainer = VBoxContainer.new()
	right_vbox.add_theme_constant_override("separation", 11)
	_right_panel.add_child(right_vbox)

	# Foto del escenario con su nombre en neón encima
	var photo_box: Control = Control.new()
	photo_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	photo_box.custom_minimum_size = Vector2(0.0, 190.0)
	photo_box.clip_contents = true
	right_vbox.add_child(photo_box)
	_photo = _make_photo(photo_box)
	var shade: TextureRect = TextureRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.30, 1.0])
	grad.colors = PackedColorArray([Color(0, 0, 0, 0.45), Color(0, 0, 0, 0.10), Color(0.0, 0.008, 0.010, 0.95)])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill_from = Vector2(0.0, 0.0)
	gtex.fill_to = Vector2(0.0, 1.0)
	shade.texture = gtex
	photo_box.add_child(shade)

	var over: MarginContainer = MarginContainer.new()
	over.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side: String in ["margin_left", "margin_right", "margin_top"]:
		over.add_theme_constant_override(side, 16)
	over.add_theme_constant_override("margin_bottom", 10)
	photo_box.add_child(over)
	var over_col: VBoxContainer = VBoxContainer.new()
	over.add_child(over_col)
	var top_row: HBoxContainer = HBoxContainer.new()
	over_col.add_child(top_row)
	_detail_kicker = NeonUI.caption("", 12)
	_detail_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_kicker.add_theme_constant_override("outline_size", 5)
	_detail_kicker.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.7))
	top_row.add_child(_detail_kicker)
	_detail_diff_pill = NeonText.new("", 12.0)
	top_row.add_child(_detail_diff_pill)
	var push: Control = Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	over_col.add_child(push)
	_detail_title = NeonText.new("", 34.0)
	_detail_title.max_width = 640.0
	_detail_title.faulty = true
	over_col.add_child(_detail_title)

	_detail_subtitle = NeonUI.body("", 16, NeonUI.WHITE)
	right_vbox.add_child(_detail_subtitle)
	_detail_desc = NeonUI.body("", 13, Color(NeonUI.INK, 0.86))
	right_vbox.add_child(_detail_desc)

	var controls_grid: GridContainer = GridContainer.new()
	controls_grid.columns = 2
	controls_grid.add_theme_constant_override("h_separation", 18)
	controls_grid.add_theme_constant_override("v_separation", 5)
	right_vbox.add_child(controls_grid)
	_add_control_chip(controls_grid, "WASD + SHIFT", "Juego de pies / Sprint / Parkour")
	_add_control_chip(controls_grid, "ESPACIO + WASD", "Cubrirse + Slip / Duck")
	_add_control_chip(controls_grid, "CLIC IZQ / DER", "Boxeo ligero y pesado")
	_add_control_chip(controls_grid, "E", "Contra / Esquive / Puertas")
	_add_control_chip(controls_grid, "RUEDITA MOUSE", "Lanzar arma u objeto apuntado")
	_add_control_chip(controls_grid, "C  •  F  •  ESC", "Sigilo  •  Remate KO  •  Pausa")

	_status_label = NeonUI.body("", 13, NeonUI.RED.lightened(0.25))
	_status_label.visible = false
	right_vbox.add_child(_status_label)

	_creation_actions_row = HBoxContainer.new()
	_creation_actions_row.add_theme_constant_override("separation", 14)
	_creation_actions_row.visible = false
	right_vbox.add_child(_creation_actions_row)
	_edit_creation_button = NeonButton.new("EDITAR EN EDITOR 3D", NeonUI.CYAN, 12.0)
	_edit_creation_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_creation_button.pressed.connect(_on_edit_selected_creation)
	_delete_creation_button = NeonButton.new("ELIMINAR", NeonUI.RED, 12.0)
	_delete_creation_button.custom_minimum_size.x = 170.0
	_delete_creation_button.pressed.connect(_on_delete_selected_creation)
	for b: NeonButton in [_edit_creation_button, _delete_creation_button]:
		b.focus_mode = Control.FOCUS_NONE
		_creation_actions_row.add_child(b)

	_play_stage_button = NeonButton.new("", NeonUI.GREEN, 17.0)
	_play_stage_button.focus_mode = Control.FOCUS_NONE
	_play_stage_button.selected = true
	_play_stage_button.custom_minimum_size.y = 54.0
	_play_stage_button.pressed.connect(_on_play_selected_stage)
	right_vbox.add_child(_play_stage_button)


func _update_list_clip() -> void:
	_stage_scroll.clip_contents = _stage_list_vbox.size.y > _stage_scroll.size.y + 1.0


func _make_tab(row: HBoxContainer, accent: Color, creations: bool) -> NeonButton:
	var tab: NeonButton = NeonButton.new("", accent, 11.0)
	tab.focus_mode = Control.FOCUS_NONE
	tab.text_margin = Vector2(10.0, 10.0)
	tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab.custom_minimum_size.y = 38.0
	tab.pressed.connect(_set_drawer_category.bind(creations))
	row.add_child(tab)
	return tab


func _make_photo(parent: Control) -> TextureRect:
	var photo: TextureRect = TextureRect.new()
	photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(photo)
	return photo


func _set_status(message: String) -> void:
	_status_label.text = message
	_status_label.visible = not message.is_empty()


func _set_stage_drawer_open(open_state: bool) -> void:
	_stage_drawer_open = open_state
	if _stage_drawer_root != null:
		_stage_drawer_root.visible = open_state
	_menu_column.visible = not open_state
	if open_state:
		_drawer_title.ignite()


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
		NeonUI.CYAN
	)


func _on_quick_play_pressed() -> void:
	if _find_stage("tutorial").is_empty():
		_launch_stage(_find_stage("alley"))
		return
	if _choice_root == null:
		_build_choice_dialog()
	_select_choice(0)
	_choice_root.visible = true
	_choice_title.ignite()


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
		_accent_for(stage)
	)


func _build_choice_dialog() -> void:
	_choice_root = Control.new()
	_choice_root.name = "TutorialChoice"
	_choice_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_choice_root)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.0, 0.008, 0.010, 0.76)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(dim)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice_root.add_child(center)
	var panel: PanelContainer = NeonUI.panel(NeonUI.GREEN, Vector2(44.0, 34.0), Color(0.008, 0.018, 0.018, 0.95))
	center.add_child(panel)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 18)
	panel.add_child(col)

	_choice_title = NeonText.new("¿JUGAMOS EL TUTORIAL?", 25.0)
	_choice_title.align = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_choice_title)
	var body: Label = NeonUI.body("Un par de minutos en una plaza de noche para aprender a esquivar,\nrematar, contraatacar y curarte.", 15)
	body.autowrap_mode = TextServer.AUTOWRAP_OFF
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(body)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 22)
	col.add_child(row)

	for item: Array in [["JUGAR TUTORIAL", "tutorial"], ["SALTARLO", "alley"]]:
		var btn: NeonButton = NeonButton.new(item[0], NeonUI.GREEN, 15.0)
		btn.custom_minimum_size = Vector2(250.0, 56.0)
		btn.focus_mode = Control.FOCUS_NONE
		btn.lights_on_hover = false
		var idx: int = _choice_buttons.size()
		btn.mouse_entered.connect(func() -> void: _select_choice(idx))
		btn.pressed.connect(func() -> void:
			_choice_root.visible = false
			_launch_stage(_find_stage(item[1]))
		)
		row.add_child(btn)
		_choice_buttons.append(btn)

	var hint: Label = NeonUI.caption("También está en ESCENARIOS por si quieres repetirlo   •   ESC volver", 11)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(hint)


func _select_choice(index: int) -> void:
	if index != _choice_index and _is_choice_open():
		NeonUI.click_sound(-5.0, randf_range(1.0, 1.15))
	_choice_index = index
	for i: int in range(_choice_buttons.size()):
		_choice_buttons[i].selected = i == index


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
	_tab_official_btn.text = "ESCENARIOS (%d)" % _stages.size()
	_tab_official_btn.selected = not _showing_creations_tab
	_tab_creations_btn.text = "MIS CREACIONES (%d)" % _custom_creations.size()
	_tab_creations_btn.selected = _showing_creations_tab


func _populate_stage_cards() -> void:
	_stage_buttons.clear()
	if _stage_list_vbox == null:
		return
	for child: Node in _stage_list_vbox.get_children():
		child.queue_free()

	var active_list: Array[Dictionary] = _get_active_stage_list()
	if active_list.is_empty():
		_stage_list_vbox.add_child(NeonUI.body("Aún no tienes escenarios guardados.\n\nEntra a MODO PRÁCTICA, construye o prueba tu arena en el Editor 3D ([TAB]) y guárdala para verla aquí."))
		return

	for i: int in range(active_list.size()):
		var stage: Dictionary = active_list[i]
		var is_custom: bool = bool(stage.get("is_custom_creation", false))
		var num: int = int(stage.get("stage_number", i + 1))
		var diff: String = str(stage.get("difficulty", "NORMAL"))
		var scene_path: String = str(stage.get("scene_path", ""))
		var playable: bool = bool(stage.get("unlocked", false)) and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

		var btn: NeonButton = NeonButton.new(str(stage.get("title", "Stage %d" % num)), _accent_for(stage), 14.0)
		btn.focus_mode = Control.FOCUS_NONE
		btn.lights_on_hover = false
		btn.custom_minimum_size = Vector2(0.0, 62.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.label.align = HORIZONTAL_ALIGNMENT_LEFT
		btn.text_margin = Vector2(116.0, 14.0)
		btn.text_lift = 9.0
		btn.pressed.connect(_select_stage.bind(i))
		var thumb_box: Control = Control.new()
		thumb_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb_box.clip_contents = true
		thumb_box.position = Vector2(8.0, 7.0)
		thumb_box.size = Vector2(94.0, 48.0)
		btn.add_child(thumb_box)
		var thumb: TextureRect = _make_photo(thumb_box)
		thumb.texture = NeonUI.stage_picture(scene_path)
		btn.set_meta(&"thumb", thumb)

		var info: String = "%s  •  %s" % ["%02d" % num, diff if playable else "PRÓXIMAMENTE"]
		if is_custom:
			info = "%d OBJETOS  •  %d ENEMIGOS" % [int(stage.get("object_count", 0)), int(stage.get("enemy_count", 0))]
		var info_lbl: Label = NeonUI.caption(info, 11)
		info_lbl.position = Vector2(115.0, 36.0)
		btn.add_child(info_lbl)
		_stage_list_vbox.add_child(btn)
		_stage_buttons.append(btn)


func _show_empty_creations_dossier() -> void:
	_apply_accent(NeonUI.CYAN)
	_photo.texture = NeonUI.stage_picture(CustomStageStorage.PRACTICE_SCENE_PATH)
	_detail_kicker.text = "SIN NIVELES GUARDADOS"
	_detail_title.text = "CREA TU ESCENARIO"
	_detail_title.ignite()
	_detail_subtitle.text = "Cuarto cuadriculado infinito + Editor de Escenarios 3D"
	_detail_desc.text = "Entra al Modo Práctica, coloca muros, plataformas, puertas, objetos arrojadizos y enemigos, y guárdalo en la pestaña GUARDAR. Todas tus creaciones aparecerán aquí listas para jugar o volver a editar."
	_detail_diff_pill.text = "EDITOR"
	_creation_actions_row.visible = false
	_play_stage_button.disabled = false
	_play_stage_button.text = "ABRIR MODO PRÁCTICA"
	_set_status("")


## Cada escenario tiene su color de tubo.
func _accent_for(stage: Dictionary) -> Color:
	var stage_id: String = str(stage.get("stage_id", ""))
	if bool(stage.get("is_custom_creation", false)):
		match str(stage.get("theme", "white_grid")):
			"night_studio":
				return NeonUI.GREEN
			"warm_hall":
				return NeonUI.AMBER
		return NeonUI.CYAN
	for pair: Array in [
		["practice", NeonUI.CYAN], ["tutorial", NeonUI.AMBER], ["cage", Color(1.0, 0.42, 0.16)], ["stairwell", NeonUI.RED],
		["daredevil", Color(1.0, 0.84, 0.30)], ["alley", NeonUI.GREEN], ["docks", Color(0.36, 0.62, 1.0)],
	]:
		if stage_id.contains(pair[0]):
			return pair[1]
	return NeonUI.CYAN


func _apply_accent(accent: Color) -> void:
	_target_accent = accent
	NeonUI.frame_of(_right_panel).accent = accent
	_detail_title.accent = accent
	_detail_diff_pill.accent = accent
	_detail_kicker.modulate = accent.lightened(0.45)
	_play_stage_button.accent = accent


func _select_stage(index: int) -> void:
	var active_list: Array[Dictionary] = _get_active_stage_list()
	if index < 0 or index >= active_list.size():
		return
	var changed: bool = index != _selected_stage_index
	_selected_stage_index = index
	_delete_confirm_path = ""
	_delete_creation_button.text = "ELIMINAR"

	var stage: Dictionary = active_list[index]
	var is_custom: bool = bool(stage.get("is_custom_creation", false))
	var num: int = int(stage.get("stage_number", index + 1))
	var scene_path: String = str(stage.get("scene_path", ""))
	var playable: bool = bool(stage.get("unlocked", false)) and not scene_path.is_empty() and ResourceLoader.exists(scene_path)

	_apply_accent(_accent_for(stage))
	_photo.texture = NeonUI.stage_picture(scene_path)
	if is_custom:
		_detail_kicker.text = "NIVEL PERSONALIZADO"
	elif str(stage.get("stage_id", "")).contains("tutorial"):
		_detail_kicker.text = "PRIMEROS PASOS"
	else:
		_detail_kicker.text = "ESCENARIO %02d%s" % [num, "" if playable else "  •  BLOQUEADO"]
	_detail_title.text = str(stage.get("title", "Stage"))
	_detail_title.ignite()
	_detail_subtitle.text = str(stage.get("subtitle", ""))
	_detail_desc.text = str(stage.get("description", ""))
	_detail_diff_pill.text = str(stage.get("difficulty", "NORMAL"))
	_creation_actions_row.visible = is_custom
	_play_stage_button.disabled = not playable
	_play_stage_button.text = ("ENTRAR" if scene_path == CustomStageStorage.PRACTICE_SCENE_PATH and not is_custom else "PELEAR") if playable else "PRÓXIMAMENTE"
	_set_status("" if playable else "Este escenario todavía no está disponible.")

	for i: int in range(_stage_buttons.size()):
		var is_sel: bool = i == _selected_stage_index
		_stage_buttons[i].selected = is_sel
		(_stage_buttons[i].get_meta(&"thumb") as TextureRect).modulate = Color.WHITE if is_sel else Color(0.50, 0.54, 0.54)
	if changed and _stage_drawer_open:
		NeonUI.click_sound(-5.0, randf_range(1.0, 1.15))
		_stage_scroll.ensure_control_visible(_stage_buttons[index])


func _on_play_selected_stage() -> void:
	var active_list: Array[Dictionary] = _get_active_stage_list()
	if _showing_creations_tab and active_list.is_empty():
		CustomStageStorage.pending_stage_path = ""
		CustomStageStorage.pending_open_editor = true
		_launch_scene(
			CustomStageStorage.PRACTICE_SCENE_PATH,
			"Modo Práctica / Editor",
			"Abriendo cuarto blanco cuadriculado infinito y editor 3D...",
			NeonUI.CYAN
		)
		return
	if _selected_stage_index < 0 or _selected_stage_index >= active_list.size():
		return
	var stage: Dictionary = active_list[_selected_stage_index]
	var scene_path: String = str(stage.get("scene_path", ""))
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		_set_status("No se encontró la escena del stage: %s" % scene_path)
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
		_delete_creation_button.text = "¿CONFIRMAR?"
		_set_status("Pulsa nuevamente ELIMINAR para borrar '%s'." % str(stage.get("title", "")))
		return
	if CustomStageStorage.delete_creation(fpath):
		_delete_confirm_path = ""
		_load_custom_creations()
		_set_drawer_category(true)
		_set_status("Creación eliminada.")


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

	var key_pill: PanelContainer = _make_pill_badge(key_txt)
	key_pill.custom_minimum_size = Vector2(118, 26)
	row.add_child(key_pill)

	var desc: Label = Label.new()
	desc.text = desc_txt
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	desc.add_theme_font_size_override("font_size", 12)
	desc.modulate = Color(0.80, 0.86, 0.88, 0.92)
	row.add_child(desc)


func _make_pill_badge(text_val: String) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = NeonUI.tube_track()
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	var lbl: Label = NeonUI.body(text_val, 11, NeonUI.WHITE)
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(lbl)
	return p
