extends CanvasLayer
## Pantalla de carga cinematográfica global y pre-calentamiento de mapas, modelos 3D, shaders y audio.
## Evita congelamientos en escritorio y navegadores WebGL2: carga todo por pasos antes de mostrar el nivel.

const PRELOAD_RESOURCES: Array[String] = [
	"res://shaders/impact_hit_blur.gdshader",
	"res://shaders/wet_asphalt_puddles.gdshader",
	"res://shaders/wet_brick_wall.gdshader",
	"res://shaders/ui_frosted_blur.gdshader",
	"res://models/david.glb",
	"res://resources/stats_enemy_brawler.tres",
	"res://resources/stats_enemy_rusher.tres",
	"res://resources/stats_enemy_heavy.tres",
	"res://resources/stats_enemy_boss.tres",
	"res://resources/stats_enemy_biker_boss.tres",
	"res://resources/stats_enemy_mafia_boss.tres",
	"res://scenes/actors/Player.tscn",
	"res://scenes/actors/EnemyBase.tscn",
]

const COMBAT_TIPS: Array[String] = [
	"Apunta con el mouse arriba (Cabeza), al medio (Cuerpo) o abajo (Piernas) para coordinar golpes y patadas.",
	"Toca [Shift] una vez en combate para esquivar en 360° manteniendo la guardia y la vista en el rival.",
	"Mantén [ESPACIO] + WASD para hacer slips de boxeador y agachadas profundas por debajo de los golpes.",
	"Contra Jefes en buen estado, esquiva hasta bajarles el equilibrio; luego podrás bloquear [Q] y contraatacar.",
	"Los objetos del suelo se patean automáticamente; los elevados se agarran y lanzan con una mano.",
]

var _is_loading: bool = false
var _preloaded_cache: Array[Resource] = []
var _spinner_angle: float = 0.0
var _display_progress: float = 0.0
var _target_progress: float = 0.0

var _root: Control = null
var _accent_bar: ColorRect = null
var _spinner_lbl: Label = null
var _stage_kicker: Label = null
var _stage_title: Label = null
var _stage_subtitle: Label = null
var _progress_bar: ProgressBar = null
var _progress_fill: StyleBoxFlat = null
var _status_lbl: Label = null
var _pct_lbl: Label = null
var _tip_lbl: Label = null


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_root.visible = false
	_root.modulate.a = 0.0


func _process(delta: float) -> void:
	if not _root.visible:
		return
	var dt: float = minf(delta, 0.05)
	_spinner_angle = fposmod(_spinner_angle + dt * 5.2, TAU)
	if _spinner_lbl != null:
		var dots: int = int(floor(_spinner_angle * 1.4)) % 4
		_spinner_lbl.text = "◈" + ".".repeat(dots)
	_display_progress = lerpf(_display_progress, _target_progress, clampf(dt * 9.0, 0.0, 1.0))
	if _progress_bar != null:
		_progress_bar.value = _display_progress
	if _pct_lbl != null:
		_pct_lbl.text = "%d%%" % int(round(_display_progress))


func is_loading() -> bool:
	return _is_loading


## Carga una escena/stage de forma ordenada, pre-calienta modelos 3D, shaders y física detrás de la cortina,
## y solo revela el juego cuando todo está 100% fluido.
func load_scene(
	scene_path: String,
	stage_title: String = "CARGANDO ESCENARIO",
	stage_subtitle: String = "Preparando entorno, combatientes y efectos...",
	accent_color: Color = Color(0.18, 0.94, 0.52, 1.0),
	capture_mouse_on_finish: bool = true
) -> void:
	if _is_loading or scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return
	_is_loading = true

	var tree: SceneTree = get_tree()
	if tree == null:
		_is_loading = false
		return

	tree.paused = false
	Engine.time_scale = 1.0
	if CombatDirector != null:
		CombatDirector.reset_encounter()

	_apply_theme(accent_color, stage_title, stage_subtitle)
	_display_progress = 0.0
	_target_progress = 6.0
	_set_status("Inicializando transición...", 6.0)
	_root.visible = true
	_root.modulate.a = 0.0

	var fade_in: Tween = create_tween()
	fade_in.tween_property(_root, "modulate:a", 1.0, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await fade_in.finished
	await _wait_frames(2)

	# 1. Pre-cargar shaders, modelos 3D y escenas base paso a paso (sin congelar la barra ni el navegador)
	var is_stage: bool = not scene_path.contains("MainMenu")
	if is_stage:
		var total_pre: int = PRELOAD_RESOURCES.size()
		for i: int in range(total_pre):
			var res_path: String = PRELOAD_RESOURCES[i]
			var frac: float = float(i + 1) / float(maxi(1, total_pre))
			if res_path.ends_with(".gdshader"):
				_set_status("Precargando shaders y efectos visuales...", lerpf(10.0, 38.0, frac))
			elif res_path.ends_with(".glb"):
				_set_status("Cargando modelos 3D y esqueletos...", lerpf(10.0, 38.0, frac))
			else:
				_set_status("Preparando combatientes y físicas...", lerpf(10.0, 38.0, frac))
			await _wait_frames(1)
			if ResourceLoader.exists(res_path):
				var loaded_res: Resource = ResourceLoader.load(res_path)
				if loaded_res != null and not _preloaded_cache.has(loaded_res):
					_preloaded_cache.append(loaded_res)

	# 2. Cargar el mapa/escena principal (hilo en escritorio o paso controlado en Web)
	_set_status("Cargando mapa e iluminación del escenario...", 46.0)
	await _wait_frames(2)

	var packed: PackedScene = null
	var use_threaded: bool = not OS.has_feature("web")
	if use_threaded:
		var err: Error = ResourceLoader.load_threaded_request(scene_path)
		if err == OK:
			var prog_arr: Array = []
			while true:
				var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(scene_path, prog_arr)
				var p_val: float = float(prog_arr[0]) if not prog_arr.is_empty() else 0.5
				_set_status("Cargando mapa e iluminación del escenario...", lerpf(46.0, 74.0, clampf(p_val, 0.0, 1.0)))
				if st == ResourceLoader.THREAD_LOAD_LOADED:
					var res_t: Resource = ResourceLoader.load_threaded_get(scene_path)
					if res_t is PackedScene:
						packed = res_t as PackedScene
					break
				elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
					break
				await _wait_frames(1)

	if packed == null:
		var sync_res: Resource = ResourceLoader.load(scene_path)
		if sync_res is PackedScene:
			packed = sync_res as PackedScene
		_set_status("Mapa cargado, ensamblando escena...", 74.0)
		await _wait_frames(2)

	if packed == null:
		_set_status("Error al cargar escena.", 100.0)
		await _wait_frames(15)
		_root.visible = false
		_is_loading = false
		return

	# 3. Instanciar y cambiar la escena MIENTRAS la pantalla de carga cubre la pantalla
	_set_status("Construyendo entorno, luces y enemigos...", 80.0)
	await _wait_frames(2)
	var change_err: Error = tree.change_scene_to_packed(packed)
	if change_err != OK:
		tree.change_scene_to_file(scene_path)
	await _wait_frames(3)
	# La escena anterior pudo pausar mientras se cargaba esta (el tutorial congela el tiempo)
	tree.paused = false
	Engine.time_scale = 1.0

	# 4. Calentamiento GPU/Shaders/Física (compila shaders WebGL2/Vulkan y estabiliza FPS antes de abrir)
	if is_stage:
		_set_status("Compilando shaders y comprobando rendimiento...", 88.0)
		var cur_scene: Node = tree.current_scene
		if cur_scene != null:
			CombatComponent._ensure_impact_fx_pool(cur_scene)
			await _warm_up_enemy_models(cur_scene)
		var hud: CombatHUD = _find_combat_hud(cur_scene)
		if hud != null:
			# Forzar compilación del shader de blur/latido detrás de la cortina durante 2 frames
			hud.trigger_impact_vision_blur(0.02, 0.001, 0.02)
		for warm_i: int in range(14):
			_set_status("Compilando shaders y comprobando rendimiento...", lerpf(88.0, 98.0, float(warm_i + 1) / 14.0))
			await _wait_frames(1)
	else:
		_set_status("Preparando menú...", 96.0)
		await _wait_frames(4)

	_set_status("¡Listo!", 100.0)
	_display_progress = 100.0
	if _progress_bar != null:
		_progress_bar.value = 100.0
	if _pct_lbl != null:
		_pct_lbl.text = "100%"
	await _wait_frames(3)

	if capture_mouse_on_finish and is_stage:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif not is_stage:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# 5. Desvanecer suavemente la pantalla de carga al juego ya 100% estable
	var fade_out: Tween = create_tween()
	fade_out.tween_property(_root, "modulate:a", 0.0, 0.34).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await fade_out.finished
	_root.visible = false
	_is_loading = false


## Monta una vez cada modelo de rival que usa el escenario, delante de la cámara y tras la cortina: hornea su malla y
## compila sus shaders aquí, y no en plena pelea al entrar la primera oleada.
func _warm_up_enemy_models(scene: Node) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var managers: Array[Node] = scene.find_children("*", "StageFlowManager", true, false)
	if cam == null or managers.is_empty():
		return
	var config_text: String = FileAccess.get_file_as_string((managers[0] as StageFlowManager).stage_config_path)
	var models: Array[PackedScene] = []
	for path: String in PRELOAD_RESOURCES:
		if not config_text.contains(path):
			continue
		var stats: CharacterStatsResource = load(path) as CharacterStatsResource
		if stats == null:
			continue
		for model: PackedScene in stats.model_scenes:
			if model != null and not models.has(model):
				models.append(model)
	for model: PackedScene in models:
		var holder: Node3D = Node3D.new()
		var driver: HumanoidSkeletonDriver = HumanoidSkeletonDriver.new()
		var rig: ProceduralStickmanAnimator = ProceduralStickmanAnimator.new()
		rig.name = "StickmanAnimator"
		holder.add_child(rig)
		driver.model_scene = model
		holder.add_child(driver)
		scene.add_child(holder)
		holder.global_position = cam.global_position - cam.global_transform.basis.z * 3.0 + Vector3.DOWN
		await _wait_frames(2)
		if is_instance_valid(holder):
			holder.queue_free()
		if not is_instance_valid(scene) or not is_instance_valid(cam):
			return


func _wait_frames(count: int) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	for _i: int in range(maxi(1, count)):
		await tree.process_frame


func _find_combat_hud(root_node: Node) -> CombatHUD:
	if root_node == null:
		return null
	if root_node is CombatHUD:
		return root_node as CombatHUD
	for child: Node in root_node.get_children():
		var found: CombatHUD = _find_combat_hud(child)
		if found != null:
			return found
	return null


func _set_status(text_val: String, progress_pct: float) -> void:
	if _status_lbl != null:
		_status_lbl.text = text_val
	_target_progress = clampf(progress_pct, 0.0, 100.0)


func _apply_theme(accent: Color, title_txt: String, sub_txt: String) -> void:
	if _accent_bar != null:
		_accent_bar.color = accent
	if _progress_fill != null:
		_progress_fill.bg_color = accent
	if _stage_kicker != null:
		_stage_kicker.modulate = accent.lightened(0.25)
	if _stage_title != null:
		_stage_title.text = title_txt.to_upper()
	if _stage_subtitle != null:
		_stage_subtitle.text = sub_txt
	if _tip_lbl != null and not COMBAT_TIPS.is_empty():
		_tip_lbl.text = "CONSEJO: " + COMBAT_TIPS[randi() % COMBAT_TIPS.size()]


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "LoadingScreenRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.025, 0.032, 0.048, 1.0)
	_root.add_child(bg)

	_accent_bar = ColorRect.new()
	_accent_bar.anchor_right = 1.0
	_accent_bar.offset_bottom = 3.0
	_accent_bar.color = Color(0.18, 0.94, 0.52, 1.0)
	_root.add_child(_accent_bar)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var card: PanelContainer = PanelContainer.new()
	card.custom_minimum_size = Vector2(540, 230)
	var card_sb: StyleBoxFlat = StyleBoxFlat.new()
	card_sb.bg_color = Color(0.055, 0.072, 0.102, 0.94)
	card_sb.border_color = Color(0.35, 0.48, 0.58, 0.35)
	card_sb.border_width_left = 1
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.corner_radius_top_left = 8
	card_sb.corner_radius_top_right = 8
	card_sb.corner_radius_bottom_left = 8
	card_sb.corner_radius_bottom_right = 8
	card_sb.content_margin_left = 32
	card_sb.content_margin_right = 32
	card_sb.content_margin_top = 26
	card_sb.content_margin_bottom = 26
	card.add_theme_stylebox_override("panel", card_sb)
	center.add_child(card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var top_row: HBoxContainer = HBoxContainer.new()
	vbox.add_child(top_row)

	_stage_kicker = Label.new()
	_stage_kicker.text = "PREPARANDO OPERACIÓN"
	_stage_kicker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_kicker.add_theme_font_size_override("font_size", 11)
	top_row.add_child(_stage_kicker)

	_spinner_lbl = Label.new()
	_spinner_lbl.text = "◈"
	_spinner_lbl.add_theme_font_size_override("font_size", 13)
	_spinner_lbl.modulate = Color(0.75, 0.90, 0.96, 0.9)
	top_row.add_child(_spinner_lbl)

	_stage_title = Label.new()
	_stage_title.text = "CARGANDO"
	_stage_title.add_theme_font_size_override("font_size", 28)
	_stage_title.modulate = Color(0.96, 0.98, 1.0, 1.0)
	vbox.add_child(_stage_title)

	_stage_subtitle = Label.new()
	_stage_subtitle.text = "Cargando mapa, personajes 3D y efectos..."
	_stage_subtitle.add_theme_font_size_override("font_size", 13)
	_stage_subtitle.modulate = Color(0.72, 0.80, 0.88, 0.86)
	_stage_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_stage_subtitle)

	_progress_bar = ProgressBar.new()
	_progress_bar.min_value = 0.0
	_progress_bar.max_value = 100.0
	_progress_bar.value = 0.0
	_progress_bar.show_percentage = false
	_progress_bar.custom_minimum_size = Vector2(0, 8)
	var bg_bar: StyleBoxFlat = StyleBoxFlat.new()
	bg_bar.bg_color = Color(1.0, 1.0, 1.0, 0.10)
	bg_bar.corner_radius_top_left = 4
	bg_bar.corner_radius_top_right = 4
	bg_bar.corner_radius_bottom_left = 4
	bg_bar.corner_radius_bottom_right = 4
	_progress_fill = StyleBoxFlat.new()
	_progress_fill.bg_color = Color(0.18, 0.94, 0.52, 1.0)
	_progress_fill.corner_radius_top_left = 4
	_progress_fill.corner_radius_top_right = 4
	_progress_fill.corner_radius_bottom_left = 4
	_progress_fill.corner_radius_bottom_right = 4
	_progress_bar.add_theme_stylebox_override("background", bg_bar)
	_progress_bar.add_theme_stylebox_override("fill", _progress_fill)
	vbox.add_child(_progress_bar)

	var stat_row: HBoxContainer = HBoxContainer.new()
	vbox.add_child(stat_row)

	_status_lbl = Label.new()
	_status_lbl.text = "Inicializando..."
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.modulate = Color(0.78, 0.86, 0.94, 0.92)
	stat_row.add_child(_status_lbl)

	_pct_lbl = Label.new()
	_pct_lbl.text = "0%"
	_pct_lbl.add_theme_font_size_override("font_size", 12)
	_pct_lbl.modulate = Color(0.92, 0.96, 1.0, 0.96)
	stat_row.add_child(_pct_lbl)

	var sep: HSeparator = HSeparator.new()
	sep.modulate = Color(1.0, 1.0, 1.0, 0.15)
	vbox.add_child(sep)

	_tip_lbl = Label.new()
	_tip_lbl.text = COMBAT_TIPS[0]
	_tip_lbl.add_theme_font_size_override("font_size", 12)
	_tip_lbl.modulate = Color(0.66, 0.76, 0.84, 0.84)
	_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_tip_lbl)
