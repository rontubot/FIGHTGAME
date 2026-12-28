class_name StagePauseMenu
extends CanvasLayer
## Menú de Pausa [ESC] minimalista y moderno en pantalla dividida (estética Noir editorial):
## - Derecha: opciones limpias y minimalistas de Pausa / Configuración / Reiniciar / Menú.
## - Izquierda: dossier médico y stats en vivo del personaje (silueta por zonas, heridas, sangrado, dolor y degradación real).
## Reutilizable automáticamente en todos los Stages y escenarios UGC.

@export var player_path: NodePath
@export var stage_manager_path: NodePath
@export var main_menu_scene_path: String = "res://scenes/ui/MainMenu.tscn"

var _overlay: Control = null
var _right_accent_line: ColorRect = null
var _kicker_label: Label = null
var _title_label: Label = null
var _subtitle_label: Label = null
var _stats_label: Label = null
var _esc_hint_label: Label = null

var _resume_btn: Button = null
var _next_stage_btn: Button = null
var _settings_btn: Button = null
var _retry_btn: Button = null
var _menu_btn: Button = null

# Panel izquierdo: estado del personaje, silueta, etiquetas clínicas, vitales, partes del cuerpo y stats
var _silhouette: PlayerSilhouetteDiamond = null
var _cond_title_lbl: Label = null
var _status_chips_flow: HFlowContainer = null
var _hp_bar: ProgressBar = null
var _hp_val_lbl: Label = null
var _stamina_bar: ProgressBar = null
var _stamina_val_lbl: Label = null
var _balance_bar: ProgressBar = null
var _balance_val_lbl: Label = null
var _part_rows: Dictionary = {} # BodyPart -> {bar, fill, pct, state}
var _stat_power_l_lbl: Label = null
var _stat_power_r_lbl: Label = null
var _stat_speed_lbl: Label = null
var _stat_pain_lbl: Label = null
var _weapon_line_lbl: Label = null

var _player: PlayerController = null
var _stage_mgr: StageFlowManager = null
var _is_open: bool = false
var _is_end_screen: bool = false
var _next_stage_scene: String = ""


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()
	_overlay.visible = false

	_player = get_node_or_null(player_path) as PlayerController
	if _player != null and _player.combat_component != null:
		_player.combat_component.died.connect(_on_player_died)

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


func is_open() -> bool:
	return _is_open


func _open_pause() -> void:
	_is_open = true
	_is_end_screen = false
	_apply_overlay_theme(Color(0.50, 0.84, 0.94, 1.0))
	_kicker_label.text = "COMBATE EN PAUSA"
	_title_label.text = "PAUSA"
	_title_label.modulate = Color(0.97, 0.98, 1.0, 1.0)
	_subtitle_label.text = "Revisa tu estado físico y lesiones antes de volver al combate."
	_refresh_stats_line()
	_refresh_character_dossier()
	_resume_btn.visible = true
	_settings_btn.visible = true
	var skip_scene: String = _stage_mgr.get_skip_scene() if _stage_mgr != null else ""
	_next_stage_btn.visible = not skip_scene.is_empty()
	if _next_stage_btn.visible:
		_next_stage_scene = skip_scene
		_next_stage_btn.text = "SALTAR TUTORIAL  ▸"
	_retry_btn.text = "REINICIAR STAGE"
	_esc_hint_label.visible = true
	_show_overlay_animated()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _close_pause() -> void:
	_is_open = false
	_overlay.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _show_overlay_animated() -> void:
	_overlay.visible = true
	_overlay.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_overlay, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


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
		var own: Dictionary = _stage_mgr.get_clear_texts() if _stage_mgr != null else {}
		if not own.is_empty():
			_kicker_label.text = str(own.get("kicker", ""))
			_title_label.text = str(own.get("title", ""))
			_subtitle_label.text = str(own.get("subtitle", ""))
		_next_stage_btn.text = str(own.get("next", "SIGUIENTE STAGE  ▸"))
		_refresh_stats_line()
		_refresh_character_dossier()
		_resume_btn.visible = false
		_settings_btn.visible = false
		_next_stage_btn.visible = (not _next_stage_scene.is_empty() and ResourceLoader.exists(_next_stage_scene))
		_retry_btn.text = "REPETIR STAGE"
		_esc_hint_label.visible = false
		_show_overlay_animated()
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)


func _on_player_died(_victim: Node3D) -> void:
	if _player != null and _player.combat_component != null and _player.combat_component.auto_revive_in_practice:
		return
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
		_refresh_character_dossier()
		_resume_btn.visible = false
		_settings_btn.visible = false
		_next_stage_btn.visible = false
		_retry_btn.text = "REINTENTAR STAGE"
		if _stage_mgr != null and not _stage_mgr.get_defeat_report().is_empty():
			_show_survival_results(_stage_mgr.get_defeat_report())
		_esc_hint_label.visible = false
		_show_overlay_animated()
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	)


## Resultado de la prueba de resistencia: tiempo aguantado y rivales incapacitados en grande, con récord.
func _show_survival_results(report: Dictionary) -> void:
	var gold: Color = Color(1.0, 0.74, 0.30, 1.0)
	var kos: int = int(report.get("kos", 0))
	var is_record: bool = bool(report.get("record_time", false)) or bool(report.get("record_kos", false))
	_kicker_label.text = "NUEVO RÉCORD" if is_record else "HAS CAÍDO"
	if is_record:
		_apply_overlay_theme(gold)
	_title_label.text = "FIN DE LA PELEA"
	_title_label.add_theme_font_size_override("font_size", 30)
	_title_label.modulate = Color(0.97, 0.98, 1.0, 1.0)
	_stats_label.visible = false
	_subtitle_label.text = "Mejor marca: %s aguantados  ·  %d incapacitados" % [
		SurvivalStageManager.format_time(float(report.get("best_time", 0.0))), int(report.get("best_kos", 0)),
	]
	_retry_btn.text = "VOLVER A LA JAULA"
	var col: Node = _title_label.get_parent()
	var at: int = _title_label.get_index() + 1
	var boss_kos: int = int(report.get("boss_kos", 0))
	var rows: Array = [
		[SurvivalStageManager.format_time(float(report.get("time", 0.0))), "TIEMPO SOBREVIVIDO", bool(report.get("record_time", false))],
		[str(kos), ("RIVAL INCAPACITADO" if kos == 1 else "RIVALES INCAPACITADOS") + ("  ·  %d %s" % [boss_kos, "JEFE" if boss_kos == 1 else "JEFES"] if boss_kos > 0 else ""), bool(report.get("record_kos", false))],
	]
	for row: Array in rows:
		var num: Label = Label.new()
		num.text = str(row[0])
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		num.add_theme_font_size_override("font_size", 64)
		num.add_theme_constant_override("line_spacing", 0)
		num.modulate = gold if bool(row[2]) else Color(1.0, 0.95, 0.88, 1.0)
		var cap: Label = Label.new()
		cap.text = str(row[1])
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		cap.add_theme_font_size_override("font_size", 12)
		cap.modulate = Color(0.74, 0.80, 0.86, 0.9)
		col.add_child(num)
		col.move_child(num, at)
		col.add_child(cap)
		col.move_child(cap, at + 1)
		at += 2


func _refresh_stats_line() -> void:
	if _stats_label == null:
		return
	if _stage_mgr != null:
		var stage_title: String = _stage_mgr.stage_config.stage_name if _stage_mgr.stage_config != null else "Stage"
		_stats_label.text = "%s   •   %s" % [stage_title.to_upper(), _stage_mgr.get_progress_line()]
		_stats_label.visible = true
	else:
		_stats_label.visible = false


func _apply_overlay_theme(accent: Color) -> void:
	if _right_accent_line != null:
		_right_accent_line.color = accent
	if _kicker_label != null:
		_kicker_label.modulate = accent.lightened(0.22)


## Lee en tiempo real salud, estamina, equilibrio, lesiones por zona, sangrado, dolor y degradación de stats.
func _refresh_character_dossier() -> void:
	if _player == null or not is_instance_valid(_player):
		_player = get_node_or_null(player_path) as PlayerController
	if _player == null or _player.combat_component == null:
		return

	var cc: CombatComponent = _player.combat_component
	var hp_r: float = clampf(cc.current_hp / maxf(1.0, cc.max_hp), 0.0, 1.0)
	var st_r: float = cc.get_stamina_ratio()
	var bal_r: float = clampf(cc.current_structure / maxf(1.0, cc.max_structure), 0.0, 1.0)
	var dmg_status: CombatEnums.DamageStatus = cc.get_damage_status()
	var mods: Dictionary = cc.get_pain_stat_modifiers()

	if _cond_title_lbl != null:
		_cond_title_lbl.text = CombatEnums.damage_status_to_label(dmg_status)
		_cond_title_lbl.modulate = CombatEnums.damage_status_to_color(dmg_status)

	if _silhouette != null:
		_silhouette.set_damage_status(dmg_status)

	if _hp_bar != null:
		_hp_bar.value = hp_r * 100.0
	if _hp_val_lbl != null:
		_hp_val_lbl.text = "%d / %d" % [int(round(cc.current_hp)), int(round(cc.max_hp))]
	if _stamina_bar != null:
		_stamina_bar.value = st_r * 100.0
	if _stamina_val_lbl != null:
		_stamina_val_lbl.text = "%d%%" % int(round(st_r * 100.0))
	if _balance_bar != null:
		_balance_bar.value = bal_r * 100.0
	if _balance_val_lbl != null:
		_balance_val_lbl.text = "%d%%" % int(round(bal_r * 100.0))

	# Actualizar silueta + cada una de las 6 zonas anatómicas (integridad + dolor + estado clínico)
	var any_bleeding: bool = false
	var any_wounded: bool = false
	for part: CombatEnums.BodyPart in [
		CombatEnums.BodyPart.HEAD,
		CombatEnums.BodyPart.TORSO,
		CombatEnums.BodyPart.BACK,
		CombatEnums.BodyPart.LEFT_ARM,
		CombatEnums.BodyPart.RIGHT_ARM,
		CombatEnums.BodyPart.LEGS,
	]:
		var integ_r: float = cc.get_body_part_ratio(part)
		var pain_v: float = cc.get_body_part_pain(part)
		var pain_cat: CombatEnums.PainCategory = cc.get_body_part_pain_category(part)
		var eff_r: float = minf(integ_r, clampf(1.0 - (pain_v / 100.0) * 0.85, 0.0, 1.0))

		if _silhouette != null:
			_silhouette.set_body_part_integrity(part, eff_r, false)

		var part_col: Color = _color_for_ratio(eff_r)
		var state_txt: String = "SANO"
		if integ_r < 0.36 or pain_cat == CombatEnums.PainCategory.CRITICAL:
			state_txt = "SANGRANDO" if part in [CombatEnums.BodyPart.HEAD, CombatEnums.BodyPart.TORSO, CombatEnums.BodyPart.BACK] else "LESIÓN GRAVE"
			any_bleeding = true
			any_wounded = true
		elif integ_r < 0.62 or pain_cat == CombatEnums.PainCategory.SEVERE:
			state_txt = "CONMOCIÓN" if part == CombatEnums.BodyPart.HEAD else ("DOLOR INTENSO" if part != CombatEnums.BodyPart.LEGS else "COJERA FUERTE")
			any_wounded = true
		elif integ_r < 0.84 or pain_cat == CombatEnums.PainCategory.MODERATE:
			state_txt = "MAGULLADO" if pain_cat <= CombatEnums.PainCategory.MILD else "ADOLORIDO"
			any_wounded = true
		elif pain_cat == CombatEnums.PainCategory.MILD:
			state_txt = "DOLOR LEVE"

		if _part_rows.has(part):
			var row_d: Dictionary = _part_rows[part] as Dictionary
			var bar: ProgressBar = row_d["bar"] as ProgressBar
			var fill: StyleBoxFlat = row_d["fill"] as StyleBoxFlat
			var pct_l: Label = row_d["pct"] as Label
			var st_l: Label = row_d["state"] as Label
			bar.value = integ_r * 100.0
			fill.bg_color = part_col
			pct_l.text = "%d%%" % int(round(integ_r * 100.0))
			pct_l.modulate = part_col
			st_l.text = state_txt
			st_l.modulate = part_col

	# Etiquetas clínicas dinámicas (SANGRANDO, HERIDO, CONMOCIÓN, SIN ALIENTO, BRAZO RESENTIDO, COJEANDO...)
	if _status_chips_flow != null:
		for ch: Node in _status_chips_flow.get_children():
			ch.queue_free()

		var chips: Array[Dictionary] = []
		if not cc.is_alive():
			chips.append({"text": "INCAPACITADO", "col": Color(1.0, 0.24, 0.22, 1.0)})
		else:
			if hp_r < 0.45 or any_bleeding:
				chips.append({"text": "SANGRANDO", "col": Color(1.0, 0.24, 0.22, 1.0)})
			if hp_r < 0.60:
				chips.append({"text": "HERIDO", "col": Color(1.0, 0.56, 0.20, 1.0)})
			elif any_wounded:
				chips.append({"text": "GOLPEADO", "col": Color(0.98, 0.82, 0.34, 1.0)})
			if float(mods.get("head_pain", 0.0)) >= 0.40 or cc.get_body_part_ratio(CombatEnums.BodyPart.HEAD) < 0.62:
				chips.append({"text": "CONMOCIÓN", "col": Color(1.0, 0.42, 0.36, 1.0)})
			if float(mods.get("chest_pain", 0.0)) >= 0.40 or cc.get_body_part_ratio(CombatEnums.BodyPart.TORSO) < 0.62:
				chips.append({"text": "PECHO RESENTIDO", "col": Color(1.0, 0.64, 0.24, 1.0)})
			if float(mods.get("arm_l_pain", 0.0)) >= 0.36 or float(mods.get("arm_r_pain", 0.0)) >= 0.36:
				chips.append({"text": "BRAZO ADOLORIDO", "col": Color(0.98, 0.72, 0.28, 1.0)})
			if float(mods.get("leg_pain", 0.0)) >= 0.40 or cc.get_body_part_ratio(CombatEnums.BodyPart.LEGS) < 0.66:
				chips.append({"text": "RIESGO TROPIEZO", "col": Color(1.0, 0.52, 0.28, 1.0)})
			if st_r < 0.30:
				chips.append({"text": "SIN ALIENTO", "col": Color(0.68, 0.84, 0.96, 1.0)})
			if chips.is_empty():
				chips.append({"text": "ESTABLE", "col": Color(0.28, 0.92, 0.58, 1.0)})

		for chip_d: Dictionary in chips:
			_status_chips_flow.add_child(_make_status_chip(str(chip_d["text"]), chip_d["col"] as Color))

	# Stats efectivos degradados por el dolor y heridas
	var p_l_pct: int = int(round(float(mods.get("power_l", 1.0)) * 100.0))
	var p_r_pct: int = int(round(float(mods.get("power_r", 1.0)) * 100.0))
	var spd_pct: int = int(round(float(mods.get("speed_mult", 1.0)) * 100.0))
	var pain_cat_all: CombatEnums.PainCategory = mods.get("pain_category", CombatEnums.PainCategory.NONE) as CombatEnums.PainCategory

	if _stat_power_l_lbl != null:
		_stat_power_l_lbl.text = "%d%%" % p_l_pct
		_stat_power_l_lbl.modulate = _color_for_ratio(float(p_l_pct) / 100.0)
	if _stat_power_r_lbl != null:
		_stat_power_r_lbl.text = "%d%%" % p_r_pct
		_stat_power_r_lbl.modulate = _color_for_ratio(float(p_r_pct) / 100.0)
	if _stat_speed_lbl != null:
		_stat_speed_lbl.text = "%d%%" % spd_pct
		_stat_speed_lbl.modulate = _color_for_ratio(float(spd_pct) / 100.0)
	if _stat_pain_lbl != null:
		_stat_pain_lbl.text = CombatEnums.pain_category_to_label(pain_cat_all)
		_stat_pain_lbl.modulate = _color_for_ratio(1.0 - float(mods.get("overall_pain", 0.0)))

	if _weapon_line_lbl != null:
		if _player.env_component != null and _player.env_component.has_weapon_equipped():
			_weapon_line_lbl.text = "ARMA: %s  (%d/%d)" % [
				_player.env_component.equipped_weapon_name.to_upper(),
				_player.env_component.equipped_weapon_durability,
				_player.env_component.equipped_weapon_max_durability,
			]
			_weapon_line_lbl.visible = true
		else:
			_weapon_line_lbl.visible = false


func _color_for_ratio(r: float) -> Color:
	if r < 0.34:
		return Color(1.0, 0.26, 0.24, 1.0)
	if r < 0.62:
		return Color(1.0, 0.60, 0.20, 1.0)
	if r < 0.84:
		return Color(0.98, 0.86, 0.38, 1.0)
	return Color(0.38, 0.92, 0.66, 1.0)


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
	CustomStageStorage.clear_pending()
	if ResourceLoader.exists(main_menu_scene_path):
		if SceneTransitionLoader != null:
			SceneTransitionLoader.load_scene(main_menu_scene_path, "MENÚ PRINCIPAL", "Volviendo a selección de escenarios...", Color(0.55, 0.82, 0.92, 1.0), false)
		else:
			get_tree().change_scene_to_file(main_menu_scene_path)


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay)

	# Fondo esmerilado suave sobre la escena 3D congelada
	var dimmer: ColorRect = ColorRect.new()
	dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	var blur_res: Resource = load("res://shaders/ui_frosted_blur.gdshader")
	if blur_res is Shader:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = blur_res as Shader
		mat.set_shader_parameter(&"blur_lod", 2.2)
		mat.set_shader_parameter(&"tint_color", Color(0.016, 0.022, 0.032, 0.68))
		dimmer.material = mat
	dimmer.color = Color(0.018, 0.024, 0.036, 0.72)
	_overlay.add_child(dimmer)

	# Bandas laterales translúcidas muy limpias (diseño editorial moderno sin recuadro pesado)
	var left_scrim: ColorRect = ColorRect.new()
	left_scrim.anchor_left = 0.0
	left_scrim.anchor_top = 0.0
	left_scrim.anchor_right = 0.0
	left_scrim.anchor_bottom = 1.0
	left_scrim.offset_right = 450.0
	left_scrim.color = Color(0.015, 0.022, 0.034, 0.64)
	left_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(left_scrim)

	var right_scrim: ColorRect = ColorRect.new()
	right_scrim.anchor_left = 1.0
	right_scrim.anchor_top = 0.0
	right_scrim.anchor_right = 1.0
	right_scrim.anchor_bottom = 1.0
	right_scrim.offset_left = -380.0
	right_scrim.color = Color(0.012, 0.018, 0.028, 0.74)
	right_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(right_scrim)

	# Contenedor principal dividido: IZQUIERDA (Estado y Lesiones) | ESPACIO LIBRE | DERECHA (Pausa minimalista)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 38)
	margin.add_theme_constant_override("margin_bottom", 34)
	_overlay.add_child(margin)

	var split_row: HBoxContainer = HBoxContainer.new()
	split_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(split_row)

	_build_left_character_panel(split_row)

	var center_gap: Control = Control.new()
	center_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split_row.add_child(center_gap)

	_build_right_pause_column(split_row)


func _build_left_character_panel(parent: HBoxContainer) -> void:
	var left_wrap: HBoxContainer = HBoxContainer.new()
	left_wrap.custom_minimum_size = Vector2(370, 0)
	left_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	left_wrap.add_theme_constant_override("separation", 18)
	parent.add_child(left_wrap)

	var rail: ColorRect = ColorRect.new()
	rail.custom_minimum_size = Vector2(2, 0)
	rail.color = Color(0.42, 0.72, 0.82, 0.42)
	left_wrap.add_child(rail)

	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)
	left_wrap.add_child(col)

	# Cabecera de estado físico
	var head_box: VBoxContainer = VBoxContainer.new()
	head_box.add_theme_constant_override("separation", 2)
	col.add_child(head_box)

	var kicker: Label = Label.new()
	kicker.text = "ESTADO FÍSICO Y LESIONES"
	kicker.add_theme_font_size_override("font_size", 11)
	kicker.modulate = Color(0.58, 0.76, 0.86, 0.85)
	head_box.add_child(kicker)

	_cond_title_lbl = Label.new()
	_cond_title_lbl.text = "COMO NUEVO"
	_cond_title_lbl.add_theme_font_size_override("font_size", 22)
	_cond_title_lbl.modulate = Color(0.32, 0.92, 0.62, 1.0)
	head_box.add_child(_cond_title_lbl)

	# Fila Silueta anatómica grande + Etiquetas de estado (Sangrando / Herido / Conmoción / Cojeando)
	var hero_row: HBoxContainer = HBoxContainer.new()
	hero_row.add_theme_constant_override("separation", 16)
	col.add_child(hero_row)

	_silhouette = PlayerSilhouetteDiamond.new()
	_silhouette.custom_minimum_size = Vector2(106, 106)
	hero_row.add_child(_silhouette)

	var chips_col: VBoxContainer = VBoxContainer.new()
	chips_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips_col.add_theme_constant_override("separation", 6)
	hero_row.add_child(chips_col)

	_status_chips_flow = HFlowContainer.new()
	_status_chips_flow.add_theme_constant_override("h_separation", 6)
	_status_chips_flow.add_theme_constant_override("v_separation", 6)
	chips_col.add_child(_status_chips_flow)

	_weapon_line_lbl = Label.new()
	_weapon_line_lbl.text = ""
	_weapon_line_lbl.visible = false
	_weapon_line_lbl.add_theme_font_size_override("font_size", 11)
	_weapon_line_lbl.modulate = Color(0.98, 0.84, 0.48, 0.94)
	chips_col.add_child(_weapon_line_lbl)

	# Vitales principales (barras finas minimalistas)
	var vitals_box: VBoxContainer = VBoxContainer.new()
	vitals_box.add_theme_constant_override("separation", 6)
	col.add_child(vitals_box)

	var hp_pack: Dictionary = _make_vital_bar_row("SALUD", Color(0.92, 0.95, 0.98, 0.96))
	_hp_bar = hp_pack["bar"] as ProgressBar
	_hp_val_lbl = hp_pack["val"] as Label
	vitals_box.add_child(hp_pack["root"] as Control)

	var st_pack: Dictionary = _make_vital_bar_row("ESTAMINA", Color(0.30, 0.88, 0.64, 0.94))
	_stamina_bar = st_pack["bar"] as ProgressBar
	_stamina_val_lbl = st_pack["val"] as Label
	vitals_box.add_child(st_pack["root"] as Control)

	var bal_pack: Dictionary = _make_vital_bar_row("EQUILIBRIO", Color(0.96, 0.78, 0.28, 0.94))
	_balance_bar = bal_pack["bar"] as ProgressBar
	_balance_val_lbl = bal_pack["val"] as Label
	vitals_box.add_child(bal_pack["root"] as Control)

	var div_parts: ColorRect = ColorRect.new()
	div_parts.custom_minimum_size = Vector2(0, 1)
	div_parts.color = Color(1.0, 1.0, 1.0, 0.10)
	col.add_child(div_parts)

	# Zonas del cuerpo detalladas
	var parts_title: Label = Label.new()
	parts_title.text = "ZONAS DEL CUERPO"
	parts_title.add_theme_font_size_override("font_size", 10)
	parts_title.modulate = Color(0.58, 0.70, 0.80, 0.80)
	col.add_child(parts_title)

	var parts_box: VBoxContainer = VBoxContainer.new()
	parts_box.add_theme_constant_override("separation", 5)
	col.add_child(parts_box)

	var part_defs: Array[Dictionary] = [
		{"part": CombatEnums.BodyPart.HEAD, "label": "CABEZA"},
		{"part": CombatEnums.BodyPart.TORSO, "label": "PECHO"},
		{"part": CombatEnums.BodyPart.BACK, "label": "ESPALDA"},
		{"part": CombatEnums.BodyPart.LEFT_ARM, "label": "BRAZO IZQ"},
		{"part": CombatEnums.BodyPart.RIGHT_ARM, "label": "BRAZO DER"},
		{"part": CombatEnums.BodyPart.LEGS, "label": "PIERNAS"},
	]
	for pd: Dictionary in part_defs:
		var part_enum: CombatEnums.BodyPart = pd["part"] as CombatEnums.BodyPart
		var row_pack: Dictionary = _make_body_part_row(str(pd["label"]))
		_part_rows[part_enum] = row_pack
		parts_box.add_child(row_pack["root"] as Control)

	var div_stats: ColorRect = ColorRect.new()
	div_stats.custom_minimum_size = Vector2(0, 1)
	div_stats.color = Color(1.0, 1.0, 1.0, 0.10)
	col.add_child(div_stats)

	# Rendimiento efectivo en vivo (stats degradados por dolor/heridas)
	var stats_grid: GridContainer = GridContainer.new()
	stats_grid.columns = 2
	stats_grid.add_theme_constant_override("h_separation", 20)
	stats_grid.add_theme_constant_override("v_separation", 6)
	col.add_child(stats_grid)

	_stat_power_l_lbl = _add_stat_metric(stats_grid, "GOLPE IZQ")
	_stat_power_r_lbl = _add_stat_metric(stats_grid, "GOLPE DER")
	_stat_speed_lbl = _add_stat_metric(stats_grid, "MOVILIDAD")
	_stat_pain_lbl = _add_stat_metric(stats_grid, "DOLOR")


func _build_right_pause_column(parent: HBoxContainer) -> void:
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(300, 0)
	right_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right_col.add_theme_constant_override("separation", 10)
	parent.add_child(right_col)

	_right_accent_line = ColorRect.new()
	_right_accent_line.custom_minimum_size = Vector2(56, 3)
	_right_accent_line.size_flags_horizontal = Control.SIZE_SHRINK_END
	_right_accent_line.color = Color(0.50, 0.84, 0.94, 1.0)
	right_col.add_child(_right_accent_line)

	_kicker_label = Label.new()
	_kicker_label.text = "COMBATE EN PAUSA"
	_kicker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_kicker_label.add_theme_font_size_override("font_size", 11)
	right_col.add_child(_kicker_label)

	_title_label = Label.new()
	_title_label.text = "PAUSA"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_title_label.add_theme_font_size_override("font_size", 42)
	right_col.add_child(_title_label)

	_stats_label = Label.new()
	_stats_label.text = ""
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats_label.add_theme_font_size_override("font_size", 11)
	_stats_label.modulate = Color(0.68, 0.78, 0.86, 0.82)
	right_col.add_child(_stats_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = ""
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 12)
	_subtitle_label.modulate = Color(0.70, 0.78, 0.84, 0.78)
	right_col.add_child(_subtitle_label)

	var div: ColorRect = ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.color = Color(1.0, 1.0, 1.0, 0.14)
	right_col.add_child(div)

	var btn_box: VBoxContainer = VBoxContainer.new()
	btn_box.add_theme_constant_override("separation", 6)
	right_col.add_child(btn_box)

	_resume_btn = _make_minimal_action_button("CONTINUAR", Color(0.28, 0.94, 0.60, 1.0))
	_resume_btn.pressed.connect(_close_pause)
	btn_box.add_child(_resume_btn)

	_next_stage_btn = _make_minimal_action_button("SIGUIENTE STAGE  ▸", Color(1.0, 0.74, 0.26, 1.0))
	_next_stage_btn.visible = false
	_next_stage_btn.pressed.connect(_on_next_stage_pressed)
	btn_box.add_child(_next_stage_btn)

	_settings_btn = _make_minimal_action_button("CONFIGURACIÓN", Color(0.42, 0.82, 0.96, 1.0))
	_settings_btn.pressed.connect(func() -> void:
		if SettingsManager != null:
			SettingsManager.open_settings()
	)
	btn_box.add_child(_settings_btn)

	_retry_btn = _make_minimal_action_button("REINICIAR STAGE", Color(0.76, 0.84, 0.92, 0.92))
	_retry_btn.pressed.connect(_on_retry_pressed)
	btn_box.add_child(_retry_btn)

	_menu_btn = _make_minimal_action_button("MENÚ PRINCIPAL", Color(0.92, 0.42, 0.42, 0.95))
	_menu_btn.pressed.connect(_on_main_menu_pressed)
	btn_box.add_child(_menu_btn)

	_esc_hint_label = Label.new()
	_esc_hint_label.text = "[ESC]  VOLVER"
	_esc_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_esc_hint_label.add_theme_font_size_override("font_size", 11)
	_esc_hint_label.modulate = Color(0.58, 0.68, 0.76, 0.62)
	right_col.add_child(_esc_hint_label)


func _make_minimal_action_button(label_text: String, accent_col: Color) -> Button:
	var btn: Button = Button.new()
	btn.text = label_text
	btn.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	btn.custom_minimum_size = Vector2(0, 44)
	btn.add_theme_font_size_override("font_size", 15)
	btn.add_theme_color_override("font_color", Color(0.88, 0.92, 0.96, 0.92))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", accent_col.lightened(0.18))

	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(1.0, 1.0, 1.0, 0.025)
	normal.border_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.35)
	normal.border_width_right = 2
	normal.content_margin_left = 14
	normal.content_margin_right = 16
	normal.corner_radius_top_left = 3
	normal.corner_radius_bottom_left = 3

	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.14)
	hover.border_color = accent_col
	hover.border_width_right = 4
	hover.content_margin_right = 20

	var pressed: StyleBoxFlat = hover.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.24)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	return btn


func _make_vital_bar_row(title_txt: String, bar_col: Color) -> Dictionary:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)

	var top: HBoxContainer = HBoxContainer.new()
	vb.add_child(top)

	var lbl: Label = Label.new()
	lbl.text = title_txt
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.modulate = Color(0.74, 0.82, 0.88, 0.86)
	top.add_child(lbl)

	var val_lbl: Label = Label.new()
	val_lbl.text = "100%"
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.modulate = bar_col
	top.add_child(val_lbl)

	var bar: ProgressBar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 5)
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = bar_col
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_left = 2
	fill.corner_radius_bottom_right = 2
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	vb.add_child(bar)

	return {"root": vb, "bar": bar, "val": val_lbl}


func _make_body_part_row(part_name: String) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var name_l: Label = Label.new()
	name_l.text = part_name
	name_l.custom_minimum_size = Vector2(78, 0)
	name_l.add_theme_font_size_override("font_size", 11)
	name_l.modulate = Color(0.80, 0.86, 0.92, 0.90)
	row.add_child(name_l)

	var bar: ProgressBar = ProgressBar.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.custom_minimum_size = Vector2(0, 4)
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bg.corner_radius_top_left = 2
	bg.corner_radius_top_right = 2
	bg.corner_radius_bottom_left = 2
	bg.corner_radius_bottom_right = 2
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = Color(0.38, 0.92, 0.66, 1.0)
	fill.corner_radius_top_left = 2
	fill.corner_radius_top_right = 2
	fill.corner_radius_bottom_left = 2
	fill.corner_radius_bottom_right = 2
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	row.add_child(bar)

	var pct_l: Label = Label.new()
	pct_l.text = "100%"
	pct_l.custom_minimum_size = Vector2(36, 0)
	pct_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pct_l.add_theme_font_size_override("font_size", 11)
	row.add_child(pct_l)

	var state_l: Label = Label.new()
	state_l.text = "SANO"
	state_l.custom_minimum_size = Vector2(96, 0)
	state_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state_l.add_theme_font_size_override("font_size", 10)
	row.add_child(state_l)

	return {"root": row, "bar": bar, "fill": fill, "pct": pct_l, "state": state_l}


func _make_status_chip(txt: String, col: Color) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(col.r, col.g, col.b, 0.14)
	sb.border_color = Color(col.r, col.g, col.b, 0.72)
	sb.border_width_left = 2
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 3
	sb.corner_radius_top_right = 3
	sb.corner_radius_bottom_left = 3
	sb.corner_radius_bottom_right = 3
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	pc.add_theme_stylebox_override("panel", sb)

	var lbl: Label = Label.new()
	lbl.text = txt
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.modulate = col.lightened(0.16)
	pc.add_child(lbl)
	return pc


func _add_stat_metric(grid: GridContainer, title_txt: String) -> Label:
	var hb: HBoxContainer = HBoxContainer.new()
	hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(hb)

	var k: Label = Label.new()
	k.text = title_txt
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.add_theme_font_size_override("font_size", 11)
	k.modulate = Color(0.64, 0.74, 0.82, 0.82)
	hb.add_child(k)

	var v: Label = Label.new()
	v.text = "100%"
	v.add_theme_font_size_override("font_size", 11)
	v.modulate = Color(0.92, 0.96, 1.0, 0.96)
	hb.add_child(v)
	return v
