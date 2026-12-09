class_name MainMenuAlleyBackdrop3D
extends Node3D
## Escenario 3D vivo para el Menú Principal ("THE LAST MAN STANDING"):
## - Callejón nocturno lluvioso con materiales PBR reales (asfalto con charcos y ondas de lluvia, ladrillo mojado, persiana corrugada).
## - Cartel de neón tubular 3D realista `THE LAST / MAN / STANDING` con encendido progresivo y fallos de balasto sincronizados con luz y audio.
## - Protagonista 3D real (`david.glb` + rig procedural respirando en reposo) de espaldas mirando el callejón bajo la lluvia.
## - Farola fría con niebla volumétrica al fondo, lluvia 3D, micro-salpicaduras en charcos y cámara cinematográfica con paralaje suave.

const DAVID_MODEL_PATH: String = "res://models/david.glb"
const WET_ASPHALT_SHADER_PATH: String = "res://shaders/wet_asphalt_puddles.gdshader"
const WET_BRICK_SHADER_PATH: String = "res://shaders/wet_brick_wall.gdshader"
const GRITTY_SHADER_PATH: String = "res://shaders/gritty_industrial_surface.gdshader"
const RAIN_STREAK_SHADER_PATH: String = "res://shaders/rain_streak.gdshader"
const HALO_SHADER_PATH: String = "res://shaders/neon_wall_halo.gdshader"

var _camera: Camera3D = null
var _neon_sign: RealisticNeonSign3D = null
var _hero_visual_root: Node3D = null
var _hero_stickman: ProceduralStickmanAnimator = null
var _hero_driver: HumanoidSkeletonDriver = null
var _hero_neon_rim: OmniLight3D = null
var _lightning_light: DirectionalLight3D = null

var _cam_base_pos: Vector3 = Vector3(0.24, 1.38, 4.45)
var _cam_base_target: Vector3 = Vector3(-0.32, 1.54, -7.8)
var _mouse_parallax: Vector2 = Vector2.ZERO
var _time: float = 0.0
var _next_lightning_time: float = 8.5
var _lightning_flash: float = 0.0
var _is_low_perf: bool = false


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())

	_build_environment_and_camera()
	_build_alley_architecture()
	_build_storefront_and_neon_sign()
	_build_urban_props()
	_build_streetlight_and_horizon()
	_build_hero_character()
	_build_rain_and_splashes()
	_build_reflection_probe()

	if SoundManager != null:
		var neon_pos: Vector3 = _neon_sign.global_position if _neon_sign != null else Vector3(-2.41, 2.92, -1.35)
		SoundManager.start_alley_ambience(neon_pos, Vector3(0.0, 1.5, -14.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func set_mouse_parallax(norm_uv: Vector2) -> void:
	# norm_uv en [-1..1] respecto al centro de pantalla
	_mouse_parallax = Vector2(clampf(norm_uv.x, -1.0, 1.0), clampf(norm_uv.y, -1.0, 1.0))


func get_neon_power() -> float:
	return _neon_sign.get_current_power() if _neon_sign != null else 1.0


func _process(delta: float) -> void:
	_time += delta

	# 1. Respiración cinematográfica sutil de cámara + paralaje suave al mover el mouse
	if _camera != null:
		var sway_x: float = sin(_time * 0.42) * 0.032 + _mouse_parallax.x * 0.14
		var sway_y: float = cos(_time * 0.31) * 0.018 - _mouse_parallax.y * 0.07
		var des_pos: Vector3 = _cam_base_pos + Vector3(sway_x, sway_y, 0.0)
		_camera.position = _camera.position.lerp(des_pos, clampf(delta * 4.2, 0.0, 1.0))
		var look_pt: Vector3 = _cam_base_target + Vector3(_mouse_parallax.x * 0.30, -_mouse_parallax.y * 0.18, 0.0)
		_camera.look_at(look_pt, Vector3.UP)

	# 2. Protagonista vivo respirando bajo la lluvia y mirando sutilmente hacia el neón cuando parpadea
	if _hero_stickman != null:
		var neon_p: float = _neon_sign.get_current_power() if _neon_sign != null else 1.0
		var glance_left: float = clampf((0.88 - neon_p) * 32.0, 0.0, 18.0)
		var look_yaw: float = sin(_time * 0.38) * 9.5 + glance_left
		var look_pitch: float = -3.0 + sin(_time * 0.25) * 2.5 + glance_left * 0.25
		_hero_stickman.set_look_at_angles(look_yaw, look_pitch)
		_hero_stickman.set_locomotion(Vector3.ZERO, 4.0)
		_hero_stickman.set_combat_readiness(0.0, 0.0)

	# 3. Reflejo verde muy sutil rasante en el costado izquierdo de la chaqueta del protagonista sincronizado con el neón
	if _hero_neon_rim != null and _neon_sign != null:
		_hero_neon_rim.light_energy = 0.26 * _neon_sign.get_current_power()

	# 4. Relámpago lejano ocasional iluminando la lluvia y los ladrillos mojados
	if _lightning_light != null:
		if _time >= _next_lightning_time:
			_lightning_flash = 1.0
			_next_lightning_time = _time + randf_range(12.0, 22.0)
		if _lightning_flash > 0.01:
			_lightning_flash = move_toward(_lightning_flash, 0.0, delta * 3.2)
			var pulse_l: float = _lightning_flash * (0.62 + 0.38 * absf(sin(_time * 40.0)))
			_lightning_light.light_energy = pulse_l * 2.6
		else:
			_lightning_light.light_energy = 0.0


func _build_environment_and_camera() -> void:
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.016, 0.024, 0.036, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.14, 0.20, 0.28, 1.0)
	env.ambient_light_energy = 0.24
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.06
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.95
	env.glow_strength = 1.08
	env.glow_bloom = 0.42
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 0.90
	env.fog_enabled = true
	env.fog_light_color = Color(0.065, 0.095, 0.125, 1.0)
	env.fog_density = 0.044

	if not _is_low_perf:
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.14
		env.ssr_fade_out = 2.0
		env.ssao_enabled = true
		env.ssao_radius = 0.60
		env.ssao_intensity = 1.65
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.018
		env.volumetric_fog_albedo = Color(0.36, 0.48, 0.56, 1.0)
		env.volumetric_fog_emission = Color(0.014, 0.028, 0.036, 1.0)
		env.volumetric_fog_length = 28.0

	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.name = "MenuWorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	# Luz lunar fría nocturna muy sutil (sin sombras duras que partan el fondo del callejón)
	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.name = "MenuMoonLight"
	moon.rotation_degrees = Vector3(-56.0, 14.0, 0.0)
	moon.light_color = Color(0.56, 0.74, 0.96, 1.0)
	moon.light_energy = 0.34
	moon.shadow_enabled = false
	add_child(moon)

	_lightning_light = DirectionalLight3D.new()
	_lightning_light.name = "MenuLightningFlash"
	_lightning_light.rotation_degrees = Vector3(-52.0, -18.0, 0.0)
	_lightning_light.light_color = Color(0.76, 0.88, 1.0, 1.0)
	_lightning_light.light_energy = 0.0
	_lightning_light.shadow_enabled = false
	add_child(_lightning_light)

	_camera = Camera3D.new()
	_camera.name = "MenuCamera3D"
	_camera.position = _cam_base_pos
	_camera.fov = 50.0
	_camera.near = 0.1
	_camera.far = 65.0
	_camera.current = true
	add_child(_camera)
	_camera.look_at(_cam_base_target, Vector3.UP)


func _build_alley_architecture() -> void:
	# 1. Suelo de asfalto mojado con charcos reflectantes y ondas de lluvia reales
	var asphalt_mat: Material = _make_wet_asphalt_material()
	_add_box(self, Vector3(0.0, -0.20, -5.5), Vector3(8.5, 0.40, 32.0), asphalt_mat)

	# 2. Paredes laterales de ladrillo húmedo PBR formando el callejón estrecho
	var brick_mat: Material = _make_wet_brick_material()
	_add_box(self, Vector3(-2.85, 4.5, -5.5), Vector3(0.80, 9.2, 32.0), brick_mat)
	_add_box(self, Vector3(2.85, 4.5, -5.5), Vector3(0.80, 9.2, 32.0), brick_mat)
	# Muro del fondo cerrando el horizonte del callejón
	_add_box(self, Vector3(0.0, 5.2, -18.0), Vector3(9.5, 10.6, 0.90), brick_mat)

	# Ventanas oscuras y marcos arquitectónicos a lo largo del edificio izquierdo para dar profundidad real
	var frame_mat: StandardMaterial3D = _make_wet_mat(Color(0.08, 0.09, 0.10, 1.0), 0.35, 0.55)
	var glass_dark: StandardMaterial3D = _make_wet_mat(Color(0.04, 0.06, 0.08, 1.0), 0.10, 0.15)
	for wz: float in [-4.8, -7.6, -10.5]:
		for wy: float in [2.1, 4.7]:
			_add_box(self, Vector3(-2.43, wy, wz), Vector3(0.08, 1.48, 1.08), frame_mat)
			_add_box(self, Vector3(-2.40, wy, wz), Vector3(0.06, 1.32, 0.92), glass_dark)
			_add_box(self, Vector3(-2.37, wy - 0.76, wz), Vector3(0.18, 0.09, 1.18), frame_mat)

	# Cornisas y pilastras verticales rompiendo la silueta de las fachadas
	for pz: float in [1.2, -3.4, -8.8]:
		_add_box(self, Vector3(-2.44, 4.5, pz), Vector3(0.14, 9.0, 0.24), frame_mat)
		_add_box(self, Vector3(2.44, 4.5, pz), Vector3(0.14, 9.0, 0.24), frame_mat)


func _build_storefront_and_neon_sign() -> void:
	var store_root: Node3D = Node3D.new()
	store_root.name = "MenuNeonStorefront"
	add_child(store_root)

	var dark_metal: StandardMaterial3D = _make_wet_mat(Color(0.08, 0.10, 0.11, 1.0), 0.30, 0.72)
	var shutter_mat: StandardMaterial3D = _make_wet_mat(Color(0.15, 0.17, 0.18, 1.0), 0.32, 0.76)

	# Persiana metálica corrugada cerrada justo debajo del cartel `THE LAST MAN STANDING` (fiel a referencia)
	_add_box(store_root, Vector3(-2.43, 0.96, -1.60), Vector3(0.10, 1.92, 2.75), shutter_mat)
	for i: int in range(13):
		var sy: float = 0.10 + float(i) * 0.145
		_add_box(store_root, Vector3(-2.36, sy, -1.60), Vector3(0.045, 0.055, 2.68), dark_metal)
	# Marco y cajón superior de la persiana
	_add_box(store_root, Vector3(-2.37, 1.96, -1.60), Vector3(0.20, 0.16, 2.92), dark_metal)
	_add_box(store_root, Vector3(-2.37, 0.96, -0.19), Vector3(0.14, 2.02, 0.12), dark_metal)
	_add_box(store_root, Vector3(-2.37, 0.96, -3.01), Vector3(0.14, 2.02, 0.12), dark_metal)

	# Rejilla metálica de ventilación en la parte superior izquierda de la pared (fiel a la composición)
	_add_box(store_root, Vector3(-2.42, 3.05, 2.15), Vector3(0.14, 0.92, 1.45), dark_metal)
	for v_i: int in range(7):
		var vy: float = 2.68 + float(v_i) * 0.125
		_add_box(store_root, Vector3(-2.34, vy, 2.15), Vector3(0.06, 0.04, 1.35), shutter_mat)

	# Tubería metálica vertical de desagüe bajando junto a la persiana
	_add_cylinder(store_root, Vector3(-2.34, 2.4, 0.58), 0.065, 0.065, 5.2, dark_metal)

	# CARTEL NEÓN TUBULAR 3D REALISTA `THE LAST / MAN / STANDING`
	_neon_sign = RealisticNeonSign3D.new()
	_neon_sign.name = "TheLastManStandingNeon"
	_neon_sign.position = Vector3(-2.42, 2.86, -1.60)
	_neon_sign.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	_neon_sign.scale = Vector3(0.72, 0.72, 0.72)
	_neon_sign.enable_audio_buzz = true
	_neon_sign.cast_real_light = true
	_neon_sign.light_energy_base = 2.15
	_neon_sign.light_range = 6.4
	_neon_sign.play_startup_ignition = true
	store_root.add_child(_neon_sign)


func _build_urban_props() -> void:
	var props: Node3D = Node3D.new()
	props.name = "MenuAlleyProps"
	add_child(props)

	var trash_mat: StandardMaterial3D = _make_wet_mat(Color(0.07, 0.08, 0.09, 1.0), 0.24, 0.60)
	var bag_mat: StandardMaterial3D = _make_wet_mat(Color(0.025, 0.03, 0.035, 1.0), 0.12, 0.05)
	var dumpster_mat: StandardMaterial3D = _make_wet_mat(Color(0.08, 0.17, 0.12, 1.0), 0.28, 0.62)
	var rust_pipe_mat: StandardMaterial3D = _make_wet_mat(Color(0.11, 0.10, 0.10, 1.0), 0.34, 0.78)
	var wood_mat: Material = _make_gritty_wood_material()
	var card_mat: StandardMaterial3D = _make_wet_mat(Color(0.24, 0.19, 0.14, 1.0), 0.54, 0.02)

	# 1. Botes de basura y bolsas húmedas en primer plano inferior izquierdo (detrás del texto del menú)
	for bx: Vector3 in [Vector3(-2.05, 0.44, 1.92), Vector3(-1.92, 0.42, 1.15)]:
		_add_cylinder(props, bx, 0.31, 0.27, 0.88, trash_mat)
		_add_cylinder(props, bx + Vector3(0.0, 0.46, 0.0), 0.33, 0.33, 0.06, trash_mat)
	_add_sphere(props, Vector3(-1.58, 0.22, 1.48), 0.28, bag_mat)
	_add_sphere(props, Vector3(-1.72, 0.18, 2.24), 0.24, bag_mat)

	# 2. Contenedor metálico verde con tapa entreabierta a la derecha (fiel a la imagen de referencia)
	var dump_root: Node3D = Node3D.new()
	dump_root.position = Vector3(1.96, 0.0, -0.35)
	dump_root.rotation_degrees = Vector3(0.0, -4.0, 0.0)
	props.add_child(dump_root)
	_add_box(dump_root, Vector3(0.0, 0.56, 0.0), Vector3(1.05, 1.12, 1.85), dumpster_mat)
	# Tapa negra entreabierta en ángulo
	var lid: MeshInstance3D = _add_box(dump_root, Vector3(-0.08, 1.32, 0.0), Vector3(1.02, 0.06, 1.82), bag_mat)
	lid.rotation_degrees = Vector3(0.0, 0.0, 26.0)
	# Bolsas asomando dentro del contenedor
	_add_sphere(dump_root, Vector3(-0.05, 1.04, 0.22), 0.30, bag_mat)
	_add_sphere(dump_root, Vector3(0.05, 1.00, -0.35), 0.28, bag_mat)

	# 3. Cajas de cartón mojadas y pallet de madera en primer plano inferior derecho
	_add_box(props, Vector3(1.98, 0.28, 1.18), Vector3(0.68, 0.56, 0.62), card_mat)
	var box2: MeshInstance3D = _add_box(props, Vector3(2.04, 0.22, 1.86), Vector3(0.62, 0.44, 0.54), card_mat)
	box2.rotation_degrees = Vector3(0.0, 14.0, 0.0)

	# Pallet inclinado/apoyado sobre el asfalto en esquina inferior derecha
	var pallet_fg: Node3D = Node3D.new()
	pallet_fg.position = Vector3(1.56, 0.06, 2.38)
	pallet_fg.rotation_degrees = Vector3(0.0, -18.0, 0.0)
	props.add_child(pallet_fg)
	for pi: int in range(5):
		_add_box(pallet_fg, Vector3(0.0, 0.04, -0.44 + float(pi) * 0.22), Vector3(1.15, 0.04, 0.14), wood_mat)
	for pj: int in range(3):
		_add_box(pallet_fg, Vector3(-0.46 + float(pj) * 0.46, 0.0, 0.0), Vector3(0.10, 0.08, 1.05), wood_mat)

	# Pallets apilados y contenedor lejano a la izquierda en plano medio
	_add_box(props, Vector3(-2.05, 0.52, -5.6), Vector3(1.0, 1.04, 1.7), dumpster_mat)
	var p_lean: MeshInstance3D = _add_box(props, Vector3(-2.15, 0.48, -3.7), Vector3(0.12, 0.96, 1.15), wood_mat)
	p_lean.rotation_degrees = Vector3(0.0, 0.0, -14.0)

	# Tuberías industriales y escalera de incendios en la pared derecha
	_add_cylinder(props, Vector3(2.34, 2.6, 1.15), 0.085, 0.085, 5.6, rust_pipe_mat)
	_add_cylinder(props, Vector3(2.36, 2.8, 0.62), 0.055, 0.055, 5.8, rust_pipe_mat)
	# Balcón de escalera de incendios superior derecho
	_add_box(props, Vector3(2.12, 3.65, 1.45), Vector3(0.75, 0.08, 2.45), rust_pipe_mat)
	for ri: int in range(6):
		_add_box(props, Vector3(1.78, 4.05, 0.38 + float(ri) * 0.42), Vector3(0.04, 0.80, 0.04), rust_pipe_mat)
	_add_box(props, Vector3(1.78, 4.45, 1.45), Vector3(0.05, 0.05, 2.45), rust_pipe_mat)


func _build_streetlight_and_horizon() -> void:
	var lamp_root: Node3D = Node3D.new()
	lamp_root.name = "MenuBackStreetlight"
	add_child(lamp_root)

	var pole_mat: StandardMaterial3D = _make_wet_mat(Color(0.07, 0.08, 0.09, 1.0), 0.32, 0.80)
	_add_cylinder(lamp_root, Vector3(-1.35, 2.65, -10.4), 0.06, 0.085, 5.3, pole_mat)
	var arm: MeshInstance3D = _add_box(lamp_root, Vector3(-0.72, 5.22, -10.4), Vector3(1.38, 0.07, 0.07), pole_mat)
	arm.rotation_degrees = Vector3(0.0, 0.0, 8.0)

	var bulb_mat: StandardMaterial3D = StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.95, 0.98, 1.0, 1.0)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(0.76, 0.90, 1.0, 1.0)
	bulb_mat.emission_energy_multiplier = 9.0
	_add_sphere(lamp_root, Vector3(-0.08, 5.26, -10.4), 0.14, bulb_mat)

	# Halo volumétrico brillante alrededor de la farola en la niebla
	var halo_shader: Shader = load(HALO_SHADER_PATH) as Shader
	if halo_shader != null:
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(3.8, 3.8)
		var hm: ShaderMaterial = ShaderMaterial.new()
		hm.shader = halo_shader
		hm.set_shader_parameter(&"halo_color", Color(0.68, 0.84, 0.96, 1.0))
		hm.set_shader_parameter(&"intensity", 0.52)
		hm.set_shader_parameter(&"softness", 2.4)
		var h_mi: MeshInstance3D = MeshInstance3D.new()
		h_mi.mesh = qm
		h_mi.material_override = hm
		h_mi.position = Vector3(-0.08, 5.22, -10.3)
		h_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp_root.add_child(h_mi)

	# Haz de niebla frío cayendo sobre el callejón (contraluz cinematográfico del protagonista)
	var street_spot: SpotLight3D = SpotLight3D.new()
	street_spot.position = Vector3(-0.08, 5.10, -10.2)
	street_spot.look_at_from_position(street_spot.position, Vector3(0.15, 0.4, -2.0), Vector3.UP)
	street_spot.light_color = Color(0.68, 0.84, 1.0, 1.0)
	street_spot.light_energy = 11.5
	street_spot.spot_range = 22.0
	street_spot.spot_angle = 48.0
	street_spot.spot_attenuation = 1.15
	street_spot.shadow_enabled = false
	lamp_root.add_child(street_spot)

	var back_omni: OmniLight3D = OmniLight3D.new()
	back_omni.position = Vector3(-0.10, 4.75, -10.1)
	back_omni.light_color = Color(0.62, 0.82, 0.98, 1.0)
	back_omni.light_energy = 5.4
	back_omni.omni_range = 16.0
	back_omni.omni_attenuation = 1.25
	lamp_root.add_child(back_omni)

	# Brillo cálido lejano en el fondo del callejón (contraste cromático frío/cálido de la referencia)
	var warm_far: OmniLight3D = OmniLight3D.new()
	warm_far.position = Vector3(1.15, 1.85, -13.5)
	warm_far.light_color = Color(1.0, 0.56, 0.28, 1.0)
	warm_far.light_energy = 2.4
	warm_far.omni_range = 7.5
	warm_far.omni_attenuation = 1.5
	lamp_root.add_child(warm_far)


func _build_hero_character() -> void:
	# Protagonista real (`david.glb` + rig procedural respirando en reposo) de espaldas en tercio derecho
	_hero_visual_root = Node3D.new()
	_hero_visual_root.name = "VisualRoot"
	_hero_visual_root.position = Vector3(0.86, 0.0, 1.48)
	# Rotado ligeramente ~14° para que esté de espaldas mirando el callejón en perfil heroico 3/4
	_hero_visual_root.rotation_degrees = Vector3(0.0, 14.0, 0.0)
	add_child(_hero_visual_root)

	_hero_stickman = ProceduralStickmanAnimator.new()
	_hero_stickman.name = "StickmanAnimator"
	_hero_visual_root.add_child(_hero_stickman)
	_hero_stickman.apply_character_preset(CombatEnums.CharacterVisualPreset.PROTAGONIST, Color(0.20, 0.52, 0.96, 1.0))
	_hero_stickman.set_combat_readiness(0.0, 0.0)
	_hero_stickman.set_combat_state(CombatEnums.CombatState.IDLE)

	var david_scene: PackedScene = load(DAVID_MODEL_PATH) as PackedScene
	if david_scene != null:
		_hero_driver = HumanoidSkeletonDriver.new()
		_hero_driver.name = "HumanoidModel"
		_hero_driver.model_scene = david_scene
		_hero_driver.model_yaw_offset_deg = 180.0
		_hero_driver.apply_wet_rain_sheen = true
		_hero_visual_root.add_child(_hero_driver)

	# Rim-light verde muy sutil del neón rozando el hombro izquierdo del protagonista (sin teñirle la piel)
	_hero_neon_rim = OmniLight3D.new()
	_hero_neon_rim.name = "HeroNeonRimLight"
	_hero_neon_rim.position = Vector3(-0.65, 1.65, 0.95)
	_hero_neon_rim.light_color = Color(0.32, 0.92, 0.62, 1.0)
	_hero_neon_rim.light_energy = 0.0
	_hero_neon_rim.omni_range = 3.0
	_hero_neon_rim.omni_attenuation = 1.6
	add_child(_hero_neon_rim)

	# Contraluz frío cinematográfico perfilando la espalda, chaqueta y cabeza del protagonista contra la niebla
	var hero_back_rim: OmniLight3D = OmniLight3D.new()
	hero_back_rim.name = "HeroStreetRimLight"
	hero_back_rim.position = Vector3(0.95, 2.20, -0.35)
	hero_back_rim.light_color = Color(0.72, 0.86, 1.0, 1.0)
	hero_back_rim.light_energy = 2.1
	hero_back_rim.omni_range = 4.5
	hero_back_rim.omni_attenuation = 1.4
	add_child(hero_back_rim)

	# Luz suave de relleno trasero para que los pliegues de la ropa y botas tengan volumen realista
	var hero_fill: OmniLight3D = OmniLight3D.new()
	hero_fill.name = "HeroSubtleFillLight"
	hero_fill.position = Vector3(1.10, 1.65, 3.25)
	hero_fill.light_color = Color(0.58, 0.70, 0.84, 1.0)
	hero_fill.light_energy = 0.85
	hero_fill.omni_range = 4.2
	hero_fill.omni_attenuation = 1.5
	add_child(hero_fill)


func _build_rain_and_splashes() -> void:
	var streak_shader: Shader = load(RAIN_STREAK_SHADER_PATH) as Shader

	# Lluvia 3D cayendo continuamente por todo el callejón
	var rain: GPUParticles3D = GPUParticles3D.new()
	rain.name = "MenuRainParticles"
	rain.position = Vector3(0.0, 5.8, -1.8)
	rain.amount = 240 if _is_low_perf else 620
	rain.lifetime = 0.65
	rain.preprocess = 0.65
	rain.visibility_aabb = AABB(Vector3(-8.0, -7.0, -14.0), Vector3(16.0, 12.0, 22.0))

	var rain_mat: Material
	if streak_shader != null:
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = streak_shader
		smat.set_shader_parameter(&"streak_color", Color(0.76, 0.90, 0.96, 0.36))
		smat.set_shader_parameter(&"tilt_x", 0.085)
		rain_mat = smat
	else:
		var fmat: StandardMaterial3D = StandardMaterial3D.new()
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		fmat.albedo_color = Color(0.72, 0.86, 0.92, 0.25)
		rain_mat = fmat

	var streak: QuadMesh = QuadMesh.new()
	streak.size = Vector2(0.011, 0.54)
	streak.material = rain_mat
	rain.draw_pass_1 = streak

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(4.2, 0.5, 9.5)
	pmat.direction = Vector3(0.085, -1.0, 0.02).normalized()
	pmat.spread = 1.6
	pmat.initial_velocity_min = 15.5
	pmat.initial_velocity_max = 20.5
	pmat.gravity = Vector3(0.0, -5.0, 0.0)
	rain.process_material = pmat
	add_child(rain)

	# Micro-salpicaduras continuas sobre los charcos del suelo
	var mist: GPUParticles3D = GPUParticles3D.new()
	mist.name = "MenuRainGroundSplashes"
	mist.position = Vector3(0.0, 0.04, -0.8)
	mist.amount = 48 if _is_low_perf else 140
	mist.lifetime = 0.24
	mist.preprocess = 0.24
	mist.visibility_aabb = AABB(Vector3(-6.0, -1.0, -8.0), Vector3(12.0, 2.5, 16.0))

	var gm_mat: StandardMaterial3D = StandardMaterial3D.new()
	gm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	gm_mat.albedo_color = Color(0.74, 0.90, 0.88, 0.22)
	var gm_mesh: QuadMesh = QuadMesh.new()
	gm_mesh.size = Vector2(0.022, 0.018)
	gm_mesh.material = gm_mat
	mist.draw_pass_1 = gm_mesh

	var gm_proc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	gm_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	gm_proc.emission_box_extents = Vector3(3.2, 0.02, 5.5)
	gm_proc.direction = Vector3(0.0, 1.0, 0.0)
	gm_proc.spread = 56.0
	gm_proc.initial_velocity_min = 0.65
	gm_proc.initial_velocity_max = 1.45
	gm_proc.gravity = Vector3(0.0, -9.8, 0.0)
	mist.process_material = gm_proc
	add_child(mist)


func _build_reflection_probe() -> void:
	var probe: ReflectionProbe = ReflectionProbe.new()
	probe.name = "MenuAlleyReflectionProbe"
	probe.position = Vector3(0.0, 2.8, -2.5)
	probe.size = Vector3(9.5, 8.5, 26.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 1.35
	probe.max_distance = 20.0
	probe.box_projection = true
	probe.interior = false
	add_child(probe)


func _make_wet_asphalt_material() -> Material:
	var sh: Shader = load(WET_ASPHALT_SHADER_PATH) as Shader
	if sh == null:
		return _make_wet_mat(Color(0.10, 0.12, 0.14, 1.0), 0.18, 0.08)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/asphalt_albedo.jpg"))
	mat.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/asphalt_normal.png"))
	mat.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/asphalt_orm.png"))
	mat.set_shader_parameter(&"use_textures", true)
	mat.set_shader_parameter(&"texture_scale", 0.42)
	mat.set_shader_parameter(&"normal_strength", 1.45)
	mat.set_shader_parameter(&"asphalt_dry_color", Color(0.40, 0.44, 0.48, 1.0))
	mat.set_shader_parameter(&"asphalt_wet_color", Color(0.14, 0.18, 0.22, 1.0))
	mat.set_shader_parameter(&"puddle_coverage", 0.56)
	mat.set_shader_parameter(&"puddle_sharpness", 6.0)
	mat.set_shader_parameter(&"rain_ripple_strength", 0.52)
	mat.set_shader_parameter(&"rain_speed", 2.85)
	mat.set_shader_parameter(&"parallax_depth", 0.022)
	return mat


func _make_wet_brick_material() -> Material:
	var sh: Shader = load(WET_BRICK_SHADER_PATH) as Shader
	if sh == null:
		return _make_wet_mat(Color(0.24, 0.16, 0.14, 1.0), 0.42, 0.05)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/brick_albedo.jpg"))
	mat.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/brick_normal.png"))
	mat.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/brick_orm.png"))
	mat.set_shader_parameter(&"use_textures", true)
	mat.set_shader_parameter(&"texture_scale", 0.72)
	mat.set_shader_parameter(&"normal_strength", 1.50)
	mat.set_shader_parameter(&"wall_tint", Color(0.46, 0.40, 0.38, 1.0))
	mat.set_shader_parameter(&"wetness", 0.72)
	mat.set_shader_parameter(&"parallax_depth", 0.026)
	return mat


func _make_gritty_wood_material() -> Material:
	var sh: Shader = load(GRITTY_SHADER_PATH) as Shader
	if sh == null:
		return _make_wet_mat(Color(0.28, 0.21, 0.15, 1.0), 0.55, 0.04)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"surface_mode", 1)
	mat.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/wainscot_wood_albedo.jpg"))
	mat.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/wainscot_wood_normal.png"))
	mat.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/wainscot_wood_orm.png"))
	mat.set_shader_parameter(&"use_textures", true)
	mat.set_shader_parameter(&"normal_strength", 1.30)
	mat.set_shader_parameter(&"base_color", Color(0.68, 0.58, 0.48, 1.0))
	mat.set_shader_parameter(&"wear_color", Color(0.14, 0.10, 0.07, 1.0))
	mat.set_shader_parameter(&"uv_scale", 0.75)
	mat.set_shader_parameter(&"rust_grime", 0.55)
	mat.set_shader_parameter(&"wetness", 0.55)
	mat.set_shader_parameter(&"base_roughness", 0.62)
	mat.set_shader_parameter(&"base_metallic", 0.04)
	mat.set_shader_parameter(&"parallax_depth", 0.015)
	return mat


func _make_wet_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.78
	return m


func _add_box(parent_node: Node3D, pos: Vector3, sz: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent_node.add_child(mi)
	return mi


func _add_cylinder(parent_node: Node3D, pos: Vector3, top_r: float, bot_r: float, h: float, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = 12
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	parent_node.add_child(mi)
	return mi


func _add_sphere(parent_node: Node3D, pos: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	sm.material = mat
	mi.mesh = sm
	mi.position = pos
	parent_node.add_child(mi)
	return mi
