class_name AlleyAtmosphereBuilder
extends Node3D
## Construye y gestiona la atmósfera nocturna lluviosa de "El Callejón":
## - Cartel neón `BirraVerde` con brillo emisivo y luz verde sobre persiana metálica.
## - Farola fría de contraluz al fondo con haz de niebla volumétrico simulado.
## - Props urbanos mojados (botes de basura, bolsas negras brillantes, contenedor metálico, cajas, pallets, tuberías y escalera de incendios).
## - Lluvia 3D ligera siguiendo al jugador + ReflectionProbe.
## - Salpicaduras físicas de agua/spray (`GPUParticles3D`) en cada golpe conectado y caída en charcos.

@export var player_path: NodePath
@export var enemies_container_path: NodePath

var _player: Node3D = null
var _enemies_container: Node = null
var _rain_particles: GPUParticles3D = null
var _rain_bg_particles: GPUParticles3D = null
var _neon_sign: RealisticNeonSign3D = null
var _lightning_light: DirectionalLight3D = null
var _next_lightning_time: float = 9.5
var _lightning_flash: float = 0.0
var _time: float = 0.0

## Simulación física real de gotas de lluvia chocando con suelo, mesas, cajas, contenedores y personajes (ondas + gotas rebotando)
var _rain_ripple_pool: Array[Dictionary] = []
var _rain_ripple_cursor: int = 0
var _rain_drop_pool: Array[Dictionary] = []
var _rain_drop_cursor: int = 0
var _rain_sim_accum: float = 0.0

## Ondas interactivas en el agua cristalina del suelo cuando el jugador o los NPCs caminan/pisan/caen en charcos
var _floor_water_mat: ShaderMaterial = null
var _foot_ripples: Array[Dictionary] = []
var _foot_ripple_cursor: int = 0
var _player_wake_accum: float = 0.0
var _player_last_pos: Vector3 = Vector3.ZERO

var _splash_mesh: QuadMesh = null
var _splash_mat: Material = null
var _splash_pool: Array[CPUParticles3D] = []
var _splash_pool_idx: int = 0
var _is_low_perf: bool = false


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_player = get_node_or_null(player_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path)

	_prepare_splash_assets()
	_build_segmented_alley_walls_and_dark_corridors()
	_build_stealth_routes_and_cover()
	_build_logo_neon_storefront()
	_build_back_streetlight_and_horizon()
	_build_urban_wet_props()
	_build_reflection_probe()
	_build_rain_system()
	_init_physical_rain_droplet_sim()
	_init_floor_foot_ripples()
	_hook_combat_splashes()

	var neon_pos: Vector3 = _neon_sign.global_position if _neon_sign != null else Vector3(-4.84, 4.35, 1.6)
	SoundManager.start_alley_ambience(neon_pos, Vector3(0.0, 1.4, -38.5))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	_time += delta

	# Seguir suavemente al jugador con las capas de lluvia y actualizar simulación física de gotas chocando con suelo/objetos/luchadores
	if _player != null and is_instance_valid(_player):
		var p_pos: Vector3 = _player.global_position
		if _rain_particles != null:
			_rain_particles.global_position = p_pos + Vector3(0.0, 5.4, -1.2)
		if _rain_bg_particles != null:
			_rain_bg_particles.global_position = p_pos + Vector3(0.0, 6.2, -3.5)

	_update_physical_rain_droplet_sim(delta)
	_update_floor_foot_ripples(delta)

	# Relámpago lejano ocasional iluminando dramáticamente el callejón bajo tormenta
	if _lightning_light != null:
		if _time >= _next_lightning_time:
			_lightning_flash = 1.0
			_next_lightning_time = _time + randf_range(13.5, 24.0)
		if _lightning_flash > 0.01:
			_lightning_flash = move_toward(_lightning_flash, 0.0, delta * 3.4)
			var pulse_l: float = _lightning_flash * (0.65 + 0.35 * absf(sin(_time * 42.0)))
			_lightning_light.light_energy = pulse_l * 2.8
		else:
			_lightning_light.light_energy = 0.0


func _prepare_splash_assets() -> void:
	var drop_sh: Shader = load("res://shaders/rain_droplet_pearl.gdshader") as Shader
	if drop_sh != null:
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = drop_sh
		sm.set_shader_parameter(&"drop_color", Color(0.78, 0.94, 0.98, 0.78))
		sm.set_shader_parameter(&"opacity", 0.92)
		_splash_mat = sm
	else:
		var fb: StandardMaterial3D = StandardMaterial3D.new()
		fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fb.albedo_color = Color(0.82, 0.94, 0.92, 0.72)
		_splash_mat = fb

	_splash_mesh = QuadMesh.new()
	_splash_mesh.size = Vector2(0.048, 0.056)
	_splash_mesh.material = _splash_mat

	_splash_pool.clear()
	_splash_pool_idx = 0
	var pool_count: int = 5 if _is_low_perf else 8
	for i: int in range(pool_count):
		var p: CPUParticles3D = CPUParticles3D.new()
		p.name = "AlleySplashPool_%d" % i
		p.one_shot = true
		p.explosiveness = 0.92
		p.amount = 14 if _is_low_perf else 24
		p.lifetime = 0.44
		p.gravity = Vector3(0.0, -11.5, 0.0)
		p.scale_amount_min = 0.55
		p.scale_amount_max = 1.25
		p.damping_min = 1.2
		p.damping_max = 2.4
		p.mesh = _splash_mesh
		p.emitting = false
		add_child(p)
		_splash_pool.append(p)


## Dispara un estallido físico de gotas de agua/spray desde el pool (cero compilación de shaders en combate).
func spawn_impact_splash(world_pos: Vector3, spray_dir: Vector3, intensity: float = 1.0, ground_puddle: bool = false) -> void:
	if _splash_pool.is_empty():
		return
	var particles: CPUParticles3D = _splash_pool[_splash_pool_idx]
	_splash_pool_idx = (_splash_pool_idx + 1) % _splash_pool.size()
	if not is_instance_valid(particles):
		return

	var dir_n: Vector3 = spray_dir.normalized() if spray_dir.length_squared() > 0.01 else Vector3.UP
	particles.lifetime = 0.48 if ground_puddle else 0.40
	if ground_puddle:
		particles.direction = Vector3(0.0, 1.0, 0.0)
		particles.spread = 72.0
		particles.initial_velocity_min = 1.8 * intensity
		particles.initial_velocity_max = 4.2 * intensity
		particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		particles.emission_ring_radius = 0.34
		particles.emission_ring_inner_radius = 0.08
		particles.emission_ring_height = 0.05
	else:
		particles.direction = (dir_n + Vector3(0.0, 0.35, 0.0)).normalized()
		particles.spread = 48.0
		particles.initial_velocity_min = 2.4 * intensity
		particles.initial_velocity_max = 5.8 * intensity
		particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		particles.emission_sphere_radius = 0.14

	particles.global_position = world_pos
	particles.restart()
	particles.emitting = true


func _hook_combat_splashes() -> void:
	if _player != null:
		_connect_fighter_splashes(_player)
	if _enemies_container != null:
		for child: Node in _enemies_container.get_children():
			_connect_fighter_splashes(child)
		_enemies_container.child_entered_tree.connect(_connect_fighter_splashes)


func _connect_fighter_splashes(node: Node) -> void:
	if not (node is Node3D):
		return
	var fighter: Node3D = node as Node3D
	var combat: CombatComponent = fighter.get_node_or_null("Components/CombatComponent") as CombatComponent
	if combat == null:
		return

	if not combat.hit_received.is_connected(_on_any_hit_received.bind(fighter)):
		combat.hit_received.connect(_on_any_hit_received.bind(fighter))
	if not combat.state_changed.is_connected(_on_any_state_changed.bind(fighter)):
		combat.state_changed.connect(_on_any_state_changed.bind(fighter))

	var stickman: ProceduralStickmanAnimator = fighter.get_node_or_null("VisualRoot/StickmanAnimator") as ProceduralStickmanAnimator
	if stickman != null and not stickman.footstep_planted.is_connected(_on_fighter_footstep.bind(fighter)):
		stickman.footstep_planted.connect(_on_fighter_footstep.bind(fighter))


func _on_fighter_footstep(is_left: bool, intensity: float, fighter: Node3D) -> void:
	if not is_instance_valid(fighter):
		return
	var foot_pos: Vector3 = fighter.global_position + Vector3(0.0, 0.04, 0.0)
	if fighter.has_method(&"get_socket_global_position"):
		var s_var: Variant = fighter.call(&"get_socket_global_position", &"foot_l" if is_left else &"foot_r")
		if s_var is Vector3:
			foot_pos = s_var as Vector3
			foot_pos.y = fighter.global_position.y + 0.04
	if intensity >= 0.14:
		spawn_foot_water_ripple(foot_pos, clampf(0.55 + intensity * 0.60, 0.55, 1.25))
	if intensity >= 0.22:
		var vol_adj: float = lerpf(-9.0, 2.5, clampf(intensity / 1.35, 0.0, 1.0))
		SoundManager.play_sfx_3d(&"footstep_wet", foot_pos, vol_adj, 1.0, 95)
	if intensity < 0.58:
		return
	if _is_low_perf and fighter != _player:
		return
	spawn_impact_splash(foot_pos, Vector3.UP, clampf(intensity * 0.52, 0.35, 0.85), true)


func _on_any_hit_received(attacker: Node3D, attack_data: AttackData, hp_dmg: float, _st_dmg: float, was_blocked: bool, victim: Node3D) -> void:
	if not is_instance_valid(victim):
		return
	var hit_h: float = 1.38 if (attack_data != null and attack_data.attack_height == CombatEnums.AttackHeight.HIGH) else 1.05
	var pos: Vector3 = victim.global_position + Vector3(0.0, hit_h, 0.0)
	var dir: Vector3 = Vector3.UP
	if attacker != null and is_instance_valid(attacker):
		dir = (victim.global_position - attacker.global_position).normalized()
	var intensity: float = 0.65 if was_blocked else clampf(0.85 + hp_dmg * 0.032, 0.85, 1.95)
	spawn_impact_splash(pos, dir, intensity, false)
	# Pequeña salpicadura en el charco bajo los pies en golpes fuertes
	if not was_blocked and hp_dmg >= 14.0:
		spawn_impact_splash(victim.global_position + Vector3(0.0, 0.06, 0.0), Vector3.UP, 0.85, true)


func _on_any_state_changed(_old_state: CombatEnums.CombatState, new_state: CombatEnums.CombatState, fighter: Node3D) -> void:
	if not is_instance_valid(fighter):
		return
	if new_state in [CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.DEAD]:
		spawn_foot_water_ripple(fighter.global_position, 1.45)
		spawn_impact_splash(fighter.global_position + Vector3(0.0, 0.08, 0.0), Vector3.UP, 1.45, true)
		SoundManager.play_sfx_3d(&"body_fall_wet", fighter.global_position + Vector3(0.0, 0.15, 0.0), 0.0, 1.0, 140)


func _build_logo_neon_storefront() -> void:
	var store_root: Node3D = Node3D.new()
	store_root.name = "LogoNeonStorefront"
	add_child(store_root)

	# Materiales PBR texturizados de fachada (persiana corrugada real y metal húmedo envejecido)
	var dark_metal: Material = _make_gritty_alley_mat(2, Color(0.16, 0.18, 0.20, 1.0), Color(0.18, 0.10, 0.05, 1.0), 1.2, 0.65, 0.74, 0.32, 0.78)
	var shutter_mat: StandardMaterial3D = _make_pbr_prop_mat("shutter", Color(0.66, 0.70, 0.72, 1.0), 0.30, 0.72, Vector3(1.6, 1.4, 1.0))

	# Persiana metálica cerrada corrugada en la pared izquierda (x = -4.92, z = 1.6)
	_add_box(store_root, Vector3(-4.92, 1.55, 1.6), Vector3(0.18, 3.1, 4.4), shutter_mat)
	# Marco, cajón superior y barra de refuerzo de la persiana
	_add_box(store_root, Vector3(-4.74, 3.16, 1.6), Vector3(0.46, 0.16, 4.58), dark_metal)
	_add_box(store_root, Vector3(-4.84, 1.55, 3.84), Vector3(0.18, 3.16, 0.14), dark_metal)
	_add_box(store_root, Vector3(-4.84, 1.55, -0.64), Vector3(0.18, 3.16, 0.14), dark_metal)

	# CARTEL OFICIAL 3D TUBULAR `THE LAST / MAN / STANDING` reemplazando el antiguo BirraVerde
	_neon_sign = RealisticNeonSign3D.new()
	_neon_sign.name = "TheLastManStandingAlleyNeon"
	_neon_sign.position = Vector3(-4.84, 4.46, 1.6)
	_neon_sign.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	_neon_sign.scale = Vector3(0.92, 0.92, 0.92)
	_neon_sign.enable_audio_buzz = true
	_neon_sign.cast_real_light = true
	_neon_sign.light_energy_base = 3.2
	_neon_sign.light_range = 10.5
	_neon_sign.play_startup_ignition = false
	store_root.add_child(_neon_sign)

	# Rejilla de ventilación texturizada a la izquierda (primer plano)
	_add_box(store_root, Vector3(-4.90, 2.85, 6.2), Vector3(0.22, 1.15, 2.1), dark_metal)
	_add_box(store_root, Vector3(-4.78, 2.85, 6.2), Vector3(0.06, 1.00, 1.95), shutter_mat)

	# Puerta metálica lateral interactiva del callejón (comparte el mismo sistema `InteractiveDoor` en todos los Stages)
	var alley_door: InteractiveDoor = InteractiveDoor.new()
	alley_door.name = "AlleySideServiceDoor"
	alley_door.door_width = 1.08
	alley_door.door_height = 2.24
	alley_door.swing_sign = -1.0
	alley_door.door_color = Color(0.16, 0.19, 0.18, 1.0)
	alley_door.frame_color = Color(0.09, 0.10, 0.11, 1.0)
	alley_door.position = Vector3(-4.92, 0.0, -8.5)
	alley_door.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	store_root.add_child(alley_door)


func _build_back_streetlight_and_horizon() -> void:
	var lamp_root: Node3D = Node3D.new()
	lamp_root.name = "BackStreetlight"
	add_child(lamp_root)

	var pole_mat: Material = _make_gritty_alley_mat(2, Color(0.18, 0.20, 0.23, 1.0), Color(0.20, 0.12, 0.06, 1.0), 1.4, 0.60, 0.72, 0.34, 0.78)
	var bulb_mat: StandardMaterial3D = StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(0.92, 0.97, 1.0, 1.0)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(0.72, 0.88, 1.0, 1.0)
	bulb_mat.emission_energy_multiplier = 6.0

	# Poste curvo de farola al fondo derecho proyectando contraluz hacia el centro
	_add_cylinder(lamp_root, Vector3(4.35, 3.7, -14.2), 0.09, 0.11, 7.4, pole_mat)
	_add_box(lamp_root, Vector3(3.15, 7.35, -14.2), Vector3(2.5, 0.10, 0.10), pole_mat)
	var hood_mi: MeshInstance3D = _add_box(lamp_root, Vector3(2.05, 7.22, -14.2), Vector3(0.55, 0.14, 0.30), pole_mat)
	hood_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bulb_mi: MeshInstance3D = _add_sphere(lamp_root, Vector3(2.05, 7.12, -14.2), 0.16, bulb_mat)
	bulb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Foco frío de contraluz focalizado en la farola del fondo (pozo dramático de luz sin inundar el callejón)
	var back_light: SpotLight3D = SpotLight3D.new()
	back_light.name = "StreetlightBackKey"
	back_light.position = Vector3(2.05, 7.05, -14.2)
	back_light.rotation_degrees = Vector3(-84.0, 0.0, 0.0)
	back_light.light_color = Color(0.70, 0.86, 1.0, 1.0)
	back_light.light_energy = 9.0
	back_light.spot_range = 16.5
	back_light.spot_attenuation = 1.40
	back_light.spot_angle = 52.0
	back_light.spot_angle_attenuation = 1.65
	back_light.shadow_enabled = false
	back_light.distance_fade_enabled = true
	back_light.distance_fade_begin = 28.0
	back_light.distance_fade_length = 6.0
	lamp_root.add_child(back_light)

	# Cono de luz volumétrico con calado profundo y bordes completamente difuminados + halo en bombilla
	_add_soft_bulb_halo(lamp_root, Vector3(2.05, 7.12, -14.15), Color(0.66, 0.84, 1.0, 1.0), 2.5, 0.34)
	_add_feathered_light_cone(lamp_root, Vector3(2.05, 7.05, -14.2), 0.16, 3.25, 7.0, Color(0.64, 0.82, 1.0, 1.0), 0.30, 3.45)

	# Faroles murales físicos 3D alineados con StreetLampSouth, StreetLampCenter y StreetLampNorth
	_add_wall_streetlamp(lamp_root, Vector3(-4.95, 4.75, 11.2), 1.0, Color(1.0, 0.76, 0.44, 1.0), pole_mat)
	_add_wall_streetlamp(lamp_root, Vector3(4.95, 4.75, -1.5), -1.0, Color(0.68, 0.86, 1.0, 1.0), pole_mat)
	_add_wall_streetlamp(lamp_root, Vector3(-4.95, 5.05, -11.8), 1.0, Color(1.0, 0.72, 0.40, 1.0), pole_mat)

	# Luz industrial compacta de salida de emergencia con cristal texturizado y jaula metálica
	var exit_box_mat: StandardMaterial3D = _make_pbr_prop_mat("window", Color(0.95, 0.30, 0.18, 1.0), 0.26, 0.10, Vector3(1.0, 1.0, 1.0))
	exit_box_mat.emission_enabled = true
	exit_box_mat.emission = Color(0.95, 0.22, 0.12, 1.0)
	exit_box_mat.emission_energy_multiplier = 1.65
	_add_box(lamp_root, Vector3(4.90, 3.15, 7.6), Vector3(0.18, 0.28, 0.62), pole_mat)
	var exit_glow: MeshInstance3D = _add_box(lamp_root, Vector3(4.80, 3.15, 7.6), Vector3(0.06, 0.18, 0.48), exit_box_mat)
	exit_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Edificio de ladrillo PBR oscuro cerrando el horizonte detrás del pasillo oscuro norte (deja ver la luna llena)
	var bg_bldg_mat: StandardMaterial3D = _make_pbr_prop_mat("brick", Color(0.14, 0.18, 0.24, 1.0), 0.78, 0.04, Vector3(11.0, 4.6, 1.0))
	_add_box(lamp_root, Vector3(0.0, 5.2, -48.0), Vector3(18.0, 10.4, 2.0), bg_bldg_mat)

	# Faroles adicionales a lo largo del callejón ampliado (Patio de Carga y Plaza Norte)
	_add_wall_streetlamp(lamp_root, Vector3(4.95, 4.85, -18.5), -1.0, Color(0.68, 0.86, 1.0, 1.0), pole_mat)
	_add_wall_streetlamp(lamp_root, Vector3(-4.95, 4.95, -31.5), 1.0, Color(1.0, 0.76, 0.44, 1.0), pole_mat)
	var mid_spot: SpotLight3D = SpotLight3D.new()
	mid_spot.name = "StreetLampMidNorth"
	mid_spot.position = Vector3(3.75, 4.68, -18.5)
	mid_spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mid_spot.light_color = Color(0.72, 0.88, 1.0, 1.0)
	mid_spot.light_energy = 7.0
	mid_spot.spot_range = 13.5
	mid_spot.spot_angle = 56.0
	mid_spot.shadow_enabled = false
	lamp_root.add_child(mid_spot)

	var north_plaza_spot: SpotLight3D = SpotLight3D.new()
	north_plaza_spot.name = "StreetLampNorthPlaza"
	north_plaza_spot.position = Vector3(-3.75, 4.80, -31.5)
	north_plaza_spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	north_plaza_spot.light_color = Color(1.0, 0.76, 0.46, 1.0)
	north_plaza_spot.light_energy = 7.4
	north_plaza_spot.spot_range = 14.0
	north_plaza_spot.spot_angle = 56.0
	north_plaza_spot.shadow_enabled = false
	lamp_root.add_child(north_plaza_spot)

	# Señal luminosa verde de SALIDA SIGILOSA sobre el arco del fondo norte (Z = -40.4)
	var exit_sign_mat: StandardMaterial3D = StandardMaterial3D.new()
	exit_sign_mat.albedo_color = Color(0.28, 0.96, 0.56, 1.0)
	exit_sign_mat.emission_enabled = true
	exit_sign_mat.emission = Color(0.22, 0.96, 0.54, 1.0)
	exit_sign_mat.emission_energy_multiplier = 2.8
	_add_box(lamp_root, Vector3(0.0, 4.28, -40.42), Vector3(1.45, 0.34, 0.14), pole_mat)
	_add_box(lamp_root, Vector3(0.0, 4.28, -40.34), Vector3(1.25, 0.22, 0.04), exit_sign_mat)
	var exit_lbl: Label3D = Label3D.new()
	exit_lbl.text = "SALIDA"
	exit_lbl.font_size = 44
	exit_lbl.modulate = Color(0.86, 1.0, 0.92, 1.0)
	exit_lbl.position = Vector3(0.0, 4.28, -40.28)
	lamp_root.add_child(exit_lbl)

	# Ventana iluminada cálida con textura PBR de cristales/marcos (sin bloque plano amarillo)
	var warm_win_mat: StandardMaterial3D = _make_pbr_prop_mat("window", Color(0.92, 0.78, 0.56, 1.0), 0.22, 0.10, Vector3(1.0, 1.0, 1.0))
	var win_alb: Texture2D = load("res://assets/textures/pbr/window_albedo.jpg") as Texture2D
	warm_win_mat.emission_enabled = true
	warm_win_mat.emission = Color(0.94, 0.66, 0.34, 1.0)
	if win_alb != null:
		warm_win_mat.emission_texture = win_alb
	warm_win_mat.emission_energy_multiplier = 1.35
	_add_box(lamp_root, Vector3(4.88, 2.9, -6.8), Vector3(0.14, 1.35, 0.92), warm_win_mat)


func _add_soft_bulb_halo(parent_node: Node3D, pos: Vector3, glow_col: Color, halo_size: float, intensity: float) -> void:
	var grad: Gradient = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	grad.colors = PackedColorArray([
		Color(glow_col.r, glow_col.g, glow_col.b, intensity),
		Color(glow_col.r, glow_col.g, glow_col.b, intensity * 0.28),
		Color(glow_col.r, glow_col.g, glow_col.b, 0.0),
	])
	var gtex: GradientTexture2D = GradientTexture2D.new()
	gtex.gradient = grad
	gtex.fill = GradientTexture2D.FILL_RADIAL
	gtex.fill_from = Vector2(0.5, 0.5)
	gtex.fill_to = Vector2(1.0, 0.5)
	gtex.width = 64
	gtex.height = 64

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = gtex

	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(halo_size, halo_size)
	qm.material = mat
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = qm
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mi)


func _add_wall_streetlamp(parent_node: Node3D, wall_pos: Vector3, inward_sign: float, glow_col: Color, metal_mat: Material) -> void:
	# Base mural + brazo metálico + pantalla industrial + foco brillante + halo suave sin cono geométrico sólido
	_add_box(parent_node, wall_pos + Vector3(inward_sign * 0.06, 0.0, 0.0), Vector3(0.12, 0.34, 0.24), metal_mat)
	_add_box(parent_node, wall_pos + Vector3(inward_sign * 0.62, 0.14, 0.0), Vector3(1.15, 0.07, 0.07), metal_mat)
	var head_x: float = wall_pos.x + inward_sign * 1.15
	var hood: MeshInstance3D = _add_cylinder(parent_node, Vector3(head_x, wall_pos.y + 0.02, wall_pos.z), 0.12, 0.30, 0.16, metal_mat)
	hood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var bulb_m: StandardMaterial3D = StandardMaterial3D.new()
	bulb_m.albedo_color = Color(1.0, 0.98, 0.94, 1.0)
	bulb_m.emission_enabled = true
	bulb_m.emission = glow_col
	bulb_m.emission_energy_multiplier = 5.5
	var bulb: MeshInstance3D = _add_sphere(parent_node, Vector3(head_x, wall_pos.y - 0.10, wall_pos.z), 0.13, bulb_m)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_soft_bulb_halo(parent_node, Vector3(head_x, wall_pos.y - 0.14, wall_pos.z), glow_col, 1.35, 0.26)
	# Cono de luz volumétrico profundamente calado y difuminado (bordes invisibles + fade automático cerca de la cámara)
	_add_feathered_light_cone(parent_node, Vector3(head_x, wall_pos.y - 0.12, wall_pos.z), 0.14, 2.45, 4.65, glow_col, 0.27, 3.55)


func _add_feathered_light_cone(parent_node: Node3D, top_pos: Vector3, top_r: float, bot_r: float, height: float, glow_col: Color, intensity_val: float, softness: float) -> void:
	FogBeam.add(parent_node, top_pos, top_pos + Vector3.DOWN * height, rad_to_deg(atan2(bot_r, height)), glow_col, 130.0)
	var sh: Shader = load("res://shaders/volumetric_light_cone.gdshader") as Shader
	if sh == null:
		return
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"beam_color", glow_col)
	sm.set_shader_parameter(&"intensity", intensity_val)
	sm.set_shader_parameter(&"edge_softness", softness)
	sm.set_shader_parameter(&"vertical_falloff", 1.48)
	sm.set_shader_parameter(&"mist_amount", 0.32)
	sm.set_shader_parameter(&"near_cam_fade_start", 1.6)
	sm.set_shader_parameter(&"near_cam_fade_end", 4.8)

	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = height
	cm.radial_segments = 24
	cm.rings = 6
	cm.cap_top = false
	cm.cap_bottom = false
	cm.material = sm

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = cm
	mi.position = top_pos - Vector3(0.0, height * 0.5, 0.0)
	mi.add_to_group(&"fake_light_cone") # SettingsManager lo oculta cuando hay niebla volumétrica real
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(mi)


func _build_urban_wet_props() -> void:
	var props_root: Node3D = Node3D.new()
	props_root.name = "UrbanWetProps"
	add_child(props_root)

	var trash_can_mat: Material = _make_gritty_alley_mat(2, Color(0.24, 0.28, 0.32, 1.0), Color(0.22, 0.11, 0.06, 1.0), 0.72, 0.65, 0.65, 0.38, 0.62)
	var trash_bag_mat: StandardMaterial3D = _make_wet_mat(Color(0.03, 0.035, 0.04, 1.0), 0.14, 0.12)
	var bag_nrm: Texture2D = load("res://assets/textures/pbr/asphalt_normal.png") as Texture2D
	if bag_nrm != null:
		trash_bag_mat.normal_enabled = true
		trash_bag_mat.normal_texture = bag_nrm
		trash_bag_mat.normal_scale = 1.5
		trash_bag_mat.uv1_scale = Vector3(3.0, 3.0, 1.0)
	var dumpster_mat: StandardMaterial3D = _make_pbr_prop_mat("dumpster", Color(0.62, 0.70, 0.64, 1.0), 0.40, 0.56, Vector3(1.3, 1.0, 1.0))
	var cardboard_mat: StandardMaterial3D = _make_pbr_prop_mat("cardboard", Color(0.74, 0.70, 0.64, 1.0), 0.76, 0.02, Vector3(1.0, 1.0, 1.0))
	var wood_pallet_mat: Material = _make_gritty_alley_mat(1, Color(0.62, 0.52, 0.42, 1.0), Color(0.16, 0.11, 0.07, 1.0), 0.75, 0.60, 0.58, 0.64, 0.04)
	var pipe_mat: Material = _make_gritty_alley_mat(2, Color(0.22, 0.24, 0.26, 1.0), Color(0.22, 0.11, 0.06, 1.0), 0.75, 0.64, 0.60, 0.34, 0.78)

	# LADO IZQUIERDO: 2 botes de basura + bolsas negras mojadas (con colisión real para lluvia y físicas)
	_add_cylinder(props_root, Vector3(-4.35, 0.46, 6.8), 0.32, 0.27, 0.92, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.35, 0.94, 6.8), 0.34, 0.34, 0.07, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.30, 0.46, 7.65), 0.32, 0.27, 0.92, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.30, 0.94, 7.65), 0.34, 0.34, 0.07, trash_can_mat)
	_add_prop_collider(props_root, Vector3(-4.32, 0.48, 7.22), Vector3(0.72, 0.96, 1.56))
	_add_sphere(props_root, Vector3(-4.22, 0.26, 5.95), 0.32, trash_bag_mat)
	_add_sphere(props_root, Vector3(-4.48, 0.22, 5.42), 0.26, trash_bag_mat)

	# LADO DERECHO: Contenedor metálico (Dumpster) con tapa abierta + cajas mojadas + pallet de madera (con colisión real)
	_add_box(props_root, Vector3(4.25, 0.62, 2.4), Vector3(1.15, 1.24, 2.3), dumpster_mat)
	var lid: MeshInstance3D = _add_box(props_root, Vector3(4.55, 1.38, 2.4), Vector3(1.15, 0.09, 2.26), trash_bag_mat)
	lid.rotation_degrees = Vector3(0.0, 0.0, -34.0)
	_add_prop_collider(props_root, Vector3(4.25, 0.66, 2.4), Vector3(1.20, 1.32, 2.34))
	_add_sphere(props_root, Vector3(4.15, 1.20, 2.1), 0.34, trash_bag_mat)
	_add_sphere(props_root, Vector3(4.18, 1.18, 2.7), 0.30, trash_bag_mat)

	# Cajas de cartón mojadas al lado del dumpster
	_add_box(props_root, Vector3(4.25, 0.28, 4.45), Vector3(0.68, 0.56, 0.65), cardboard_mat)
	var tilted_box: MeshInstance3D = _add_box(props_root, Vector3(4.05, 0.24, 5.18), Vector3(0.62, 0.48, 0.58), cardboard_mat)
	tilted_box.rotation_degrees = Vector3(0.0, 14.0, 0.0)
	_add_prop_collider(props_root, Vector3(4.18, 0.28, 4.82), Vector3(0.84, 0.56, 1.44))

	# Pallet de madera mojada en primer plano derecho
	for s: int in range(4):
		_add_box(props_root, Vector3(3.95, 0.13, 6.0 + float(s) * 0.32), Vector3(1.15, 0.04, 0.20), wood_pallet_mat)
	_add_box(props_root, Vector3(3.52, 0.06, 6.48), Vector3(0.12, 0.10, 1.18), wood_pallet_mat)
	_add_box(props_root, Vector3(4.38, 0.06, 6.48), Vector3(0.12, 0.10, 1.18), wood_pallet_mat)
	_add_prop_collider(props_root, Vector3(3.95, 0.08, 6.48), Vector3(1.16, 0.16, 1.22))

	# Tuberías industriales verticales en ambas paredes
	for z_pipe: float in [-11.5, -4.2, 0.8, 5.4]:
		_add_cylinder(props_root, Vector3(4.86, 3.6, z_pipe), 0.075, 0.075, 7.2, pipe_mat)
		_add_cylinder(props_root, Vector3(-4.86, 3.6, z_pipe - 1.2), 0.065, 0.065, 7.2, pipe_mat)

	# Escalera de incendios metálica elevada en la pared derecha
	var fire_escape_y: float = 4.55
	_add_box(props_root, Vector3(4.25, fire_escape_y, 1.8), Vector3(1.35, 0.09, 3.8), pipe_mat)
	_add_box(props_root, Vector3(3.60, fire_escape_y + 0.55, 1.8), Vector3(0.06, 0.06, 3.8), pipe_mat)
	for post_i: int in range(5):
		_add_box(props_root, Vector3(3.60, fire_escape_y + 0.32, 0.0 + float(post_i) * 0.90), Vector3(0.06, 0.64, 0.06), pipe_mat)

	# Ventanas PBR reales en ambas paredes
	var win_mat: StandardMaterial3D = _make_pbr_prop_mat("window", Color(0.76, 0.80, 0.86, 1.0), 0.24, 0.12, Vector3(1.0, 1.0, 1.0))
	for wz: float in [-9.0, -3.5, 4.5]:
		_add_box(props_root, Vector3(-4.90, 5.2, wz), Vector3(0.14, 1.65, 1.15), win_mat)
		_add_box(props_root, Vector3(4.90, 5.2, wz - 1.0), Vector3(0.14, 1.65, 1.15), win_mat)

	# Rejillas de alcantarilla con columnas de vapor nocturno y neblina rasante en el callejón
	var grate_mat: Material = _make_gritty_alley_mat(2, Color(0.07, 0.075, 0.08, 1.0), Color(0.14, 0.07, 0.04, 1.0), 2.0, 0.78, 0.75, 0.36, 0.80)
	_add_box(props_root, Vector3(-2.6, 0.015, 1.2), Vector3(0.75, 0.03, 0.75), grate_mat)
	_add_box(props_root, Vector3(2.2, 0.015, -10.5), Vector3(0.75, 0.03, 0.75), grate_mat)
	_spawn_alley_mist(props_root, "SewerSteam_Near", Vector3(-2.6, 0.15, 1.2), Color(0.32, 0.62, 0.48, 0.14), 1.4, 0.48)
	_spawn_alley_mist(props_root, "SewerSteam_Far", Vector3(2.2, 0.15, -10.5), Color(0.42, 0.56, 0.70, 0.15), 1.8, 0.52)
	_spawn_alley_mist(props_root, "GroundAlleyFog", Vector3(0.0, 0.35, -3.5), Color(0.24, 0.36, 0.44, 0.11), 6.2, 0.18)

	# Luz direccional de relámpago lejano ocasional (sin sombra para cero costo GPU)
	_lightning_light = DirectionalLight3D.new()
	_lightning_light.name = "DistantStormLightning"
	_lightning_light.rotation_degrees = Vector3(-48.0, 26.0, 0.0)
	_lightning_light.light_color = Color(0.70, 0.84, 1.0, 1.0)
	_lightning_light.light_energy = 0.0
	_lightning_light.shadow_enabled = false
	props_root.add_child(_lightning_light)


func _make_gritty_alley_mat(mode: int, base_col: Color, wear_col: Color, uv_sc: float, grime: float, wet: float, rough: float, met: float) -> Material:
	var sh: Shader = load("res://shaders/gritty_industrial_surface.gdshader") as Shader
	if sh == null:
		return _make_wet_mat(base_col, rough, met)
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"surface_mode", mode)
	var prefix: String = "wainscot_wood" if mode == 1 else "dock_concrete"
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % prefix) as Texture2D
	if alb != null and nrm != null and orm != null:
		sm.set_shader_parameter(&"albedo_tex", alb)
		sm.set_shader_parameter(&"normal_tex", nrm)
		sm.set_shader_parameter(&"orm_tex", orm)
		sm.set_shader_parameter(&"use_textures", true)
		sm.set_shader_parameter(&"normal_strength", 1.35)
	sm.set_shader_parameter(&"base_color", base_col)
	sm.set_shader_parameter(&"wear_color", wear_col)
	sm.set_shader_parameter(&"uv_scale", uv_sc)
	sm.set_shader_parameter(&"rust_grime", grime)
	sm.set_shader_parameter(&"wetness", wet)
	sm.set_shader_parameter(&"base_roughness", rough)
	sm.set_shader_parameter(&"base_metallic", met)
	sm.set_shader_parameter(&"parallax_depth", 0.018 if not _is_low_perf else 0.008)
	return sm


func _spawn_alley_mist(parent_node: Node3D, node_name: String, pos: Vector3, col: Color, spread_m: float, rise_speed: float) -> void:
	var sh: Shader = load("res://shaders/atmosphere_fog_wisps.gdshader") as Shader
	if sh == null:
		return
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.name = node_name
	gp.amount = 6 if _is_low_perf else 16
	gp.lifetime = 4.4
	gp.preprocess = 3.0
	gp.position = pos
	gp.visibility_aabb = AABB(Vector3(-spread_m - 2.0, -1.0, -spread_m - 2.0), Vector3(spread_m * 2.0 + 4.0, 7.0, spread_m * 2.0 + 4.0))

	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"mist_color", col)
	sm.set_shader_parameter(&"drift_speed", 0.22)

	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(1.4 + spread_m * 0.45, 1.3 + spread_m * 0.35)
	qm.material = sm
	gp.draw_pass_1 = qm

	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(spread_m * 0.45, 0.2, spread_m * 0.45)
	pm.direction = Vector3(0.18, 1.0, 0.08).normalized()
	pm.spread = 32.0
	pm.initial_velocity_min = rise_speed * 0.65
	pm.initial_velocity_max = rise_speed * 1.25
	pm.gravity = Vector3(0.0, 0.06, 0.0)
	gp.process_material = pm
	parent_node.add_child(gp)


func _build_reflection_probe() -> void:
	if _is_low_perf:
		return
	var probe: ReflectionProbe = ReflectionProbe.new()
	probe.name = "AlleyReflectionProbe"
	probe.position = Vector3(0.0, 2.4, -10.0)
	probe.origin_offset = Vector3(0.0, -1.1, 0.0)
	probe.size = Vector3(13.0, 9.5, 66.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 2.35
	probe.max_distance = 28.0
	probe.box_projection = true
	probe.interior = false
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	add_child.call_deferred(probe)


func _build_rain_system() -> void:
	var streak_shader: Shader = load("res://shaders/rain_streak.gdshader") as Shader

	# Capa 1: Lluvia cercana/media fina con estela difuminada y ángulo coherente al viento nocturno
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "NightRainParticles"
	_rain_particles.amount = 180 if _is_low_perf else 420
	_rain_particles.lifetime = 0.68
	_rain_particles.preprocess = 0.68
	_rain_particles.visibility_aabb = AABB(Vector3(-12.0, -8.0, -12.0), Vector3(24.0, 14.0, 24.0))

	var rain_mat: Material = null
	if streak_shader != null:
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = streak_shader
		smat.set_shader_parameter(&"streak_color", Color(0.74, 0.88, 0.95, 0.34))
		smat.set_shader_parameter(&"tilt_x", 0.095)
		rain_mat = smat
	else:
		var fallback_mat: StandardMaterial3D = StandardMaterial3D.new()
		fallback_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fallback_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fallback_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		fallback_mat.albedo_color = Color(0.70, 0.84, 0.90, 0.24)
		rain_mat = fallback_mat

	var streak: QuadMesh = QuadMesh.new()
	streak.size = Vector2(0.011, 0.56)
	streak.material = rain_mat
	_rain_particles.draw_pass_1 = streak

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(6.8, 0.6, 8.5)
	pmat.direction = Vector3(0.095, -1.0, 0.04).normalized()
	pmat.spread = 1.6
	pmat.initial_velocity_min = 16.0
	pmat.initial_velocity_max = 21.0
	pmat.gravity = Vector3(0.0, -5.0, 0.0)
	_rain_particles.process_material = pmat
	add_child(_rain_particles)

	# Capa 2 (Escritorio): Cortina lejana de lluvia atmosférica para profundidad parallax entre farolas y edificios
	if not _is_low_perf and streak_shader != null:
		_rain_bg_particles = GPUParticles3D.new()
		_rain_bg_particles.name = "NightRainCurtainBG"
		_rain_bg_particles.amount = 140
		_rain_bg_particles.lifetime = 0.82
		_rain_bg_particles.preprocess = 0.82
		_rain_bg_particles.visibility_aabb = AABB(Vector3(-16.0, -10.0, -18.0), Vector3(32.0, 18.0, 36.0))

		var bg_mat: ShaderMaterial = ShaderMaterial.new()
		bg_mat.shader = streak_shader
		bg_mat.set_shader_parameter(&"streak_color", Color(0.56, 0.74, 0.86, 0.17))
		bg_mat.set_shader_parameter(&"tilt_x", 0.105)
		var bg_quad: QuadMesh = QuadMesh.new()
		bg_quad.size = Vector2(0.018, 0.74)
		bg_quad.material = bg_mat
		_rain_bg_particles.draw_pass_1 = bg_quad

		var bg_pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
		bg_pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		bg_pmat.emission_box_extents = Vector3(11.0, 1.0, 14.0)
		bg_pmat.direction = Vector3(0.105, -1.0, 0.045).normalized()
		bg_pmat.spread = 2.0
		bg_pmat.initial_velocity_min = 14.0
		bg_pmat.initial_velocity_max = 18.5
		bg_pmat.gravity = Vector3(0.0, -3.5, 0.0)
		_rain_bg_particles.process_material = bg_pmat
		add_child(_rain_bg_particles)

	if _player != null:
		var p_pos: Vector3 = _player.global_position
		_rain_particles.global_position = p_pos + Vector3(0.0, 5.4, -1.2)
		if _rain_bg_particles != null:
			_rain_bg_particles.global_position = p_pos + Vector3(0.0, 6.2, -3.5)


## Inicializa el pool ligero (cero GC) de ondas circulares en charcos y gotas redondas rebotando sobre suelo, objetos y personajes.
func _init_physical_rain_droplet_sim() -> void:
	_rain_ripple_pool.clear()
	_rain_drop_pool.clear()

	var ripple_sh: Shader = load("res://shaders/rain_puddle_ripple.gdshader") as Shader
	var drop_sh: Shader = load("res://shaders/rain_droplet_pearl.gdshader") as Shader
	var ripple_count: int = 18 if _is_low_perf else 36
	var drop_count: int = 28 if _is_low_perf else 64

	if ripple_sh != null:
		var r_quad: QuadMesh = QuadMesh.new()
		r_quad.size = Vector2(0.28, 0.28)
		for i: int in range(ripple_count):
			var rmat: ShaderMaterial = ShaderMaterial.new()
			rmat.shader = ripple_sh
			rmat.set_shader_parameter(&"ripple_color", Color(0.72, 0.80, 0.86, 1.0))
			rmat.set_shader_parameter(&"progress", 1.0)
			rmat.set_shader_parameter(&"alpha_scale", 0.16)
			var rmi: MeshInstance3D = MeshInstance3D.new()
			rmi.name = "RainRipple_%d" % i
			rmi.mesh = r_quad
			rmi.material_override = rmat
			rmi.visible = false
			rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(rmi)
			_rain_ripple_pool.append({
				"mesh": rmi,
				"mat": rmat,
				"age": 99.0,
				"dur": 0.48,
			})

	if drop_sh != null:
		var d_quad: QuadMesh = QuadMesh.new()
		d_quad.size = Vector2(0.028, 0.036)
		for j: int in range(drop_count):
			var dmat: ShaderMaterial = ShaderMaterial.new()
			dmat.shader = drop_sh
			dmat.set_shader_parameter(&"drop_color", Color(0.84, 0.96, 1.0, 0.88))
			dmat.set_shader_parameter(&"opacity", 0.0)
			var dmi: MeshInstance3D = MeshInstance3D.new()
			dmi.name = "RainBounceDrop_%d" % j
			dmi.mesh = d_quad
			dmi.material_override = dmat
			dmi.visible = false
			dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(dmi)
			_rain_drop_pool.append({
				"mesh": dmi,
				"mat": dmat,
				"pos": Vector3.ZERO,
				"vel": Vector3.ZERO,
				"age": 99.0,
				"dur": 0.30,
			})


## Simula gotas físicas de lluvia cayendo y colisionando contra charcos, mesas, cajas, contenedores y los propios personajes.
func _update_physical_rain_droplet_sim(delta: float) -> void:
	# 1. Actualizar ondas circulares activas
	for r_entry: Dictionary in _rain_ripple_pool:
		var age: float = float(r_entry["age"])
		var dur: float = float(r_entry["dur"])
		if age < dur:
			age += delta
			r_entry["age"] = age
			var rmi: MeshInstance3D = r_entry["mesh"] as MeshInstance3D
			var rmat: ShaderMaterial = r_entry["mat"] as ShaderMaterial
			if age >= dur:
				rmi.visible = false
			else:
				rmat.set_shader_parameter(&"progress", clampf(age / dur, 0.0, 1.0))

	# 2. Actualizar física balística de las gotas rebotando (gravedad real + desvanecimiento)
	for d_entry: Dictionary in _rain_drop_pool:
		var age_d: float = float(d_entry["age"])
		var dur_d: float = float(d_entry["dur"])
		if age_d < dur_d:
			age_d += delta
			d_entry["age"] = age_d
			var dmi: MeshInstance3D = d_entry["mesh"] as MeshInstance3D
			var dmat: ShaderMaterial = d_entry["mat"] as ShaderMaterial
			if age_d >= dur_d:
				dmi.visible = false
			else:
				var vel: Vector3 = (d_entry["vel"] as Vector3) + Vector3(0.0, -9.8, 0.0) * delta
				var pos: Vector3 = (d_entry["pos"] as Vector3) + vel * delta
				d_entry["vel"] = vel
				d_entry["pos"] = pos
				dmi.global_position = pos
				var fade_d: float = 1.0 - smoothstep(0.35, 1.0, age_d / dur_d)
				dmat.set_shader_parameter(&"opacity", fade_d)

	# 3. Lanzar rayos de impacto de lluvia contra suelo, objetos (mesas/cajas/contenedores) y luchadores (Capas 1|2|3|8 = 15)
	if _player == null or not is_instance_valid(_player) or not is_inside_tree():
		return
	var w3d: World3D = get_world_3d()
	var dss: PhysicsDirectSpaceState3D = w3d.direct_space_state if w3d != null else null
	if dss == null:
		return

	_rain_sim_accum += delta
	var spawn_step: float = 0.055 if _is_low_perf else 0.032
	if _rain_sim_accum < spawn_step:
		return
	_rain_sim_accum = 0.0

	var center: Vector3 = _player.global_position
	var rays_per_tick: int = 3 if _is_low_perf else 5
	var rain_dir: Vector3 = Vector3(0.095, -1.0, 0.04).normalized()

	for k: int in range(rays_per_tick):
		var sample_xz: Vector3
		if k == 0 and randf() < 0.55:
			# Rayo focalizado alrededor del jugador para que las gotas repiquen visiblemente sobre cabeza/hombros y suelo inmediato
			sample_xz = center + Vector3(randf_range(-0.42, 0.42), 0.0, randf_range(-0.42, 0.42))
		elif k == 1:
			# Zona frontal cercana en el campo visual directo de la cámara (charcos, mesas y cajas delante del jugador)
			sample_xz = center + Vector3(randf_range(-3.6, 3.6), 0.0, randf_range(-6.5, -1.2))
		else:
			sample_xz = center + Vector3(randf_range(-4.8, 4.8), 0.0, randf_range(-12.5, 2.2))

		var ray_from: Vector3 = Vector3(sample_xz.x, center.y + 4.8, sample_xz.z) - rain_dir * 0.5
		var ray_to: Vector3 = ray_from + rain_dir * 6.5
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to, 15)
		var hit: Dictionary = dss.intersect_ray(q)
		if hit.is_empty():
			continue

		var h_pos: Vector3 = hit["position"] as Vector3
		var h_norm: Vector3 = (hit["normal"] as Vector3).normalized()
		var h_col: Variant = hit.get("collider", null)
		var hit_fighter: bool = (h_col is CharacterBody3D)

		if hit_fighter:
			# Gota rebotando físicamente sobre la cabeza, hombros o espalda del personaje
			_spawn_rain_bounce_droplets(h_pos + h_norm * 0.025, h_norm, 3, 1.35)
		elif h_norm.y >= 0.55:
			# Onda circular real sobre el charco, mesa, caja o tapa de contenedor + micro-gotas rebotando hacia arriba
			var is_floor_puddle: bool = (h_pos.y < center.y + 0.16)
			var rip_scale: float = randf_range(0.85, 1.45) if is_floor_puddle else randf_range(0.48, 0.80)
			_spawn_rain_ripple(h_pos + h_norm * 0.018, h_norm, rip_scale)
			_spawn_rain_bounce_droplets(h_pos + h_norm * 0.025, h_norm, 2 if is_floor_puddle else 3, 1.25 if is_floor_puddle else 1.50)


func _spawn_rain_ripple(world_pos: Vector3, normal: Vector3, scale_mult: float) -> void:
	if _rain_ripple_pool.is_empty():
		return
	var entry: Dictionary = _rain_ripple_pool[_rain_ripple_cursor]
	_rain_ripple_cursor = (_rain_ripple_cursor + 1) % _rain_ripple_pool.size()
	var rmi: MeshInstance3D = entry["mesh"] as MeshInstance3D
	var rmat: ShaderMaterial = entry["mat"] as ShaderMaterial
	entry["age"] = 0.0
	entry["dur"] = randf_range(0.34, 0.52)

	# Alinear plano del Quad con la normal real de la superficie impactada (charco horizontal o tapa inclinada)
	var up_n: Vector3 = normal.normalized()
	var ref_x: Vector3 = Vector3.RIGHT if absf(up_n.x) < 0.85 else Vector3.FORWARD
	var x_ax: Vector3 = up_n.cross(ref_x).normalized()
	var y_ax: Vector3 = x_ax.cross(up_n).normalized()
	rmi.global_transform = Transform3D(Basis(x_ax, y_ax, up_n).scaled(Vector3.ONE * scale_mult), world_pos)

	# Teñir levemente la onda con el neón verde si cae cerca del cartel
	var near_neon: bool = _neon_sign != null and world_pos.distance_squared_to(_neon_sign.global_position) < 42.0
	var r_col: Color = Color(0.62, 0.92, 0.78, 1.0) if near_neon else Color(0.78, 0.84, 0.88, 1.0)
	rmat.set_shader_parameter(&"ripple_color", r_col)
	rmat.set_shader_parameter(&"progress", 0.0)
	rmi.visible = true


func _init_floor_foot_ripples() -> void:
	_foot_ripples.clear()
	_foot_ripple_cursor = 0
	for _i: int in range(8):
		_foot_ripples.append({"pos": Vector2.ZERO, "age": 99.0, "dur": 0.92, "strength": 0.0})
	if _player != null and is_instance_valid(_player):
		_player_last_pos = _player.global_position
	var parent_env: Node = get_parent()
	if parent_env != null:
		var floor_mi: MeshInstance3D = parent_env.get_node_or_null("Floor/MeshInstance3D") as MeshInstance3D
		if floor_mi != null:
			var m: Material = floor_mi.get_active_material(0)
			if m is ShaderMaterial:
				_floor_water_mat = m as ShaderMaterial
			var floors: Array[MeshInstance3D] = [floor_mi]
			PlanarReflection.attach(self, floors, 0.0)


func spawn_foot_water_ripple(world_pos: Vector3, strength: float = 0.95) -> void:
	if _floor_water_mat == null or _foot_ripples.is_empty():
		return
	var entry: Dictionary = _foot_ripples[_foot_ripple_cursor]
	_foot_ripple_cursor = (_foot_ripple_cursor + 1) % _foot_ripples.size()
	entry["pos"] = Vector2(world_pos.x, world_pos.z)
	entry["age"] = 0.0
	entry["dur"] = clampf(0.72 + strength * 0.28, 0.70, 1.20)
	entry["strength"] = clampf(strength, 0.35, 1.50)


func _update_floor_foot_ripples(delta: float) -> void:
	if _floor_water_mat == null or _foot_ripples.is_empty():
		return
	# Estela sutil al desplazarse/esquivar por los charcos del callejón
	if _player != null and is_instance_valid(_player):
		var cur_p: Vector3 = _player.global_position
		var moved: float = Vector2(cur_p.x - _player_last_pos.x, cur_p.z - _player_last_pos.z).length()
		_player_last_pos = cur_p
		if moved > 0.008 and cur_p.y < 0.25:
			_player_wake_accum += delta
			if _player_wake_accum >= 0.24:
				_player_wake_accum = 0.0
				spawn_foot_water_ripple(cur_p, clampf(0.55 + moved * 3.8, 0.55, 1.10))
		else:
			_player_wake_accum = 0.14

	for i: int in range(_foot_ripples.size()):
		var r: Dictionary = _foot_ripples[i]
		var age: float = float(r["age"])
		var dur: float = float(r["dur"])
		var pname: StringName = StringName("foot_ripple_%d" % i)
		if age < dur:
			age += delta
			r["age"] = age
			if age >= dur:
				_floor_water_mat.set_shader_parameter(pname, Vector4.ZERO)
			else:
				var p2: Vector2 = r["pos"] as Vector2
				_floor_water_mat.set_shader_parameter(pname, Vector4(p2.x, p2.y, clampf(age / dur, 0.0, 1.0), float(r["strength"])))


func _spawn_rain_bounce_droplets(world_pos: Vector3, normal: Vector3, count: int, speed_mult: float) -> void:
	if _rain_drop_pool.is_empty():
		return
	for _i: int in range(count):
		var entry: Dictionary = _rain_drop_pool[_rain_drop_cursor]
		_rain_drop_cursor = (_rain_drop_cursor + 1) % _rain_drop_pool.size()
		var dmi: MeshInstance3D = entry["mesh"] as MeshInstance3D
		var dmat: ShaderMaterial = entry["mat"] as ShaderMaterial
		entry["age"] = 0.0
		entry["dur"] = randf_range(0.18, 0.30)
		entry["pos"] = world_pos
		var spread_v: Vector3 = Vector3(randf_range(-0.85, 0.85), randf_range(0.9, 1.75), randf_range(-0.85, 0.85))
		entry["vel"] = (normal * 0.85 + spread_v).normalized() * randf_range(1.1, 2.2) * speed_mult
		dmi.global_position = world_pos
		dmi.scale = Vector3.ONE * randf_range(0.75, 1.25)
		dmat.set_shader_parameter(&"opacity", 0.95)
		dmi.visible = true


func _make_pbr_prop_mat(tex_prefix: String, tint: Color, rough: float, metal: float, uv_sc: Vector3) -> StandardMaterial3D:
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
	m.uv1_scale = uv_sc
	return m


## Construye los muros segmentados del callejón ampliado (60m), los 4 pasillos TOTALMENTE OSCUROS
## con paredes invisibles solo para el jugador (Layer 7 / PlayerBlocker) para que los NPCs emerjan
## desde la oscuridad sin aparecer de la nada, y el sellado perimetral completo anti-parkour.
func _build_segmented_alley_walls_and_dark_corridors() -> void:
	var walls_root: Node3D = Node3D.new()
	walls_root.name = "AlleyWallsAndDarkCorridors"
	add_child(walls_root)

	var brick_mat: Material = _make_wet_brick_wall_mat()
	var black_void_mat: StandardMaterial3D = StandardMaterial3D.new()
	black_void_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black_void_mat.albedo_color = Color(0.004, 0.005, 0.007, 1.0)
	black_void_mat.roughness = 1.0
	black_void_mat.metallic = 0.0
	var dark_trim_mat: Material = _make_gritty_alley_mat(2, Color(0.06, 0.07, 0.08, 1.0), Color(0.04, 0.04, 0.05, 1.0), 1.2, 0.72, 0.70, 0.65, 0.45)

	var wall_h: float = 10.0
	var wall_t: float = 1.0

	# MURO OESTE (x = -5.5) con 2 huecos para pasillos oscuros: Z = -2.8 (ancho 2.8m) y Z = -25.0 (ancho 2.8m)
	_add_alley_wall_box(walls_root, "WestWall_Seg1", Vector3(-5.5, wall_h * 0.5, 9.8), Vector3(wall_t, wall_h, 22.4), brick_mat)
	_add_alley_wall_box(walls_root, "WestWall_Seg2", Vector3(-5.5, wall_h * 0.5, -13.9), Vector3(wall_t, wall_h, 19.4), brick_mat)
	_add_alley_wall_box(walls_root, "WestWall_Seg3", Vector3(-5.5, wall_h * 0.5, -33.95), Vector3(wall_t, wall_h, 15.1), brick_mat)
	_add_alley_wall_box(walls_root, "WestWall_Head_WS", Vector3(-5.5, 6.8, -2.8), Vector3(wall_t, 6.4, 2.85), brick_mat)
	_add_alley_wall_box(walls_root, "WestWall_Head_WN", Vector3(-5.5, 6.8, -25.0), Vector3(wall_t, 6.4, 2.85), brick_mat)

	# MURO ESTE (x = +5.5) con 1 hueco para pasillo oscuro: Z = -14.0 (ancho 2.8m)
	_add_alley_wall_box(walls_root, "EastWall_Seg1", Vector3(5.5, wall_h * 0.5, 4.2), Vector3(wall_t, wall_h, 33.6), brick_mat)
	_add_alley_wall_box(walls_root, "EastWall_Seg2", Vector3(5.5, wall_h * 0.5, -28.45), Vector3(wall_t, wall_h, 26.1), brick_mat)
	_add_alley_wall_box(walls_root, "EastWall_Head_EM", Vector3(5.5, 6.8, -14.0), Vector3(wall_t, 6.4, 2.85), brick_mat)

	# MURO NORTE (z = -41.0) con 1 hueco central para pasillo oscuro norte / salida: X = 0.0 (ancho 3.6m)
	_add_alley_wall_box(walls_root, "NorthWall_W", Vector3(-3.9, wall_h * 0.5, -41.0), Vector3(4.2, wall_h, wall_t), brick_mat)
	_add_alley_wall_box(walls_root, "NorthWall_E", Vector3(3.9, wall_h * 0.5, -41.0), Vector3(4.2, wall_h, wall_t), brick_mat)
	_add_alley_wall_box(walls_root, "NorthWall_Head", Vector3(0.0, 6.9, -41.0), Vector3(3.7, 6.2, wall_t), brick_mat)

	# 4 PASILLOS TOTALMENTE OSCUROS DE APARICIÓN DE NPCs (con pared invisible PlayerBlocker en Layer 7):
	_build_dark_spawn_corridor(walls_root, "DarkCorridor_WestSouth", Vector3(-5.0, 0.0, -2.8), Vector3(-1.0, 0.0, 0.0), 2.8, 3.6, 6.4, black_void_mat, dark_trim_mat)
	_build_dark_spawn_corridor(walls_root, "DarkCorridor_EastMid", Vector3(5.0, 0.0, -14.0), Vector3(1.0, 0.0, 0.0), 2.8, 3.6, 6.4, black_void_mat, dark_trim_mat)
	_build_dark_spawn_corridor(walls_root, "DarkCorridor_WestNorth", Vector3(-5.0, 0.0, -25.0), Vector3(-1.0, 0.0, 0.0), 2.8, 3.6, 6.4, black_void_mat, dark_trim_mat)
	_build_dark_spawn_corridor(walls_root, "DarkCorridor_NorthExit", Vector3(0.0, 0.0, -40.5), Vector3(0.0, 0.0, -1.0), 3.6, 3.8, 6.8, black_void_mat, dark_trim_mat)

	# SELLADO ANTI-BUGGING PERIMETRAL Y TECHO INVISIBLE (el jugador jamás podrá saltar fuera ni atravesar paredes)
	_add_invisible_boundary(walls_root, "AlleyBoundary_WestTop", Vector3(-5.25, 13.5, -10.0), Vector3(0.6, 8.0, 66.0))
	_add_invisible_boundary(walls_root, "AlleyBoundary_EastTop", Vector3(5.25, 13.5, -10.0), Vector3(0.6, 8.0, 66.0))
	_add_invisible_boundary(walls_root, "AlleyBoundary_SouthTop", Vector3(0.0, 10.0, 21.3), Vector3(13.0, 16.0, 0.8))
	_add_invisible_boundary(walls_root, "AlleyBoundary_NorthTop", Vector3(0.0, 13.5, -40.8), Vector3(13.0, 8.0, 0.8))
	_add_invisible_boundary(walls_root, "AlleyBoundary_SkyCap", Vector3(0.0, 14.5, -10.0), Vector3(14.0, 0.6, 68.0))


## Construye un túnel/pasillo completamente oscuro integrado al muro + pared invisible exclusiva para el jugador (Layer 7).
func _build_dark_spawn_corridor(
	parent_node: Node3D,
	corridor_name: String,
	mouth_pos: Vector3,
	into_dir: Vector3,
	opening_w: float,
	opening_h: float,
	depth: float,
	black_mat: Material,
	frame_mat: Material
) -> void:
	var root: Node3D = Node3D.new()
	root.name = corridor_name
	root.position = mouth_pos
	var yaw: float = atan2(into_dir.x, into_dir.z)
	root.rotation = Vector3(0.0, yaw, 0.0)
	parent_node.add_child(root)

	# En coordenadas locales del corredor: +Z es hacia adentro de la oscuridad, X es el ancho
	var half_w: float = opening_w * 0.5
	var t: float = 0.28

	# Suelo firme dentro del pasillo para que los NPCs caminen/corran sin caer al vacío
	_add_dark_corridor_slab(root, "Floor", Vector3(0.0, -0.25, depth * 0.5), Vector3(opening_w + 1.2, 0.50, depth + 1.0), black_mat, 1)
	# Techo y paredes totalmente negras (UNSHADED -> oscuridad absoluta)
	_add_dark_corridor_slab(root, "Ceiling", Vector3(0.0, opening_h + 0.16, depth * 0.5), Vector3(opening_w + 1.0, 0.32, depth + 0.8), black_mat, 1)
	_add_dark_corridor_slab(root, "LeftWall", Vector3(-half_w - t * 0.5, opening_h * 0.5, depth * 0.5), Vector3(t, opening_h + 0.2, depth + 0.6), black_mat, 1)
	_add_dark_corridor_slab(root, "RightWall", Vector3(half_w + t * 0.5, opening_h * 0.5, depth * 0.5), Vector3(t, opening_h + 0.2, depth + 0.6), black_mat, 1)
	_add_dark_corridor_slab(root, "BackVoidWall", Vector3(0.0, opening_h * 0.5, depth), Vector3(opening_w + 0.8, opening_h + 0.4, 0.35), black_mat, 1)

	# Marco industrial oscuro en la boca del callejón + telón negro profundo al fondo (a 3.0m) para efecto pozo de sombra
	_add_box(root, Vector3(-half_w - 0.08, opening_h * 0.5, 0.08), Vector3(0.18, opening_h + 0.12, 0.28), frame_mat)
	_add_box(root, Vector3(half_w + 0.08, opening_h * 0.5, 0.08), Vector3(0.18, opening_h + 0.12, 0.28), frame_mat)
	_add_box(root, Vector3(0.0, opening_h + 0.08, 0.08), Vector3(opening_w + 0.36, 0.22, 0.32), frame_mat)

	# PARED INVISIBLE SOLO PARA EL JUGADOR (Layer 7 = bit 64):
	# - Bloquea 100% al jugador (no puede entrar ni hacer parkour adentro).
	# - Permite que los NPCs atraviesen libremente desde la oscuridad hacia el callejón.
	var blocker: StaticBody3D = StaticBody3D.new()
	blocker.name = corridor_name + "_PlayerBlocker"
	blocker.position = Vector3(0.0, opening_h * 0.5 + 1.0, 0.18)
	blocker.collision_layer = 64
	blocker.collision_mask = 0
	blocker.add_to_group(&"env_player_blocker")
	blocker.add_to_group(&"env_no_climb")
	root.add_child(blocker)
	var bcol: CollisionShape3D = CollisionShape3D.new()
	var bsh: BoxShape3D = BoxShape3D.new()
	bsh.size = Vector3(opening_w + 0.45, opening_h + 2.4, 0.32)
	bcol.shape = bsh
	blocker.add_child(bcol)


func _add_dark_corridor_slab(parent_node: Node3D, slab_name: String, pos: Vector3, sz: Vector3, mat: Material, layer_bits: int) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = slab_name
	sb.position = pos
	sb.collision_layer = layer_bits
	sb.collision_mask = 0
	sb.add_to_group(&"env_no_climb")
	parent_node.add_child(sb)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sb.add_child(mi)


## Rutas de sigilo y coberturas rediseñadas para Stage 1 (pasarela elevada de andamio + furgoneta central + cajas de cobertura).
func _build_stealth_routes_and_cover() -> void:
	var stealth_root: Node3D = Node3D.new()
	stealth_root.name = "StealthRoutesAndCover"
	add_child(stealth_root)

	var metal_mat: Material = _make_gritty_alley_mat(2, Color(0.24, 0.27, 0.30, 1.0), Color(0.22, 0.11, 0.06, 1.0), 0.72, 0.62, 0.65, 0.42, 0.76)
	var wood_mat: Material = _make_gritty_alley_mat(1, Color(0.68, 0.56, 0.44, 1.0), Color(0.18, 0.12, 0.08, 1.0), 0.72, 0.58, 0.52, 0.68, 0.04)
	var van_mat: StandardMaterial3D = _make_wet_mat(Color(0.055, 0.065, 0.08, 1.0), 0.22, 0.55)
	var concrete_mat: Material = _make_gritty_alley_mat(0, Color(0.46, 0.48, 0.50, 1.0), Color(0.18, 0.16, 0.14, 1.0), 0.75, 0.60, 0.66, 0.62, 0.06)

	# 1. RUTA DE SIGILO ELEVADA (Andamio metálico lateral Este, z = +10.2 .. -5.2, y = 2.05m):
	#    Caja de acceso a y=0.90m (z=+11.4) -> plataforma caminable (env_parkour_platform) con parapeto bajo para agacharse!
	_add_climbable_platform_box(stealth_root, "StealthAccessCrate_E", Vector3(3.85, 0.45, 11.4), Vector3(1.5, 0.90, 1.4), wood_mat, true)
	_add_climbable_platform_box(stealth_root, "StealthCatwalk_Deck", Vector3(3.95, 1.96, 2.5), Vector3(1.85, 0.18, 15.6), metal_mat, true)
	# Soportes verticales del andamio y murete bajo de cobertura visual (0.68m de alto para esconderse en sigilo)
	for sz: float in [9.8, 4.8, -0.2, -5.0]:
		_add_cylinder(stealth_root, Vector3(3.12, 0.98, sz), 0.055, 0.055, 1.96, metal_mat)
		_add_cylinder(stealth_root, Vector3(4.78, 0.98, sz), 0.055, 0.055, 1.96, metal_mat)
	# Parapeto bajo opaco a lo largo del andamio para permitir sigilo agachado sin caer accidentalmente
	_add_box(stealth_root, Vector3(3.06, 2.40, 2.5), Vector3(0.08, 0.72, 13.4), metal_mat)
	var catwalk_cover: StaticBody3D = StaticBody3D.new()
	catwalk_cover.name = "StealthCatwalk_CoverRail"
	catwalk_cover.position = Vector3(3.06, 2.38, 2.5)
	catwalk_cover.collision_layer = 1
	catwalk_cover.collision_mask = 0
	catwalk_cover.add_to_group(&"env_no_climb")
	stealth_root.add_child(catwalk_cover)
	var cw_col: CollisionShape3D = CollisionShape3D.new()
	var cw_sh: BoxShape3D = BoxShape3D.new()
	cw_sh.size = Vector3(0.14, 0.70, 13.4)
	cw_col.shape = cw_sh
	catwalk_cover.add_child(cw_col)
	# Caja de descenso seguro al extremo norte del andamio (z = -6.0)
	_add_climbable_platform_box(stealth_root, "StealthExitCrate_E", Vector3(3.85, 0.48, -6.0), Vector3(1.5, 0.96, 1.4), wood_mat, true)

	# 2. PATIO DE CARGA (Z = -5 .. -20): Furgoneta oscura estacionada dividiendo el callejón en 2 carriles (sigilo por oeste o este)
	var van_body: StaticBody3D = StaticBody3D.new()
	van_body.name = "MidAlley_ParkedVan"
	van_body.position = Vector3(0.55, 0.96, -11.4)
	van_body.collision_layer = 1
	van_body.collision_mask = 0
	van_body.add_to_group(&"env_wall")
	van_body.add_to_group(&"env_no_climb")
	van_body.set_meta(&"env_damage_bonus", 12.0)
	van_body.set_meta(&"env_structure_bonus", 32.0)
	stealth_root.add_child(van_body)
	var vcol: CollisionShape3D = CollisionShape3D.new()
	var vsh: BoxShape3D = BoxShape3D.new()
	vsh.size = Vector3(2.05, 1.92, 4.65)
	vcol.shape = vsh
	van_body.add_child(vcol)
	_add_box(van_body, Vector3(0.0, 0.02, 0.0), Vector3(2.02, 1.48, 4.55), van_mat)
	_add_box(van_body, Vector3(0.0, 0.44, -2.28), Vector3(1.70, 0.56, 0.06), metal_mat)
	for wx: float in [-0.94, 0.94]:
		for wz: float in [-1.45, 1.45]:
			_add_box(van_body, Vector3(wx, -0.62, wz), Vector3(0.24, 0.66, 0.66), metal_mat)

	# Coberturas tácticas bajas (`env_low_obstacle`) para infiltración silenciosa y parkour en los 3 tramos
	_add_low_cover_box(stealth_root, "StealthCover_SouthW", Vector3(-2.6, 0.45, 11.2), Vector3(1.9, 0.90, 1.05), wood_mat)
	_add_low_cover_box(stealth_root, "StealthCover_MidW1", Vector3(-3.0, 0.46, -9.2), Vector3(1.7, 0.92, 1.25), wood_mat)
	_add_low_cover_box(stealth_root, "StealthCover_MidW2", Vector3(-2.6, 0.46, -16.8), Vector3(1.9, 0.92, 1.10), wood_mat)
	_add_low_cover_box(stealth_root, "StealthCover_NorthE", Vector3(2.6, 0.48, -24.0), Vector3(2.0, 0.96, 1.15), concrete_mat)
	_add_low_cover_box(stealth_root, "StealthCover_NorthW", Vector3(-2.5, 0.48, -31.8), Vector3(2.0, 0.96, 1.15), concrete_mat)
	# Plataforma de carga escalable en Plaza Norte (Oeste, y = 1.15m) para flanqueo elevado
	_add_climbable_platform_box(stealth_root, "NorthLoadingDock_Platform", Vector3(-3.8, 0.58, -35.8), Vector3(2.1, 1.16, 4.4), concrete_mat, true)


func _add_alley_wall_box(parent_node: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.add_to_group(&"env_wall")
	sb.add_to_group(&"env_no_climb")
	sb.set_meta(&"env_damage_bonus", 12.0)
	sb.set_meta(&"env_structure_bonus", 30.0)
	parent_node.add_child(sb)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sb.add_child(mi)


func _add_invisible_boundary(parent_node: Node3D, node_name: String, pos: Vector3, sz: Vector3) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 65 # World (1) + PlayerBlocker (64)
	sb.collision_mask = 0
	sb.add_to_group(&"env_boundary")
	sb.add_to_group(&"env_no_climb")
	parent_node.add_child(sb)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)


func _add_climbable_platform_box(parent_node: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material, climbable: bool) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 0
	if climbable:
		sb.add_to_group(&"env_parkour_platform")
		sb.set_meta(&"env_climbable", true)
	parent_node.add_child(sb)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	sb.add_child(mi)


func _add_low_cover_box(parent_node: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.name = node_name
	sb.position = pos
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.add_to_group(&"env_low_obstacle")
	sb.set_meta(&"env_vault_height", sz.y)
	sb.set_meta(&"env_structure_bonus", 24.0)
	parent_node.add_child(sb)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	sb.add_child(mi)


func _make_wet_brick_wall_mat() -> Material:
	var sh: Shader = load("res://shaders/wet_brick_wall.gdshader") as Shader
	if sh == null:
		return _make_pbr_prop_mat("brick", Color(0.52, 0.47, 0.44, 1.0), 0.72, 0.04, Vector3(4.0, 2.0, 1.0))
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	var alb: Texture2D = load("res://assets/textures/pbr/brick_albedo.jpg") as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/brick_normal.png") as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/brick_orm.png") as Texture2D
	if alb != null:
		sm.set_shader_parameter(&"albedo_tex", alb)
	if nrm != null:
		sm.set_shader_parameter(&"normal_tex", nrm)
	if orm != null:
		sm.set_shader_parameter(&"orm_tex", orm)
	sm.set_shader_parameter(&"use_textures", true)
	sm.set_shader_parameter(&"texture_scale", 0.72)
	sm.set_shader_parameter(&"normal_strength", 1.5)
	sm.set_shader_parameter(&"wall_tint", Color(0.52, 0.47, 0.44, 1.0))
	sm.set_shader_parameter(&"wetness", 0.80)
	if not _is_low_perf:
		# Luz que los charcos devuelven al pie de los muros; caustic_puddles = puddle_coverage del suelo
		sm.set_shader_parameter(&"caustic_strength", 1.5)
		sm.set_shader_parameter(&"caustic_reach", 1.8)
		sm.set_shader_parameter(&"caustic_puddles", 0.40)
	sm.set_shader_parameter(&"parallax_depth", 0.028 if not _is_low_perf else 0.012)
	return sm


func _add_prop_collider(parent_node: Node3D, pos: Vector3, sz: Vector3) -> void:
	var sb: StaticBody3D = StaticBody3D.new()
	sb.collision_layer = 1
	sb.collision_mask = 0
	sb.position = pos
	var cs: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	sb.add_child(cs)
	parent_node.add_child(sb)


func _make_wet_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.75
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
	cm.radial_segments = 14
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
	sm.radial_segments = 12
	sm.rings = 6
	sm.material = mat
	mi.mesh = sm
	mi.position = pos
	parent_node.add_child(mi)
	return mi
