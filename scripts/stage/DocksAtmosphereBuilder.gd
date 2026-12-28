class_name DocksAtmosphereBuilder
extends Node3D
## Construye el Stage 3 ("Muelle Nocturno"): operación nocturna de contrabando y abordaje a buque carguero.
## - Zona 1 (y = 0.0, z = +18..-14): Callejón de contenedores, furgoneta del cártel y mesa de intercambio de droga.
## - Zona 2 (y = 0.0, z = -14..-40): Muelle sobre el agua oscura, caseta "PUERTO 04" con puerta física y barandillas.
## - Zona 3 (z = -40..-48): Pasarela inclinada caminable (16.7°) para abordar el buque carguero "SS NOCTURNO".
## - Zona 4 (y = 2.4, z = -48..-76): Cubierta principal del barco con contenedores, grúa portuaria y puertas de cabina.
## - Zona 5 (z = -76..-86.5): Corredor interior de acero + escalera caminable (24.8°) al puente superior.
## - Zona 6 (y = 5.4, z = -86.5..-102.5): Puente Superior del Barco — Arena final contra Don Moretti (Líder de la Mafia).
## 100% compatible con el motor compartido (`env_wall`, `env_door`, `env_low_obstacle`, `env_ledge`, lluvia y audio).

@export var player_path: NodePath
@export var enemies_container_path: NodePath

const PIER_Y: float = 0.0
const DECK_Y: float = 2.40
const BRIDGE_Y: float = 5.40
const WATER_Y: float = -1.75
## Alcance vertical de los cierres invisibles del recorrido
const SEAL_TOP: float = 15.4
const SEAL_BOTTOM: float = -3.2
## Suelos con charcos que muestran el reflejo
const FLOOR_SLABS: Array[String] = ["DockYard_Slab", "Pier_DeckSlab", "Shed_Floor"]

var _player: Node3D = null
var _enemies_container: Node = null
var _rain_particles: GPUParticles3D = null
var _rain_bg_particles: GPUParticles3D = null
var _rain_ground_mist: GPUParticles3D = null
var _beacon_light: OmniLight3D = null
var _neon_light: OmniLight3D = null
var _flicker_played: bool = false
var _time: float = 0.0
var _rescue_left: float = 0.0
## Último sitio firme del jugador dentro del recorrido
var _dry_spot: Vector3 = Vector3(0.0, 0.1, 14.0)

var _splash_mesh: QuadMesh = null
var _splash_mat: Material = null
var _splash_pool: Array[CPUParticles3D] = []
var _splash_pool_idx: int = 0
var _is_low_perf: bool = false
var _wet_floor_mats: Array[ShaderMaterial] = []
var _foot_ripples: Array[Dictionary] = []
var _foot_ripple_cursor: int = 0
var _player_wake_accum: float = 0.0
var _player_last_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_player = get_node_or_null(player_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path)

	_prepare_splash_assets()
	_build_ocean_and_pier_architecture()
	_build_drug_deal_setpiece_and_van()
	_build_cargo_ship_ss_nocturno()
	_build_docks_containment_and_stealth_routes()
	_build_harbor_surroundings()
	_build_lighting_and_towers()
	_merge_static_boxes()
	_build_reflection_probes()
	_attach_planar_reflection()
	_build_rain_system()
	_init_dock_foot_ripples()
	_hook_combat_impacts()

	SoundManager.start_alley_ambience(Vector3(-5.2, 4.0, -26.0), Vector3(0.0, 2.0, 24.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	_time += delta
	_rescue_from_water(delta)

	if _player != null and is_instance_valid(_player):
		var p_pos: Vector3 = _player.global_position
		if _rain_particles != null:
			_rain_particles.global_position = p_pos + Vector3(0.0, 6.0, -1.5)
		if _rain_bg_particles != null:
			_rain_bg_particles.global_position = p_pos + Vector3(0.0, 6.8, -3.5)
		if _rain_ground_mist != null:
			_rain_ground_mist.global_position = Vector3(p_pos.x, p_pos.y + 0.06, p_pos.z - 0.8)

	_update_dock_foot_ripples(delta)

	# Baliza roja de navegación parpadeando sobre el puente del barco
	if _beacon_light != null:
		var pulse: float = 0.5 + 0.5 * sin(_time * 3.4)
		_beacon_light.light_energy = lerpf(0.8, 5.4, pulse * pulse)

	# Parpadeo sutil en letrero "PUERTO 04"
	if _neon_light != null:
		var in_flicker: bool = fmod(_time, 6.2) > 6.05
		if in_flicker:
			_neon_light.light_energy = 1.4
			if not _flicker_played:
				_flicker_played = true
				SoundManager.trigger_neon_flicker_buzz(_neon_light.global_position)
		else:
			_flicker_played = false
			_neon_light.light_energy = 3.8 + sin(_time * 16.0) * 0.12


## Une las cajas quietas del decorado por material y por tramos de 16 m. Quedan sueltas las que tienen vida propia:
## suelos que reflejan, puertas y cajas rompibles.
func _merge_static_boxes() -> void:
	var list: Array[MeshInstance3D] = []
	for part: String in ["DocksArchitecture", "CargoShip_SS_Nocturno", "DrugDealSetpiece", "DocksContainmentAndStealth", "DocksLighting"]:
		for mi: MeshInstance3D in get_node(part).find_children("*", "MeshInstance3D", true, false):
			var owner_body: Node = mi.get_parent()
			if not (mi.mesh is BoxMesh) or not mi.visible or owner_body.is_in_group(&"env_low_obstacle") or String(owner_body.name) in FLOOR_SLABS:
				continue
			list.append(mi)
	var merged: Node3D = Node3D.new()
	merged.name = "MergedBoxes"
	add_child(merged)
	MeshMerge.merge(list, merged, 16.0)


func _attach_planar_reflection() -> void:
	var floors: Array[MeshInstance3D] = []
	for slab: String in FLOOR_SLABS:
		floors.append(get_node("DocksArchitecture/" + slab).find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D)
	var ocean: MeshInstance3D = get_node("DocksArchitecture/HarborOcean") as MeshInstance3D
	var water: Array[ShaderMaterial] = [ocean.get_active_material(0) as ShaderMaterial]
	water.append((get_node("HarborBackdrop/BayWater") as MeshInstance3D).mesh.surface_get_material(0) as ShaderMaterial)
	# Dos espejos que nunca coinciden: uno al nivel del muelle y otro al del mar cuando se está en el barco
	PlanarReflection.attach(self, floors, 0.0, water, AABB(Vector3(-20.0, -2.0, -46.0), Vector3(40.0, 30.0, 80.0)))
	var none: Array[MeshInstance3D] = []
	PlanarReflection.attach(self, none, WATER_Y, water, AABB(Vector3(-20.0, WATER_Y, -130.0), Vector3(40.0, 40.0, 83.9)))


func _build_ocean_and_pier_architecture() -> void:
	var root: Node3D = Node3D.new()
	root.name = "DocksArchitecture"
	add_child(root)

	var doors_root: Node3D = Node3D.new()
	doors_root.name = "InteractiveDoors"
	add_child(doors_root)

	# Materiales fotorealistas PBR 1024x1024 de puerto nocturno: océano animado, asfalto mojado con charcos cristalinos, hormigón y acero oxidado
	var water_mat: Material = _make_dark_ocean_mat()
	var asphalt_mat: Material = _make_wet_asphalt_shader_mat(Color(0.30, 0.31, 0.34, 1.0), Color(0.12, 0.13, 0.15, 1.0), 0.40, 0.40, "asphalt", 0.38)
	var pier_concrete_mat: Material = _make_wet_asphalt_shader_mat(Color(0.36, 0.38, 0.40, 1.0), Color(0.15, 0.16, 0.18, 1.0), 0.36, 0.36, "dock_concrete", 0.34)
	var wood_crate_mat: Material = _make_gritty_dock_mat(1, Color(0.76, 0.64, 0.50, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.68, 0.58, 0.42, 0.74, 0.04)
	var steel_dark_mat: Material = _make_gritty_dock_mat(2, Color(0.28, 0.32, 0.36, 1.0), Color(0.22, 0.11, 0.06, 1.0), 0.55, 0.62, 0.55, 0.42, 0.78)
	_add_water_caustics(steel_dark_mat, 4.5, 2.4)
	var cont_red: Material = _make_gritty_dock_mat(0, Color(0.68, 0.20, 0.18, 1.0), Color(0.24, 0.11, 0.055, 1.0), 0.42, 0.66, 0.56, 0.54, 0.52)
	var cont_blue: Material = _make_gritty_dock_mat(0, Color(0.18, 0.36, 0.58, 1.0), Color(0.22, 0.11, 0.055, 1.0), 0.42, 0.64, 0.56, 0.52, 0.52)
	var cont_green: Material = _make_gritty_dock_mat(0, Color(0.20, 0.42, 0.28, 1.0), Color(0.24, 0.12, 0.06, 1.0), 0.42, 0.66, 0.54, 0.56, 0.48)
	var cont_rust: Material = _make_gritty_dock_mat(0, Color(0.46, 0.28, 0.18, 1.0), Color(0.20, 0.09, 0.045, 1.0), 0.42, 0.76, 0.52, 0.66, 0.44)
	var shed_mat: Material = _make_gritty_dock_mat(0, Color(0.32, 0.36, 0.40, 1.0), Color(0.20, 0.11, 0.06, 1.0), 0.48, 0.64, 0.52, 0.58, 0.48)
	for wall: Material in [cont_red, cont_blue, cont_green, cont_rust, shed_mat]:
		_add_water_caustics(wall, 0.9, 1.4, 0.40)

	# 1. Océano nocturno reflectante bajo todo el puerto y el barco
	var water_mi: MeshInstance3D = MeshInstance3D.new()
	water_mi.name = "HarborOcean"
	var wplane: PlaneMesh = PlaneMesh.new()
	wplane.size = Vector2(140.0, 180.0)
	wplane.material = water_mat
	water_mi.mesh = wplane
	water_mi.position = Vector3(0.0, WATER_Y, -45.0)
	root.add_child(water_mi)

	# 2. Zona 1: Explanada de contenedores y punto de venta (z = +18.5 .. -14.0, ancho 15m)
	_add_static_box(root, "DockYard_Slab", Vector3(0.0, -0.30, 2.25), Vector3(15.6, 0.60, 32.5), asphalt_mat, [], 0.0, 0.0)
	# Muro de entrada detrás del jugador (z = +18.2)
	_add_static_box(root, "Dock_SouthGateWall", Vector3(0.0, 1.6, 18.2), Vector3(15.6, 3.2, 0.4), steel_dark_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)

	# Contenedores perimetrales delimitando el callejón portuario (x = ±6.8, no escalables para evitar salir al océano)
	_add_static_box(root, "Z1_Bound_W1", Vector3(-6.9, 1.4, 12.0), Vector3(2.4, 2.8, 12.0), cont_blue, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(root, "Z1_Bound_W2", Vector3(-6.9, 1.4, -1.0), Vector3(2.4, 2.8, 12.0), cont_rust, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(root, "Z1_Bound_W3", Vector3(-6.9, 1.4, -10.5), Vector3(2.4, 2.8, 7.0), cont_green, [&"env_wall", &"env_no_climb"], 13.0, 34.0)

	_add_static_box(root, "Z1_Bound_E1", Vector3(6.9, 1.4, 12.0), Vector3(2.4, 2.8, 12.0), cont_red, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(root, "Z1_Bound_E2", Vector3(6.9, 1.4, -1.0), Vector3(2.4, 2.8, 12.0), cont_blue, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(root, "Z1_Bound_E3", Vector3(6.9, 1.4, -10.5), Vector3(2.4, 2.8, 7.0), cont_rust, [&"env_wall", &"env_no_climb"], 13.0, 34.0)

	# Contenedores apilados en segunda altura (decorativos para silueta portuaria imponente)
	_add_visual_box(root, "Z1_TopCont_W", Vector3(-7.0, 4.1, 10.5), Vector3(2.4, 2.6, 8.5), cont_red)
	_add_visual_box(root, "Z1_TopCont_E", Vector3(7.0, 4.1, -1.5), Vector3(2.4, 2.6, 9.0), cont_green)

	# Contenedores interiores tácticos escalables creando rutas de sigilo en altura y pasillos en Zona 1
	var z1_mid_w: StaticBody3D = _add_static_box(root, "Z1_MidCont_W", Vector3(-3.3, 1.35, -6.5), Vector3(2.3, 2.7, 5.4), cont_red, [&"env_wall", &"env_parkour_platform"], 13.0, 34.0)
	z1_mid_w.set_meta(&"env_climbable", true)
	var z1_mid_e: StaticBody3D = _add_static_box(root, "Z1_MidCont_E", Vector3(3.5, 1.35, -11.0), Vector3(2.3, 2.7, 5.2), cont_blue, [&"env_wall", &"env_parkour_platform"], 13.0, 34.0)
	z1_mid_e.set_meta(&"env_climbable", true)

	# Cajas y pallets de contrabando en Zona 1 (`env_low_obstacle`)
	_add_static_box(root, "Z1_Pallet_1", Vector3(2.8, 0.44, 8.8), Vector3(1.3, 0.88, 1.3), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(root, "Z1_Pallet_2", Vector3(-2.6, 0.44, 10.4), Vector3(1.4, 0.88, 1.1), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(root, "Z1_Pallet_3", Vector3(2.8, 0.44, -3.4), Vector3(1.2, 0.88, 1.4), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)

	# 3. Zona 2: Muelle sobre el agua (z = -14.00 .. -40.30, ancho 12.2m -> x = ±6.1, CERO solapamiento con DockYard_Slab)
	_add_static_box(root, "Pier_DeckSlab", Vector3(0.0, -0.30, -27.15), Vector3(12.2, 0.60, 26.30), pier_concrete_mat, [], 0.0, 0.0)
	# Junta de dilatación metálica PBR limpia conectando Zona 1 (asfalto) y Zona 2 (hormigón del muelle) sin Z-fighting
	_add_visual_box(root, "Sector1_2_ExpansionJoint", Vector3(0.0, 0.008, -14.0), Vector3(12.2, 0.016, 0.34), steel_dark_mat)
	# Remates laterales de contención cerrando el estrechamiento entre contenedores (x = ±6.9) y el muelle (x = ±5.85)
	_add_static_box(root, "Sector1_2_SeawallCap_E", Vector3(6.85, 0.52, -14.0), Vector3(2.1, 1.04, 0.42), steel_dark_mat, [&"env_wall"], 12.0, 30.0)
	_add_static_box(root, "Sector1_2_SeawallCap_W", Vector3(-6.85, 0.52, -14.0), Vector3(2.1, 1.04, 0.42), steel_dark_mat, [&"env_wall"], 12.0, 30.0)
	# Pilotes del muelle bajando al agua oscura
	for pz: float in [-16.0, -22.0, -28.0, -34.0, -39.5]:
		for px: float in [-5.4, 0.0, 5.4]:
			_add_visual_box(root, "PierPiling_%d_%d" % [int(px), int(absf(pz))], Vector3(px, -1.2, pz), Vector3(0.45, 2.2, 0.45), steel_dark_mat)

	# Barandilla metálica Este del muelle mirando al océano (`env_wall` + `env_ledge`, no escalable al agua)
	var east_rail: StaticBody3D = _add_static_box(root, "Pier_EastRailing", Vector3(5.85, 0.62, -27.0), Vector3(0.24, 1.24, 26.2), steel_dark_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	east_rail.set_meta(&"env_ledge_direction", Vector3(1.0, 0.0, 0.0))

	# Paredes de cierre al fondo del muelle (z = -40.0) flanqueando la pasarela central de 3.4m
	var pier_wing_w: float = 5.8 - 1.7
	var pier_wing_cx: float = 1.7 + pier_wing_w * 0.5
	_add_static_box(root, "Pier_NorthRail_W", Vector3(-pier_wing_cx, 0.65, -40.0), Vector3(pier_wing_w + 0.15, 1.30, 0.28), steel_dark_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	_add_static_box(root, "Pier_NorthRail_E", Vector3(pier_wing_cx, 0.65, -40.0), Vector3(pier_wing_w + 0.15, 1.30, 0.28), steel_dark_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)

	# Lado Oeste del muelle: contenedores perimetrales + Caseta Aduanera "PUERTO 04" con puerta física (`InteractiveDoor`)
	_add_static_box(root, "Pier_WestCont_S", Vector3(-6.2, 1.4, -18.0), Vector3(2.2, 2.8, 8.0), cont_blue, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(root, "Pier_WestCont_N", Vector3(-6.2, 1.4, -35.2), Vector3(2.2, 2.8, 9.6), cont_red, [&"env_wall", &"env_no_climb"], 13.0, 34.0)

	# Caseta PUERTO 04 (x = -6.10..-9.70 sin solapar Pier_DeckSlab que termina en x = -6.10; z = -22.2..-29.8)
	_add_static_box(root, "Shed_Floor", Vector3(-7.90, -0.30, -26.0), Vector3(3.60, 0.60, 8.0), pier_concrete_mat, [&"env_no_climb"], 0.0, 0.0)
	_add_visual_box(root, "Shed_DoorThreshold", Vector3(-5.6, 0.008, -26.0), Vector3(0.32, 0.016, 1.32), steel_dark_mat)
	_add_static_box(root, "Shed_Roof", Vector3(-7.6, 3.25, -26.0), Vector3(4.4, 0.28, 8.2), steel_dark_mat, [&"env_no_climb"], 0.0, 0.0)
	_add_static_box(root, "Shed_BackWall", Vector3(-9.5, 1.6, -26.0), Vector3(0.26, 3.2, 8.0), shed_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(root, "Shed_SouthWall", Vector3(-7.6, 1.6, -22.1), Vector3(4.0, 3.2, 0.26), shed_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(root, "Shed_NorthWall", Vector3(-7.6, 1.6, -29.9), Vector3(4.0, 3.2, 0.26), shed_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(root, "Shed_Front_S", Vector3(-5.6, 1.6, -23.75), Vector3(0.26, 3.2, 3.3), shed_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(root, "Shed_Front_N", Vector3(-5.6, 1.6, -28.25), Vector3(0.26, 3.2, 3.3), shed_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(root, "Shed_Header", Vector3(-5.6, 2.75, -26.0), Vector3(0.26, 0.90, 1.24), shed_mat, [&"env_wall", &"env_no_climb"], 10.0, 24.0)

	_spawn_door(doors_root, "Door_Pier_Shed", Vector3(-5.6, 0.0, -26.0), 90.0, -1.0, false)

	# Letrero neón "PUERTO 04" sobre la caseta
	var neon_lbl: Label3D = Label3D.new()
	neon_lbl.name = "Puerto04Neon"
	neon_lbl.text = "PUERTO 04"
	neon_lbl.font_size = 76
	neon_lbl.modulate = Color(0.26, 0.92, 1.0, 1.0)
	neon_lbl.outline_modulate = Color(0.06, 0.28, 0.36, 1.0)
	neon_lbl.outline_size = 12
	neon_lbl.position = Vector3(-5.35, 3.68, -26.0)
	neon_lbl.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	root.add_child(neon_lbl)

	# Contenedor central escalable + pilas de carga en el muelle medio + bancos de niebla marina arrastrándose sobre el agua
	var pier_center: StaticBody3D = _add_static_box(root, "Pier_CenterCont", Vector3(2.4, 1.35, -23.5), Vector3(2.3, 2.7, 5.6), cont_green, [&"env_wall", &"env_parkour_platform"], 13.0, 34.0)
	pier_center.set_meta(&"env_climbable", true)
	_add_static_box(root, "Pier_Crate_1", Vector3(-2.4, 0.46, -19.5), Vector3(1.4, 0.92, 1.4), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(root, "Pier_Crate_2", Vector3(2.6, 0.46, -33.2), Vector3(1.5, 0.92, 1.3), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(root, "Pier_Crate_3", Vector3(-2.6, 0.46, -34.8), Vector3(1.3, 0.92, 1.5), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)

	_spawn_harbor_fog_bank(root, "HarborFog_Yard", Vector3(0.0, 0.42, 1.0), Color(0.24, 0.34, 0.44, 0.12), 7.5)
	_spawn_harbor_fog_bank(root, "HarborFog_Pier", Vector3(0.0, 0.48, -26.0), Color(0.22, 0.36, 0.48, 0.14), 8.5)
	_spawn_harbor_fog_bank(root, "HarborFog_ShipDeck", Vector3(0.0, DECK_Y + 0.55, -60.0), Color(0.26, 0.34, 0.44, 0.13), 8.0)
	_spawn_harbor_fog_bank(root, "HarborFog_Bridge", Vector3(0.0, BRIDGE_Y + 0.55, -94.0), Color(0.36, 0.24, 0.22, 0.13), 6.5)


func _build_drug_deal_setpiece_and_van() -> void:
	var set_root: Node3D = Node3D.new()
	set_root.name = "DrugDealSetpiece"
	add_child(set_root)

	var van_mat: StandardMaterial3D = _make_mat(Color(0.05, 0.055, 0.065, 1.0), 0.22, 0.55, 0.72)
	var tire_mat: StandardMaterial3D = _make_mat(Color(0.04, 0.04, 0.045, 1.0), 0.85, 0.0, 0.0)
	var glass_mat: StandardMaterial3D = _make_mat(Color(0.04, 0.07, 0.10, 1.0), 0.08, 0.25, 0.92)
	var table_mat: StandardMaterial3D = _make_mat(Color(0.18, 0.15, 0.13, 1.0), 0.65, 0.25, 0.10)
	var case_mat: StandardMaterial3D = _make_mat(Color(0.20, 0.22, 0.25, 1.0), 0.35, 0.75, 0.15)
	var brick_white: StandardMaterial3D = _make_mat(Color(0.92, 0.91, 0.88, 1.0), 0.55, 0.0, 0.18)
	var cash_green: StandardMaterial3D = _make_mat(Color(0.18, 0.42, 0.22, 1.0), 0.78, 0.0, 0.0)

	var headlight_mat: StandardMaterial3D = StandardMaterial3D.new()
	headlight_mat.albedo_color = Color(1.0, 0.95, 0.80, 1.0)
	headlight_mat.emission_enabled = true
	headlight_mat.emission = Color(1.0, 0.88, 0.62, 1.0)
	headlight_mat.emission_energy_multiplier = 5.5

	# 1. Furgoneta negra del cártel aparcada iluminando el trato (`x = -3.8, z = +5.6`)
	var van_root: Node3D = Node3D.new()
	van_root.name = "CartelVan"
	van_root.position = Vector3(-3.8, 0.0, 5.6)
	van_root.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	set_root.add_child(van_root)

	_add_static_box(van_root, "VanBody", Vector3(0.0, 0.98, 0.0), Vector3(1.92, 1.38, 4.45), van_mat, [&"env_wall"], 12.0, 32.0)
	_add_visual_box(van_root, "VanWindshield", Vector3(0.0, 1.32, -2.23), Vector3(1.66, 0.56, 0.06), glass_mat)
	for wx: float in [-0.92, 0.92]:
		for wz: float in [-1.45, 1.45]:
			_add_visual_box(van_root, "Tire_%d_%d" % [int(wx * 10), int(wz * 10)], Vector3(wx, 0.34, wz), Vector3(0.24, 0.68, 0.68), tire_mat)
	for hx: float in [-0.66, 0.66]:
		_add_visual_box(van_root, "Headlight_%d" % int(hx * 10), Vector3(hx, 0.72, -2.25), Vector3(0.30, 0.16, 0.06), headlight_mat)

	var van_spot: SpotLight3D = SpotLight3D.new()
	van_spot.position = Vector3(0.0, 0.85, -2.35)
	van_spot.light_color = Color(1.0, 0.90, 0.68, 1.0)
	van_spot.light_energy = 5.2
	van_spot.spot_range = 16.0
	van_spot.spot_angle = 42.0
	van_spot.shadow_enabled = true
	van_spot.shadow_bias = 0.032
	van_spot.shadow_normal_bias = 0.42
	van_spot.shadow_blur = 1.5
	van_spot.distance_fade_enabled = true
	van_spot.distance_fade_begin = 24.0
	van_spot.distance_fade_shadow = 16.0
	van_spot.distance_fade_length = 6.0
	van_root.add_child(van_spot)

	# 2. Mesa del intercambio de droga (z = +3.2): maletines abiertos, paquetes blancos y fajos de billetes
	var table_pos: Vector3 = Vector3(0.0, 0.42, 3.2)
	_add_static_box(set_root, "DealExchangeTable", table_pos, Vector3(1.65, 0.84, 0.92), table_mat, [&"env_low_obstacle"], 7.0, 22.0)

	# Maletín metálico izquierdo abierto con fajos verdes
	_add_visual_box(set_root, "BriefcaseBase", Vector3(-0.46, 0.88, 3.2), Vector3(0.46, 0.08, 0.34), case_mat)
	_add_visual_box(set_root, "BriefcaseLid", Vector3(-0.46, 1.06, 3.04), Vector3(0.46, 0.32, 0.04), case_mat)
	_add_visual_box(set_root, "CashStack_1", Vector3(-0.54, 0.93, 3.22), Vector3(0.14, 0.05, 0.08), cash_green)
	_add_visual_box(set_root, "CashStack_2", Vector3(-0.36, 0.93, 3.22), Vector3(0.14, 0.05, 0.08), cash_green)

	# Paquetes/ladrillos envueltos de contrabando apilados al centro-derecha
	for bx: float in [0.16, 0.42, 0.28]:
		_add_visual_box(set_root, "ContrabandBrick_%d" % int(bx * 100), Vector3(bx, 0.89, 3.16), Vector3(0.22, 0.09, 0.14), brick_white)
	_add_visual_box(set_root, "ContrabandBrick_Top", Vector3(0.29, 0.98, 3.18), Vector3(0.22, 0.09, 0.14), brick_white)

	# Luz cálida focal sobre la mesa del trato
	var table_light: OmniLight3D = OmniLight3D.new()
	table_light.position = Vector3(0.0, 2.35, 3.2)
	table_light.light_color = Color(1.0, 0.84, 0.56, 1.0)
	table_light.light_energy = 2.6
	table_light.omni_range = 7.5
	set_root.add_child(table_light)


func _build_cargo_ship_ss_nocturno() -> void:
	var ship_root: Node3D = Node3D.new()
	ship_root.name = "CargoShip_SS_Nocturno"
	add_child(ship_root)

	var doors_root: Node3D = get_node_or_null("InteractiveDoors") as Node3D
	if doors_root == null:
		doors_root = Node3D.new()
		doors_root.name = "InteractiveDoors"
		add_child(doors_root)

	var deck_mat: Material = _make_gritty_dock_mat(2, Color(0.24, 0.27, 0.30, 1.0), Color(0.20, 0.10, 0.05, 1.0), 0.46, 0.62, 0.58, 0.42, 0.68)
	var hull_upper_mat: Material = _make_gritty_dock_mat(2, Color(0.18, 0.20, 0.23, 1.0), Color(0.24, 0.11, 0.05, 1.0), 0.38, 0.68, 0.55, 0.52, 0.62)
	var hull_red_mat: Material = _make_gritty_dock_mat(0, Color(0.42, 0.11, 0.09, 1.0), Color(0.18, 0.07, 0.04, 1.0), 0.36, 0.72, 0.62, 0.56, 0.38)
	var cabin_white_mat: Material = _make_gritty_dock_mat(0, Color(0.42, 0.44, 0.46, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.45, 0.58, 0.46, 0.62, 0.26)
	var rail_mat: Material = _make_gritty_dock_mat(2, Color(0.28, 0.31, 0.34, 1.0), Color(0.22, 0.11, 0.05, 1.0), 0.55, 0.60, 0.52, 0.40, 0.78)
	_add_water_caustics(hull_red_mat, 3.4, 3.8)
	_add_water_caustics(hull_upper_mat, 3.4, 3.8)
	var crane_yellow: Material = _make_gritty_dock_mat(0, Color(0.76, 0.56, 0.16, 1.0), Color(0.24, 0.12, 0.05, 1.0), 0.48, 0.62, 0.48, 0.48, 0.52)
	var cont_blue: Material = _make_gritty_dock_mat(0, Color(0.18, 0.36, 0.58, 1.0), Color(0.22, 0.11, 0.055, 1.0), 0.42, 0.64, 0.56, 0.52, 0.52)
	var cont_red: Material = _make_gritty_dock_mat(0, Color(0.68, 0.20, 0.18, 1.0), Color(0.24, 0.11, 0.055, 1.0), 0.42, 0.66, 0.56, 0.54, 0.52)
	var crate_mat: Material = _make_gritty_dock_mat(1, Color(0.74, 0.62, 0.48, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.68, 0.58, 0.42, 0.74, 0.04)
	var cabin_window_mat: StandardMaterial3D = StandardMaterial3D.new()
	cabin_window_mat.albedo_color = Color(1.0, 0.86, 0.58, 1.0)
	cabin_window_mat.emission_enabled = true
	cabin_window_mat.emission = Color(1.0, 0.72, 0.32, 1.0)
	cabin_window_mat.emission_energy_multiplier = 2.8

	# =========================================================================
	# ZONA 3: PASARELA DE ABORDAJE (z = -40.0 .. -48.0, y = 0.0 -> 2.40)
	# =========================================================================
	_build_smooth_ramp_with_steps(ship_root, "BoardingGangplank", -40.0, -48.0, PIER_Y, DECK_Y, 1.70, 16, deck_mat, rail_mat, true)

	# =========================================================================
	# CASCO EXTERIOR DEL BUQUE CARGUERO "SS NOCTURNO" (bajo la cubierta y = 2.20 para CERO Z-fighting con MainDeck_Slab)
	# =========================================================================
	_add_visual_box(ship_root, "Hull_LowerRed", Vector3(0.0, -0.55, -76.0), Vector3(13.2, 2.8, 55.6), hull_red_mat)
	_add_visual_box(ship_root, "Hull_UpperSteel", Vector3(0.0, 1.38, -76.0), Vector3(13.5, 1.64, 55.6), hull_upper_mat)
	# Proa estilizada al norte (z = -103.5..-109)
	_add_visual_box(ship_root, "Hull_BowTaper", Vector3(0.0, 1.8, -106.0), Vector3(8.4, 5.2, 5.4), hull_upper_mat)

	var ship_name: Label3D = Label3D.new()
	ship_name.text = "S.S. NOCTURNO"
	ship_name.font_size = 72
	ship_name.modulate = Color(0.92, 0.90, 0.84, 0.92)
	ship_name.position = Vector3(6.82, 1.85, -56.0)
	ship_name.rotation_degrees = Vector3(0.0, 90.0, 0.0)
	ship_root.add_child(ship_name)

	# Grúa industrial amarilla sobresaliendo sobre la cubierta de carga
	_add_visual_box(ship_root, "DeckCrane_Base", Vector3(-5.6, DECK_Y + 3.4, -61.0), Vector3(1.2, 6.8, 1.2), crane_yellow)
	var crane_arm: MeshInstance3D = MeshInstance3D.new()
	var cam: BoxMesh = BoxMesh.new()
	cam.size = Vector3(0.65, 0.65, 13.5)
	cam.material = crane_yellow
	crane_arm.mesh = cam
	crane_arm.position = Vector3(-2.0, DECK_Y + 7.6, -63.0)
	crane_arm.rotation_degrees = Vector3(14.0, -28.0, 0.0)
	ship_root.add_child(crane_arm)

	# =========================================================================
	# ZONA 4: CUBIERTA PRINCIPAL DEL BARCO (y = 2.40, z = -48.45 .. -76.0, ancho 12.8m)
	# =========================================================================
	_add_static_box(ship_root, "MainDeck_Slab", Vector3(0.0, DECK_Y - 0.18, -62.225), Vector3(13.2, 0.36, 27.55), deck_mat, [], 0.0, 0.0)

	# Bordas perimetrales metálicas de la cubierta (`env_wall` + `env_ledge`, no escalables)
	var deck_rail_w: StaticBody3D = _add_static_box(ship_root, "Deck_WestBulwark", Vector3(-6.45, DECK_Y + 0.68, -62.0), Vector3(0.28, 1.36, 28.2), hull_upper_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	deck_rail_w.set_meta(&"env_ledge_direction", Vector3(-1.0, 0.0, 0.0))
	var deck_rail_e: StaticBody3D = _add_static_box(ship_root, "Deck_EastBulwark", Vector3(6.45, DECK_Y + 0.68, -62.0), Vector3(0.28, 1.36, 28.2), hull_upper_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	deck_rail_e.set_meta(&"env_ledge_direction", Vector3(1.0, 0.0, 0.0))

	# Borda Sur del barco (z = -48.0) dejando abierta la desembocadura de la pasarela (3.4m)
	var d_wing_w: float = 6.45 - 1.7
	var d_wing_cx: float = 1.7 + d_wing_w * 0.5
	_add_static_box(ship_root, "Deck_SouthBulwark_W", Vector3(-d_wing_cx, DECK_Y + 0.68, -48.0), Vector3(d_wing_w + 0.15, 1.36, 0.28), hull_upper_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	_add_static_box(ship_root, "Deck_SouthBulwark_E", Vector3(d_wing_cx, DECK_Y + 0.68, -48.0), Vector3(d_wing_w + 0.15, 1.36, 0.28), hull_upper_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)

	# Contenedores de contrabando sobre la cubierta principal (`env_wall`, NE y NW escalables para sigilo aéreo)
	_add_static_box(ship_root, "ShipCont_SW", Vector3(-3.8, DECK_Y + 1.35, -55.0), Vector3(2.4, 2.7, 5.8), cont_blue, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	var ship_ne: StaticBody3D = _add_static_box(ship_root, "ShipCont_NE", Vector3(3.8, DECK_Y + 1.35, -62.5), Vector3(2.4, 2.7, 6.2), cont_red, [&"env_wall", &"env_parkour_platform"], 13.0, 34.0)
	ship_ne.set_meta(&"env_climbable", true)
	var ship_nw: StaticBody3D = _add_static_box(ship_root, "ShipCont_NW", Vector3(-3.6, DECK_Y + 1.35, -68.5), Vector3(2.4, 2.7, 5.4), cont_red, [&"env_wall", &"env_parkour_platform"], 13.0, 34.0)
	ship_nw.set_meta(&"env_climbable", true)
	_add_visual_box(ship_root, "ShipCont_StackTop", Vector3(-3.8, DECK_Y + 4.0, -55.0), Vector3(2.4, 2.6, 5.6), cont_red)

	# Cajas de carga en cubierta (`env_low_obstacle`)
	_add_static_box(ship_root, "DeckCrate_1", Vector3(2.4, DECK_Y + 0.45, -53.2), Vector3(1.3, 0.90, 1.3), crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(ship_root, "DeckCrate_2", Vector3(0.4, DECK_Y + 0.45, -66.5), Vector3(1.4, 0.90, 1.1), crate_mat, [&"env_low_obstacle"], 7.0, 22.0)

	# Mamparo frontal de la superestructura (z = -76.0) con paso central abierto (ancho 3.6m) + 2 puertas laterales
	_add_static_box(ship_root, "SuperStruct_Face_W", Vector3(-4.1, DECK_Y + 1.5, -76.0), Vector3(4.6, 3.0, 0.30), cabin_white_mat, [&"env_wall"], 13.0, 34.0)
	_add_static_box(ship_root, "SuperStruct_Face_E", Vector3(4.1, DECK_Y + 1.5, -76.0), Vector3(4.6, 3.0, 0.30), cabin_white_mat, [&"env_wall"], 13.0, 34.0)

	# =========================================================================
	# ZONA 5: CORREDOR INTERIOR DEL BARCO + ESCALERA AL PUENTE SUPERIOR (z = -76.00 .. -80.00 sin solapar MainDeck_Slab)
	# =========================================================================
	_add_static_box(ship_root, "ShipCorridor_Slab", Vector3(0.0, DECK_Y - 0.18, -78.0), Vector3(12.8, 0.36, 4.0), deck_mat, [], 0.0, 0.0)
	_add_visual_box(ship_root, "Sector4_5_DoorSill", Vector3(0.0, DECK_Y + 0.008, -76.0), Vector3(3.9, 0.016, 0.28), rail_mat)
	_add_static_box(ship_root, "ShipCorridor_Ceil", Vector3(0.0, BRIDGE_Y - 0.18, -77.9), Vector3(12.8, 0.36, 3.8), cabin_white_mat, [], 0.0, 0.0)
	_add_static_box(ship_root, "ShipCorridor_Wall_W", Vector3(-2.1, DECK_Y + 1.5, -78.0), Vector3(0.24, 3.0, 4.2), cabin_white_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(ship_root, "ShipCorridor_Wall_E", Vector3(2.1, DECK_Y + 1.5, -78.0), Vector3(0.24, 3.0, 4.2), cabin_white_mat, [&"env_wall"], 12.0, 32.0)

	# Escalera interior caminable (z = -80.0 .. -86.5, y = 2.40 -> 5.40, ángulo 24.8°)
	_build_smooth_ramp_with_steps(ship_root, "ShipBridgeStairs", -80.0, -86.5, DECK_Y, BRIDGE_Y, 1.80, 16, deck_mat, rail_mat, true)

	# =========================================================================
	# ZONA 6: PUENTE SUPERIOR DEL BARCO — ARENA DEL LÍDER DE LA MAFIA (y = 5.40)
	# =========================================================================
	var br_hw: float = 6.0
	_add_static_box(ship_root, "BridgeDeck_Slab", Vector3(0.0, BRIDGE_Y - 0.18, -94.725), Vector3(12.6, 0.36, 15.55), deck_mat, [], 0.0, 0.0)

	# Barandillas del puente superior (`env_wall` + `env_ledge`, no escalables)
	var b_rail_w: StaticBody3D = _add_static_box(ship_root, "Bridge_Rail_W", Vector3(-br_hw, BRIDGE_Y + 0.65, -94.5), Vector3(0.26, 1.30, 16.2), rail_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 14.0, 36.0)
	b_rail_w.set_meta(&"env_ledge_direction", Vector3(-1.0, 0.0, 0.0))
	var b_rail_e: StaticBody3D = _add_static_box(ship_root, "Bridge_Rail_E", Vector3(br_hw, BRIDGE_Y + 0.65, -94.5), Vector3(0.26, 1.30, 16.2), rail_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 14.0, 36.0)
	b_rail_e.set_meta(&"env_ledge_direction", Vector3(1.0, 0.0, 0.0))

	# Barandilla Sur del puente flanqueando la llegada de la escalera (ancho 3.6m en z = -86.5)
	var br_wing_w: float = br_hw - 1.8
	var br_wing_cx: float = 1.8 + br_wing_w * 0.5
	_add_static_box(ship_root, "Bridge_Rail_SW", Vector3(-br_wing_cx, BRIDGE_Y + 0.65, -86.5), Vector3(br_wing_w + 0.15, 1.30, 0.26), rail_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)
	_add_static_box(ship_root, "Bridge_Rail_SE", Vector3(br_wing_cx, BRIDGE_Y + 0.65, -86.5), Vector3(br_wing_w + 0.15, 1.30, 0.26), rail_mat, [&"env_wall", &"env_ledge", &"env_no_climb"], 13.0, 36.0)

	# Cabina de mando / timonera al fondo Norte (`z = -102.5`) con ventanas iluminadas, mástil radar y 2 puertas físicas
	_add_static_box(ship_root, "Wheelhouse_Center", Vector3(0.0, BRIDGE_Y + 2.0, -102.6), Vector3(5.6, 4.0, 0.45), cabin_white_mat, [&"env_wall"], 14.0, 38.0)
	_add_static_box(ship_root, "Wheelhouse_FarW", Vector3(-5.15, BRIDGE_Y + 2.0, -102.6), Vector3(1.7, 4.0, 0.45), cabin_white_mat, [&"env_wall"], 14.0, 38.0)
	_add_static_box(ship_root, "Wheelhouse_FarE", Vector3(5.15, BRIDGE_Y + 2.0, -102.6), Vector3(1.7, 4.0, 0.45), cabin_white_mat, [&"env_wall"], 14.0, 38.0)
	_add_static_box(ship_root, "Wheelhouse_HeadL", Vector3(-3.55, BRIDGE_Y + 3.15, -102.6), Vector3(1.5, 1.7, 0.45), cabin_white_mat, [&"env_wall"], 10.0, 24.0)
	_add_static_box(ship_root, "Wheelhouse_HeadR", Vector3(3.55, BRIDGE_Y + 3.15, -102.6), Vector3(1.5, 1.7, 0.45), cabin_white_mat, [&"env_wall"], 10.0, 24.0)
	_add_static_box(ship_root, "Wheelhouse_Back", Vector3(0.0, BRIDGE_Y + 2.0, -105.6), Vector3(12.2, 4.0, 0.4), cabin_white_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(ship_root, "Wheelhouse_Floor", Vector3(0.0, BRIDGE_Y - 0.18, -104.05), Vector3(12.2, 0.36, 3.10), deck_mat, [], 0.0, 0.0)
	_add_visual_box(ship_root, "Sector6_WheelhouseSill", Vector3(0.0, BRIDGE_Y + 0.008, -102.5), Vector3(11.8, 0.016, 0.26), rail_mat)
	_add_visual_box(ship_root, "Wheelhouse_Windows", Vector3(0.0, BRIDGE_Y + 2.55, -102.32), Vector3(4.8, 1.05, 0.08), cabin_window_mat)
	_add_visual_box(ship_root, "RadarMast", Vector3(0.0, BRIDGE_Y + 6.2, -103.2), Vector3(0.32, 4.8, 0.32), rail_mat)
	_add_visual_box(ship_root, "RadarBar", Vector3(0.0, BRIDGE_Y + 8.1, -103.2), Vector3(2.8, 0.18, 0.24), rail_mat)

	# 2 puertas físicas de la timonera por donde salen los guardaespaldas del Líder de la Mafia
	_spawn_door(doors_root, "Door_Bridge_L", Vector3(-3.55, BRIDGE_Y, -102.5), 0.0, 1.0, false)
	_spawn_door(doors_root, "Door_Bridge_R", Vector3(3.55, BRIDGE_Y, -102.5), 0.0, -1.0, false)

	# 2 pilares de acero + cajas de contrabando en la arena final
	_add_static_box(ship_root, "Bridge_Pillar_L", Vector3(-3.3, BRIDGE_Y + 1.8, -92.5), Vector3(0.55, 3.6, 0.55), rail_mat, [&"env_wall", &"env_no_climb"], 14.0, 38.0)
	_add_static_box(ship_root, "Bridge_Pillar_R", Vector3(3.3, BRIDGE_Y + 1.8, -92.5), Vector3(0.55, 3.6, 0.55), rail_mat, [&"env_wall", &"env_no_climb"], 14.0, 38.0)
	_add_static_box(ship_root, "Bridge_Cargo_W", Vector3(-4.6, BRIDGE_Y + 0.48, -97.5), Vector3(1.4, 0.96, 1.6), crate_mat, [&"env_low_obstacle"], 8.0, 24.0)
	_add_static_box(ship_root, "Bridge_Cargo_E", Vector3(4.6, BRIDGE_Y + 0.48, -97.5), Vector3(1.4, 0.96, 1.6), crate_mat, [&"env_low_obstacle"], 8.0, 24.0)


## Sella herméticamente todos los bordes del puerto y barco contra caídas/escapes por parkour,
## y añade rutas de sigilo en suelo (coberturas) y en altura (pasarelas sobre contenedores tácticos).
func _build_docks_containment_and_stealth_routes() -> void:
	var seal_root: Node3D = Node3D.new()
	seal_root.name = "DocksContainmentAndStealth"
	add_child(seal_root)

	var wood_crate_mat: Material = _make_gritty_dock_mat(1, Color(0.72, 0.60, 0.46, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.68, 0.58, 0.42, 0.74, 0.04)
	var catwalk_mat: Material = _make_gritty_dock_mat(2, Color(0.32, 0.36, 0.40, 1.0), Color(0.24, 0.12, 0.06, 1.0), 0.62, 0.64, 0.52, 0.44, 0.78)

	# -------------------------------------------------------------------------
	# 1. SELLADO PERIMETRAL INVISIBLE (Capa 65 = World + PlayerBlocker, env_boundary + env_no_climb)
	#    Evita caer al océano o salirse del mapa incluso trepando sobre contenedores interiores.
	# -------------------------------------------------------------------------
	# Zona 1 (Explanada de contenedores): Sur, Oeste y Este
	_add_invisible_boundary(seal_root, "Seal_Yard_South", Vector3(0.0, 6.0, 18.25), Vector3(16.0, 12.0, 0.45))
	_add_invisible_boundary(seal_root, "Seal_Yard_West", Vector3(-5.72, 6.0, 2.1), Vector3(0.42, 12.0, 32.6))
	_add_invisible_boundary(seal_root, "Seal_Yard_East", Vector3(5.72, 6.0, 2.1), Vector3(0.42, 12.0, 32.6))

	# Zona 2 (Muelle sobre el agua): Borde Este, bordes Oeste sin bloquear la puerta de la caseta PUERTO 04, y cierre Norte
	_add_invisible_boundary(seal_root, "Seal_Pier_East", Vector3(5.90, 6.0, -27.1), Vector3(0.42, 12.0, 26.8))
	_add_invisible_boundary(seal_root, "Seal_Pier_WestS", Vector3(-5.12, 6.0, -18.05), Vector3(0.42, 12.0, 8.3))
	_add_invisible_boundary(seal_root, "Seal_Pier_WestN", Vector3(-5.12, 6.0, -35.05), Vector3(0.42, 12.0, 10.5))
	_add_invisible_boundary(seal_root, "Seal_Pier_ShedTop", Vector3(-5.60, 7.8, -26.0), Vector3(0.42, 8.8, 8.4))
	_add_invisible_boundary(seal_root, "Seal_Pier_ShedBack", Vector3(-9.65, 6.0, -26.0), Vector3(0.42, 12.0, 8.6))
	_add_invisible_boundary(seal_root, "Seal_Pier_NorthW", Vector3(-3.88, 6.0, -40.08), Vector3(4.30, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Pier_NorthE", Vector3(3.88, 6.0, -40.08), Vector3(4.30, 12.0, 0.42))

	# Zona 3 (Pasarela de abordaje al buque)
	_add_invisible_boundary(seal_root, "Seal_Gangplank_W", Vector3(-1.86, 7.0, -44.0), Vector3(0.38, 12.0, 8.6))
	_add_invisible_boundary(seal_root, "Seal_Gangplank_E", Vector3(1.86, 7.0, -44.0), Vector3(0.38, 12.0, 8.6))

	# Zona 4 (Cubierta principal del S.S. Nocturno)
	_add_invisible_boundary(seal_root, "Seal_Deck_SouthW", Vector3(-4.18, DECK_Y + 6.0, -48.0), Vector3(4.90, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Deck_SouthE", Vector3(4.18, DECK_Y + 6.0, -48.0), Vector3(4.90, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Deck_West", Vector3(-6.48, DECK_Y + 6.0, -62.0), Vector3(0.42, 12.0, 28.6))
	_add_invisible_boundary(seal_root, "Seal_Deck_East", Vector3(6.48, DECK_Y + 6.0, -62.0), Vector3(0.42, 12.0, 28.6))
	_add_invisible_boundary(seal_root, "Seal_Deck_SuperW", Vector3(-4.25, DECK_Y + 6.0, -76.0), Vector3(4.70, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Deck_SuperE", Vector3(4.25, DECK_Y + 6.0, -76.0), Vector3(4.70, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Deck_CorridorTop", Vector3(0.0, BRIDGE_Y + 4.5, -76.0), Vector3(4.50, 9.0, 0.42))

	# Zona 5 & 6 (Escalera interior y Puente Superior de Don Moretti)
	_add_invisible_boundary(seal_root, "Seal_BridgeStair_W", Vector3(-1.98, BRIDGE_Y + 4.5, -83.25), Vector3(0.36, 11.0, 7.2))
	_add_invisible_boundary(seal_root, "Seal_BridgeStair_E", Vector3(1.98, BRIDGE_Y + 4.5, -83.25), Vector3(0.36, 11.0, 7.2))
	_add_invisible_boundary(seal_root, "Seal_Stair_Head", Vector3(0.0, BRIDGE_Y + 4.9, -79.9), Vector3(4.30, 10.0, 0.30))
	_add_invisible_boundary(seal_root, "Seal_Bridge_SouthW", Vector3(-4.02, BRIDGE_Y + 6.0, -86.5), Vector3(4.35, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Bridge_SouthE", Vector3(4.02, BRIDGE_Y + 6.0, -86.5), Vector3(4.35, 12.0, 0.42))
	_add_invisible_boundary(seal_root, "Seal_Bridge_West", Vector3(-6.05, BRIDGE_Y + 6.0, -96.0), Vector3(0.42, 12.0, 19.6))
	_add_invisible_boundary(seal_root, "Seal_Bridge_East", Vector3(6.05, BRIDGE_Y + 6.0, -96.0), Vector3(0.42, 12.0, 19.6))
	_add_invisible_boundary(seal_root, "Seal_Bridge_North", Vector3(0.0, BRIDGE_Y + 6.0, -105.75), Vector3(12.6, 12.0, 0.45))
	_add_invisible_boundary(seal_root, "Seal_Wheelhouse_Roof", Vector3(0.0, BRIDGE_Y + 4.18, -104.1), Vector3(12.4, 0.42, 3.6))
	_add_invisible_boundary(seal_root, "Seal_Docks_SkyCap", Vector3(0.0, 14.8, -44.0), Vector3(18.0, 0.50, 132.0))

	# -------------------------------------------------------------------------
	# 2. COBERTURAS DE SIGILO + RUTAS DE PARKOUR EN ALTURA (sobre contenedores interiores)
	# -------------------------------------------------------------------------
	# Zona 1: Flanqueo sigiloso por el borde Este y acceso elevado sobre Z1_MidCont_W -> pasarela -> Z1_MidCont_E
	_add_static_box(seal_root, "Z1_StealthCover_E1", Vector3(4.15, 0.46, 4.6), Vector3(1.25, 0.92, 1.45), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(seal_root, "Z1_StealthCover_E2", Vector3(4.20, 0.46, -1.2), Vector3(1.20, 0.92, 1.50), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(seal_root, "Z1_ClimbStep_W", Vector3(-1.55, 0.48, -4.1), Vector3(1.15, 0.96, 1.15), wood_crate_mat, [&"env_low_obstacle"], 7.0, 20.0)
	var yard_bridge: StaticBody3D = _add_static_box(seal_root, "Z1_ContainerCatwalk", Vector3(0.10, 2.66, -8.8), Vector3(4.85, 0.14, 1.25), catwalk_mat, [&"env_parkour_platform"], 0.0, 0.0)
	yard_bridge.set_meta(&"env_climbable", true)
	_add_static_box(seal_root, "Z1_ClimbStep_E", Vector3(1.80, 0.48, -13.2), Vector3(1.15, 0.96, 1.15), wood_crate_mat, [&"env_low_obstacle"], 7.0, 20.0)

	# Zona 2 (Muelle): Cobertura en ambos carriles + caja de subida al contenedor central del muelle
	_add_static_box(seal_root, "Pier_ClimbStep_Center", Vector3(0.68, 0.48, -20.5), Vector3(1.15, 0.96, 1.15), wood_crate_mat, [&"env_low_obstacle"], 7.0, 20.0)
	_add_static_box(seal_root, "Pier_StealthCover_W", Vector3(-3.35, 0.46, -29.4), Vector3(1.30, 0.92, 1.40), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(seal_root, "Pier_StealthCover_E", Vector3(4.35, 0.46, -28.2), Vector3(1.20, 0.92, 1.50), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)

	# Zona 4 (Cubierta del Barco): Cobertura al abordar + pasarela elevada uniendo ShipCont_NE y ShipCont_NW
	_add_static_box(seal_root, "Deck_StealthCover_Entry", Vector3(-2.15, DECK_Y + 0.46, -50.8), Vector3(1.30, 0.92, 1.25), wood_crate_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(seal_root, "Deck_ClimbStep_NE", Vector3(1.98, DECK_Y + 0.48, -59.2), Vector3(1.15, 0.96, 1.15), wood_crate_mat, [&"env_low_obstacle"], 7.0, 20.0)
	_add_static_box(seal_root, "Deck_ClimbStep_NW", Vector3(-1.78, DECK_Y + 0.48, -65.5), Vector3(1.15, 0.96, 1.15), wood_crate_mat, [&"env_low_obstacle"], 7.0, 20.0)
	var deck_bridge: StaticBody3D = _add_static_box(seal_root, "Deck_ContainerCatwalk", Vector3(0.10, DECK_Y + 2.66, -65.5), Vector3(5.25, 0.14, 1.25), catwalk_mat, [&"env_parkour_platform"], 0.0, 0.0)
	deck_bridge.set_meta(&"env_climbable", true)


## Ciudad, barcos y muelles que rodean el puerto, y el relleno visible del propio muelle.
func _build_harbor_surroundings() -> void:
	var backdrop: HarborBackdrop = HarborBackdrop.new()
	backdrop.name = "HarborBackdrop"
	add_child(backdrop)
	var wire: ShaderMaterial = ShaderMaterial.new()
	wire.shader = load("res://shaders/chain_link.gdshader") as Shader
	var window: StandardMaterial3D = _make_mat(Color(1.0, 0.86, 0.58, 1.0), 0.4, 0.0, 0.0)
	window.emission_enabled = true
	window.emission = Color(1.0, 0.72, 0.32, 1.0)
	window.emission_energy_multiplier = 1.8
	var mats: Dictionary[StringName, Material] = {
		&"steel": _make_gritty_dock_mat(2, Color(0.34, 0.38, 0.42, 1.0), Color(0.24, 0.12, 0.06, 1.0), 0.55, 0.60, 0.52, 0.42, 0.74),
		&"rust": _make_gritty_dock_mat(0, Color(0.46, 0.28, 0.18, 1.0), Color(0.20, 0.09, 0.045, 1.0), 0.42, 0.76, 0.52, 0.66, 0.44),
		&"red": _make_gritty_dock_mat(0, Color(0.68, 0.20, 0.18, 1.0), Color(0.24, 0.11, 0.055, 1.0), 0.42, 0.66, 0.56, 0.54, 0.52),
		&"blue": _make_gritty_dock_mat(0, Color(0.18, 0.36, 0.58, 1.0), Color(0.22, 0.11, 0.055, 1.0), 0.42, 0.64, 0.56, 0.52, 0.52),
		&"green": _make_gritty_dock_mat(0, Color(0.20, 0.42, 0.28, 1.0), Color(0.24, 0.12, 0.06, 1.0), 0.42, 0.66, 0.54, 0.56, 0.48),
		&"wood": _make_gritty_dock_mat(1, Color(0.76, 0.64, 0.50, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.68, 0.58, 0.42, 0.74, 0.04),
		&"cabin": _make_gritty_dock_mat(2, Color(0.46, 0.48, 0.50, 1.0), Color(0.22, 0.14, 0.09, 1.0), 0.45, 0.52, 0.46, 0.60, 0.24),
		&"hull": _make_gritty_dock_mat(2, Color(0.18, 0.20, 0.23, 1.0), Color(0.24, 0.11, 0.05, 1.0), 0.38, 0.68, 0.55, 0.52, 0.62),
		&"yellow": _make_gritty_dock_mat(2, Color(0.76, 0.56, 0.16, 1.0), Color(0.24, 0.12, 0.05, 1.0), 0.48, 0.55, 0.48, 0.52, 0.30),
		&"orange": _make_gritty_dock_mat(2, Color(1.9, 0.52, 0.14, 1.0), Color(0.30, 0.12, 0.06, 1.0), 0.62, 0.40, 0.58, 0.52, 0.05),
		&"white": _make_gritty_dock_mat(2, Color(1.7, 1.75, 1.75, 1.0), Color(0.24, 0.13, 0.07, 1.0), 0.62, 0.60, 0.55, 0.50, 0.25),
		&"rubber": _make_gritty_dock_mat(2, Color(0.10, 0.10, 0.11, 1.0), Color(0.06, 0.055, 0.05, 1.0), 0.90, 0.60, 0.62, 0.74, 0.0),
		&"window": window,
		&"mesh": wire,
	}
	# El agua también ilumina lo que cuelga sobre ella
	for key: StringName in [&"steel", &"hull", &"rubber", &"wood"]:
		_add_water_caustics(mats[key], 3.4, 2.6)
	var dressing: DocksDressing = DocksDressing.new()
	dressing.name = "DocksDressing"
	add_child(dressing)
	dressing.build(self, mats, backdrop)


## Nadie se queda en el agua: el jugador vuelve a su último suelo firme y los rivales al centro del recorrido.
func _rescue_from_water(delta: float) -> void:
	_rescue_left -= delta
	if _rescue_left > 0.0:
		return
	_rescue_left = 0.25
	if _player != null and is_instance_valid(_player):
		var at: Vector3 = _player.global_position
		if at.y < WATER_Y - 0.4:
			spawn_water_splash(Vector3(at.x, WATER_Y + 0.1, at.z), 1.6)
			_player.global_position = _dry_spot + Vector3(0.0, 0.2, 0.0)
			if _player is CharacterBody3D:
				(_player as CharacterBody3D).velocity = Vector3.ZERO
		elif _player is CharacterBody3D and (_player as CharacterBody3D).is_on_floor() and at.y > PIER_Y - 0.1 and absf(at.x) < 5.6:
			_dry_spot = at
	if _enemies_container == null:
		return
	for child: Node in _enemies_container.get_children():
		var body: CharacterBody3D = child as CharacterBody3D
		if body == null or body.global_position.y > WATER_Y - 0.4:
			continue
		var z: float = clampf(body.global_position.z, -101.0, 16.0)
		var floor_y: float = BRIDGE_Y if z < -87.0 else (DECK_Y if z < -48.6 else 0.0)
		if z < -39.0 and z > -49.5:
			z = -38.0
			floor_y = 0.0
		elif z < -76.0 and z > -88.0:
			z = -74.0
			floor_y = DECK_Y
		spawn_water_splash(Vector3(body.global_position.x, WATER_Y + 0.1, body.global_position.z), 1.6)
		body.global_position = Vector3(0.0, floor_y + 0.3, z)
		body.velocity = Vector3.ZERO


func _add_invisible_boundary(parent: Node3D, node_name: String, pos: Vector3, box_size: Vector3) -> StaticBody3D:
	# Los cierres verticales van del fondo del agua hasta el techo invisible: sin rendijas por arriba ni por abajo
	if box_size.y > 1.0:
		var top: float = maxf(pos.y + box_size.y * 0.5, SEAL_TOP)
		var bottom: float = pos.y - box_size.y * 0.5
		if bottom < 1.2:
			bottom = SEAL_BOTTOM
		pos.y = (top + bottom) * 0.5
		box_size.y = top - bottom
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 65
	body.collision_mask = 0
	body.add_to_group(&"env_boundary")
	body.add_to_group(&"env_no_climb")
	parent.add_child(body)
	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = box_size
	col.shape = sh
	body.add_child(col)
	return body


func _build_smooth_ramp_with_steps(
	parent: Node3D,
	ramp_name: String,
	z_start: float,
	z_end: float,
	y_start: float,
	y_end: float,
	half_w: float,
	step_count: int,
	deck_mat: Material,
	rail_mat: Material,
	with_side_rails: bool
) -> void:
	var root: Node3D = Node3D.new()
	root.name = ramp_name
	parent.add_child(root)

	# Enlace de navegación multi-nivel para que los NPCs suban/bajen escaleras del muelle y barco sin trabarse
	var stair_link: Node3D = Node3D.new()
	stair_link.name = ramp_name + "_NavLink"
	var z_step_dir: float = signf(z_end - z_start)
	stair_link.set_meta(&"stair_bottom_local", Vector3(0.0, y_start, z_start - z_step_dir * 1.0))
	stair_link.set_meta(&"stair_mid_local", Vector3(0.0, (y_start + y_end) * 0.5, (z_start + z_end) * 0.5))
	stair_link.set_meta(&"stair_top_local", Vector3(0.0, y_end, z_end + z_step_dir * 1.0))
	stair_link.add_to_group(&"env_stair_flight")
	root.add_child(stair_link)

	var run: float = absf(z_end - z_start)
	var rise: float = y_end - y_start
	var angle: float = atan2(rise, run)
	var ramp_len: float = sqrt(run * run + rise * rise)
	var ramp_thick: float = 0.32
	var mid_z: float = (z_start + z_end) * 0.5
	var mid_y: float = (y_start + y_end) * 0.5

	# Rampa colisionable suave (rotación +angle alrededor de X eleva -Z hacia +Y)
	var ramp_body: StaticBody3D = StaticBody3D.new()
	ramp_body.name = ramp_name + "_SmoothCollider"
	ramp_body.collision_layer = 1
	ramp_body.collision_mask = 0
	ramp_body.position = Vector3(
		0.0,
		mid_y - (ramp_thick * 0.5) * cos(angle),
		mid_z - (ramp_thick * 0.5) * sin(angle)
	)
	ramp_body.rotation = Vector3(angle, 0.0, 0.0)
	root.add_child(ramp_body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(half_w * 2.0 + 0.08, ramp_thick, ramp_len)
	col.shape = sh
	ramp_body.add_child(col)

	# Chaflán superior exacto sin escalón: une la rampa en (z_end + 0.45) con la cubierta plana en (z_end - 0.45)
	var half_span: float = 0.45
	var b_y1: float = y_end - half_span * tan(angle)
	var b_run: float = half_span * 2.0
	var b_rise: float = y_end - b_y1
	var bevel_ang: float = atan2(b_rise, b_run)
	var bevel_len: float = sqrt(b_run * b_run + b_rise * b_rise) + 0.04
	var b_mid_z: float = z_end
	var b_mid_y: float = (b_y1 + y_end) * 0.5
	var bevel_body: StaticBody3D = StaticBody3D.new()
	bevel_body.name = ramp_name + "_TopBevel"
	bevel_body.collision_layer = 1
	bevel_body.collision_mask = 0
	bevel_body.position = Vector3(0.0, b_mid_y - 0.14 * cos(bevel_ang), b_mid_z - 0.14 * sin(bevel_ang))
	bevel_body.rotation = Vector3(bevel_ang, 0.0, 0.0)
	root.add_child(bevel_body)
	var b_col: CollisionShape3D = CollisionShape3D.new()
	var b_sh: BoxShape3D = BoxShape3D.new()
	b_sh.size = Vector3(half_w * 2.0 + 0.06, 0.28, bevel_len)
	b_col.shape = b_sh
	bevel_body.add_child(b_col)
	var b_mi: MeshInstance3D = MeshInstance3D.new()
	var b_bm: BoxMesh = BoxMesh.new()
	b_bm.size = Vector3(half_w * 2.0, 0.28, bevel_len)
	b_bm.material = deck_mat
	b_mi.mesh = b_bm
	b_mi.position = Vector3(0.0, -0.006, 0.0)
	bevel_body.add_child(b_mi)

	var base_mi: MeshInstance3D = MeshInstance3D.new()
	var base_bm: BoxMesh = BoxMesh.new()
	base_bm.size = Vector3(half_w * 2.0, ramp_thick, ramp_len)
	base_bm.material = deck_mat
	base_mi.mesh = base_bm
	ramp_body.add_child(base_mi)

	# Escalones con colisión física individual en Capa 128 (`env_stair_step`) para Foot-IK real escalón por escalón
	var step_dz: float = run / float(step_count)
	var step_dy: float = rise / float(step_count)
	for s: int in range(step_count):
		var sz: float = z_start - (float(s) + 0.5) * step_dz
		var sy: float = y_start + (float(s) + 0.5) * step_dy
		var step_size: Vector3 = Vector3(half_w * 2.0 - 0.08, maxf(0.06, step_dy * 0.85), step_dz * 0.88)

		var step_body: StaticBody3D = StaticBody3D.new()
		step_body.name = "%s_Step_%02d" % [ramp_name, s]
		step_body.position = Vector3(0.0, sy, sz)
		step_body.collision_layer = 128
		step_body.collision_mask = 0
		step_body.add_to_group(&"env_stair_step")
		root.add_child(step_body)

		var s_col: CollisionShape3D = CollisionShape3D.new()
		var s_sh: BoxShape3D = BoxShape3D.new()
		s_sh.size = step_size
		s_col.shape = s_sh
		step_body.add_child(s_col)

		var smi: MeshInstance3D = MeshInstance3D.new()
		var sbm: BoxMesh = BoxMesh.new()
		sbm.size = step_size
		sbm.material = deck_mat
		smi.mesh = sbm
		step_body.add_child(smi)

	if with_side_rails:
		var wall_h: float = rise + 1.45
		var wall_cy: float = y_start + wall_h * 0.5
		_add_static_box(root, ramp_name + "_RailW", Vector3(-half_w - 0.14, wall_cy, mid_z), Vector3(0.18, wall_h, run + 0.2), rail_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
		_add_static_box(root, ramp_name + "_RailE", Vector3(half_w + 0.14, wall_cy, mid_z), Vector3(0.18, wall_h, run + 0.2), rail_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)


func _build_lighting_and_towers() -> void:
	var lights_root: Node3D = Node3D.new()
	lights_root.name = "DocksLighting"
	add_child(lights_root)

	var pole_mat: StandardMaterial3D = _make_mat(Color(0.14, 0.15, 0.17, 1.0), 0.45, 0.78, 0.12)
	var sodium_bulb: StandardMaterial3D = StandardMaterial3D.new()
	sodium_bulb.albedo_color = Color(1.0, 0.86, 0.62, 1.0)
	sodium_bulb.emission_enabled = true
	sodium_bulb.emission = Color(1.0, 0.72, 0.32, 1.0)
	sodium_bulb.emission_energy_multiplier = 4.6

	var cyan_bulb: StandardMaterial3D = StandardMaterial3D.new()
	cyan_bulb.albedo_color = Color(0.75, 0.96, 1.0, 1.0)
	cyan_bulb.emission_enabled = true
	cyan_bulb.emission = Color(0.28, 0.86, 1.0, 1.0)
	cyan_bulb.emission_energy_multiplier = 4.2

	# Torres de reflectores portuarios a lo largo del muelle y el barco (sombras nítidas por proximidad)
	var lamp_list: Array[Dictionary] = [
		{"pos": Vector3(5.2, 6.2, 11.5), "color": Color(1.0, 0.76, 0.42, 1.0), "energy": 3.4, "range": 16.0, "shadow": true, "cyan": false},
		{"pos": Vector3(-5.0, 6.2, -3.5), "color": Color(0.68, 0.86, 1.0, 1.0), "energy": 3.2, "range": 16.0, "shadow": true, "cyan": true},
		{"pos": Vector3(4.8, 6.2, -18.5), "color": Color(1.0, 0.74, 0.38, 1.0), "energy": 3.6, "range": 17.0, "shadow": true, "cyan": false},
		{"pos": Vector3(-4.8, 4.2, -26.0), "color": Color(0.32, 0.90, 1.0, 1.0), "energy": 3.8, "range": 14.0, "shadow": true, "cyan": true, "neon": true},
		{"pos": Vector3(4.6, 6.2, -37.0), "color": Color(1.0, 0.76, 0.40, 1.0), "energy": 3.8, "range": 17.0, "shadow": true, "cyan": false},
		# Cubierta principal del buque carguero
		{"pos": Vector3(0.0, DECK_Y + 6.4, -52.5), "color": Color(1.0, 0.80, 0.48, 1.0), "energy": 4.2, "range": 18.0, "shadow": true, "cyan": false},
		{"pos": Vector3(-4.8, DECK_Y + 6.4, -66.0), "color": Color(0.64, 0.84, 1.0, 1.0), "energy": 3.8, "range": 18.0, "shadow": true, "cyan": true},
		{"pos": Vector3(0.0, DECK_Y + 2.6, -78.2), "color": Color(1.0, 0.34, 0.22, 1.0), "energy": 2.8, "range": 9.5, "shadow": false, "cyan": false},
		# Puente Superior — Arena del Líder de la Mafia
		{"pos": Vector3(0.0, BRIDGE_Y + 6.5, -94.0), "color": Color(1.0, 0.84, 0.60, 1.0), "energy": 5.0, "range": 20.0, "shadow": true, "cyan": false},
		{"pos": Vector3(-4.5, BRIDGE_Y + 4.0, -100.5), "color": Color(1.0, 0.32, 0.22, 1.0), "energy": 3.0, "range": 12.0, "shadow": false, "cyan": false},
		{"pos": Vector3(4.5, BRIDGE_Y + 4.0, -100.5), "color": Color(1.0, 0.32, 0.22, 1.0), "energy": 3.0, "range": 12.0, "shadow": false, "cyan": false},
	]

	for i: int in range(lamp_list.size()):
		var cfg: Dictionary = lamp_list[i]
		var lpos: Vector3 = cfg["pos"] as Vector3
		var is_cyan: bool = bool(cfg["cyan"])

		# Poste industrial para reflectores de muelle
		if lpos.y >= 5.5 and lpos.z > -44.0:
			_add_visual_box(lights_root, "Pole_%d" % i, Vector3(lpos.x, lpos.y * 0.5, lpos.z), Vector3(0.18, lpos.y, 0.18), pole_mat)
		var bulb_mi: MeshInstance3D = _add_visual_box(lights_root, "Bulb_%d" % i, lpos, Vector3(0.42, 0.16, 0.42), cyan_bulb if is_cyan else sodium_bulb)
		bulb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var omni: OmniLight3D = OmniLight3D.new()
		omni.name = "DockLight_%d" % i
		omni.position = lpos + Vector3(0.0, -0.35, 0.0)
		omni.light_color = cfg["color"] as Color
		omni.light_energy = float(cfg["energy"])
		omni.omni_range = float(cfg["range"])
		omni.omni_attenuation = 1.38
		omni.shadow_enabled = bool(cfg["shadow"])
		omni.shadow_bias = 0.036
		omni.shadow_normal_bias = 0.46
		omni.shadow_blur = 1.60
		omni.shadow_opacity = 0.94
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 18.0 if _is_low_perf else 32.0
		omni.distance_fade_shadow = 12.0 if _is_low_perf else 22.0
		omni.distance_fade_length = 8.0
		lights_root.add_child(omni)
		if lpos.y >= 5.5:
			var floor_y: float = 0.0 if lpos.z > -44.0 else (DECK_Y if lpos.z > -86.0 else BRIDGE_Y)
			FogBeam.add(lights_root, omni.position, Vector3(lpos.x, floor_y, lpos.z), 27.0, omni.light_color, 170.0)

		if bool(cfg.get("neon", false)):
			_neon_light = omni

	# Baliza roja pulsante en lo alto del mástil radar del barco
	_beacon_light = OmniLight3D.new()
	_beacon_light.name = "ShipRadarBeacon"
	_beacon_light.position = Vector3(0.0, BRIDGE_Y + 8.6, -103.2)
	_beacon_light.light_color = Color(1.0, 0.18, 0.14, 1.0)
	_beacon_light.light_energy = 4.5
	_beacon_light.omni_range = 24.0
	lights_root.add_child(_beacon_light)


func _build_reflection_probes() -> void:
	if _is_low_perf:
		return
	var cfgs: Array[Dictionary] = [
		{"name": "Probe_DockYard", "pos": Vector3(0.0, 3.0, -10.0), "size": Vector3(22.0, 10.0, 62.0)},
		{"name": "Probe_CargoShip", "pos": Vector3(0.0, 5.5, -75.0), "size": Vector3(22.0, 14.0, 62.0)},
	]
	for cfg: Dictionary in cfgs:
		var probe: ReflectionProbe = ReflectionProbe.new()
		probe.name = str(cfg["name"])
		probe.position = cfg["pos"] as Vector3
		probe.origin_offset = Vector3(0.0, -1.2, 0.0)
		probe.size = cfg["size"] as Vector3
		probe.update_mode = ReflectionProbe.UPDATE_ONCE
		probe.intensity = 1.85
		probe.max_distance = 30.0
		probe.box_projection = true
		probe.interior = false
		probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		add_child.call_deferred(probe)


func _build_rain_system() -> void:
	var streak_shader: Shader = load("res://shaders/rain_streak.gdshader") as Shader

	_rain_particles = GPUParticles3D.new()
	_rain_particles.name = "DockNightRain"
	_rain_particles.amount = 180 if _is_low_perf else 520
	_rain_particles.lifetime = 0.85
	_rain_particles.preprocess = 0.85
	_rain_particles.visibility_aabb = AABB(Vector3(-12.0, -10.0, -12.0), Vector3(24.0, 20.0, 24.0))

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(8.5, 1.0, 9.0)
	pmat.direction = Vector3(0.10, -1.0, 0.045).normalized()
	pmat.spread = 2.2
	pmat.initial_velocity_min = 15.0
	pmat.initial_velocity_max = 19.5
	pmat.gravity = Vector3(0.0, -14.0, 0.0)
	_rain_particles.process_material = pmat

	var drop_mat: Material = null
	if streak_shader != null:
		var smat: ShaderMaterial = ShaderMaterial.new()
		smat.shader = streak_shader
		smat.set_shader_parameter(&"streak_color", Color(0.68, 0.82, 0.95, 0.34))
		smat.set_shader_parameter(&"tilt_x", 0.10)
		drop_mat = smat
	else:
		var fallback: StandardMaterial3D = StandardMaterial3D.new()
		fallback.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fallback.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fallback.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		fallback.albedo_color = Color(0.66, 0.78, 0.92, 0.30)
		drop_mat = fallback

	var drop_mesh: QuadMesh = QuadMesh.new()
	drop_mesh.size = Vector2(0.012, 0.56)
	drop_mesh.material = drop_mat
	_rain_particles.draw_pass_1 = drop_mesh
	add_child(_rain_particles)

	# Capa de fondo en escritorio para profundidad atmosférica sobre contenedores y barco
	if not _is_low_perf and streak_shader != null:
		_rain_bg_particles = GPUParticles3D.new()
		_rain_bg_particles.name = "DockNightRainBG"
		_rain_bg_particles.amount = 220
		_rain_bg_particles.lifetime = 0.95
		_rain_bg_particles.preprocess = 0.95
		_rain_bg_particles.visibility_aabb = AABB(Vector3(-18.0, -12.0, -18.0), Vector3(36.0, 22.0, 36.0))
		var bg_mat: ShaderMaterial = ShaderMaterial.new()
		bg_mat.shader = streak_shader
		bg_mat.set_shader_parameter(&"streak_color", Color(0.55, 0.74, 0.90, 0.18))
		bg_mat.set_shader_parameter(&"tilt_x", 0.11)
		var bg_quad: QuadMesh = QuadMesh.new()
		bg_quad.size = Vector2(0.018, 0.74)
		bg_quad.material = bg_mat
		_rain_bg_particles.draw_pass_1 = bg_quad
		var bg_pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
		bg_pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		bg_pmat.emission_box_extents = Vector3(13.0, 1.2, 14.0)
		bg_pmat.direction = Vector3(0.11, -1.0, 0.05).normalized()
		bg_pmat.spread = 2.4
		bg_pmat.initial_velocity_min = 13.5
		bg_pmat.initial_velocity_max = 17.5
		bg_pmat.gravity = Vector3(0.0, -10.0, 0.0)
		_rain_bg_particles.process_material = bg_pmat
		add_child(_rain_bg_particles)

	# Micro-salpicaduras continuas al ras del muelle/cubierta donde golpea la lluvia
	_rain_ground_mist = GPUParticles3D.new()
	_rain_ground_mist.name = "DockRainGroundSplashes"
	_rain_ground_mist.amount = 42 if _is_low_perf else 125
	_rain_ground_mist.lifetime = 0.24
	_rain_ground_mist.preprocess = 0.24
	_rain_ground_mist.visibility_aabb = AABB(Vector3(-10.0, -1.0, -10.0), Vector3(20.0, 3.0, 20.0))
	var drop_sh: Shader = load("res://shaders/rain_droplet_pearl.gdshader") as Shader
	var gm_mat: Material = null
	if drop_sh != null:
		var gm_sm: ShaderMaterial = ShaderMaterial.new()
		gm_sm.shader = drop_sh
		gm_sm.set_shader_parameter(&"drop_color", Color(0.80, 0.90, 0.96, 0.48))
		gm_sm.set_shader_parameter(&"opacity", 0.72)
		gm_mat = gm_sm
	else:
		var gm_fb: StandardMaterial3D = StandardMaterial3D.new()
		gm_fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm_fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm_fb.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		gm_fb.albedo_color = Color(0.72, 0.86, 0.96, 0.34)
		gm_mat = gm_fb
	var gm_mesh: QuadMesh = QuadMesh.new()
	gm_mesh.size = Vector2(0.032, 0.038)
	gm_mesh.material = gm_mat
	_rain_ground_mist.draw_pass_1 = gm_mesh
	var gm_proc: ParticleProcessMaterial = ParticleProcessMaterial.new()
	gm_proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	gm_proc.emission_box_extents = Vector3(6.2, 0.03, 7.0)
	gm_proc.direction = Vector3(0.0, 1.0, 0.0)
	gm_proc.spread = 58.0
	gm_proc.initial_velocity_min = 0.65
	gm_proc.initial_velocity_max = 1.45
	gm_proc.gravity = Vector3(0.0, -9.8, 0.0)
	_rain_ground_mist.process_material = gm_proc
	add_child(_rain_ground_mist)


func _prepare_splash_assets() -> void:
	var drop_sh: Shader = load("res://shaders/rain_droplet_pearl.gdshader") as Shader
	if drop_sh != null:
		var sm: ShaderMaterial = ShaderMaterial.new()
		sm.shader = drop_sh
		sm.set_shader_parameter(&"drop_color", Color(0.82, 0.92, 0.98, 0.72))
		sm.set_shader_parameter(&"opacity", 0.88)
		_splash_mat = sm
	else:
		var fb: StandardMaterial3D = StandardMaterial3D.new()
		fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fb.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		fb.albedo_color = Color(0.76, 0.88, 0.98, 0.65)
		_splash_mat = fb

	_splash_mesh = QuadMesh.new()
	_splash_mesh.size = Vector2(0.048, 0.056)
	_splash_mesh.material = _splash_mat

	_splash_pool.clear()
	_splash_pool_idx = 0
	var pool_count: int = 4 if _is_low_perf else 6
	for i: int in range(pool_count):
		var p: CPUParticles3D = CPUParticles3D.new()
		p.name = "DockSplashPool_%d" % i
		p.one_shot = true
		p.explosiveness = 0.92
		p.amount = 14 if _is_low_perf else 22
		p.lifetime = 0.48
		p.direction = Vector3(0.0, 0.6, 0.0)
		p.spread = 80.0
		p.gravity = Vector3(0.0, -7.8, 0.0)
		p.mesh = _splash_mesh
		p.emitting = false
		add_child(p)
		_splash_pool.append(p)


func spawn_water_splash(world_pos: Vector3, intensity: float = 1.0) -> void:
	if _splash_pool.is_empty():
		return
	var particles: CPUParticles3D = _splash_pool[_splash_pool_idx]
	_splash_pool_idx = (_splash_pool_idx + 1) % _splash_pool.size()
	if not is_instance_valid(particles):
		return
	particles.initial_velocity_min = 1.4 * intensity
	particles.initial_velocity_max = 3.8 * intensity
	particles.global_position = world_pos
	particles.restart()
	particles.emitting = true


func _hook_combat_impacts() -> void:
	if _player != null:
		_connect_fighter_impacts(_player)
	if _enemies_container != null:
		for child: Node in _enemies_container.get_children():
			_connect_fighter_impacts(child)
		_enemies_container.child_entered_tree.connect(_connect_fighter_impacts)


func _connect_fighter_impacts(node: Node) -> void:
	if not (node is Node3D):
		return
	var fighter: Node3D = node as Node3D
	var env_c: EnvironmentInteractionComponent = fighter.get_node_or_null("Components/EnvironmentInteractionComponent") as EnvironmentInteractionComponent
	if env_c != null and not env_c.wall_slam_occurred.is_connected(_on_fighter_wall_slam):
		env_c.wall_slam_occurred.connect(_on_fighter_wall_slam)

	var stickman: ProceduralStickmanAnimator = fighter.get_node_or_null("VisualRoot/StickmanAnimator") as ProceduralStickmanAnimator
	if stickman != null and not stickman.footstep_planted.is_connected(_on_dock_footstep.bind(fighter)):
		stickman.footstep_planted.connect(_on_dock_footstep.bind(fighter))

	var combat: CombatComponent = fighter.get_node_or_null("Components/CombatComponent") as CombatComponent
	if combat != null and not combat.state_changed.is_connected(_on_dock_state_changed.bind(fighter)):
		combat.state_changed.connect(_on_dock_state_changed.bind(fighter))


func _on_fighter_wall_slam(victim: Node3D, _wall_node: Node, _hp_bonus: float, _st_bonus: float) -> void:
	if is_instance_valid(victim):
		spawn_water_splash(victim.global_position + Vector3(0.0, 1.2, 0.0), 1.3)


func _on_dock_footstep(is_left: bool, intensity: float, fighter: Node3D) -> void:
	if not is_instance_valid(fighter) or intensity < 0.14:
		return
	var foot_pos: Vector3 = fighter.global_position + Vector3(0.0, 0.04, 0.0)
	if fighter.has_method(&"get_socket_global_position"):
		var s_var: Variant = fighter.call(&"get_socket_global_position", &"foot_l" if is_left else &"foot_r")
		if s_var is Vector3:
			foot_pos = s_var as Vector3
	spawn_dock_water_ripple(foot_pos, clampf(0.55 + intensity * 0.62, 0.55, 1.25))
	if intensity >= 0.24:
		var vol_adj: float = lerpf(-10.5, 0.5, clampf(intensity / 1.35, 0.0, 1.0))
		SoundManager.play_sfx_3d(&"footstep_wet", foot_pos, vol_adj, 0.94, 100)


func _on_dock_state_changed(_old: CombatEnums.CombatState, new_state: CombatEnums.CombatState, fighter: Node3D) -> void:
	if not is_instance_valid(fighter):
		return
	if new_state in [CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.DEAD]:
		spawn_dock_water_ripple(fighter.global_position, 1.45)
		spawn_water_splash(fighter.global_position + Vector3(0.0, 0.25, 0.0), 1.1)
		SoundManager.play_sfx_3d(&"body_fall_wet", fighter.global_position + Vector3(0.0, 0.15, 0.0), -0.5, 0.94, 140)


func _init_dock_foot_ripples() -> void:
	_foot_ripples.clear()
	_foot_ripple_cursor = 0
	for _i: int in range(8):
		_foot_ripples.append({"pos": Vector2.ZERO, "age": 99.0, "dur": 0.92, "strength": 0.0})
	if _player != null and is_instance_valid(_player):
		_player_last_pos = _player.global_position


func spawn_dock_water_ripple(world_pos: Vector3, strength: float = 0.95) -> void:
	if _wet_floor_mats.is_empty() or _foot_ripples.is_empty():
		return
	var entry: Dictionary = _foot_ripples[_foot_ripple_cursor]
	_foot_ripple_cursor = (_foot_ripple_cursor + 1) % _foot_ripples.size()
	entry["pos"] = Vector2(world_pos.x, world_pos.z)
	entry["age"] = 0.0
	entry["dur"] = clampf(0.72 + strength * 0.28, 0.70, 1.20)
	entry["strength"] = clampf(strength, 0.35, 1.50)


func _update_dock_foot_ripples(delta: float) -> void:
	if _wet_floor_mats.is_empty() or _foot_ripples.is_empty():
		return
	if _player != null and is_instance_valid(_player):
		var cur_p: Vector3 = _player.global_position
		var moved: float = Vector2(cur_p.x - _player_last_pos.x, cur_p.z - _player_last_pos.z).length()
		_player_last_pos = cur_p
		if moved > 0.008:
			_player_wake_accum += delta
			if _player_wake_accum >= 0.24:
				_player_wake_accum = 0.0
				spawn_dock_water_ripple(cur_p, clampf(0.55 + moved * 3.8, 0.55, 1.10))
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
			var val: Vector4 = Vector4.ZERO
			if age < dur:
				var p2: Vector2 = r["pos"] as Vector2
				val = Vector4(p2.x, p2.y, clampf(age / dur, 0.0, 1.0), float(r["strength"]))
			for wm: ShaderMaterial in _wet_floor_mats:
				if wm != null:
					wm.set_shader_parameter(pname, val)


func _spawn_door(parent: Node3D, door_name: String, pos: Vector3, yaw_deg: float, swing_sign: float, starts_open: bool) -> InteractiveDoor:
	var door: InteractiveDoor = InteractiveDoor.new()
	door.name = door_name
	door.door_width = 1.08
	door.door_height = 2.26
	door.swing_sign = swing_sign
	door.starts_open = starts_open
	door.door_color = Color(0.18, 0.21, 0.24, 1.0)
	door.frame_color = Color(0.10, 0.12, 0.14, 1.0)
	door.position = pos
	door.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(door)
	return door


func _add_static_box(
	parent: Node3D,
	node_name: String,
	pos: Vector3,
	box_size: Vector3,
	mat: Material,
	groups: Array[StringName],
	hp_bonus: float,
	st_bonus: float
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	for g: StringName in groups:
		body.add_to_group(g)
	if hp_bonus > 0.0:
		body.set_meta(&"env_damage_bonus", hp_bonus)
	if st_bonus > 0.0:
		body.set_meta(&"env_structure_bonus", st_bonus)
	parent.add_child(body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = box_size
	col.shape = sh
	body.add_child(col)

	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box_size
	bm.material = mat
	mi.mesh = bm
	body.add_child(mi)
	return body


func _add_visual_box(parent: Node3D, node_name: String, pos: Vector3, box_size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = node_name
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box_size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	parent.add_child(mi)
	return mi


func _make_mat(col: Color, rough: float, met: float, clearcoat_val: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	if clearcoat_val > 0.01 and not _is_low_perf:
		m.clearcoat_enabled = true
		m.clearcoat = clearcoat_val
		m.clearcoat_roughness = 0.28
	return m


func _make_wet_asphalt_shader_mat(dry_col: Color, wet_col: Color, puddles: float, ripples: float, tex_prefix: String = "asphalt", tex_scale: float = 0.38) -> Material:
	var sh: Shader = load("res://shaders/wet_asphalt_puddles.gdshader") as Shader
	if sh == null:
		return _make_mat(dry_col, 0.28, 0.06, 0.55)
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % tex_prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % tex_prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % tex_prefix) as Texture2D
	if alb != null and nrm != null and orm != null:
		sm.set_shader_parameter(&"albedo_tex", alb)
		sm.set_shader_parameter(&"normal_tex", nrm)
		sm.set_shader_parameter(&"orm_tex", orm)
		sm.set_shader_parameter(&"use_textures", true)
		sm.set_shader_parameter(&"texture_scale", tex_scale)
		sm.set_shader_parameter(&"normal_strength", 1.45)
	sm.set_shader_parameter(&"asphalt_dry_color", dry_col)
	sm.set_shader_parameter(&"asphalt_wet_color", wet_col)
	sm.set_shader_parameter(&"puddle_coverage", puddles)
	sm.set_shader_parameter(&"puddle_sharpness", 8.2)
	sm.set_shader_parameter(&"rain_ripple_strength", ripples)
	sm.set_shader_parameter(&"rain_speed", 2.75)
	sm.set_shader_parameter(&"parallax_depth", 0.022 if not _is_low_perf else 0.012)
	_wet_floor_mats.append(sm)
	return sm


func _make_gritty_dock_mat(mode: int, base_col: Color, wear_col: Color, uv_sc: float, grime: float, wet: float, rough: float, met: float) -> Material:
	var sh: Shader = load("res://shaders/gritty_industrial_surface.gdshader") as Shader
	if sh == null:
		return _make_mat(base_col, rough, met, wet * 0.35)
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


## Luz ondulante que el agua devuelve a cascos y pilotes. `reach`: hasta qué altura sobre el agua llega (m).
## Con `puddles` (puddle_coverage del suelo) la luz sale de los charcos del muelle y no del mar
func _add_water_caustics(mat: Material, strength: float, reach: float, puddles: float = 0.0) -> void:
	var sm: ShaderMaterial = mat as ShaderMaterial
	if sm == null or _is_low_perf:
		return
	sm.set_shader_parameter(&"caustic_strength", strength)
	sm.set_shader_parameter(&"caustic_level", WATER_Y if puddles <= 0.0 else 0.0)
	sm.set_shader_parameter(&"caustic_puddles", puddles)
	sm.set_shader_parameter(&"caustic_reach", reach)


func _make_dark_ocean_mat() -> Material:
	var sh: Shader = load("res://shaders/dark_ocean_water.gdshader") as Shader
	if sh == null:
		return _make_mat(Color(0.010, 0.022, 0.036, 1.0), 0.08, 0.22, 0.92)
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"deep_color", Color(0.005, 0.012, 0.022, 1.0))
	sm.set_shader_parameter(&"crest_color", Color(0.018, 0.040, 0.062, 1.0))
	sm.set_shader_parameter(&"wave_speed", 0.88)
	return sm


func _spawn_harbor_fog_bank(parent_node: Node3D, node_name: String, pos: Vector3, col: Color, spread_m: float) -> void:
	var sh: Shader = load("res://shaders/atmosphere_fog_wisps.gdshader") as Shader
	if sh == null:
		return
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.name = node_name
	gp.amount = 6 if _is_low_perf else 14
	gp.lifetime = 5.6
	gp.preprocess = 3.5
	gp.position = pos
	gp.visibility_aabb = AABB(Vector3(-spread_m - 2.0, -1.0, -spread_m - 2.0), Vector3(spread_m * 2.0 + 4.0, 5.0, spread_m * 2.0 + 4.0))

	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"mist_color", col)
	sm.set_shader_parameter(&"drift_speed", 0.16)

	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(2.6 + spread_m * 0.40, 1.6 + spread_m * 0.24)
	qm.material = sm
	gp.draw_pass_1 = qm

	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(spread_m * 0.55, 0.25, spread_m * 0.55)
	pm.direction = Vector3(0.85, 0.08, 0.25).normalized()
	pm.spread = 28.0
	pm.initial_velocity_min = 0.22
	pm.initial_velocity_max = 0.48
	pm.gravity = Vector3.ZERO
	gp.process_material = pm
	parent_node.add_child(gp)
