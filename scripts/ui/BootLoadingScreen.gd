class_name BootLoadingScreen
extends Control
## Pantalla de arranque de THE LAST MAN STANDING: el letrero de neón 3D del menú en primer plano, encendiéndose,
## fallando y soltando chispas mientras se carga el menú principal.
## El splash del motor (`boot_splash.png`) es una captura de esta misma escena con el neón apagado: al arrancar solo
## parece que se enciende. Si cambia el encuadre, la pared o la luz, hay que volver a capturarlo.

const NEXT_SCENE_PATH: String = "res://scenes/ui/MainMenu.tscn"
const MIN_DISPLAY_SEC: float = 2.4
const BACK_COLOR: Color = Color(0.012, 0.016, 0.022, 1.0)
const SPARK_EMITTERS: int = 8
const HUM_VOLUME_DB: float = -14.0

var _elapsed: float = 0.0
var _display_progress: float = 0.0
var _load_started: bool = false
var _transitioning: bool = false
var _sign: RealisticNeonSign3D = null
var _camera: Camera3D = null
var _sparks: Array[CPUParticles3D] = []
var _next_spark: int = 0
var _spark_cooldown: float = 0.0
var _flash: OmniLight3D = null
var _hum: AudioStreamPlayer = null
var _hum_level: float = 0.0
var _bar_fill: ColorRect = null
var _bar_bg: Control = null
var _status_lbl: Label = null
var _pct_lbl: Label = null
var _hud: Control = null
var _leave_timer: float = 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_neon_scene()
	_start_hum()
	_build_ui()
	_begin_threaded_load()


func _build_neon_scene() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BACK_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.23, 0.31, 1.0)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.12
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.glow_hdr_threshold = 1.0
	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	_camera = Camera3D.new()
	_camera.fov = 38.0
	add_child(_camera)
	_camera.make_current()
	_aim_camera()

	# Pared de ladrillo: solo se ve lo que el propio neón ilumina
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/textures/pbr/brick_albedo.jpg") as Texture2D
	mat.albedo_color = Color(0.42, 0.44, 0.46, 1.0)
	mat.normal_enabled = true
	mat.normal_texture = load("res://assets/textures/pbr/brick_normal.png") as Texture2D
	mat.normal_scale = 1.3
	mat.roughness = 0.62
	mat.uv1_scale = Vector3(6.0, 3.6, 1.0)
	var wall: MeshInstance3D = MeshInstance3D.new()
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(15.0, 9.0)
	quad.material = mat
	wall.mesh = quad
	add_child(wall)

	# Un poco de luz fría de la calle: el cartel apagado se adivina antes de encenderse
	var street: OmniLight3D = OmniLight3D.new()
	street.position = Vector3(-1.9, 1.9, 3.6)
	street.light_color = Color(0.46, 0.62, 0.86)
	street.light_energy = 7.0
	street.omni_range = 9.0
	add_child(street)

	_sign = RealisticNeonSign3D.new()
	_sign.position = Vector3(0.0, 0.16, 0.02)
	_sign.light_energy_base = 1.9
	_sign.light_range = 6.0
	_sign.fault_interval = Vector2(0.35, 0.85)
	_sign.tube_sparked.connect(_on_tube_sparked)
	add_child(_sign)

	_flash = OmniLight3D.new()
	_flash.light_color = Color(1.0, 0.80, 0.50)
	_flash.light_energy = 0.0
	_flash.omni_range = 2.6
	add_child(_flash)

	for i: int in range(SPARK_EMITTERS):
		var p: CPUParticles3D = _make_spark_emitter()
		add_child(p)
		_sparks.append(p)


## Chorro corto de chispas que saltan del tubo y caen; se alargan en la dirección en la que vuelan.
func _make_spark_emitter() -> CPUParticles3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.62, 0.24)
	mat.emission_energy_multiplier = 2.2
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3(0.007, 0.075, 0.007)
	mesh.material = mat
	var shrink: Curve = Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(0.6, 0.7))
	shrink.add_point(Vector2(1.0, 0.0))
	var p: CPUParticles3D = CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = 26
	p.lifetime = 0.95
	p.lifetime_randomness = 0.6
	p.mesh = mesh
	p.particle_flag_align_y = true
	p.direction = Vector3(0.0, 0.35, 1.0)
	p.spread = 78.0
	p.initial_velocity_min = 0.7
	p.initial_velocity_max = 2.9
	p.gravity = Vector3(0.0, -5.2, 0.0)
	p.scale_amount_min = 0.45
	p.scale_amount_max = 1.0
	p.scale_amount_curve = shrink
	p.color = Color(1.0, 0.86, 0.62)
	return p


func _on_tube_sparked(world_pos: Vector3) -> void:
	# Al encenderse saltan muchos tubos casi a la vez: un chorro cada poco basta
	if _spark_cooldown > 0.0 or _transitioning:
		return
	_spark_cooldown = 0.11
	var p: CPUParticles3D = _sparks[_next_spark]
	_next_spark = (_next_spark + 1) % _sparks.size()
	p.global_position = world_pos + Vector3(randf_range(-0.12, 0.12), randf_range(-0.16, 0.16), 0.03)
	p.restart()
	_flash.global_position = p.global_position + Vector3(0.0, 0.0, 0.35)
	_flash.light_energy = 2.4
	# Sin posición 3D: la distancia a la cámara les quitaría los agudos y el chasquido quedaría bajo el zumbido.
	# De vez en cuando se oye además el tartamudeo del tubo al cebarse
	SoundManager.play_sfx(&"electric_spark_a" if randf() < 0.5 else &"electric_spark_b", randf_range(-4.0, 0.0), 1.0, 90)
	SoundManager.play_sfx(&"neon_flicker", 2.0, 1.0, 420)


## Zumbido del transformador: sube con las letras encendidas y se hunde cuando alguna falla.
func _start_hum() -> void:
	_hum = AudioStreamPlayer.new()
	_hum.stream = SoundManager.get_stream(&"neon_hum")
	_hum.volume_db = -60.0
	# Vive fuera de esta escena: sigue sonando mientras se monta el menú y se apaga allí
	SoundManager.add_child(_hum)
	_hum.play()


func _update_hum(delta: float) -> void:
	_hum_level = lerpf(_hum_level, clampf(_sign.get_current_power(), 0.0, 1.1), minf(1.0, delta * 22.0))
	_hum.volume_db = HUM_VOLUME_DB + linear_to_db(maxf(0.001, _hum_level))
	_hum.pitch_scale = 0.97 + 0.03 * _hum_level


func _release_hum() -> void:
	var fade: Tween = _hum.create_tween()
	fade.tween_interval(0.1)
	fade.tween_property(_hum, "volume_db", -60.0, 0.9)
	fade.tween_callback(_hum.queue_free)


## Acercamiento lento, apenas perceptible.
func _aim_camera() -> void:
	var push: float = 1.0 - exp(-_elapsed * 0.45)
	_camera.position = Vector3(sin(_elapsed * 0.5) * 0.10, 0.02, lerpf(6.0, 5.45, push))
	_camera.look_at(Vector3.ZERO, Vector3.UP)


func _build_ui() -> void:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	vbox.offset_bottom = -44.0
	vbox.alignment = BoxContainer.ALIGNMENT_END
	add_child(vbox)
	vbox.modulate.a = 0.0
	_hud = vbox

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



func _begin_threaded_load() -> void:
	var err: Error = ResourceLoader.load_threaded_request(NEXT_SCENE_PATH)
	_load_started = (err == OK)


func _process(delta: float) -> void:
	_elapsed += delta

	_hud.modulate.a = move_toward(_hud.modulate.a, 0.0 if _transitioning else 1.0, delta * 4.0)
	_spark_cooldown = maxf(0.0, _spark_cooldown - delta)
	_flash.light_energy = move_toward(_flash.light_energy, 0.0, delta * 16.0)
	_aim_camera()
	_update_hum(delta)
	if _transitioning:
		_leave(delta)
		return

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
	_sign.hold_steady()


## Montar el menú detiene la imagen un par de segundos: se espera a que el neón esté entero encendido y sin chispas en el
## aire, para que esa imagen quieta sea un cartel normal y no un corte a negro.
func _leave(delta: float) -> void:
	_leave_timer += delta
	if (_leave_timer > 0.75 and _sign.is_steady()) or _leave_timer > 1.8:
		set_process(false)
		_finish_scene_change()


func _finish_scene_change() -> void:
	_release_hum()
	if _load_started:
		var packed: PackedScene = ResourceLoader.load_threaded_get(NEXT_SCENE_PATH) as PackedScene
		if packed != null:
			get_tree().change_scene_to_packed(packed)
			return
	get_tree().change_scene_to_file(NEXT_SCENE_PATH)
