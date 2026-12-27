extends CanvasLayer
## Gestor global de Configuración (Volumen General, Brillo y Calidad Gráfica) con guardado persistente (`user://settings.cfg`).
## En navegador WebGL2 activa automáticamente el perfil `RENDIMIENTO` para mantener FPS altos sin tirones.

signal settings_closed()
signal graphics_quality_changed(quality: int)

const SETTINGS_PATH: String = "user://settings.cfg"

## 0 = RENDIMIENTO (WebGL2 rápido por defecto), 1 = EQUILIBRADO, 2 = ALTO (Escritorio Forward+)
const QUALITY_PERFORMANCE: int = 0
const QUALITY_BALANCED: int = 1
const QUALITY_HIGH: int = 2

var master_volume: float = 1.0 # 0.0 .. 1.0
var brightness: float = 1.0    # 0.50 .. 1.75
var graphics_quality: int = QUALITY_HIGH

var _is_open: bool = false
var _last_scene_id: int = 0
var _world_env_base_props: Dictionary = {}
var _light_base_props: Dictionary = {}
var runtime_material_cache: Dictionary = {}
var impact_fx_meshes: Dictionary = {}

var _overlay: Control = null
var _vol_slider: HSlider = null
var _vol_pct_lbl: Label = null
var _bright_slider: HSlider = null
var _bright_pct_lbl: Label = null
var _quality_buttons: Array[Button] = []
var _quality_hint_lbl: Label = null
var _dim_fallback: ColorRect = null


func _ready() -> void:
	layer = 105
	process_mode = Node.PROCESS_MODE_ALWAYS
	graphics_quality = QUALITY_PERFORMANCE if OS.has_feature("web") else QUALITY_HIGH
	_load_settings()
	_apply_launcher_cli_args()
	_build_ui()
	_overlay.visible = false
	_apply_audio_settings()
	_apply_scene_video_settings.call_deferred()


func _apply_launcher_cli_args() -> void:
	if OS.has_feature("web"):
		return
	var user_args: PackedStringArray = OS.get_cmdline_user_args()
	if user_args.is_empty():
		return
	var quality_changed: bool = false
	var target_res: Vector2i = Vector2i.ZERO
	var target_mode: String = ""
	for raw_arg: String in user_args:
		var arg: String = raw_arg.strip_edges()
		if arg.begins_with("--quality="):
			var q_str: String = arg.substr("--quality=".length()).strip_edges().to_lower()
			var q_val: int = graphics_quality
			if q_str == "0" or q_str == "performance" or q_str == "rendimiento" or q_str == "low":
				q_val = QUALITY_PERFORMANCE
			elif q_str == "1" or q_str == "balanced" or q_str == "equilibrado" or q_str == "medium":
				q_val = QUALITY_BALANCED
			elif q_str == "2" or q_str == "high" or q_str == "alto":
				q_val = QUALITY_HIGH
			graphics_quality = clampi(q_val, QUALITY_PERFORMANCE, QUALITY_HIGH)
			quality_changed = true
		elif arg.begins_with("--resolution="):
			var res_parts: PackedStringArray = arg.substr("--resolution=".length()).to_lower().split("x")
			if res_parts.size() == 2:
				var rw: int = int(res_parts[0])
				var rh: int = int(res_parts[1])
				if rw >= 640 and rh >= 360:
					target_res = Vector2i(rw, rh)
		elif arg.begins_with("--window-mode="):
			target_mode = arg.substr("--window-mode=".length()).strip_edges().to_lower()
	if quality_changed:
		_save_settings()
	if target_mode == "fullscreen":
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif target_mode == "borderless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		var scr_idx: int = DisplayServer.window_get_current_screen()
		var scr_pos: Vector2i = DisplayServer.screen_get_position(scr_idx)
		var scr_sz: Vector2i = DisplayServer.screen_get_size(scr_idx)
		DisplayServer.window_set_size(scr_sz)
		DisplayServer.window_set_position(scr_pos)
	elif target_mode == "windowed":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		if target_res != Vector2i.ZERO:
			DisplayServer.window_set_size(target_res)
			var scr_idx2: int = DisplayServer.window_get_current_screen()
			var scr_pos2: Vector2i = DisplayServer.screen_get_position(scr_idx2)
			var scr_sz2: Vector2i = DisplayServer.screen_get_size(scr_idx2)
			DisplayServer.window_set_position(scr_pos2 + (scr_sz2 - target_res) / 2)
	elif target_res != Vector2i.ZERO and DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_WINDOWED:
		DisplayServer.window_set_size(target_res)


func _exit_tree() -> void:
	runtime_material_cache.clear()
	impact_fx_meshes.clear()
	_world_env_base_props.clear()
	_light_base_props.clear()


func _process(_delta: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var sid: int = tree.current_scene.get_instance_id()
	if sid != _last_scene_id:
		_last_scene_id = sid
		# El escenario ya pudo aplicar la calidad en su _ready: borrar sus valores originales haría
		# pasar por originales los recortados y Alta no recuperaría resplandor ni sombras
		for props: Dictionary in [_world_env_base_props, _light_base_props]:
			for id: int in props.keys():
				if not is_instance_id_valid(id):
					props.erase(id)
		_apply_scene_video_settings.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if _is_open and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close_settings()


func is_open() -> bool:
	return _is_open


func is_low_perf_mode() -> bool:
	return graphics_quality == QUALITY_PERFORMANCE


func is_reduced_effects_mode() -> bool:
	return graphics_quality <= QUALITY_BALANCED


func open_settings() -> void:
	_is_open = true
	_sync_controls()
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
	_sync_controls()
	_save_settings()


func set_brightness(val: float) -> void:
	brightness = clampf(val, 0.50, 1.75)
	_apply_scene_video_settings()
	_sync_controls()
	_save_settings()


func set_graphics_quality(q: int) -> void:
	var clamped: int = clampi(q, QUALITY_PERFORMANCE, QUALITY_HIGH)
	if clamped == graphics_quality:
		_sync_controls()
		return
	graphics_quality = clamped
	_apply_scene_video_settings()
	_sync_controls()
	_save_settings()
	graphics_quality_changed.emit(graphics_quality)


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


## Cambia la exposición de partida de un escenario respetando el brillo elegido por el jugador
func set_scene_exposure(world_env: WorldEnvironment, exposure: float) -> void:
	var eid: int = world_env.get_instance_id()
	if _world_env_base_props.has(eid):
		_world_env_base_props[eid]["exposure"] = exposure
		exposure = clampf(exposure * brightness, 0.35, 3.2)
	world_env.environment.tonemap_exposure = exposure


func _apply_scene_video_settings() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		if graphics_quality == QUALITY_PERFORMANCE:
			vp.mesh_lod_threshold = 3.2
			vp.scaling_3d_scale = 0.78 if OS.has_feature("web") else 0.85
		elif graphics_quality == QUALITY_BALANCED:
			vp.mesh_lod_threshold = 1.8
			vp.scaling_3d_scale = 0.90 if OS.has_feature("web") else 1.0
		else:
			vp.mesh_lod_threshold = 1.0
			vp.scaling_3d_scale = 1.0

	var tree: SceneTree = get_tree()
	var found_world_env: bool = false
	if tree != null and tree.current_scene != null:
		var envs: Array[WorldEnvironment] = []
		var lights: Array[Light3D] = []
		var probes: Array[ReflectionProbe] = []
		_collect_scene_visual_nodes(tree.current_scene, envs, lights, probes)

		var real_fog: bool = false
		var needs_bright_adj: bool = absf(brightness - 1.0) > 0.02
		for we: WorldEnvironment in envs:
			if we.environment == null:
				continue
			found_world_env = true
			var env: Environment = we.environment
			var eid: int = we.get_instance_id()
			if not _world_env_base_props.has(eid):
				_world_env_base_props[eid] = {
					"exposure": env.tonemap_exposure,
					"glow": env.glow_enabled,
					"ssr": env.ssr_enabled,
					"ssao": env.ssao_enabled,
					"vol_fog": env.volumetric_fog_enabled,
				}
			var base_d: Dictionary = _world_env_base_props[eid] as Dictionary
			var base_exp: float = float(base_d.get("exposure", 1.0))

			env.tonemap_exposure = clampf(base_exp * brightness, 0.35, 3.2)
			# En WebGL2 activar adjustment_enabled añade un pase de post-procesado completo; solo encender si cambia brillo
			env.adjustment_enabled = needs_bright_adj
			if needs_bright_adj:
				env.adjustment_brightness = clampf(lerpf(0.68, 1.48, (brightness - 0.50) / 1.25), 0.55, 1.65)

			if graphics_quality == QUALITY_PERFORMANCE:
				env.glow_enabled = false
				env.ssr_enabled = false
				env.ssao_enabled = false
				env.volumetric_fog_enabled = false
			elif graphics_quality == QUALITY_BALANCED:
				env.glow_enabled = false
				env.ssr_enabled = false
				env.ssao_enabled = bool(base_d.get("ssao", false)) and not OS.has_feature("web")
				env.volumetric_fog_enabled = false
			else:
				env.glow_enabled = bool(base_d.get("glow", true))
				env.ssr_enabled = bool(base_d.get("ssr", false))
				env.ssao_enabled = bool(base_d.get("ssao", false))
				env.volumetric_fog_enabled = bool(base_d.get("vol_fog", false))
			real_fog = real_fog or (env.volumetric_fog_enabled and RenderingServer.get_current_rendering_method() == "forward_plus")

		# Los haces falsos solo se ven donde no hay niebla que las farolas puedan iluminar
		for cone: Node in tree.get_nodes_in_group(&"fake_light_cone"):
			(cone as Node3D).visible = not real_fog
		for beam: Node in tree.get_nodes_in_group(&"fog_beam"):
			(beam as Node3D).visible = real_fog

		# En lugar de apagar sombras fijas en pisos superiores, usamos `distance_fade_shadow` para que
		# SOLO las 2-3 luces más cercanas al jugador rendericen shadow maps en cualquier piso o zona.
		for lt: Light3D in lights:
			var lid: int = lt.get_instance_id()
			if not _light_base_props.has(lid):
				var entry: Dictionary = {
					"shadow": lt.shadow_enabled,
					"dist_fade": lt.distance_fade_enabled,
					"dist_begin": lt.distance_fade_begin,
					"dist_shadow": lt.distance_fade_shadow,
					"dist_length": lt.distance_fade_length,
					"size": lt.light_size,
				}
				if lt is DirectionalLight3D:
					var dl_init: DirectionalLight3D = lt as DirectionalLight3D
					entry["dir_mode"] = dl_init.directional_shadow_mode
					entry["dir_dist"] = dl_init.directional_shadow_max_distance
				_light_base_props[lid] = entry

			var lbase: Dictionary = _light_base_props[lid] as Dictionary
			var orig_shadow: bool = bool(lbase.get("shadow", false))
			# La penumbra variable es la sombra más cara: solo en calidad Alta (en direccionales es light_angular_distance)
			lt.light_size = float(lbase["size"]) if graphics_quality == QUALITY_HIGH else 0.0

			if lt is DirectionalLight3D:
				var dl: DirectionalLight3D = lt as DirectionalLight3D
				dl.shadow_enabled = orig_shadow
				if graphics_quality == QUALITY_PERFORMANCE:
					dl.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
					dl.directional_shadow_max_distance = 28.0
				elif graphics_quality == QUALITY_BALANCED:
					dl.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
					dl.directional_shadow_max_distance = 42.0
				else:
					dl.directional_shadow_mode = int(lbase.get("dir_mode", DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)) as DirectionalLight3D.ShadowMode
					dl.directional_shadow_max_distance = float(lbase.get("dir_dist", 60.0))
			else:
				lt.shadow_enabled = orig_shadow
				if graphics_quality == QUALITY_PERFORMANCE:
					lt.distance_fade_enabled = true
					lt.distance_fade_begin = 15.0
					lt.distance_fade_shadow = 10.5
					lt.distance_fade_length = 6.0
				elif graphics_quality == QUALITY_BALANCED:
					lt.distance_fade_enabled = true
					lt.distance_fade_begin = 24.0
					lt.distance_fade_shadow = 15.0
					lt.distance_fade_length = 6.5
				else:
					lt.distance_fade_enabled = bool(lbase.get("dist_fade", false))
					lt.distance_fade_begin = float(lbase.get("dist_begin", 36.0))
					lt.distance_fade_shadow = float(lbase.get("dist_shadow", 22.0))
					lt.distance_fade_length = float(lbase.get("dist_length", 8.0))

		for pr: ReflectionProbe in probes:
			pr.visible = (graphics_quality == QUALITY_HIGH)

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


func _collect_scene_visual_nodes(
	node: Node,
	out_envs: Array[WorldEnvironment],
	out_lights: Array[Light3D],
	out_probes: Array[ReflectionProbe]
) -> void:
	if node is WorldEnvironment:
		out_envs.append(node as WorldEnvironment)
	elif node is Light3D:
		out_lights.append(node as Light3D)
	elif node is ReflectionProbe:
		out_probes.append(node as ReflectionProbe)
	for child: Node in node.get_children():
		_collect_scene_visual_nodes(child, out_envs, out_lights, out_probes)


func _load_settings() -> void:
	var default_q: int = QUALITY_PERFORMANCE if OS.has_feature("web") else QUALITY_HIGH
	var cfg: ConfigFile = ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		master_volume = clampf(float(cfg.get_value("audio", "master_volume", 1.0)), 0.0, 1.0)
		brightness = clampf(float(cfg.get_value("video", "brightness", 1.0)), 0.50, 1.75)
		graphics_quality = clampi(int(cfg.get_value("video", "graphics_quality", default_q)), QUALITY_PERFORMANCE, QUALITY_HIGH)


func _save_settings() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("video", "brightness", brightness)
	cfg.set_value("video", "graphics_quality", graphics_quality)
	cfg.save(SETTINGS_PATH)


func _sync_controls() -> void:
	if _vol_slider != null:
		_vol_slider.set_value_no_signal(master_volume * 100.0)
	if _vol_pct_lbl != null:
		_vol_pct_lbl.text = "%d%%" % int(round(master_volume * 100.0))
	if _bright_slider != null:
		_bright_slider.set_value_no_signal(brightness * 100.0)
	if _bright_pct_lbl != null:
		_bright_pct_lbl.text = "%d%%" % int(round(brightness * 100.0))
	for i: int in range(_quality_buttons.size()):
		var btn: Button = _quality_buttons[i]
		var selected: bool = (i == graphics_quality)
		btn.modulate = Color(1.0, 1.0, 1.0, 1.0) if selected else Color(0.68, 0.74, 0.80, 0.78)
		var sb: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			sb.bg_color = Color(0.12, 0.36, 0.44, 0.96) if selected else Color(0.08, 0.11, 0.16, 0.88)
			sb.border_color = Color(0.32, 0.90, 0.96, 0.95) if selected else Color(0.36, 0.46, 0.56, 0.38)
	if _quality_hint_lbl != null:
		match graphics_quality:
			QUALITY_PERFORMANCE:
				_quality_hint_lbl.text = "Máxima fluidez: sombras ligeras, menos resolución y sin efectos de pantalla."
			QUALITY_BALANCED:
				_quality_hint_lbl.text = "Resolución completa y oclusión ambiental, sin reflejos en charcos ni niebla."
			_:
				_quality_hint_lbl.text = "Todos los efectos: reflejos en charcos, niebla iluminada, resplandor y penumbra."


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
	panel.custom_minimum_size = Vector2(460, 0)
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
		_apply_scene_video_settings()
		if _bright_pct_lbl != null:
			_bright_pct_lbl.text = "%d%%" % int(round(v))
	)
	bright_group.add_child(_bright_slider)

	# 3. CALIDAD GRÁFICA (RENDIMIENTO / EQUILIBRADO / ALTO)
	var qual_group: VBoxContainer = VBoxContainer.new()
	qual_group.add_theme_constant_override("separation", 6)
	vbox.add_child(qual_group)

	var qual_lbl: Label = Label.new()
	qual_lbl.text = "CALIDAD GRÁFICA"
	qual_lbl.add_theme_font_size_override("font_size", 13)
	qual_lbl.modulate = Color(0.86, 0.92, 0.96, 0.95)
	qual_group.add_child(qual_lbl)

	var qual_row: HBoxContainer = HBoxContainer.new()
	qual_row.add_theme_constant_override("separation", 8)
	qual_group.add_child(qual_row)

	_quality_buttons.clear()
	var labels: Array[String] = ["RENDIMIENTO", "EQUILIBRADO", "ALTO"]
	for idx: int in range(labels.size()):
		var q_btn: Button = _make_btn(labels[idx], Color(0.08, 0.11, 0.16, 0.88), Color(0.36, 0.46, 0.56, 0.38))
		q_btn.custom_minimum_size = Vector2(0, 36)
		q_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var target_q: int = idx
		q_btn.pressed.connect(func() -> void:
			set_graphics_quality(target_q)
		)
		qual_row.add_child(q_btn)
		_quality_buttons.append(q_btn)

	_quality_hint_lbl = Label.new()
	_quality_hint_lbl.add_theme_font_size_override("font_size", 11)
	_quality_hint_lbl.modulate = Color(0.64, 0.76, 0.84, 0.84)
	_quality_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	qual_group.add_child(_quality_hint_lbl)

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
		set_graphics_quality(QUALITY_PERFORMANCE if OS.has_feature("web") else QUALITY_HIGH)
	)
	btn_row.add_child(reset_btn)

	var close_btn: Button = _make_btn("GUARDAR Y CERRAR", Color(0.12, 0.42, 0.30, 0.94), Color(0.28, 0.92, 0.60, 0.85))
	close_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close_btn.pressed.connect(close_settings)
	btn_row.add_child(close_btn)

	_sync_controls()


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
