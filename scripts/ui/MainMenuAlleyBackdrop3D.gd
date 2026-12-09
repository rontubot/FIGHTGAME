class_name MainMenuAlleyBackdrop3D
extends Node3D
## Escenario 3D nocturno lluvioso ultra-optimizado y 100% texturizado PBR para el Menú Principal ("THE LAST MAN STANDING"):
## - Iluminación Noir oscura cinematográfica con solo 4 luces ligeras (sin sombras costosas -> 60 FPS fluidos en PC y WebGL2).
## - Todas las superficies con texturas PBR reales (asfalto con charcos, ladrillo mojado, persiana corrugada, contenedor oxidado,
##   cajas de cartón mojadas, ventanas nocturnas sucias, pallets de madera y bolsas de plástico arrugadas).
## - Cartel neón tubular 3D `THE LAST / MAN / STANDING` en ángulo óptimo de lectura con encendido y fallos de balasto.
## - Protagonista 3D real (`david.glb`) de espaldas mirando el callejón bajo la lluvia.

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

var _cam_base_pos: Vector3 = Vector3(0.46, 1.38, 4.55)
var _cam_base_target: Vector3 = Vector3(-0.48, 1.52, -7.8)
var _mouse_parallax: Vector2 = Vector2.ZERO
var _time: float = 0.0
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
		var neon_pos: Vector3 = _neon_sign.global_position if _neon_sign != null else Vector3(-2.34, 2.88, -1.65)
		SoundManager.start_alley_ambience(neon_pos, Vector3(0.0, 1.5, -14.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func set_mouse_parallax(norm_uv: Vector2) -> void:
	_mouse_parallax = Vector2(clampf(norm_uv.x, -1.0, 1.0), clampf(norm_uv.y, -1.0, 1.0))


func get_neon_power() -> float:
	return _neon_sign.get_current_power() if _neon_sign != null else 1.0


func _process(delta: float) -> void:
	_time += delta

	# 1. Respiración cinematográfica sutil de cámara + paralaje suave al mover el mouse
	if _camera != null:
		var sway_x: float = sin(_time * 0.42) * 0.028 + _mouse_parallax.x * 0.13
		var sway_y: float = cos(_time * 0.31) * 0.016 - _mouse_parallax.y * 0.06
		var des_pos: Vector3 = _cam_base_pos + Vector3(sway_x, sway_y, 0.0)
		_camera.position = _camera.position.lerp(des_pos, clampf(delta * 4.2, 0.0, 1.0))
		var look_pt: Vector3 = _cam_base_target + Vector3(_mouse_parallax.x * 0.28, -_mouse_parallax.y * 0.16, 0.0)
		_camera.look_at(look_pt, Vector3.UP)

	# 2. Protagonista vivo respirando bajo la lluvia y mirando sutilmente hacia el neón cuando parpadea
	if _hero_stickman != null:
		var neon_p: float = get_neon_power()
		var glance_left: float = clampf((0.88 - neon_p) * 32.0, 0.0, 18.0)
		var look_yaw: float = sin(_time * 0.38) * 9.0 + glance_left
		var look_pitch: float = -3.0 + sin(_time * 0.25) * 2.5 + glance_left * 0.25
		_hero_stickman.set_look_at_angles(look_yaw, look_pitch)
		_hero_stickman.set_locomotion(Vector3.ZERO, 4.0)
		_hero_stickman.set_combat_readiness(0.0, 0.0)


func _build_environment_and_camera() -> void:
	# Atmósfera Noir genuinamente oscura y lluviosa para que el neón verde y la farola brillen con contraste de cine
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.014, 0.022, 0.032, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.16, 0.23, 0.31, 1.0)
	env.ambient_light_energy = 0.18
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.98
	env.tonemap_white = 6.0
	env.glow_enabled = true
	env.glow_intensity = 0.90
	env.glow_strength = 1.04
	env.glow_bloom = 0.34
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 0.94
	env.fog_enabled = true
	env.fog_light_color = Color(0.055, 0.082, 0.108, 1.0)
	env.fog_density = 0.038

	if not _is_low_perf:
		env.ssr_enabled = true
		env.ssr_max_steps = 36
		env.ssr_fade_in = 0.16
		env.ssr_fade_out = 2.0
		env.ssao_enabled = true
		env.ssao_radius = 0.55
		env.ssao_intensity = 1.45

	var world_env: WorldEnvironment = WorldEnvironment.new()
	world_env.name = "MenuWorldEnvironment"
	world_env.environment = env
	add_child(world_env)

	_camera = Camera3D.new()
	_camera.name = "MenuCamera3D"
	_camera.position = _cam_base_pos
	_camera.fov = 48.0
	_camera.near = 0.1
	_camera.far = 55.0
	_camera.current = true
	add_child(_camera)
	_camera.look_at(_cam_base_target, Vector3.UP)


func _build_alley_architecture() -> void:
	# 1. Suelo de asfalto mojado oscuro con charcos reflectantes y ondas de lluvia
	var asphalt_mat: Material = _make_wet_asphalt_material()
	_add_box(self, Vector3(0.0, -0.20, -5.5), Vector3(8.5, 0.40, 32.0), asphalt_mat)

	# 2. Paredes laterales de ladrillo húmedo oscuro PBR
	var brick_mat: Material = _make_wet_brick_material()
	_add_box(self, Vector3(-2.85, 4.5, -5.5), Vector3(0.80, 9.2, 32.0), brick_mat)
	_add_box(self, Vector3(2.85, 4.5, -5.5), Vector3(0.80, 9.2, 32.0), brick_mat)
	_add_box(self, Vector3(0.0, 5.2, -18.0), Vector3(9.5, 10.6, 0.90), brick_mat)

	# 3. Ventanas PBR reales con marcos, alféizares de piedra y suciedad nocturna (cero rectángulos negros planos)
	var window_mat: StandardMaterial3D = _make_pbr_standard_mat("window", Color(0.74, 0.78, 0.84, 1.0), 0.24, 0.12, Vector3(1.0, 1.0, 1.0))
	var sill_mat: Material = _make_gritty_mat(0, "dock_concrete", Color(0.24, 0.25, 0.27, 1.0), Color(0.08, 0.08, 0.09, 1.0), 1.4, 0.65, 0.70, 0.72, 0.05)
	for wz: float in [-4.9, -7.8, -10.8]:
		for wy: float in [2.15, 4.65]:
			_add_box(self, Vector3(-2.43, wy, wz), Vector3(0.08, 1.56, 1.12), sill_mat)
			_add_box(self, Vector3(-2.39, wy, wz), Vector3(0.04, 1.42, 0.98), window_mat)
			_add_box(self, Vector3(-2.35, wy - 0.80, wz), Vector3(0.20, 0.10, 1.24), sill_mat)
			_add_box(self, Vector3(-2.36, wy + 0.82, wz), Vector3(0.16, 0.12, 1.22), sill_mat)

	# Ventanas tenues en la fachada derecha también
	for wz_r: float in [-4.2, -8.4]:
		_add_box(self, Vector3(2.43, 4.45, wz_r), Vector3(0.08, 1.56, 1.12), sill_mat)
		_add_box(self, Vector3(2.39, 4.45, wz_r), Vector3(0.04, 1.42, 0.98), window_mat)
		_add_box(self, Vector3(2.35, 3.65, wz_r), Vector3(0.20, 0.10, 1.24), sill_mat)

	# Pilastras estructurales de concreto/metal envejecido
	var trim_mat: Material = _make_gritty_mat(2, "dock_concrete", Color(0.16, 0.17, 0.19, 1.0), Color(0.12, 0.07, 0.05, 1.0), 1.1, 0.62, 0.68, 0.45, 0.55)
	for pz: float in [1.1, -3.5, -9.2]:
		_add_box(self, Vector3(-2.44, 4.5, pz), Vector3(0.14, 9.0, 0.24), trim_mat)
		_add_box(self, Vector3(2.44, 4.5, pz), Vector3(0.14, 9.0, 0.24), trim_mat)


func _build_storefront_and_neon_sign() -> void:
	var store_root: Node3D = Node3D.new()
	store_root.name = "MenuNeonStorefront"
	add_child(store_root)

	var metal_frame_mat: Material = _make_gritty_mat(2, "shutter", Color(0.16, 0.18, 0.19, 1.0), Color(0.16, 0.09, 0.05, 1.0), 1.2, 0.65, 0.72, 0.36, 0.78)
	var shutter_mat: StandardMaterial3D = _make_pbr_standard_mat("shutter", Color(0.56, 0.60, 0.62, 1.0), 0.34, 0.68, Vector3(1.4, 1.3, 1.0))

	# Persiana metálica corrugada con textura PBR real (láminas, óxido, mugre y chorretones de lluvia)
	_add_box(store_root, Vector3(-2.42, 0.96, -1.65), Vector3(0.10, 1.92, 2.75), shutter_mat)
	# Guías laterales, cajón superior enrollable y barra inferior con cerradura
	_add_box(store_root, Vector3(-2.36, 1.98, -1.65), Vector3(0.22, 0.18, 2.94), metal_frame_mat)
	_add_box(store_root, Vector3(-2.36, 0.96, -0.24), Vector3(0.14, 2.02, 0.12), metal_frame_mat)
	_add_box(store_root, Vector3(-2.36, 0.96, -3.06), Vector3(0.14, 2.02, 0.12), metal_frame_mat)
	_add_box(store_root, Vector3(-2.35, 0.08, -1.65), Vector3(0.12, 0.10, 2.76), metal_frame_mat)

	# Rejilla metálica industrial de ventilación con textura metálica envejecida
	_add_box(store_root, Vector3(-2.42, 3.05, 2.05), Vector3(0.14, 0.92, 1.45), metal_frame_mat)
	_add_box(store_root, Vector3(-2.34, 3.05, 2.05), Vector3(0.05, 0.80, 1.32), shutter_mat)

	# Tubería metálica vertical de desagüe con abrazaderas
	_add_cylinder(store_root, Vector3(-2.34, 2.4, 0.42), 0.065, 0.065, 5.2, metal_frame_mat)
	for cy: float in [0.9, 2.3, 3.7]:
		_add_box(store_root, Vector3(-2.38, cy, 0.42), Vector3(0.14, 0.06, 0.17), metal_frame_mat)

	# CARTEL NEÓN TUBULAR 3D REALISTA `THE LAST / MAN / STANDING`
	# Montado en ligero ángulo (74°) sobre brazos metálicos salientes para que cada letra se lea nítidamente desde el menú
	_neon_sign = RealisticNeonSign3D.new()
	_neon_sign.name = "TheLastManStandingNeon"
	_neon_sign.position = Vector3(-2.12, 2.94, -1.68)
	_neon_sign.rotation_degrees = Vector3(0.0, 74.0, 0.0)
	_neon_sign.scale = Vector3(0.68, 0.68, 0.68)
	_neon_sign.enable_audio_buzz = true
	_neon_sign.cast_real_light = true
	_neon_sign.light_energy_base = 1.65
	_neon_sign.light_range = 5.6
	_neon_sign.play_startup_ignition = true
	store_root.add_child(_neon_sign)

	# Soportes de hierro anclando el bastidor del neón a la pared de ladrillo
	for by: float in [2.32, 3.56]:
		_add_box(store_root, Vector3(-2.30, by, -0.78), Vector3(0.32, 0.045, 0.045), metal_frame_mat)
		_add_box(store_root, Vector3(-2.34, by, -2.52), Vector3(0.26, 0.045, 0.045), metal_frame_mat)


func _build_urban_props() -> void:
	var props: Node3D = Node3D.new()
	props.name = "MenuAlleyProps"
	add_child(props)

	var trash_mat: Material = _make_gritty_mat(2, "shutter", Color(0.18, 0.20, 0.22, 1.0), Color(0.16, 0.08, 0.05, 1.0), 1.6, 0.70, 0.72, 0.34, 0.68)
	var bag_mat: StandardMaterial3D = _make_crinkled_bag_mat()
	var dumpster_mat: StandardMaterial3D = _make_pbr_standard_mat("dumpster", Color(0.56, 0.64, 0.58, 1.0), 0.38, 0.54, Vector3(1.2, 1.0, 1.0))
	var lid_mat: Material = _make_gritty_mat(2, "dock_concrete", Color(0.09, 0.10, 0.11, 1.0), Color(0.10, 0.06, 0.04, 1.0), 1.8, 0.55, 0.74, 0.26, 0.32)
	var pipe_mat: Material = _make_gritty_mat(2, "shutter", Color(0.17, 0.18, 0.19, 1.0), Color(0.20, 0.10, 0.05, 1.0), 1.5, 0.72, 0.68, 0.36, 0.78)
	var wood_mat: Material = _make_gritty_mat(1, "wainscot_wood", Color(0.52, 0.44, 0.36, 1.0), Color(0.12, 0.08, 0.05, 1.0), 0.85, 0.60, 0.62, 0.64, 0.04)
	var card_mat: StandardMaterial3D = _make_pbr_standard_mat("cardboard", Color(0.68, 0.64, 0.58, 1.0), 0.76, 0.02, Vector3(1.0, 1.0, 1.0))

	# 1. Botes metálicos acanalados con aros y bolsas arrugadas brillantes a la izquierda
	for bx: Vector3 in [Vector3(-2.02, 0.44, 1.88), Vector3(-1.90, 0.42, 1.12)]:
		_add_cylinder(props, bx, 0.30, 0.26, 0.88, trash_mat)
		_add_cylinder(props, bx + Vector3(0.0, 0.46, 0.0), 0.32, 0.32, 0.06, trash_mat)
		_add_cylinder(props, bx + Vector3(0.0, 0.16, 0.0), 0.305, 0.305, 0.04, pipe_mat)
		_add_cylinder(props, bx + Vector3(0.0, -0.18, 0.0), 0.285, 0.285, 0.04, pipe_mat)
	_add_sphere(props, Vector3(-1.56, 0.22, 1.48), 0.28, bag_mat)
	_add_sphere(props, Vector3(-1.72, 0.18, 2.24), 0.24, bag_mat)

	# 2. Contenedor metálico industrial PBR oxidado con costillas, bolsillos laterales y tapa entreabierta
	var dump_root: Node3D = Node3D.new()
	dump_root.position = Vector3(1.94, 0.0, -0.45)
	dump_root.rotation_degrees = Vector3(0.0, -4.0, 0.0)
	props.add_child(dump_root)
	_add_box(dump_root, Vector3(0.0, 0.60, 0.0), Vector3(1.04, 1.08, 1.88), dumpster_mat)
	# Refuerzos verticales y bolsillo lateral de carga
	_add_box(dump_root, Vector3(0.0, 1.15, 0.0), Vector3(1.10, 0.07, 1.94), pipe_mat)
	_add_box(dump_root, Vector3(-0.54, 0.60, 0.0), Vector3(0.06, 0.22, 0.42), pipe_mat)
	for dz: float in [-0.88, 0.88]:
		_add_box(dump_root, Vector3(-0.52, 0.60, dz), Vector3(0.06, 1.08, 0.08), pipe_mat)
		_add_cylinder(dump_root, Vector3(-0.36, 0.08, dz * 0.78), 0.08, 0.08, 0.08, pipe_mat)
	var lid: MeshInstance3D = _add_box(dump_root, Vector3(-0.08, 1.34, 0.0), Vector3(1.02, 0.06, 1.84), lid_mat)
	lid.rotation_degrees = Vector3(0.0, 0.0, 24.0)
	_add_sphere(dump_root, Vector3(-0.05, 1.06, 0.22), 0.28, bag_mat)
	_add_sphere(dump_root, Vector3(0.05, 1.02, -0.34), 0.26, bag_mat)

	# 3. Cajas de cartón mojadas PBR reales con solapas y cinta adhesiva (cero cubos planos)
	_add_cardboard_box_prop(props, Vector3(1.94, 0.0, 1.16), Vector3(0.66, 0.54, 0.60), -6.0, card_mat)
	_add_cardboard_box_prop(props, Vector3(2.04, 0.0, 1.84), Vector3(0.58, 0.42, 0.52), 16.0, card_mat)

	# 4. Pallet de madera PBR húmeda en primer plano derecho
	var pallet_fg: Node3D = Node3D.new()
	pallet_fg.position = Vector3(1.62, 0.06, 2.42)
	pallet_fg.rotation_degrees = Vector3(0.0, -18.0, 0.0)
	props.add_child(pallet_fg)
	for pi: int in range(5):
		_add_box(pallet_fg, Vector3(0.0, 0.04, -0.44 + float(pi) * 0.22), Vector3(1.12, 0.04, 0.14), wood_mat)
	for pj: int in range(3):
		_add_box(pallet_fg, Vector3(-0.44 + float(pj) * 0.44, 0.0, 0.0), Vector3(0.10, 0.08, 1.04), wood_mat)

	# Contenedor lejano y pallet apoyado a la izquierda en plano medio
	_add_box(props, Vector3(-2.02, 0.52, -5.8), Vector3(1.0, 1.04, 1.7), dumpster_mat)
	var p_lean: MeshInstance3D = _add_box(props, Vector3(-2.14, 0.48, -3.9), Vector3(0.12, 0.96, 1.12), wood_mat)
	p_lean.rotation_degrees = Vector3(0.0, 0.0, -14.0)

	# Tuberías industriales oxidadas y escalera de incendios en pared derecha
	_add_cylinder(props, Vector3(2.34, 2.6, 1.15), 0.085, 0.085, 5.6, pipe_mat)
	_add_cylinder(props, Vector3(2.36, 2.8, 0.62), 0.055, 0.055, 5.8, pipe_mat)
	for cy_r: float in [1.1, 2.6, 4.1]:
		_add_box(props, Vector3(2.38, cy_r, 1.15), Vector3(0.16, 0.06, 0.20), pipe_mat)
	_add_box(props, Vector3(2.12, 3.65, 1.45), Vector3(0.75, 0.08, 2.45), pipe_mat)
	for ri: int in range(6):
		_add_box(props, Vector3(1.78, 4.05, 0.38 + float(ri) * 0.42), Vector3(0.04, 0.80, 0.04), pipe_mat)
	_add_box(props, Vector3(1.78, 4.45, 1.45), Vector3(0.05, 0.05, 2.45), pipe_mat)


func _add_cardboard_box_prop(parent_node: Node3D, base_pos: Vector3, sz: Vector3, yaw_deg: float, mat: Material) -> void:
	var root: Node3D = Node3D.new()
	root.position = base_pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent_node.add_child(root)
	_add_box(root, Vector3(0.0, sz.y * 0.5, 0.0), sz, mat)
	# Solapas superiores ligeramente entreabiertas para silueta realista de caja de cartón mojada
	var flap_l: MeshInstance3D = _add_box(root, Vector3(-sz.x * 0.26, sz.y + 0.015, 0.0), Vector3(sz.x * 0.48, 0.025, sz.z * 0.96), mat)
	flap_l.rotation_degrees = Vector3(0.0, 0.0, 7.0)
	var flap_r: MeshInstance3D = _add_box(root, Vector3(sz.x * 0.26, sz.y + 0.012, 0.0), Vector3(sz.x * 0.48, 0.025, sz.z * 0.96), mat)
	flap_r.rotation_degrees = Vector3(0.0, 0.0, -4.0)


func _build_streetlight_and_horizon() -> void:
	var lamp_root: Node3D = Node3D.new()
	lamp_root.name = "MenuBackStreetlight"
	add_child(lamp_root)

	var pole_mat: Material = _make_gritty_mat(2, "shutter", Color(0.11, 0.12, 0.14, 1.0), Color(0.14, 0.08, 0.05, 1.0), 1.4, 0.65, 0.72, 0.34, 0.80)
	_add_cylinder(lamp_root, Vector3(-1.35, 2.65, -10.4), 0.06, 0.085, 5.3, pole_mat)
	var arm: MeshInstance3D = _add_box(lamp_root, Vector3(-0.72, 5.22, -10.4), Vector3(1.38, 0.07, 0.07), pole_mat)
	arm.rotation_degrees = Vector3(0.0, 0.0, 8.0)

	var bulb_mat: StandardMaterial3D = StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.95, 0.98, 1.0, 1.0)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(0.74, 0.88, 1.0, 1.0)
	bulb_mat.emission_energy_multiplier = 7.5
	_add_sphere(lamp_root, Vector3(-0.08, 5.26, -10.4), 0.13, bulb_mat)

	# Halo volumétrico suave alrededor de la farola en la lluvia
	var halo_shader: Shader = load(HALO_SHADER_PATH) as Shader
	if halo_shader != null:
		var qm: QuadMesh = QuadMesh.new()
		qm.size = Vector2(3.4, 3.4)
		var hm: ShaderMaterial = ShaderMaterial.new()
		hm.shader = halo_shader
		hm.set_shader_parameter(&"halo_color", Color(0.64, 0.80, 0.94, 1.0))
		hm.set_shader_parameter(&"intensity", 0.44)
		hm.set_shader_parameter(&"softness", 2.5)
		var h_mi: MeshInstance3D = MeshInstance3D.new()
		h_mi.mesh = qm
		h_mi.material_override = hm
		h_mi.position = Vector3(-0.08, 5.22, -10.3)
		h_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp_root.add_child(h_mi)

	# LUZ 2: SpotLight frío de la farola iluminando el centro lluvioso, charcos y silueta del protagonista
	var street_spot: SpotLight3D = SpotLight3D.new()
	street_spot.position = Vector3(-0.08, 5.10, -10.2)
	street_spot.look_at_from_position(street_spot.position, Vector3(0.10, 0.4, -1.6), Vector3.UP)
	street_spot.light_color = Color(0.66, 0.82, 0.98, 1.0)
	street_spot.light_energy = 7.2
	street_spot.spot_range = 20.0
	street_spot.spot_angle = 44.0
	street_spot.spot_attenuation = 1.25
	street_spot.shadow_enabled = false
	lamp_root.add_child(street_spot)

	# LUZ 3: Acento cálido lejano sutil en el fondo del callejón (profundidad noir)
	var warm_far: OmniLight3D = OmniLight3D.new()
	warm_far.position = Vector3(1.05, 1.85, -13.0)
	warm_far.light_color = Color(1.0, 0.56, 0.28, 1.0)
	warm_far.light_energy = 1.35
	warm_far.omni_range = 6.5
	warm_far.omni_attenuation = 1.65
	warm_far.shadow_enabled = false
	lamp_root.add_child(warm_far)


func _build_hero_character() -> void:
	_hero_visual_root = Node3D.new()
	_hero_visual_root.name = "VisualRoot"
	_hero_visual_root.position = Vector3(0.88, 0.0, 1.46)
	_hero_visual_root.rotation_degrees = Vector3(0.0, 16.0, 0.0)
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

	# LUZ 4: Contraluz neutro-frío perfilando con detalle la espalda, chaqueta mojada y hombros del protagonista
	var hero_back_rim: OmniLight3D = OmniLight3D.new()
	hero_back_rim.name = "HeroStreetRimLight"
	hero_back_rim.position = Vector3(0.68, 2.05, 0.55)
	hero_back_rim.light_color = Color(0.76, 0.86, 0.96, 1.0)
	hero_back_rim.light_energy = 1.48
	hero_back_rim.omni_range = 3.8
	hero_back_rim.omni_attenuation = 1.42
	hero_back_rim.shadow_enabled = false
	add_child(hero_back_rim)


func _build_rain_and_splashes() -> void:
	var streak_shader: Shader = load(RAIN_STREAK_SHADER_PATH) as Shader

	var rain: GPUParticles3D = GPUParticles3D.new()
	rain.name = "MenuRainParticles"
	rain.position = Vector3(0.0, 5.8, -1.8)
	rain.amount = 200 if _is_low_perf else 480
	rain.lifetime = 0.65
	rain.preprocess = 0.65
	rain.visibility_aabb = AABB(Vector3(-8.0, -7.0, -14.0), Vector3(16.0, 12.0, 22.0))

	var rain_mat: Material
	if streak_shader != null:
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = streak_shader
		smat.set_shader_parameter(&"streak_color", Color(0.72, 0.86, 0.94, 0.30))
		smat.set_shader_parameter(&"tilt_x", 0.085)
		rain_mat = smat
	else:
		var fmat: StandardMaterial3D = StandardMaterial3D.new()
		fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fmat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		fmat.albedo_color = Color(0.72, 0.86, 0.92, 0.22)
		rain_mat = fmat

	var streak: QuadMesh = QuadMesh.new()
	streak.size = Vector2(0.010, 0.52)
	streak.material = rain_mat
	rain.draw_pass_1 = streak

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(4.0, 0.5, 9.0)
	pmat.direction = Vector3(0.085, -1.0, 0.02).normalized()
	pmat.spread = 1.6
	pmat.initial_velocity_min = 15.5
	pmat.initial_velocity_max = 20.5
	pmat.gravity = Vector3(0.0, -5.0, 0.0)
	rain.process_material = pmat
	add_child(rain)

	var mist: GPUParticles3D = GPUParticles3D.new()
	mist.name = "MenuRainGroundSplashes"
	mist.position = Vector3(0.0, 0.03, -0.8)
	mist.amount = 38 if _is_low_perf else 100
	mist.lifetime = 0.24
	mist.preprocess = 0.24
	mist.visibility_aabb = AABB(Vector3(-6.0, -1.0, -8.0), Vector3(12.0, 2.5, 16.0))

	var drop_sh: Shader = load("res://shaders/rain_droplet_pearl.gdshader") as Shader
	var gm_mat: Material
	if drop_sh != null:
		var sm_d: ShaderMaterial = ShaderMaterial.new()
		sm_d.shader = drop_sh
		sm_d.set_shader_parameter(&"drop_color", Color(0.74, 0.92, 0.96, 0.52))
		sm_d.set_shader_parameter(&"opacity", 0.85)
		gm_mat = sm_d
	else:
		var fb_d: StandardMaterial3D = StandardMaterial3D.new()
		fb_d.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb_d.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb_d.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fb_d.albedo_color = Color(0.72, 0.88, 0.86, 0.22)
		gm_mat = fb_d
	var gm_mesh: QuadMesh = QuadMesh.new()
	gm_mesh.size = Vector2(0.024, 0.030)
	gm_mesh.material = gm_mat
	mist.draw_pass_1 = gm_mesh

	var gm_proc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	gm_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	gm_proc.emission_box_extents = Vector3(3.0, 0.02, 5.2)
	gm_proc.direction = Vector3(0.0, 1.0, 0.0)
	gm_proc.spread = 54.0
	gm_proc.initial_velocity_min = 0.55
	gm_proc.initial_velocity_max = 1.25
	gm_proc.gravity = Vector3(0.0, -9.8, 0.0)
	mist.process_material = gm_proc
	add_child(mist)


func _build_reflection_probe() -> void:
	var probe: ReflectionProbe = ReflectionProbe.new()
	probe.name = "MenuAlleyReflectionProbe"
	probe.position = Vector3(0.0, 2.8, -2.5)
	probe.size = Vector3(9.5, 8.5, 26.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 1.68
	probe.max_distance = 22.0
	probe.box_projection = true
	probe.interior = false
	add_child(probe)


func _make_wet_asphalt_material() -> Material:
	var sh: Shader = load(WET_ASPHALT_SHADER_PATH) as Shader
	if sh == null:
		return _make_pbr_standard_mat("asphalt", Color(0.24, 0.28, 0.32, 1.0), 0.18, 0.08, Vector3(4.0, 14.0, 1.0))
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/asphalt_albedo.jpg"))
	mat.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/asphalt_normal.png"))
	mat.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/asphalt_orm.png"))
	mat.set_shader_parameter(&"use_textures", true)
	mat.set_shader_parameter(&"texture_scale", 0.42)
	mat.set_shader_parameter(&"normal_strength", 1.50)
	mat.set_shader_parameter(&"asphalt_dry_color", Color(0.32, 0.34, 0.37, 1.0))
	mat.set_shader_parameter(&"asphalt_wet_color", Color(0.12, 0.14, 0.16, 1.0))
	mat.set_shader_parameter(&"puddle_coverage", 0.38)
	mat.set_shader_parameter(&"puddle_sharpness", 8.2)
	mat.set_shader_parameter(&"rain_ripple_strength", 0.40)
	mat.set_shader_parameter(&"rain_speed", 2.85)
	mat.set_shader_parameter(&"parallax_depth", 0.022)
	return mat


func _make_wet_brick_material() -> Material:
	var sh: Shader = load(WET_BRICK_SHADER_PATH) as Shader
	if sh == null:
		return _make_pbr_standard_mat("brick", Color(0.28, 0.22, 0.20, 1.0), 0.42, 0.05, Vector3(8.0, 3.0, 1.0))
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"albedo_tex", load("res://assets/textures/pbr/brick_albedo.jpg"))
	mat.set_shader_parameter(&"normal_tex", load("res://assets/textures/pbr/brick_normal.png"))
	mat.set_shader_parameter(&"orm_tex", load("res://assets/textures/pbr/brick_orm.png"))
	mat.set_shader_parameter(&"use_textures", true)
	mat.set_shader_parameter(&"texture_scale", 0.72)
	mat.set_shader_parameter(&"normal_strength", 1.55)
	mat.set_shader_parameter(&"wall_tint", Color(0.26, 0.22, 0.21, 1.0))
	mat.set_shader_parameter(&"wetness", 0.74)
	mat.set_shader_parameter(&"parallax_depth", 0.026)
	return mat


func _make_gritty_mat(mode: int, tex_prefix: String, base_col: Color, wear_col: Color, uv_sc: float, grime: float, wet: float, rough: float, met: float) -> Material:
	var sh: Shader = load(GRITTY_SHADER_PATH) as Shader
	if sh == null:
		return _make_pbr_standard_mat(tex_prefix, base_col, rough, met, Vector3(uv_sc, uv_sc, 1.0))
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter(&"surface_mode", mode)
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % tex_prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % tex_prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % tex_prefix) as Texture2D
	if alb != null and nrm != null and orm != null:
		mat.set_shader_parameter(&"albedo_tex", alb)
		mat.set_shader_parameter(&"normal_tex", nrm)
		mat.set_shader_parameter(&"orm_tex", orm)
		mat.set_shader_parameter(&"use_textures", true)
		mat.set_shader_parameter(&"normal_strength", 1.38)
	mat.set_shader_parameter(&"base_color", base_col)
	mat.set_shader_parameter(&"wear_color", wear_col)
	mat.set_shader_parameter(&"uv_scale", uv_sc)
	mat.set_shader_parameter(&"rust_grime", grime)
	mat.set_shader_parameter(&"wetness", wet)
	mat.set_shader_parameter(&"base_roughness", rough)
	mat.set_shader_parameter(&"base_metallic", met)
	mat.set_shader_parameter(&"parallax_depth", 0.015)
	return mat


func _make_pbr_standard_mat(tex_prefix: String, tint: Color, rough: float, metal: float, uv_sc: Vector3) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = tint
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % tex_prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % tex_prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % tex_prefix) as Texture2D
	if alb != null:
		m.albedo_texture = alb
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 1.25
	if orm != null:
		m.ao_enabled = true
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.76
	m.clearcoat_enabled = true
	m.clearcoat = 0.34
	m.clearcoat_roughness = 0.16
	m.uv1_scale = uv_sc
	return m


func _make_crinkled_bag_mat() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.032, 0.038, 0.044, 1.0)
	var nrm: Texture2D = load("res://assets/textures/pbr/asphalt_normal.png") as Texture2D
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 1.6
	m.roughness = 0.14
	m.metallic = 0.08
	m.metallic_specular = 0.90
	m.uv1_scale = Vector3(3.2, 3.2, 1.0)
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
