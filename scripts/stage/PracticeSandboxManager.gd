class_name PracticeSandboxManager
extends CanvasLayer
## Modo Práctica Infinito (cuarto blanco cuadriculado) + Editor de Escenarios y Recreación.
## - Piso cuadriculado infinito que sigue al jugador sin costuras (puedes correr al infinito).
## - Panel [TAB] con 3 secciones: PRÁCTICA (spawner, dummy/IA, props rápidos, curar, probar Inspiración),
##   EDITOR (colocación 3D con vista fantasma, rotación [R], altura [Q/E], borrar [RMB], deshacer [Z])
##   y GUARDAR (guarda tu nivel en `user://custom_stages/` para jugarlo o editarlo desde "MIS CREACIONES").

@export var player_path: NodePath
@export var floor_body_path: NodePath
@export var world_env_path: NodePath
@export var sun_light_path: NodePath
@export var arch_container_path: NodePath
@export var props_container_path: NodePath
@export var enemies_container_path: NodePath

const ENEMY_SCENE: PackedScene = preload("res://scenes/actors/EnemyBase.tscn")
const THROWABLE_SCENE: PackedScene = preload("res://scenes/props/ThrowableProp.tscn")
const WEAPON_SCENE: PackedScene = preload("res://scenes/props/WeaponPickup.tscn")

const PIECE_CATALOG: Array[Dictionary] = [
	{"id": "wall_4m", "label": "Pared (4m)", "cat": "arch", "size": Vector3(4.0, 3.4, 0.32), "color": Color(0.84, 0.86, 0.89, 1.0), "default_tex": "brick"},
	{"id": "wall_tall", "label": "Pared Alta (6m)", "cat": "arch", "size": Vector3(6.0, 4.4, 0.36), "color": Color(0.78, 0.81, 0.85, 1.0), "default_tex": "concrete"},
	{"id": "pillar", "label": "Pilar", "cat": "arch", "size": Vector3(0.75, 3.6, 0.75), "color": Color(0.72, 0.75, 0.80, 1.0), "default_tex": "concrete"},
	{"id": "door", "label": "Puerta Interactiva", "cat": "door", "size": Vector3(1.18, 2.34, 0.18), "color": Color(0.32, 0.22, 0.16, 1.0), "default_tex": "wood_dark"},
	{"id": "platform", "label": "Plataforma / Piso", "cat": "floor", "size": Vector3(4.5, 0.34, 4.5), "color": Color(0.88, 0.90, 0.92, 1.0), "default_tex": "concrete"},
	{"id": "ramp", "label": "Rampa Caminable", "cat": "ramp", "size": Vector3(2.8, 0.28, 5.2), "color": Color(0.82, 0.85, 0.88, 1.0), "default_tex": "asphalt"},
	{"id": "ledge", "label": "Barandal Metálico", "cat": "ledge", "size": Vector3(3.6, 1.05, 0.22), "color": Color(0.24, 0.27, 0.31, 1.0), "default_tex": "metal"},
	{"id": "crate", "label": "Caja Parkour", "cat": "obs", "size": Vector3(1.25, 0.90, 1.25), "color": Color(0.56, 0.40, 0.26, 1.0), "default_tex": "wood_floor"},
	{"id": "table", "label": "Mesa Industrial", "cat": "obs", "size": Vector3(2.1, 0.88, 1.0), "color": Color(0.46, 0.34, 0.24, 1.0), "default_tex": "wood_dark"},
	{"id": "bottle", "label": "Botella (Arrojadiza)", "cat": "prop", "size": Vector3(0.24, 0.42, 0.24), "color": Color(0.18, 0.62, 0.36, 1.0), "default_tex": ""},
	{"id": "extinguisher", "label": "Extintor (Arrojadizo)", "cat": "prop", "size": Vector3(0.30, 0.50, 0.30), "color": Color(0.76, 0.18, 0.16, 1.0), "default_tex": ""},
	{"id": "toolbox", "label": "Caja Herramientas", "cat": "prop", "size": Vector3(0.48, 0.32, 0.26), "color": Color(0.68, 0.22, 0.18, 1.0), "default_tex": ""},
	{"id": "pipe", "label": "Tubo Metálico (Arma)", "cat": "weapon", "size": Vector3(0.22, 0.82, 0.22), "color": Color(0.42, 0.46, 0.52, 1.0), "default_tex": ""},
	{"id": "enemy_brawler", "label": "Spawn: Brawler", "cat": "enemy", "size": Vector3(0.70, 1.80, 0.70), "color": Color(0.95, 0.36, 0.28, 1.0), "default_tex": ""},
	{"id": "enemy_rusher", "label": "Spawn: Rusher", "cat": "enemy", "size": Vector3(0.66, 1.74, 0.66), "color": Color(1.0, 0.56, 0.22, 1.0), "default_tex": ""},
	{"id": "enemy_heavy", "label": "Spawn: Heavy", "cat": "enemy", "size": Vector3(0.88, 1.98, 0.88), "color": Color(0.82, 0.20, 0.26, 1.0), "default_tex": ""},
	{"id": "enemy_boss", "label": "Spawn: El Carnicero", "cat": "enemy", "size": Vector3(0.92, 2.04, 0.92), "color": Color(0.96, 0.16, 0.36, 1.0), "default_tex": ""},
	{"id": "enemy_mafia_boss", "label": "Spawn: Don Moretti", "cat": "enemy", "size": Vector3(0.90, 2.00, 0.90), "color": Color(0.96, 0.76, 0.22, 1.0), "default_tex": ""},
]

const TEXTURE_CATALOG: Array[Dictionary] = [
	{"id": "concrete", "label": "Concreto", "prefix": "dock_concrete", "tint": Color(0.76, 0.78, 0.82, 1.0), "rough": 0.78, "met": 0.06, "uv": 0.42},
	{"id": "brick", "label": "Ladrillo", "prefix": "brick", "tint": Color(0.86, 0.80, 0.76, 1.0), "rough": 0.84, "met": 0.04, "uv": 0.46},
	{"id": "plaster", "label": "Yeso Urbano", "prefix": "tenement_plaster", "tint": Color(0.84, 0.82, 0.78, 1.0), "rough": 0.86, "met": 0.02, "uv": 0.44},
	{"id": "asphalt", "label": "Asfalto", "prefix": "asphalt", "tint": Color(0.64, 0.66, 0.70, 1.0), "rough": 0.88, "met": 0.04, "uv": 0.38},
	{"id": "metal", "label": "Metal Acero", "prefix": "shutter", "tint": Color(0.58, 0.62, 0.68, 1.0), "rough": 0.44, "met": 0.78, "uv": 0.56},
	{"id": "industrial", "label": "Acero Pintado", "prefix": "dumpster", "tint": Color(0.68, 0.74, 0.72, 1.0), "rough": 0.56, "met": 0.58, "uv": 0.50},
	{"id": "wood_floor", "label": "Madera Clara", "prefix": "hallway_wood", "tint": Color(0.86, 0.78, 0.68, 1.0), "rough": 0.72, "met": 0.04, "uv": 0.52},
	{"id": "wood_dark", "label": "Madera Oscura", "prefix": "wainscot_wood", "tint": Color(0.76, 0.68, 0.60, 1.0), "rough": 0.68, "met": 0.06, "uv": 0.52},
	{"id": "cardboard", "label": "Cartón / Caja", "prefix": "cardboard", "tint": Color(0.88, 0.82, 0.72, 1.0), "rough": 0.88, "met": 0.02, "uv": 0.68},
	{"id": "window", "label": "Ventana", "prefix": "window", "tint": Color(0.84, 0.90, 0.96, 1.0), "rough": 0.24, "met": 0.32, "uv": 0.48},
]

var _player: PlayerController = null
var _floor_body: StaticBody3D = null
var _floor_mesh: MeshInstance3D = null
var _world_env: WorldEnvironment = null
var _sun_light: DirectionalLight3D = null
var _arch_container: Node3D = null
var _props_container: Node3D = null
var _enemies_container: Node3D = null

## Registros serializables de todos los objetos y enemigos colocados en el escenario actual
var _placed_items: Array[Dictionary] = []   # {id, pos:[x,y,z], yaw:float, node:Node3D}
var _placed_enemies: Array[Dictionary] = [] # {id, pos:[x,y,z], yaw:float, node:EnemyAIController}
var _undo_stack: Array[Dictionary] = []

var _current_file_path: String = ""
var _current_theme: String = "night_studio"
var _current_difficulty: String = "PRÁCTICA"
var _enemies_passive_dummy: bool = false

var _is_drawer_open: bool = false
var _is_build_mode: bool = false
var _is_paint_mode: bool = false
var _active_tab: int = 0 # 0=PRÁCTICA, 1=EDITOR, 2=GUARDAR
var _selected_piece_id: String = "wall_4m"
var _selected_texture_id: String = "" # "" = textura predeterminada de cada pieza
var _pbr_mat_cache: Dictionary = {} # tex_id -> StandardMaterial3D
var _tex_buttons: Dictionary = {} # tex_id -> Button
var _paint_mode_btn: Button = null
var _build_yaw_deg: float = 0.0
var _build_elevation: float = 0.0
var _grid_snap: float = 0.5
var _ghost_root: Node3D = null
var _ghost_mesh_inst: MeshInstance3D = null
var _ghost_mat: StandardMaterial3D = null
var _ghost_valid: bool = false
var _ghost_world_pos: Vector3 = Vector3.ZERO

## UI del Editor / Práctica
var _top_pill: PanelContainer = null
var _top_pill_lbl: Label = null
var _build_bar: PanelContainer = null
var _build_bar_lbl: Label = null
var _toast_lbl: Label = null
var _toast_timer: float = 0.0

var _drawer_root: Control = null
var _tab_buttons: Array[Button] = []
var _tab_pages: Array[Control] = []
var _dummy_toggle_btn: Button = null
var _count_summary_lbl: Label = null
var _title_edit: LineEdit = null
var _desc_edit: LineEdit = null
var _diff_buttons: Array[Button] = []
var _theme_buttons: Array[Button] = []
var _save_status_lbl: Label = null


func _ready() -> void:
	layer = 16
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_resolve_scene_refs()
	_build_ghost_preview()
	_build_ui()
	_apply_theme("night_studio")

	# En Modo Práctica / Editor el jugador revive instantáneamente sin perder ninguna construcción
	if _player != null and _player.combat_component != null:
		_player.combat_component.auto_revive_in_practice = true
		if not _player.combat_component.practice_revive_requested.is_connected(_on_practice_player_revive):
			_player.combat_component.practice_revive_requested.connect(_on_practice_player_revive)

	if CombatDirector != null:
		CombatDirector.reset_encounter()
		CombatDirector.set_max_tokens(2)
		if _player != null:
			CombatDirector.set_player(_player)
	if SoundManager != null:
		SoundManager.stop_alley_ambience()

	# Si venimos desde "MIS CREACIONES" (Jugar o Editar), cargar ese nivel guardado
	if not CustomStageStorage.pending_stage_path.is_empty():
		_load_from_file(CustomStageStorage.pending_stage_path)
		if CustomStageStorage.pending_open_editor:
			CustomStageStorage.pending_open_editor = false
			_set_drawer_open(true)
			_switch_tab(1)
		else:
			_show_toast("Nivel cargado: %s  •  Pulsa [TAB] para Práctica / Editor" % _title_edit.text, Color(0.28, 0.96, 0.62, 1.0), 3.4)
	else:
		_show_toast("MODO PRÁCTICA INFINITO  •  Pulsa [TAB] para abrir Práctica / Editor de Escenarios", Color(0.32, 0.88, 1.0, 1.0), 4.0)

	_refresh_summary()


func _process(delta: float) -> void:
	# 1. Mantener el suelo cuadriculado infinito centrado bajo el jugador (múltiplo exacto de 10m = sin costuras)
	if _player != null and is_instance_valid(_player) and _floor_body != null:
		var snap_x: float = snappedf(_player.global_position.x, 10.0)
		var snap_z: float = snappedf(_player.global_position.z, 10.0)
		if absf(_floor_body.global_position.x - snap_x) > 0.1 or absf(_floor_body.global_position.z - snap_z) > 0.1:
			_floor_body.global_position = Vector3(snap_x, -0.5, snap_z)

	# 2. Actualizar vista fantasma 3D si estamos en Modo Constructor (ocultar si estamos en Modo Pintar Textura)
	if _is_build_mode and not _is_paint_mode and not _is_drawer_open:
		_update_ghost_preview()
	elif _ghost_root != null:
		_ghost_root.visible = false

	# 3. Toast efímero de confirmación
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - delta)
		if _toast_lbl != null:
			_toast_lbl.visible = _toast_timer > 0.0
			_toast_lbl.modulate.a = clampf(_toast_timer / 0.55, 0.0, 1.0)


func _input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	if SettingsManager != null and SettingsManager.is_open():
		return
	if SceneTransitionLoader != null and SceneTransitionLoader.is_loading():
		return

	# Si el usuario está escribiendo en el campo de nombre/descripción, solo permitir ESC/TAB para salir
	var typing_text: bool = _is_drawer_open and ((_title_edit != null and _title_edit.has_focus()) or (_desc_edit != null and _desc_edit.has_focus()))

	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_TAB:
				get_viewport().set_input_as_handled()
				_set_drawer_open(not _is_drawer_open)
				return
			if typing_text:
				return
			if _is_drawer_open and ke.keycode == KEY_ESCAPE:
				get_viewport().set_input_as_handled()
				_set_drawer_open(false)
				return
			if not _is_drawer_open and ke.keycode == KEY_B:
				get_viewport().set_input_as_handled()
				_set_build_mode(not _is_build_mode)
				return
			if not _is_drawer_open and ke.keycode == KEY_T:
				get_viewport().set_input_as_handled()
				if not _is_build_mode:
					_set_build_mode(true)
					_set_paint_mode(true)
				else:
					_set_paint_mode(not _is_paint_mode)
				return
			if _is_build_mode and not _is_drawer_open:
				if ke.keycode == KEY_R:
					_build_yaw_deg = fposmod(_build_yaw_deg + 45.0, 360.0)
					_refresh_build_bar()
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_E:
					_build_elevation = clampf(_build_elevation + 0.5, 0.0, 12.0)
					_refresh_build_bar()
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_Q:
					_build_elevation = clampf(_build_elevation - 0.5, 0.0, 12.0)
					_refresh_build_bar()
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_X or ke.keycode == KEY_DELETE:
					_delete_aimed_item()
					get_viewport().set_input_as_handled()
					return
				elif ke.keycode == KEY_Z:
					_undo_last_placed()
					get_viewport().set_input_as_handled()
					return

	# En Modo Constructor: interceptar clics del mouse para colocar / borrar piezas sin golpear
	if _is_build_mode and not _is_drawer_open and event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				get_viewport().set_input_as_handled()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if _is_paint_mode:
					_paint_aimed_item()
				else:
					_place_selected_piece_at_ghost()
				get_viewport().set_input_as_handled()
				return
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				_delete_aimed_item()
				get_viewport().set_input_as_handled()
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_build_yaw_deg = fposmod(_build_yaw_deg + 15.0, 360.0)
				_refresh_build_bar()
				get_viewport().set_input_as_handled()
				return
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_build_yaw_deg = fposmod(_build_yaw_deg - 15.0, 360.0)
				_refresh_build_bar()
				get_viewport().set_input_as_handled()
				return


func _resolve_scene_refs() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_floor_body = get_node_or_null(floor_body_path) as StaticBody3D
	if _floor_body != null:
		_floor_mesh = _floor_body.get_node_or_null("MeshInstance3D") as MeshInstance3D
	_world_env = get_node_or_null(world_env_path) as WorldEnvironment
	_sun_light = get_node_or_null(sun_light_path) as DirectionalLight3D
	_arch_container = get_node_or_null(arch_container_path) as Node3D
	_props_container = get_node_or_null(props_container_path) as Node3D
	_enemies_container = get_node_or_null(enemies_container_path) as Node3D


func _get_piece_def(piece_id: String) -> Dictionary:
	for item: Dictionary in PIECE_CATALOG:
		if str(item["id"]) == piece_id:
			return item
	return PIECE_CATALOG[0]


func _build_ghost_preview() -> void:
	var scene_root: Node = get_parent()
	if scene_root == null:
		return
	_ghost_root = Node3D.new()
	_ghost_root.name = "EditorGhostPreview"
	_ghost_root.visible = false
	scene_root.add_child.call_deferred(_ghost_root)

	_ghost_mat = StandardMaterial3D.new()
	_ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_mat.albedo_color = Color(0.18, 0.88, 0.96, 0.42)
	_ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_ghost_mesh_inst = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = Vector3(1.0, 1.0, 1.0)
	bm.material = _ghost_mat
	_ghost_mesh_inst.mesh = bm
	_ghost_root.add_child(_ghost_mesh_inst)
	_sync_ghost_shape()


func _sync_ghost_shape() -> void:
	if _ghost_mesh_inst == null:
		return
	var def: Dictionary = _get_piece_def(_selected_piece_id)
	var sz: Vector3 = def["size"] as Vector3
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = _ghost_mat
	_ghost_mesh_inst.mesh = bm
	_ghost_mesh_inst.position = Vector3(0.0, sz.y * 0.5, 0.0)
	if str(def["id"]) == "ramp":
		_ghost_mesh_inst.rotation_degrees = Vector3(22.0, 0.0, 0.0)
		_ghost_mesh_inst.position = Vector3(0.0, 1.05, 0.0)
	else:
		_ghost_mesh_inst.rotation_degrees = Vector3.ZERO
	if _ghost_mat != null:
		var is_enemy: bool = str(def["cat"]) == "enemy"
		_ghost_mat.albedo_color = Color(1.0, 0.34, 0.28, 0.45) if is_enemy else Color(0.16, 0.88, 0.72, 0.42)


func _update_ghost_preview() -> void:
	if _ghost_root == null or _player == null or _player.camera_3d == null:
		return
	var cam: Camera3D = _player.camera_3d
	var cam_orig: Vector3 = cam.global_position
	var cam_fwd: Vector3 = -cam.global_transform.basis.z.normalized()

	var hit_pos: Vector3 = Vector3.ZERO
	var found: bool = false
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space != null:
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam_orig, cam_orig + cam_fwd * 24.0, 1)
		q.exclude = [_player.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			hit_pos = hit["position"] as Vector3
			found = true

	if not found:
		# Proyectar sobre el plano horizontal de la elevación actual
		if absf(cam_fwd.y) > 0.04:
			var t: float = (_build_elevation - cam_orig.y) / cam_fwd.y
			if t > 1.0 and t < 24.0:
				hit_pos = cam_orig + cam_fwd * t
				found = true
	if not found:
		var flat_fwd: Vector3 = Vector3(cam_fwd.x, 0.0, cam_fwd.z).normalized()
		hit_pos = _player.global_position + flat_fwd * 4.5
		hit_pos.y = _build_elevation

	var base_y: float = maxf(0.0, snappedf(hit_pos.y, 0.25)) + _build_elevation
	_ghost_world_pos = Vector3(snappedf(hit_pos.x, _grid_snap), base_y, snappedf(hit_pos.z, _grid_snap))
	_ghost_valid = true
	_ghost_root.visible = true
	_ghost_root.global_position = _ghost_world_pos
	_ghost_root.rotation_degrees = Vector3(0.0, _build_yaw_deg, 0.0)


func _place_selected_piece_at_ghost() -> void:
	if not _ghost_valid:
		_update_ghost_preview()
	var def: Dictionary = _get_piece_def(_selected_piece_id)
	var cat: String = str(def["cat"])
	if cat == "enemy":
		var rec: Dictionary = {
			"id": _selected_piece_id,
			"pos": [_ghost_world_pos.x, _ghost_world_pos.y + 0.05, _ghost_world_pos.z],
			"yaw": _build_yaw_deg,
		}
		_spawn_enemy_record(rec, true)
		_show_toast("Enemigo colocado: %s" % str(def["label"]), Color(1.0, 0.54, 0.36, 1.0), 1.5)
	else:
		var use_tex: String = _selected_texture_id if not _selected_texture_id.is_empty() else str(def.get("default_tex", ""))
		var rec_item: Dictionary = {
			"id": _selected_piece_id,
			"pos": [_ghost_world_pos.x, _ghost_world_pos.y, _ghost_world_pos.z],
			"yaw": _build_yaw_deg,
			"tex": use_tex,
		}
		_spawn_item_record(rec_item, true)
		_show_toast("Colocado: %s" % str(def["label"]), Color(0.28, 0.94, 0.68, 1.0), 1.4)
	SoundManager.play_sfx(&"whoosh_light", -5.0, 1.25, 45)
	_refresh_summary()


func _get_texture_def(tex_id: String) -> Dictionary:
	for td: Dictionary in TEXTURE_CATALOG:
		if str(td["id"]) == tex_id:
			return td
	return {}


func _get_or_build_pbr_material(tex_id: String, fallback_color: Color = Color(0.75, 0.78, 0.82, 1.0)) -> StandardMaterial3D:
	if tex_id.is_empty():
		var flat_m: StandardMaterial3D = StandardMaterial3D.new()
		flat_m.albedo_color = fallback_color
		flat_m.roughness = 0.65
		return flat_m
	if _pbr_mat_cache.has(tex_id):
		return _pbr_mat_cache[tex_id] as StandardMaterial3D

	var td: Dictionary = _get_texture_def(tex_id)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	if td.is_empty():
		m.albedo_color = fallback_color
		m.roughness = 0.65
		return m

	var prefix: String = str(td["prefix"])
	m.albedo_color = td["tint"] as Color
	m.roughness = float(td["rough"])
	m.metallic = float(td["met"])
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	var uv_s: float = float(td["uv"])
	m.uv1_scale = Vector3(uv_s, uv_s, uv_s)

	var alb_path: String = "res://assets/textures/pbr/%s_albedo.jpg" % prefix
	var nrm_path: String = "res://assets/textures/pbr/%s_normal.png" % prefix
	var orm_path: String = "res://assets/textures/pbr/%s_orm.png" % prefix
	if ResourceLoader.exists(alb_path):
		m.albedo_texture = load(alb_path) as Texture2D
	if ResourceLoader.exists(nrm_path):
		m.normal_enabled = true
		m.normal_texture = load(nrm_path) as Texture2D
		m.normal_scale = 1.05
	if ResourceLoader.exists(orm_path):
		var orm_t: Texture2D = load(orm_path) as Texture2D
		m.ao_enabled = true
		m.ao_texture = orm_t
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = orm_t
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN

	_pbr_mat_cache[tex_id] = m
	return m


func _apply_texture_to_node_meshes(root_node: Node, mat: Material) -> void:
	if root_node is MeshInstance3D:
		(root_node as MeshInstance3D).material_override = mat
	for ch: Node in root_node.get_children():
		_apply_texture_to_node_meshes(ch, mat)


func _build_railing_visuals(parent_body: StaticBody3D, sz: Vector3, mat: Material) -> void:
	var vis_root: Node3D = Node3D.new()
	vis_root.name = "RailingVisuals"
	parent_body.add_child(vis_root)

	var half_h: float = sz.y * 0.5
	var len_x: float = sz.x
	# Pasamanos superior grueso de acero
	var top_rail: MeshInstance3D = MeshInstance3D.new()
	var top_bm: BoxMesh = BoxMesh.new()
	top_bm.size = Vector3(len_x, 0.085, 0.11)
	top_rail.mesh = top_bm
	top_rail.material_override = mat
	top_rail.position = Vector3(0.0, half_h - 0.045, 0.0)
	vis_root.add_child(top_rail)

	# Barra intermedia horizontal
	var mid_rail: MeshInstance3D = MeshInstance3D.new()
	var mid_bm: BoxMesh = BoxMesh.new()
	mid_bm.size = Vector3(len_x - 0.08, 0.055, 0.065)
	mid_rail.mesh = mid_bm
	mid_rail.material_override = mat
	mid_rail.position = Vector3(0.0, 0.04, 0.0)
	vis_root.add_child(mid_rail)

	# Zócalo inferior metálico de anclaje al piso
	var kick: MeshInstance3D = MeshInstance3D.new()
	var kick_bm: BoxMesh = BoxMesh.new()
	kick_bm.size = Vector3(len_x, 0.12, 0.12)
	kick.mesh = kick_bm
	kick.material_override = mat
	kick.position = Vector3(0.0, -half_h + 0.06, 0.0)
	vis_root.add_child(kick)

	# 4 postes verticales metálicos con placas base
	var post_count: int = 4
	for i: int in range(post_count):
		var frac: float = float(i) / float(post_count - 1) - 0.5
		var px: float = frac * (len_x - 0.18)
		var post: MeshInstance3D = MeshInstance3D.new()
		var pbm: BoxMesh = BoxMesh.new()
		pbm.size = Vector3(0.075, sz.y - 0.08, 0.085)
		post.mesh = pbm
		post.material_override = mat
		post.position = Vector3(px, 0.0, 0.0)
		vis_root.add_child(post)


func _paint_aimed_item() -> void:
	if _player == null or _player.camera_3d == null:
		return
	var paint_tex: String = _selected_texture_id if not _selected_texture_id.is_empty() else "concrete"
	var td: Dictionary = _get_texture_def(paint_tex)
	if td.is_empty():
		return
	var cam: Camera3D = _player.camera_3d
	var orig: Vector3 = cam.global_position
	var fwd: Vector3 = -cam.global_transform.basis.z.normalized()
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(orig, orig + fwd * 22.0, 1)
	q.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return
	var col_obj: Object = hit.get("collider", null)
	if not (col_obj is Node):
		return
	var cur: Node = col_obj as Node
	while cur != null and not cur.has_meta(&"sandbox_editable"):
		cur = cur.get_parent()
	if cur == null:
		return

	var mat: StandardMaterial3D = _get_or_build_pbr_material(paint_tex)
	_apply_texture_to_node_meshes(cur, mat)
	for entry: Dictionary in _placed_items:
		var ev: Variant = entry.get("node", null)
		if is_instance_valid(ev) and ev == cur:
			entry["tex"] = paint_tex
			break
	SoundManager.play_sfx(&"whoosh_light", -4.0, 1.38, 45)
	_show_toast("Pintado con textura: %s" % str(td["label"]).to_upper(), Color(0.95, 0.80, 0.34, 1.0), 1.4)


func _spawn_item_record(rec: Dictionary, track_undo: bool) -> Node3D:
	var pid: String = str(rec.get("id", "wall_4m"))
	var def: Dictionary = _get_piece_def(pid)
	var p_arr: Array = rec.get("pos", [0.0, 0.0, 0.0]) as Array
	var pos: Vector3 = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2])) if p_arr.size() >= 3 else Vector3.ZERO
	var yaw_deg: float = float(rec.get("yaw", 0.0))
	var sz: Vector3 = def["size"] as Vector3
	var col: Color = def["color"] as Color
	var cat: String = str(def["cat"])
	var tex_id: String = str(rec.get("tex", str(def.get("default_tex", ""))))
	var created: Node3D = null

	if cat == "arch" or cat == "floor" or cat == "ledge" or cat == "obs":
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "Custom_%s_%d" % [pid, _placed_items.size()]
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = pos + Vector3(0.0, sz.y * 0.5, 0.0)
		body.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
		if cat == "arch":
			body.add_to_group(&"env_wall")
			body.set_meta(&"env_damage_bonus", 12.0)
			body.set_meta(&"env_structure_bonus", 30.0)
		elif cat == "ledge":
			body.add_to_group(&"env_wall")
			body.add_to_group(&"env_ledge")
			body.set_meta(&"env_ledge_drop_force", 11.0)
			body.set_meta(&"env_ledge_direction", Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(yaw_deg)))
		elif cat == "obs":
			body.add_to_group(&"env_low_obstacle")
			body.set_meta(&"env_vault_height", sz.y)
			body.set_meta(&"env_structure_bonus", 24.0)
			if pid == "table":
				body.name = "CustomTable_%d" % _placed_items.size()

		var cshape: CollisionShape3D = CollisionShape3D.new()
		var bshape: BoxShape3D = BoxShape3D.new()
		bshape.size = sz
		cshape.shape = bshape
		body.add_child(cshape)

		var piece_mat: StandardMaterial3D = _get_or_build_pbr_material(tex_id if not tex_id.is_empty() else str(def.get("default_tex", "concrete")), col)
		if cat == "ledge":
			_build_railing_visuals(body, sz, piece_mat)
		else:
			var mi: MeshInstance3D = MeshInstance3D.new()
			var bm: BoxMesh = BoxMesh.new()
			bm.size = sz
			mi.mesh = bm
			mi.material_override = piece_mat
			body.add_child(mi)

		if _arch_container != null:
			_arch_container.add_child(body)
		if cat == "obs":
			var ctrl: InteractiveObstacle = InteractiveObstacle.new()
			ctrl.name = "InteractiveObstacleCtrl"
			body.add_child(ctrl)
			ctrl.initialize_on_body(body)
			# Si el usuario eligió una textura personalizada distinta de la base, aplicarla sobre el mueble
			if not tex_id.is_empty() and tex_id != str(def.get("default_tex", "")):
				_apply_texture_to_node_meshes(body, piece_mat)
		created = body

	elif cat == "ramp":
		var ramp_body: StaticBody3D = StaticBody3D.new()
		ramp_body.name = "CustomRamp_%d" % _placed_items.size()
		ramp_body.collision_layer = 1
		ramp_body.collision_mask = 0
		# Apoyar el borde inferior de la rampa (5.2m a 22°) al ras exacto del piso para poder subir caminando sin escalón
		ramp_body.position = pos + Vector3(0.0, 0.84, 0.0)
		ramp_body.rotation_degrees = Vector3(22.0, yaw_deg, 0.0)
		var rc: CollisionShape3D = CollisionShape3D.new()
		var rs: BoxShape3D = BoxShape3D.new()
		rs.size = sz
		rc.shape = rs
		ramp_body.add_child(rc)
		var rmi: MeshInstance3D = MeshInstance3D.new()
		var rbm: BoxMesh = BoxMesh.new()
		rbm.size = sz
		rmi.mesh = rbm
		rmi.material_override = _get_or_build_pbr_material(tex_id if not tex_id.is_empty() else "asphalt", col)
		ramp_body.add_child(rmi)
		if _arch_container != null:
			_arch_container.add_child(ramp_body)
		created = ramp_body

	elif cat == "door":
		var door: InteractiveDoor = InteractiveDoor.new()
		door.name = "CustomDoor_%d" % _placed_items.size()
		door.door_width = 1.08
		door.door_height = 2.26
		door.position = pos
		door.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
		if _arch_container != null:
			_arch_container.add_child(door)
		created = door

	elif cat == "prop":
		var prop_inst: Node = THROWABLE_SCENE.instantiate()
		if prop_inst is ThrowableProp:
			var tp: ThrowableProp = prop_inst as ThrowableProp
			if pid == "extinguisher":
				tp.display_name = "Extintor"
				tp.throw_damage = 19.0
				tp.throw_structure_damage = 46.0
			elif pid == "toolbox":
				tp.display_name = "Caja de Herramientas"
				tp.throw_damage = 16.0
				tp.throw_structure_damage = 40.0
			else:
				tp.display_name = "Bottle"
			tp.position = pos + Vector3(0.0, 0.16, 0.0)
			tp.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
			if _props_container != null:
				_props_container.add_child(tp)
			created = tp

	elif cat == "weapon":
		var wep_inst: Node = WEAPON_SCENE.instantiate()
		if wep_inst is Node3D:
			var wn: Node3D = wep_inst as Node3D
			wn.position = pos
			wn.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
			if _props_container != null:
				_props_container.add_child(wn)
			created = wn

	if created != null:
		created.set_meta(&"sandbox_editable", true)
		var stored: Dictionary = {
			"id": pid,
			"pos": [pos.x, pos.y, pos.z],
			"yaw": yaw_deg,
			"tex": tex_id,
			"node": created,
		}
		_placed_items.append(stored)
		if track_undo:
			_undo_stack.append({"kind": "item", "entry": stored})
	return created


func _spawn_enemy_record(rec: Dictionary, track_undo: bool) -> EnemyAIController:
	var eid: String = str(rec.get("id", "enemy_brawler"))
	var p_arr: Array = rec.get("pos", [0.0, 0.05, -4.0]) as Array
	var pos: Vector3 = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2])) if p_arr.size() >= 3 else Vector3(0.0, 0.05, -4.0)
	var yaw_deg: float = float(rec.get("yaw", 0.0))

	var stats_path: String = "res://resources/stats_enemy_brawler.tres"
	var is_boss_entry: bool = false
	match eid:
		"enemy_rusher":
			stats_path = "res://resources/stats_enemy_rusher.tres"
		"enemy_heavy":
			stats_path = "res://resources/stats_enemy_heavy.tres"
		"enemy_boss":
			stats_path = "res://resources/stats_enemy_boss.tres"
			is_boss_entry = true
		"enemy_mafia_boss":
			stats_path = "res://resources/stats_enemy_mafia_boss.tres"
			is_boss_entry = true

	var inst: Node = ENEMY_SCENE.instantiate()
	if not (inst is EnemyAIController):
		inst.queue_free()
		return null

	var enemy: EnemyAIController = inst as EnemyAIController
	if ResourceLoader.exists(stats_path):
		var res: Resource = ResourceLoader.load(stats_path)
		if res is CharacterStatsResource:
			enemy.stats = res as CharacterStatsResource
	enemy.is_practice_dummy = _enemies_passive_dummy
	enemy.start_active = not _enemies_passive_dummy

	if _enemies_container != null:
		_enemies_container.add_child(enemy)
	enemy.global_position = pos
	if enemy.visual_root != null:
		enemy.visual_root.rotation_degrees.y = yaw_deg
	if is_boss_entry:
		enemy.configure_as_boss(false)
		if _enemies_passive_dummy:
			enemy.is_practice_dummy = true
			enemy.is_combat_active = false
			if CombatDirector != null:
				CombatDirector.unregister_enemy(enemy)

	enemy.set_meta(&"sandbox_editable", true)
	var stored: Dictionary = {
		"id": eid,
		"pos": [pos.x, pos.y, pos.z],
		"yaw": yaw_deg,
		"node": enemy,
	}
	_placed_enemies.append(stored)
	if track_undo:
		_undo_stack.append({"kind": "enemy", "entry": stored})
	return enemy


func _delete_aimed_item() -> void:
	if _player == null or _player.camera_3d == null:
		return
	var cam: Camera3D = _player.camera_3d
	var orig: Vector3 = cam.global_position
	var fwd: Vector3 = -cam.global_transform.basis.z.normalized()
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	if space == null:
		return
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(orig, orig + fwd * 22.0, 1 | 4 | 8)
	q.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return
	var col_obj: Object = hit.get("collider", null)
	if not (col_obj is Node):
		return
	var target_node: Node = col_obj as Node
	# Subir por la jerarquía hasta encontrar el nodo raíz editable (ej. DoorBody -> InteractiveDoor)
	var cur: Node = target_node
	while cur != null and not cur.has_meta(&"sandbox_editable"):
		cur = cur.get_parent()
	if cur == null:
		return

	for i: int in range(_placed_items.size() - 1, -1, -1):
		var iv: Variant = _placed_items[i].get("node", null)
		if is_instance_valid(iv) and iv == cur:
			_placed_items.remove_at(i)
			cur.queue_free()
			_show_toast("Objeto eliminado", Color(1.0, 0.52, 0.36, 1.0), 1.2)
			_refresh_summary()
			return
	for j: int in range(_placed_enemies.size() - 1, -1, -1):
		var jv: Variant = _placed_enemies[j].get("node", null)
		if is_instance_valid(jv) and jv == cur:
			_placed_enemies.remove_at(j)
			cur.queue_free()
			_show_toast("Enemigo eliminado", Color(1.0, 0.52, 0.36, 1.0), 1.2)
			_refresh_summary()
			return


func _undo_last_placed() -> void:
	while not _undo_stack.is_empty():
		var action: Dictionary = _undo_stack.pop_back() as Dictionary
		var kind: String = str(action.get("kind", ""))
		var entry: Dictionary = action.get("entry", {}) as Dictionary
		var nv: Variant = entry.get("node", null)
		if kind == "item":
			_placed_items.erase(entry)
		elif kind == "enemy":
			_placed_enemies.erase(entry)
		if is_instance_valid(nv) and nv is Node:
			(nv as Node).queue_free()
			_show_toast("Deshecho", Color(0.86, 0.90, 0.96, 1.0), 1.1)
			_refresh_summary()
			return


func _quick_spawn_in_front(piece_id: String) -> void:
	if _player == null:
		return
	var fwd: Vector3 = -_player.visual_root.global_transform.basis.z if _player.visual_root != null else -_player.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
	var def: Dictionary = _get_piece_def(piece_id)
	var is_enemy: bool = str(def["cat"]) == "enemy"
	var dist: float = 3.6 if is_enemy else 1.85
	var pos: Vector3 = _player.global_position + fwd * dist
	var yaw_deg: float = rad_to_deg(atan2(fwd.x, fwd.z)) if is_enemy else rad_to_deg(atan2(-fwd.x, -fwd.z))
	var rec: Dictionary = {"id": piece_id, "pos": [pos.x, maxf(0.0, pos.y), pos.z], "yaw": yaw_deg}
	if is_enemy:
		_spawn_enemy_record(rec, true)
		_show_toast("Generado: %s" % str(def["label"]), Color(1.0, 0.56, 0.32, 1.0), 1.6)
	else:
		_spawn_item_record(rec, true)
		_show_toast("Colocado delante: %s" % str(def["label"]), Color(0.32, 0.94, 0.72, 1.0), 1.5)
	_refresh_summary()


func _toggle_enemies_dummy_mode() -> void:
	_enemies_passive_dummy = not _enemies_passive_dummy
	for rec: Dictionary in _placed_enemies:
		var ev: Variant = rec.get("node", null)
		if not is_instance_valid(ev) or not (ev is EnemyAIController):
			continue
		var e: EnemyAIController = ev as EnemyAIController
		if e.combat_component != null and e.combat_component.is_alive():
			e.is_practice_dummy = _enemies_passive_dummy
			if _enemies_passive_dummy:
				e.is_combat_active = false
				if CombatDirector != null:
					CombatDirector.unregister_enemy(e)
			else:
				e.activate_combat(false)
	_refresh_dummy_button()
	_show_toast("Enemigos: %s" % ("SACO DE PRÁCTICA (PASIVO)" if _enemies_passive_dummy else "IA DE COMBATE ACTIVA"), Color(0.45, 0.90, 1.0, 1.0), 1.8)


func _heal_player_full() -> void:
	if _player == null or _player.combat_component == null:
		return
	_player.combat_component.revive_in_place(0.8)
	_show_toast("Salud, Estamina, Equilibrio y Lesiones restaurados al 100%", Color(0.28, 0.96, 0.56, 1.0), 1.8)


func _on_practice_player_revive(_victim: Node3D) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _player.global_position.y < -1.5:
		_player.global_position = Vector3(_player.global_position.x, 0.15, _player.global_position.z)
	_player.velocity = Vector3.ZERO
	# Empujar suavemente a enemigos pegados al revivir para no quedar atrapado en esquina
	for rec: Dictionary in _placed_enemies:
		var ev: Variant = rec.get("node", null)
		if not is_instance_valid(ev) or not (ev is EnemyAIController):
			continue
		var en: EnemyAIController = ev as EnemyAIController
		if en.combat_component != null and en.combat_component.is_alive():
			var away: Vector3 = en.global_position - _player.global_position
			away.y = 0.0
			var d: float = away.length()
			if d > 0.01 and d < 2.2:
				en.global_position += (away / d) * (2.2 - d)
	SoundManager.play_sfx(&"whoosh_light", 0.5, 1.32, 70)
	_show_toast("⚡ REVIVIDO AL INSTANTE — Tu construcción sigue intacta", Color(0.32, 0.96, 0.78, 1.0), 2.8)


func _trigger_test_inspiration() -> void:
	if _player == null or _player.combat_component == null:
		return
	_set_drawer_open(false)
	_set_build_mode(false)
	_player.combat_component.trigger_practice_inspiration()
	_show_toast("★ INSPIRACIÓN ACTIVADA", Color(0.68, 0.95, 1.0, 1.0), 2.2)


func _clear_all_enemies() -> void:
	for rec: Dictionary in _placed_enemies:
		var nv: Variant = rec.get("node", null)
		if is_instance_valid(nv) and nv is Node:
			(nv as Node).queue_free()
	_placed_enemies.clear()
	if CombatDirector != null:
		CombatDirector.reset_encounter()
		if _player != null:
			CombatDirector.set_player(_player)
	_refresh_summary()
	_show_toast("Enemigos eliminados", Color(0.95, 0.72, 0.34, 1.0), 1.5)


func _clear_entire_stage() -> void:
	_clear_all_enemies()
	for rec: Dictionary in _placed_items:
		var nv: Variant = rec.get("node", null)
		if is_instance_valid(nv) and nv is Node:
			(nv as Node).queue_free()
	_placed_items.clear()
	_undo_stack.clear()
	_refresh_summary()
	_show_toast("Escenario limpiado por completo", Color(1.0, 0.48, 0.36, 1.0), 1.8)


func _apply_theme(theme_id: String) -> void:
	_current_theme = theme_id
	var env: Environment = _world_env.environment if _world_env != null else null
	var floor_mat: ShaderMaterial = _floor_mesh.mesh.surface_get_material(0) as ShaderMaterial if (_floor_mesh != null and _floor_mesh.mesh != null) else null

	match theme_id:
		"night_studio":
			if env != null:
				env.background_color = Color(0.052, 0.064, 0.088, 1.0)
				env.ambient_light_color = Color(0.24, 0.32, 0.44, 1.0)
				env.ambient_light_energy = 1.0
				env.fog_light_color = Color(0.055, 0.069, 0.096, 1.0)
				env.fog_density = 0.011
			if _sun_light != null:
				_sun_light.light_color = Color(0.72, 0.84, 1.0, 1.0)
				_sun_light.light_energy = 0.92
			if floor_mat != null:
				floor_mat.set_shader_parameter(&"base_color", Color(0.08, 0.095, 0.12, 1.0))
				floor_mat.set_shader_parameter(&"minor_line_color", Color(0.15, 0.19, 0.24, 1.0))
				floor_mat.set_shader_parameter(&"major_line_color", Color(0.24, 0.34, 0.42, 1.0))
		"warm_hall":
			if env != null:
				env.background_color = Color(0.11, 0.09, 0.065, 1.0)
				env.ambient_light_color = Color(0.46, 0.38, 0.26, 1.0)
				env.ambient_light_energy = 0.62
				env.fog_light_color = Color(0.12, 0.10, 0.07, 1.0)
				env.fog_density = 0.010
			if _sun_light != null:
				_sun_light.light_color = Color(1.0, 0.84, 0.58, 1.0)
				_sun_light.light_energy = 1.05
			if floor_mat != null:
				floor_mat.set_shader_parameter(&"base_color", Color(0.22, 0.19, 0.15, 1.0))
				floor_mat.set_shader_parameter(&"minor_line_color", Color(0.32, 0.27, 0.21, 1.0))
				floor_mat.set_shader_parameter(&"major_line_color", Color(0.52, 0.40, 0.24, 1.0))
		_:
			# Cuarto blanco vacío cuadriculado (por defecto)
			if env != null:
				env.background_color = Color(0.94, 0.955, 0.975, 1.0)
				env.ambient_light_color = Color(0.92, 0.95, 0.98, 1.0)
				env.ambient_light_energy = 0.88
				env.fog_light_color = Color(0.94, 0.955, 0.975, 1.0)
				env.fog_density = 0.0082
			if _sun_light != null:
				_sun_light.light_color = Color(1.0, 0.99, 0.97, 1.0)
				_sun_light.light_energy = 1.15
			if floor_mat != null:
				floor_mat.set_shader_parameter(&"base_color", Color(0.955, 0.962, 0.974, 1.0))
				floor_mat.set_shader_parameter(&"minor_line_color", Color(0.80, 0.83, 0.87, 1.0))
				floor_mat.set_shader_parameter(&"major_line_color", Color(0.60, 0.65, 0.72, 1.0))

	if env != null:
		# ACES satura el cuarto blanco con la exposición de los temas oscuros
		SettingsManager.set_scene_exposure(_world_env, 1.8 if theme_id in ["night_studio", "warm_hall"] else 0.7)

	_refresh_theme_buttons()


func _save_current_creation(as_new_copy: bool) -> void:
	var title_txt: String = _title_edit.text.strip_edges() if _title_edit != null else "Mi Escenario"
	if title_txt.is_empty():
		title_txt = "Mi Escenario"
	var desc_txt: String = _desc_edit.text.strip_edges() if _desc_edit != null else ""
	if desc_txt.is_empty():
		desc_txt = "Escenario personalizado creado en el Modo Práctica / Editor."

	var ser_items: Array[Dictionary] = []
	for it: Dictionary in _placed_items:
		# No hacer cast directo `as Node3D` sobre nodos potencialmente liberados (botellas rotas / tubos recogidos)
		# porque Godot 4 lanza error en tiempo de ejecución; además conservar las piezas/props que no fueron borrados.
		var raw_pos: Variant = it.get("pos", [0.0, 0.0, 0.0])
		var pos_copy: Array[float] = [0.0, 0.0, 0.0]
		if raw_pos is Array and (raw_pos as Array).size() >= 3:
			var pa: Array = raw_pos as Array
			pos_copy = [float(pa[0]), float(pa[1]), float(pa[2])]
		ser_items.append({
			"id": str(it.get("id", "wall_4m")),
			"pos": pos_copy,
			"yaw": float(it.get("yaw", 0.0)),
			"tex": str(it.get("tex", "")),
		})

	var ser_enemies: Array[Dictionary] = []
	for en: Dictionary in _placed_enemies:
		var raw_epos: Variant = en.get("pos", [0.0, 0.05, -4.0])
		var epos_copy: Array[float] = [0.0, 0.05, -4.0]
		if raw_epos is Array and (raw_epos as Array).size() >= 3:
			var epa: Array = raw_epos as Array
			epos_copy = [float(epa[0]), float(epa[1]), float(epa[2])]
		ser_enemies.append({
			"id": str(en.get("id", "enemy_brawler")),
			"pos": epos_copy,
			"yaw": float(en.get("yaw", 0.0)),
		})

	var payload: Dictionary = {
		"title": title_txt,
		"subtitle": "%d objetos  •  %d enemigos" % [ser_items.size(), ser_enemies.size()],
		"description": desc_txt,
		"difficulty": _current_difficulty,
		"theme": _current_theme,
		"player_spawn": [0.0, 0.05, 0.0],
		"items": ser_items,
		"enemies": ser_enemies,
	}

	var existing: String = "" if as_new_copy else _current_file_path
	var saved_path: String = CustomStageStorage.save_creation(payload, existing)
	if saved_path.is_empty():
		if _save_status_lbl != null:
			_save_status_lbl.text = "✕ Error al guardar el archivo."
			_save_status_lbl.modulate = Color(1.0, 0.36, 0.32, 1.0)
		return

	_current_file_path = saved_path
	CustomStageStorage.pending_stage_path = saved_path
	if _save_status_lbl != null:
		_save_status_lbl.text = "✓ Guardado en 'MIS CREACIONES' como \"%s\"!" % title_txt
		_save_status_lbl.modulate = Color(0.28, 0.96, 0.58, 1.0)
	_show_toast("✓ Nivel \"%s\" guardado en MIS CREACIONES" % title_txt, Color(0.28, 0.96, 0.58, 1.0), 3.0)


func _load_from_file(file_path: String) -> void:
	var data: Dictionary = CustomStageStorage.load_creation(file_path)
	if data.is_empty():
		return
	_clear_entire_stage()
	_current_file_path = file_path
	_current_difficulty = str(data.get("difficulty", "PRÁCTICA"))
	_apply_theme(str(data.get("theme", "night_studio")))
	if _title_edit != null:
		_title_edit.text = str(data.get("title", "Mi Escenario"))
	if _desc_edit != null:
		_desc_edit.text = str(data.get("description", ""))

	var items_v: Variant = data.get("items", [])
	if items_v is Array:
		for raw_it: Variant in (items_v as Array):
			if raw_it is Dictionary:
				_spawn_item_record(raw_it as Dictionary, false)

	var enemies_v: Variant = data.get("enemies", [])
	if enemies_v is Array:
		for raw_en: Variant in (enemies_v as Array):
			if raw_en is Dictionary:
				_spawn_enemy_record(raw_en as Dictionary, false)

	_refresh_diff_buttons()
	_refresh_summary()


func _set_drawer_open(open_state: bool) -> void:
	_is_drawer_open = open_state
	if _drawer_root != null:
		_drawer_root.visible = open_state
	if _player != null:
		_player.input_blocked_by_ui = open_state
	if open_state:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_refresh_summary()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_refresh_build_bar()


func _set_build_mode(active: bool) -> void:
	_is_build_mode = active
	if not active:
		_is_paint_mode = false
	if _player != null:
		_player.suppress_combat_actions = active
	if _ghost_root != null:
		_ghost_root.visible = active and not _is_paint_mode and not _is_drawer_open
	if active and not _is_paint_mode:
		_sync_ghost_shape()
	_refresh_paint_ui()
	_refresh_build_bar()


func _set_paint_mode(active: bool) -> void:
	_is_paint_mode = active
	if active and _selected_texture_id.is_empty():
		_selected_texture_id = "brick"
	if _ghost_root != null:
		_ghost_root.visible = _is_build_mode and not _is_paint_mode and not _is_drawer_open
	_refresh_paint_ui()
	_refresh_build_bar()
	if active:
		var td: Dictionary = _get_texture_def(_selected_texture_id)
		var tname: String = str(td.get("label", _selected_texture_id))
		_show_toast("🎨 MODO PINTAR TEXTURA (%s)  •  Apunta a un objeto y [Clic Izq]" % tname.to_upper(), Color(0.98, 0.82, 0.34, 1.0), 2.4)


func _refresh_paint_ui() -> void:
	if _paint_mode_btn != null:
		_paint_mode_btn.text = "🎨 PINTANDO TEXTURA [T] — ACTIVO" if _is_paint_mode else "🎨 MODO PINTAR OBJETOS [T]"
		_style_btn(
			_paint_mode_btn,
			Color(0.36, 0.26, 0.08, 0.96) if _is_paint_mode else Color(0.10, 0.16, 0.22, 0.92),
			Color(1.0, 0.80, 0.28, 0.95) if _is_paint_mode else Color(0.45, 0.68, 0.84, 0.60)
		)
	for tid_k: Variant in _tex_buttons.keys():
		var tid_s: String = str(tid_k)
		var b: Button = _tex_buttons[tid_k] as Button
		if b == null:
			continue
		var is_sel: bool = (tid_s == _selected_texture_id)
		_style_btn(
			b,
			Color(0.28, 0.22, 0.08, 0.96) if is_sel else Color(0.08, 0.12, 0.17, 0.90),
			Color(1.0, 0.82, 0.30, 0.95) if is_sel else Color(0.32, 0.44, 0.56, 0.48)
		)


func _refresh_build_bar() -> void:
	if _build_bar != null:
		_build_bar.visible = _is_build_mode and not _is_drawer_open
	if _build_bar_lbl != null and _is_build_mode:
		if _is_paint_mode:
			var td: Dictionary = _get_texture_def(_selected_texture_id)
			var tlabel: String = str(td.get("label", "Concreto")).to_upper()
			_build_bar_lbl.text = "🎨 PINTAR TEXTURA: %s  —  [Clic Izq] Pintar objeto  •  [T] Volver a construir  •  [Clic Der] Borrar  •  [B] Combate" % tlabel
		else:
			var def: Dictionary = _get_piece_def(_selected_piece_id)
			_build_bar_lbl.text = "CONSTRUCTOR: %s  (Rot %d° | Altura %.1fm)  —  [Clic Izq] Colocar  •  [R] Rotar  •  [Q/E] Altura  •  [T] Pintar  •  [Clic Der] Borrar  •  [B] Combate" % [
				str(def["label"]).to_upper(),
				int(round(_build_yaw_deg)),
				_build_elevation,
			]
	if _top_pill_lbl != null:
		_top_pill_lbl.text = "[TAB] EDITOR / PRÁCTICA   •   [B] %s   •   [T] PINTAR" % ("SALIR CONSTRUCTOR" if _is_build_mode else "MODO CONSTRUCTOR")


func _refresh_summary() -> void:
	if _count_summary_lbl != null:
		var alive_items: int = 0
		for it: Dictionary in _placed_items:
			if is_instance_valid(it.get("node")):
				alive_items += 1
		_count_summary_lbl.text = "Objetos en escena: %d   •   Spawns de enemigos: %d" % [alive_items, _placed_enemies.size()]


func _refresh_dummy_button() -> void:
	if _dummy_toggle_btn == null:
		return
	if _enemies_passive_dummy:
		_dummy_toggle_btn.text = "MODO ENEMIGOS: SACO PASIVO (NO ATACAN)"
		_style_btn(_dummy_toggle_btn, Color(0.14, 0.34, 0.44, 0.94), Color(0.32, 0.88, 1.0, 0.85))
	else:
		_dummy_toggle_btn.text = "MODO ENEMIGOS: IA DE COMBATE ACTIVA"
		_style_btn(_dummy_toggle_btn, Color(0.38, 0.14, 0.14, 0.94), Color(1.0, 0.38, 0.30, 0.85))


func _refresh_diff_buttons() -> void:
	var diffs: Array[String] = ["PRÁCTICA", "NORMAL", "ALTA", "EXPERTA"]
	for i: int in range(mini(_diff_buttons.size(), diffs.size())):
		var sel: bool = (diffs[i] == _current_difficulty)
		_style_btn(_diff_buttons[i], Color(0.12, 0.38, 0.44, 0.95) if sel else Color(0.08, 0.11, 0.16, 0.88), Color(0.32, 0.92, 0.96, 0.95) if sel else Color(0.35, 0.44, 0.54, 0.35))


func _refresh_theme_buttons() -> void:
	var themes: Array[String] = ["white_grid", "night_studio", "warm_hall"]
	for i: int in range(mini(_theme_buttons.size(), themes.size())):
		var sel: bool = (themes[i] == _current_theme)
		_style_btn(_theme_buttons[i], Color(0.12, 0.38, 0.32, 0.95) if sel else Color(0.08, 0.11, 0.16, 0.88), Color(0.28, 0.94, 0.62, 0.95) if sel else Color(0.35, 0.44, 0.54, 0.35))


func _show_toast(msg: String, col: Color, dur: float = 2.0) -> void:
	if _toast_lbl == null:
		return
	_toast_lbl.text = msg
	_toast_lbl.modulate = col
	_toast_lbl.visible = true
	_toast_timer = dur


func _switch_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, _tab_pages.size() - 1)
	for i: int in range(_tab_pages.size()):
		_tab_pages[i].visible = (i == _active_tab)
	for j: int in range(_tab_buttons.size()):
		var sel: bool = (j == _active_tab)
		_style_btn(_tab_buttons[j], Color(0.12, 0.36, 0.44, 0.96) if sel else Color(0.07, 0.10, 0.14, 0.86), Color(0.30, 0.90, 0.96, 0.95) if sel else Color(0.34, 0.44, 0.54, 0.35))
	_refresh_summary()


func _build_ui() -> void:
	# 1. Píldora discreta superior derecha indicando [TAB]
	_top_pill = PanelContainer.new()
	_top_pill.anchor_left = 1.0
	_top_pill.anchor_top = 0.0
	_top_pill.anchor_right = 1.0
	_top_pill.anchor_bottom = 0.0
	_top_pill.offset_left = -468.0
	_top_pill.offset_top = 16.0
	_top_pill.offset_right = -18.0
	_top_pill.offset_bottom = 48.0
	_top_pill.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_top_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_pill.add_theme_stylebox_override("panel", _make_panel_sb(Color(0.04, 0.06, 0.09, 0.78), Color(0.28, 0.86, 0.96, 0.55)))
	add_child(_top_pill)

	_top_pill_lbl = Label.new()
	_top_pill_lbl.text = "[TAB] EDITOR / PRÁCTICA   •   [B] MODO CONSTRUCTOR"
	_top_pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_top_pill_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_pill_lbl.add_theme_font_size_override("font_size", 11)
	_top_pill_lbl.modulate = Color(0.88, 0.96, 1.0, 0.95)
	_top_pill.add_child(_top_pill_lbl)

	# 2. Barra inferior de controles del Modo Constructor
	_build_bar = PanelContainer.new()
	_build_bar.visible = false
	_build_bar.anchor_left = 0.5
	_build_bar.anchor_top = 1.0
	_build_bar.anchor_right = 0.5
	_build_bar.anchor_bottom = 1.0
	_build_bar.offset_left = -450.0
	_build_bar.offset_top = -54.0
	_build_bar.offset_right = 450.0
	_build_bar.offset_bottom = -16.0
	_build_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bar.add_theme_stylebox_override("panel", _make_panel_sb(Color(0.03, 0.05, 0.08, 0.86), Color(0.24, 0.94, 0.70, 0.78)))
	add_child(_build_bar)

	_build_bar_lbl = Label.new()
	_build_bar_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_bar_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_build_bar_lbl.add_theme_font_size_override("font_size", 12)
	_build_bar_lbl.modulate = Color(0.94, 0.98, 1.0, 1.0)
	_build_bar.add_child(_build_bar_lbl)

	# 3. Toast de estado superior-central
	_toast_lbl = Label.new()
	_toast_lbl.visible = false
	_toast_lbl.anchor_left = 0.5
	_toast_lbl.anchor_top = 0.0
	_toast_lbl.anchor_right = 0.5
	_toast_lbl.anchor_bottom = 0.0
	_toast_lbl.offset_left = -360.0
	_toast_lbl.offset_top = 56.0
	_toast_lbl.offset_right = 360.0
	_toast_lbl.offset_bottom = 84.0
	_toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_lbl.add_theme_font_size_override("font_size", 14)
	_toast_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.05, 0.90))
	_toast_lbl.add_theme_constant_override("outline_size", 4)
	_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_lbl)

	# 4. Panel lateral derecho acoplable [TAB]
	_drawer_root = Control.new()
	_drawer_root.name = "PracticeEditorDrawer"
	_drawer_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drawer_root.visible = false
	_drawer_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drawer_root)

	var click_catcher: ColorRect = ColorRect.new()
	click_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	click_catcher.color = Color(0.02, 0.03, 0.05, 0.22)
	_drawer_root.add_child(click_catcher)

	var panel: PanelContainer = PanelContainer.new()
	panel.anchor_left = 1.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -410.0
	panel.offset_top = 14.0
	panel.offset_right = -14.0
	panel.offset_bottom = -14.0
	panel.add_theme_stylebox_override("panel", _make_panel_sb(Color(0.032, 0.044, 0.062, 0.94), Color(0.30, 0.86, 0.96, 0.62)))
	_drawer_root.add_child(panel)

	var root_vb: VBoxContainer = VBoxContainer.new()
	root_vb.add_theme_constant_override("separation", 10)
	panel.add_child(root_vb)

	var head_row: HBoxContainer = HBoxContainer.new()
	root_vb.add_child(head_row)

	var hdr: Label = Label.new()
	hdr.text = "PRÁCTICA & EDITOR"
	hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_theme_font_size_override("font_size", 18)
	hdr.modulate = Color(0.95, 0.98, 1.0, 1.0)
	head_row.add_child(hdr)

	var close_b: Button = Button.new()
	close_b.text = "CERRAR [TAB]"
	close_b.custom_minimum_size = Vector2(106, 30)
	close_b.add_theme_font_size_override("font_size", 11)
	_style_btn(close_b, Color(0.14, 0.18, 0.24, 0.92), Color(0.45, 0.60, 0.72, 0.55))
	close_b.pressed.connect(func() -> void: _set_drawer_open(false))
	head_row.add_child(close_b)

	# Pestañas: PRÁCTICA | EDITOR | GUARDAR
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	root_vb.add_child(tab_row)

	_tab_buttons.clear()
	_tab_pages.clear()
	var tab_names: Array[String] = ["PRÁCTICA", "EDITOR 3D", "GUARDAR"]
	for t_i: int in range(tab_names.size()):
		var tb: Button = Button.new()
		tb.text = tab_names[t_i]
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.custom_minimum_size = Vector2(0, 34)
		tb.add_theme_font_size_override("font_size", 12)
		var captured_i: int = t_i
		tb.pressed.connect(func() -> void: _switch_tab(captured_i))
		tab_row.add_child(tb)
		_tab_buttons.append(tb)

	_count_summary_lbl = Label.new()
	_count_summary_lbl.add_theme_font_size_override("font_size", 11)
	_count_summary_lbl.modulate = Color(0.64, 0.80, 0.88, 0.86)
	root_vb.add_child(_count_summary_lbl)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vb.add_child(scroll)

	var pages_holder: VBoxContainer = VBoxContainer.new()
	pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pages_holder)

	# --- PÁGINA 0: PRÁCTICA ---
	var p0: VBoxContainer = VBoxContainer.new()
	p0.add_theme_constant_override("separation", 8)
	pages_holder.add_child(p0)
	_tab_pages.append(p0)

	p0.add_child(_make_section_lbl("GENERAR ENEMIGOS DELANTE"))
	var e_grid: GridContainer = GridContainer.new()
	e_grid.columns = 2
	e_grid.add_theme_constant_override("h_separation", 6)
	e_grid.add_theme_constant_override("v_separation", 6)
	p0.add_child(e_grid)
	for e_pair: Array in [
		["+ Brawler", "enemy_brawler"],
		["+ Rusher", "enemy_rusher"],
		["+ Heavy", "enemy_heavy"],
		["+ El Carnicero", "enemy_boss"],
		["+ Don Moretti", "enemy_mafia_boss"],
	]:
		var eb: Button = Button.new()
		eb.text = str(e_pair[0])
		eb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eb.custom_minimum_size = Vector2(0, 34)
		eb.add_theme_font_size_override("font_size", 12)
		_style_btn(eb, Color(0.24, 0.10, 0.12, 0.92), Color(0.92, 0.36, 0.30, 0.65))
		var eid_cap: String = str(e_pair[1])
		eb.pressed.connect(func() -> void: _quick_spawn_in_front(eid_cap))
		e_grid.add_child(eb)

	_dummy_toggle_btn = Button.new()
	_dummy_toggle_btn.custom_minimum_size = Vector2(0, 36)
	_dummy_toggle_btn.add_theme_font_size_override("font_size", 12)
	_dummy_toggle_btn.pressed.connect(_toggle_enemies_dummy_mode)
	p0.add_child(_dummy_toggle_btn)
	_refresh_dummy_button()

	p0.add_child(_make_section_lbl("OBJETOS RÁPIDOS (AGARRAR / LANZAR / PARKOUR)"))
	var pr_grid: GridContainer = GridContainer.new()
	pr_grid.columns = 2
	pr_grid.add_theme_constant_override("h_separation", 6)
	pr_grid.add_theme_constant_override("v_separation", 6)
	p0.add_child(pr_grid)
	for p_pair: Array in [
		["+ Botella", "bottle"],
		["+ Extintor", "extinguisher"],
		["+ Caja Herram.", "toolbox"],
		["+ Tubo (Arma)", "pipe"],
		["+ Caja Parkour", "crate"],
		["+ Mesa", "table"],
	]:
		var pb: Button = Button.new()
		pb.text = str(p_pair[0])
		pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb.custom_minimum_size = Vector2(0, 32)
		pb.add_theme_font_size_override("font_size", 12)
		_style_btn(pb, Color(0.10, 0.18, 0.22, 0.92), Color(0.32, 0.78, 0.88, 0.55))
		var pid_cap: String = str(p_pair[1])
		pb.pressed.connect(func() -> void: _quick_spawn_in_front(pid_cap))
		pr_grid.add_child(pb)

	p0.add_child(_make_section_lbl("HERRAMIENTAS DEL JUGADOR"))
	var heal_b: Button = Button.new()
	heal_b.text = "CURAR 100% (HP / ESTAMINA / EQUILIBRIO)"
	heal_b.custom_minimum_size = Vector2(0, 36)
	heal_b.add_theme_font_size_override("font_size", 12)
	_style_btn(heal_b, Color(0.10, 0.34, 0.22, 0.94), Color(0.24, 0.94, 0.56, 0.80))
	heal_b.pressed.connect(_heal_player_full)
	p0.add_child(heal_b)

	var insp_b: Button = Button.new()
	insp_b.text = "★ PROBAR INSPIRACIÓN / LUCIDEZ"
	insp_b.custom_minimum_size = Vector2(0, 36)
	insp_b.add_theme_font_size_override("font_size", 12)
	_style_btn(insp_b, Color(0.12, 0.30, 0.42, 0.96), Color(0.56, 0.92, 1.0, 0.90))
	insp_b.pressed.connect(_trigger_test_inspiration)
	p0.add_child(insp_b)

	var clr_row: HBoxContainer = HBoxContainer.new()
	clr_row.add_theme_constant_override("separation", 6)
	p0.add_child(clr_row)

	var clr_e: Button = Button.new()
	clr_e.text = "LIMPIAR ENEMIGOS"
	clr_e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clr_e.custom_minimum_size = Vector2(0, 34)
	clr_e.add_theme_font_size_override("font_size", 11)
	_style_btn(clr_e, Color(0.22, 0.14, 0.10, 0.92), Color(0.95, 0.60, 0.26, 0.65))
	clr_e.pressed.connect(_clear_all_enemies)
	clr_row.add_child(clr_e)

	var clr_all: Button = Button.new()
	clr_all.text = "VACIAR TODO"
	clr_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clr_all.custom_minimum_size = Vector2(0, 34)
	clr_all.add_theme_font_size_override("font_size", 11)
	_style_btn(clr_all, Color(0.28, 0.10, 0.10, 0.92), Color(1.0, 0.36, 0.30, 0.65))
	clr_all.pressed.connect(_clear_entire_stage)
	clr_row.add_child(clr_all)

	# --- PÁGINA 1: EDITOR 3D ---
	var p1: VBoxContainer = VBoxContainer.new()
	p1.add_theme_constant_override("separation", 8)
	pages_holder.add_child(p1)
	_tab_pages.append(p1)

	var ed_tip: Label = Label.new()
	ed_tip.text = "Elige una pieza para entrar al Modo Constructor 3D. Apunta al suelo y usa [Clic Izq] para colocar, [R] rotar, [Q/E] altura, [Clic Der] borrar y [B] para probar peleando."
	ed_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ed_tip.add_theme_font_size_override("font_size", 11)
	ed_tip.modulate = Color(0.76, 0.86, 0.92, 0.88)
	p1.add_child(ed_tip)

	p1.add_child(_make_section_lbl("AMBIENTE DEL ESCENARIO"))
	var th_row: HBoxContainer = HBoxContainer.new()
	th_row.add_theme_constant_override("separation", 6)
	p1.add_child(th_row)
	_theme_buttons.clear()
	for th_pair: Array in [["BLANCO", "white_grid"], ["NOCHE", "night_studio"], ["PASILLO", "warm_hall"]]:
		var thb: Button = Button.new()
		thb.text = str(th_pair[0])
		thb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		thb.custom_minimum_size = Vector2(0, 30)
		thb.add_theme_font_size_override("font_size", 11)
		var tid: String = str(th_pair[1])
		thb.pressed.connect(func() -> void: _apply_theme(tid))
		th_row.add_child(thb)
		_theme_buttons.append(thb)
	_refresh_theme_buttons()

	p1.add_child(_make_section_lbl("PALETA DE PIEZAS Y SPAWNS"))
	var pal_grid: GridContainer = GridContainer.new()
	pal_grid.columns = 2
	pal_grid.add_theme_constant_override("h_separation", 6)
	pal_grid.add_theme_constant_override("v_separation", 6)
	p1.add_child(pal_grid)

	for piece: Dictionary in PIECE_CATALOG:
		var pb2: Button = Button.new()
		pb2.text = str(piece["label"])
		pb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pb2.custom_minimum_size = Vector2(0, 32)
		pb2.add_theme_font_size_override("font_size", 11)
		var is_en: bool = str(piece["cat"]) == "enemy"
		_style_btn(pb2, Color(0.24, 0.11, 0.12, 0.92) if is_en else Color(0.08, 0.14, 0.19, 0.92), Color(0.95, 0.42, 0.32, 0.60) if is_en else Color(0.28, 0.82, 0.72, 0.55))
		var pid_c: String = str(piece["id"])
		pb2.pressed.connect(func() -> void:
			_selected_piece_id = pid_c
			_is_paint_mode = false
			_set_build_mode(true)
			_set_drawer_open(false)
			_show_toast("Constructor: %s ([Clic Izq] colocar • [T] pintar • [B] combatir)" % str(piece["label"]), Color(0.32, 0.96, 0.74, 1.0), 2.2)
		)
		pal_grid.add_child(pb2)

	p1.add_child(_make_section_lbl("TEXTURAS PBR Y PINTAR OBJETOS"))
	_paint_mode_btn = Button.new()
	_paint_mode_btn.custom_minimum_size = Vector2(0, 34)
	_paint_mode_btn.add_theme_font_size_override("font_size", 11)
	_paint_mode_btn.pressed.connect(func() -> void:
		_set_build_mode(true)
		_set_paint_mode(true)
		_set_drawer_open(false)
	)
	p1.add_child(_paint_mode_btn)

	var tex_grid: GridContainer = GridContainer.new()
	tex_grid.columns = 2
	tex_grid.add_theme_constant_override("h_separation", 6)
	tex_grid.add_theme_constant_override("v_separation", 5)
	p1.add_child(tex_grid)
	_tex_buttons.clear()

	var def_tb: Button = Button.new()
	def_tb.text = "Por Defecto"
	def_tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_tb.custom_minimum_size = Vector2(0, 28)
	def_tb.add_theme_font_size_override("font_size", 11)
	def_tb.pressed.connect(func() -> void:
		_selected_texture_id = ""
		_refresh_paint_ui()
		_show_toast("Textura: Predeterminada de cada objeto", Color(0.76, 0.88, 0.96, 1.0), 1.4)
	)
	tex_grid.add_child(def_tb)
	_tex_buttons[""] = def_tb

	for td: Dictionary in TEXTURE_CATALOG:
		var tbtn: Button = Button.new()
		tbtn.text = str(td["label"])
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 28)
		tbtn.add_theme_font_size_override("font_size", 11)
		var tid_cap: String = str(td["id"])
		var tlbl_cap: String = str(td["label"])
		tbtn.pressed.connect(func() -> void:
			_selected_texture_id = tid_cap
			_set_build_mode(true)
			_set_paint_mode(true)
			_set_drawer_open(false)
			_show_toast("🎨 Textura lista: %s  ([Clic Izq] pintar • [T] construir)" % tlbl_cap.to_upper(), Color(0.98, 0.82, 0.34, 1.0), 2.2)
		)
		tex_grid.add_child(tbtn)
		_tex_buttons[tid_cap] = tbtn
	_refresh_paint_ui()

	var undo_b: Button = Button.new()
	undo_b.text = "↶ DESHACER ÚLTIMO [Z]"
	undo_b.custom_minimum_size = Vector2(0, 34)
	undo_b.add_theme_font_size_override("font_size", 12)
	_style_btn(undo_b, Color(0.14, 0.16, 0.22, 0.92), Color(0.62, 0.74, 0.86, 0.55))
	undo_b.pressed.connect(_undo_last_placed)
	p1.add_child(undo_b)

	# --- PÁGINA 2: GUARDAR EN MIS CREACIONES ---
	var p2: VBoxContainer = VBoxContainer.new()
	p2.add_theme_constant_override("separation", 10)
	pages_holder.add_child(p2)
	_tab_pages.append(p2)

	p2.add_child(_make_section_lbl("NOMBRE DEL ESCENARIO"))
	_title_edit = LineEdit.new()
	_title_edit.placeholder_text = "Ej: Mi Callejón de Práctica"
	_title_edit.text = "Mi Arena de Práctica"
	_title_edit.custom_minimum_size = Vector2(0, 36)
	p2.add_child(_title_edit)

	p2.add_child(_make_section_lbl("DESCRIPCIÓN"))
	_desc_edit = LineEdit.new()
	_desc_edit.placeholder_text = "Describe tu escenario o reto..."
	_desc_edit.text = "Nivel personalizado creado en el editor."
	_desc_edit.custom_minimum_size = Vector2(0, 36)
	p2.add_child(_desc_edit)

	p2.add_child(_make_section_lbl("ETIQUETA DE DIFICULTAD"))
	var df_row: HBoxContainer = HBoxContainer.new()
	df_row.add_theme_constant_override("separation", 5)
	p2.add_child(df_row)
	_diff_buttons.clear()
	for d_lbl: String in ["PRÁCTICA", "NORMAL", "ALTA", "EXPERTA"]:
		var db: Button = Button.new()
		db.text = d_lbl
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.custom_minimum_size = Vector2(0, 30)
		db.add_theme_font_size_override("font_size", 10)
		var dc: String = d_lbl
		db.pressed.connect(func() -> void:
			_current_difficulty = dc
			_refresh_diff_buttons()
		)
		df_row.add_child(db)
		_diff_buttons.append(db)
	_refresh_diff_buttons()

	var save_btn: Button = Button.new()
	save_btn.text = "💾 GUARDAR EN MIS CREACIONES"
	save_btn.custom_minimum_size = Vector2(0, 44)
	save_btn.add_theme_font_size_override("font_size", 13)
	_style_btn(save_btn, Color(0.10, 0.42, 0.28, 0.96), Color(0.24, 0.96, 0.58, 0.92))
	save_btn.pressed.connect(func() -> void: _save_current_creation(false))
	p2.add_child(save_btn)

	var save_copy_btn: Button = Button.new()
	save_copy_btn.text = "GUARDAR COMO COPIA NUEVA"
	save_copy_btn.custom_minimum_size = Vector2(0, 34)
	save_copy_btn.add_theme_font_size_override("font_size", 11)
	_style_btn(save_copy_btn, Color(0.10, 0.16, 0.24, 0.92), Color(0.42, 0.72, 0.92, 0.65))
	save_copy_btn.pressed.connect(func() -> void: _save_current_creation(true))
	p2.add_child(save_copy_btn)

	_save_status_lbl = Label.new()
	_save_status_lbl.text = ""
	_save_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_status_lbl.add_theme_font_size_override("font_size", 12)
	p2.add_child(_save_status_lbl)

	var menu_btn: Button = Button.new()
	menu_btn.text = "← IR AL MENÚ (VER MIS CREACIONES)"
	menu_btn.custom_minimum_size = Vector2(0, 38)
	menu_btn.add_theme_font_size_override("font_size", 12)
	_style_btn(menu_btn, Color(0.12, 0.14, 0.20, 0.92), Color(0.58, 0.68, 0.80, 0.55))
	menu_btn.pressed.connect(func() -> void:
		CustomStageStorage.clear_pending()
		if SceneTransitionLoader != null:
			SceneTransitionLoader.load_scene("res://scenes/ui/MainMenu.tscn", "MENÚ PRINCIPAL", "Volviendo al menú...", Color(0.18, 0.94, 0.52, 1.0), false)
		else:
			get_tree().change_scene_to_file("res://scenes/ui/MainMenu.tscn")
	)
	p2.add_child(menu_btn)

	_switch_tab(0)


func _make_section_lbl(txt: String) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 11)
	l.modulate = Color(0.46, 0.88, 0.96, 0.92)
	return l


func _make_panel_sb(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = 2
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 12
	sb.content_margin_bottom = 12
	return sb


func _style_btn(btn: Button, bg: Color, border: Color) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.border_width_left = 2
	normal.border_width_top = 1
	normal.border_width_right = 1
	normal.border_width_bottom = 1
	normal.corner_radius_top_left = 4
	normal.corner_radius_top_right = 4
	normal.corner_radius_bottom_left = 4
	normal.corner_radius_bottom_right = 4
	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.14)
	hover.border_color = border.lightened(0.20)
	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.15)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 1.0))
