class_name BootLoadingScreen
extends Control
## Pantalla de arranque y carga oficial de THE LAST MAN STANDING.
## Reemplaza el splash de Godot mostrando únicamente el logo oficial neón y progreso limpio antes del Menú Principal.

const NEXT_SCENE_PATH: String = "res://scenes/ui/MainMenu.tscn"
const LOGO_TEX_PATH: String = "res://assets/ui/logo_official.png"
const MIN_DISPLAY_SEC: float = 1.35

var _elapsed: float = 0.0
var _display_progress: float = 0.0
var _load_started: bool = false
var _transitioning: bool = false
var _logo_rect: TextureRect = null
var _bar_fill: ColorRect = null
var _bar_bg: Control = null
var _status_lbl: Label = null
var _pct_lbl: Label = null
var _fade_rect: ColorRect = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	_begin_threaded_load()


func _build_ui() -> void:
	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.012, 0.016, 0.022, 1.0)
	add_child(bg)

	# Resplandor radial verde esmeralda muy sutil detrás del logo
	var glow_rect: TextureRect = TextureRect.new()
	glow_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	glow_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow_rect.stretch_mode = TextureRect.STRETCH_SCALE
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(0.05, 0.36, 0.19, 0.24),
		Color(0.02, 0.12, 0.08, 0.08),
		Color(0.0, 0.0, 0.0, 0.0),
	])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.5, 0.44)
	gtex.fill_to = Vector2(0.95, 0.44)
	gtex.width = 256
	gtex.height = 256
	glow_rect.texture = gtex
	add_child(glow_rect)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(640.0, 420.0)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 22)
	center.add_child(vbox)

	# Logo oficial THE LAST MAN STANDING
	_logo_rect = TextureRect.new()
	_logo_rect.custom_minimum_size = Vector2(580.0, 300.0)
	_logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var logo_tex: Texture2D = load(LOGO_TEX_PATH) as Texture2D
	if logo_tex != null:
		_logo_rect.texture = logo_tex
	_logo_rect.modulate = Color(1.0, 1.0, 1.0, 0.0)
	vbox.add_child(_logo_rect)

	# Contenedor compacto de barra de carga
	var bar_box: VBoxContainer = VBoxContainer.new()
	bar_box.custom_minimum_size = Vector2(460.0, 46.0)
	bar_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar_box.add_theme_constant_override("separation", 8)
	vbox.add_child(bar_box)

	var bar_panel: PanelContainer = PanelContainer.new()
	bar_panel.custom_minimum_size = Vector2(460.0, 8.0)
	var bg_sb: StyleBoxFlat = StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.06, 0.09, 0.11, 0.95)
	bg_sb.border_color = Color(0.10, 0.36, 0.22, 0.70)
	bg_sb.set_border_width_all(1)
	bg_sb.set_corner_radius_all(4)
	bar_panel.add_theme_stylebox_override("panel", bg_sb)
	bar_box.add_child(bar_panel)

	_bar_bg = Control.new()
	_bar_bg.custom_minimum_size = Vector2(458.0, 6.0)
	_bar_bg.clip_contents = true
	bar_panel.add_child(_bar_bg)

	_bar_fill = ColorRect.new()
	_bar_fill.color = Color(0.14, 0.95, 0.50, 1.0)
	_bar_fill.position = Vector2.ZERO
	_bar_fill.size = Vector2(12.0, 6.0)
	_bar_bg.add_child(_bar_fill)

	var status_row: HBoxContainer = HBoxContainer.new()
	bar_box.add_child(status_row)

	_status_lbl = Label.new()
	_status_lbl.text = "CARGANDO MOTOR DE COMBATE..."
	_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_lbl.add_theme_font_size_override("font_size", 12)
	_status_lbl.add_theme_color_override("font_color", Color(0.66, 0.78, 0.73, 0.92))
	status_row.add_child(_status_lbl)

	_pct_lbl = Label.new()
	_pct_lbl.text = "0%"
	_pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pct_lbl.add_theme_font_size_override("font_size", 12)
	_pct_lbl.add_theme_color_override("font_color", Color(0.24, 0.94, 0.54, 0.96))
	status_row.add_child(_pct_lbl)

	# Cortina de fade para entrada y salida cinematográfica
	_fade_rect = ColorRect.new()
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.color = Color(0.01, 0.014, 0.018, 0.0)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fade_rect)


func _begin_threaded_load() -> void:
	var err: Error = ResourceLoader.load_threaded_request(NEXT_SCENE_PATH)
	_load_started = (err == OK)


func _process(delta: float) -> void:
	_elapsed += delta

	# Fade-in rápido + respiración sutil del logo neón
	if _logo_rect != null:
		var logo_alpha: float = clampf(_elapsed / 0.35, 0.0, 1.0)
		var pulse: float = 0.96 + 0.04 * sin(_elapsed * 3.8)
		_logo_rect.modulate = Color(pulse, 1.0, pulse, logo_alpha)

	var target_p: float = clampf(_elapsed / MIN_DISPLAY_SEC, 0.0, 0.92)
	var ready_to_enter: bool = false

	if _load_started:
		var prog_arr: Array = []
		var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(NEXT_SCENE_PATH, prog_arr)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS and prog_arr.size() > 0:
			target_p = minf(target_p, clampf(float(prog_arr[0]), 0.12, 0.95))
		elif st == ResourceLoader.THREAD_LOAD_LOADED:
			if _elapsed >= MIN_DISPLAY_SEC:
				target_p = 1.0
				ready_to_enter = true
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			if _elapsed >= MIN_DISPLAY_SEC:
				target_p = 1.0
				ready_to_enter = true
	else:
		if _elapsed >= MIN_DISPLAY_SEC:
			target_p = 1.0
			ready_to_enter = true

	_display_progress = lerpf(_display_progress, target_p, minf(1.0, delta * 9.0))
	if ready_to_enter:
		_display_progress = move_toward(_display_progress, 1.0, delta * 3.5)

	_update_progress_visuals(_display_progress)

	if ready_to_enter and not _transitioning and _display_progress >= 0.985:
		_transition_to_main_menu()


func _update_progress_visuals(p: float) -> void:
	var clamped: float = clampf(p, 0.0, 1.0)
	if _bar_fill != null and _bar_bg != null:
		var full_w: float = maxf(458.0, _bar_bg.size.x)
		_bar_fill.size.x = maxf(8.0, full_w * clamped)
	if _pct_lbl != null:
		_pct_lbl.text = "%d%%" % int(round(clamped * 100.0))
	if _status_lbl != null:
		if clamped < 0.35:
			_status_lbl.text = "INICIALIZANDO MOTOR DE COMBATE..."
		elif clamped < 0.72:
			_status_lbl.text = "CARGANDO ESCENARIOS Y SHADERS..."
		elif clamped < 0.98:
			_status_lbl.text = "PREPARANDO MENÚ PRINCIPAL..."
		else:
			_status_lbl.text = "LISTO"


func _transition_to_main_menu() -> void:
	_transitioning = true
	var tween: Tween = create_tween()
	tween.tween_property(_fade_rect, "color:a", 1.0, 0.24)
	tween.finished.connect(_finish_scene_change)


func _finish_scene_change() -> void:
	if _load_started:
		var packed: PackedScene = ResourceLoader.load_threaded_get(NEXT_SCENE_PATH) as PackedScene
		if packed != null:
			get_tree().change_scene_to_packed(packed)
			return
	get_tree().change_scene_to_file(NEXT_SCENE_PATH)
