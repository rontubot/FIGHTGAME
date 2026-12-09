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
var _rain_ground_mist: GPUParticles3D = null
var _neon_light: OmniLight3D = null
var _lightning_light: DirectionalLight3D = null
var _next_lightning_time: float = 9.5
var _lightning_flash: float = 0.0
var _neon_label: Label3D = null
var _time: float = 0.0
var _neon_flicker_played: bool = false

var _splash_mesh: QuadMesh = null
var _splash_mat: StandardMaterial3D = null
var _splash_pool: Array[CPUParticles3D] = []
var _splash_pool_idx: int = 0
var _is_low_perf: bool = false


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_player = get_node_or_null(player_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path)

	_prepare_splash_assets()
	_build_birra_verde_storefront()
	_build_back_streetlight_and_horizon()
	_build_urban_wet_props()
	_build_reflection_probe()
	_build_rain_system()
	_hook_combat_splashes()

	var neon_pos: Vector3 = _neon_label.global_position if _neon_label != null else Vector3(-4.46, 3.92, 1.6)
	SoundManager.start_alley_ambience(neon_pos, Vector3(0.0, 1.4, -18.5))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	_time += delta

	# Seguir suavemente al jugador con las capas de lluvia y micro-salpicaduras en charcos (máxima densidad, mínimo costo GPU)
	if _player != null and is_instance_valid(_player):
		var p_pos: Vector3 = _player.global_position
		if _rain_particles != null:
			_rain_particles.global_position = p_pos + Vector3(0.0, 5.4, -1.2)
		if _rain_bg_particles != null:
			_rain_bg_particles.global_position = p_pos + Vector3(0.0, 6.2, -3.5)
		if _rain_ground_mist != null:
			_rain_ground_mist.global_position = Vector3(p_pos.x, p_pos.y + 0.06, p_pos.z - 0.8)

	# Parpadeo eléctrico natural del neón BirraVerde sincronizado con chispazo de audio 3D
	if _neon_light != null:
		var hum: float = sin(_time * 18.0) * 0.06
		var flicker: float = 0.0
		var in_flicker: bool = fmod(_time, 5.7) > 5.56
		if in_flicker:
			flicker = -0.95 * absf(sin(_time * 85.0))
			if not _neon_flicker_played:
				_neon_flicker_played = true
				SoundManager.trigger_neon_flicker_buzz(_neon_light.global_position)
		else:
			_neon_flicker_played = false
		_neon_light.light_energy = maxf(4.6, 7.6 + hum + flicker)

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
	_splash_mat = StandardMaterial3D.new()
	_splash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_splash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_splash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_splash_mat.albedo_color = Color(0.82, 0.94, 0.92, 0.72)
	_splash_mat.no_depth_test = false

	_splash_mesh = QuadMesh.new()
	_splash_mesh.size = Vector2(0.055, 0.055)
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
	if intensity >= 0.22:
		var vol_adj: float = lerpf(-9.0, 2.5, clampf(intensity / 1.35, 0.0, 1.0))
		SoundManager.play_sfx_3d(&"footstep_wet", foot_pos, vol_adj, 1.0, 95)
	if intensity < 0.65:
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
		spawn_impact_splash(fighter.global_position + Vector3(0.0, 0.08, 0.0), Vector3.UP, 1.45, true)
		SoundManager.play_sfx_3d(&"body_fall_wet", fighter.global_position + Vector3(0.0, 0.15, 0.0), 0.0, 1.0, 140)


func _build_birra_verde_storefront() -> void:
	var store_root: Node3D = Node3D.new()
	store_root.name = "BirraVerdeStorefront"
	add_child(store_root)

	# Materiales PBR texturizados de fachada (persiana corrugada real y metal húmedo envejecido)
	var dark_metal: Material = _make_gritty_alley_mat(2, Color(0.14, 0.16, 0.17, 1.0), Color(0.18, 0.10, 0.05, 1.0), 1.2, 0.65, 0.72, 0.34, 0.76)
	var shutter_mat: StandardMaterial3D = _make_pbr_prop_mat("shutter", Color(0.62, 0.66, 0.68, 1.0), 0.34, 0.68, Vector3(1.6, 1.4, 1.0))
	var neon_backing_mat: StandardMaterial3D = _make_wet_mat(Color(0.04, 0.14, 0.08, 1.0), 0.18, 0.35)
	neon_backing_mat.emission_enabled = true
	neon_backing_mat.emission = Color(0.10, 0.62, 0.28, 1.0)
	neon_backing_mat.emission_energy_multiplier = 0.75

	var neon_tube_mat: StandardMaterial3D = StandardMaterial3D.new()
	neon_tube_mat.albedo_color = Color(0.70, 1.0, 0.80, 1.0)
	neon_tube_mat.emission_enabled = true
	neon_tube_mat.emission = Color(0.22, 1.0, 0.45, 1.0)
	neon_tube_mat.emission_energy_multiplier = 3.8

	# Persiana metálica cerrada corrugada en la pared izquierda (x = -4.92, z = 1.6)
	_add_box(store_root, Vector3(-4.92, 1.55, 1.6), Vector3(0.18, 3.1, 4.4), shutter_mat)
	for i: int in range(11):
		var slat_y: float = 0.25 + float(i) * 0.26
		_add_box(store_root, Vector3(-4.81, slat_y, 1.6), Vector3(0.05, 0.08, 4.3), dark_metal)

	# Tejadillo metálico sobre la persiana
	_add_box(store_root, Vector3(-4.68, 3.18, 1.6), Vector3(0.65, 0.12, 4.6), dark_metal)

	# Caja del cartel neón "BirraVerde"
	_add_box(store_root, Vector3(-4.72, 3.92, 1.6), Vector3(0.32, 1.18, 4.25), dark_metal)
	_add_box(store_root, Vector3(-4.54, 3.92, 1.6), Vector3(0.06, 1.04, 4.08), neon_backing_mat)
	# Tubos neón superior e inferior enmarcando el letrero
	_add_box(store_root, Vector3(-4.50, 4.46, 1.6), Vector3(0.05, 0.05, 4.05), neon_tube_mat)
	_add_box(store_root, Vector3(-4.50, 3.38, 1.6), Vector3(0.05, 0.05, 4.05), neon_tube_mat)

	# Texto luminoso "BirraVerde" mirando hacia dentro del callejón (+X)
	_neon_label = Label3D.new()
	_neon_label.name = "BirraVerdeNeonText"
	_neon_label.text = "BirraVerde"
	_neon_label.position = Vector3(-4.46, 3.92, 1.6)
	_neon_label.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	_neon_label.pixel_size = 0.0082
	_neon_label.font_size = 112
	_neon_label.outline_size = 14
	_neon_label.outline_modulate = Color(0.06, 0.45, 0.20, 0.9)
	_neon_label.modulate = Color(0.55, 1.0, 0.72, 1.0)
	_neon_label.shaded = false
	store_root.add_child(_neon_label)

	# Luz principal verde neón proyectada sobre los luchadores y charcos (optimizada sin mapa de sombra omnidireccional costoso)
	_neon_light = OmniLight3D.new()
	_neon_light.name = "BirraVerdeNeonLight"
	_neon_light.position = Vector3(-3.65, 3.65, 1.6)
	_neon_light.light_color = Color(0.22, 1.0, 0.48, 1.0)
	_neon_light.light_energy = 4.6
	_neon_light.omni_range = 14.5
	_neon_light.omni_attenuation = 1.45
	_neon_light.shadow_enabled = false
	_neon_light.distance_fade_enabled = true
	_neon_light.distance_fade_begin = 24.0
	_neon_light.distance_fade_length = 6.0
	store_root.add_child(_neon_light)

	# Rejilla de ventilación oscura a la izquierda (primer plano)
	_add_box(store_root, Vector3(-4.90, 2.85, 6.2), Vector3(0.22, 1.15, 2.1), dark_metal)
	for j: int in range(6):
		_add_box(store_root, Vector3(-4.78, 2.42 + float(j) * 0.17, 6.2), Vector3(0.06, 0.05, 1.95), shutter_mat)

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

	var pole_mat: StandardMaterial3D = _make_wet_mat(Color(0.11, 0.12, 0.14, 1.0), 0.34, 0.75)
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

	# Luz fría de contraluz balanceada y optimizada (sin lag por sombras omnidireccionales pesadas)
	var back_light: OmniLight3D = OmniLight3D.new()
	back_light.name = "StreetlightBackKey"
	back_light.position = Vector3(1.85, 6.65, -13.8)
	back_light.light_color = Color(0.72, 0.86, 1.0, 1.0)
	back_light.light_energy = 6.2
	back_light.omni_range = 24.0
	back_light.omni_attenuation = 1.32
	back_light.shadow_enabled = false
	back_light.distance_fade_enabled = true
	back_light.distance_fade_begin = 30.0
	back_light.distance_fade_length = 8.0
	lamp_root.add_child(back_light)

	# Faroles murales físicos 3D alineados con StreetLampSouth, StreetLampCenter y StreetLampNorth + halo en la lluvia
	_add_wall_streetlamp(lamp_root, Vector3(-4.95, 4.75, 11.2), 1.0, Color(1.0, 0.80, 0.48, 1.0), pole_mat)
	_add_wall_streetlamp(lamp_root, Vector3(4.95, 4.75, -1.5), -1.0, Color(0.74, 0.90, 1.0, 1.0), pole_mat)
	_add_wall_streetlamp(lamp_root, Vector3(-4.95, 5.05, -11.8), 1.0, Color(1.0, 0.76, 0.44, 1.0), pole_mat)

	# Lámpara roja/ámbar de salida de emergencia en muro Este cerca del inicio (z = 7.6) para iluminar la zona inicial
	var exit_box_mat: StandardMaterial3D = StandardMaterial3D.new()
	exit_box_mat.albedo_color = Color(1.0, 0.36, 0.24, 1.0)
	exit_box_mat.emission_enabled = true
	exit_box_mat.emission = Color(1.0, 0.28, 0.16, 1.0)
	exit_box_mat.emission_energy_multiplier = 4.6
	_add_box(lamp_root, Vector3(4.90, 3.15, 7.6), Vector3(0.18, 0.36, 0.92), pole_mat)
	var exit_glow: MeshInstance3D = _add_box(lamp_root, Vector3(4.80, 3.15, 7.6), Vector3(0.06, 0.24, 0.76), exit_box_mat)
	exit_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var exit_light: OmniLight3D = OmniLight3D.new()
	exit_light.name = "AlleyExitWarmFill"
	exit_light.position = Vector3(3.85, 3.05, 7.6)
	exit_light.light_color = Color(1.0, 0.56, 0.34, 1.0)
	exit_light.light_energy = 2.4
	exit_light.omni_range = 10.5
	exit_light.omni_attenuation = 1.45
	exit_light.shadow_enabled = false
	lamp_root.add_child(exit_light)

	# Haz cónico suave translúcido bajo la farola para simular dispersión en lluvia (jamás proyecta sombra sólida)
	var cone_mat: StandardMaterial3D = StandardMaterial3D.new()
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	cone_mat.albedo_color = Color(0.46, 0.62, 0.78, 0.065)
	var cone_mi: MeshInstance3D = _add_cylinder(lamp_root, Vector3(1.85, 3.85, -14.0), 0.25, 3.6, 6.5, cone_mat)
	cone_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Silueta de edificio cerrando el fondo del callejón (con ventanas tenues)
	var bg_bldg_mat: StandardMaterial3D = _make_wet_mat(Color(0.05, 0.06, 0.08, 1.0), 0.65, 0.08)
	_add_box(lamp_root, Vector3(0.0, 6.5, -21.5), Vector3(16.0, 14.0, 2.0), bg_bldg_mat)

	var warm_win_mat: StandardMaterial3D = StandardMaterial3D.new()
	warm_win_mat.albedo_color = Color(0.95, 0.75, 0.45, 1.0)
	warm_win_mat.emission_enabled = true
	warm_win_mat.emission = Color(0.92, 0.62, 0.28, 1.0)
	warm_win_mat.emission_energy_multiplier = 1.15
	_add_box(lamp_root, Vector3(4.85, 2.9, -6.8), Vector3(0.12, 0.9, 0.65), warm_win_mat)

	var far_warm: OmniLight3D = OmniLight3D.new()
	far_warm.position = Vector3(3.8, 2.8, -6.8)
	far_warm.light_color = Color(1.0, 0.72, 0.38, 1.0)
	far_warm.light_energy = 2.2
	far_warm.omni_range = 10.0
	far_warm.omni_attenuation = 1.45
	far_warm.shadow_enabled = false
	lamp_root.add_child(far_warm)


func _add_wall_streetlamp(parent_node: Node3D, wall_pos: Vector3, inward_sign: float, glow_col: Color, metal_mat: Material) -> void:
	# Base mural + brazo metálico + pantalla industrial + foco brillante + cono suave de lluvia iluminada
	_add_box(parent_node, wall_pos + Vector3(inward_sign * 0.06, 0.0, 0.0), Vector3(0.12, 0.34, 0.24), metal_mat)
	_add_box(parent_node, wall_pos + Vector3(inward_sign * 0.62, 0.14, 0.0), Vector3(1.15, 0.07, 0.07), metal_mat)
	var head_x: float = wall_pos.x + inward_sign * 1.15
	var hood: MeshInstance3D = _add_cylinder(parent_node, Vector3(head_x, wall_pos.y + 0.02, wall_pos.z), 0.12, 0.30, 0.16, metal_mat)
	hood.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var bulb_m: StandardMaterial3D = StandardMaterial3D.new()
	bulb_m.albedo_color = Color(1.0, 0.98, 0.94, 1.0)
	bulb_m.emission_enabled = true
	bulb_m.emission = glow_col
	bulb_m.emission_energy_multiplier = 7.5
	var bulb: MeshInstance3D = _add_sphere(parent_node, Vector3(head_x, wall_pos.y - 0.10, wall_pos.z), 0.14, bulb_m)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var halo_m: StandardMaterial3D = StandardMaterial3D.new()
	halo_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_m.cull_mode = BaseMaterial3D.CULL_DISABLED
	halo_m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	halo_m.albedo_color = Color(glow_col.r, glow_col.g, glow_col.b, 0.075)
	var cone: MeshInstance3D = _add_cylinder(parent_node, Vector3(head_x, wall_pos.y - 2.35, wall_pos.z), 0.20, 2.35, 4.4, halo_m)
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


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

	# LADO IZQUIERDO: 2 botes de basura + bolsas negras mojadas
	_add_cylinder(props_root, Vector3(-4.35, 0.46, 6.8), 0.32, 0.27, 0.92, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.35, 0.94, 6.8), 0.34, 0.34, 0.07, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.30, 0.46, 7.65), 0.32, 0.27, 0.92, trash_can_mat)
	_add_cylinder(props_root, Vector3(-4.30, 0.94, 7.65), 0.34, 0.34, 0.07, trash_can_mat)
	_add_sphere(props_root, Vector3(-4.22, 0.26, 5.95), 0.32, trash_bag_mat)
	_add_sphere(props_root, Vector3(-4.48, 0.22, 5.42), 0.26, trash_bag_mat)

	# LADO DERECHO: Contenedor metálico (Dumpster) con tapa abierta + cajas mojadas + pallet de madera
	_add_box(props_root, Vector3(4.25, 0.62, 2.4), Vector3(1.15, 1.24, 2.3), dumpster_mat)
	var lid: MeshInstance3D = _add_box(props_root, Vector3(4.55, 1.38, 2.4), Vector3(1.15, 0.09, 2.26), trash_bag_mat)
	lid.rotation_degrees = Vector3(0.0, 0.0, -34.0)
	_add_sphere(props_root, Vector3(4.15, 1.20, 2.1), 0.34, trash_bag_mat)
	_add_sphere(props_root, Vector3(4.18, 1.18, 2.7), 0.30, trash_bag_mat)

	# Cajas de cartón mojadas al lado del dumpster
	_add_box(props_root, Vector3(4.25, 0.28, 4.45), Vector3(0.68, 0.56, 0.65), cardboard_mat)
	var tilted_box: MeshInstance3D = _add_box(props_root, Vector3(4.05, 0.24, 5.18), Vector3(0.62, 0.48, 0.58), cardboard_mat)
	tilted_box.rotation_degrees = Vector3(0.0, 14.0, 0.0)

	# Pallet de madera mojada en primer plano derecho
	for s: int in range(4):
		_add_box(props_root, Vector3(3.95, 0.13, 6.0 + float(s) * 0.32), Vector3(1.15, 0.04, 0.20), wood_pallet_mat)
	_add_box(props_root, Vector3(3.52, 0.06, 6.48), Vector3(0.12, 0.10, 1.18), wood_pallet_mat)
	_add_box(props_root, Vector3(4.38, 0.06, 6.48), Vector3(0.12, 0.10, 1.18), wood_pallet_mat)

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
	probe.position = Vector3(0.0, 3.2, -1.5)
	probe.size = Vector3(13.0, 9.5, 38.0)
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 1.25
	probe.max_distance = 24.0
	probe.box_projection = true
	probe.interior = false
	add_child(probe)


func _build_rain_system() -> void:
	var streak_shader: Shader = load("res://shaders/rain_streak.gdshader") as Shader

	# Capa 1: Lluvia cercana/media fina con estela difuminada y ángulo coherente al viento nocturno
	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "NightRainParticles"
	_rain_particles.amount = 220 if _is_low_perf else 680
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
		_rain_bg_particles.amount = 260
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

	# Capa 3: Micro-salpicaduras continuas de gotas impactando contra el asfalto y charcos alrededor del jugador
	_rain_ground_mist = GPUParticles3D.new()
	_rain_ground_mist.name = "RainGroundMicroSplashes"
	_rain_ground_mist.amount = 46 if _is_low_perf else 145
	_rain_ground_mist.lifetime = 0.24
	_rain_ground_mist.preprocess = 0.24
	_rain_ground_mist.visibility_aabb = AABB(Vector3(-10.0, -1.0, -10.0), Vector3(20.0, 3.0, 20.0))

	var gm_mat: StandardMaterial3D = StandardMaterial3D.new()
	gm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	gm_mat.albedo_color = Color(0.76, 0.89, 0.94, 0.34)
	var gm_mesh: QuadMesh = QuadMesh.new()
	gm_mesh.size = Vector2(0.042, 0.036)
	gm_mesh.material = gm_mat
	_rain_ground_mist.draw_pass_1 = gm_mesh

	var gm_proc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	gm_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	gm_proc.emission_box_extents = Vector3(5.8, 0.03, 7.2)
	gm_proc.direction = Vector3(0.0, 1.0, 0.0)
	gm_proc.spread = 58.0
	gm_proc.initial_velocity_min = 0.65
	gm_proc.initial_velocity_max = 1.45
	gm_proc.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_ground_mist.process_material = gm_proc
	add_child(_rain_ground_mist)

	if _player != null:
		var p_pos: Vector3 = _player.global_position
		_rain_particles.global_position = p_pos + Vector3(0.0, 5.4, -1.2)
		if _rain_bg_particles != null:
			_rain_bg_particles.global_position = p_pos + Vector3(0.0, 6.2, -3.5)
		_rain_ground_mist.global_position = Vector3(p_pos.x, p_pos.y + 0.06, p_pos.z - 0.8)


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
		m.metallic_texture = orm
		m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.72
	m.uv1_scale = uv_sc
	return m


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
