class_name HallwayAtmosphereBuilder
extends Node3D
## Construye el edificio completo de 3 pisos del Stage 2 ("Daredevil Fight"):
## - Piso 1 (y = 0.0): Pasillo estrecho icónico con 6 puertas interactivas (`env_door`) y habitaciones laterales.
## - Escalera 1 -> 2 (z = -17.0 a -24.5): Rampa colisionable suave (25.6°) + 18 escalones visuales sin tropiezos.
## - Piso 2 (y = 3.6): Corredor de apartamentos + sala central amplia con pilares y 4 puertas interactivas.
## - Escalera 2 -> 3 (z = -46.5 a -54.0): Subida industrial con iluminación cálida hacia el ático.
## - Piso 3 (y = 7.2): Ático / Arena del Jefe Adaptativo con 4 pilares (`env_wall`), 2 puertas y foco cenital dramático.
## Usa exactamente el mismo motor de combate, colisiones (`env_wall`, `env_door`, `env_low_obstacle`) y audio del proyecto.

@export var player_path: NodePath
@export var enemies_container_path: NodePath

const HALL_HALF_W: float = 1.78
const HALL_HEIGHT: float = 3.18
const FLOOR_STEP_Y: float = 3.60
const WALL_THICK: float = 0.24
const DOOR_W: float = 1.12
const DOOR_H: float = 2.30

var _player: Node3D = null
var _enemies_container: Node = null
var _flicker_lights: Array[OmniLight3D] = []
var _flicker_tube_mat: StandardMaterial3D = null
var _flicker_sound_played: bool = false
var _time: float = 0.0

var _dust_mesh: QuadMesh = null
var _dust_mat: StandardMaterial3D = null
var _dust_pool: Array[CPUParticles3D] = []
var _dust_pool_idx: int = 0
var _is_low_perf: bool = false


func _ready() -> void:
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	_player = get_node_or_null(player_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path)

	_prepare_dust_assets()
	_build_three_floor_tenement()
	_build_overhead_lighting_and_pipes()
	_build_building_props_and_radiators()
	_build_reflection_probes()
	_hook_combat_impacts()

	SoundManager.start_hallway_ambience(Vector3(0.0, 2.85, -3.0))


func _exit_tree() -> void:
	if SoundManager != null:
		SoundManager.stop_alley_ambience()


func _process(delta: float) -> void:
	_time += delta
	if not _flicker_lights.is_empty():
		var hum: float = sin(_time * 22.0) * 0.05
		var in_flicker: bool = fmod(_time, 4.9) > 4.74
		var dip: float = 0.0
		if in_flicker:
			dip = -1.75 * absf(sin(_time * 92.0))
			if not _flicker_sound_played:
				_flicker_sound_played = true
				SoundManager.trigger_neon_flicker_buzz(_flicker_lights[0].global_position)
		else:
			_flicker_sound_played = false
		for fl: OmniLight3D in _flicker_lights:
			if is_instance_valid(fl):
				fl.light_energy = maxf(0.45, 2.55 + hum + dip)
		if _flicker_tube_mat != null:
			_flicker_tube_mat.emission_energy_multiplier = maxf(0.8, 3.6 + dip * 1.4)


func _build_three_floor_tenement() -> void:
	var arch_root: Node3D = Node3D.new()
	arch_root.name = "HallwayArchitecture"
	add_child(arch_root)

	var doors_root: Node3D = Node3D.new()
	doors_root.name = "InteractiveDoors"
	add_child(doors_root)

	# Paleta icónica Daredevil S1E2 con texturas fotorealistas PBR 1024x1024, Parallax Occlusion y normales triplanares
	var floor_mat: Material = _make_hallway_parallax_mat(0, Color(0.76, 0.70, 0.62, 1.0), Color(0.52, 0.46, 0.40, 1.0), 0.58, 0.022, 0.44, 0.62)
	var concrete_mat: Material = _make_gritty_surface_mat(3, Color(0.68, 0.66, 0.63, 1.0), Color(0.24, 0.22, 0.19, 1.0), 0.34, 0.55, 0.20, 0.74, 0.04)
	var ceil_mat: Material = _make_hallway_parallax_mat(1, Color(0.42, 0.40, 0.34, 1.0), Color(0.28, 0.26, 0.22, 1.0), 0.42, 0.010, 0.90, 0.05)
	var upper_wall_mat: Material = _make_hallway_parallax_mat(1, Color(0.78, 0.74, 0.62, 1.0), Color(0.52, 0.49, 0.40, 1.0), 0.42, 0.018, 0.84, 0.08)
	var floor2_wall_mat: Material = _make_hallway_parallax_mat(1, Color(0.64, 0.72, 0.64, 1.0), Color(0.44, 0.50, 0.44, 1.0), 0.42, 0.018, 0.85, 0.08)
	var lower_wainscot_mat: Material = _make_hallway_parallax_mat(2, Color(0.76, 0.68, 0.60, 1.0), Color(0.48, 0.42, 0.36, 1.0), 0.66, 0.024, 0.54, 0.34)
	var room_wall_mat: Material = _make_hallway_parallax_mat(1, Color(0.52, 0.50, 0.44, 1.0), Color(0.36, 0.34, 0.30, 1.0), 0.42, 0.010, 0.88, 0.05)
	var brick_boss_mat: Material = _make_attic_brick_mat()
	var pillar_mat: Material = _make_gritty_surface_mat(3, Color(0.72, 0.69, 0.64, 1.0), Color(0.28, 0.25, 0.22, 1.0), 0.42, 0.62, 0.16, 0.78, 0.05)
	var rail_mat: Material = _make_gritty_surface_mat(2, Color(0.28, 0.30, 0.32, 1.0), Color(0.22, 0.11, 0.06, 1.0), 0.65, 0.58, 0.22, 0.44, 0.82)

	# =========================================================================
	# PISO 1 (y = 0.0, z = +14.5 .. -17.0): Pasillo clásico Daredevil + Pasaje de Sigilo Oeste conectado
	# =========================================================================
	var y1: float = 0.0
	_add_static_box(arch_root, "Floor1_Slab", Vector3(0.0, y1 - 0.25, -1.25), Vector3(13.6, 0.50, 32.5), floor_mat, [&"env_no_climb"], 0.0, 0.0)
	_add_static_box(arch_root, "Floor1_Ceiling", Vector3(0.0, y1 + HALL_HEIGHT + 0.18, -1.0), Vector3(13.6, 0.36, 32.0), ceil_mat, [&"env_no_climb"], 0.0, 0.0)

	var f1_left_doors: Array[float] = [3.5, -3.0, -9.5]
	var f1_right_doors: Array[float] = [0.5, -6.0, -12.5]
	_build_corridor_wall_with_doorways(arch_root, "F1_WestWall", -HALL_HALF_W, y1, HALL_HEIGHT, 14.5, -17.0, f1_left_doors, upper_wall_mat, lower_wainscot_mat)
	_build_corridor_wall_with_doorways(arch_root, "F1_EastWall", HALL_HALF_W, y1, HALL_HEIGHT, 14.5, -17.0, f1_right_doors, upper_wall_mat, lower_wainscot_mat)
	_add_static_box(arch_root, "F1_SouthWall", Vector3(0.0, y1 + HALL_HEIGHT * 0.5, 14.62), Vector3(HALL_HALF_W * 2.0 + 0.5, HALL_HEIGHT, WALL_THICK), upper_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)

	# Pasaje lateral de servicio conectado en el ala Oeste del Piso 1 (une las 3 puertas Oeste en un corredor de sigilo/flanqueo!)
	var stealth_f1_depth: float = 3.4
	var stealth_f1_far_x: float = -HALL_HALF_W - stealth_f1_depth
	var stealth_f1_mid_x: float = -HALL_HALF_W - stealth_f1_depth * 0.5
	_add_static_box(arch_root, "F1_StealthGallery_Back", Vector3(stealth_f1_far_x, y1 + HALL_HEIGHT * 0.5, -3.0), Vector3(WALL_THICK, HALL_HEIGHT, 17.4), room_wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(arch_root, "F1_StealthGallery_South", Vector3(stealth_f1_mid_x, y1 + HALL_HEIGHT * 0.5, 5.6), Vector3(stealth_f1_depth, HALL_HEIGHT, WALL_THICK), room_wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(arch_root, "F1_StealthGallery_North", Vector3(stealth_f1_mid_x, y1 + HALL_HEIGHT * 0.5, -11.6), Vector3(stealth_f1_depth, HALL_HEIGHT, WALL_THICK), room_wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	for slz: float in [3.2, -3.0, -9.2]:
		var gal_l: OmniLight3D = OmniLight3D.new()
		gal_l.position = Vector3(-HALL_HALF_W - 1.65, y1 + 2.55, slz)
		gal_l.light_color = Color(0.45, 0.68, 0.60, 1.0)
		gal_l.light_energy = 1.05
		gal_l.omni_range = 6.0
		gal_l.shadow_enabled = false
		arch_root.add_child(gal_l)

	for i: int in range(f1_left_doors.size()):
		var dz: float = f1_left_doors[i]
		_spawn_door(doors_root, "Door_F1_L%d" % (i + 1), Vector3(-HALL_HALF_W, y1, dz), 90.0, -1.0, i == 0)

	for j: int in range(f1_right_doors.size()):
		var dz: float = f1_right_doors[j]
		_build_side_room(arch_root, "F1_RightRoom_%d" % j, HALL_HALF_W, y1, dz, 1.0, room_wall_mat, HALL_HEIGHT)
		_spawn_door(doors_root, "Door_F1_R%d" % (j + 1), Vector3(HALL_HALF_W, y1, dz), -90.0, 1.0, j == 0)

	# =========================================================================
	# ESCALERA 1 -> 2 (z = -17.0 .. -24.5, y = 0.0 -> 3.60) + Mamparo superior sellado anti-parkour
	# =========================================================================
	var y2: float = FLOOR_STEP_Y
	_build_walkable_stairwell(arch_root, "Stairwell_1_to_2", -17.0, -24.5, y1, y2, HALL_HALF_W, concrete_mat, upper_wall_mat, ceil_mat, rail_mat)
	_add_static_box(arch_root, "Stair12_FrontSeal", Vector3(0.0, y2 + HALL_HEIGHT * 0.5, -17.0), Vector3(HALL_HALF_W * 2.0 + 0.6, HALL_HEIGHT + 0.5, WALL_THICK), upper_wall_mat, [&"env_wall", &"env_no_climb"], 10.0, 24.0)

	# =========================================================================
	# PISO 2 (y = 3.60, z = -24.5 .. -46.5): Corredor + Sala Central + Flanqueo Sigiloso Oeste
	# =========================================================================
	_add_static_box(arch_root, "Floor2_Slab", Vector3(0.0, y2 - 0.18, -35.725), Vector3(14.8, 0.36, 21.55), floor_mat, [&"env_no_climb"], 0.0, 0.0)
	_add_static_box(arch_root, "Floor2_Ceiling", Vector3(0.0, y2 + HALL_HEIGHT + 0.18, -35.5), Vector3(14.8, 0.36, 22.0), ceil_mat, [&"env_no_climb"], 0.0, 0.0)

	# Tramo Sur Piso 2 (z = -24.5 .. -31.5) con 2 puertas (Oeste conecta al Vestíbulo como ruta de flanqueo!)
	_build_corridor_wall_with_doorways(arch_root, "F2_SouthWestWall", -HALL_HALF_W, y2, HALL_HEIGHT, -24.5, -31.5, [-28.0], floor2_wall_mat, lower_wainscot_mat)
	_build_corridor_wall_with_doorways(arch_root, "F2_SouthEastWall", HALL_HALF_W, y2, HALL_HEIGHT, -24.5, -31.5, [-28.0], floor2_wall_mat, lower_wainscot_mat)
	# Cuarto Oeste Piso 2 abierto hacia el Vestíbulo (puerta de sigilo en Z = -31.5)
	_add_static_box(arch_root, "F2_StealthFlank_Back", Vector3(-HALL_HALF_W - 2.6, y2 + HALL_HEIGHT * 0.5, -28.8), Vector3(WALL_THICK, HALL_HEIGHT, 6.2), room_wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(arch_root, "F2_StealthFlank_South", Vector3(-HALL_HALF_W - 1.3, y2 + HALL_HEIGHT * 0.5, -25.8), Vector3(2.8, HALL_HEIGHT, WALL_THICK), room_wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_spawn_door(doors_root, "Door_F2_L1", Vector3(-HALL_HALF_W, y2, -28.0), 90.0, -1.0, true)
	_build_side_room(arch_root, "F2_RightRoom_0", HALL_HALF_W, y2, -28.0, 1.0, room_wall_mat, HALL_HEIGHT)
	_spawn_door(doors_root, "Door_F2_R1", Vector3(HALL_HALF_W, y2, -28.0), -90.0, 1.0, false)

	# Sala / Vestíbulo Amplio Central Piso 2 (z = -31.5 .. -39.5, ancho 6.8m -> x = ±3.4)
	var lounge_hw: float = 3.40
	var wing_w: float = lounge_hw - HALL_HALF_W
	var wing_cx: float = HALL_HALF_W + wing_w * 0.5
	_add_static_box(arch_root, "F2_Lounge_West", Vector3(-lounge_hw, y2 + HALL_HEIGHT * 0.5, -35.5), Vector3(WALL_THICK, HALL_HEIGHT, 8.2), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	_add_static_box(arch_root, "F2_Lounge_East", Vector3(lounge_hw, y2 + HALL_HEIGHT * 0.5, -35.5), Vector3(WALL_THICK, HALL_HEIGHT, 8.2), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 32.0)
	# Aleta SW abierta en arco para conectar el cuarto de flanqueo Oeste directamente al Vestíbulo
	_add_static_box(arch_root, "F2_Lounge_SW_Header", Vector3(-wing_cx, y2 + DOOR_H + (HALL_HEIGHT - DOOR_H) * 0.5, -31.5), Vector3(wing_w + 0.1, HALL_HEIGHT - DOOR_H, WALL_THICK), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 10.0, 24.0)
	_add_static_box(arch_root, "F2_Lounge_SE", Vector3(wing_cx, y2 + HALL_HEIGHT * 0.5, -31.5), Vector3(wing_w + 0.1, HALL_HEIGHT, WALL_THICK), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 30.0)
	_add_static_box(arch_root, "F2_Lounge_NW", Vector3(-wing_cx, y2 + HALL_HEIGHT * 0.5, -39.5), Vector3(wing_w + 0.1, HALL_HEIGHT, WALL_THICK), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 30.0)
	_add_static_box(arch_root, "F2_Lounge_NE", Vector3(wing_cx, y2 + HALL_HEIGHT * 0.5, -39.5), Vector3(wing_w + 0.1, HALL_HEIGHT, WALL_THICK), floor2_wall_mat, [&"env_wall", &"env_no_climb"], 12.0, 30.0)

	# 2 columnas estructurales en el vestíbulo para cobertura de sigilo y estampados contra pared
	_add_static_box(arch_root, "F2_Pillar_L", Vector3(-1.85, y2 + HALL_HEIGHT * 0.5, -35.5), Vector3(0.46, HALL_HEIGHT, 0.46), pillar_mat, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(arch_root, "F2_Pillar_R", Vector3(1.85, y2 + HALL_HEIGHT * 0.5, -35.5), Vector3(0.46, HALL_HEIGHT, 0.46), pillar_mat, [&"env_wall", &"env_no_climb"], 13.0, 34.0)

	# Tramo Norte Piso 2 (z = -39.5 .. -46.5) con 2 puertas rumbo a la Escalera 2->3
	_build_corridor_wall_with_doorways(arch_root, "F2_NorthWestWall", -HALL_HALF_W, y2, HALL_HEIGHT, -39.5, -46.5, [-42.8], floor2_wall_mat, lower_wainscot_mat)
	_build_corridor_wall_with_doorways(arch_root, "F2_NorthEastWall", HALL_HALF_W, y2, HALL_HEIGHT, -39.5, -46.5, [-42.8], floor2_wall_mat, lower_wainscot_mat)
	_build_side_room(arch_root, "F2_LeftRoom_1", -HALL_HALF_W, y2, -42.8, -1.0, room_wall_mat, HALL_HEIGHT)
	_spawn_door(doors_root, "Door_F2_L2", Vector3(-HALL_HALF_W, y2, -42.8), 90.0, -1.0, false)
	_build_side_room(arch_root, "F2_RightRoom_1", HALL_HALF_W, y2, -42.8, 1.0, room_wall_mat, HALL_HEIGHT)
	_spawn_door(doors_root, "Door_F2_R2", Vector3(HALL_HALF_W, y2, -42.8), -90.0, 1.0, false)

	# =========================================================================
	# ESCALERA 2 -> 3 (z = -46.5 .. -54.0, y = 3.60 -> 7.20) + Mamparo superior sellado anti-parkour
	# =========================================================================
	var y3: float = FLOOR_STEP_Y * 2.0
	_build_walkable_stairwell(arch_root, "Stairwell_2_to_3", -46.5, -54.0, y2, y3, HALL_HALF_W, concrete_mat, brick_boss_mat, ceil_mat, rail_mat)
	_add_static_box(arch_root, "Stair23_FrontSeal", Vector3(0.0, y3 + HALL_HEIGHT * 0.5, -46.5), Vector3(HALL_HALF_W * 2.0 + 0.6, HALL_HEIGHT + 0.6, WALL_THICK), brick_boss_mat, [&"env_wall", &"env_no_climb"], 10.0, 24.0)

	# =========================================================================
	# PISO 3 (y = 7.20, z = -54.0 .. -70.5): ÁTICO INDUSTRIAL — ARENA DEL JEFE (100% sellado hasta techo)
	# =========================================================================
	var boss_hw: float = 4.80
	var boss_h: float = 4.00
	_add_static_box(arch_root, "Floor3_Slab", Vector3(0.0, y3 - 0.18, -62.475), Vector3(17.8, 0.36, 16.55), concrete_mat, [&"env_no_climb"], 0.0, 0.0)
	_add_static_box(arch_root, "Floor3_Ceiling", Vector3(0.0, y3 + boss_h + 0.18, -62.25), Vector3(17.8, 0.36, 17.0), ceil_mat, [&"env_no_climb"], 0.0, 0.0)

	# Paredes Sur del Ático flanqueando la desembocadura de las escaleras (z = -54.0)
	var b_wing_w: float = boss_hw - HALL_HALF_W
	var b_wing_cx: float = HALL_HALF_W + b_wing_w * 0.5
	_add_static_box(arch_root, "F3_SouthWest", Vector3(-b_wing_cx, y3 + boss_h * 0.5, -54.0), Vector3(b_wing_w + 0.12, boss_h, WALL_THICK), brick_boss_mat, [&"env_wall", &"env_no_climb"], 13.0, 34.0)
	_add_static_box(arch_root, "F3_SouthEast", Vector3(b_wing_cx, y3 + boss_h * 0.5, -54.0), Vector3(b_wing_w + 0.12, boss_h, WALL_THICK), brick_boss_mat, [&"env_wall", &"env_no_climb"], 13.0, 34.0)

	# Paredes laterales del Ático con 2 puertas físicas (`z = -60.5`) — cuartos cerrados a altura completa `boss_h`!
	_build_corridor_wall_with_doorways(arch_root, "F3_WestWall", -boss_hw, y3, boss_h, -54.0, -70.5, [-60.5], brick_boss_mat, lower_wainscot_mat)
	_build_corridor_wall_with_doorways(arch_root, "F3_EastWall", boss_hw, y3, boss_h, -54.0, -70.5, [-60.5], brick_boss_mat, lower_wainscot_mat)
	_build_side_room(arch_root, "F3_LeftRoom", -boss_hw, y3, -60.5, -1.0, room_wall_mat, boss_h)
	_spawn_door(doors_root, "Door_F3_L1", Vector3(-boss_hw, y3, -60.5), 90.0, -1.0, false)
	_build_side_room(arch_root, "F3_RightRoom", boss_hw, y3, -60.5, 1.0, room_wall_mat, boss_h)
	_spawn_door(doors_root, "Door_F3_R1", Vector3(boss_hw, y3, -60.5), -90.0, 1.0, false)

	# Pared Norte de cierre detrás del trono/foco del Jefe (`z = -70.5`)
	_add_static_box(arch_root, "F3_NorthWall", Vector3(0.0, y3 + boss_h * 0.5, -70.62), Vector3(boss_hw * 2.0 + 0.5, boss_h, WALL_THICK), brick_boss_mat, [&"env_wall", &"env_no_climb"], 14.0, 36.0)

	# 4 pilares de concreto en la Arena del Jefe para combates tácticos y contraataques contra columna
	for px: float in [-2.85, 2.85]:
		for pz: float in [-58.5, -66.0]:
			_add_static_box(
				arch_root,
				"F3_Pillar_%d_%d" % [int(px * 10), int(absf(pz))],
				Vector3(px, y3 + boss_h * 0.5, pz),
				Vector3(0.56, boss_h, 0.56),
				pillar_mat,
				[&"env_wall"],
				14.0,
				36.0
			)


## Escalera 100% caminable sin trabas: rampa colisionable suave de 25.6° alineada al milímetro
## con los pisos inferior y superior + 18 escalones puramente visuales + pasamanos metálicos.
func _build_walkable_stairwell(
	parent: Node3D,
	stair_name: String,
	z_start: float,
	z_end: float,
	y_start: float,
	y_end: float,
	half_w: float,
	step_mat: Material,
	wall_mat: Material,
	ceil_mat: Material,
	rail_mat: Material
) -> void:
	var stair_root: Node3D = Node3D.new()
	stair_root.name = stair_name
	parent.add_child(stair_root)

	# Enlace de navegación multi-piso para que los NPCs suban y bajen escaleras sin quedarse trabados
	var stair_link: Node3D = Node3D.new()
	stair_link.name = stair_name + "_NavLink"
	var z_step_dir: float = signf(z_end - z_start)
	stair_link.set_meta(&"stair_bottom_local", Vector3(0.0, y_start, z_start - z_step_dir * 1.0))
	stair_link.set_meta(&"stair_mid_local", Vector3(0.0, (y_start + y_end) * 0.5, (z_start + z_end) * 0.5))
	stair_link.set_meta(&"stair_top_local", Vector3(0.0, y_end, z_end + z_step_dir * 1.0))
	stair_link.add_to_group(&"env_stair_flight")
	stair_root.add_child(stair_link)

	var run: float = absf(z_end - z_start)
	var rise: float = y_end - y_start
	var angle: float = atan2(rise, run)
	var ramp_len: float = sqrt(run * run + rise * rise)
	var ramp_thick: float = 0.36
	var mid_z: float = (z_start + z_end) * 0.5
	var mid_y: float = (y_start + y_end) * 0.5

	# Rampa colisionable invisible: rotación +angle alrededor de X eleva -Z hacia +Y
	var ramp_body: StaticBody3D = StaticBody3D.new()
	ramp_body.name = stair_name + "_SmoothRamp"
	ramp_body.collision_layer = 1
	ramp_body.collision_mask = 0
	ramp_body.position = Vector3(
		0.0,
		mid_y - (ramp_thick * 0.5) * cos(angle),
		mid_z - (ramp_thick * 0.5) * sin(angle)
	)
	ramp_body.rotation = Vector3(angle, 0.0, 0.0)
	stair_root.add_child(ramp_body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(half_w * 2.0 + 0.1, ramp_thick, ramp_len)
	col.shape = sh
	ramp_body.add_child(col)

	# Chaflán superior exacto sin escalón: une la rampa en (z_end + 0.45) con la losa plana en (z_end - 0.45)
	var half_span: float = 0.45
	var b_y1: float = y_end - half_span * tan(angle)
	var b_run: float = half_span * 2.0
	var b_rise: float = y_end - b_y1
	var bevel_ang: float = atan2(b_rise, b_run)
	var bevel_len: float = sqrt(b_run * b_run + b_rise * b_rise) + 0.04
	var b_mid_z: float = z_end
	var b_mid_y: float = (b_y1 + y_end) * 0.5
	var bevel_body: StaticBody3D = StaticBody3D.new()
	bevel_body.name = stair_name + "_TopBevel"
	bevel_body.collision_layer = 1
	bevel_body.collision_mask = 0
	bevel_body.position = Vector3(0.0, b_mid_y - 0.14 * cos(bevel_ang), b_mid_z - 0.14 * sin(bevel_ang))
	bevel_body.rotation = Vector3(bevel_ang, 0.0, 0.0)
	stair_root.add_child(bevel_body)
	var b_col: CollisionShape3D = CollisionShape3D.new()
	var b_sh: BoxShape3D = BoxShape3D.new()
	b_sh.size = Vector3(half_w * 2.0 + 0.06, 0.28, bevel_len)
	b_col.shape = b_sh
	bevel_body.add_child(b_col)
	var b_mi: MeshInstance3D = MeshInstance3D.new()
	var b_bm: BoxMesh = BoxMesh.new()
	b_bm.size = Vector3(half_w * 2.0, 0.28, bevel_len)
	b_bm.material = step_mat
	b_mi.mesh = b_bm
	bevel_body.add_child(b_mi)

	# Losa base visual debajo de los escalones para solidez arquitectónica
	var base_mi: MeshInstance3D = MeshInstance3D.new()
	var base_bm: BoxMesh = BoxMesh.new()
	base_bm.size = Vector3(half_w * 2.0, ramp_thick, ramp_len)
	base_bm.material = step_mat
	base_mi.mesh = base_bm
	ramp_body.add_child(base_mi)

	# 18 escalones con colisión física individual en Capa 128 (`env_stair_step`) para Foot-IK escalón por escalón
	var step_count: int = 18
	var step_dz: float = run / float(step_count)
	var step_dy: float = rise / float(step_count)
	for s: int in range(step_count):
		var sz: float = z_start - (float(s) + 0.5) * step_dz
		var sy: float = y_start + (float(s) + 0.5) * step_dy
		var step_size: Vector3 = Vector3(half_w * 2.0 - 0.08, step_dy + 0.04, step_dz + 0.04)

		var step_body: StaticBody3D = StaticBody3D.new()
		step_body.name = "%s_Step_%02d" % [stair_name, s]
		step_body.position = Vector3(0.0, sy, sz)
		step_body.collision_layer = 128
		step_body.collision_mask = 0
		step_body.add_to_group(&"env_stair_step")
		stair_root.add_child(step_body)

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

	# Pasamanos metálicos inclinados a ambos lados de la escalera
	for side_sign: float in [-1.0, 1.0]:
		var rail_mi: MeshInstance3D = MeshInstance3D.new()
		var rm: BoxMesh = BoxMesh.new()
		rm.size = Vector3(0.06, 0.06, ramp_len)
		rm.material = rail_mat
		rail_mi.mesh = rm
		rail_mi.position = Vector3(side_sign * (half_w - 0.14), mid_y + 0.96, mid_z)
		rail_mi.rotation = Vector3(angle, 0.0, 0.0)
		stair_root.add_child(rail_mi)

	# Paredes laterales cerradas del cubo de escaleras (colisionables para wall slams!)
	var total_h: float = rise + HALL_HEIGHT + 0.5
	var wall_cy: float = y_start + total_h * 0.5
	_add_static_box(stair_root, stair_name + "_WestWall", Vector3(-half_w, wall_cy, mid_z), Vector3(WALL_THICK, total_h, run + 0.2), wall_mat, [&"env_wall"], 12.0, 32.0)
	_add_static_box(stair_root, stair_name + "_EastWall", Vector3(half_w, wall_cy, mid_z), Vector3(WALL_THICK, total_h, run + 0.2), wall_mat, [&"env_wall"], 12.0, 32.0)
	# Techo alto sobre toda la caja de escaleras (holgura total para cámara y saltos)
	_add_static_box(stair_root, stair_name + "_Ceiling", Vector3(0.0, y_end + HALL_HEIGHT + 0.22, mid_z), Vector3(half_w * 2.0 + 0.6, 0.36, run + 0.3), ceil_mat, [], 0.0, 0.0)


func _build_corridor_wall_with_doorways(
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
			_add_two_tone_wall_segment(parent, "%s_Seg_%d" % [prefix, seg_idx], wall_x, base_y, wall_h, cursor_z, door_south, upper_mat, lower_mat)
			seg_idx += 1
		var header_h: float = wall_h - DOOR_H
		_add_static_box(
			parent,
			"%s_Header_%d" % [prefix, seg_idx],
			Vector3(wall_x, base_y + DOOR_H + header_h * 0.5, dz),
			Vector3(WALL_THICK, header_h, DOOR_W + 0.04),
			upper_mat,
			[&"env_wall"],
			10.0,
			24.0
		)
		cursor_z = door_north

	if cursor_z - z_end > 0.08:
		_add_two_tone_wall_segment(parent, "%s_Seg_End" % prefix, wall_x, base_y, wall_h, cursor_z, z_end, upper_mat, lower_mat)


func _add_two_tone_wall_segment(
	parent: Node3D,
	seg_name: String,
	wall_x: float,
	base_y: float,
	wall_h: float,
	z_max: float,
	z_min: float,
	upper_mat: Material,
	lower_mat: Material
) -> void:
	var length_z: float = absf(z_max - z_min)
	var center_z: float = (z_max + z_min) * 0.5
	var body: StaticBody3D = _add_static_box(
		parent,
		seg_name,
		Vector3(wall_x, base_y + wall_h * 0.5, center_z),
		Vector3(WALL_THICK, wall_h, length_z),
		upper_mat,
		[&"env_wall"],
		12.0,
		32.0
	)
	var trim: MeshInstance3D = MeshInstance3D.new()
	var tm: BoxMesh = BoxMesh.new()
	tm.size = Vector3(WALL_THICK + 0.025, 1.08, length_z)
	tm.material = lower_mat
	trim.mesh = tm
	trim.position = Vector3(0.0, -wall_h * 0.5 + 0.54, 0.0)
	body.add_child(trim)


func _build_side_room(
	parent: Node3D,
	room_name: String,
	wall_x: float,
	base_y: float,
	center_z: float,
	out_sign: float,
	wall_mat: Material,
	room_h: float = HALL_HEIGHT
) -> void:
	var depth: float = 3.4
	var width_z: float = 3.8
	var far_x: float = wall_x + out_sign * depth
	var mid_x: float = wall_x + out_sign * (depth * 0.5)

	_add_static_box(parent, room_name + "_Back", Vector3(far_x, base_y + room_h * 0.5, center_z), Vector3(WALL_THICK, room_h, width_z + 0.2), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_South", Vector3(mid_x, base_y + room_h * 0.5, center_z + width_z * 0.5), Vector3(depth, room_h, WALL_THICK), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)
	_add_static_box(parent, room_name + "_North", Vector3(mid_x, base_y + room_h * 0.5, center_z - width_z * 0.5), Vector3(depth, room_h, WALL_THICK), wall_mat, [&"env_wall", &"env_no_climb"], 11.0, 28.0)

	var room_light: OmniLight3D = OmniLight3D.new()
	room_light.name = room_name + "_Light"
	room_light.position = Vector3(wall_x + out_sign * 1.65, base_y + 2.55, center_z)
	room_light.light_color = Color(0.95, 0.72, 0.36, 1.0) if out_sign > 0.0 else Color(0.55, 0.72, 0.62, 1.0)
	room_light.light_energy = 1.4
	room_light.omni_range = 6.2
	room_light.shadow_enabled = false
	if _is_low_perf:
		room_light.distance_fade_enabled = true
		room_light.distance_fade_begin = 9.0
		room_light.distance_fade_length = 4.0
	parent.add_child(room_light)


func _spawn_door(
	parent: Node3D,
	door_name: String,
	pos: Vector3,
	yaw_deg: float,
	swing_sign: float,
	starts_open: bool
) -> InteractiveDoor:
	var door: InteractiveDoor = InteractiveDoor.new()
	door.name = door_name
	door.door_width = DOOR_W - 0.06
	door.door_height = DOOR_H - 0.04
	door.swing_sign = swing_sign
	door.starts_open = starts_open
	door.door_color = Color(0.26, 0.17, 0.11, 1.0)
	door.frame_color = Color(0.12, 0.09, 0.07, 1.0)
	door.position = pos
	door.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(door)
	return door


func _build_overhead_lighting_and_pipes() -> void:
	var lights_root: Node3D = Node3D.new()
	lights_root.name = "HallwayLights"
	add_child(lights_root)

	var metal_mat: StandardMaterial3D = _make_mat(Color(0.12, 0.13, 0.13, 1.0), 0.42, 0.78, 0.1)
	var amber_bulb: StandardMaterial3D = StandardMaterial3D.new()
	amber_bulb.albedo_color = Color(1.0, 0.90, 0.65, 1.0)
	amber_bulb.emission_enabled = true
	amber_bulb.emission = Color(1.0, 0.78, 0.36, 1.0)
	amber_bulb.emission_energy_multiplier = 4.2

	var boss_bulb: StandardMaterial3D = StandardMaterial3D.new()
	boss_bulb.albedo_color = Color(1.0, 0.86, 0.76, 1.0)
	boss_bulb.emission_enabled = true
	boss_bulb.emission = Color(1.0, 0.44, 0.24, 1.0)
	boss_bulb.emission_energy_multiplier = 4.8

	_flicker_tube_mat = StandardMaterial3D.new()
	_flicker_tube_mat.albedo_color = Color(0.92, 1.0, 0.78, 1.0)
	_flicker_tube_mat.emission_enabled = true
	_flicker_tube_mat.emission = Color(0.84, 0.95, 0.56, 1.0)
	_flicker_tube_mat.emission_energy_multiplier = 3.6

	# Tuberías industriales en techos de Piso 1 y Piso 2
	for px: float in [-1.35, -1.18, 1.32]:
		_add_ceiling_pipe(lights_root, Vector3(px, HALL_HEIGHT - 0.14, -3.0), 27.0, metal_mat)
		_add_ceiling_pipe(lights_root, Vector3(px, FLOOR_STEP_Y + HALL_HEIGHT - 0.14, -35.5), 21.0, metal_mat)

	var y2: float = FLOOR_STEP_Y
	var y3: float = FLOOR_STEP_Y * 2.0

	# Lámparas en los 3 pisos + escaleras creando pozos dramáticos de luz y sombras nítidas por proximidad
	var lamp_configs: Array[Dictionary] = [
		# Piso 1
		{"pos": Vector3(0.0, HALL_HEIGHT, 7.2), "color": Color(1.0, 0.76, 0.38, 1.0), "energy": 2.4, "range": 8.4, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, HALL_HEIGHT, 1.6), "color": Color(1.0, 0.78, 0.40, 1.0), "energy": 3.1, "range": 8.6, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, HALL_HEIGHT, -3.0), "color": Color(0.86, 0.96, 0.58, 1.0), "energy": 2.55, "range": 8.4, "flicker": true, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, HALL_HEIGHT, -9.2), "color": Color(1.0, 0.72, 0.34, 1.0), "energy": 2.8, "range": 8.6, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, HALL_HEIGHT, -15.0), "color": Color(1.0, 0.80, 0.42, 1.0), "energy": 2.7, "range": 8.8, "flicker": false, "shadow": true, "boss": false},
		# Escalera 1 -> 2
		{"pos": Vector3(0.0, y2 + HALL_HEIGHT - 0.2, -20.8), "color": Color(1.0, 0.72, 0.32, 1.0), "energy": 3.2, "range": 10.5, "flicker": false, "shadow": true, "boss": false},
		# Piso 2
		{"pos": Vector3(0.0, y2 + HALL_HEIGHT, -27.5), "color": Color(1.0, 0.78, 0.42, 1.0), "energy": 2.8, "range": 8.8, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, y2 + HALL_HEIGHT, -35.5), "color": Color(0.88, 0.96, 0.62, 1.0), "energy": 3.4, "range": 11.0, "flicker": true, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, y2 + HALL_HEIGHT, -43.0), "color": Color(1.0, 0.74, 0.36, 1.0), "energy": 2.8, "range": 8.8, "flicker": false, "shadow": true, "boss": false},
		# Escalera 2 -> 3 (resplandor cálido-rojizo anunciando el ático del Jefe)
		{"pos": Vector3(0.0, y3 + HALL_HEIGHT - 0.2, -50.2), "color": Color(1.0, 0.56, 0.28, 1.0), "energy": 3.4, "range": 10.5, "flicker": false, "shadow": false, "boss": true},
		# Piso 3 — Arena del Jefe
		{"pos": Vector3(0.0, y3 + 4.0, -57.5), "color": Color(1.0, 0.76, 0.46, 1.0), "energy": 3.2, "range": 11.5, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(0.0, y3 + 4.0, -64.5), "color": Color(1.0, 0.84, 0.62, 1.0), "energy": 4.4, "range": 14.0, "flicker": false, "shadow": true, "boss": false},
		{"pos": Vector3(-3.6, y3 + 3.6, -68.0), "color": Color(0.98, 0.32, 0.22, 1.0), "energy": 2.6, "range": 10.0, "flicker": false, "shadow": false, "boss": true},
		{"pos": Vector3(3.6, y3 + 3.6, -68.0), "color": Color(0.98, 0.32, 0.22, 1.0), "energy": 2.6, "range": 10.0, "flicker": false, "shadow": false, "boss": true},
	]

	for i: int in range(lamp_configs.size()):
		var cfg: Dictionary = lamp_configs[i]
		var lpos: Vector3 = cfg["pos"] as Vector3
		var is_flicker: bool = bool(cfg["flicker"])
		var is_boss_lamp: bool = bool(cfg["boss"])

		var housing: MeshInstance3D = MeshInstance3D.new()
		var hm: BoxMesh = BoxMesh.new()
		hm.size = Vector3(0.24, 0.08, 0.88 if is_flicker else 0.44)
		hm.material = metal_mat
		housing.mesh = hm
		housing.position = lpos + Vector3(0.0, -0.05, 0.0)
		housing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lights_root.add_child(housing)

		var tube: MeshInstance3D = MeshInstance3D.new()
		var tm: BoxMesh = BoxMesh.new()
		tm.size = Vector3(0.14, 0.05, 0.78 if is_flicker else 0.32)
		if is_flicker:
			tm.material = _flicker_tube_mat
		elif is_boss_lamp:
			tm.material = boss_bulb
		else:
			tm.material = amber_bulb
		tube.mesh = tm
		tube.position = lpos + Vector3(0.0, -0.11, 0.0)
		tube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lights_root.add_child(tube)

		var omni: OmniLight3D = OmniLight3D.new()
		omni.name = "BuildingLight_%d" % i
		omni.position = lpos + Vector3(0.0, -0.34, 0.0)
		omni.light_color = cfg["color"] as Color
		omni.light_energy = float(cfg["energy"])
		omni.omni_range = float(cfg["range"])
		omni.omni_attenuation = 1.42
		omni.light_volumetric_fog_energy = 3.0 # halo de polvo alrededor de cada lámpara
		omni.shadow_enabled = bool(cfg["shadow"])
		omni.shadow_bias = 0.032
		omni.shadow_normal_bias = 0.42
		omni.shadow_blur = 1.8
		omni.shadow_opacity = 0.94
		# Atenuación por distancia de sombras: solo las 2-3 lámparas cercanas al jugador renderizan shadow maps a la vez
		omni.distance_fade_enabled = true
		omni.distance_fade_begin = 15.0 if _is_low_perf else 24.0
		omni.distance_fade_shadow = 10.5 if _is_low_perf else 16.5
		omni.distance_fade_length = 6.0
		lights_root.add_child(omni)

		if is_flicker:
			_flicker_lights.append(omni)


func _add_ceiling_pipe(parent: Node3D, pos: Vector3, length_z: float, mat: Material) -> void:
	var pipe: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 0.045
	cyl.bottom_radius = 0.045
	cyl.height = length_z
	cyl.material = mat
	pipe.mesh = cyl
	pipe.position = pos
	pipe.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	parent.add_child(pipe)


func _build_building_props_and_radiators() -> void:
	var props_root: Node3D = Node3D.new()
	props_root.name = "HallwayDetailProps"
	add_child(props_root)

	var iron_mat: Material = _make_gritty_surface_mat(2, Color(0.32, 0.34, 0.32, 1.0), Color(0.24, 0.12, 0.06, 1.0), 0.72, 0.65, 0.22, 0.48, 0.76)
	var brass_mat: StandardMaterial3D = _make_mat(Color(0.56, 0.42, 0.20, 1.0), 0.36, 0.85, 0.0)
	var wood_crate_mat: Material = _make_gritty_surface_mat(1, Color(0.76, 0.66, 0.56, 1.0), Color(0.18, 0.12, 0.08, 1.0), 0.68, 0.56, 0.14, 0.78, 0.04)
	var frame_iron_mat: Material = _make_gritty_surface_mat(2, Color(0.24, 0.26, 0.28, 1.0), Color(0.20, 0.10, 0.055, 1.0), 0.72, 0.62, 0.18, 0.54, 0.78)
	var y2: float = FLOOR_STEP_Y
	var y3: float = FLOOR_STEP_Y * 2.0

	# Radiadores viejos de hierro fundido con aletas reales, válvula de latón y fugas de vapor (`env_low_obstacle`)
	var rad_positions: Array[Vector3] = [
		Vector3(-1.46, 0.36, 6.2),
		Vector3(1.46, 0.36, -2.8),
		Vector3(-1.46, 0.36, -6.2),
		Vector3(1.46, 0.36, -9.4),
		Vector3(-1.46, y2 + 0.36, -25.8),
		Vector3(1.46, y2 + 0.36, -40.8),
	]
	for idx: int in range(rad_positions.size()):
		var r_pos: Vector3 = rad_positions[idx]
		var r_body: StaticBody3D = _add_detailed_radiator(props_root, "CastIronRadiator_%d" % idx, r_pos, iron_mat, brass_mat)
		if idx in [1, 3, 5]:
			_spawn_ambient_steam_vent(props_root, "RadiatorSteam_%d" % idx, r_pos + Vector3(0.0, 0.40, 0.42), Color(0.62, 0.56, 0.42, 0.12), 1.2)
		if r_body != null:
			pass

	# Mesas y cajas reforzadas con madera gastada y cantoneras de hierro (`env_low_obstacle`) + cobertura de sigilo
	_add_detailed_crate(props_root, "F1_EntryStealthCover", Vector3(0.72, 0.44, 7.6), Vector3(1.15, 0.88, 0.95), wood_crate_mat, frame_iron_mat, 6.0, 20.0)
	_add_detailed_table(props_root, "RoomTable_F1_R1", Vector3(3.4, 0.42, 0.8), Vector3(1.1, 0.84, 1.4), wood_crate_mat, frame_iron_mat)
	_add_detailed_crate(props_root, "RoomCrate_F1_L1", Vector3(-3.6, 0.40, 3.8), Vector3(0.95, 0.80, 0.95), wood_crate_mat, frame_iron_mat, 6.0, 20.0)
	_add_detailed_crate(props_root, "RoomCrate_F1_GalleryMid", Vector3(-3.8, 0.42, -5.8), Vector3(1.05, 0.84, 1.15), wood_crate_mat, frame_iron_mat, 6.0, 20.0)
	_add_detailed_crate(props_root, "LoungeCrate_F2_W", Vector3(-2.75, y2 + 0.42, -33.2), Vector3(0.95, 0.84, 1.35), wood_crate_mat, frame_iron_mat, 7.0, 22.0)
	_add_detailed_crate(props_root, "LoungeCrate_F2_E", Vector3(2.75, y2 + 0.42, -37.8), Vector3(0.95, 0.84, 1.35), wood_crate_mat, frame_iron_mat, 7.0, 22.0)
	_add_detailed_crate(props_root, "BossLoftCrate_W", Vector3(-3.95, y3 + 0.46, -68.4), Vector3(1.2, 0.92, 1.4), wood_crate_mat, frame_iron_mat, 8.0, 24.0)
	_add_detailed_crate(props_root, "BossLoftCrate_E", Vector3(3.95, y3 + 0.46, -68.4), Vector3(1.2, 0.92, 1.4), wood_crate_mat, frame_iron_mat, 8.0, 24.0)

	# Bancos suaves de neblina/humo denso flotando en pasillos y ático del jefe (atmósfera sofocante)
	_spawn_ambient_steam_vent(props_root, "HallHaze_F1", Vector3(0.0, 0.45, -7.5), Color(0.45, 0.38, 0.25, 0.085), 3.6)
	_spawn_ambient_steam_vent(props_root, "HallHaze_F2", Vector3(0.0, y2 + 0.55, -35.5), Color(0.40, 0.38, 0.26, 0.09), 4.2)
	_spawn_ambient_steam_vent(props_root, "HallHaze_F3", Vector3(0.0, y3 + 0.65, -63.0), Color(0.50, 0.28, 0.20, 0.11), 4.8)


func _add_detailed_radiator(parent: Node3D, node_name: String, pos: Vector3, iron_mat: Material, brass_mat: Material) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"env_low_obstacle")
	body.set_meta(&"env_damage_bonus", 8.0)
	body.set_meta(&"env_structure_bonus", 24.0)
	parent.add_child(body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = Vector3(0.28, 0.72, 1.05)
	col.shape = sh
	body.add_child(col)

	# 9 aletas verticales de hierro fundido + colectores superior/inferior + válvula de vapor
	var fin_count: int = 9
	for f: int in range(fin_count):
		var z_off: float = lerpf(-0.44, 0.44, float(f) / float(fin_count - 1))
		var fin: MeshInstance3D = MeshInstance3D.new()
		var fm: BoxMesh = BoxMesh.new()
		fm.size = Vector3(0.24, 0.64, 0.048)
		fm.material = iron_mat
		fin.mesh = fm
		fin.position = Vector3(0.0, 0.02, z_off)
		body.add_child(fin)

	for my: float in [-0.24, 0.24]:
		var pipe: MeshInstance3D = MeshInstance3D.new()
		var pm: CylinderMesh = CylinderMesh.new()
		pm.top_radius = 0.042
		pm.bottom_radius = 0.042
		pm.height = 0.98
		pm.radial_segments = 10
		pm.material = iron_mat
		pipe.mesh = pm
		pipe.position = Vector3(0.0, my, 0.0)
		pipe.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		body.add_child(pipe)

	var valve: MeshInstance3D = MeshInstance3D.new()
	var vm: CylinderMesh = CylinderMesh.new()
	vm.top_radius = 0.055
	vm.bottom_radius = 0.055
	vm.height = 0.022
	vm.radial_segments = 10
	vm.material = brass_mat
	valve.mesh = vm
	valve.position = Vector3(0.0, 0.36, 0.46)
	body.add_child(valve)
	return body


func _add_detailed_crate(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, wood_mat: Material, iron_mat: Material, hp_b: float, st_b: float) -> StaticBody3D:
	var body: StaticBody3D = _add_static_box(parent, node_name, pos, sz, wood_mat, [&"env_low_obstacle"], hp_b, st_b)
	# Refuerzos metálicos en tapa, base y esquinas (lectura 3D real de caja de carga)
	for by: float in [-sz.y * 0.46, sz.y * 0.46]:
		var rim: MeshInstance3D = MeshInstance3D.new()
		var rm: BoxMesh = BoxMesh.new()
		rm.size = Vector3(sz.x + 0.03, 0.06, sz.z + 0.03)
		rm.material = iron_mat
		rim.mesh = rm
		rim.position = Vector3(0.0, by, 0.0)
		body.add_child(rim)
	for sx: float in [-1.0, 1.0]:
		for sz_s: float in [-1.0, 1.0]:
			var post: MeshInstance3D = MeshInstance3D.new()
			var pm: BoxMesh = BoxMesh.new()
			pm.size = Vector3(0.07, sz.y + 0.02, 0.07)
			pm.material = iron_mat
			post.mesh = pm
			post.position = Vector3(sx * (sz.x * 0.48), 0.0, sz_s * (sz.z * 0.48))
			body.add_child(post)
	return body


func _add_detailed_table(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, wood_mat: Material, iron_mat: Material) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group(&"env_low_obstacle")
	body.set_meta(&"env_damage_bonus", 6.0)
	body.set_meta(&"env_structure_bonus", 20.0)
	parent.add_child(body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sh: BoxShape3D = BoxShape3D.new()
	sh.size = sz
	col.shape = sh
	body.add_child(col)

	var top_mi: MeshInstance3D = MeshInstance3D.new()
	var tm: BoxMesh = BoxMesh.new()
	tm.size = Vector3(sz.x, 0.08, sz.z)
	tm.material = wood_mat
	top_mi.mesh = tm
	top_mi.position = Vector3(0.0, sz.y * 0.5 - 0.04, 0.0)
	body.add_child(top_mi)

	for lx: float in [-sz.x * 0.44, sz.x * 0.44]:
		for lz: float in [-sz.z * 0.44, sz.z * 0.44]:
			var leg: MeshInstance3D = MeshInstance3D.new()
			var lm: BoxMesh = BoxMesh.new()
			lm.size = Vector3(0.07, sz.y - 0.06, 0.07)
			lm.material = iron_mat
			leg.mesh = lm
			leg.position = Vector3(lx, -0.03, lz)
			body.add_child(leg)
	return body


func _spawn_ambient_steam_vent(parent: Node3D, node_name: String, pos: Vector3, col: Color, spread_m: float) -> void:
	var sh: Shader = load("res://shaders/atmosphere_fog_wisps.gdshader") as Shader
	if sh == null:
		return
	var gp: GPUParticles3D = GPUParticles3D.new()
	gp.name = node_name
	gp.amount = 6 if _is_low_perf else 14
	gp.lifetime = 4.6
	gp.preprocess = 3.0
	gp.position = pos
	gp.visibility_aabb = AABB(Vector3(-spread_m - 2.0, -1.0, -spread_m - 2.0), Vector3(spread_m * 2.0 + 4.0, 6.0, spread_m * 2.0 + 4.0))

	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"mist_color", col)
	sm.set_shader_parameter(&"drift_speed", 0.14)

	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(1.4 + spread_m * 0.45, 1.1 + spread_m * 0.35)
	qm.material = sm
	gp.draw_pass_1 = qm

	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(spread_m * 0.45, 0.25, spread_m * 0.45)
	pm.direction = Vector3(0.12, 1.0, -0.08).normalized()
	pm.spread = 35.0
	pm.initial_velocity_min = 0.14
	pm.initial_velocity_max = 0.36
	pm.gravity = Vector3(0.0, 0.04, 0.0)
	gp.process_material = pm
	parent.add_child(gp)


func _build_reflection_probes() -> void:
	if _is_low_perf:
		return
	var probe_cfgs: Array[Dictionary] = [
		{"name": "Probe_Floor1", "pos": Vector3(0.0, 1.6, -3.0), "size": Vector3(12.0, 4.5, 30.0)},
		{"name": "Probe_Floor2", "pos": Vector3(0.0, FLOOR_STEP_Y + 1.6, -35.5), "size": Vector3(14.0, 4.5, 24.0)},
		{"name": "Probe_Floor3", "pos": Vector3(0.0, FLOOR_STEP_Y * 2.0 + 2.0, -62.2), "size": Vector3(14.0, 5.2, 18.0)},
	]
	for cfg: Dictionary in probe_cfgs:
		var probe: ReflectionProbe = ReflectionProbe.new()
		probe.name = str(cfg["name"])
		probe.position = cfg["pos"] as Vector3
		probe.size = cfg["size"] as Vector3
		probe.intensity = 0.95
		probe.max_distance = 20.0
		probe.box_projection = true
		probe.interior = true
		add_child(probe)


func _prepare_dust_assets() -> void:
	_dust_mat = StandardMaterial3D.new()
	_dust_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_dust_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_dust_mat.albedo_color = Color(0.82, 0.78, 0.68, 0.65)

	_dust_mesh = QuadMesh.new()
	_dust_mesh.size = Vector2(0.08, 0.08)
	_dust_mesh.material = _dust_mat

	_dust_pool.clear()
	_dust_pool_idx = 0
	var pool_count: int = 4 if _is_low_perf else 6
	for i: int in range(pool_count):
		var p: CPUParticles3D = CPUParticles3D.new()
		p.name = "HallwayDustPool_%d" % i
		p.one_shot = true
		p.explosiveness = 0.90
		p.amount = 14 if _is_low_perf else 22
		p.lifetime = 0.52
		p.direction = Vector3(0.0, 0.5, 0.0)
		p.spread = 85.0
		p.gravity = Vector3(0.0, -5.5, 0.0)
		p.scale_amount_min = 0.65
		p.scale_amount_max = 1.5
		p.damping_min = 2.0
		p.damping_max = 3.5
		p.mesh = _dust_mesh
		p.emitting = false
		add_child(p)
		_dust_pool.append(p)


func spawn_wall_dust_burst(world_pos: Vector3, intensity: float = 1.0) -> void:
	if _dust_pool.is_empty():
		return
	var particles: CPUParticles3D = _dust_pool[_dust_pool_idx]
	_dust_pool_idx = (_dust_pool_idx + 1) % _dust_pool.size()
	if not is_instance_valid(particles):
		return
	particles.initial_velocity_min = 1.2 * intensity
	particles.initial_velocity_max = 3.6 * intensity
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
	if stickman != null and not stickman.footstep_planted.is_connected(_on_hallway_footstep.bind(fighter)):
		stickman.footstep_planted.connect(_on_hallway_footstep.bind(fighter))

	var combat: CombatComponent = fighter.get_node_or_null("Components/CombatComponent") as CombatComponent
	if combat != null and not combat.state_changed.is_connected(_on_hallway_state_changed.bind(fighter)):
		combat.state_changed.connect(_on_hallway_state_changed.bind(fighter))


func _on_fighter_wall_slam(victim: Node3D, _wall_node: Node, _hp_bonus: float, _st_bonus: float) -> void:
	if is_instance_valid(victim):
		spawn_wall_dust_burst(victim.global_position + Vector3(0.0, 1.25, 0.0), 1.35)


func _on_hallway_footstep(_is_left: bool, intensity: float, fighter: Node3D) -> void:
	if not is_instance_valid(fighter) or intensity < 0.25:
		return
	var vol_adj: float = lerpf(-11.0, 0.5, clampf(intensity / 1.35, 0.0, 1.0))
	SoundManager.play_sfx_3d(&"footstep_wet", fighter.global_position + Vector3(0.0, 0.05, 0.0), vol_adj, 0.88, 100)


func _on_hallway_state_changed(_old: CombatEnums.CombatState, new_state: CombatEnums.CombatState, fighter: Node3D) -> void:
	if not is_instance_valid(fighter):
		return
	if new_state in [CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.DEAD]:
		spawn_wall_dust_burst(fighter.global_position + Vector3(0.0, 0.25, 0.0), 1.0)
		SoundManager.play_sfx_3d(&"body_fall_wet", fighter.global_position + Vector3(0.0, 0.15, 0.0), -1.0, 0.92, 140)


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


func _make_mat(col: Color, rough: float, met: float, clearcoat_val: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	if clearcoat_val > 0.01 and not _is_low_perf:
		m.clearcoat_enabled = true
		m.clearcoat = clearcoat_val
		m.clearcoat_roughness = 0.35
	return m


func _make_hallway_parallax_mat(
	mode: int,
	col_a: Color,
	col_b: Color,
	uv_sc: float,
	parallax: float,
	rough: float,
	refl: float
) -> Material:
	var sh: Shader = load("res://shaders/hallway_surface_parallax.gdshader") as Shader
	if sh == null:
		return _make_mat(col_a, rough, 0.04, refl * 0.35)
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


func _make_attic_brick_mat() -> Material:
	var sh: Shader = load("res://shaders/wet_brick_wall.gdshader") as Shader
	if sh == null:
		return _make_mat(Color(0.24, 0.14, 0.12, 1.0), 0.85, 0.04, 0.03)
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
		sm.set_shader_parameter(&"texture_scale", 0.72)
		sm.set_shader_parameter(&"normal_strength", 1.45)
	sm.set_shader_parameter(&"wall_tint", Color(0.84, 0.74, 0.68, 1.0))
	sm.set_shader_parameter(&"wetness", 0.18)
	sm.set_shader_parameter(&"parallax_depth", 0.024 if not _is_low_perf else 0.012)
	return sm


func _make_gritty_surface_mat(
	mode: int,
	base_col: Color,
	wear_col: Color,
	uv_sc: float,
	grime: float,
	wet: float,
	rough: float,
	met: float
) -> Material:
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
