class_name StairwellAtmosphereBuilder
extends Node3D
## Construye el edificio completo de 4 pisos con escalera en zigzag del Stage 4 ("La Escalera del Infierno"):
## Inspirado en el descenso plano-secuencia de Daredevil T2E3 ("New York's Finest") contra los Dogs of Hell.
## - Piso 3 (y = 10.80): Ascensor metálico cerrado + pasillo estrecho con luz fluorescente ROMPIBLE + 2 cuartos ocultos.
## - Tramo 1 (y = 10.80 -> 7.20): Bajada por ala Oeste con rampa colisionable suave (25.3°), escalones y barandilla abierta.
## - Descansillo 2 (y = 7.20): Giro 180° en U con luz de emergencia roja, radiador humeante y 2 puertas de emboscada.
## - Tramo 2 (y = 7.20 -> 3.60): Bajada por ala Este mirando hacia el hueco vertical completo del edificio.
## - Descansillo 1 (y = 3.60): Giro 180° en U con 2 puertas cerradas de apartamentos/servicio para refuerzos.
## - Tramo 3 (y = 3.60 -> 0.00): Última bajada al vestíbulo inferior.
## - Planta Baja / Vestíbulo (y = 0.00): Hall decadente con buzones, columnas, 2 puertas laterales y doble puerta de calle.

@export var player_path: NodePath
@export var enemies_container_path: NodePath

const FLOOR_H: float = 3.60
const HALL_H: float = 3.22
const WALL_T: float = 0.24
const DOOR_W: float = 1.14
const DOOR_H: float = 2.30

const TOP_HALL_HW: float = 1.85
const SHAFT_HW: float = 3.80
const WELL_HW: float = 0.26
const LOBBY_HW: float = 4.60

const Y3: float = 10.80
const Y2: float = 7.20
const Y1: float = 3.60
const Y0: float = 0.00

var _player: Node3D = null
var _enemies_container: Node = null
var _is_low_perf: bool = false
var _time: float = 0.0

# Luz fluorescente rompible del Piso 3 (estilo pelea del pasillo/escalera)
var _breakable_light: OmniLight3D = null
var _breakable_tube_mat: StandardMaterial3D = null
var _breakable_tube_mesh: MeshInstance3D = null
var _f3_emergency_light: OmniLight3D = null
var _light_shattered: bool = false
var _f3_hit_counter: int = 0

var _flicker_lights: Array[OmniLight3D] = []
var _flicker_base_energies: Array[float] = []
var _flicker_sound_played: bool = false

var _dust_mesh: QuadMesh = null
var _dust_mat: StandardMaterial3D = null
var _dust_pool: Array[CPUParticles3D] = []
var _dust_pool_idx: int = 0
var _spark_particles: CPUParticles3D = null


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_player = get_node_or_null(player_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path)

	_prepare_vfx_pools()
	_build_stairwell_building()
	_build_lighting_and_atmosphere()
	_build_props_pipes_and_signage()
	_build_reflection_probes()
	_hook_combat_impacts()

	if SoundManager != null:
		SoundManager.start_hallway_ambience(Vector3(0.0, Y3 + 2.4, 2.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	_time += delta

	# Parpadeo nervioso del tubo fluorescente superior hasta que estalla en combate
	if not _light_shattered and _breakable_light != null and is_instance_valid(_breakable_light):
		var buzz_wave: float = sin(_time * 24.0) * 0.08
		var glitch: bool = fmod(_time, 4.3) > 4.10
		var dip: float = 0.0
		if glitch:
			dip = -2.2 * absf(sin(_time * 96.0))
			if not _flicker_sound_played and SoundManager != null:
				_flicker_sound_played = true
				SoundManager.trigger_neon_flicker_buzz(_breakable_light.global_position)
		else:
			_flicker_sound_played = false
		_breakable_light.light_energy = maxf(0.45, 3.35 + buzz_wave + dip)
		if _breakable_tube_mat != null:
			_breakable_tube_mat.emission_energy_multiplier = maxf(0.8, 4.4 + dip * 1.4)

	# Pulso sutil de luces de emergencia y fluorescentes envejecidos en los tramos inferiores
	for i: int in range(_flicker_lights.size()):
		var fl: OmniLight3D = _flicker_lights[i]
		if is_instance_valid(fl):
			var base_e: float = _flicker_base_energies[i]
			var wave: float = sin(_time * (3.2 + float(i) * 0.9) + float(i) * 1.7) * 0.14
			var micro_dip: float = -0.55 * absf(sin(_time * 78.0)) if fmod(_time + float(i) * 1.9, 6.4) > 6.26 else 0.0
			fl.light_energy = maxf(0.55, base_e + wave + micro_dip)


## Estalla el tubo fluorescente del Piso 3 con chispas eléctricas y sume el corredor en penumbra roja dramática.
func shatter_top_corridor_light() -> void:
	if _light_shattered:
		return
	_light_shattered = true
	var spark_pos: Vector3 = Vector3(0.0, Y3 + HALL_H - 0.18, 1.2)
	if _breakable_light != null and is_instance_valid(_breakable_light):
		spark_pos = _breakable_light.global_position
		_breakable_light.light_energy = 0.0
		_breakable_light.visible = false
	if _breakable_tube_mat != null:
		_breakable_tube_mat.albedo_color = Color(0.12, 0.13, 0.14, 1.0)
		_breakable_tube_mat.emission_enabled = false
	if _f3_emergency_light != null and is_instance_valid(_f3_emergency_light):
		_f3_emergency_light.light_energy = 3.10
	if _spark_particles != null and is_instance_valid(_spark_particles):
		_spark_particles.global_position = spark_pos
		_spark_particles.restart()
		_spark_particles.emitting = true
	if SoundManager != null:
		SoundManager.play_sfx_3d(&"metal_clang", spark_pos, 3.0, 1.38, 120)
		SoundManager.trigger_neon_flicker_buzz(spark_pos)


func _build_stairwell_building() -> void:
	var arch: Node3D = Node3D.new()
	arch.name = "StairwellArchitecture"
	add_child(arch)

	var doors: Node3D = Node3D.new()
	doors.name = "InteractiveDoors"
	add_child(doors)

	# Materiales PBR fotorealistas 1024x1024 (concreto húmedo, yeso descascarado, ladrillo, metal oxidado)
	var concrete_floor_mat: Material = _make_gritty_surface_mat(3, Color(0.54, 0.53, 0.50, 1.0), Color(0.18, 0.17, 0.15, 1.0), 0.36, 0.64, 0.30, 0.72, 0.05)
	var stair_step_mat: Material = _make_gritty_surface_mat(3, Color(0.60, 0.58, 0.55, 1.0), Color(0.22, 0.20, 0.18, 1.0), 0.42, 0.60, 0.22, 0.76, 0.06)
	var plaster_upper_mat: Material = _make_hallway_parallax_mat(1, Color(0.62, 0.64, 0.58, 1.0), Color(0.40, 0.42, 0.38, 1.0), 0.42, 0.018, 0.86, 0.08)
	var wainscot_dark_mat: Material = _make_hallway_parallax_mat(2, Color(0.46, 0.42, 0.38, 1.0), Color(0.28, 0.25, 0.22, 1.0), 0.64, 0.022, 0.60, 0.28)
	var shaft_concrete_mat: Material = _make_gritty_surface_mat(3, Color(0.52, 0.53, 0.50, 1.0), Color(0.19, 0.18, 0.16, 1.0), 0.32, 0.68, 0.26, 0.80, 0.04)
	var lobby_brick_mat: Material = _make_brick_mat()
	var lobby_floor_mat: Material = _make_hallway_parallax_mat(0, Color(0.54, 0.50, 0.46, 1.0), Color(0.32, 0.30, 0.28, 1.0), 0.54, 0.020, 0.46, 0.54)
	var ceil_mat: Material = _make_hallway_parallax_mat(1, Color(0.34, 0.35, 0.32, 1.0), Color(0.22, 0.22, 0.20, 1.0), 0.42, 0.010, 0.92, 0.04)
	var room_dark_mat: Material = _make_hallway_parallax_mat(1, Color(0.36, 0.36, 0.34, 1.0), Color(0.22, 0.22, 0.20, 1.0), 0.42, 0.010, 0.90, 0.04)
	var iron_rail_mat: Material = _make_gritty_surface_mat(2, Color(0.24, 0.25, 0.27, 1.0), Color(0.30, 0.14, 0.06, 1.0), 0.72, 0.68, 0.25, 0.46, 0.84)
	var elevator_metal_mat: Material = _make_gritty_surface_mat(2, Color(0.46, 0.49, 0.51, 1.0), Color(0.22, 0.23, 0.25, 1.0), 0.62, 0.42, 0.38, 0.36, 0.86)
	var nosing_mat: Material = _make_mat(Color(0.18, 0.17, 0.16, 1.0), 0.42, 0.75, 0.15)

	# =========================================================================
	# PISO 3 (Y = 10.80): ASCENSOR + PASILLO SUPERIOR ESTRECHO (Z = +10.0 .. -8.0)
	# =========================================================================
	_add_static_box(arch, "F3_CorridorSlab", Vector3(0.0, Y3 - 0.18, 1.0), Vector3(12.2, 0.36, 18.4), concrete_floor_mat, [], 0.0, 0.0)
	_add_static_box(arch, "F3_CorridorCeiling", Vector3(0.0, Y3 + HALL_H + 0.18, 1.0), Vector3(12.2, 0.36, 18.4), ceil_mat, [], 0.0, 0.0)

	# Paredes laterales del pasillo superior con 2 puertas hacia habitaciones oscuras cerradas
	_build_wall_z_with_doorways(arch, "F3_WestWall", -TOP_HALL_HW, Y3, HALL_H, 10.0, -8.0, [1.5], plaster_upper_mat, wainscot_dark_mat)
	_build_wall_z_with_doorways(arch, "F3_EastWall", TOP_HALL_HW, Y3, HALL_H, 10.0, -8.0, [-2.5], plaster_upper_mat, wainscot_dark_mat)

	_build_side_room_x(arch, "F3_WestRoom", -TOP_HALL_HW, Y3, 1.5, -1.0, room_dark_mat, concrete_floor_mat, ceil_mat)
	_spawn_door(doors, "Door_F3_West", Vector3(-TOP_HALL_HW, Y3, 1.5), 90.0, -1.0, Color(0.26, 0.22, 0.19, 1.0))
	_build_side_room_x(arch, "F3_EastRoom", TOP_HALL_HW, Y3, -2.5, 1.0, room_dark_mat, concrete_floor_mat, ceil_mat)
	_spawn_door(doors, "Door_F3_East", Vector3(TOP_HALL_HW, Y3, -2.5), -90.0, 1.0, Color(0.26, 0.22, 0.19, 1.0))

	# Nicho del Ascensor cerrado al Sur (Z = +10.0) donde Matt dejó a Frank a salvo
	_build_elevator_alcove(arch, elevator_metal_mat, plaster_upper_mat)

	# Puerta cortafuegos que separa el Pasillo Superior del Hueco de Escaleras (Z = -8.0)
	var wing_w: float = (SHAFT_HW - TOP_HALL_HW) + 0.18
	var wing_cx: float = TOP_HALL_HW + (SHAFT_HW - TOP_HALL_HW) * 0.5
	_add_static_box(arch, "F3_StairDiv_West", Vector3(-wing_cx, Y3 + HALL_H * 0.5, -8.0), Vector3(wing_w, HALL_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F3_StairDiv_East", Vector3(wing_cx, Y3 + HALL_H * 0.5, -8.0), Vector3(wing_w, HALL_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	# Dintel y jambas del portal al hueco de escaleras (Z = -8.0, ancho 1.48m para paso fluido en combate)
	var f3_portal_half: float = 0.62
	var f3_side_w: float = TOP_HALL_HW - f3_portal_half
	_add_static_box(arch, "F3_Portal_L", Vector3(-(f3_portal_half + f3_side_w * 0.5), Y3 + HALL_H * 0.5, -8.0), Vector3(f3_side_w, HALL_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F3_Portal_R", Vector3(f3_portal_half + f3_side_w * 0.5, Y3 + HALL_H * 0.5, -8.0), Vector3(f3_side_w, HALL_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F3_Portal_Header", Vector3(0.0, Y3 + DOOR_H + (HALL_H - DOOR_H) * 0.5, -8.0), Vector3(f3_portal_half * 2.0 + 0.08, HALL_H - DOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 10.0, 24.0)
	_spawn_door(doors, "Door_F3_Stair", Vector3(0.0, Y3, -8.0), 0.0, 1.0, Color(0.28, 0.33, 0.36, 1.0), 1.22)

	# =========================================================================
	# DESCANSILLO SUPERIOR PISO 3 (Y = 10.80, Z = -8.0 .. -12.0, X = -3.80 .. +3.80)
	# =========================================================================
	_add_static_box(arch, "F3_TopLandingSlab", Vector3(0.0, Y3 - 0.18, -10.0), Vector3(SHAFT_HW * 2.0 + 0.3, 0.36, 4.05), concrete_floor_mat, [], 0.0, 0.0)
	# Barandilla de seguridad en el borde Este del Descansillo Superior (Z = -12.0, X = -0.26 .. +3.80)
	_build_horizontal_railing(arch, "F3_TopLanding_GuardRail", Vector3((SHAFT_HW - WELL_HW) * 0.5, Y3, -11.92), SHAFT_HW + WELL_HW, true, iron_rail_mat)

	# Techo maestro sobre todo el cubo de escaleras (Y = 14.35)
	_add_static_box(arch, "Shaft_MasterCeiling", Vector3(0.0, Y3 + HALL_H + 0.36, -16.4), Vector3(SHAFT_HW * 2.0 + 0.8, 0.42, 18.4), ceil_mat, [], 0.0, 0.0)

	# =========================================================================
	# TRAMO 1 (Oeste, X = -2.03): Baja hacia el Norte de (Z=-12.0, Y=10.80) a (Z=-19.6, Y=7.20)
	# =========================================================================
	var west_lane_cx: float = -(SHAFT_HW + WELL_HW) * 0.5
	var east_lane_cx: float = (SHAFT_HW + WELL_HW) * 0.5
	var lane_w: float = SHAFT_HW - WELL_HW
	_build_zigzag_flight(arch, "Flight1_F3_to_F2", west_lane_cx, lane_w, -12.0, -19.6, Y3, Y2, stair_step_mat, nosing_mat, iron_rail_mat, 1.0)

	# =========================================================================
	# DESCANSILLO 2 / PISO 2 (Y = 7.20, Z = -19.6 .. -24.8, X = -3.80 .. +3.80)
	# =========================================================================
	_add_static_box(arch, "F2_LandingSlab", Vector3(0.0, Y2 - 0.18, -22.2), Vector3(SHAFT_HW * 2.0 + 0.3, 0.36, 5.25), concrete_floor_mat, [], 0.0, 0.0)
	# Barandilla central corta en el hueco entre Tramo 1 y Tramo 2 (Z = -19.6, X = -0.26 .. +0.26)
	_build_horizontal_railing(arch, "F2_CenterWell_Post", Vector3(0.0, Y2, -19.6), WELL_HW * 2.0 + 0.08, true, iron_rail_mat)

	# Dos habitaciones ocultas de emboscada en el Descansillo 2 (Oeste y Norte)
	_build_side_room_x(arch, "F2_WestRoom", -SHAFT_HW, Y2, -22.2, -1.0, room_dark_mat, concrete_floor_mat, ceil_mat, FLOOR_H)
	_spawn_door(doors, "Door_F2_West", Vector3(-SHAFT_HW, Y2, -22.2), 90.0, -1.0, Color(0.24, 0.28, 0.30, 1.0))
	_build_side_room_z(arch, "F2_NorthRoom", 1.85, Y2, -24.8, -1.0, room_dark_mat, concrete_floor_mat, ceil_mat, FLOOR_H)
	_spawn_door(doors, "Door_F2_North", Vector3(1.85, Y2, -24.8), 0.0, 1.0, Color(0.26, 0.22, 0.18, 1.0))

	# =========================================================================
	# TRAMO 2 (Este, X = +2.03): Giro 180° — Baja hacia el Sur de (Z=-19.6, Y=7.20) a (Z=-12.0, Y=3.60)
	# =========================================================================
	_build_zigzag_flight(arch, "Flight2_F2_to_F1", east_lane_cx, lane_w, -19.6, -12.0, Y2, Y1, stair_step_mat, nosing_mat, iron_rail_mat, -1.0)

	# =========================================================================
	# DESCANSILLO 1 / PISO 1 (Y = 3.60, Z = -7.2 .. -12.0, X = -3.80 .. +3.80)
	# =========================================================================
	_add_static_box(arch, "F1_LandingSlab", Vector3(0.0, Y1 - 0.18, -9.6), Vector3(SHAFT_HW * 2.0 + 0.3, 0.36, 4.85), concrete_floor_mat, [], 0.0, 0.0)
	_build_horizontal_railing(arch, "F1_CenterWell_Post", Vector3(0.0, Y1, -12.0), WELL_HW * 2.0 + 0.08, true, iron_rail_mat)

	# Dos habitaciones ocultas de emboscada en el Descansillo 1 (Este y Sur)
	_build_side_room_x(arch, "F1_EastRoom", SHAFT_HW, Y1, -9.6, 1.0, room_dark_mat, concrete_floor_mat, ceil_mat, FLOOR_H)
	_spawn_door(doors, "Door_F1_East", Vector3(SHAFT_HW, Y1, -9.6), -90.0, 1.0, Color(0.24, 0.28, 0.30, 1.0))
	_build_side_room_z(arch, "F1_SouthRoom", -1.85, Y1, -7.2, 1.0, room_dark_mat, concrete_floor_mat, ceil_mat, FLOOR_H)
	_spawn_door(doors, "Door_F1_South", Vector3(-1.85, Y1, -7.2), 180.0, -1.0, Color(0.26, 0.22, 0.18, 1.0))

	# =========================================================================
	# TRAMO 3 (Oeste, X = -2.03): Giro 180° — Baja hacia el Norte de (Z=-12.0, Y=3.60) a (Z=-19.6, Y=0.00)
	# =========================================================================
	_build_zigzag_flight(arch, "Flight3_F1_to_F0", west_lane_cx, lane_w, -12.0, -19.6, Y1, Y0, stair_step_mat, nosing_mat, iron_rail_mat, 1.0)

	# =========================================================================
	# MUROS PERIMETRALES DEL CUBO DE ESCALERAS (Continuos y herméticos con huecos exactos de puerta)
	# =========================================================================
	# 1. Muro Oeste del cubo (X = -3.80):
	#    - Banda Y = 0.0 .. 3.6: de Z = -7.2 a -19.6 (al Norte se abre al Vestíbulo de ancho 4.6m)
	_add_static_box(arch, "Shaft_West_B0", Vector3(-SHAFT_HW, Y0 + FLOOR_H * 0.5, -13.4), Vector3(WALL_T, FLOOR_H, 12.6), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	#    - Banda Y = 3.6 .. 7.2: sólido de Z = -7.2 a -24.8
	_add_static_box(arch, "Shaft_West_B1", Vector3(-SHAFT_HW, Y1 + FLOOR_H * 0.5, -16.0), Vector3(WALL_T, FLOOR_H, 17.8), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	#    - Banda Y = 7.2 .. 10.8: puerta en Z = -22.2 (Door_F2_West)
	_build_wall_z_with_doorways(arch, "Shaft_West_B2", -SHAFT_HW, Y2, FLOOR_H, -7.2, -24.8, [-22.2], shaft_concrete_mat, wainscot_dark_mat)
	#    - Banda Y = 10.8 .. 14.4: sólido
	_add_static_box(arch, "Shaft_West_B3", Vector3(-SHAFT_HW, Y3 + FLOOR_H * 0.5, -16.0), Vector3(WALL_T, FLOOR_H, 17.8), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)

	# 2. Muro Este del cubo (X = +3.80):
	#    - Banda Y = 0.0 .. 3.6: de Z = -7.2 a -19.6
	_add_static_box(arch, "Shaft_East_B0", Vector3(SHAFT_HW, Y0 + FLOOR_H * 0.5, -13.4), Vector3(WALL_T, FLOOR_H, 12.6), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	#    - Banda Y = 3.6 .. 7.2: puerta en Z = -9.6 (Door_F1_East)
	_build_wall_z_with_doorways(arch, "Shaft_East_B1", SHAFT_HW, Y1, FLOOR_H, -7.2, -24.8, [-9.6], shaft_concrete_mat, wainscot_dark_mat)
	#    - Banda Y = 7.2 .. 14.4: sólido
	_add_static_box(arch, "Shaft_East_B23", Vector3(SHAFT_HW, Y2 + FLOOR_H, -16.0), Vector3(WALL_T, FLOOR_H * 2.0, 17.8), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)

	# 3. Muro Sur del cubo (Z = -7.2):
	#    - Banda Y = 0.0 .. 3.6: sólido cerrando bajo Landing 1
	_add_static_box(arch, "Shaft_South_B0", Vector3(0.0, Y0 + FLOOR_H * 0.5, -7.2), Vector3(SHAFT_HW * 2.0 + 0.3, FLOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	#    - Banda Y = 3.6 .. 7.2: puerta en X = -1.85 (Door_F1_South)
	_build_wall_x_with_doorways(arch, "Shaft_South_B1", -7.2, Y1, FLOOR_H, -SHAFT_HW, SHAFT_HW, [-1.85], shaft_concrete_mat, wainscot_dark_mat)
	#    - Banda Y = 7.2 .. 10.8: sólido cerrando entre Descansillo 1 y Pasillo Superior
	_add_static_box(arch, "Shaft_South_B2", Vector3(0.0, Y2 + FLOOR_H * 0.5, -7.2), Vector3(SHAFT_HW * 2.0 + 0.3, FLOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)

	# 4. Muro Norte del cubo (Z = -24.8):
	#    - Banda Y = 3.6 .. 7.2: cierre superior sobre el paso al vestíbulo (Z = -24.8, de Y=3.6 a 7.2)
	_add_static_box(arch, "Shaft_North_B1", Vector3(0.0, Y1 + FLOOR_H * 0.5, -24.8), Vector3(SHAFT_HW * 2.0 + 0.3, FLOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)
	#    - Banda Y = 7.2 .. 10.8: puerta en X = +1.85 (Door_F2_North)
	_build_wall_x_with_doorways(arch, "Shaft_North_B2", -24.8, Y2, FLOOR_H, -SHAFT_HW, SHAFT_HW, [1.85], shaft_concrete_mat, wainscot_dark_mat)
	#    - Banda Y = 10.8 .. 14.4: sólido
	_add_static_box(arch, "Shaft_North_B3", Vector3(0.0, Y3 + FLOOR_H * 0.5, -24.8), Vector3(SHAFT_HW * 2.0 + 0.3, FLOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 12.0, 32.0)

	# Tabique bajo Tramo 2 (Z = -19.6, X = -0.26 .. +3.80, Y = 0.0 .. 3.60) para cerrar el hueco muerto bajo las escaleras
	_add_static_box(arch, "F0_UnderStair_Bulkhead", Vector3((SHAFT_HW - WELL_HW) * 0.5, Y0 + FLOOR_H * 0.5, -19.6), Vector3(SHAFT_HW + WELL_HW + 0.12, FLOOR_H, WALL_T), shaft_concrete_mat, [&"env_wall"], 13.0, 34.0)

	# =========================================================================
	# PLANTA BAJA / VESTÍBULO PRINCIPAL (Y = 0.00, Z = -19.6 .. -32.0, X = -4.60 .. +4.60)
	# =========================================================================
	var lobby_h: float = 3.80
	_add_static_box(arch, "F0_LobbySlab", Vector3(0.0, Y0 - 0.22, -26.4), Vector3(17.5, 0.44, 21.0), lobby_floor_mat, [], 0.0, 0.0)
	_add_static_box(arch, "F0_LobbyCeiling", Vector3(0.0, Y0 + lobby_h + 0.18, -28.6), Vector3(16.0, 0.36, 7.8), ceil_mat, [], 0.0, 0.0)

	# Aletas de ensanche en Z = -19.6 entre el cubo (±3.80) y el vestíbulo (±4.60)
	var l_wing_w: float = LOBBY_HW - SHAFT_HW + 0.16
	var l_wing_cx: float = SHAFT_HW + (LOBBY_HW - SHAFT_HW) * 0.5
	_add_static_box(arch, "F0_SouthWing_W", Vector3(-l_wing_cx, Y0 + lobby_h * 0.5, -19.6), Vector3(l_wing_w, lobby_h, WALL_T), lobby_brick_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F0_SouthWing_E", Vector3(l_wing_cx, Y0 + lobby_h * 0.5, -19.6), Vector3(l_wing_w, lobby_h, WALL_T), lobby_brick_mat, [&"env_wall"], 12.0, 32.0)

	# Paredes laterales del Vestíbulo con 2 puertas de servicio ocultas (Z = -25.2)
	_build_wall_z_with_doorways(arch, "F0_WestWall", -LOBBY_HW, Y0, lobby_h, -19.6, -32.0, [-25.2], lobby_brick_mat, wainscot_dark_mat)
	_build_wall_z_with_doorways(arch, "F0_EastWall", LOBBY_HW, Y0, lobby_h, -19.6, -32.0, [-25.2], lobby_brick_mat, wainscot_dark_mat)

	_build_side_room_x(arch, "F0_WestRoom", -LOBBY_HW, Y0, -25.2, -1.0, room_dark_mat, concrete_floor_mat, ceil_mat, lobby_h)
	_spawn_door(doors, "Door_F0_West", Vector3(-LOBBY_HW, Y0, -25.2), 90.0, -1.0, Color(0.24, 0.27, 0.30, 1.0))
	_build_side_room_x(arch, "F0_EastRoom", LOBBY_HW, Y0, -25.2, 1.0, room_dark_mat, concrete_floor_mat, ceil_mat, lobby_h)
	_spawn_door(doors, "Door_F0_East", Vector3(LOBBY_HW, Y0, -25.2), -90.0, 1.0, Color(0.24, 0.27, 0.30, 1.0))

	# Entrada principal del edificio al Norte (Z = -32.0) con vestíbulo exterior donde irrumpe el Capitán de los Dogs of Hell
	_build_wall_x_with_doorways(arch, "F0_NorthFrontWall", -32.0, Y0, lobby_h, -LOBBY_HW, LOBBY_HW, [0.0], lobby_brick_mat, wainscot_dark_mat, 1.48)
	_spawn_door(doors, "Door_F0_Front", Vector3(0.0, Y0, -32.0), 0.0, 1.0, Color(0.22, 0.25, 0.28, 1.0), 1.42)
	# Vestíbulo exterior oscuro detrás de la puerta principal (Z = -32.0 .. -36.2, X = -3.4 .. +3.4)
	_add_static_box(arch, "F0_Vestibule_Back", Vector3(0.0, Y0 + lobby_h * 0.5, -36.2), Vector3(7.0, lobby_h, WALL_T), lobby_brick_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F0_Vestibule_W", Vector3(-3.4, Y0 + lobby_h * 0.5, -34.1), Vector3(WALL_T, lobby_h, 4.4), lobby_brick_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F0_Vestibule_E", Vector3(3.4, Y0 + lobby_h * 0.5, -34.1), Vector3(WALL_T, lobby_h, 4.4), lobby_brick_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(arch, "F0_Vestibule_Ceil", Vector3(0.0, Y0 + lobby_h + 0.18, -34.1), Vector3(7.2, 0.36, 4.6), ceil_mat, [], 0.0, 0.0)

	# 2 columnas estructurales de concreto en el Vestíbulo para wall-slams en el clímax
	for px: float in [-2.45, 2.45]:
		_add_static_box(arch, "F0_Pillar_%d" % int(px * 10), Vector3(px, Y0 + lobby_h * 0.5, -27.2), Vector3(0.52, lobby_h, 0.52), shaft_concrete_mat, [&"env_wall", &"env_no_climb"], 14.0, 36.0)

	# Coberturas bajas tácticas en pasillo superior, descansillos y vestíbulo (vault + contraataque [E] con entorno)
	var crate_cover_mat: Material = _make_gritty_surface_mat(1, Color(0.58, 0.48, 0.38, 1.0), Color(0.20, 0.14, 0.09, 1.0), 0.70, 0.56, 0.20, 0.76, 0.06)
	_add_static_box(arch, "F3_TacticalCrate", Vector3(-1.22, Y3 + 0.44, -4.1), Vector3(0.95, 0.88, 1.10), crate_cover_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(arch, "F2_LandingCrate", Vector3(-2.35, Y2 + 0.44, -23.75), Vector3(1.15, 0.88, 1.05), crate_cover_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(arch, "F1_LandingCrate", Vector3(2.35, Y1 + 0.44, -8.25), Vector3(1.15, 0.88, 1.05), crate_cover_mat, [&"env_low_obstacle"], 7.0, 22.0)
	_add_static_box(arch, "F0_LobbyCover_W", Vector3(-3.25, Y0 + 0.45, -22.8), Vector3(1.25, 0.90, 1.15), crate_cover_mat, [&"env_low_obstacle"], 8.0, 24.0)
	_add_static_box(arch, "F0_LobbyCover_E", Vector3(3.25, Y0 + 0.45, -29.6), Vector3(1.25, 0.90, 1.15), crate_cover_mat, [&"env_low_obstacle"], 8.0, 24.0)


func _build_elevator_alcove(parent: Node3D, metal_mat: Material, wall_mat: Material) -> void:
	var elev: Node3D = Node3D.new()
	elev.name = "Floor3_ElevatorAlcove"
	parent.add_child(elev)

	# Pared de fondo detrás del ascensor (Z = +10.0)
	_add_static_box(elev, "Elevator_BackWall", Vector3(0.0, Y3 + HALL_H * 0.5, 10.0), Vector3(TOP_HALL_HW * 2.0 + 0.4, HALL_H, WALL_T), wall_mat, [&"env_wall"], 12.0, 32.0)

	# Marco metálico del ascensor y doble hoja cerrada
	var frame_mat: Material = _make_mat(Color(0.14, 0.15, 0.17, 1.0), 0.38, 0.85, 0.25)
	_add_visual_box(elev, Vector3(-0.88, Y3 + 1.24, 9.80), Vector3(0.14, 2.48, 0.20), frame_mat)
	_add_visual_box(elev, Vector3(0.88, Y3 + 1.24, 9.80), Vector3(0.14, 2.48, 0.20), frame_mat)
	_add_visual_box(elev, Vector3(0.0, Y3 + 2.46, 9.80), Vector3(1.90, 0.16, 0.22), frame_mat)
	# Hojas metálicas cerradas con ranura central
	_add_visual_box(elev, Vector3(-0.41, Y3 + 1.19, 9.84), Vector3(0.78, 2.38, 0.08), metal_mat)
	_add_visual_box(elev, Vector3(0.41, Y3 + 1.19, 9.84), Vector3(0.78, 2.38, 0.08), metal_mat)

	# Panel indicador de piso ("3") iluminado en rojo sobre la puerta del ascensor
	var ind_mat: StandardMaterial3D = StandardMaterial3D.new()
	ind_mat.albedo_color = Color(0.95, 0.18, 0.12, 1.0)
	ind_mat.emission_enabled = true
	ind_mat.emission = Color(1.0, 0.22, 0.12, 1.0)
	ind_mat.emission_energy_multiplier = 3.2
	_add_visual_box(elev, Vector3(0.0, Y3 + 2.66, 9.80), Vector3(0.36, 0.18, 0.08), frame_mat)
	_add_visual_box(elev, Vector3(0.0, Y3 + 2.66, 9.75), Vector3(0.24, 0.10, 0.03), ind_mat)

	var floor_lbl: Label3D = Label3D.new()
	floor_lbl.text = "3"
	floor_lbl.font_size = 42
	floor_lbl.modulate = Color(1.0, 0.85, 0.80, 1.0)
	floor_lbl.position = Vector3(0.0, Y3 + 2.66, 9.72)
	floor_lbl.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	elev.add_child(floor_lbl)

	# Panel de botones de llamada al costado derecho
	_add_visual_box(elev, Vector3(1.12, Y3 + 1.18, 9.84), Vector3(0.14, 0.26, 0.05), frame_mat)
	_add_visual_box(elev, Vector3(1.12, Y3 + 1.14, 9.81), Vector3(0.04, 0.04, 0.02), ind_mat)


## Tramo de escalera 100% caminable en cualquier dirección (bajada Norte o bajada Sur) con rampa suave,
## chaflanes exactos arriba/abajo, 18 escalones visuales con cantonera metálica y barandilla abierta hacia el hueco central.
func _build_zigzag_flight(
	parent: Node3D,
	flight_name: String,
	center_x: float,
	lane_w: float,
	z_top: float,
	z_bot: float,
	y_top: float,
	y_bot: float,
	step_mat: Material,
	nosing_mat: Material,
	rail_mat: Material,
	inner_well_sign: float
) -> void:
	var root: Node3D = Node3D.new()
	root.name = flight_name
	parent.add_child(root)

	# Enlace de navegación multi-piso para que los NPCs sepan exactamente por dónde subir/bajar cada tramo de escalera
	var stair_link: Node3D = Node3D.new()
	stair_link.name = flight_name + "_NavLink"
	var nav_dir_z: float = -1.0 if z_bot < z_top else 1.0
	stair_link.set_meta(&"stair_bottom_local", Vector3(center_x, y_bot, z_bot + nav_dir_z * 1.05))
	stair_link.set_meta(&"stair_mid_local", Vector3(center_x, (y_top + y_bot) * 0.5, (z_top + z_bot) * 0.5))
	stair_link.set_meta(&"stair_top_local", Vector3(center_x, y_top, z_top - nav_dir_z * 1.05))
	stair_link.add_to_group(&"env_stair_flight")
	root.add_child(stair_link)

	var run: float = absf(z_bot - z_top)
	var drop: float = y_top - y_bot
	var angle: float = atan2(drop, run)
	var ramp_len: float = sqrt(run * run + drop * drop)
	var ramp_thick: float = 0.34
	var mid_z: float = (z_top + z_bot) * 0.5
	var mid_y: float = (y_top + y_bot) * 0.5
	# Si z_bot < z_top (baja hacia Norte -Z): rx = -angle; si z_bot > z_top (baja hacia Sur +Z): rx = +angle
	var goes_north: bool = (z_bot < z_top)
	var rx: float = -angle if goes_north else angle
	var z_off_sign: float = 1.0 if goes_north else -1.0

	# Rampa colisionable suave y continua (sin escalones físicos que traben pies o ragdolls)
	var ramp_body: StaticBody3D = StaticBody3D.new()
	ramp_body.name = flight_name + "_SmoothRamp"
	ramp_body.collision_layer = 1
	ramp_body.collision_mask = 0
	ramp_body.position = Vector3(
		center_x,
		mid_y - (ramp_thick * 0.5) * cos(angle),
		mid_z + z_off_sign * (ramp_thick * 0.5) * sin(angle)
	)
	ramp_body.rotation = Vector3(rx, 0.0, 0.0)
	root.add_child(ramp_body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(lane_w + 0.08, ramp_thick, ramp_len + 0.16)
	col.shape = sh
	ramp_body.add_child(col)

	var base_mi: MeshInstance3D = MeshInstance3D.new()
	var base_bm: BoxMesh = BoxMesh.new()
	base_bm.size = Vector3(lane_w, ramp_thick, ramp_len + 0.08)
	base_bm.material = step_mat
	base_mi.mesh = base_bm
	ramp_body.add_child(base_mi)

	# 18 escalones con colisión física individual en Capa 128 (`env_stair_step`) para Foot-IK real escalón por escalón,
	# manteniendo la rampa lisa en Capa 1 para movimiento fluido sin trabas de cápsula.
	var step_count: int = 18
	var step_dz: float = (z_bot - z_top) / float(step_count)
	var step_dy: float = drop / float(step_count)
	for s: int in range(step_count):
		var sz: float = z_top + (float(s) + 0.5) * step_dz
		var sy: float = y_top - (float(s) + 0.5) * step_dy
		var step_size: Vector3 = Vector3(lane_w - 0.06, step_dy + 0.04, absf(step_dz) + 0.04)
		var step_pos: Vector3 = Vector3(center_x, sy - step_dy * 0.35, sz)

		var step_body: StaticBody3D = StaticBody3D.new()
		step_body.name = "%s_Step_%02d" % [flight_name, s]
		step_body.position = step_pos
		step_body.collision_layer = 128
		step_body.collision_mask = 0
		step_body.add_to_group(&"env_stair_step")
		root.add_child(step_body)

		var s_col: CollisionShape3D = CollisionShape3D.new()
		var s_sh: BoxShape3D = BoxShape3D.new()
		s_sh.size = step_size
		s_col.shape = s_sh
		step_body.add_child(s_col)

		var step_mi: MeshInstance3D = MeshInstance3D.new()
		var sm: BoxMesh = BoxMesh.new()
		sm.size = step_size
		sm.material = step_mat
		step_mi.mesh = sm
		step_body.add_child(step_mi)

		# Cantonera metálica en el borde de cada escalón
		var edge_z: float = sz + signf(step_dz) * (absf(step_dz) * 0.46)
		_add_visual_box(root, Vector3(center_x, sy + 0.015, edge_z), Vector3(lane_w - 0.10, 0.025, 0.045), nosing_mat)

	# Barandilla metálica abierta hacia el hueco central (colisionable + env_ledge + env_no_climb + barrera invisible anti-caída)
	var inner_rail_x: float = center_x + inner_well_sign * (lane_w * 0.5 - 0.06)
	var rail_body: StaticBody3D = StaticBody3D.new()
	rail_body.name = flight_name + "_InnerRail"
	rail_body.collision_layer = 1
	rail_body.collision_mask = 0
	rail_body.add_to_group(&"env_wall")
	rail_body.add_to_group(&"env_ledge")
	rail_body.add_to_group(&"env_no_climb")
	rail_body.set_meta(&"env_damage_bonus", 13.0)
	rail_body.set_meta(&"env_structure_bonus", 34.0)
	rail_body.position = Vector3(inner_rail_x, mid_y + 0.52, mid_z)
	rail_body.rotation = Vector3(rx, 0.0, 0.0)
	root.add_child(rail_body)

	var r_col: CollisionShape3D = CollisionShape3D.new()
	var r_sh: BoxShape3D = BoxShape3D.new()
	r_sh.size = Vector3(0.12, 1.04, ramp_len + 0.10)
	r_col.shape = r_sh
	rail_body.add_child(r_col)

	# Barrera invisible alta sobre la barandilla del hueco para impedir saltar/parkour hacia el vacío manteniendo visibilidad total
	var well_guard: StaticBody3D = StaticBody3D.new()
	well_guard.name = flight_name + "_WellGuardBarrier"
	well_guard.collision_layer = 65
	well_guard.collision_mask = 0
	well_guard.add_to_group(&"env_boundary")
	well_guard.add_to_group(&"env_no_climb")
	well_guard.position = Vector3(inner_rail_x, mid_y + 1.85, mid_z)
	well_guard.rotation = Vector3(rx, 0.0, 0.0)
	root.add_child(well_guard)
	var wg_col: CollisionShape3D = CollisionShape3D.new()
	var wg_sh: BoxShape3D = BoxShape3D.new()
	wg_sh.size = Vector3(0.18, 2.80, ramp_len + 0.24)
	wg_col.shape = wg_sh
	well_guard.add_child(wg_col)

	# Pasamanos superior + barra intermedia
	_add_visual_box(rail_body, Vector3(0.0, 0.48, 0.0), Vector3(0.075, 0.065, ramp_len + 0.08), rail_mat)
	_add_visual_box(rail_body, Vector3(0.0, 0.04, 0.0), Vector3(0.045, 0.045, ramp_len + 0.06), rail_mat)

	# Barrotes verticales a lo largo del tramo (dejan ver los pisos inferiores)
	var baluster_count: int = 9
	for b: int in range(baluster_count):
		var u: float = float(b) / float(baluster_count - 1)
		var bz: float = lerpf(z_top, z_bot, u)
		var by: float = lerpf(y_top, y_bot, u) + 0.50
		_add_visual_box(root, Vector3(inner_rail_x, by, bz), Vector3(0.042, 1.00, 0.042), rail_mat)

	# Pasamanos de muro en el lado exterior
	var outer_rail_x: float = center_x - inner_well_sign * (lane_w * 0.5 - 0.12)
	var outer_rail: MeshInstance3D = MeshInstance3D.new()
	var orm: BoxMesh = BoxMesh.new()
	orm.size = Vector3(0.055, 0.055, ramp_len)
	orm.material = rail_mat
	outer_rail.mesh = orm
	outer_rail.position = Vector3(outer_rail_x, mid_y + 0.96, mid_z)
	outer_rail.rotation = Vector3(rx, 0.0, 0.0)
	root.add_child(outer_rail)


func _build_horizontal_railing(parent: Node3D, rail_name: String, base_pos: Vector3, length: float, along_x: bool, mat: Material) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = rail_name
	body.position = base_pos + Vector3(0.0, 0.54, 0.0)
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"env_wall")
	body.add_to_group(&"env_ledge")
	body.add_to_group(&"env_no_climb")
	body.set_meta(&"env_damage_bonus", 13.0)
	body.set_meta(&"env_structure_bonus", 34.0)
	parent.add_child(body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(length, 1.08, 0.14) if along_x else Vector3(0.14, 1.08, length)
	col.shape = sh
	body.add_child(col)

	# Barrera invisible anti-caída sobre la barandilla del hueco central
	var guard: StaticBody3D = StaticBody3D.new()
	guard.name = rail_name + "_WellGuard"
	guard.position = base_pos + Vector3(0.0, 1.95, 0.0)
	guard.collision_layer = 65
	guard.collision_mask = 0
	guard.add_to_group(&"env_boundary")
	guard.add_to_group(&"env_no_climb")
	parent.add_child(guard)
	var gcol: CollisionShape3D = CollisionShape3D.new()
	var gsh: BoxShape3D = BoxShape3D.new()
	gsh.size = Vector3(length + 0.12, 2.90, 0.20) if along_x else Vector3(0.20, 2.90, length + 0.12)
	gcol.shape = gsh
	guard.add_child(gcol)

	var top_sz: Vector3 = Vector3(length, 0.07, 0.07) if along_x else Vector3(0.07, 0.07, length)
	var mid_sz: Vector3 = Vector3(length, 0.045, 0.045) if along_x else Vector3(0.045, 0.045, length)
	_add_visual_box(body, Vector3(0.0, 0.48, 0.0), top_sz, mat)
	_add_visual_box(body, Vector3(0.0, 0.05, 0.0), mid_sz, mat)

	var posts: int = maxi(2, int(roundf(length / 0.65)) + 1)
	for i: int in range(posts):
		var u: float = float(i) / float(posts - 1) - 0.5
		var p_off: Vector3 = Vector3(u * length, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, u * length)
		_add_visual_box(body, p_off, Vector3(0.05, 1.02, 0.05), mat)


func _build_wall_z_with_doorways(
	parent: Node3D,
	prefix: String,
	wall_x: float,
	base_y: float,
	wall_h: float,
	z_start: float,
	z_end: float,
	door_zs: Array[float],
	upper_mat: Material,
	lower_mat: Material
) -> void:
	var sorted_z: Array[float] = door_zs.duplicate()
	sorted_z.sort()
	sorted_z.reverse()

	var cursor_z: float = z_start
	var seg_idx: int = 0
	for dz: float in sorted_z:
		var door_south: float = dz + DOOR_W * 0.5
		var door_north: float = dz - DOOR_W * 0.5
		if cursor_z - door_south > 0.08:
			_add_two_tone_wall_z(parent, "%s_Seg_%d" % [prefix, seg_idx], wall_x, base_y, wall_h, cursor_z, door_south, upper_mat, lower_mat)
			seg_idx += 1
		var header_h: float = wall_h - DOOR_H
		_add_static_box(parent, "%s_Header_%d" % [prefix, seg_idx], Vector3(wall_x, base_y + DOOR_H + header_h * 0.5, dz), Vector3(WALL_T, header_h, DOOR_W + 0.04), upper_mat, [&"env_wall"], 10.0, 24.0)
		cursor_z = door_north

	if cursor_z - z_end > 0.08:
		_add_two_tone_wall_z(parent, "%s_Seg_End" % prefix, wall_x, base_y, wall_h, cursor_z, z_end, upper_mat, lower_mat)


func _add_two_tone_wall_z(parent: Node3D, seg_name: String, wall_x: float, base_y: float, wall_h: float, z_max: float, z_min: float, upper_mat: Material, lower_mat: Material) -> void:
	var len_z: float = absf(z_max - z_min)
	var cz: float = (z_max + z_min) * 0.5
	var body: StaticBody3D = _add_static_box(parent, seg_name, Vector3(wall_x, base_y + wall_h * 0.5, cz), Vector3(WALL_T, wall_h, len_z), upper_mat, [&"env_wall"], 12.0, 32.0)
	_add_visual_box(body, Vector3(0.0, -wall_h * 0.5 + 0.54, 0.0), Vector3(WALL_T + 0.025, 1.08, len_z), lower_mat)


func _build_wall_x_with_doorways(
	parent: Node3D,
	prefix: String,
	wall_z: float,
	base_y: float,
	wall_h: float,
	x_min: float,
	x_max: float,
	door_xs: Array[float],
	upper_mat: Material,
	lower_mat: Material,
	custom_door_w: float = DOOR_W
) -> void:
	var sorted_x: Array[float] = door_xs.duplicate()
	sorted_x.sort()

	var cursor_x: float = x_min
	var seg_idx: int = 0
	for dx: float in sorted_x:
		var door_west: float = dx - custom_door_w * 0.5
		var door_east: float = dx + custom_door_w * 0.5
		if door_west - cursor_x > 0.08:
			_add_two_tone_wall_x(parent, "%s_Seg_%d" % [prefix, seg_idx], wall_z, base_y, wall_h, cursor_x, door_west, upper_mat, lower_mat)
			seg_idx += 1
		var header_h: float = wall_h - DOOR_H
		_add_static_box(parent, "%s_Header_%d" % [prefix, seg_idx], Vector3(dx, base_y + DOOR_H + header_h * 0.5, wall_z), Vector3(custom_door_w + 0.04, header_h, WALL_T), upper_mat, [&"env_wall"], 10.0, 24.0)
		cursor_x = door_east

	if x_max - cursor_x > 0.08:
		_add_two_tone_wall_x(parent, "%s_Seg_End" % prefix, wall_z, base_y, wall_h, cursor_x, x_max, upper_mat, lower_mat)


func _add_two_tone_wall_x(parent: Node3D, seg_name: String, wall_z: float, base_y: float, wall_h: float, x_min: float, x_max: float, upper_mat: Material, lower_mat: Material) -> void:
	var len_x: float = absf(x_max - x_min)
	var cx: float = (x_min + x_max) * 0.5
	var body: StaticBody3D = _add_static_box(parent, seg_name, Vector3(cx, base_y + wall_h * 0.5, wall_z), Vector3(len_x, wall_h, WALL_T), upper_mat, [&"env_wall"], 12.0, 32.0)
	_add_visual_box(body, Vector3(0.0, -wall_h * 0.5 + 0.54, 0.0), Vector3(len_x, 1.08, WALL_T + 0.025), lower_mat)


func _build_side_room_x(parent: Node3D, room_name: String, wall_x: float, base_y: float, center_z: float, out_sign: float, wall_mat: Material, floor_mat: Material, ceil_mat: Material, room_h: float = HALL_H) -> void:
	var depth: float = 3.4
	var width_z: float = 3.6
	var far_x: float = wall_x + out_sign * depth
	var mid_x: float = wall_x + out_sign * (depth * 0.5)

	_add_static_box(parent, room_name + "_Floor", Vector3(mid_x, base_y - 0.18, center_z), Vector3(depth + 0.4, 0.36, width_z + 0.4), floor_mat, [], 0.0, 0.0)
	_add_static_box(parent, room_name + "_Ceil", Vector3(mid_x, base_y + room_h + 0.18, center_z), Vector3(depth + 0.4, 0.36, width_z + 0.4), ceil_mat, [], 0.0, 0.0)
	_add_static_box(parent, room_name + "_Back", Vector3(far_x, base_y + room_h * 0.5, center_z), Vector3(WALL_T, room_h, width_z + 0.2), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_South", Vector3(mid_x, base_y + room_h * 0.5, center_z + width_z * 0.5), Vector3(depth, room_h, WALL_T), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_North", Vector3(mid_x, base_y + room_h * 0.5, center_z - width_z * 0.5), Vector3(depth, room_h, WALL_T), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)


func _build_side_room_z(parent: Node3D, room_name: String, center_x: float, base_y: float, wall_z: float, out_sign: float, wall_mat: Material, floor_mat: Material, ceil_mat: Material, room_h: float = HALL_H) -> void:
	var depth: float = 3.4
	var width_x: float = 3.4
	var far_z: float = wall_z + out_sign * depth
	var mid_z: float = wall_z + out_sign * (depth * 0.5)

	_add_static_box(parent, room_name + "_Floor", Vector3(center_x, base_y - 0.18, mid_z), Vector3(width_x + 0.4, 0.36, depth + 0.4), floor_mat, [], 0.0, 0.0)
	_add_static_box(parent, room_name + "_Ceil", Vector3(center_x, base_y + room_h + 0.18, mid_z), Vector3(width_x + 0.4, 0.36, depth + 0.4), ceil_mat, [], 0.0, 0.0)
	_add_static_box(parent, room_name + "_Back", Vector3(center_x, base_y + room_h * 0.5, far_z), Vector3(width_x + 0.2, room_h, WALL_T), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_West", Vector3(center_x - width_x * 0.5, base_y + room_h * 0.5, mid_z), Vector3(WALL_T, room_h, depth), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_East", Vector3(center_x + width_x * 0.5, base_y + room_h * 0.5, mid_z), Vector3(WALL_T, room_h, depth), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)


func _spawn_door(parent: Node3D, door_name: String, pos: Vector3, yaw_deg: float, swing_sign: float, door_col: Color, custom_w: float = DOOR_W - 0.04) -> InteractiveDoor:
	var d: InteractiveDoor = InteractiveDoor.new()
	d.name = door_name
	d.position = pos
	d.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	d.door_width = custom_w
	d.door_height = DOOR_H - 0.02
	d.swing_sign = swing_sign
	d.starts_open = false
	d.door_color = door_col
	d.frame_color = Color(0.12, 0.12, 0.13, 1.0)
	parent.add_child(d)
	return d


func _build_lighting_and_atmosphere() -> void:
	var lights: Node3D = Node3D.new()
	lights.name = "StairwellLighting"
	add_child(lights)

	var fixture_mat: Material = _make_mat(Color(0.14, 0.15, 0.16, 1.0), 0.45, 0.78, 0.12)

	# 1. Luz cálida/fría sobre el ascensor del Piso 3 (ilumina la silueta al arrancar)
	_add_fixture_light(lights, "F3_ElevatorLight", Vector3(0.0, Y3 + HALL_H - 0.12, 7.2), Color(0.95, 0.78, 0.54, 1.0), 2.55, 11.0, not _is_low_perf, fixture_mat, false)

	# 2. Tubo fluorescente frío/verdoso ROMPIBLE en el centro del Pasillo Superior (Z = 1.2)
	_add_visual_box(lights, Vector3(0.0, Y3 + HALL_H - 0.04, 1.2), Vector3(0.24, 0.07, 1.38), fixture_mat)
	_breakable_tube_mat = StandardMaterial3D.new()
	_breakable_tube_mat.albedo_color = Color(0.86, 1.0, 0.92, 1.0)
	_breakable_tube_mat.emission_enabled = true
	_breakable_tube_mat.emission = Color(0.76, 1.0, 0.88, 1.0)
	_breakable_tube_mat.emission_energy_multiplier = 4.4
	_breakable_tube_mesh = _add_visual_box(lights, Vector3(0.0, Y3 + HALL_H - 0.10, 1.2), Vector3(0.10, 0.045, 1.24), _breakable_tube_mat)

	_breakable_light = OmniLight3D.new()
	_breakable_light.name = "F3_BreakableFluorescent"
	_breakable_light.position = Vector3(0.0, Y3 + HALL_H - 0.24, 1.2)
	_breakable_light.light_color = Color(0.82, 1.0, 0.90, 1.0)
	_breakable_light.light_energy = 3.35
	_breakable_light.omni_range = 12.5
	_breakable_light.omni_attenuation = 1.15
	_breakable_light.shadow_enabled = not _is_low_perf
	_breakable_light.shadow_blur = 1.8
	lights.add_child(_breakable_light)

	# Luz roja de emergencia del Pasillo Superior (sube al estallar el tubo fluorescente!)
	_f3_emergency_light = _add_emergency_sconce(lights, "F3_EmergencyRed", Vector3(TOP_HALL_HW - 0.18, Y3 + 2.45, -5.8), Color(1.0, 0.24, 0.14, 1.0), 1.75, 11.5)

	# 3. Iluminación del hueco de escaleras en zigzag (contraste hostil fluorescente frío + emergencia roja/ámbar)
	_add_fixture_light(lights, "F3_TopLandingLight", Vector3(-1.4, Y3 + HALL_H - 0.10, -10.2), Color(0.82, 0.94, 0.88, 1.0), 2.75, 12.5, not _is_low_perf, fixture_mat, true)
	_add_emergency_sconce(lights, "Flight1_AmberSconce", Vector3(-SHAFT_HW + 0.18, Y2 + 2.60, -15.8), Color(1.0, 0.52, 0.20, 1.0), 2.35, 11.0)

	# Descansillo 2 (Y = 7.20): luz de emergencia roja intensa + lámpara cenital sucia
	_add_fixture_light(lights, "F2_LandingLight", Vector3(0.0, Y2 + 3.10, -22.2), Color(0.95, 0.72, 0.44, 1.0), 2.80, 13.0, not _is_low_perf, fixture_mat, true)
	_add_emergency_sconce(lights, "F2_EmergencyRed", Vector3(-SHAFT_HW + 0.18, Y2 + 2.45, -24.4), Color(1.0, 0.20, 0.12, 1.0), 2.15, 10.5)

	# Tramo 2 & Descansillo 1 (Y = 3.60)
	_add_emergency_sconce(lights, "Flight2_RedSconce", Vector3(SHAFT_HW - 0.18, Y1 + 2.55, -15.8), Color(1.0, 0.26, 0.14, 1.0), 2.45, 11.5)
	_add_fixture_light(lights, "F1_LandingLight", Vector3(0.0, Y1 + 3.10, -9.6), Color(0.84, 0.96, 0.90, 1.0), 2.75, 12.5, not _is_low_perf, fixture_mat, true)

	# Tramo 3 & Vestíbulo Planta Baja (Y = 0.00)
	_add_emergency_sconce(lights, "Flight3_AmberSconce", Vector3(-SHAFT_HW + 0.18, Y0 + 2.65, -15.8), Color(1.0, 0.56, 0.24, 1.0), 2.45, 11.5)
	_add_fixture_light(lights, "F0_LobbyMainLight", Vector3(0.0, Y0 + 3.55, -25.8), Color(0.96, 0.76, 0.48, 1.0), 3.30, 16.0, true, fixture_mat, true)
	_add_emergency_sconce(lights, "F0_ExitRedGlow", Vector3(0.0, Y0 + 2.72, -31.78), Color(1.0, 0.20, 0.12, 1.0), 2.25, 11.0)
	# Contraluz azulada de calle lluviosa detrás de la puerta principal del vestíbulo
	var street_spill: OmniLight3D = OmniLight3D.new()
	street_spill.name = "F0_StreetRainSpill"
	street_spill.position = Vector3(0.0, Y0 + 2.4, -34.2)
	street_spill.light_color = Color(0.38, 0.62, 0.95, 1.0)
	street_spill.light_energy = 2.6
	street_spill.omni_range = 10.5
	lights.add_child(street_spill)


func _add_fixture_light(parent: Node3D, l_name: String, pos: Vector3, col: Color, energy: float, rng: float, shadows: bool, fixture_mat: Material, register_flicker: bool) -> OmniLight3D:
	_add_visual_box(parent, pos + Vector3(0.0, 0.08, 0.0), Vector3(0.24, 0.06, 1.15), fixture_mat)
	var tube_m: StandardMaterial3D = StandardMaterial3D.new()
	tube_m.albedo_color = col
	tube_m.emission_enabled = true
	tube_m.emission = col
	tube_m.emission_energy_multiplier = 3.4
	_add_visual_box(parent, pos + Vector3(0.0, 0.02, 0.0), Vector3(0.09, 0.04, 1.02), tube_m)

	var l: OmniLight3D = OmniLight3D.new()
	l.name = l_name
	l.position = pos - Vector3(0.0, 0.16, 0.0)
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.15
	l.light_volumetric_fog_energy = 2.5 # halo de polvo alrededor de cada tubo
	l.shadow_enabled = shadows
	l.shadow_blur = 1.8
	parent.add_child(l)
	if register_flicker:
		_flicker_lights.append(l)
		_flicker_base_energies.append(energy)
	return l


func _add_emergency_sconce(parent: Node3D, s_name: String, pos: Vector3, col: Color, energy: float, rng: float) -> OmniLight3D:
	var cage_mat: Material = _make_mat(Color(0.12, 0.12, 0.13, 1.0), 0.45, 0.82, 0.1)
	var bulb_mat: StandardMaterial3D = StandardMaterial3D.new()
	bulb_mat.albedo_color = col
	bulb_mat.emission_enabled = true
	bulb_mat.emission = col
	bulb_mat.emission_energy_multiplier = 4.2
	_add_visual_box(parent, pos, Vector3(0.14, 0.24, 0.14), cage_mat)
	_add_visual_box(parent, pos, Vector3(0.09, 0.14, 0.09), bulb_mat)

	var l: OmniLight3D = OmniLight3D.new()
	l.name = s_name
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng
	l.omni_attenuation = 1.25
	parent.add_child(l)
	return l


func _build_props_pipes_and_signage() -> void:
	var dec: Node3D = Node3D.new()
	dec.name = "StairwellDetails"
	add_child(dec)

	var pipe_mat: Material = _make_gritty_surface_mat(2, Color(0.24, 0.26, 0.28, 1.0), Color(0.32, 0.15, 0.07, 1.0), 0.72, 0.65, 0.24, 0.48, 0.80)
	var brass_mat: Material = _make_mat(Color(0.56, 0.44, 0.22, 1.0), 0.36, 0.85, 0.22)
	var sign_bg_mat: Material = _make_mat(Color(0.10, 0.08, 0.08, 1.0), 0.55, 0.4, 0.1)

	# Tuberías industriales en el techo del pasillo superior y paredes del cubo de escaleras
	for sx: float in [-TOP_HALL_HW + 0.16, TOP_HALL_HW - 0.16]:
		var p_mi: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.055
		cyl.bottom_radius = 0.055
		cyl.height = 17.6
		cyl.radial_segments = 10
		cyl.material = pipe_mat
		p_mi.mesh = cyl
		p_mi.position = Vector3(sx, Y3 + HALL_H - 0.14, 1.0)
		p_mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		dec.add_child(p_mi)

	# Tuberías verticales bajando por las esquinas del cubo de escaleras (4 pisos continuos)
	for corner_p: Vector2 in [Vector2(-SHAFT_HW + 0.16, -24.5), Vector2(SHAFT_HW - 0.16, -24.5), Vector2(SHAFT_HW - 0.16, -7.5)]:
		var vp: MeshInstance3D = MeshInstance3D.new()
		var vcyl: CylinderMesh = CylinderMesh.new()
		vcyl.top_radius = 0.075
		vcyl.bottom_radius = 0.075
		vcyl.height = 14.0
		vcyl.radial_segments = 10
		vcyl.material = pipe_mat
		vp.mesh = vcyl
		vp.position = Vector3(corner_p.x, 7.0, corner_p.y)
		dec.add_child(vp)

	# Letreros luminosos "EXIT" en rojo sobre las salidas del hueco de escaleras y puerta de calle
	for sign_pos: Vector3 in [
		Vector3(0.0, Y3 + 2.66, -7.84),
		Vector3(0.0, Y0 + 2.66, -31.82),
	]:
		_add_visual_box(dec, sign_pos, Vector3(0.62, 0.24, 0.10), sign_bg_mat)
		var exit_lbl: Label3D = Label3D.new()
		exit_lbl.text = "EXIT"
		exit_lbl.font_size = 38
		exit_lbl.modulate = Color(1.0, 0.22, 0.14, 1.0)
		exit_lbl.position = sign_pos + Vector3(0.0, 0.0, 0.065)
		dec.add_child(exit_lbl)

	# Placas numeradas de pisos y apartamentos
	var plates: Array[Array] = [
		["3A", Vector3(-TOP_HALL_HW + 0.14, Y3 + 1.85, 2.25), 90.0],
		["3B", Vector3(TOP_HALL_HW - 0.14, Y3 + 1.85, -1.75), -90.0],
		["PISO 2", Vector3(-SHAFT_HW + 0.14, Y2 + 1.95, -20.6), 90.0],
		["PISO 1", Vector3(SHAFT_HW - 0.14, Y1 + 1.95, -11.0), -90.0],
	]
	for pl: Array in plates:
		var lbl: Label3D = Label3D.new()
		lbl.text = str(pl[0])
		lbl.font_size = 32
		lbl.modulate = Color(0.82, 0.78, 0.68, 0.88)
		lbl.position = pl[1] as Vector3
		lbl.rotation_degrees = Vector3(0.0, float(pl[2]), 0.0)
		dec.add_child(lbl)

	# Radiadores viejos con vapor sutil en Descansillo 2 y Descansillo 1
	_add_radiator_with_steam(dec, Vector3(0.0, Y2, -24.48), pipe_mat)
	_add_radiator_with_steam(dec, Vector3(1.65, Y1, -7.52), pipe_mat)

	# Buzones metálicos de latón envejecido en la pared Este del Vestíbulo
	_add_visual_box(dec, Vector3(LOBBY_HW - 0.18, Y0 + 1.38, -28.6), Vector3(0.22, 1.15, 2.15), brass_mat)


func _add_radiator_with_steam(parent: Node3D, base_pos: Vector3, mat: Material) -> void:
	for i: int in range(6):
		_add_visual_box(parent, base_pos + Vector3(-0.35 + float(i) * 0.14, 0.42, 0.0), Vector3(0.08, 0.72, 0.22), mat)
	if _is_low_perf:
		return
	var steam: CPUParticles3D = CPUParticles3D.new()
	steam.position = base_pos + Vector3(0.32, 0.80, 0.0)
	steam.amount = 10
	steam.lifetime = 2.4
	steam.direction = Vector3(0.0, 1.0, 0.0)
	steam.spread = 22.0
	steam.gravity = Vector3(0.0, 0.18, 0.0)
	steam.initial_velocity_min = 0.25
	steam.initial_velocity_max = 0.55
	steam.scale_amount_min = 0.22
	steam.scale_amount_max = 0.58
	steam.mesh = _dust_mesh
	parent.add_child(steam)


func _build_reflection_probes() -> void:
	if _is_low_perf:
		return
	var probe_positions: Array[Array] = [
		["Probe_F3", Vector3(0.0, Y3 + 1.6, 1.0), Vector3(8.0, 4.5, 22.0)],
		["Probe_Shaft", Vector3(0.0, Y2, -16.0), Vector3(10.0, 16.0, 19.0)],
		["Probe_Lobby", Vector3(0.0, Y0 + 1.8, -26.0), Vector3(11.0, 5.0, 15.0)],
	]
	for cfg: Array in probe_positions:
		var rp: ReflectionProbe = ReflectionProbe.new()
		rp.name = str(cfg[0])
		rp.position = cfg[1] as Vector3
		rp.size = cfg[2] as Vector3
		rp.intensity = 0.78
		rp.box_projection = true
		rp.interior = true
		rp.update_mode = ReflectionProbe.UPDATE_ONCE
		add_child(rp)


func _prepare_vfx_pools() -> void:
	_dust_mesh = QuadMesh.new()
	_dust_mesh.size = Vector2(0.45, 0.45)
	_dust_mat = StandardMaterial3D.new()
	_dust_mat.albedo_color = Color(0.68, 0.64, 0.58, 0.24)
	_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_dust_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_dust_mesh.material = _dust_mat

	for i: int in range(3):
		var d: CPUParticles3D = CPUParticles3D.new()
		d.name = "ConcreteDust_%d" % i
		d.emitting = false
		d.one_shot = true
		d.explosiveness = 0.88
		d.amount = 10
		d.lifetime = 0.75
		d.direction = Vector3(0.0, 1.0, 0.0)
		d.spread = 65.0
		d.gravity = Vector3(0.0, -1.6, 0.0)
		d.initial_velocity_min = 0.6
		d.initial_velocity_max = 1.9
		d.mesh = _dust_mesh
		add_child(d)
		_dust_pool.append(d)

	# Chispas eléctricas para el estallido de la luz fluorescente del Piso 3
	var spark_mesh: BoxMesh = BoxMesh.new()
	spark_mesh.size = Vector3(0.03, 0.14, 0.03)
	var spark_mat: StandardMaterial3D = StandardMaterial3D.new()
	spark_mat.albedo_color = Color(1.0, 0.92, 0.65, 1.0)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.85, 0.40, 1.0)
	spark_mat.emission_energy_multiplier = 6.0
	spark_mesh.material = spark_mat

	_spark_particles = CPUParticles3D.new()
	_spark_particles.name = "FluorescentSparks"
	_spark_particles.emitting = false
	_spark_particles.one_shot = true
	_spark_particles.explosiveness = 0.94
	_spark_particles.amount = 24 if not _is_low_perf else 12
	_spark_particles.lifetime = 0.95
	_spark_particles.direction = Vector3(0.0, -1.0, 0.0)
	_spark_particles.spread = 78.0
	_spark_particles.gravity = Vector3(0.0, -9.2, 0.0)
	_spark_particles.initial_velocity_min = 1.6
	_spark_particles.initial_velocity_max = 4.8
	_spark_particles.mesh = spark_mesh
	add_child(_spark_particles)


func _hook_combat_impacts() -> void:
	if _player is FighterBase:
		_connect_fighter_impacts(_player as FighterBase)
	if _enemies_container != null:
		for ch: Node in _enemies_container.get_children():
			if ch is FighterBase:
				_connect_fighter_impacts(ch as FighterBase)
		if not _enemies_container.child_entered_tree.is_connected(_on_enemy_entered):
			_enemies_container.child_entered_tree.connect(_on_enemy_entered)


func _on_enemy_entered(node: Node) -> void:
	if node is FighterBase:
		_connect_fighter_impacts(node as FighterBase)


func _connect_fighter_impacts(fighter: FighterBase) -> void:
	if fighter.combat_component == null:
		return
	if not fighter.combat_component.hit_received.is_connected(_on_any_fighter_hit):
		fighter.combat_component.hit_received.connect(_on_any_fighter_hit.bind(fighter))


func _on_any_fighter_hit(_attacker: Node3D, _atk: AttackData, hp_dmg: float, _st_dmg: float, was_blocked: bool, victim: FighterBase) -> void:
	if victim == null or not is_instance_valid(victim):
		return
	if not was_blocked and hp_dmg >= 6.0:
		_emit_dust_burst(victim.global_position + Vector3(0.0, 1.15, 0.0))
	# Al 2º impacto limpio en el pasillo superior (Piso 3), revienta la luz fluorescente del techo
	if not _light_shattered and not was_blocked and victim.global_position.y >= Y3 - 1.2:
		_f3_hit_counter += 1
		if _f3_hit_counter >= 2:
			shatter_top_corridor_light()


func _emit_dust_burst(pos: Vector3) -> void:
	if _dust_pool.is_empty():
		return
	var p: CPUParticles3D = _dust_pool[_dust_pool_idx]
	_dust_pool_idx = (_dust_pool_idx + 1) % _dust_pool.size()
	p.global_position = pos
	p.restart()
	p.emitting = true


func _add_static_box(parent: Node3D, node_name: String, pos: Vector3, box_size: Vector3, mat: Material, groups: Array[StringName], hp_bonus: float, st_bonus: float) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	for g: StringName in groups:
		body.add_to_group(g)
	if not groups.has(&"env_low_obstacle") and not groups.has(&"env_parkour_platform"):
		body.add_to_group(&"env_no_climb")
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


func _add_visual_box(parent: Node3D, pos: Vector3, box_size: Vector3, mat: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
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
		m.clearcoat_roughness = 0.34
	return m


func _make_hallway_parallax_mat(mode: int, col_a: Color, col_b: Color, uv_sc: float, parallax: float, rough: float, refl: float) -> Material:
	var sh: Shader = load("res://shaders/hallway_surface_parallax.gdshader") as Shader
	if sh == null:
		return _make_mat(col_a, rough, 0.04, refl * 0.3)
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"surface_mode", mode)
	var prefix: String = "hallway_wood" if mode == 0 else ("wainscot_wood" if mode == 2 else "tenement_plaster")
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % prefix) as Texture2D
	if alb != null and nrm != null and orm != null:
		sm.set_shader_parameter(&"albedo_tex", alb)
		sm.set_shader_parameter(&"normal_tex", nrm)
		sm.set_shader_parameter(&"orm_tex", orm)
		sm.set_shader_parameter(&"use_textures", true)
		sm.set_shader_parameter(&"normal_strength", 1.38 if mode != 1 else 1.25)
	sm.set_shader_parameter(&"base_color_a", col_a)
	sm.set_shader_parameter(&"base_color_b", col_b)
	sm.set_shader_parameter(&"uv_scale", uv_sc)
	sm.set_shader_parameter(&"parallax_strength", parallax * (0.55 if _is_low_perf else 1.0))
	sm.set_shader_parameter(&"base_roughness", rough)
	sm.set_shader_parameter(&"reflection_strength", refl)
	return sm


func _make_brick_mat() -> Material:
	var sh: Shader = load("res://shaders/wet_brick_wall.gdshader") as Shader
	if sh == null:
		return _make_mat(Color(0.24, 0.15, 0.13, 1.0), 0.84, 0.04, 0.05)
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	var alb: Texture2D = load("res://assets/textures/pbr/brick_albedo.jpg") as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/brick_normal.png") as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/brick_orm.png") as Texture2D
	if alb != null and nrm != null and orm != null:
		sm.set_shader_parameter(&"albedo_tex", alb)
		sm.set_shader_parameter(&"normal_tex", nrm)
		sm.set_shader_parameter(&"orm_tex", orm)
		sm.set_shader_parameter(&"use_textures", true)
		sm.set_shader_parameter(&"texture_scale", 0.70)
		sm.set_shader_parameter(&"normal_strength", 1.45)
	sm.set_shader_parameter(&"wall_tint", Color(0.74, 0.66, 0.62, 1.0))
	sm.set_shader_parameter(&"wetness", 0.24)
	sm.set_shader_parameter(&"parallax_depth", 0.022 if not _is_low_perf else 0.010)
	return sm


func _make_gritty_surface_mat(mode: int, base_col: Color, wear_col: Color, uv_sc: float, grime: float, wet: float, rough: float, met: float) -> Material:
	var sh: Shader = load("res://shaders/gritty_industrial_surface.gdshader") as Shader
	if sh == null:
		return _make_mat(base_col, rough, met, wet * 0.25)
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
