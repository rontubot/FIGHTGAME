class_name HumanoidSkeletonDriver
extends Node3D
## Adaptador universal de Skeleton3D humanoide (Mixamo / Blender GLB) conectado a nuestro rig físico procedural.
## - Detecta automáticamente huesos con cualquier prefijo (`mixamorig:`, `mixamorig10:`, sin prefijo).
## - Transfiere en cada frame las rotaciones físicas con resortes (boxeo, guardia 360°, brazos inerciales,
##   llaves en 3 fases, sprint, sigilo, stuns y caídas direccionales de Equilibrio) sin distorsionar la malla.
## - Cierra los puños automáticamente al entrar en guardia y adjunta sockets reales (`hand_l`, `hand_r`, `weapon_socket`, `foot_l`, `foot_r`).

@export var model_scene: PackedScene = null
## Turno de reparto de modelos por tipo de luchador (compartido por todos los enemigos)
static var _model_turns: Dictionary = {}
@export var model_yaw_offset_deg: float = 180.0
@export var apply_wet_rain_sheen: bool = true
@export var hips_rest_height_ref: float = 0.92

var skeleton: Skeleton3D = null
var weapon_visual: Node3D = null
var hurtbox_areas: Array[Area3D] = []

const HURTBOX_COLLISION_LAYER: int = 64
const CORPSE_COLLISION_LAYER: int = 16
const CORPSE_COLLISION_MASK: int = 17 # Capa 1 (Mundo/Escaleras/Puertas/Cajas) + Capa 16 (Otros cadáveres)

var _visual_root: Node3D = null
var _stickman: ProceduralStickmanAnimator = null
var _model_holder: Node3D = null
var _initialized: bool = false
var _is_low_perf: bool = false
var _is_player_owner: bool = false
var _owner_combat: CombatComponent = null
var _owner_fighter: Node3D = null
var _dead_settle_timer: float = 0.0
var _lod_frame_counter: int = 0
var _bone_index_cache: Dictionary = {}

## Sistema de física Ragdoll articulado 1:1 en escala real (metros) para cadáveres:
## funciona con modelos Mixamo 0.01 o 1.0, colisiona con pisos/escaleras/puertas/cajas y reacciona al caminar encima.
var _ragdoll_active: bool = false
var _ragdoll_frozen: bool = false
var _ragdoll_root: Node3D = null
var _ragdoll_parts: Array[Dictionary] = []
var _ragdoll_body_by_suffix: Dictionary = {}
var _ragdoll_hips_body: RigidBody3D = null
var _ragdoll_hips_local_offset: Vector3 = Vector3.ZERO
var _ragdoll_interp_bones: Array[Dictionary] = []
var _ragdoll_settle_timer: float = 0.0
var _ragdoll_wake_timer: float = 0.0
var _ragdoll_nudge_cooldown: float = 0.0
## Caída física de un luchador VIVO (derribo): mismo ragdoll, pero vuelve al control muscular al levantarse.
var _living_fall: bool = false
var _recover_elapsed: float = 0.0
var _recover_duration: float = 0.0
var _recover_rot: Dictionary = {}
var _recover_hips_pos: Vector3 = Vector3.ZERO

## Golpe dirigido: la mano o el pie que ataca viaja hasta el punto real del rival (IK), no a una pose fija.
var _reach_socket: StringName = &""
var _reach_world: Vector3 = Vector3.ZERO
var _reach_curve: Vector3 = Vector3.ZERO
var _reach_w: float = 0.0
var _reach_elapsed: float = 0.0
var _reach_duration: float = 0.1
var _reach_release: float = 0.0
var _reach_contact: bool = false
var _reach_recoil_dir: Vector3 = Vector3.ZERO
var _reach_max_ext: float = 0.985 # Extensión máxima del brazo: ganchos y uppercuts llegan con el codo doblado
var _reach_solve_ext: float = 0.985
var _reach_solve_min: float = 0.42
var _reach_tails: Dictionary = {} # mano del golpe anterior -> punto (marco del personaje) desde el que vuelve
const REACH_TAIL_TIME: float = 0.20
var _reach_release_t: float = 0.0
## Sombra de contacto suave bajo pies / cuerpo ragdoll (elimina sensación de flotación en todos los Stages y en WebGL2)
var _contact_shadow_mesh: MeshInstance3D = null
var _contact_shadow_mat: ShaderMaterial = null
## Sistema PBR unificado de sangre, cortes, moretones y ropa empapada anclados en pose de reposo (`character_pbr_wounds.gdshader`)
var _wound_target_surfaces: Array[Dictionary] = []
var _wound_shader_mats: Array[ShaderMaterial] = []
var _wound_overlay_attached: bool = false
## Luz de borde: color y dirección de la luz dominante alrededor del personaje
var _rim_mats: Array[ShaderMaterial] = []
var _rim_timer: float = 0.0
var _rim_color: Vector3 = Vector3(0.55, 0.65, 0.80)
var _rim_dir: Vector3 = Vector3.UP
var _rim_strength: float = -1.0 # -1 = aún sin calcular
## Luces del escenario, compartidas por todos los personajes
static var _stage_lights: Array[Light3D] = []
static var _stage_lights_ms: int = -100000
const RIM_INTERVAL: float = 0.2
var _wound_marks: Array[Dictionary] = []
var _wound_mark_cursor: int = 0
var _wound_zone_head: float = 0.0
var _wound_zone_torso: float = 0.0
var _wound_zone_larm: float = 0.0
var _wound_zone_rarm: float = 0.0
var _wound_zone_legs: float = 0.0
var _wound_knuckle_l: float = 0.0
var _wound_knuckle_r: float = 0.0
var _wound_rest_bounds_min: Vector3 = Vector3(-0.95, -0.05, -0.30)
var _wound_rest_bounds_size: Vector3 = Vector3(1.90, 1.90, 0.60)
var _wound_rest_centers: Dictionary = {}
var _wound_bone_ibm_inv: Dictionary = {}
## Pieles de todas las piezas: en modelos por piezas (zapatos, traje, cuerpo…) cada una solo conoce sus huesos
var _wound_skins: Array[Skin] = []

## Mapeo jerárquico padre -> hijo: cada entrada enlaza un hueso del Skeleton3D con un joint del rig procedural
var _bone_links: Array[Dictionary] = []
var _hips_bone_idx: int = -1
var _hips_rest_pose_pos: Vector3 = Vector3.ZERO
var _hips_parent_global_rest_char: Basis = Basis.IDENTITY
var _skel_to_visual_xform: Transform3D = Transform3D.IDENTITY
var _skel_to_visual_basis_ortho: Basis = Basis.IDENTITY
var _visual_to_skel_pos_basis: Basis = Basis.IDENTITY

## Solver de contacto exacto pies-suelo + IK analítico de 2 huesos (cadera->rodilla->tobillo) + anclaje anti-deslizamiento
var _upleg_bone_l: int = -1
var _upleg_bone_r: int = -1
var _leg_bone_l: int = -1
var _leg_bone_r: int = -1
var _foot_bone_l: int = -1
var _foot_bone_r: int = -1
var _foot_rest_y_char: float = 0.10
var _toe_rest_y_char: float = 0.03
var _foot_toe_len_char: float = 0.13
var _foot_rest_fwd_l: Vector3 = Vector3(0.0, 0.0, -1.0)
var _foot_rest_fwd_r: Vector3 = Vector3(0.0, 0.0, -1.0)
var _ground_offset_y: float = 0.0
var _floor_normal_world: Vector3 = Vector3.UP
var _floor_normal_smooth: Vector3 = Vector3.UP
var _stair_step_l_y: float = 0.0
var _stair_step_r_y: float = 0.0
var _on_stair_steps: bool = false
var _foot_pin_active_l: bool = false
var _foot_pin_active_r: bool = false
var _foot_pin_world_l: Vector3 = Vector3.ZERO
var _foot_pin_world_r: Vector3 = Vector3.ZERO
var _foot_pin_yaw_l: float = 0.0
var _foot_pin_yaw_r: float = 0.0
var _foot_ik_smooth_l: Vector3 = Vector3.ZERO
var _foot_ik_smooth_r: Vector3 = Vector3.ZERO
var _foot_ik_init_l: bool = false
var _foot_ik_init_r: bool = false

## Solver de contacto exacto manos-superficie (IK analítico de 2 huesos hombro->codo->muñeca + palma plana contra pared/objeto)
var _arm_bone_l: int = -1
var _forearm_bone_l: int = -1
var _hand_bone_l: int = -1
var _arm_bone_r: int = -1
var _forearm_bone_r: int = -1
var _hand_bone_r: int = -1
var _hand_palm_to_bone_l: Basis = Basis.IDENTITY
var _hand_palm_to_bone_r: Basis = Basis.IDENTITY
var _hand_palm_ready_l: bool = false
var _hand_palm_ready_r: bool = false
var _env_hand_target_w_l: float = 0.0
var _env_hand_target_w_r: float = 0.0
var _env_hand_smooth_w_l: float = 0.0
var _env_hand_smooth_w_r: float = 0.0
var _env_hand_world_pos_l: Vector3 = Vector3.ZERO
var _env_hand_world_pos_r: Vector3 = Vector3.ZERO
var _env_hand_smooth_pos_l: Vector3 = Vector3.ZERO
var _env_hand_smooth_pos_r: Vector3 = Vector3.ZERO
var _env_hand_world_norm_l: Vector3 = Vector3.BACK
var _env_hand_world_norm_r: Vector3 = Vector3.BACK
var _env_hand_smooth_norm_l: Vector3 = Vector3.BACK
var _env_hand_smooth_norm_r: Vector3 = Vector3.BACK
var _env_hand_pos_init_l: bool = false
var _env_hand_pos_init_r: bool = false
var _parkour_hand_ik_w_l: float = 0.0
var _parkour_hand_ik_w_r: float = 0.0
var _parkour_hand_pos_l: Vector3 = Vector3.ZERO
var _parkour_hand_pos_r: Vector3 = Vector3.ZERO
var _parkour_hand_norm_l: Vector3 = Vector3.UP
var _parkour_hand_norm_r: Vector3 = Vector3.UP

## Huesos de dedos y puntas de pie con ejes anatómicos exactos calculados desde el rest-pose del modelo 3D
var _finger_entries_l: Array[Dictionary] = []
var _finger_entries_r: Array[Dictionary] = []
var _thumb_entries_l: Array[Dictionary] = []
var _thumb_entries_r: Array[Dictionary] = []
var _toe_bone_l: int = -1
var _toe_bone_r: int = -1
var _toe_rest_l: Quaternion = Quaternion.IDENTITY
var _toe_rest_r: Quaternion = Quaternion.IDENTITY
var _toe_up_axis_l: Vector3 = Vector3(-1.0, 0.0, 0.0)
var _toe_up_axis_r: Vector3 = Vector3(-1.0, 0.0, 0.0)
var _toe_bend_l: float = 0.0
var _toe_bend_r: float = 0.0
var _grip_l: float = 0.18
var _grip_r: float = 0.18
var _splay_l: float = 0.12
var _splay_r: float = 0.12
var _hand_anim_time: float = 0.0
## Transformación local exacta del hueco de la palma derecha (para sujetar armas sin traspasar la mano)
var _rhand_grip_local_xform: Transform3D = Transform3D.IDENTITY
var _rhand_grip_ready: bool = false
## Suavizado independiente de FPS por cuaterniones por hueso (elimina micro-tirones en hombros, columna y muñecas)
var _smoothed_bone_rot: Dictionary = {}

# Límites anatómicos del esqueleto final (grados)
const SPINE_ROM: Vector4 = Vector4(34.0, 72.0, 34.0, 52.0) # extensión atrás, flexión adelante, lateral, giro
const NECK_ROM: Vector4 = Vector4(52.0, 48.0, 38.0, 78.0)
const ELBOW_MAX_FLEX: float = 146.0
const SHOULDER_ROLL_IN: float = 95.0
const SHOULDER_ROLL_OUT: float = 85.0
const FOREARM_TWIST: float = 85.0
const SHIN_TWIST: float = 20.0
const ANKLE_MAX: float = 60.0
# Velocidad angular máxima por hueso (grados/s): un puñetazo real ronda 1000-1500 en hombro y codo
const BONE_MAX_SPEED: Dictionary = {
	"LeftUpLeg": 1000.0, "RightUpLeg": 1000.0, "LeftLeg": 1600.0, "RightLeg": 1600.0,
	"LeftFoot": 1500.0, "RightFoot": 1500.0,
}
const ARM_MAX_SPEED: float = 1250.0
const ELBOW_MAX_SPEED: float = 1700.0
var _anat_prev_rot: Dictionary = {}
var _anat_prev_arm: Dictionary = {} # hueso del brazo -> [dirección en el pecho, giro del húmero, flexión, pronación]
var _anat_speed_bones: Dictionary = {}
var _anat_spine_idx: PackedInt32Array = PackedInt32Array()
var _anat_neck_idx: PackedInt32Array = PackedInt32Array()
var _smoothed_hips_pos: Vector3 = Vector3.ZERO
var _hips_pos_initialized: bool = false

## Bases T-Pose de referencia de los brazos del rig procedural (donde rotation=0 cuelga hacia -Y)
var _tpose_left_arm_inv: Basis = Basis.IDENTITY
var _tpose_right_arm_inv: Basis = Basis.IDENTITY


func _ready() -> void:
	# Ejecutar estrictamente DESPUÉS de ProceduralStickmanAnimator._process (priority 0)
	process_priority = 10
	ensure_initialized()


func ensure_initialized() -> void:
	if _initialized:
		return
	_initialized = true
	_is_low_perf = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())

	_visual_root = get_parent() as Node3D
	if _visual_root != null:
		_stickman = _visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator
		var owner_node: Node = _visual_root.get_parent()
		if owner_node != null:
			_owner_fighter = owner_node as Node3D
			_is_player_owner = (owner_node is PlayerController) or owner_node.is_in_group(&"player")
			_owner_combat = owner_node.get_node_or_null("Components/CombatComponent") as CombatComponent

	# En el rig procedural, los brazos cuelgan hacia (0, -1, 0).
	# Rz(-90°) lleva (0,-1,0) a (-1,0,0) [Brazo Izq T-Pose] -> su inversa es Rz(+90°)
	# Rz(+90°) lleva (0,-1,0) a (+1,0,0) [Brazo Der T-Pose] -> su inversa es Rz(-90°)
	_tpose_left_arm_inv = Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5))
	_tpose_right_arm_inv = Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5))

	_pick_model_from_stats()

	if model_scene == null:
		return

	_model_holder = Node3D.new()
	_model_holder.name = "ModelHolder"
	_model_holder.rotation.y = deg_to_rad(model_yaw_offset_deg)
	add_child(_model_holder)

	var inst: Node = model_scene.instantiate()
	_model_holder.add_child(inst)

	_disable_embedded_animation_players(inst)
	_configure_character_meshes_and_materials(inst)

	skeleton = _find_skeleton(inst)
	if skeleton == null:
		push_warning("HumanoidSkeletonDriver: No se encontró Skeleton3D en %s." % model_scene.resource_path)
		return
	_rebuild_bone_index_cache()

	# Ocultar las mallas geométricas placeholder del stickman manteniendo vivos sus 19 joints físicos
	if _stickman != null:
		_stickman.ensure_rig_built()
		_stickman.set_procedural_meshes_visible(false)

	_cache_skeleton_mapping()
	_attach_combat_sockets()
	_attach_bone_hurtboxes()
	_build_contact_shadow()
	# Desde el principio: así el primer golpe no cambia el acabado ni provoca un tirón al hornear la malla
	_ensure_wound_overlay_attached()
	_attach_hair_shader(inst)
	_rim_timer = randf() * RIM_INTERVAL


## Cada ficha de luchador puede traer su propio modelo; con varios, los reparte por turnos.
func _pick_model_from_stats() -> void:
	var fighter: FighterBase = _owner_fighter as FighterBase
	if fighter == null or fighter.stats == null or fighter.stats.model_scenes.is_empty():
		return
	var options: Array[PackedScene] = fighter.stats.model_scenes
	var key: StringName = fighter.stats.character_id
	var turn: int = int(_model_turns.get(key, 0))
	_model_turns[key] = turn + 1
	var picked: PackedScene = options[turn % options.size()]
	if picked != null:
		model_scene = picked


func set_weapon_visible(show_weapon: bool) -> void:
	if weapon_visual != null:
		weapon_visual.visible = show_weapon


func is_ragdoll_active() -> bool:
	return _ragdoll_active


## Activa física real de Ragdoll articulado (11 cuerpos rígidos 1:1 en metros + articulaciones ConeTwist3D)
## partiendo desde la pose exacta del frame del impacto mortal (cero salto visual y 100% inmune a escala 0.01 Mixamo).
func activate_ragdoll_physics(
	impulse_dir: Vector3 = Vector3.ZERO,
	impulse_strength: float = 1.0,
	struck_bone_suffix: String = "Spine2"
) -> void:
	if _ragdoll_active and _living_fall:
		_convert_living_fall_to_corpse(impulse_dir, impulse_strength, struck_bone_suffix)
		return
	if _ragdoll_active or skeleton == null or not is_inside_tree():
		return
	_ragdoll_active = true
	_reach_socket = &""
	_reach_tails.clear()
	_recover_duration = 0.0
	_ragdoll_frozen = false
	_ragdoll_settle_timer = 0.0
	_ragdoll_wake_timer = 3.2

	# Desactivar hurtboxes del cadáver para no interceptar golpes dirigidos a enemigos vivos
	if not _living_fall:
		_disable_hurtboxes()

	# Relajar manos del cadáver con curvatura natural (nunca palma tiesa abierta)
	_apply_hand_fingers(_finger_entries_l, _thumb_entries_l, 0.36, 0.04, false, 0.0)
	_apply_hand_fingers(_finger_entries_r, _thumb_entries_r, 0.36, 0.04, false, 1.7)

	# Contenedor en coordenadas reales de mundo (top_level = true -> escala 1.0 limpia)
	_ragdoll_root = Node3D.new()
	_ragdoll_root.name = "RagdollRig"
	_ragdoll_root.top_level = true
	add_child(_ragdoll_root)
	_ragdoll_root.global_transform = Transform3D.IDENTITY

	_ragdoll_parts.clear()
	_ragdoll_body_by_suffix.clear()
	_ragdoll_interp_bones.clear()
	_ragdoll_hips_body = null

	var phys_mat: PhysicsMaterial = PhysicsMaterial.new()
	phys_mat.friction = 0.84
	phys_mat.bounce = 0.05

	var specs: Array[Dictionary] = [
		{"suffix": "Hips", "child": "Spine", "parent": "", "mass": 14.5, "radius": 0.135, "min_len": 0.18, "max_len": 0.28, "swing": 0.0, "twist": 0.0},
		{"suffix": "Spine2", "child": "Neck", "parent": "Hips", "mass": 20.0, "radius": 0.145, "min_len": 0.28, "max_len": 0.42, "swing": 34.0, "twist": 24.0},
		{"suffix": "Head", "child": "HeadTop_End", "parent": "Spine2", "mass": 4.8, "radius": 0.105, "min_len": 0.16, "max_len": 0.24, "swing": 42.0, "twist": 34.0},
		{"suffix": "LeftArm", "child": "LeftForeArm", "parent": "Spine2", "mass": 3.2, "radius": 0.060, "min_len": 0.22, "max_len": 0.34, "swing": 76.0, "twist": 38.0},
		{"suffix": "LeftForeArm", "child": "LeftHand", "parent": "LeftArm", "mass": 2.2, "radius": 0.050, "min_len": 0.22, "max_len": 0.32, "swing": 62.0, "twist": 26.0},
		{"suffix": "RightArm", "child": "RightForeArm", "parent": "Spine2", "mass": 3.2, "radius": 0.060, "min_len": 0.22, "max_len": 0.34, "swing": 76.0, "twist": 38.0},
		{"suffix": "RightForeArm", "child": "RightHand", "parent": "RightArm", "mass": 2.2, "radius": 0.050, "min_len": 0.22, "max_len": 0.32, "swing": 62.0, "twist": 26.0},
		{"suffix": "LeftUpLeg", "child": "LeftLeg", "parent": "Hips", "mass": 8.5, "radius": 0.086, "min_len": 0.34, "max_len": 0.48, "swing": 64.0, "twist": 28.0},
		{"suffix": "LeftLeg", "child": "LeftFoot", "parent": "LeftUpLeg", "mass": 5.0, "radius": 0.066, "min_len": 0.34, "max_len": 0.48, "swing": 58.0, "twist": 18.0},
		{"suffix": "RightUpLeg", "child": "RightLeg", "parent": "Hips", "mass": 8.5, "radius": 0.086, "min_len": 0.34, "max_len": 0.48, "swing": 64.0, "twist": 28.0},
		{"suffix": "RightLeg", "child": "RightFoot", "parent": "RightUpLeg", "mass": 5.0, "radius": 0.066, "min_len": 0.34, "max_len": 0.48, "swing": 58.0, "twist": 18.0},
	]

	var skel_global_xf: Transform3D = skeleton.global_transform
	var skel_global_basis_ortho: Basis = skel_global_xf.basis.orthonormalized()

	for spec: Dictionary in specs:
		var suffix: String = str(spec["suffix"])
		var b_idx: int = _find_bone_by_suffix(suffix)
		if b_idx < 0:
			continue

		var bone_pose_global: Transform3D = skeleton.get_bone_global_pose(b_idx)
		var bone_world_origin: Vector3 = skel_global_xf * bone_pose_global.origin
		var bone_world_basis: Basis = (skel_global_basis_ortho * bone_pose_global.basis).orthonormalized()

		var seg_vec: Vector3 = Vector3.ZERO
		var child_suffix: String = str(spec["child"])
		var c_idx: int = _find_bone_by_suffix(child_suffix)
		if c_idx >= 0:
			var child_world_origin: Vector3 = skel_global_xf * skeleton.get_bone_global_pose(c_idx).origin
			seg_vec = child_world_origin - bone_world_origin
		if seg_vec.length_squared() < 0.0025:
			seg_vec = bone_world_basis.y * float(spec["min_len"])

		var seg_len: float = clampf(seg_vec.length(), float(spec["min_len"]), float(spec["max_len"]))
		var seg_dir: Vector3 = seg_vec.normalized()
		var cap_basis: Basis = _build_capsule_basis_from_y(seg_dir, bone_world_basis.z)
		var mid_pos: Vector3 = bone_world_origin + seg_dir * (seg_len * 0.5)
		# Elevar levemente si algún hueso arranca rozando el piso para evitar enganche inicial
		var floor_min_y: float = (_owner_fighter.global_position.y if _owner_fighter != null else 0.0) + float(spec["radius"]) + 0.02
		mid_pos.y = maxf(mid_pos.y, floor_min_y)

		var body: RigidBody3D = RigidBody3D.new()
		body.name = "Rag_" + suffix
		body.mass = float(spec["mass"])
		body.physics_material_override = phys_mat
		body.collision_layer = CORPSE_COLLISION_LAYER
		body.collision_mask = CORPSE_COLLISION_MASK
		body.linear_damp = 1.65
		body.angular_damp = 3.2
		body.can_sleep = true
		body.set_meta(&"corpse_owner", _owner_fighter)
		_ragdoll_root.add_child(body)
		body.global_transform = Transform3D(cap_basis, mid_pos)

		var col: CollisionShape3D = CollisionShape3D.new()
		var cap: CapsuleShape3D = CapsuleShape3D.new()
		var rad: float = float(spec["radius"])
		cap.radius = rad
		cap.height = maxf(seg_len * 0.90, rad * 2.06)
		col.shape = cap
		body.add_child(col)

		var body_to_bone: Basis = (cap_basis.inverse() * bone_world_basis).orthonormalized()
		var part_entry: Dictionary = {
			"suffix": suffix,
			"bone_idx": b_idx,
			"parent_idx": skeleton.get_bone_parent(b_idx),
			"body": body,
			"body_to_bone": body_to_bone,
			"joint_origin_0": bone_world_origin,
			"cap_basis_0": cap_basis,
			"parent_suffix": str(spec["parent"]),
			"swing": float(spec["swing"]),
			"twist": float(spec["twist"]),
		}
		_ragdoll_parts.append(part_entry)
		_ragdoll_body_by_suffix[suffix] = body

		if suffix == "Hips":
			_ragdoll_hips_body = body
			_ragdoll_hips_local_offset = cap_basis.inverse() * (bone_world_origin - mid_pos)

	# Crear articulaciones ConeTwistJoint3D en los pivotes anatómicos exactos y excluir colisiones adyacentes
	for part: Dictionary in _ragdoll_parts:
		var p_suffix: String = str(part["parent_suffix"])
		if p_suffix.is_empty() or not _ragdoll_body_by_suffix.has(p_suffix):
			continue
		var parent_body: RigidBody3D = _ragdoll_body_by_suffix[p_suffix] as RigidBody3D
		var child_body: RigidBody3D = part["body"] as RigidBody3D
		PhysicsServer3D.body_add_collision_exception(child_body.get_rid(), parent_body.get_rid())

		var joint: ConeTwistJoint3D = ConeTwistJoint3D.new()
		joint.name = "Joint_" + str(part["suffix"])
		_ragdoll_root.add_child(joint)
		joint.global_transform = Transform3D(part["cap_basis_0"] as Basis, part["joint_origin_0"] as Vector3)
		joint.node_a = parent_body.get_path()
		joint.node_b = child_body.get_path()
		joint.exclude_nodes_from_collision = true
		joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(float(part["swing"])))
		joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(float(part["twist"])))
		joint.set_param(ConeTwistJoint3D.PARAM_SOFTNESS, 0.85)
		joint.set_param(ConeTwistJoint3D.PARAM_RELAXATION, 1.0)
		joint.set_param(ConeTwistJoint3D.PARAM_BIAS, 0.35)

	# Excluir roces internos entre extremidades superiores/inferiores y pelvis para desplome limpio
	var exc_pairs: Array[Array] = [
		["Hips", "LeftArm"], ["Hips", "RightArm"],
		["LeftUpLeg", "RightUpLeg"], ["LeftArm", "Head"], ["RightArm", "Head"],
		["Spine2", "LeftUpLeg"], ["Spine2", "RightUpLeg"],
	]
	for pair: Array in exc_pairs:
		var a_k: String = str(pair[0])
		var b_k: String = str(pair[1])
		if _ragdoll_body_by_suffix.has(a_k) and _ragdoll_body_by_suffix.has(b_k):
			var ba: RigidBody3D = _ragdoll_body_by_suffix[a_k] as RigidBody3D
			var bb: RigidBody3D = _ragdoll_body_by_suffix[b_k] as RigidBody3D
			PhysicsServer3D.body_add_collision_exception(ba.get_rid(), bb.get_rid())

	# Cachear huesos intermedios de columna/cuello/clavículas para interpolación suave durante el ragdoll
	var interp_specs: Array[Dictionary] = [
		{"suffix": "Spine", "a": "Hips", "b": "Spine2", "w": 0.36},
		{"suffix": "Spine1", "a": "Hips", "b": "Spine2", "w": 0.70},
		{"suffix": "Neck", "a": "Spine2", "b": "Head", "w": 0.48},
		{"suffix": "LeftShoulder", "a": "Spine2", "b": "LeftArm", "w": 0.25},
		{"suffix": "RightShoulder", "a": "Spine2", "b": "RightArm", "w": 0.25},
	]
	for ispec: Dictionary in interp_specs:
		var ib_idx: int = _find_bone_by_suffix(str(ispec["suffix"]))
		var ia_idx: int = _find_bone_by_suffix(str(ispec["a"]))
		var ic_idx: int = _find_bone_by_suffix(str(ispec["b"]))
		if ib_idx >= 0 and ia_idx >= 0 and ic_idx >= 0:
			var rest_rel_a: Basis = (skeleton.get_bone_global_rest(ia_idx).basis.inverse() * skeleton.get_bone_global_rest(ib_idx).basis).orthonormalized()
			_ragdoll_interp_bones.append({
				"bone_idx": ib_idx,
				"parent_idx": skeleton.get_bone_parent(ib_idx),
				"a_idx": ia_idx,
				"b_idx": ic_idx,
				"weight": float(ispec["w"]),
				"rest_rel_a": rest_rel_a,
			})

	# Aplicar impulso físico direccional del golpe mortal (proyección orgánica según la dirección del nocaut)
	var dir: Vector3 = Vector3(impulse_dir.x, 0.0, impulse_dir.z)
	if dir.length_squared() < 0.001 and _visual_root != null:
		dir = _visual_root.global_transform.basis.z
		dir.y = 0.0
	dir = dir.normalized() if dir.length_squared() > 0.001 else Vector3.BACK
	var mag: float = clampf(impulse_strength, 0.55, 1.30)
	var hit_vec: Vector3 = (dir + Vector3(0.0, 0.04, 0.0)).normalized()

	var target_key: String = struck_bone_suffix if _ragdoll_body_by_suffix.has(struck_bone_suffix) else "Spine2"
	var hit_body: RigidBody3D = _ragdoll_body_by_suffix.get(target_key, null) as RigidBody3D
	if hit_body != null:
		hit_body.apply_central_impulse(hit_vec * (10.5 * mag))
		hit_body.apply_torque_impulse(Vector3(randf_range(-1.4, 1.4), randf_range(-2.2, 2.2), randf_range(-1.4, 1.4)) * mag)
	if _ragdoll_hips_body != null and _ragdoll_hips_body != hit_body:
		_ragdoll_hips_body.apply_central_impulse((dir + Vector3(0.0, 0.02, 0.0)).normalized() * (6.5 * mag))
	var chest_b: RigidBody3D = _ragdoll_body_by_suffix.get("Spine2", null) as RigidBody3D
	if chest_b != null and chest_b != hit_body:
		chest_b.apply_central_impulse(hit_vec * (5.5 * mag))


func _disable_hurtboxes() -> void:
	for area: Area3D in hurtbox_areas:
		if is_instance_valid(area):
			area.monitorable = false
			area.collision_layer = 0


func is_living_fall() -> bool:
	return _ragdoll_active and _living_fall


## Derribo físico de un luchador vivo: hereda la velocidad del cuerpo y cae según el golpe, el suelo y lo que encuentre.
func begin_living_fall(body_velocity: Vector3, impulse_dir: Vector3, impulse_strength: float, struck_bone_suffix: String) -> void:
	if _ragdoll_active:
		return
	_living_fall = true
	activate_ragdoll_physics(impulse_dir, impulse_strength, struck_bone_suffix)
	if not _ragdoll_active:
		_living_fall = false
		return
	var base_y: float = _visual_root.global_position.y
	for part: Dictionary in _ragdoll_parts:
		var body: RigidBody3D = part["body"] as RigidBody3D
		# Un vivo cae con gravedad real (el cadáver usa un frenado alto) y algo de resistencia muscular al giro
		body.linear_damp = 0.25
		body.angular_damp = 2.4
		# Los pies agarran el suelo y el tronco se adelanta: el cuerpo vuelca en vez de deslizarse entero
		var height_k: float = clampf((body.global_position.y - base_y) / 1.1, 0.15, 1.25)
		body.linear_velocity += body_velocity * height_k
		# Las piernas dejan de sostener: la cadera se hunde y las rodillas se doblan antes de que el tronco llegue al suelo
		var suffix: String = str(part["suffix"])
		if suffix == "Hips":
			body.linear_velocity.y -= 1.1
		elif suffix in ["LeftLeg", "RightLeg"]:
			body.linear_velocity += _visual_root.global_transform.basis.z.normalized() * 0.9


func _convert_living_fall_to_corpse(impulse_dir: Vector3, impulse_strength: float, struck_bone_suffix: String) -> void:
	_living_fall = false
	_disable_hurtboxes()
	for part: Dictionary in _ragdoll_parts:
		var body: RigidBody3D = part["body"] as RigidBody3D
		body.linear_damp = 1.65
		body.angular_damp = 3.2
	_wake_ragdoll(3.2)
	var hit_body: RigidBody3D = _ragdoll_body_by_suffix.get(struck_bone_suffix, _ragdoll_hips_body) as RigidBody3D
	if hit_body != null:
		hit_body.apply_central_impulse(impulse_dir.normalized() * 10.5 * clampf(impulse_strength, 0.55, 1.30))


## Velocidad horizontal que necesita la cápsula del luchador para permanecer bajo su cadera mientras cae.
func get_fall_follow_velocity(delta: float) -> Vector3:
	if not is_living_fall() or _owner_fighter == null or not is_instance_valid(_ragdoll_hips_body):
		return Vector3.ZERO
	var to_hips: Vector3 = _ragdoll_hips_body.global_position - _owner_fighter.global_position
	to_hips.y = 0.0
	return (to_hips / maxf(0.004, delta) * 0.5).limit_length(7.0)


## Termina la caída: orienta al personaje según cómo quedó tendido y mezcla desde la postura física exacta.
## Devuelve true si quedó boca arriba.
func end_living_fall(blend_time: float = 0.45) -> bool:
	if not is_living_fall():
		return true
	var chest_pos: Vector3 = get_bone_world_position("Neck")
	var hips_pos: Vector3 = get_bone_world_position("Hips")
	var chest_fwd: Vector3 = Vector3.UP
	var chest_idx: int = _find_bone_by_suffix("Spine2")
	if chest_idx >= 0:
		var delta_b: Basis = (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(chest_idx).basis).orthonormalized() * _get_bone_rest_basis_in_char(chest_idx).inverse()
		chest_fwd = _visual_root.global_transform.basis.orthonormalized() * (delta_b * Vector3.FORWARD)
	var face_up: bool = chest_fwd.y >= 0.0
	var spine: Vector3 = chest_pos - hips_pos
	spine.y = 0.0
	if spine.length_squared() > 0.01:
		var facing: Vector3 = -spine.normalized() if face_up else spine.normalized()
		_visual_root.rotation.y = atan2(-facing.x, -facing.z)
		_sync_ragdoll_to_skeleton()

	_recover_rot.clear()
	for link: Dictionary in _bone_links:
		var b_idx: int = int(link["bone_idx"])
		_recover_rot[b_idx] = skeleton.get_bone_pose_rotation(b_idx).normalized()
	_recover_hips_pos = skeleton.get_bone_pose_position(_hips_bone_idx) if _hips_bone_idx >= 0 else Vector3.ZERO
	_recover_elapsed = 0.0
	_recover_duration = maxf(0.05, blend_time)

	_living_fall = false
	_ragdoll_active = false
	_ragdoll_frozen = false
	_ragdoll_parts.clear()
	_ragdoll_body_by_suffix.clear()
	_ragdoll_interp_bones.clear()
	_ragdoll_hips_body = null
	if _ragdoll_root != null and is_instance_valid(_ragdoll_root):
		_ragdoll_root.queue_free()
	_ragdoll_root = null
	_smoothed_bone_rot.clear()
	_hips_pos_initialized = false
	_ground_offset_y = 0.0
	return face_up


func _apply_recover_blend(dt: float) -> void:
	if _recover_duration <= 0.0:
		return
	_recover_elapsed += dt
	var u: float = smoothstep(0.0, 1.0, _recover_elapsed / _recover_duration)
	if u >= 1.0:
		_recover_duration = 0.0
		_recover_rot.clear()
		return
	for b_var: Variant in _recover_rot.keys():
		var b_idx: int = int(b_var)
		var from_q: Quaternion = _recover_rot[b_idx] as Quaternion
		var to_q: Quaternion = skeleton.get_bone_pose_rotation(b_idx).normalized()
		skeleton.set_bone_pose_rotation(b_idx, from_q.slerp(to_q, u).normalized())
	if _hips_bone_idx >= 0:
		skeleton.set_bone_pose_position(_hips_bone_idx, _recover_hips_pos.lerp(skeleton.get_bone_pose_position(_hips_bone_idx), u))


## Inicia el viaje de la mano/pie hacia un blanco real. `curve_world` desvía el camino a mitad (gancho, uppercut).
func begin_strike_reach(socket: StringName, world_target: Vector3, curve_world: Vector3, duration: float, max_ext: float = 0.985) -> void:
	_keep_reach_tail()
	_reach_max_ext = max_ext
	_reach_socket = socket
	_reach_world = world_target
	_reach_curve = curve_world
	_reach_elapsed = 0.0
	_reach_duration = maxf(0.05, duration)
	_reach_release = 0.0
	_reach_contact = false


## Al encadenar, la mano del golpe anterior vuelve a la guardia poco a poco en vez de soltarse en un fotograma.
func _keep_reach_tail() -> void:
	if _reach_w <= 0.02 or not (_reach_socket == &"hand_l" or _reach_socket == &"hand_r"):
		return
	var hand: int = _hand_bone_l if _reach_socket == &"hand_l" else _hand_bone_r
	_reach_tails[_reach_socket] = {
		"goal": _skel_to_visual_xform * skeleton.get_bone_global_pose(hand).origin,
		"t": 0.0, "ext": _reach_max_ext,
	}


## Un golpe nuevo empieza a cargarse: lo que quede del anterior se recoge mientras tanto.
func hand_over_strike_reach() -> void:
	if _reach_socket == &"hand_l" or _reach_socket == &"hand_r":
		_keep_reach_tail()
		_reach_socket = &""
		_reach_contact = false
		_reach_w = 0.0


func _apply_reach_tails(dt: float) -> void:
	for socket: StringName in _reach_tails.keys():
		var tail: Dictionary = _reach_tails[socket]
		tail["t"] = float(tail["t"]) + dt
		var w: float = 1.0 - smoothstep(0.0, REACH_TAIL_TIME, float(tail["t"]))
		if w <= 0.01:
			_reach_tails.erase(socket)
			continue
		_reach_solve_ext = float(tail["ext"])
		_reach_solve_min = 0.15 # la mano ya puede estar recogida en la guardia: no volver a empujarla fuera
		if socket == &"hand_l":
			_solve_limb_reach(_arm_bone_l, _forearm_bone_l, _hand_bone_l, tail["goal"], w, Vector3(-0.55, -0.80, 0.25))
		else:
			_solve_limb_reach(_arm_bone_r, _forearm_bone_r, _hand_bone_r, tail["goal"], w, Vector3(0.55, -0.80, 0.25))


func update_strike_reach(world_target: Vector3) -> void:
	_reach_world = world_target


## El golpe topó con un cuerpo: la mano se detiene en la superficie y luego rebota hacia la guardia (no atraviesa).
func notify_strike_contact(travel_dir: Vector3) -> void:
	if _reach_socket == &"" or _reach_contact:
		return
	var tips: Dictionary = {&"hand_l": _hand_bone_l, &"hand_r": _hand_bone_r, &"foot_l": _foot_bone_l, &"foot_r": _foot_bone_r}
	_reach_contact = true
	_reach_world = skeleton.global_transform * skeleton.get_bone_global_pose(int(tips[_reach_socket])).origin + travel_dir * 0.05
	# El brazo recoge hacia su propio hombro, sin salir rebotado hacia fuera en los golpes curvos
	var shoulder: int = _arm_bone_l if _reach_socket == &"hand_l" else (_arm_bone_r if _reach_socket == &"hand_r" else -1)
	_reach_recoil_dir = -travel_dir
	if shoulder >= 0:
		_reach_recoil_dir = (skeleton.global_transform * skeleton.get_bone_global_pose(shoulder).origin - _reach_world).normalized()
	_reach_curve = Vector3.ZERO
	_reach_w = 1.0
	_reach_release = 0.0
	_reach_release_t = 0.0


func end_strike_reach(release_time: float) -> void:
	if _reach_contact:
		return
	if _reach_socket != &"" and _reach_release <= 0.0:
		_reach_release = maxf(0.05, release_time)


func get_strike_reach_progress() -> float:
	return clampf(_reach_elapsed / _reach_duration, 0.0, 1.0) if _reach_socket != &"" else 0.0


func _apply_strike_reach(dt: float) -> void:
	_apply_reach_tails(dt)
	_reach_solve_ext = _reach_max_ext
	_reach_solve_min = 0.42
	if _reach_socket == &"":
		return
	var recoil: Vector3 = Vector3.ZERO
	if _reach_contact:
		_reach_release_t += dt
		var hold_u: float = clampf((_reach_release_t - 0.06) / 0.30, 0.0, 1.0)
		recoil = _reach_recoil_dir * 0.26 * smoothstep(0.0, 0.7, hold_u)
		_reach_w = 1.0 - smoothstep(0.35, 1.0, hold_u)
		if hold_u >= 1.0:
			_reach_socket = &""
			_reach_contact = false
			_reach_w = 0.0
			return
	elif _reach_release > 0.0:
		_reach_w = move_toward(_reach_w, 0.0, dt / _reach_release)
		if _reach_w <= 0.001:
			_reach_socket = &""
			_reach_w = 0.0
			return
	else:
		# El puño acelera durante todo el recorrido y llega con velocidad máxima al blanco
		_reach_elapsed += dt
		_reach_w = pow(clampf(_reach_elapsed / _reach_duration, 0.0, 1.0), 1.7)
	var goal: Vector3 = _visual_root.to_local(_reach_world + recoil + _reach_curve * sin(PI * _reach_w))
	if _reach_contact and (_reach_socket == &"hand_l" or _reach_socket == &"hand_r"):
		# Tras el impacto el cuerpo sigue entrando: el puño viaja con él y nunca queda más atrás que un palmo por delante del hombro
		var upper: int = _arm_bone_l if _reach_socket == &"hand_l" else _arm_bone_r
		if upper >= 0:
			goal.z = minf(goal.z, (_skel_to_visual_xform * skeleton.get_bone_global_pose(upper).origin).z - 0.32)
	match _reach_socket:
		&"hand_l":
			_solve_limb_reach(_arm_bone_l, _forearm_bone_l, _hand_bone_l, goal, _reach_w, Vector3(-0.55, -0.80, 0.25))
		&"hand_r":
			_solve_limb_reach(_arm_bone_r, _forearm_bone_r, _hand_bone_r, goal, _reach_w, Vector3(0.55, -0.80, 0.25))
		&"foot_l":
			_solve_limb_reach(_upleg_bone_l, _leg_bone_l, _foot_bone_l, goal, _reach_w, Vector3(-0.1, 0.35, -1.0))
		&"foot_r":
			_solve_limb_reach(_upleg_bone_r, _leg_bone_r, _foot_bone_r, goal, _reach_w, Vector3(0.1, 0.35, -1.0))


## IK de 2 huesos sin suposiciones de superficie: lleva el extremo hacia `goal` conservando el plano de flexión actual.
## Si el blanco queda fuera de alcance el miembro se estira hasta su longitud real y el golpe falla de verdad.
func _solve_limb_reach(upper: int, lower: int, tip: int, goal: Vector3, w: float, pole_hint: Vector3) -> void:
	if upper < 0 or lower < 0 or tip < 0 or w <= 0.001:
		return
	var a_g: Transform3D = skeleton.get_bone_global_pose(upper)
	var b_g: Transform3D = skeleton.get_bone_global_pose(lower)
	var a: Vector3 = _skel_to_visual_xform * a_g.origin
	var b: Vector3 = _skel_to_visual_xform * b_g.origin
	var c: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(tip).origin
	var l1: float = a.distance_to(b)
	var l2: float = b.distance_to(c)
	if l1 < 0.05 or l2 < 0.05:
		return
	var to_t: Vector3 = c.lerp(goal, w) - a
	var raw_d: float = to_t.length()
	if raw_d < 0.05:
		return
	var dir: Vector3 = to_t / raw_d
	# Si el cuerpo se echa encima del blanco, el puño no se queda atrás anclado: conserva la distancia mínima del codo doblado
	var is_hand: bool = tip == _hand_bone_l or tip == _hand_bone_r
	var min_reach: float = (l1 + l2) * _reach_solve_min if is_hand else absf(l1 - l2) + 0.06
	var d: float = clampf(raw_d, min_reach, (l1 + l2) * (lerpf(0.985, _reach_solve_ext, w) if is_hand else 0.985))
	var cur_dir: Vector3 = (c - a).normalized()
	var bend: Vector3 = (b - a) - cur_dir * (b - a).dot(cur_dir)
	var pole: Vector3 = pole_hint.normalized() * 0.05 + bend
	pole -= dir * pole.dot(dir)
	if pole.length_squared() < 0.00001:
		return
	pole = pole.normalized()
	var along: float = (l1 * l1 + d * d - l2 * l2) / (2.0 * d)
	var mid: Vector3 = a + dir * along + pole * sqrt(maxf(0.0, l1 * l1 - along * along))
	var q1: Quaternion = _quat_from_to((b - a) / l1, (mid - a).normalized())
	var q2: Quaternion = _quat_from_to((q1 * ((c - b) / l2)).normalized(), (a + dir * d - mid).normalized())
	var upper_new: Basis = (Basis(q1) * (_skel_to_visual_basis_ortho * a_g.basis).orthonormalized()).orthonormalized()
	var lower_new: Basis = (Basis(q2 * q1) * (_skel_to_visual_basis_ortho * b_g.basis).orthonormalized()).orthonormalized()
	var parent_b: Basis = (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(skeleton.get_bone_parent(upper)).basis).orthonormalized()
	skeleton.set_bone_pose_rotation(upper, (parent_b.inverse() * upper_new).orthonormalized().get_rotation_quaternion())
	skeleton.set_bone_pose_rotation(lower, (upper_new.inverse() * lower_new).orthonormalized().get_rotation_quaternion())
	if is_hand:
		# Muñeca alineada con el antebrazo en el impacto
		var rest_q: Quaternion = skeleton.get_bone_rest(tip).basis.get_rotation_quaternion().normalized()
		skeleton.set_bone_pose_rotation(tip, skeleton.get_bone_pose_rotation(tip).normalized().slerp(rest_q, w * 0.75))


## Permite que golpes cercanos, explosiones o empujones despierten y muevan físicamente el cadáver.
func apply_external_corpse_impulse(world_pos: Vector3, impulse: Vector3, radius: float = 0.90) -> void:
	if not _ragdoll_active or _ragdoll_parts.is_empty():
		return
	var r_sq: float = radius * radius
	var hit_any: bool = false
	for part: Dictionary in _ragdoll_parts:
		var body: RigidBody3D = part["body"] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var d_sq: float = body.global_position.distance_squared_to(world_pos)
		if d_sq <= r_sq:
			if not hit_any:
				_wake_ragdoll(2.6)
				hit_any = true
			var atten: float = clampf(1.0 - sqrt(d_sq) / maxf(0.1, radius), 0.20, 1.0)
			body.apply_central_impulse(impulse * atten)


func _wake_ragdoll(duration: float) -> void:
	if not _ragdoll_active:
		return
	_ragdoll_wake_timer = maxf(_ragdoll_wake_timer, duration)
	_ragdoll_settle_timer = 0.0
	if _ragdoll_frozen:
		_ragdoll_frozen = false
		for part: Dictionary in _ragdoll_parts:
			var body: RigidBody3D = part["body"] as RigidBody3D
			if body != null and is_instance_valid(body):
				body.freeze = false
				body.sleeping = false


func _build_capsule_basis_from_y(y_axis: Vector3, ref_z: Vector3) -> Basis:
	var up: Vector3 = y_axis.normalized()
	var fwd: Vector3 = ref_z - up * ref_z.dot(up)
	if fwd.length_squared() < 0.001:
		var alt: Vector3 = Vector3.FORWARD if absf(up.z) < 0.85 else Vector3.RIGHT
		fwd = alt - up * alt.dot(up)
	fwd = fwd.normalized()
	var right: Vector3 = up.cross(fwd).normalized()
	fwd = right.cross(up).normalized()
	return Basis(right, up, fwd).orthonormalized()


func _physics_process(delta: float) -> void:
	if not _ragdoll_active or _ragdoll_hips_body == null or not is_instance_valid(_ragdoll_hips_body):
		return

	if _ragdoll_wake_timer > 0.0:
		_ragdoll_wake_timer = maxf(0.0, _ragdoll_wake_timer - delta)
	if _ragdoll_nudge_cooldown > 0.0:
		_ragdoll_nudge_cooldown = maxf(0.0, _ragdoll_nudge_cooldown - delta)

	# Interacción física viva: al caminar/correr o pelear encima de un cadáver, los pies/cuerpo desplazan sus extremidades
	if _ragdoll_nudge_cooldown <= 0.0 and is_inside_tree():
		var tree: SceneTree = get_tree()
		if tree != null:
			var hips_pos: Vector3 = _ragdoll_hips_body.global_position
			for grp: StringName in [&"player", &"enemies"]:
				for node: Node in tree.get_nodes_in_group(grp):
					if node == _owner_fighter or not (node is CharacterBody3D):
						continue
					var mover: CharacterBody3D = node as CharacterBody3D
					var m_pos: Vector3 = mover.global_position
					if absf(m_pos.y - hips_pos.y) > 1.35:
						continue
					if m_pos.distance_squared_to(hips_pos) > 2.40:
						continue
					var mv: Vector3 = mover.velocity
					mv.y = 0.0
					var m_spd: float = mv.length()
					if m_spd < 0.35:
						continue
					var foot_pos: Vector3 = m_pos + Vector3(0.0, 0.22, 0.0)
					var push_dir: Vector3 = mv / m_spd
					var touched: bool = false
					for part: Dictionary in _ragdoll_parts:
						var body: RigidBody3D = part["body"] as RigidBody3D
						if body == null or not is_instance_valid(body):
							continue
						var to_b: Vector3 = body.global_position - foot_pos
						to_b.y *= 0.65
						if to_b.length_squared() <= 0.34: # radio ~0.58m alrededor del paso
							if not touched:
								_wake_ragdoll(2.4)
								touched = true
							var lat: Vector3 = Vector3(to_b.x, 0.0, to_b.z)
							var nudge_dir: Vector3 = (push_dir * 0.68 + (lat.normalized() if lat.length_squared() > 0.001 else push_dir) * 0.32 + Vector3(0.0, 0.14, 0.0)).normalized()
							var imp_scale: float = clampf(m_spd * 1.15, 0.8, 5.2) * clampf(body.mass * 0.24, 0.65, 3.4)
							body.apply_central_impulse(nudge_dir * imp_scale)
					if touched:
						_ragdoll_nudge_cooldown = 0.10
						break

	# Auto-asentamiento para máximo rendimiento (60 FPS incluso con 10+ cadáveres en WebGL2):
	# cuando el cuerpo lleva quieto > 4.2s se congela y se despierta al instante si alguien lo patea/pisa.
	if not _ragdoll_frozen:
		_ragdoll_settle_timer += delta
		var chest_b: RigidBody3D = _ragdoll_body_by_suffix.get("Spine2", null) as RigidBody3D
		var max_lin: float = _ragdoll_hips_body.linear_velocity.length()
		var max_ang: float = _ragdoll_hips_body.angular_velocity.length()
		if chest_b != null and is_instance_valid(chest_b):
			max_lin = maxf(max_lin, chest_b.linear_velocity.length())
			max_ang = maxf(max_ang, chest_b.angular_velocity.length())
		if _ragdoll_wake_timer <= 0.0 and ((_ragdoll_settle_timer > 4.2 and max_lin < 0.12 and max_ang < 0.22) or _ragdoll_settle_timer > 8.5):
			_ragdoll_frozen = true
			for part: Dictionary in _ragdoll_parts:
				var body: RigidBody3D = part["body"] as RigidBody3D
				if body != null and is_instance_valid(body):
					body.linear_velocity = Vector3.ZERO
					body.angular_velocity = Vector3.ZERO
					body.freeze = true


func _sync_ragdoll_to_skeleton() -> void:
	if skeleton == null or _ragdoll_parts.is_empty() or _ragdoll_hips_body == null or not is_instance_valid(_ragdoll_hips_body):
		return

	var skel_global_xf: Transform3D = skeleton.global_transform
	var skel_global_inv: Transform3D = skel_global_xf.affine_inverse()
	var skel_basis_inv: Basis = skel_global_xf.basis.orthonormalized().inverse()
	var skel_global_map: Dictionary = {}

	# 1. Posición mundial real de la cadera -> posición local del hueso Hips en el Skeleton3D
	if _hips_bone_idx >= 0:
		var hips_b_ortho: Basis = _ragdoll_hips_body.global_transform.basis.orthonormalized()
		var cur_hips_world: Vector3 = _ragdoll_hips_body.global_position + hips_b_ortho * _ragdoll_hips_local_offset
		skeleton.set_bone_pose_position(_hips_bone_idx, skel_global_inv * cur_hips_world)

	# 2. Calcular orientaciones globales en espacio del Skeleton3D para los 11 huesos físicos
	for part: Dictionary in _ragdoll_parts:
		var body: RigidBody3D = part["body"] as RigidBody3D
		if body == null or not is_instance_valid(body):
			continue
		var b_idx: int = int(part["bone_idx"])
		var body_to_bone: Basis = part["body_to_bone"] as Basis
		var desired_world_b: Basis = (body.global_transform.basis.orthonormalized() * body_to_bone).orthonormalized()
		skel_global_map[b_idx] = (skel_basis_inv * desired_world_b).orthonormalized()

	# 3. Interpolar suavemente vértebras intermedias (Spine, Spine1, Neck, clavículas) para evitar quiebres
	for entry: Dictionary in _ragdoll_interp_bones:
		var bi: int = int(entry["bone_idx"])
		var ai: int = int(entry["a_idx"])
		var ci: int = int(entry["b_idx"])
		if skel_global_map.has(ai) and skel_global_map.has(ci):
			var ba: Basis = skel_global_map[ai] as Basis
			var bc: Basis = skel_global_map[ci] as Basis
			var rest_rel_a: Basis = entry["rest_rel_a"] as Basis
			var qa: Quaternion = (ba * rest_rel_a).orthonormalized().get_rotation_quaternion().normalized()
			var qb: Quaternion = bc.get_rotation_quaternion().normalized()
			if qa.dot(qb) < 0.0:
				qb = -qb
			var qm: Quaternion = qa.slerp(qb, float(entry["weight"])).normalized()
			skel_global_map[bi] = Basis(qm).orthonormalized()

	# 4. Aplicar rotaciones locales limpias en orden padre -> hijo sobre el Skeleton3D
	var ordered_indices: Array[int] = []
	for part: Dictionary in _ragdoll_parts:
		var bi: int = int(part["bone_idx"])
		if not ordered_indices.has(bi):
			ordered_indices.append(bi)
	for entry: Dictionary in _ragdoll_interp_bones:
		var bi: int = int(entry["bone_idx"])
		if not ordered_indices.has(bi):
			ordered_indices.append(bi)
	ordered_indices.sort()

	for bi: int in ordered_indices:
		if not skel_global_map.has(bi):
			continue
		var desired_g: Basis = skel_global_map[bi] as Basis
		var p_idx: int = skeleton.get_bone_parent(bi)
		var parent_g: Basis
		if p_idx >= 0 and skel_global_map.has(p_idx):
			parent_g = skel_global_map[p_idx] as Basis
		elif p_idx >= 0:
			parent_g = skeleton.get_bone_global_pose(p_idx).basis.orthonormalized()
		else:
			parent_g = Basis.IDENTITY
		var local_b: Basis = (parent_g.inverse() * desired_g).orthonormalized()
		skeleton.set_bone_pose_rotation(bi, local_b.get_rotation_quaternion().normalized())


func _process(delta: float) -> void:
	if skeleton == null or _stickman == null or _visual_root == null or _bone_links.is_empty():
		return
	_update_rim_light(delta)

	# Si el Ragdoll físico está activo, transferir poses 1:1 desde los RigidBody3D (cero CPU al congelarse)
	if _ragdoll_active:
		_anat_prev_rot.clear()
		_anat_prev_arm.clear()
		if not _ragdoll_frozen:
			_sync_ragdoll_to_skeleton()
			_update_contact_shadow()
		return

	# Respaldo de seguridad: si el luchador murió sin activar ragdoll aún, activarlo de inmediato
	if not _is_player_owner and _owner_combat != null and not _owner_combat.is_alive():
		_dead_settle_timer += delta
		if _dead_settle_timer > 2.2:
			return
	else:
		_dead_settle_timer = 0.0

	# En Web / Rendimiento: reducir frecuencia de actualización de esqueletos lejanos o en otro piso
	if _is_low_perf and not _is_player_owner:
		var cam: Camera3D = get_viewport().get_camera_3d()
		if cam != null:
			var diff: Vector3 = global_position - cam.global_position
			if absf(diff.y) > 2.8 or diff.length_squared() > 256.0:
				_lod_frame_counter += 1
				if (_lod_frame_counter % 3) != 0:
					return

	var dt: float = minf(delta, 0.033)
	var applied_global_char: Dictionary = {}
	var applied_delta_char: Dictionary = {}

	# 1. Aplicar desplazamiento físico base de cadera/pelvis suavizado (agacharse en Duck, rebotar en Sprint, caer al suelo)
	var base_hips_pose_pos: Vector3 = _hips_rest_pose_pos
	if _hips_bone_idx >= 0 and _stickman.pelvis != null:
		var pelvis_delta_char: Vector3 = _stickman.pelvis.position - Vector3(0.0, hips_rest_height_ref, 0.0)
		var pos_offset_skel: Vector3 = _visual_to_skel_pos_basis * pelvis_delta_char
		var target_hips_pos: Vector3 = _hips_rest_pose_pos + pos_offset_skel
		if not _hips_pos_initialized:
			_smoothed_hips_pos = target_hips_pos
			_hips_pos_initialized = true
		else:
			var hips_rate: float = 28.0 if _stickman.is_strike_active() else lerpf(24.0, 55.0, _stickman.get_gait_blend())
			var hips_alpha: float = 1.0 - exp(-hips_rate * dt)
			_smoothed_hips_pos = _smoothed_hips_pos.lerp(target_hips_pos, hips_alpha)
		base_hips_pose_pos = _smoothed_hips_pos
		skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos)

	# 2. Recorrer huesos en orden estricto padre -> hijo usando bases locales exactas + slerp de cuaterniones
	for link: Dictionary in _bone_links:
		var bone_idx: int = int(link["bone_idx"])
		var parent_idx: int = int(link["parent_idx"])
		var joint_node: Node3D = link["joint"] as Node3D
		if joint_node == null:
			continue

		var cur_joint_basis_char: Basis = _compute_local_basis_to_visual(joint_node)
		# Distribución anatómica real de pronación/supinación:
		# 65% del giro axial va al antebrazo (ForeArm) y solo 35% (clampeado ±28°) a la muñeca (Hand),
		# eliminando por completo la torsión rara ("candy wrapper") en las manos del modelo 3D.
		var twist_role: int = int(link.get("wrist_twist_role", 0))
		if twist_role == 1:
			var w_node: Node3D = link.get("wrist_joint", null) as Node3D
			if w_node != null:
				cur_joint_basis_char = (cur_joint_basis_char * Basis.from_euler(Vector3(0.0, w_node.rotation.y * 0.65, 0.0))).orthonormalized()
		elif twist_role == 2:
			var p_elbow: Node3D = joint_node.get_parent() as Node3D
			if p_elbow != null:
				var elbow_basis_char: Basis = _compute_local_basis_to_visual(p_elbow)
				var hand_twist: float = clampf(joint_node.rotation.y * 0.35, deg_to_rad(-28.0), deg_to_rad(28.0))
				var fore_twist: float = joint_node.rotation.y * 0.65
				var clean_wrist_local: Basis = Basis.from_euler(Vector3(
					clampf(joint_node.rotation.x, deg_to_rad(-55.0), deg_to_rad(45.0)),
					fore_twist + hand_twist,
					clampf(joint_node.rotation.z, deg_to_rad(-24.0), deg_to_rad(24.0))
				))
				cur_joint_basis_char = (elbow_basis_char * clean_wrist_local).orthonormalized()

		var ref_tpose_inv: Basis = link["ref_tpose_inv"] as Basis
		var delta_basis_char: Basis = (cur_joint_basis_char * ref_tpose_inv).orthonormalized()

		# Mezcla suave progresiva para vértebras (Spine/Spine1) y clavículas (LeftShoulder/RightShoulder) sin romper el hombro 3D
		var blend_parent: float = float(link["blend_with_parent"])
		if blend_parent > 0.0 and link.has("parent_joint"):
			var pj: Node3D = link["parent_joint"] as Node3D
			if pj != null:
				var p_basis_char: Basis = _compute_local_basis_to_visual(pj)
				var q_a: Quaternion = p_basis_char.get_rotation_quaternion()
				var q_b: Quaternion = delta_basis_char.get_rotation_quaternion()
				delta_basis_char = Basis(q_a.slerp(q_b, 1.0 - blend_parent)).orthonormalized()

		applied_delta_char[bone_idx] = delta_basis_char

		var skel_rest_char: Basis = link["skel_rest_char"] as Basis
		var desired_global_char: Basis = (delta_basis_char * skel_rest_char).orthonormalized()
		applied_global_char[bone_idx] = desired_global_char

		var parent_global_char: Basis
		if parent_idx >= 0 and applied_global_char.has(parent_idx):
			parent_global_char = applied_global_char[parent_idx] as Basis
		elif parent_idx >= 0:
			parent_global_char = _get_bone_rest_basis_in_char(parent_idx)
		else:
			parent_global_char = _hips_parent_global_rest_char

		var local_basis: Basis = (parent_global_char.inverse() * desired_global_char).orthonormalized()
		var target_q: Quaternion = local_basis.get_rotation_quaternion().normalized()
		var applied_q: Quaternion = target_q
		if _smoothed_bone_rot.has(bone_idx):
			var prev_q: Quaternion = _smoothed_bone_rot[bone_idx] as Quaternion
			if prev_q.dot(target_q) < 0.0:
				target_q = -target_q
			var slerp_rate: float = float(link.get("slerp_rate", 26.0))
			if _stickman.is_strike_active():
				slerp_rate = maxf(slerp_rate, 48.0)
			elif _stickman.is_parkour_airborne():
				slerp_rate = maxf(slerp_rate, 46.0)
			elif _stickman.get_leg_ik_weight() > 0.5 and slerp_rate >= 55.0:
				# Las piernas ya vienen suavizadas y clavadas en mundo por el planificador IK: seguir casi 1:1 sin lag extra
				slerp_rate = 85.0
			var alpha: float = 1.0 - exp(-slerp_rate * dt)
			applied_q = prev_q.slerp(target_q, alpha).normalized()
		_smoothed_bone_rot[bone_idx] = applied_q
		skeleton.set_bone_pose_rotation(bone_idx, applied_q)

	# 3. Articulación anatómica viva de dedos, pulgares y puntas de pie
	# En modo Rendimiento/Web solo se animan los 30 huesos de dedos en el protagonista (invisible en enemigos)
	_hand_anim_time += dt
	if not _is_low_perf or _is_player_owner:
		_update_finger_fists(dt, applied_delta_char)

	# 4. Solver de contacto exacto pies-suelo y manos-superficie (paredes/mesas/objetos fuera de combate)
	_apply_exact_foot_grounding(dt, base_hips_pose_pos)
	_apply_exact_hand_surface_ik(dt)
	_apply_strike_reach(dt)
	_apply_recover_blend(dt)
	_enforce_skeleton_anatomy(dt)
	_update_contact_shadow()


## Última palabra sobre la pose: venga de donde venga (golpe, impacto, IK o mezcla), ninguna articulación del
## esqueleto supera el recorrido de una persona ni gira más rápido de lo que puede girar.
func _enforce_skeleton_anatomy(dt: float) -> void:
	if _anat_speed_bones.is_empty():
		for suffix: String in BONE_MAX_SPEED.keys():
			var idx: int = _find_bone_by_suffix(suffix)
			if idx >= 0:
				_anat_speed_bones[idx] = deg_to_rad(float(BONE_MAX_SPEED[suffix]))
		_anat_spine_idx = PackedInt32Array([_find_bone_by_suffix("Spine"), _find_bone_by_suffix("Spine1"), _find_bone_by_suffix("Spine2")])
		_anat_neck_idx = PackedInt32Array([_find_bone_by_suffix("Neck"), _find_bone_by_suffix("Head")])
	_limit_bone_chain(_hips_bone_idx, _anat_spine_idx, SPINE_ROM)
	_limit_bone_chain(_anat_spine_idx[2], _anat_neck_idx, NECK_ROM)
	_limit_arm(true, dt)
	_limit_arm(false, dt)
	_limit_shin_and_ankle(_leg_bone_l, _foot_bone_l)
	_limit_shin_and_ankle(_leg_bone_r, _foot_bone_r)
	for idx_var: Variant in _anat_speed_bones.keys():
		var b: int = int(idx_var)
		var q: Quaternion = skeleton.get_bone_pose_rotation(b).normalized()
		if _anat_prev_rot.has(b):
			var prev: Quaternion = _anat_prev_rot[b] as Quaternion
			if prev.dot(q) < 0.0:
				q = -q
			var step: float = prev.angle_to(q)
			var max_step: float = float(_anat_speed_bones[b]) * dt
			if step > max_step:
				q = prev.slerp(q, max_step / step).normalized()
				skeleton.set_bone_pose_rotation(b, q)
		_anat_prev_rot[b] = q


func _get_bone_basis_in_char(bone_idx: int) -> Basis:
	return (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(bone_idx).basis).orthonormalized()


## Reparte el exceso entre todas las vértebras: la curva conserva su forma y solo pierde amplitud.
func _limit_bone_chain(base_idx: int, chain: PackedInt32Array, rom: Vector4) -> void:
	if base_idx < 0 or chain.is_empty() or chain.has(-1):
		return
	var tip: int = chain[chain.size() - 1]
	var base_delta: Basis = _get_bone_basis_in_char(base_idx) * _get_bone_rest_basis_in_char(base_idx).inverse()
	var tip_delta: Basis = _get_bone_basis_in_char(tip) * _get_bone_rest_basis_in_char(tip).inverse()
	var q: Quaternion = (base_delta.inverse() * tip_delta).orthonormalized().get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	var r: Vector3 = q.get_axis() * rad_to_deg(q.get_angle()) if q.w < 0.99999 else Vector3.ZERO
	var load_ratio: float = Vector3(r.x / (rom.x if r.x > 0.0 else rom.y), r.y / rom.w, r.z / rom.z).length()
	if load_ratio <= 1.0:
		return
	for b: int in chain:
		var rest_q: Quaternion = skeleton.get_bone_rest(b).basis.get_rotation_quaternion().normalized()
		skeleton.set_bone_pose_rotation(b, rest_q.slerp(skeleton.get_bone_pose_rotation(b).normalized(), 1.0 / load_ratio).normalized())


## Hombro (cono de alcance + rotación del húmero), codo como bisagra de un solo eje y pronación del antebrazo.
func _limit_arm(is_left: bool, dt: float) -> void:
	var arm: int = _arm_bone_l if is_left else _arm_bone_r
	var fore: int = _forearm_bone_l if is_left else _forearm_bone_r
	var hand: int = _hand_bone_l if is_left else _hand_bone_r
	var chest_idx: int = _anat_spine_idx[2]
	if arm < 0 or fore < 0 or hand < 0 or chest_idx < 0:
		return
	var side: float = -1.0 if is_left else 1.0
	var chest_b: Basis = (_get_bone_basis_in_char(chest_idx) * _get_bone_rest_basis_in_char(chest_idx).inverse()).orthonormalized()
	var chest_inv: Basis = chest_b.inverse()
	var p_a: Vector3 = skeleton.get_bone_global_pose(arm).origin
	var p_e: Vector3 = skeleton.get_bone_global_pose(fore).origin
	var p_h: Vector3 = skeleton.get_bone_global_pose(hand).origin
	var u: Vector3 = chest_inv * (_skel_to_visual_basis_ortho * (p_e - p_a)).normalized()
	var fa: Vector3 = chest_inv * (_skel_to_visual_basis_ortho * (p_h - p_e)).normalized()
	var fore_old: Basis = chest_inv * _get_bone_basis_in_char(fore)

	# 1. Cono del hombro: hacia dentro el pecho lo para, y hacia atrás solo llega con el brazo bajo
	var u_new: Vector3 = _clamp_to_shoulder_cone(u, side)
	fa = (_quat_from_to(u, u_new) * fa).normalized()
	# La velocidad se limita sobre cada grado de libertad por separado: así el camino también es posible, no solo el destino
	var prev: Array = _anat_prev_arm.get(arm, []) as Array
	var arm_step: float = deg_to_rad(ARM_MAX_SPEED) * dt
	var elbow_step: float = deg_to_rad(ELBOW_MAX_SPEED) * dt
	if not prev.is_empty():
		var u_prev: Vector3 = prev[0] as Vector3
		var gap: float = u_prev.angle_to(u_new)
		if gap > arm_step:
			var u_lim: Vector3 = (Quaternion.IDENTITY.slerp(_quat_from_to(u_prev, u_new), arm_step / gap) * u_prev).normalized()
			u_lim = _clamp_to_shoulder_cone(u_lim, side)
			fa = (_quat_from_to(u_new, u_lim) * fa).normalized()
			u_new = u_lim

	# 2. Plano del codo respecto al que tendría el brazo colgando y elevado sin girar el húmero
	var flex: float = acos(clampf(u_new.dot(fa), -1.0, 1.0))
	var ref_dir: Vector3 = _quat_from_to(Vector3.DOWN, u_new) * Vector3.FORWARD
	var bend: Vector3 = fa - u_new * fa.dot(u_new)
	var roll: float = 0.0
	if bend.length_squared() > 0.0001:
		roll = ref_dir.signed_angle_to(bend.normalized(), u_new)
	# Positivo = rotación interna (antebrazo hacia el vientre)
	var roll_in: float = -roll * side
	var free: float = smoothstep(0.75, 0.95, u_new.y) # Con el brazo vertical hacia arriba la referencia degenera
	var in_lim: float = deg_to_rad(SHOULDER_ROLL_IN)
	var out_lim: float = -deg_to_rad(SHOULDER_ROLL_OUT)
	var clamped_roll: float = clampf(roll_in, out_lim, in_lim)
	if clamped_roll != roll_in and not prev.is_empty():
		# Fuera del recorrido: quedarse en el tope más cercano a donde ya estaba, sin saltar de un extremo al otro
		clamped_roll = in_lim if float(prev[1]) > (in_lim + out_lim) * 0.5 else out_lim
	var limited: float = lerpf(clamped_roll, roll_in, free)
	flex = minf(flex, deg_to_rad(ELBOW_MAX_FLEX))
	if not prev.is_empty():
		limited = move_toward(float(prev[1]), limited, elbow_step)
		flex = move_toward(float(prev[2]), flex, elbow_step)
	# Con el brazo casi recto el plano del codo no está definido: el húmero vuelve a su giro neutro
	var humerus_roll: float = limited * smoothstep(deg_to_rad(6.0), deg_to_rad(32.0), flex)
	var bend_dir: Vector3 = Basis(u_new, -limited * side) * ref_dir
	var fa_new: Vector3 = (u_new * cos(flex) + bend_dir * sin(flex)).normalized()

	# 3. Húmero con el eje de la bisagra siempre en el mismo sitio del hueso
	var hinge_x: Vector3 = (Basis(u_new, -humerus_roll * side) * ref_dir) * side
	hinge_x = (hinge_x - u_new * hinge_x.dot(u_new)).normalized()
	var arm_new: Basis = Basis(hinge_x, u_new, hinge_x.cross(u_new)).orthonormalized()
	var fore_dir_old: Vector3 = chest_inv * (_skel_to_visual_basis_ortho * (p_h - p_e)).normalized()
	var fore_new: Basis = (Basis(_quat_from_to(fore_dir_old, fa_new)) * fore_old).orthonormalized()

	var parent_b: Basis = chest_inv * _get_bone_basis_in_char(skeleton.get_bone_parent(arm))
	skeleton.set_bone_pose_rotation(arm, (parent_b.inverse() * arm_new).orthonormalized().get_rotation_quaternion().normalized())
	var fore_rest: Quaternion = skeleton.get_bone_rest(fore).basis.get_rotation_quaternion().normalized()
	var rel: Quaternion = (fore_rest.inverse() * (arm_new.inverse() * fore_new).orthonormalized().get_rotation_quaternion()).normalized()
	var raw_twist: float = wrapf(2.0 * atan2(rel.y, rel.w), -PI, PI)
	var twist_lim: float = deg_to_rad(FOREARM_TWIST)
	var twist: float = clampf(raw_twist, -twist_lim, twist_lim)
	if not prev.is_empty():
		if absf(raw_twist) > twist_lim:
			twist = twist_lim if float(prev[3]) > 0.0 else -twist_lim
		twist = move_toward(float(prev[3]), twist, elbow_step)
	skeleton.set_bone_pose_rotation(fore, (fore_rest * rel * Quaternion(Vector3.UP, twist - raw_twist)).normalized())
	_anat_prev_arm[arm] = [u_new, limited, flex, twist]


func _clamp_to_shoulder_cone(dir: Vector3, side: float) -> Vector3:
	if _is_in_shoulder_cone(dir, side):
		return dir
	# Volver por el camino más corto hacia una postura cómoda (codo delante y abajo) hasta entrar en el recorrido
	var safe: Vector3 = Vector3(0.25 * side, -0.60, -0.76).normalized()
	var turn: Quaternion = _quat_from_to(safe, dir)
	var lo: float = 0.0
	var hi: float = 1.0
	for _i: int in range(7):
		var mid: float = (lo + hi) * 0.5
		if _is_in_shoulder_cone(Quaternion.IDENTITY.slerp(turn, mid) * safe, side):
			lo = mid
		else:
			hi = mid
	return (Quaternion.IDENTITY.slerp(turn, lo) * safe).normalized()


func _is_in_shoulder_cone(dir: Vector3, side: float) -> bool:
	var max_in: float = lerpf(0.26, 0.66, smoothstep(0.05, -0.45, dir.z))
	var max_back: float = lerpf(0.36, 0.80, smoothstep(-0.20, -0.75, dir.y))
	return dir.x * side >= -max_in and dir.z <= max_back


## Limita el giro de un hueso sobre su propio eje largo (+Y) sin tocar hacia dónde apunta.
func _clamp_bone_twist(rel: Quaternion, max_deg: float) -> Quaternion:
	var ang: float = wrapf(2.0 * atan2(rel.y, rel.w), -PI, PI)
	var lim: float = deg_to_rad(max_deg)
	if absf(ang) <= lim:
		return rel
	return (rel * Quaternion(Vector3.UP, clampf(ang, -lim, lim) - ang)).normalized()


## La rodilla es una bisagra: la tibia apenas gira sobre sí misma. El pie conserva su apoyo dentro de lo que da el tobillo.
func _limit_shin_and_ankle(shin: int, foot: int) -> void:
	if shin < 0 or foot < 0:
		return
	var shin_rest: Quaternion = skeleton.get_bone_rest(shin).basis.get_rotation_quaternion().normalized()
	var shin_q: Quaternion = skeleton.get_bone_pose_rotation(shin).normalized()
	var shin_new: Quaternion = (shin_rest * _clamp_bone_twist((shin_rest.inverse() * shin_q).normalized(), SHIN_TWIST)).normalized()
	var foot_q: Quaternion = (shin_new.inverse() * shin_q * skeleton.get_bone_pose_rotation(foot).normalized()).normalized()
	var foot_rest: Quaternion = skeleton.get_bone_rest(foot).basis.get_rotation_quaternion().normalized()
	if foot_rest.dot(foot_q) < 0.0:
		foot_q = -foot_q
	var ang: float = foot_rest.angle_to(foot_q)
	if ang > deg_to_rad(ANKLE_MAX):
		foot_q = foot_rest.slerp(foot_q, deg_to_rad(ANKLE_MAX) / ang).normalized()
	skeleton.set_bone_pose_rotation(shin, shin_new)
	skeleton.set_bone_pose_rotation(foot, foot_q)


func _compute_local_basis_to_visual(node: Node3D) -> Basis:
	var acc: Basis = Basis.IDENTITY
	var cur: Node = node
	while cur != null and cur != _visual_root:
		if cur is Node3D:
			acc = (cur as Node3D).transform.basis * acc
		cur = cur.get_parent()
	return acc.orthonormalized()


func set_floor_normal(world_normal: Vector3) -> void:
	if world_normal.length_squared() > 0.01:
		_floor_normal_world = world_normal.normalized()
	else:
		_floor_normal_world = Vector3.UP


func set_stair_step_heights(left_dy: float, right_dy: float, on_steps: bool) -> void:
	_stair_step_l_y = clampf(left_dy, -0.34, 0.36)
	_stair_step_r_y = clampf(right_dy, -0.34, 0.36)
	_on_stair_steps = on_steps


func set_env_hand_ik_targets(
	left_w: float,
	left_world_pos: Vector3,
	left_world_normal: Vector3,
	right_w: float,
	right_world_pos: Vector3,
	right_world_normal: Vector3
) -> void:
	_env_hand_target_w_l = clampf(left_w, 0.0, 1.0)
	_env_hand_target_w_r = clampf(right_w, 0.0, 1.0)
	if left_w > 0.02:
		_env_hand_world_pos_l = left_world_pos
		if left_world_normal.length_squared() > 0.01:
			_env_hand_world_norm_l = left_world_normal.normalized()
	if right_w > 0.02:
		_env_hand_world_pos_r = right_world_pos
		if right_world_normal.length_squared() > 0.01:
			_env_hand_world_norm_r = right_world_normal.normalized()


## Ancla físicamente ambas manos (IK de 2 huesos) sobre el borde exacto 3D de una cornisa, muro o plataforma durante parkour/escalada.
func set_parkour_ledge_hand_ik(
	left_w: float,
	left_world_pos: Vector3,
	right_w: float,
	right_world_pos: Vector3,
	surface_normal_world: Vector3 = Vector3.UP
) -> void:
	_parkour_hand_ik_w_l = clampf(left_w, 0.0, 1.0)
	_parkour_hand_ik_w_r = clampf(right_w, 0.0, 1.0)
	var n_w: Vector3 = surface_normal_world.normalized() if surface_normal_world.length_squared() > 0.01 else Vector3.UP
	if left_w > 0.01:
		_parkour_hand_pos_l = left_world_pos
		_parkour_hand_norm_l = n_w
	if right_w > 0.01:
		_parkour_hand_pos_r = right_world_pos
		_parkour_hand_norm_r = n_w


func clear_parkour_ledge_hand_ik() -> void:
	_parkour_hand_ik_w_l = 0.0
	_parkour_hand_ik_w_r = 0.0


func _apply_exact_foot_grounding(dt: float, base_hips_pose_pos: Vector3) -> void:
	if _hips_bone_idx < 0 or _foot_bone_l < 0 or _foot_bone_r < 0:
		return

	_floor_normal_smooth = _floor_normal_smooth.lerp(_floor_normal_world, 1.0 - exp(-14.0 * dt)).normalized()

	var is_airborne_now: bool = _stickman.is_parkour_airborne() or _stickman.is_airborne_free()
	if is_airborne_now:
		_foot_pin_active_l = false
		_foot_pin_active_r = false
		_foot_ik_init_l = false
		_foot_ik_init_r = false
		_ground_offset_y = lerpf(_ground_offset_y, 0.0, 1.0 - exp(-22.0 * dt))
		if absf(_ground_offset_y) > 0.0004:
			var corr_air: Vector3 = _visual_to_skel_pos_basis * Vector3(0.0, _ground_offset_y, 0.0)
			skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos + corr_air)
		return

	if not _stickman.is_upright_grounded():
		_foot_pin_active_l = false
		_foot_pin_active_r = false
		_foot_ik_init_l = false
		_foot_ik_init_r = false
		# Caído / KO: evitar hundir la cadera bajo el asfalto
		var hips_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_hips_bone_idx).origin
		var floor_guard: float = maxf(0.0, 0.11 - hips_char.y)
		_ground_offset_y = lerpf(_ground_offset_y, floor_guard, 1.0 - exp(-14.0 * dt))
		if absf(_ground_offset_y) > 0.0004:
			var corr_ko: Vector3 = _visual_to_skel_pos_basis * Vector3(0.0, _ground_offset_y, 0.0)
			skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos + corr_ko)
		return

	# 1. Leer posiciones FK actuales de cadera, rodilla y pie en metros (espacio VisualRoot)
	var has_full_ik: bool = (_upleg_bone_l >= 0 and _leg_bone_l >= 0 and _upleg_bone_r >= 0 and _leg_bone_r >= 0)
	var fl_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_foot_bone_l).origin
	var fr_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_foot_bone_r).origin
	var use_step_heights: bool = _on_stair_steps or absf(_stair_step_l_y) > 0.025 or absf(_stair_step_r_y) > 0.025
	var step_l_off: float = _stair_step_l_y if use_step_heights else 0.0
	var step_r_off: float = _stair_step_r_y if use_step_heights else 0.0

	var plant_l: float = _stickman.get_foot_plant_weight(true)
	var plant_r: float = _stickman.get_foot_plant_weight(false)
	var allow_pin: bool = _stickman.can_pin_stance_feet()

	# Compensación natural de talón elevado en empuje de punta (mantiene la suela/punta pegada al piso sin hundir dedos)
	var rest_toe_dy: float = _toe_rest_y_char - _foot_rest_y_char
	var heel_lift_l: float = 0.0
	if _toe_bone_l >= 0:
		var tl_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_toe_bone_l).origin
		heel_lift_l = clampf(rest_toe_dy - (tl_fk.y - fl_fk.y), 0.0, 0.085)
	var heel_lift_r: float = 0.0
	if _toe_bone_r >= 0:
		var tr_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_toe_bone_r).origin
		heel_lift_r = clampf(rest_toe_dy - (tr_fk.y - fr_fk.y), 0.0, 0.085)

	var ground_y_l: float = _foot_rest_y_char + step_l_off + heel_lift_l - 0.010
	var ground_y_r: float = _foot_rest_y_char + step_r_off + heel_lift_r - 0.010

	if not has_full_ik:
		var fallback_corr: float = maxf(ground_y_l - fl_fk.y, ground_y_r - fr_fk.y)
		_ground_offset_y = lerpf(_ground_offset_y, clampf(fallback_corr, -0.46, 0.25), 1.0 - exp(-22.0 * dt))
		if absf(_ground_offset_y) > 0.0004:
			skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos + _visual_to_skel_pos_basis * Vector3(0.0, _ground_offset_y, 0.0))
		return

	# 2. Calcular objetivos exactos de pie con ANCLAJE SÓLIDO EN EL SUELO (pie fijo real sin patinar ni abrir piernas)
	var can_pin_l: bool = allow_pin and (plant_r < 0.95 or _foot_pin_active_l)
	var can_pin_r: bool = allow_pin and (plant_l < 0.95 or _foot_pin_active_r)
	var target_l: Vector3 = _compute_grounded_foot_target(true, fl_fk, ground_y_l, plant_l, can_pin_l, dt)
	var target_r: Vector3 = _compute_grounded_foot_target(false, fr_fk, ground_y_r, plant_r, can_pin_r, dt)

	# 3. Ajuste inteligente de cadera: NUNCA levanta al personaje cuando se agacha;
	# SOLO baja la pelvis lo mínimo necesario para que ambos pies plantados lleguen cómodos al piso/escalón con rodilla atlética.
	var hl_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_upleg_bone_l).origin
	var kl_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_leg_bone_l).origin
	var hr_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_upleg_bone_r).origin
	var kr_fk: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_leg_bone_r).origin

	var max_reach_l: float = (hl_fk.distance_to(kl_fk) + kl_fk.distance_to(fl_fk)) * 0.988
	var max_reach_r: float = (hr_fk.distance_to(kr_fk) + kr_fk.distance_to(fr_fk)) * 0.988

	var needed_drop: float = 0.0
	if plant_l > 0.35:
		var dxz_l: float = Vector2(target_l.x - hl_fk.x, target_l.z - hl_fk.z).length()
		var max_dy_l: float = sqrt(maxf(0.04, max_reach_l * max_reach_l - dxz_l * dxz_l))
		var cur_dy_l: float = hl_fk.y - target_l.y
		if cur_dy_l > max_dy_l:
			needed_drop = minf(needed_drop, -(cur_dy_l - max_dy_l) * plant_l)
	if plant_r > 0.35:
		var dxz_r: float = Vector2(target_r.x - hr_fk.x, target_r.z - hr_fk.z).length()
		var max_dy_r: float = sqrt(maxf(0.04, max_reach_r * max_reach_r - dxz_r * dxz_r))
		var cur_dy_r: float = hr_fk.y - target_r.y
		if cur_dy_r > max_dy_r:
			needed_drop = minf(needed_drop, -(cur_dy_r - max_dy_r) * plant_r)

	# Evitar hundir la pelvis bajo el suelo pero permitir agachadas/slips muy profundos de boxeo (~0.32m) sin levantar la cadera
	var min_hip_floor: float = maxf(ground_y_l, ground_y_r) + 0.22
	var cur_hips_y: float = minf(hl_fk.y, hr_fk.y)
	# Con pies planificados basta un descenso corto: si un pie queda lejos se da un paso, no una sentadilla
	var target_hips_corr: float = clampf(needed_drop, -0.13 if _stickman.has_planned_feet() else -0.34, 0.0)
	if cur_hips_y + target_hips_corr < min_hip_floor:
		target_hips_corr = min_hip_floor - cur_hips_y

	var hips_corr_alpha: float = 1.0 - exp(-26.0 * dt)
	_ground_offset_y = lerpf(_ground_offset_y, target_hips_corr, hips_corr_alpha)
	if absf(_ground_offset_y) > 0.0004:
		var corr_skel: Vector3 = _visual_to_skel_pos_basis * Vector3(0.0, _ground_offset_y, 0.0)
		skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos + corr_skel)

	# 4. Resolver IK analítico exacto de 2 huesos: solo aplica cuando el pie realmente apoya o tocaría debajo del piso,
	# dejando la pierna en vuelo 100% libre para abrir y extender toda la zancada (adiós micro-pasos!)
	var ik_w_l: float = 1.0 if fl_fk.y < ground_y_l - 0.008 else clampf(plant_l, 0.0, 1.0)
	var ik_w_r: float = 1.0 if fr_fk.y < ground_y_r - 0.008 else clampf(plant_r, 0.0, 1.0)
	if _stickman.has_planned_feet():
		ik_w_l = 1.0
		ik_w_r = 1.0
	if ik_w_l > 0.01:
		_solve_two_bone_leg_ik(true, _upleg_bone_l, _leg_bone_l, _foot_bone_l, target_l, plant_l, ik_w_l)
	if ik_w_r > 0.01:
		_solve_two_bone_leg_ik(false, _upleg_bone_r, _leg_bone_r, _foot_bone_r, target_r, plant_r, ik_w_r)


func _compute_grounded_foot_target(
	is_left: bool,
	fk_foot_char: Vector3,
	ground_y: float,
	plant: float,
	allow_pin: bool,
	dt: float
) -> Vector3:
	if _stickman.has_planned_feet():
		# El planificador ya decide dónde pisa cada pie en el mundo: usar ese punto sin filtros intermedios (cero patinaje)
		var ankle: Vector3 = _visual_root.to_local(_stickman.get_planned_foot_anchor(is_left))
		ankle.y = _foot_rest_y_char + ankle.y - ProceduralStickmanAnimator.FOOT_ANKLE_H
		# Rodar sobre la punta o el talón REALES de este modelo: el tobillo sube y avanza mientras la punta sigue en el suelo
		var roll: float = _stickman.get_planned_foot_pitch(is_left)
		if absf(roll) > 0.0005:
			var foot_yaw: float = angle_difference(_visual_root.global_rotation.y, _stickman.get_planned_foot_yaw(is_left))
			var pivot: Vector3 = Vector3(0.0, -_foot_rest_y_char, 0.05)
			if roll < 0.0:
				pivot = Vector3(0.0, _toe_rest_y_char - _foot_rest_y_char, -_foot_toe_len_char)
			ankle += Basis(Vector3.UP, foot_yaw) * (pivot + Basis(Vector3.RIGHT, roll) * -pivot)
		if is_left:
			_foot_pin_active_l = false
			_foot_ik_smooth_l = ankle
			_foot_ik_init_l = true
		else:
			_foot_pin_active_r = false
			_foot_ik_smooth_r = ankle
			_foot_ik_init_r = true
		return ankle
	var target: Vector3 = fk_foot_char
	var pin_active: bool = _foot_pin_active_l if is_left else _foot_pin_active_r
	var pin_world: Vector3 = _foot_pin_world_l if is_left else _foot_pin_world_r
	var pin_yaw: float = _foot_pin_yaw_l if is_left else _foot_pin_yaw_r
	var cur_yaw: float = _visual_root.global_rotation.y

	# Si el personaje giró fuerte (> 32°) respecto al ángulo en que plantó el pie, soltar el pin para evitar torceduras/piernas abiertas
	if pin_active and absf(angle_difference(pin_yaw, cur_yaw)) > 0.56:
		pin_active = false

	if allow_pin and plant >= 0.85:
		if not pin_active:
			pin_active = true
			pin_world = _visual_root.to_global(Vector3(fk_foot_char.x, ground_y, fk_foot_char.z))
			pin_yaw = cur_yaw
	elif not allow_pin or plant < 0.42:
		pin_active = false

	if pin_active:
		var pin_char: Vector3 = _visual_root.to_local(pin_world)
		var stickman_ik_active: bool = _stickman != null and _stickman.get_leg_ik_weight() > 0.5
		# Mantener cada pie dentro de su carril lateral anatómico natural (cero postura de cangrejo/sumo y cero cruce de piernas)
		if is_left:
			pin_char.x = clampf(pin_char.x, -0.34 if stickman_ik_active else -0.24, -0.02)
		else:
			pin_char.x = clampf(pin_char.x, 0.02, 0.34 if stickman_ik_active else 0.24)
		var off_xz: Vector2 = Vector2(pin_char.x - fk_foot_char.x, pin_char.z - fk_foot_char.z)
		var max_pin_stretch: float = 0.24 if stickman_ik_active else 0.16
		if off_xz.length() > max_pin_stretch:
			off_xz = off_xz.normalized() * max_pin_stretch
			pin_char.x = fk_foot_char.x + off_xz.x
			pin_char.z = fk_foot_char.z + off_xz.y
			pin_world = _visual_root.to_global(Vector3(pin_char.x, ground_y, pin_char.z))
		# Con el planificador IK activo, anclaje firme al suelo (0.90) eliminando deriva por diferencias de escala del modelo 3D
		var pin_strength: float = 0.90 if stickman_ik_active else 0.55
		var pin_w: float = smoothstep(0.42, 0.85, plant) * pin_strength
		target.x = lerpf(fk_foot_char.x, pin_char.x, pin_w)
		target.z = lerpf(fk_foot_char.z, pin_char.z, pin_w)

	if is_left:
		_foot_pin_active_l = pin_active
		_foot_pin_world_l = pin_world
		_foot_pin_yaw_l = pin_yaw
	else:
		_foot_pin_active_r = pin_active
		_foot_pin_world_r = pin_world
		_foot_pin_yaw_r = pin_yaw

	# Altura exacta al suelo: cuando el pie está apoyado (plant -> 1), la suela queda 100% pegada al piso (0mm flotación);
	# cuando está en vuelo (plant -> 0), conserva el arco de elevación sin hundirse jamás bajo el suelo.
	var clamped_fk_y: float = maxf(fk_foot_char.y, ground_y)
	target.y = lerpf(clamped_fk_y, ground_y, clampf(plant, 0.0, 1.0))

	# En vuelo libre (sin apoyo ni pin), seguir el arco real de la rodilla al instante sin arrastrar el pie hacia el suelo
	var init_done: bool = _foot_ik_init_l if is_left else _foot_ik_init_r
	var prev_s: Vector3 = _foot_ik_smooth_l if is_left else _foot_ik_smooth_r
	var smoothed: Vector3 = target
	if init_done and (pin_active or plant > 0.08):
		var smooth_rate: float = 55.0 if pin_active else 42.0
		var alpha: float = 1.0 - exp(-smooth_rate * dt)
		smoothed = prev_s.lerp(target, alpha)
	# Garantizar siempre que la altura final nunca quede debajo del suelo
	smoothed.y = maxf(smoothed.y, ground_y - 0.002)
	if is_left:
		_foot_ik_smooth_l = smoothed
		_foot_ik_init_l = true
	else:
		_foot_ik_smooth_r = smoothed
		_foot_ik_init_r = true
	return smoothed


func _solve_two_bone_leg_ik(
	is_left: bool,
	upleg_idx: int,
	leg_idx: int,
	foot_idx: int,
	target_foot_char: Vector3,
	plant: float,
	ik_weight: float = 1.0
) -> void:
	var h_g: Transform3D = skeleton.get_bone_global_pose(upleg_idx)
	var k_g: Transform3D = skeleton.get_bone_global_pose(leg_idx)
	var f_g: Transform3D = skeleton.get_bone_global_pose(foot_idx)

	var h_pos: Vector3 = _skel_to_visual_xform * h_g.origin
	var k_pos: Vector3 = _skel_to_visual_xform * k_g.origin
	var f_pos: Vector3 = _skel_to_visual_xform * f_g.origin

	var v_hk: Vector3 = k_pos - h_pos
	var v_kf: Vector3 = f_pos - k_pos
	var l1: float = v_hk.length()
	var l2: float = v_kf.length()
	if l1 < 0.10 or l2 < 0.10:
		return

	var v_ht: Vector3 = target_foot_char - h_pos
	var raw_d: float = v_ht.length()
	if raw_d < 0.05:
		return
	var d: float = clampf(raw_d, absf(l1 - l2) + 0.04, (l1 + l2) * 0.992)
	var u_ht: Vector3 = v_ht / raw_d
	var clamped_t: Vector3 = h_pos + u_ht * d

	# Vector polo anatómico de la rodilla: apunta limpio al frente (evita piernas arqueadas hacia los costados)
	var default_pole: Vector3 = Vector3(-0.02 if is_left else 0.02, 0.0, -1.0).normalized()
	var v_hf: Vector3 = f_pos - h_pos
	var u_hf: Vector3 = v_hf.normalized() if v_hf.length_squared() > 0.0001 else Vector3.DOWN
	var fk_pole: Vector3 = v_hk - u_hf * v_hk.dot(u_hf)
	var pole: Vector3 = default_pole
	if fk_pole.length() > 0.035 and fk_pole.dot(default_pole) > 0.15:
		pole = fk_pole.normalized().lerp(default_pole, 0.55).normalized()

	var pole_perp: Vector3 = pole - u_ht * pole.dot(u_ht)
	if pole_perp.length_squared() < 0.0004:
		pole_perp = default_pole - u_ht * default_pole.dot(u_ht)
	if pole_perp.length_squared() < 0.0004:
		pole_perp = Vector3(0.0, 0.0, -1.0)
	else:
		pole_perp = pole_perp.normalized()

	# Ley de cosenos exacta -> posición 3D exacta de la rodilla K_new
	var along: float = (l1 * l1 + d * d - l2 * l2) / (2.0 * d)
	var perp: float = sqrt(maxf(0.0, l1 * l1 - along * along))
	var k_new: Vector3 = h_pos + u_ht * along + pole_perp * perp

	var u_hk_old: Vector3 = v_hk / l1
	var u_hk_new: Vector3 = (k_new - h_pos).normalized()
	var q_hip_delta: Quaternion = _quat_from_to(u_hk_old, u_hk_new)

	var u_kf_after_hip: Vector3 = (q_hip_delta * (v_kf / l2)).normalized()
	var u_kf_new: Vector3 = (clamped_t - k_new).normalized()
	var q_knee_delta: Quaternion = _quat_from_to(u_kf_after_hip, u_kf_new)

	# Rotaciones globales en espacio VisualRoot (metros) -> rotaciones locales exactas del Skeleton3D
	var upleg_global_char: Basis = (_skel_to_visual_basis_ortho * h_g.basis).orthonormalized()
	var leg_global_char: Basis = (_skel_to_visual_basis_ortho * k_g.basis).orthonormalized()
	var foot_global_char: Basis = (_skel_to_visual_basis_ortho * f_g.basis).orthonormalized()

	var new_upleg_char: Basis = (Basis(q_hip_delta) * upleg_global_char).orthonormalized()
	var new_leg_char: Basis = (Basis(q_knee_delta * q_hip_delta) * leg_global_char).orthonormalized()

	var upleg_parent_idx: int = skeleton.get_bone_parent(upleg_idx)
	var upleg_parent_char: Basis = (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(upleg_parent_idx).basis).orthonormalized() if upleg_parent_idx >= 0 else _hips_parent_global_rest_char
	var local_upleg_b: Basis = (upleg_parent_char.inverse() * new_upleg_char).orthonormalized()
	var local_leg_b: Basis = (new_upleg_char.inverse() * new_leg_char).orthonormalized()

	var ik_w: float = clampf(ik_weight, 0.0, 1.0)
	if ik_w >= 0.99:
		skeleton.set_bone_pose_rotation(upleg_idx, local_upleg_b.get_rotation_quaternion().normalized())
		skeleton.set_bone_pose_rotation(leg_idx, local_leg_b.get_rotation_quaternion().normalized())
	else:
		var q_up_fk: Quaternion = skeleton.get_bone_pose_rotation(upleg_idx).normalized()
		var q_up_ik: Quaternion = local_upleg_b.get_rotation_quaternion().normalized()
		if q_up_fk.dot(q_up_ik) < 0.0:
			q_up_ik = -q_up_ik
		skeleton.set_bone_pose_rotation(upleg_idx, q_up_fk.slerp(q_up_ik, ik_w).normalized())

		var q_lg_fk: Quaternion = skeleton.get_bone_pose_rotation(leg_idx).normalized()
		var q_lg_ik: Quaternion = local_leg_b.get_rotation_quaternion().normalized()
		if q_lg_fk.dot(q_lg_ik) < 0.0:
			q_lg_ik = -q_lg_ik
		skeleton.set_bone_pose_rotation(leg_idx, q_lg_fk.slerp(q_lg_ik, ik_w).normalized())

	# Mantener la planta del pie nivelada contra la pendiente real del suelo/escalón cuando está apoyado
	var target_foot_char_b: Basis = foot_global_char
	if _stickman.has_planned_feet():
		# La suela sigue el rodamiento planificado talón -> planta -> punta, sin aplanarla a la fuerza
		var n_char: Vector3 = (_visual_root.global_transform.basis.orthonormalized().inverse() * _floor_normal_smooth).normalized()
		n_char = n_char.lerp(Vector3.UP, _stickman.get_stair_flat_weight()).normalized()
		# Rumbo de la pisada planificada (el del pie ya girado se invierte cuando la punta apunta muy arriba o muy abajo)
		var sole_yaw: float = angle_difference(_visual_root.global_rotation.y, _stickman.get_planned_foot_yaw(is_left))
		var fwd_f: Vector3 = Basis(Vector3.UP, sole_yaw) * Vector3.FORWARD
		fwd_f = (fwd_f - n_char * fwd_f.dot(n_char))
		if fwd_f.length_squared() > 0.01:
			var side_f: Vector3 = fwd_f.normalized().cross(n_char).normalized()
			var want_b: Basis = Basis(side_f, n_char, side_f.cross(n_char)).orthonormalized()
			want_b = Basis(side_f, _stickman.get_planned_foot_pitch(is_left)) * want_b
			target_foot_char_b = (want_b * _get_bone_rest_basis_in_char(foot_idx)).orthonormalized()
	elif plant > 0.25:
		var floor_n_char: Vector3 = (_visual_root.global_transform.basis.orthonormalized().inverse() * _floor_normal_smooth).normalized()
		var rest_foot_b: Basis = _get_bone_rest_basis_in_char(foot_idx)
		var foot_delta_cur: Basis = (foot_global_char * rest_foot_b.inverse()).orthonormalized()
		var foot_up_cur: Vector3 = (foot_delta_cur * Vector3.UP).normalized()
		var q_align: Quaternion = _quat_from_to(foot_up_cur, floor_n_char)
		var level_foot_b: Basis = (Basis(q_align) * foot_global_char).orthonormalized()
		var q_cur_f: Quaternion = foot_global_char.get_rotation_quaternion().normalized()
		var q_lvl_f: Quaternion = level_foot_b.get_rotation_quaternion().normalized()
		if q_cur_f.dot(q_lvl_f) < 0.0:
			q_lvl_f = -q_lvl_f
		# Mezcla orgánica: conserva el despegue de talón/punta al empujar mientras planta plana la suela en apoyo
		var level_w: float = clampf((plant - 0.25) / 0.75, 0.0, 1.0) * 0.72
		target_foot_char_b = Basis(q_cur_f.slerp(q_lvl_f, level_w)).orthonormalized()

	var actual_leg_char: Basis = new_leg_char if ik_w >= 0.99 else (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(leg_idx).basis).orthonormalized()
	var local_foot_b: Basis = (actual_leg_char.inverse() * target_foot_char_b).orthonormalized()
	skeleton.set_bone_pose_rotation(foot_idx, local_foot_b.get_rotation_quaternion().normalized())


## IK analítico de 2 huesos para apoyar manos sobre paredes/objetos o agarrar cornisas/bordes en parkour.
func _apply_exact_hand_surface_ik(dt: float) -> void:
	if skeleton == null or _stickman == null or _visual_root == null:
		return
	var pk_active: bool = maxf(_parkour_hand_ik_w_l, _parkour_hand_ik_w_r) > 0.015
	var combat_r: float = _stickman.get_combat_readiness()
	var des_l: float = 0.0
	var des_r: float = 0.0
	var tgt_pos_l: Vector3 = _env_hand_world_pos_l
	var tgt_pos_r: Vector3 = _env_hand_world_pos_r
	var tgt_norm_l: Vector3 = _env_hand_world_norm_l
	var tgt_norm_r: Vector3 = _env_hand_world_norm_r
	var track_rate: float = 16.0

	if pk_active:
		des_l = _parkour_hand_ik_w_l
		des_r = _parkour_hand_ik_w_r
		tgt_pos_l = _parkour_hand_pos_l
		tgt_pos_r = _parkour_hand_pos_r
		tgt_norm_l = _parkour_hand_norm_l
		tgt_norm_r = _parkour_hand_norm_r
		track_rate = 32.0
	else:
		var allow_ik: bool = (
			_stickman.is_upright_grounded()
			and not _stickman.is_strike_active()
			and not _stickman.is_sprinting_active()
			and combat_r < 0.45
			and _stickman.get_door_push_weight() < 0.28
		)
		var out_gate: float = smoothstep(0.45, 0.12, combat_r) if allow_ik else 0.0
		des_l = _env_hand_target_w_l * out_gate
		des_r = _env_hand_target_w_r * out_gate
		if weapon_visual != null and weapon_visual.visible:
			des_r = 0.0

	var rate_l: float = 28.0 if pk_active else (8.5 if des_l > _env_hand_smooth_w_l else (18.0 if combat_r >= 0.40 else 11.5))
	var rate_r: float = 28.0 if pk_active else (8.5 if des_r > _env_hand_smooth_w_r else (18.0 if combat_r >= 0.40 else 11.5))
	_env_hand_smooth_w_l = lerpf(_env_hand_smooth_w_l, des_l, 1.0 - exp(-rate_l * dt))
	_env_hand_smooth_w_r = lerpf(_env_hand_smooth_w_r, des_r, 1.0 - exp(-rate_r * dt))

	if _env_hand_smooth_w_l <= 0.015:
		_env_hand_pos_init_l = false
	else:
		var p_alpha_l: float = 1.0 - exp(-track_rate * dt)
		if not _env_hand_pos_init_l:
			_env_hand_smooth_pos_l = tgt_pos_l
			_env_hand_smooth_norm_l = tgt_norm_l
			_env_hand_pos_init_l = true
		else:
			_env_hand_smooth_pos_l = _env_hand_smooth_pos_l.lerp(tgt_pos_l, p_alpha_l)
			_env_hand_smooth_norm_l = _env_hand_smooth_norm_l.lerp(tgt_norm_l, p_alpha_l).normalized()

	if _env_hand_smooth_w_r <= 0.015:
		_env_hand_pos_init_r = false
	else:
		var p_alpha_r: float = 1.0 - exp(-track_rate * dt)
		if not _env_hand_pos_init_r:
			_env_hand_smooth_pos_r = tgt_pos_r
			_env_hand_smooth_norm_r = tgt_norm_r
			_env_hand_pos_init_r = true
		else:
			_env_hand_smooth_pos_r = _env_hand_smooth_pos_r.lerp(tgt_pos_r, p_alpha_r)
			_env_hand_smooth_norm_r = _env_hand_smooth_norm_r.lerp(tgt_norm_r, p_alpha_r).normalized()

	if _env_hand_smooth_w_l <= 0.015 and _env_hand_smooth_w_r <= 0.015:
		return

	var vis_inv: Transform3D = _visual_root.global_transform.affine_inverse()
	var vis_basis_inv: Basis = _visual_root.global_transform.basis.orthonormalized().inverse()

	if _env_hand_smooth_w_l > 0.015 and _arm_bone_l >= 0 and _forearm_bone_l >= 0 and _hand_bone_l >= 0:
		var pos_l_char: Vector3 = vis_inv * _env_hand_smooth_pos_l
		var norm_l_char: Vector3 = (vis_basis_inv * _env_hand_smooth_norm_l).normalized()
		_solve_two_bone_arm_ik(true, _arm_bone_l, _forearm_bone_l, _hand_bone_l, pos_l_char, norm_l_char, _env_hand_smooth_w_l, pk_active)

	if _env_hand_smooth_w_r > 0.015 and _arm_bone_r >= 0 and _forearm_bone_r >= 0 and _hand_bone_r >= 0:
		var pos_r_char: Vector3 = vis_inv * _env_hand_smooth_pos_r
		var norm_r_char: Vector3 = (vis_basis_inv * _env_hand_smooth_norm_r).normalized()
		_solve_two_bone_arm_ik(false, _arm_bone_r, _forearm_bone_r, _hand_bone_r, pos_r_char, norm_r_char, _env_hand_smooth_w_r, pk_active)


func _solve_two_bone_arm_ik(
	is_left: bool,
	arm_idx: int,
	forearm_idx: int,
	hand_idx: int,
	hit_pos_char: Vector3,
	hit_normal_char: Vector3,
	ik_weight: float,
	allow_overhead: bool = false
) -> void:
	var s_g: Transform3D = skeleton.get_bone_global_pose(arm_idx)
	var e_g: Transform3D = skeleton.get_bone_global_pose(forearm_idx)
	var w_g: Transform3D = skeleton.get_bone_global_pose(hand_idx)

	var s_pos: Vector3 = _skel_to_visual_xform * s_g.origin
	var e_pos: Vector3 = _skel_to_visual_xform * e_g.origin
	var w_pos: Vector3 = _skel_to_visual_xform * w_g.origin

	var v_se: Vector3 = e_pos - s_pos
	var v_ew: Vector3 = w_pos - e_pos
	var l1: float = v_se.length()
	var l2: float = v_ew.length()
	if l1 < 0.05 or l2 < 0.05:
		return

	var sgn: float = -1.0 if is_left else 1.0
	var n_surf: Vector3 = hit_normal_char.normalized() if hit_normal_char.length_squared() > 0.01 else Vector3.BACK
	var p_des: Vector3 = -n_surf # La palma apunta hacia adentro de la pared / superficie

	# Dirección natural de los dedos: hacia arriba en paredes verticales, hacia adelante sobre mesas/barandillas
	var f_raw: Vector3
	if n_surf.y >= 0.55:
		f_raw = Vector3(sgn * 0.22, 0.0, -0.96).normalized()
	else:
		f_raw = Vector3(0.0, 0.94, -0.22).normalized()
	var f_proj: Vector3 = f_raw - p_des * f_raw.dot(p_des)
	var f_des: Vector3 = f_proj.normalized() if f_proj.length_squared() > 0.001 else Vector3.UP

	# Ubicar la muñeca estrictamente del lado del pasillo de la pared (jamás cruzar el plano sólido del muro)
	var target_wrist: Vector3 = hit_pos_char + n_surf * 0.042 - f_des * 0.055
	var arm_len_total: float = l1 + l2
	var min_d: float = maxf(arm_len_total * 0.52, absf(l1 - l2) + 0.14) # Codo siempre entre ~28° y ~112° (físicamente natural)
	var max_d: float = arm_len_total * 0.935

	# Si el hombro quedó muy cerca de la pared, deslizar el objetivo hacia adelante/abajo SOBRE el plano de la pared
	# para lograr distancia anatómica cómoda SIN jamás empujar la mano dentro del muro.
	var to_t: Vector3 = target_wrist - s_pos
	var raw_d: float = to_t.length()
	if raw_d < min_d and n_surf.y < 0.55:
		var fwd_slide: Vector3 = Vector3(0.0, -0.35, -0.94)
		fwd_slide = fwd_slide - n_surf * fwd_slide.dot(n_surf)
		if fwd_slide.length_squared() > 0.01:
			target_wrist += fwd_slide.normalized() * (min_d - raw_d + 0.05)
			to_t = target_wrist - s_pos
			raw_d = to_t.length()
	if raw_d < 0.05:
		return

	# Guardias anatómicas estrictas: jamás doblar el brazo hacia atrás, cruzar el pecho ni forzar ángulos imposibles
	var ik_w: float = ik_weight
	if allow_overhead:
		# En escalada de cornisas/bordes permitimos extensión total sobre la cabeza y empuje hasta por debajo del hombro
		var dist_guard_pk: float = clampf((arm_len_total * 1.55 - raw_d) / 0.35, 0.0, 1.0)
		var close_guard_pk: float = clampf((raw_d - (arm_len_total * 0.24)) / 0.14, 0.0, 1.0)
		var side_guard_pk: float = clampf((0.18 - to_t.x * (-sgn)) / 0.18, 0.0, 1.0)
		ik_w = clampf(ik_weight * dist_guard_pk * close_guard_pk * side_guard_pk, 0.0, 1.0)
	else:
		var back_guard: float = clampf((0.06 - to_t.z) / 0.18, 0.0, 1.0)
		var dist_guard: float = clampf((arm_len_total * 1.28 - raw_d) / 0.28, 0.0, 1.0)
		var close_guard: float = clampf((raw_d - (arm_len_total * 0.34)) / 0.16, 0.0, 1.0)
		var side_guard: float = clampf((0.12 - to_t.x * (-sgn)) / 0.18, 0.0, 1.0)
		var height_guard: float = clampf((0.34 - to_t.y) / 0.18, 0.0, 1.0) * clampf((to_t.y + 0.52) / 0.18, 0.0, 1.0)
		var wall_face_guard: float = clampf(((s_pos - hit_pos_char).dot(n_surf) - 0.06) / 0.14, 0.0, 1.0)
		ik_w = clampf(ik_weight * back_guard * dist_guard * close_guard * side_guard * height_guard * wall_face_guard, 0.0, 1.0)
	if ik_w <= 0.01:
		return

	var d: float = clampf(raw_d, min_d * (0.72 if allow_overhead else 1.0), arm_len_total * (0.985 if allow_overhead else 0.935))
	var u_st: Vector3 = to_t / raw_d
	var clamped_t: Vector3 = s_pos + u_st * d
	# Barrera dura de pared en la muñeca: nunca penetrar detrás del plano de la superficie
	if not allow_overhead:
		var wrist_plane_d: float = (clamped_t - hit_pos_char).dot(n_surf)
		if wrist_plane_d < 0.036:
			clamped_t += n_surf * (0.036 - wrist_plane_d)
			to_t = clamped_t - s_pos
			d = clampf(to_t.length(), min_d, max_d)
			u_st = to_t.normalized()
			clamped_t = s_pos + u_st * d

	# Polo anatómico del codo: en escalada abre ligeramente los codos hacia afuera/abajo para dominada limpia
	var pole_hint: Vector3 = (Vector3(sgn * 0.52, -0.78, 0.38)).normalized() if allow_overhead else (Vector3(sgn * 0.34, -0.86, 0.30) + n_surf * 0.42).normalized()
	var pole_perp: Vector3 = pole_hint - u_st * pole_hint.dot(u_st)
	if pole_perp.length_squared() < 0.01:
		var alt_pole: Vector3 = (Vector3(0.0, -0.75, 0.35) + n_surf * 0.55).normalized()
		pole_perp = (alt_pole - u_st * alt_pole.dot(u_st)).normalized()
	else:
		pole_perp = pole_perp.normalized()

	var along: float = (l1 * l1 + d * d - l2 * l2) / (2.0 * d)
	var perp: float = sqrt(maxf(0.0, l1 * l1 - along * along))
	var e_new: Vector3 = s_pos + u_st * along + pole_perp * perp
	# Si el codo aún quedara demasiado pegado a la pared, empujar el polo suavemente hacia el pasillo (+n_surf)
	var elbow_plane_d: float = (e_new - hit_pos_char).dot(n_surf)
	if elbow_plane_d < 0.075:
		var push_pole: Vector3 = (pole_perp + n_surf * 0.85)
		push_pole = push_pole - u_st * push_pole.dot(u_st)
		if push_pole.length_squared() > 0.01:
			pole_perp = push_pole.normalized()
			e_new = s_pos + u_st * along + pole_perp * perp

	var u_se_old: Vector3 = v_se / l1
	var u_se_new: Vector3 = (e_new - s_pos).normalized()
	var q_arm_delta: Quaternion = _quat_from_to(u_se_old, u_se_new)

	var u_ew_after_arm: Vector3 = (q_arm_delta * (v_ew / l2)).normalized()
	var u_ew_new: Vector3 = (clamped_t - e_new).normalized()
	var q_forearm_delta: Quaternion = _quat_from_to(u_ew_after_arm, u_ew_new)

	var arm_global_char: Basis = (_skel_to_visual_basis_ortho * s_g.basis).orthonormalized()
	var forearm_global_char: Basis = (_skel_to_visual_basis_ortho * e_g.basis).orthonormalized()
	var new_arm_char: Basis = (Basis(q_arm_delta) * arm_global_char).orthonormalized()
	var new_forearm_char: Basis = (Basis(q_forearm_delta * q_arm_delta) * forearm_global_char).orthonormalized()

	var arm_parent_idx: int = skeleton.get_bone_parent(arm_idx)
	var arm_parent_char: Basis = (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(arm_parent_idx).basis).orthonormalized() if arm_parent_idx >= 0 else _hips_parent_global_rest_char
	var local_arm_b: Basis = (arm_parent_char.inverse() * new_arm_char).orthonormalized()
	var local_forearm_b: Basis = (new_arm_char.inverse() * new_forearm_char).orthonormalized()

	if ik_w >= 0.99:
		skeleton.set_bone_pose_rotation(arm_idx, local_arm_b.get_rotation_quaternion().normalized())
		skeleton.set_bone_pose_rotation(forearm_idx, local_forearm_b.get_rotation_quaternion().normalized())
	else:
		var q_arm_fk: Quaternion = skeleton.get_bone_pose_rotation(arm_idx).normalized()
		var q_arm_ik: Quaternion = local_arm_b.get_rotation_quaternion().normalized()
		if q_arm_fk.dot(q_arm_ik) < 0.0:
			q_arm_ik = -q_arm_ik
		skeleton.set_bone_pose_rotation(arm_idx, q_arm_fk.slerp(q_arm_ik, ik_w).normalized())

		var q_fa_fk: Quaternion = skeleton.get_bone_pose_rotation(forearm_idx).normalized()
		var q_fa_ik: Quaternion = local_forearm_b.get_rotation_quaternion().normalized()
		if q_fa_fk.dot(q_fa_ik) < 0.0:
			q_fa_ik = -q_fa_ik
		skeleton.set_bone_pose_rotation(forearm_idx, q_fa_fk.slerp(q_fa_ik, ik_w).normalized())

	# Alinear la palma paralela a la pared con límite anatómico real de muñeca (<= 62° desde rest-pose -> jamás torsión imposible)
	var palm_ready: bool = _hand_palm_ready_l if is_left else _hand_palm_ready_r
	if palm_ready:
		var palm_to_bone: Basis = _hand_palm_to_bone_l if is_left else _hand_palm_to_bone_r
		var s_des: Vector3 = f_des.cross(p_des).normalized()
		var des_palm_frame: Basis = Basis(f_des, p_des, s_des).orthonormalized()
		var target_hand_char: Basis = (des_palm_frame * palm_to_bone).orthonormalized()
		var actual_forearm_char: Basis = new_forearm_char if ik_w >= 0.99 else (_skel_to_visual_basis_ortho * skeleton.get_bone_global_pose(forearm_idx).basis).orthonormalized()
		var local_hand_ik_q: Quaternion = (actual_forearm_char.inverse() * target_hand_char).orthonormalized().get_rotation_quaternion().normalized()
		# Clampear desviación total de muñeca a límite humano real (62°) para que jamás retuerza la mano/antebrazo
		var q_hand_rest: Quaternion = skeleton.get_bone_rest(hand_idx).basis.get_rotation_quaternion().normalized()
		if q_hand_rest.dot(local_hand_ik_q) < 0.0:
			local_hand_ik_q = -local_hand_ik_q
		var wrist_ang: float = q_hand_rest.angle_to(local_hand_ik_q)
		var max_wrist_rad: float = deg_to_rad(62.0)
		if wrist_ang > max_wrist_rad and wrist_ang > 0.001:
			local_hand_ik_q = q_hand_rest.slerp(local_hand_ik_q, max_wrist_rad / wrist_ang).normalized()

		if ik_w >= 0.99:
			skeleton.set_bone_pose_rotation(hand_idx, local_hand_ik_q)
		else:
			var q_h_fk: Quaternion = skeleton.get_bone_pose_rotation(hand_idx).normalized()
			if q_h_fk.dot(local_hand_ik_q) < 0.0:
				local_hand_ik_q = -local_hand_ik_q
			skeleton.set_bone_pose_rotation(hand_idx, q_h_fk.slerp(local_hand_ik_q, ik_w).normalized())


func _quat_from_to(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a: Vector3 = from_dir.normalized()
	var b: Vector3 = to_dir.normalized()
	var dot_ab: float = clampf(a.dot(b), -1.0, 1.0)
	if dot_ab >= 0.99995:
		return Quaternion.IDENTITY
	if dot_ab <= -0.99995:
		var ortho: Vector3 = a.cross(Vector3.RIGHT)
		if ortho.length_squared() < 0.001:
			ortho = a.cross(Vector3.FORWARD)
		return Quaternion(ortho.normalized(), PI)
	var axis: Vector3 = a.cross(b).normalized()
	return Quaternion(axis, acos(dot_ab)).normalized()


func _update_finger_fists(dt: float, applied_delta_char: Dictionary) -> void:
	# Transición fluida independiente por mano: puño cerrado firme <-> relajado con dedos vivos <-> palma abierta
	var target_grip_l: float = _stickman.get_hand_grip_target(true)
	var target_grip_r: float = _stickman.get_hand_grip_target(false)
	var target_splay_l: float = _stickman.get_hand_splay_target(true)
	var target_splay_r: float = _stickman.get_hand_splay_target(false)

	var holding_weapon_r: bool = weapon_visual != null and weapon_visual.visible
	if holding_weapon_r:
		target_grip_r = 0.80
		target_splay_r = 0.0

	var grip_alpha: float = 1.0 - exp(-14.5 * dt)
	_grip_l = lerpf(_grip_l, target_grip_l, grip_alpha)
	_grip_r = lerpf(_grip_r, target_grip_r, grip_alpha)
	_splay_l = lerpf(_splay_l, target_splay_l, grip_alpha)
	_splay_r = lerpf(_splay_r, target_splay_r, grip_alpha)

	_apply_hand_fingers(_finger_entries_l, _thumb_entries_l, _grip_l, _splay_l, false, 0.0)
	_apply_hand_fingers(_finger_entries_r, _thumb_entries_r, _grip_r, _splay_r, holding_weapon_r, 1.7)

	# Articulación fluida de puntas de pie (LeftToeBase / RightToeBase) usando su eje anatómico local exacto
	var toe_alpha: float = 1.0 - exp(-22.0 * dt)
	if _toe_bone_l >= 0 and _foot_bone_l >= 0 and applied_delta_char.has(_foot_bone_l):
		var delta_l: Basis = applied_delta_char[_foot_bone_l] as Basis
		var fwd_l: Vector3 = delta_l * _foot_rest_fwd_l
		var heel_lift_l: float = rad_to_deg(asin(clampf(-fwd_l.y, 0.0, 0.78)))
		var ankle_push_l: float = clampf(-rad_to_deg(_stickman.ankle_l.rotation.x), 0.0, 38.0) if _stickman.ankle_l != null else 0.0
		var target_toe_l: float = clampf(maxf(heel_lift_l * 0.92, ankle_push_l * 0.78), 0.0, 42.0) if _stickman.is_upright_grounded() else 0.0
		_toe_bend_l = lerpf(_toe_bend_l, target_toe_l, toe_alpha)
		skeleton.set_bone_pose_rotation(_toe_bone_l, (_toe_rest_l * Quaternion(_toe_up_axis_l, deg_to_rad(_toe_bend_l))).normalized())

	if _toe_bone_r >= 0 and _foot_bone_r >= 0 and applied_delta_char.has(_foot_bone_r):
		var delta_r: Basis = applied_delta_char[_foot_bone_r] as Basis
		var fwd_r: Vector3 = delta_r * _foot_rest_fwd_r
		var heel_lift_r: float = rad_to_deg(asin(clampf(-fwd_r.y, 0.0, 0.78)))
		var ankle_push_r: float = clampf(-rad_to_deg(_stickman.ankle_r.rotation.x), 0.0, 38.0) if _stickman.ankle_r != null else 0.0
		var target_toe_r: float = clampf(maxf(heel_lift_r * 0.92, ankle_push_r * 0.78), 0.0, 42.0) if _stickman.is_upright_grounded() else 0.0
		_toe_bend_r = lerpf(_toe_bend_r, target_toe_r, toe_alpha)
		skeleton.set_bone_pose_rotation(_toe_bone_r, (_toe_rest_r * Quaternion(_toe_up_axis_r, deg_to_rad(_toe_bend_r))).normalized())


func _apply_hand_fingers(
	finger_entries: Array[Dictionary],
	thumb_entries: Array[Dictionary],
	grip: float,
	splay: float,
	holding_weapon: bool,
	phase_seed: float
) -> void:
	# 1. Cuatro dedos (Índice=0, Medio=1, Anular=2, Meñique=3) con cierre escalonado natural y micro-movimiento vivo
	var idle_life_w: float = clampf(1.0 - grip * 1.35, 0.0, 1.0) * (1.0 - clampf(splay * 1.1, 0.0, 0.85))
	for entry: Dictionary in finger_entries:
		var bi: int = int(entry["bone_idx"])
		var rest_q: Quaternion = entry["rest_q"] as Quaternion
		var curl_axis: Vector3 = entry["curl_axis"] as Vector3
		var splay_axis: Vector3 = entry["splay_axis"] as Vector3
		var phalanx: int = int(entry["phalanx"])
		var f_idx: int = int(entry["finger_idx"])
		var splay_sign: float = float(entry["splay_sign"])

		# Cierre progresivo real: meñique y anular cierran un instante antes que índice y medio
		var close_delay: float = float(3 - f_idx) * 0.06
		var f_grip: float = clampf((grip - close_delay) / maxf(0.1, 1.0 - close_delay), 0.0, 1.0)
		var f_bias: float = float(entry["relax_bias"])
		var micro_wave: float = sin(_hand_anim_time * (1.45 + float(f_idx) * 0.22) + phase_seed + float(f_idx) * 0.95) * 2.8 * idle_life_w

		var open_deg: float = -3.0 if phalanx == 1 else (3.0 if phalanx == 2 else 2.0)
		var relax_deg: float = (18.0 if phalanx == 1 else (24.0 if phalanx == 2 else 14.0)) * f_bias + micro_wave
		var fist_deg: float = 82.0 if phalanx == 1 else (94.0 if phalanx == 2 else 66.0)
		if holding_weapon:
			fist_deg = 72.0 if phalanx == 1 else (84.0 if phalanx == 2 else 58.0)

		var target_deg: float = 0.0
		if f_grip < 0.20:
			target_deg = lerpf(open_deg, relax_deg, f_grip / 0.20)
		else:
			target_deg = lerpf(relax_deg, fist_deg, smoothstep(0.0, 1.0, (f_grip - 0.20) / 0.80))

		var rot_q: Quaternion = Quaternion(curl_axis, deg_to_rad(target_deg))
		# Apertura lateral (abanico de dedos) solo en nudillo base (falange 1) cuando la mano se abre
		if phalanx == 1 and absf(splay_sign) > 0.01 and splay > 0.01:
			var splay_deg: float = splay_sign * splay * (1.0 - f_grip) * 11.0
			rot_q = Quaternion(splay_axis, deg_to_rad(splay_deg)) * rot_q

		skeleton.set_bone_pose_rotation(bi, (rest_q * rot_q).normalized())

	# 2. Pulgar completo (Thumb1 oposición + Thumb2/Thumb3 envolviendo firmemente por fuera del puño)
	var thumb_grip: float = clampf((grip - 0.14) / 0.86, 0.0, 1.0)
	var thumb_micro: float = sin(_hand_anim_time * 1.25 + phase_seed + 2.4) * 2.0 * idle_life_w
	for entry: Dictionary in thumb_entries:
		var bi: int = int(entry["bone_idx"])
		var rest_q: Quaternion = entry["rest_q"] as Quaternion
		var curl_axis: Vector3 = entry["curl_axis"] as Vector3
		var phalanx: int = int(entry["phalanx"])

		var open_t: float = -10.0 if phalanx == 1 else (-2.0 if phalanx == 2 else 0.0)
		var relax_t: float = (6.0 if phalanx == 1 else (10.0 if phalanx == 2 else 8.0)) + thumb_micro
		var fist_t: float = 34.0 if phalanx == 1 else (36.0 if phalanx == 2 else 44.0)
		if holding_weapon:
			fist_t = 30.0 if phalanx == 1 else (30.0 if phalanx == 2 else 38.0)

		var target_t: float = 0.0
		if thumb_grip < 0.18:
			target_t = lerpf(open_t, relax_t, thumb_grip / 0.18)
		else:
			target_t = lerpf(relax_t, fist_t, smoothstep(0.0, 1.0, (thumb_grip - 0.18) / 0.82))

		skeleton.set_bone_pose_rotation(bi, (rest_q * Quaternion(curl_axis, deg_to_rad(target_t))).normalized())


func _cache_skeleton_mapping() -> void:
	_bone_links.clear()
	_finger_entries_l.clear()
	_finger_entries_r.clear()
	_thumb_entries_l.clear()
	_thumb_entries_r.clear()
	_toe_bone_l = -1
	_toe_bone_r = -1
	_upleg_bone_l = -1
	_upleg_bone_r = -1
	_leg_bone_l = -1
	_leg_bone_r = -1
	_foot_bone_l = -1
	_foot_bone_r = -1
	_toe_bend_l = 0.0
	_toe_bend_r = 0.0
	_smoothed_bone_rot.clear()
	_hips_pos_initialized = false
	_ground_offset_y = 0.0
	_foot_pin_active_l = false
	_foot_pin_active_r = false
	_foot_ik_init_l = false
	_foot_ik_init_r = false

	# Transformación completa del Skeleton3D respecto a VisualRoot (absorbe scale=0.01, rot=90° y yaw=180° de Mixamo)
	var skel_to_visual: Transform3D = _compute_local_transform_to_ancestor(skeleton, _visual_root)
	_skel_to_visual_xform = skel_to_visual
	_skel_to_visual_basis_ortho = skel_to_visual.basis.orthonormalized()
	_visual_to_skel_pos_basis = skel_to_visual.basis.inverse()
	_hips_parent_global_rest_char = _skel_to_visual_basis_ortho

	_hips_bone_idx = _find_bone_by_suffix("Hips")
	if _hips_bone_idx >= 0:
		_hips_rest_pose_pos = skeleton.get_bone_rest(_hips_bone_idx).origin

	# Lista en orden estricto jerárquico padre -> hijo con curvatura progresiva en las 3 vértebras y reparto anatómico de muñeca
	var specs: Array[Dictionary] = [
		{"suffix": "Hips", "joint": _stickman.pelvis, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "Spine", "joint": _stickman.waist, "arm_side": 0, "blend": 0.56, "pjoint": _stickman.pelvis},
		{"suffix": "Spine1", "joint": _stickman.chest, "arm_side": 0, "blend": 0.44, "pjoint": _stickman.waist},
		{"suffix": "Spine2", "joint": _stickman.chest, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "Neck", "joint": _stickman.neck, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "Head", "joint": _stickman.head, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "LeftShoulder", "joint": _stickman.clavicle_l, "arm_side": 0, "blend": 0.34, "pjoint": _stickman.chest},
		{"suffix": "LeftArm", "joint": _stickman.shoulder_l, "arm_side": -1, "blend": 0.0, "pjoint": null},
		{"suffix": "LeftForeArm", "joint": _stickman.elbow_l, "arm_side": -1, "blend": 0.0, "pjoint": null, "twist_role": 1, "wrist_joint": _stickman.wrist_l},
		{"suffix": "LeftHand", "joint": _stickman.wrist_l, "arm_side": -1, "blend": 0.0, "pjoint": null, "twist_role": 2},
		{"suffix": "RightShoulder", "joint": _stickman.clavicle_r, "arm_side": 0, "blend": 0.34, "pjoint": _stickman.chest},
		{"suffix": "RightArm", "joint": _stickman.shoulder_r, "arm_side": 1, "blend": 0.0, "pjoint": null},
		{"suffix": "RightForeArm", "joint": _stickman.elbow_r, "arm_side": 1, "blend": 0.0, "pjoint": null, "twist_role": 1, "wrist_joint": _stickman.wrist_r},
		{"suffix": "RightHand", "joint": _stickman.wrist_r, "arm_side": 1, "blend": 0.0, "pjoint": null, "twist_role": 2},
		{"suffix": "LeftUpLeg", "joint": _stickman.hip_l, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "LeftLeg", "joint": _stickman.knee_l, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "LeftFoot", "joint": _stickman.ankle_l, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "RightUpLeg", "joint": _stickman.hip_r, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "RightLeg", "joint": _stickman.knee_r, "arm_side": 0, "blend": 0.0, "pjoint": null},
		{"suffix": "RightFoot", "joint": _stickman.ankle_r, "arm_side": 0, "blend": 0.0, "pjoint": null},
	]

	for spec: Dictionary in specs:
		var suffix: String = str(spec["suffix"])
		var b_idx: int = _find_bone_by_suffix(suffix)
		if b_idx < 0:
			continue
		var arm_side: int = int(spec["arm_side"])
		var ref_inv: Basis = Basis.IDENTITY
		if arm_side < 0:
			ref_inv = _tpose_left_arm_inv
		elif arm_side > 0:
			ref_inv = _tpose_right_arm_inv

		var slerp_rate: float = 34.0
		if suffix in ["Neck", "Head"]:
			slerp_rate = 18.5
		elif suffix in ["Hips", "Spine", "Spine1", "Spine2", "LeftShoulder", "RightShoulder"]:
			slerp_rate = 20.5
		elif suffix in ["LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]:
			slerp_rate = 58.0
		elif suffix in ["LeftHand", "RightHand"]:
			slerp_rate = 28.0
		var entry: Dictionary = {
			"bone_idx": b_idx,
			"parent_idx": skeleton.get_bone_parent(b_idx),
			"joint": spec["joint"],
			"parent_joint": spec["pjoint"],
			"blend_with_parent": float(spec["blend"]),
			"ref_tpose_inv": ref_inv,
			"skel_rest_char": _get_bone_rest_basis_in_char(b_idx),
			"slerp_rate": slerp_rate,
			"wrist_twist_role": int(spec.get("twist_role", 0)),
			"wrist_joint": spec.get("wrist_joint", null),
		}
		_bone_links.append(entry)

	# Calibrar ejes anatómicos exactos de dedos y pulgares de ambas manos desde el rest-pose real del esqueleto
	_arm_bone_l = _find_bone_by_suffix("LeftArm")
	_forearm_bone_l = _find_bone_by_suffix("LeftForeArm")
	_hand_bone_l = _find_bone_by_suffix("LeftHand")
	_arm_bone_r = _find_bone_by_suffix("RightArm")
	_forearm_bone_r = _find_bone_by_suffix("RightForeArm")
	_hand_bone_r = _find_bone_by_suffix("RightHand")
	_cache_hand_finger_rig(true)
	_cache_hand_finger_rig(false)

	# Calibrar cadena completa de piernas (UpLeg -> Leg -> Foot -> ToeBase) para IK analítico exacto
	_upleg_bone_l = _find_bone_by_suffix("LeftUpLeg")
	_upleg_bone_r = _find_bone_by_suffix("RightUpLeg")
	_leg_bone_l = _find_bone_by_suffix("LeftLeg")
	_leg_bone_r = _find_bone_by_suffix("RightLeg")
	_foot_bone_l = _find_bone_by_suffix("LeftFoot")
	_foot_bone_r = _find_bone_by_suffix("RightFoot")
	_toe_bone_l = _find_bone_by_suffix("LeftToeBase")
	_toe_bone_r = _find_bone_by_suffix("RightToeBase")

	if _foot_bone_l >= 0 and _foot_bone_r >= 0:
		var rest_fl_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(_foot_bone_l).origin
		var rest_fr_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(_foot_bone_r).origin
		_foot_rest_y_char = minf(rest_fl_char.y, rest_fr_char.y)

		if _toe_bone_l >= 0:
			_toe_rest_l = skeleton.get_bone_rest(_toe_bone_l).basis.get_rotation_quaternion().normalized()
			var rest_tl_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(_toe_bone_l).origin
			_toe_rest_y_char = rest_tl_char.y
			var rest_ank_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(_foot_bone_l).origin
			_foot_toe_len_char = clampf(Vector2(rest_tl_char.x - rest_ank_char.x, rest_tl_char.z - rest_ank_char.z).length(), 0.08, 0.20)
			var dir_l: Vector3 = rest_tl_char - rest_fl_char
			dir_l.y = 0.0
			if dir_l.length_squared() > 0.0001:
				_foot_rest_fwd_l = dir_l.normalized()
			var toe_axis_char_l: Vector3 = _foot_rest_fwd_l.cross(Vector3.UP)
			if toe_axis_char_l.length_squared() > 0.0001:
				_toe_up_axis_l = (_get_bone_rest_basis_in_char(_toe_bone_l).inverse() * toe_axis_char_l.normalized()).normalized()
		if _toe_bone_r >= 0:
			_toe_rest_r = skeleton.get_bone_rest(_toe_bone_r).basis.get_rotation_quaternion().normalized()
			var rest_tr_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(_toe_bone_r).origin
			_toe_rest_y_char = minf(_toe_rest_y_char, rest_tr_char.y)
			var dir_r: Vector3 = rest_tr_char - rest_fr_char
			dir_r.y = 0.0
			if dir_r.length_squared() > 0.0001:
				_foot_rest_fwd_r = dir_r.normalized()
			var toe_axis_char_r: Vector3 = _foot_rest_fwd_r.cross(Vector3.UP)
			if toe_axis_char_r.length_squared() > 0.0001:
				_toe_up_axis_r = (_get_bone_rest_basis_in_char(_toe_bone_r).inverse() * toe_axis_char_r.normalized()).normalized()

	if _bone_links.is_empty():
		var sample: PackedStringArray = PackedStringArray()
		for k: int in range(mini(6, skeleton.get_bone_count())):
			sample.append(skeleton.get_bone_name(k))
		push_warning("HumanoidSkeletonDriver: 0 huesos mapeados. Ejemplos en skeleton: %s" % ", ".join(sample))


## Calcula automáticamente el plano de la palma y los ejes exactos de cierre/apertura de CADA falange
## directamente desde el rest-pose del Skeleton3D (100% agnóstico a orientación de huesos de Blender/Mixamo).
func _cache_hand_finger_rig(is_left: bool) -> void:
	var side_prefix: String = "LeftHand" if is_left else "RightHand"
	var hand_idx: int = _find_bone_by_suffix(side_prefix)
	if hand_idx < 0:
		return

	var p_hand: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(hand_idx).origin
	var idx1_i: int = _find_bone_by_suffix(side_prefix + "Index1")
	var mid1_i: int = _find_bone_by_suffix(side_prefix + "Middle1")
	var pnk1_i: int = _find_bone_by_suffix(side_prefix + "Pinky1")
	var th1_i: int = _find_bone_by_suffix(side_prefix + "Thumb1")
	var th2_i: int = _find_bone_by_suffix(side_prefix + "Thumb2")

	var v_mid_char: Vector3 = Vector3(-1.0, 0.0, 0.0) if is_left else Vector3(1.0, 0.0, 0.0)
	if mid1_i >= 0:
		var p_mid1: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(mid1_i).origin
		if p_mid1.distance_squared_to(p_hand) > 0.00001:
			v_mid_char = (p_mid1 - p_hand).normalized()

	var v_across_char: Vector3 = Vector3(0.0, 0.0, 1.0)
	if idx1_i >= 0 and pnk1_i >= 0:
		var p_idx1: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(idx1_i).origin
		var p_pnk1: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(pnk1_i).origin
		if p_pnk1.distance_squared_to(p_idx1) > 0.00001:
			v_across_char = (p_pnk1 - p_idx1).normalized()

	# Normal hacia el interior de la palma (en T-pose estándar Mixamo apunta hacia -Y; se adapta automáticamente a A-pose)
	var v_palm_char: Vector3 = v_across_char.cross(v_mid_char) if is_left else v_mid_char.cross(v_across_char)
	if v_palm_char.length_squared() < 0.001:
		v_palm_char = Vector3(0.0, -1.0, 0.0)
	else:
		v_palm_char = v_palm_char.normalized()
	if v_palm_char.y > 0.35:
		v_palm_char = -v_palm_char

	# Guardar marco ortonormal exacto de la palma respecto al hueso Hand (para apoyar la palma plana contra paredes/mesas)
	var f_rest: Vector3 = v_mid_char.normalized()
	var p_rest_raw: Vector3 = v_palm_char - f_rest * v_palm_char.dot(f_rest)
	if p_rest_raw.length_squared() > 0.001:
		var p_rest: Vector3 = p_rest_raw.normalized()
		var s_rest: Vector3 = f_rest.cross(p_rest).normalized()
		var rest_palm_frame: Basis = Basis(f_rest, p_rest, s_rest).orthonormalized()
		var hand_rest_b: Basis = _get_bone_rest_basis_in_char(hand_idx)
		var palm_to_bone: Basis = (rest_palm_frame.inverse() * hand_rest_b).orthonormalized()
		if is_left:
			_hand_palm_to_bone_l = palm_to_bone
			_hand_palm_ready_l = true
		else:
			_hand_palm_to_bone_r = palm_to_bone
			_hand_palm_ready_r = true

	# Calcular la postura exacta de agarre en el hueco de la palma derecha (el tubo sale perpendicular por el lado pulgar/índice)
	if not is_left:
		var grip_pos_char: Vector3 = p_hand + v_mid_char * 0.086 + v_palm_char * 0.030
		var wep_y_char: Vector3 = (-v_across_char * 0.95 + v_mid_char * 0.30).normalized()
		var wep_z_char: Vector3 = v_palm_char.cross(wep_y_char)
		if wep_z_char.length_squared() < 0.001:
			wep_z_char = v_mid_char
		else:
			wep_z_char = wep_z_char.normalized()
		var wep_x_char: Vector3 = wep_y_char.cross(wep_z_char).normalized()
		var wep_basis_char: Basis = Basis(wep_x_char, wep_y_char, wep_z_char).orthonormalized()
		var hand_rest_char: Transform3D = _skel_to_visual_xform * skeleton.get_bone_global_rest(hand_idx)
		_rhand_grip_local_xform = hand_rest_char.affine_inverse() * Transform3D(wep_basis_char, grip_pos_char)
		_rhand_grip_ready = true

	var finger_names: Array[String] = ["Index", "Middle", "Ring", "Pinky"]
	var relax_biases: Array[float] = [0.74, 0.96, 1.12, 1.26]
	var splay_signs: Array[float] = [-1.0, -0.25, 0.45, 1.0]
	var target_finger_list: Array[Dictionary] = _finger_entries_l if is_left else _finger_entries_r

	for f_idx: int in range(finger_names.size()):
		var fname: String = finger_names[f_idx]
		for phalanx: int in range(1, 4):
			var bi: int = _find_bone_by_suffix(side_prefix + fname + str(phalanx))
			if bi < 0:
				continue
			var next_i: int = _find_bone_by_suffix(side_prefix + fname + str(phalanx + 1))
			var v_bone_char: Vector3 = v_mid_char
			if next_i >= 0:
				var p_a: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(bi).origin
				var p_b: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(next_i).origin
				if p_b.distance_squared_to(p_a) > 0.000001:
					v_bone_char = (p_b - p_a).normalized()
			var curl_axis_char: Vector3 = v_bone_char.cross(v_palm_char)
			if curl_axis_char.length_squared() < 0.0001:
				curl_axis_char = v_across_char * (1.0 if is_left else -1.0)
			else:
				curl_axis_char = curl_axis_char.normalized()

			var b_rest_inv: Basis = _get_bone_rest_basis_in_char(bi).inverse()
			var local_curl_axis: Vector3 = (b_rest_inv * curl_axis_char).normalized()
			var local_splay_axis: Vector3 = (b_rest_inv * v_palm_char).normalized()
			var s_sign: float = splay_signs[f_idx] * (1.0 if is_left else -1.0)

			target_finger_list.append({
				"bone_idx": bi,
				"rest_q": skeleton.get_bone_rest(bi).basis.get_rotation_quaternion().normalized(),
				"curl_axis": local_curl_axis,
				"splay_axis": local_splay_axis,
				"phalanx": phalanx,
				"finger_idx": f_idx,
				"relax_bias": relax_biases[f_idx],
				"splay_sign": s_sign,
			})

	# Pulgar (Thumb1, Thumb2, Thumb3): eje real hacia la palma + lado cubital (envuelve el puño por fuera)
	var target_thumb_list: Array[Dictionary] = _thumb_entries_l if is_left else _thumb_entries_r
	var p_palm_target: Vector3 = p_hand + v_mid_char * 0.075 + v_palm_char * 0.045 + v_across_char * 0.025
	if mid1_i >= 0 and pnk1_i >= 0:
		var p_m: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(mid1_i).origin
		var p_p: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(pnk1_i).origin
		p_palm_target = p_m.lerp(p_p, 0.35) + v_palm_char * 0.045

	var prev_thumb_dir: Vector3 = (v_mid_char * 0.65 - v_across_char * 0.75).normalized()
	if th1_i >= 0 and th2_i >= 0:
		var p_t1: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(th1_i).origin
		var p_t2: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(th2_i).origin
		if p_t2.distance_squared_to(p_t1) > 0.000001:
			prev_thumb_dir = (p_t2 - p_t1).normalized()

	for phalanx: int in range(1, 4):
		var bi: int = _find_bone_by_suffix(side_prefix + "Thumb" + str(phalanx))
		if bi < 0:
			continue
		var p_cur: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(bi).origin
		var next_i: int = _find_bone_by_suffix(side_prefix + "Thumb" + str(phalanx + 1))
		var v_th_dir: Vector3 = prev_thumb_dir
		if next_i >= 0:
			var p_nxt: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_rest(next_i).origin
			if p_nxt.distance_squared_to(p_cur) > 0.000001:
				v_th_dir = (p_nxt - p_cur).normalized()
				prev_thumb_dir = v_th_dir

		var v_inward: Vector3 = (p_palm_target - p_cur).normalized() if phalanx == 1 else (v_palm_char * 0.70 + v_across_char * 0.70).normalized()
		var t_axis_char: Vector3 = v_th_dir.cross(v_inward)
		if t_axis_char.length_squared() < 0.0001:
			t_axis_char = v_mid_char * (1.0 if is_left else -1.0)
		else:
			t_axis_char = t_axis_char.normalized()

		var local_t_axis: Vector3 = (_get_bone_rest_basis_in_char(bi).inverse() * t_axis_char).normalized()
		target_thumb_list.append({
			"bone_idx": bi,
			"rest_q": skeleton.get_bone_rest(bi).basis.get_rotation_quaternion().normalized(),
			"curl_axis": local_t_axis,
			"phalanx": phalanx,
		})


func _attach_combat_sockets() -> void:
	if skeleton == null:
		return

	_create_bone_socket("LeftHand", &"hand_l", Vector3.ZERO)
	var hand_r_attach: BoneAttachment3D = _create_bone_socket("RightHand", &"hand_r", Vector3.ZERO)
	_create_bone_socket("LeftFoot", &"foot_l", Vector3.ZERO)
	_create_bone_socket("RightFoot", &"foot_r", Vector3.ZERO)

	if hand_r_attach != null:
		var wep_sock: Marker3D = Marker3D.new()
		wep_sock.name = "weapon_socket"
		# Compensar escala 0.01 típica de Armature Mixamo y alinear el mango exactamente en el hueco de la palma
		var skel_scale: float = _compute_local_transform_to_ancestor(skeleton, _visual_root).basis.get_scale().x
		var inv_scale: float = 1.0 / maxf(0.001, skel_scale)
		if _rhand_grip_ready:
			wep_sock.position = _rhand_grip_local_xform.origin
			wep_sock.basis = _rhand_grip_local_xform.basis.orthonormalized() * Basis.from_scale(Vector3.ONE * inv_scale)
		else:
			wep_sock.scale = Vector3.ONE * inv_scale
		hand_r_attach.add_child(wep_sock)

		# Visual del tubo/arma: empuñado dentro de la palma (0.0 = centro de agarre, +Y sale por índice/pulgar)
		var wep_root: Node3D = Node3D.new()
		wep_root.name = "WeaponVisual"
		wep_root.visible = false
		wep_sock.add_child(wep_root)

		var pipe: MeshInstance3D = MeshInstance3D.new()
		pipe.name = "PipeShaft"
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.021
		cyl.bottom_radius = 0.021
		cyl.height = 0.76
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.28, 0.30, 0.33, 1.0)
		mat.metallic = 0.85
		mat.roughness = 0.28
		cyl.material = mat
		pipe.mesh = cyl
		# Pomo sobresale 14cm tras el meñique; 62cm sobresalen hacia adelante por índice/pulgar
		pipe.position = Vector3(0.0, 0.24, 0.0)
		wep_root.add_child(pipe)

		var grip: MeshInstance3D = MeshInstance3D.new()
		grip.name = "GripTape"
		var g_cyl: CylinderMesh = CylinderMesh.new()
		g_cyl.top_radius = 0.024
		g_cyl.bottom_radius = 0.024
		g_cyl.height = 0.14
		var g_mat: StandardMaterial3D = StandardMaterial3D.new()
		g_mat.albedo_color = Color(0.10, 0.10, 0.11, 1.0)
		g_mat.roughness = 0.88
		g_cyl.material = g_mat
		grip.mesh = g_cyl
		grip.position = Vector3.ZERO
		wep_root.add_child(grip)

		var collar: MeshInstance3D = MeshInstance3D.new()
		collar.name = "TipCollar"
		var c_cyl: CylinderMesh = CylinderMesh.new()
		c_cyl.top_radius = 0.026
		c_cyl.bottom_radius = 0.026
		c_cyl.height = 0.045
		c_cyl.material = mat
		collar.mesh = c_cyl
		collar.position = Vector3(0.0, 0.60, 0.0)
		wep_root.add_child(collar)

		weapon_visual = wep_root


func _create_bone_socket(bone_suffix: String, marker_name: StringName, local_offset: Vector3) -> BoneAttachment3D:
	var b_idx: int = _find_bone_by_suffix(bone_suffix)
	if b_idx < 0:
		return null
	var attach: BoneAttachment3D = BoneAttachment3D.new()
	attach.name = "Attach_" + String(marker_name)
	attach.bone_name = skeleton.get_bone_name(b_idx)
	skeleton.add_child(attach)

	var marker: Marker3D = Marker3D.new()
	marker.name = String(marker_name)
	marker.position = local_offset
	attach.add_child(marker)
	return attach


## Adjunta Hurtboxes 3D físicos (`Area3D` en Capa 64) directamente sobre los huesos del modelo 3D real (`david.glb` / `models/enemies/*.glb`).
## Cada parte (cabeza, torso, espalda, brazos y piernas) se mueve 1:1 con el esqueleto animado para detección de impacto real.
func _attach_bone_hurtboxes() -> void:
	hurtbox_areas.clear()
	if skeleton == null or _visual_root == null:
		return
	var owner_fighter: Node = _visual_root.get_parent()
	if owner_fighter == null:
		return

	var skel_scale: float = _compute_local_transform_to_ancestor(skeleton, _visual_root).basis.get_scale().x
	var inv_scale: float = 1.0 / maxf(0.001, skel_scale)

	# Definición anatómica completa sobre los huesos reales del esqueleto Mixamo
	var specs: Array[Dictionary] = [
		{"bone": "Head", "child": "HeadTop_End", "part": CombatEnums.BodyPart.HEAD, "radius": 0.165, "height": 0.0, "mid_t": 0.42},
		{"bone": "Spine2", "child": "Neck", "part": CombatEnums.BodyPart.TORSO, "radius": 0.225, "height": 0.46, "mid_t": 0.35},
		{"bone": "Spine", "child": "Spine2", "part": CombatEnums.BodyPart.TORSO, "radius": 0.205, "height": 0.40, "mid_t": 0.40},
		{"bone": "LeftArm", "child": "LeftForeArm", "part": CombatEnums.BodyPart.LEFT_ARM, "radius": 0.095, "height": 0.0, "mid_t": 0.50},
		{"bone": "LeftForeArm", "child": "LeftHand", "part": CombatEnums.BodyPart.LEFT_ARM, "radius": 0.095, "height": 0.0, "mid_t": 0.55},
		{"bone": "RightArm", "child": "RightForeArm", "part": CombatEnums.BodyPart.RIGHT_ARM, "radius": 0.095, "height": 0.0, "mid_t": 0.50},
		{"bone": "RightForeArm", "child": "RightHand", "part": CombatEnums.BodyPart.RIGHT_ARM, "radius": 0.095, "height": 0.0, "mid_t": 0.55},
		{"bone": "LeftUpLeg", "child": "LeftLeg", "part": CombatEnums.BodyPart.LEGS, "radius": 0.145, "height": 0.0, "mid_t": 0.50},
		{"bone": "LeftLeg", "child": "LeftFoot", "part": CombatEnums.BodyPart.LEGS, "radius": 0.130, "height": 0.0, "mid_t": 0.50},
		{"bone": "RightUpLeg", "child": "RightLeg", "part": CombatEnums.BodyPart.LEGS, "radius": 0.145, "height": 0.0, "mid_t": 0.50},
		{"bone": "RightLeg", "child": "RightFoot", "part": CombatEnums.BodyPart.LEGS, "radius": 0.130, "height": 0.0, "mid_t": 0.50},
	]

	for spec: Dictionary in specs:
		var bone_suffix: String = str(spec["bone"])
		var b_idx: int = _find_bone_by_suffix(bone_suffix)
		if b_idx < 0:
			continue

		var attach: BoneAttachment3D = BoneAttachment3D.new()
		attach.name = "HurtboxAttach_" + bone_suffix
		attach.bone_name = skeleton.get_bone_name(b_idx)
		skeleton.add_child(attach)

		# Calcular centro real del segmento hacia el hueso hijo en espacio local del hueso
		var local_offset_skel: Vector3 = Vector3.ZERO
		var child_suffix: String = str(spec["child"])
		var c_idx: int = _find_bone_by_suffix(child_suffix)
		if c_idx >= 0:
			var b_rest: Transform3D = skeleton.get_bone_global_rest(b_idx)
			var c_rest: Transform3D = skeleton.get_bone_global_rest(c_idx)
			var child_in_bone: Vector3 = b_rest.affine_inverse() * c_rest.origin
			local_offset_skel = child_in_bone * float(spec["mid_t"])
		elif bone_suffix == "Head":
			local_offset_skel = Vector3(0.0, 0.09 * skel_scale, 0.0)

		var area: Area3D = Area3D.new()
		area.name = "Hurtbox_" + bone_suffix
		area.position = local_offset_skel
		area.scale = Vector3.ONE * inv_scale
		area.collision_layer = HURTBOX_COLLISION_LAYER
		area.collision_mask = 0
		area.monitoring = false
		area.monitorable = true
		area.set_meta(&"hurtbox_owner", owner_fighter)
		area.set_meta(&"body_part", spec["part"])
		area.set_meta(&"bone_suffix", bone_suffix)
		attach.add_child(area)

		var col: CollisionShape3D = CollisionShape3D.new()
		var rad: float = float(spec["radius"])
		var h_val: float = float(spec["height"])
		if h_val > 0.01:
			var cap: CapsuleShape3D = CapsuleShape3D.new()
			cap.radius = rad
			cap.height = h_val
			col.shape = cap
		else:
			var sph: SphereShape3D = SphereShape3D.new()
			sph.radius = rad
			col.shape = sph
		area.add_child(col)
		hurtbox_areas.append(area)


## Centro real (mundo) y radio del volumen golpeable montado en un hueso.
func get_hurtbox_sphere(bone_suffix: String) -> Dictionary:
	for area: Area3D in hurtbox_areas:
		if is_instance_valid(area) and String(area.get_meta(&"bone_suffix", "")) == bone_suffix:
			var shape: Shape3D = (area.get_child(0) as CollisionShape3D).shape
			var radius: float = (shape as CapsuleShape3D).radius if shape is CapsuleShape3D else (shape as SphereShape3D).radius
			return {"center": area.global_position, "radius": radius}
	return {}


func get_bone_world_position(bone_suffix: String) -> Vector3:
	if skeleton == null:
		return global_position + Vector3(0.0, 1.35, 0.0)
	var b_idx: int = _find_bone_by_suffix(bone_suffix)
	if b_idx < 0:
		return global_position + Vector3(0.0, 1.35, 0.0)
	return skeleton.global_transform * skeleton.get_bone_global_pose(b_idx).origin


func _get_bone_rest_basis_in_char(bone_idx: int) -> Basis:
	var rest_global_skel: Transform3D = skeleton.get_bone_global_rest(bone_idx)
	return (_skel_to_visual_basis_ortho * rest_global_skel.basis).orthonormalized()


func _compute_local_transform_to_ancestor(node: Node3D, ancestor: Node3D) -> Transform3D:
	var acc: Transform3D = Transform3D.IDENTITY
	var cur: Node = node
	while cur != null and cur != ancestor:
		if cur is Node3D:
			acc = (cur as Node3D).transform * acc
		cur = cur.get_parent()
	return acc


func _normalize_bone_name(raw_name: String) -> String:
	var s: String = raw_name.strip_edges()
	for sep: String in [":", "/", "."]:
		if s.contains(sep):
			s = s.get_slice(sep, s.get_slice_count(sep) - 1)
	var low: String = s.to_lower()
	# Godot 4 convierte "mixamorig10:Hips" -> "mixamorig10_Hips" y "mixamorig:Hips" -> "mixamorig_Hips"
	if low.begins_with("mixamorig"):
		var idx: int = 9
		while idx < low.length() and low[idx] >= "0" and low[idx] <= "9":
			idx += 1
		while idx < low.length() and (low[idx] == "_" or low[idx] == ":" or low[idx] == "-" or low[idx] == " "):
			idx += 1
		low = low.substr(idx)
	return low


func _rebuild_bone_index_cache() -> void:
	_bone_index_cache.clear()
	if skeleton == null:
		return
	for i: int in range(skeleton.get_bone_count()):
		var clean: String = _normalize_bone_name(skeleton.get_bone_name(i))
		if not _bone_index_cache.has(clean):
			_bone_index_cache[clean] = i


func _find_bone_by_suffix(suffix: String) -> int:
	if skeleton == null:
		return -1
	var lower_target: String = suffix.to_lower()
	if _bone_index_cache.has(lower_target):
		return int(_bone_index_cache[lower_target])
	for i: int in range(skeleton.get_bone_count()):
		var clean: String = _normalize_bone_name(skeleton.get_bone_name(i))
		if clean == lower_target:
			_bone_index_cache[lower_target] = i
			return i
	return -1


func _find_skeleton(root_node: Node) -> Skeleton3D:
	if root_node is Skeleton3D:
		return root_node as Skeleton3D
	for child: Node in root_node.get_children():
		var found: Skeleton3D = _find_skeleton(child)
		if found != null:
			return found
	return null


func _disable_embedded_animation_players(root_node: Node) -> void:
	if root_node is AnimationPlayer:
		var ap: AnimationPlayer = root_node as AnimationPlayer
		ap.stop()
		ap.active = false
	for child: Node in root_node.get_children():
		_disable_embedded_animation_players(child)


func _configure_character_meshes_and_materials(root_node: Node) -> void:
	if root_node is MeshInstance3D:
		var mi: MeshInstance3D = root_node as MeshInstance3D
		var lower_name: String = mi.name.to_lower()
		var is_hair: bool = lower_name.contains("hair")
		var is_eyelash: bool = lower_name.contains("eyelash") or lower_name.contains("lash")

		# Evitar frustum/occlusion culling y colapso por LOD en mallas skinned pequeñas (p.ej. Ch28_Hair de 16cm)
		# cuando el personaje camina, se agacha o atraviesa luces dinámicas.
		mi.extra_cull_margin = 2.0
		mi.ignore_occlusion_culling = true
		if is_hair or is_eyelash:
			mi.lod_bias = 128.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if _is_low_perf and not _is_player_owner:
				# En Web/Rendimiento usar LODs automáticos más ligeros en enemigos para reducir triángulos skinned
				mi.lod_bias = 0.55

		if mi.mesh != null:
			var model_key: String = model_scene.resource_path if model_scene != null else "model"
			var is_indoor_stage: bool = _detect_indoor_stage()
			for surf_i: int in range(mi.mesh.get_surface_count()):
				var base_mat: Material = mi.get_active_material(surf_i)
				if base_mat is StandardMaterial3D:
					var cache_key: String = "%s|%s|%d|%d|%d|%d" % [
						model_key,
						mi.name,
						surf_i,
						1 if apply_wet_rain_sheen else 0,
						1 if _is_low_perf else 0,
						1 if is_indoor_stage else 0,
					]
					var mat_cache: Dictionary = SettingsManager.runtime_material_cache if SettingsManager != null else {}
					var cached_mat: StandardMaterial3D = mat_cache.get(cache_key, null) as StandardMaterial3D
					if cached_mat != null:
						mi.set_surface_override_material(surf_i, cached_mat)
						var c_name_low: String = cached_mat.resource_name.to_lower()
						if not is_hair and not is_eyelash and not c_name_low.contains("hair") and not c_name_low.contains("lash"):
							_wound_target_surfaces.append({"mesh": mi, "surf": surf_i})
						continue

					var dup: StandardMaterial3D = (base_mat as StandardMaterial3D).duplicate() as StandardMaterial3D
					var mat_name_low: String = dup.resource_name.to_lower()
					var surf_is_hair: bool = is_hair or mat_name_low.contains("hair")
					var surf_is_lash: bool = is_eyelash or mat_name_low.contains("eyelash") or mat_name_low.contains("lash")

					if surf_is_hair:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						dup.alpha_scissor_threshold = 0.16
						dup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						dup.cull_mode = BaseMaterial3D.CULL_DISABLED
						dup.clearcoat_enabled = false
						dup.metallic = 0.0
						dup.roughness = clampf(maxf(dup.roughness, 0.72), 0.72, 0.88)
					elif surf_is_lash:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						dup.alpha_scissor_threshold = 0.28
						dup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						dup.cull_mode = BaseMaterial3D.CULL_DISABLED
						dup.clearcoat_enabled = false
					else:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
						dup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						if apply_wet_rain_sheen and not is_indoor_stage:
							# Exterior lluvioso (Callejón / Muelle): brillo húmedo realista de cuero/tela mojada (nunca plástico)
							dup.roughness = clampf(dup.roughness * 0.86, 0.44, 0.82)
							dup.metallic_specular = 0.44
							if not _is_low_perf:
								dup.clearcoat_enabled = true
								dup.clearcoat = 0.14
								dup.clearcoat_roughness = 0.42
							else:
								dup.clearcoat_enabled = false
						else:
							# Interior (Pasillos Stage 2) o ropa seca: acabado mate/cuero satinado cinematográfico
							dup.roughness = clampf(maxf(dup.roughness, 0.56), 0.56, 0.88)
							dup.metallic_specular = 0.34
							dup.clearcoat_enabled = false
					if SettingsManager != null:
						SettingsManager.runtime_material_cache[cache_key] = dup
					mi.set_surface_override_material(surf_i, dup)
					if not surf_is_hair and not surf_is_lash:
						_wound_target_surfaces.append({"mesh": mi, "surf": surf_i})
	for child: Node in root_node.get_children():
		_configure_character_meshes_and_materials(child)


func _detect_indoor_stage() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return false
	return tree.current_scene.find_child("HallwayAtmosphereBuilder", true, false) != null


## Solo llueve en el callejón, el muelle y el menú: en el resto la ropa está seca.
func _detect_rain_stage() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	for n: String in ["AlleyAtmosphereBuilder", "DocksAtmosphereBuilder", "MainMenuAlleyBackdrop3D"]:
		if tree.root.find_child(n, true, false) != null:
			return true
	return false


func _build_contact_shadow() -> void:
	if _contact_shadow_mesh != null:
		return
	var sh: Shader = load("res://shaders/contact_shadow.gdshader") as Shader
	if sh == null:
		return
	_contact_shadow_mat = ShaderMaterial.new()
	_contact_shadow_mat.shader = sh
	_contact_shadow_mat.render_priority = -1
	_contact_shadow_mat.set_shader_parameter(&"opacity", 0.52)

	var pm: PlaneMesh = PlaneMesh.new()
	pm.size = Vector2(1.05, 1.05)
	pm.material = _contact_shadow_mat

	_contact_shadow_mesh = MeshInstance3D.new()
	_contact_shadow_mesh.name = "GroundContactShadow"
	_contact_shadow_mesh.mesh = pm
	_contact_shadow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contact_shadow_mesh.top_level = true
	add_child(_contact_shadow_mesh)
	_update_contact_shadow()


func _update_contact_shadow() -> void:
	if _contact_shadow_mesh == null or _contact_shadow_mat == null or _owner_fighter == null or not is_instance_valid(_owner_fighter):
		return
	var base_y: float = _owner_fighter.global_position.y
	if _ragdoll_active and _ragdoll_hips_body != null and is_instance_valid(_ragdoll_hips_body):
		var hips_p: Vector3 = _ragdoll_hips_body.global_position
		var chest_b: RigidBody3D = _ragdoll_body_by_suffix.get("Spine2", null) as RigidBody3D
		var center_p: Vector3 = hips_p
		var yaw: float = 0.0
		if chest_b != null and is_instance_valid(chest_b):
			var cp: Vector3 = chest_b.global_position
			center_p = hips_p.lerp(cp, 0.45)
			var flat_d: Vector3 = Vector3(cp.x - hips_p.x, 0.0, cp.z - hips_p.z)
			if flat_d.length_squared() > 0.002:
				yaw = atan2(flat_d.x, flat_d.z)
		var ground_y: float = minf(base_y, center_p.y - 0.14)
		var height_above: float = maxf(0.0, center_p.y - ground_y)
		var op: float = clampf(0.56 - height_above * 0.42, 0.12, 0.56)
		_contact_shadow_mesh.global_position = Vector3(center_p.x, ground_y + 0.016, center_p.z)
		_contact_shadow_mesh.rotation = Vector3(0.0, yaw, 0.0)
		_contact_shadow_mesh.scale = Vector3(1.15, 1.0, 1.65)
		_contact_shadow_mat.set_shader_parameter(&"opacity", op)
		return

	var cx: float = _owner_fighter.global_position.x
	var cz: float = _owner_fighter.global_position.z
	var air_h: float = 0.0
	if skeleton != null and _foot_bone_l >= 0 and _foot_bone_r >= 0:
		var fl_w: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(_foot_bone_l).origin
		var fr_w: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(_foot_bone_r).origin
		cx = (fl_w.x + fr_w.x) * 0.5
		cz = (fl_w.z + fr_w.z) * 0.5
	if _stickman != null and _stickman.pelvis != null:
		var world_pelvis: Vector3 = _stickman.pelvis.global_position
		air_h = maxf(0.0, (world_pelvis.y - base_y) - 0.96)
	var is_air: bool = _stickman != null and (_stickman.is_parkour_airborne() or _stickman.is_airborne_free())
	var height_fade: float = clampf(1.0 - air_h * 0.85, 0.16, 1.0) * (0.62 if is_air else 1.0)
	var scale_spread: float = 0.94 + air_h * 0.45
	_contact_shadow_mesh.global_position = Vector3(cx, base_y + 0.012, cz)
	_contact_shadow_mesh.rotation = Vector3.ZERO
	_contact_shadow_mesh.scale = Vector3(scale_spread, 1.0, scale_spread)
	_contact_shadow_mat.set_shader_parameter(&"opacity", 0.64 * height_fade)


## Registra un impacto limpio (moretón en piel o tela empapada de sangre en mangas/torso/pantalón)
## anclado en coordenadas inmutables de pose de reposo del hueso real impactado (cero deslizamiento o lag).
func record_wound_impact(part: CombatEnums.BodyPart, world_impact_pos: Vector3, severity: float = 0.65) -> void:
	if skeleton == null or _wound_target_surfaces.is_empty():
		return
	_ensure_wound_overlay_attached()
	if _wound_shader_mats.is_empty():
		return

	var sev: float = clampf(severity, 0.30, 1.0)
	var candidate_bones: Array[String] = []
	match part:
		CombatEnums.BodyPart.HEAD:
			candidate_bones = ["Head", "Neck"]
			_wound_zone_head = clampf(_wound_zone_head + sev * 0.44, 0.0, 1.0)
		CombatEnums.BodyPart.LEFT_ARM:
			candidate_bones = ["LeftForeArm", "LeftArm"]
			_wound_zone_larm = clampf(_wound_zone_larm + sev * 0.46, 0.0, 1.0)
		CombatEnums.BodyPart.RIGHT_ARM:
			candidate_bones = ["RightForeArm", "RightArm"]
			_wound_zone_rarm = clampf(_wound_zone_rarm + sev * 0.46, 0.0, 1.0)
		CombatEnums.BodyPart.LEGS:
			candidate_bones = ["LeftUpLeg", "RightUpLeg", "LeftLeg", "RightLeg"]
			_wound_zone_legs = clampf(_wound_zone_legs + sev * 0.42, 0.0, 1.0)
		_:
			candidate_bones = ["Spine2", "Spine1", "Spine"]
			_wound_zone_torso = clampf(_wound_zone_torso + sev * 0.42, 0.0, 1.0)

	var bi: int = _pick_closest_bone(candidate_bones, world_impact_pos)
	if bi < 0:
		bi = _find_bone_by_suffix("Spine2")
	if bi < 0:
		return

	var bone_world_xf: Transform3D = skeleton.global_transform * skeleton.get_bone_global_pose(bi)
	var bone_center: Vector3 = bone_world_xf.origin
	var use_pos: Vector3 = world_impact_pos
	if use_pos.length_squared() < 0.001 or use_pos.distance_to(bone_center) > 0.36:
		var dir_off: Vector3 = (world_impact_pos - bone_center) if world_impact_pos.length_squared() > 0.001 else Vector3(randf_range(-0.07, 0.07), randf_range(-0.05, 0.06), 0.10)
		var max_r: float = 0.095 if part == CombatEnums.BodyPart.HEAD else 0.18
		if dir_off.length() > max_r:
			dir_off = dir_off.normalized() * max_r
		use_pos = bone_center + dir_off

	var ibm_inv: Transform3D = _get_bone_ibm_inverse(bi)
	var local_in_bone: Vector3 = bone_world_xf.affine_inverse() * use_pos
	var rest_hit: Vector3 = ibm_inv * local_in_bone

	var entry: Dictionary = {
		"rest_pos": rest_hit,
		"severity": sev,
	}
	if _wound_marks.size() < 8:
		_wound_marks.append(entry)
	else:
		_wound_marks[_wound_mark_cursor % 8] = entry
		_wound_mark_cursor = (_wound_mark_cursor + 1) % 8
	_push_wound_uniforms()


## Sincroniza el nivel de desgaste/empapado general de una parte corporal según su integridad real.
func set_body_part_wound_ratio(part: CombatEnums.BodyPart, damage_ratio: float) -> void:
	var dmg: float = clampf(damage_ratio, 0.0, 1.0)
	if dmg < 0.10 and not _wound_overlay_attached:
		return
	if dmg >= 0.10:
		_ensure_wound_overlay_attached()
	match part:
		CombatEnums.BodyPart.HEAD:
			_wound_zone_head = maxf(_wound_zone_head, dmg)
		CombatEnums.BodyPart.TORSO, CombatEnums.BodyPart.BACK:
			_wound_zone_torso = maxf(_wound_zone_torso, dmg)
		CombatEnums.BodyPart.LEFT_ARM:
			_wound_zone_larm = maxf(_wound_zone_larm, dmg)
		CombatEnums.BodyPart.RIGHT_ARM:
			_wound_zone_rarm = maxf(_wound_zone_rarm, dmg)
		CombatEnums.BodyPart.LEGS:
			_wound_zone_legs = maxf(_wound_zone_legs, dmg)
	if _wound_overlay_attached:
		_push_wound_uniforms()


## Ensangrenta progresivamente los nudillos y empapa los puños de las mangas largas tras golpes a puño limpio.
func record_knuckle_blood(is_right_hand: bool, amount: float = 0.24) -> void:
	if skeleton == null or _wound_target_surfaces.is_empty():
		return
	_ensure_wound_overlay_attached()
	if is_right_hand:
		_wound_knuckle_r = clampf(_wound_knuckle_r + amount, 0.0, 1.0)
	else:
		_wound_knuckle_l = clampf(_wound_knuckle_l + amount, 0.0, 1.0)
	_push_wound_uniforms()


func _pick_closest_bone(suffixes: Array[String], world_pos: Vector3) -> int:
	var best_bi: int = -1
	var best_d2: float = 1e18
	var skel_xf: Transform3D = skeleton.global_transform
	for suf: String in suffixes:
		var bi: int = _find_bone_by_suffix(suf)
		if bi < 0:
			continue
		if world_pos.length_squared() < 0.001:
			return bi
		var wp: Vector3 = (skel_xf * skeleton.get_bone_global_pose(bi)).origin
		var d2: float = wp.distance_squared_to(world_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_bi = bi
	return best_bi


func _get_bone_ibm_inverse(bone_idx: int) -> Transform3D:
	if _wound_bone_ibm_inv.has(bone_idx):
		return _wound_bone_ibm_inv[bone_idx] as Transform3D
	if skeleton == null:
		return Transform3D.IDENTITY
	var bname: String = skeleton.get_bone_name(bone_idx)
	for skin_ref: Skin in _wound_skins:
		for si: int in range(skin_ref.get_bind_count()):
			if skin_ref.get_bind_name(si) == bname or skin_ref.get_bind_bone(si) == bone_idx:
				var inv_ibm: Transform3D = skin_ref.get_bind_pose(si).affine_inverse()
				_wound_bone_ibm_inv[bone_idx] = inv_ibm
				return inv_ibm
	return Transform3D.IDENTITY


func _ensure_wound_overlay_attached() -> void:
	if _wound_overlay_attached:
		return
	_wound_overlay_attached = true
	var sh: Shader = load("res://shaders/character_pbr_wounds.gdshader") as Shader
	if sh == null or _wound_target_surfaces.is_empty():
		return

	# 1. Reunir las pieles del modelo y calcular/recuperar la caja de pose de reposo del modelo (cacheada por modelo)
	var model_key: String = model_scene.resource_path if model_scene != null else "model"
	var cache: Dictionary = SettingsManager.runtime_material_cache if SettingsManager != null else {}
	var bounds_key: String = "restbounds|%s" % model_key

	for surf_entry: Dictionary in _wound_target_surfaces:
		var mi_ref: MeshInstance3D = surf_entry.get("mesh", null) as MeshInstance3D
		if mi_ref != null and is_instance_valid(mi_ref) and mi_ref.skin != null and not _wound_skins.has(mi_ref.skin):
			_wound_skins.append(mi_ref.skin)

	if cache.has(bounds_key):
		var b_arr: Array = cache[bounds_key] as Array
		_wound_rest_bounds_min = b_arr[0] as Vector3
		_wound_rest_bounds_size = b_arr[1] as Vector3
	else:
		var mn: Vector3 = Vector3(1e9, 1e9, 1e9)
		var mx: Vector3 = Vector3(-1e9, -1e9, -1e9)
		var found_v: bool = false
		for surf_entry: Dictionary in _wound_target_surfaces:
			var mi_b: MeshInstance3D = surf_entry.get("mesh", null) as MeshInstance3D
			var surf_b: int = int(surf_entry.get("surf", 0))
			if mi_b == null or not is_instance_valid(mi_b) or mi_b.mesh == null:
				continue
			var arr_b: Array = mi_b.mesh.surface_get_arrays(surf_b)
			if arr_b.size() > Mesh.ARRAY_VERTEX and arr_b[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				var verts_b: PackedVector3Array = arr_b[Mesh.ARRAY_VERTEX] as PackedVector3Array
				for v: Vector3 in verts_b:
					mn = mn.min(v)
					mx = mx.max(v)
					found_v = true
		if found_v:
			_wound_rest_bounds_min = mn - Vector3(0.02, 0.02, 0.02)
			var sz: Vector3 = (mx - mn) + Vector3(0.04, 0.04, 0.04)
			_wound_rest_bounds_size = Vector3(maxf(sz.x, 0.1), maxf(sz.y, 0.1), maxf(sz.z, 0.1))
			if SettingsManager != null:
				SettingsManager.runtime_material_cache[bounds_key] = [_wound_rest_bounds_min, _wound_rest_bounds_size]

	# 2. Calcular centros exactos en pose de reposo para cada zona corporal (una sola vez, cero actualizaciones por frame)
	for suf: String in ["Head", "Spine2", "LeftForeArm", "RightForeArm", "LeftHand", "RightHand", "Hips"]:
		var bi: int = _find_bone_by_suffix(suf)
		if bi >= 0:
			_wound_rest_centers[suf] = _get_bone_ibm_inverse(bi).origin

	# 3. Hornear coordenadas inmutables de pose de reposo + máscara piel/ropa en COLOR (cacheado por modelo+malla)
	var processed_meshes: Dictionary = {}
	var rain_w: float = 1.0 if (apply_wet_rain_sheen and _detect_rain_stage()) else 0.0
	var shader_by_source_mat: Dictionary = {}
	_wound_shader_mats.clear()

	for surf_entry: Dictionary in _wound_target_surfaces:
		var mi: MeshInstance3D = surf_entry.get("mesh", null) as MeshInstance3D
		var surf_i: int = int(surf_entry.get("surf", 0))
		if mi == null or not is_instance_valid(mi) or mi.mesh == null:
			continue

		if not processed_meshes.has(mi):
			processed_meshes[mi] = true
			var baked_mesh: Mesh = _get_or_bake_rest_pose_mesh(mi, model_key)
			if baked_mesh != null:
				mi.mesh = baked_mesh

		var cur_m: Material = mi.get_active_material(surf_i)
		if cur_m is StandardMaterial3D:
			var std_m: StandardMaterial3D = cur_m as StandardMaterial3D
			var mat_id: int = std_m.get_instance_id()
			var sm: ShaderMaterial = shader_by_source_mat.get(mat_id, null) as ShaderMaterial
			if sm == null:
				sm = _create_unified_wound_shader_mat(sh, std_m, rain_w)
				_apply_surface_kind(sm, std_m, String(mi.name).to_lower())
				_rim_mats.append(sm)
				shader_by_source_mat[mat_id] = sm
				_wound_shader_mats.append(sm)
			mi.set_surface_override_material(surf_i, sm)


func _get_or_bake_rest_pose_mesh(mi: MeshInstance3D, model_key: String) -> Mesh:
	if mi == null or not (mi.mesh is ArrayMesh):
		return mi.mesh
	var mesh_key: String = "restmesh|%s|%s" % [model_key, mi.name]
	if SettingsManager != null and SettingsManager.runtime_material_cache.has(mesh_key):
		var cached_m: Mesh = SettingsManager.runtime_material_cache[mesh_key] as Mesh
		if cached_m != null:
			return cached_m

	var src_am: ArrayMesh = mi.mesh as ArrayMesh
	var baked: ArrayMesh = ArrayMesh.new()
	var ln: String = mi.name.to_lower()
	var mesh_cloth_mode: int = 0 # 0 = auto por vértice (malla única), 1 = ropa 100%, 2 = piel 100%, 3 = calzado
	if ln.contains("hoody") or ln.contains("hoodie") or ln.contains("shirt") or ln.contains("jacket") or ln.contains("coat") or ln.contains("sweater") or ln.contains("sleeve") or ln.contains("pants") or ln.contains("trouser") or ln.contains("jeans") or ln.contains("cloth") or ln.contains("vest") or ln.contains("suit") or ln.contains("top"):
		mesh_cloth_mode = 1
	elif ln.contains("sneaker") or ln.contains("shoe") or ln.contains("boot"):
		mesh_cloth_mode = 3
	elif ln.contains("body") or ln.contains("skin") or ln.contains("head") or ln.contains("face"):
		mesh_cloth_mode = 2

	var b_min: Vector3 = _wound_rest_bounds_min
	var b_sz: Vector3 = _wound_rest_bounds_size

	for s_i: int in range(src_am.get_surface_count()):
		var arrays: Array = src_am.surface_get_arrays(s_i)
		if arrays.size() <= Mesh.ARRAY_VERTEX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var colors: PackedColorArray = PackedColorArray()
		colors.resize(verts.size())
		for vi: int in range(verts.size()):
			var v: Vector3 = verts[vi]
			var nx: float = clampf((v.x - b_min.x) / b_sz.x, 0.0, 1.0)
			var ny: float = clampf((v.y - b_min.y) / b_sz.y, 0.0, 1.0)
			var nz: float = clampf((v.z - b_min.z) / b_sz.z, 0.0, 1.0)
			var cloth_a: float = 0.0
			if mesh_cloth_mode == 1:
				cloth_a = 1.0
			elif mesh_cloth_mode == 3:
				cloth_a = 0.85
			elif mesh_cloth_mode == 2:
				cloth_a = 0.0
			else:
				# Modelo de malla única (p.ej. ninja.glb con manga larga): torso, mangas y pantalón = tela; rostro/manos = piel
				cloth_a = 1.0 if (v.y < 1.48 and absf(v.x) < 0.65) else 0.15
			colors[vi] = Color(nx, ny, nz, cloth_a)
		arrays[Mesh.ARRAY_COLOR] = colors

		var orig_fmt: int = src_am.surface_get_format(s_i)
		var prim: Mesh.PrimitiveType = src_am.surface_get_primitive_type(s_i)
		var flags: int = orig_fmt & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		baked.add_surface_from_arrays(prim, arrays, [], _read_surface_lods(src_am, s_i), flags)
		var orig_mat: Material = src_am.surface_get_material(s_i)
		if orig_mat != null:
			baked.surface_set_material(s_i, orig_mat)

	if SettingsManager != null:
		SettingsManager.runtime_material_cache[mesh_key] = baked
	return baked


## Conserva los niveles de detalle del modelo importado al hornear la malla.
func _read_surface_lods(src: ArrayMesh, surf: int) -> Dictionary:
	var out: Dictionary = {}
	var data: Dictionary = RenderingServer.mesh_get_surface(src.get_rid(), surf)
	var wide: bool = int(data.get("vertex_count", 0)) > 65536
	for lod: Dictionary in data.get("lods", []):
		var bytes: PackedByteArray = lod["index_data"]
		var idx: PackedInt32Array = PackedInt32Array()
		if wide:
			idx = bytes.to_int32_array()
		else:
			idx.resize(bytes.size() / 2)
			for i: int in range(idx.size()):
				idx[i] = bytes.decode_u16(i * 2)
		out[float(lod["edge_length"])] = idx
	return out


## Piel, tela, cuero, metal u ojos según la pieza del modelo.
func _apply_surface_kind(sm: ShaderMaterial, src: StandardMaterial3D, mesh_name: String) -> void:
	var mat_name: String = src.resource_name.to_lower()
	var skin_mode: float = -1.0
	var cloth_r: Vector2 = Vector2(0.72, 0.95)
	var weave: float = 0.5
	if mat_name.contains("eye") or mesh_name.contains("eyes"):
		skin_mode = 0.0
		cloth_r = Vector2(0.22, 0.30)
		weave = 0.0
	elif mesh_name.contains("earring") or src.metallic > 0.5:
		skin_mode = 0.0
		cloth_r = Vector2(0.30, 0.42)
		weave = 0.0
	elif mat_name.contains("cuero") or mesh_name.contains("leather") or mesh_name.contains("belt"):
		skin_mode = 0.0
		cloth_r = Vector2(0.52, 0.74)
		weave = 0.0
	elif mesh_name.contains("sneaker") or mesh_name.contains("shoe") or mesh_name.contains("boot"):
		skin_mode = 0.0
		cloth_r = Vector2(0.55, 0.82)
		weave = 0.15
	elif mesh_name.contains("body") or mesh_name.contains("skin") or mesh_name.contains("head") or mesh_name.contains("face"):
		skin_mode = 1.0
	else:
		for part: String in ["hood", "shirt", "pants", "suit", "tie", "cap", "mask", "cloth", "vest", "jacket", "coat"]:
			if mesh_name.contains(part):
				skin_mode = 0.0
				break
	sm.set_shader_parameter(&"skin_mode", skin_mode)
	sm.set_shader_parameter(&"cloth_roughness", cloth_r)
	sm.set_shader_parameter(&"weave_strength", weave)


func _attach_hair_shader(root_node: Node) -> void:
	var sh: Shader = load("res://shaders/character_hair.gdshader") as Shader
	for mi: MeshInstance3D in root_node.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for surf_i: int in range(mi.mesh.get_surface_count()):
			var src: StandardMaterial3D = mi.get_active_material(surf_i) as StandardMaterial3D
			if src == null or mi.name.to_lower().contains("lash"):
				continue
			var mat_name: String = src.resource_name.to_lower()
			if mat_name.contains("lash") or not (mat_name.contains("hair") or mi.name.to_lower().contains("hair")):
				continue
			var sm: ShaderMaterial = ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter(&"albedo_color", src.albedo_color)
			sm.set_shader_parameter(&"albedo_tex", src.albedo_texture)
			if src.normal_enabled and src.normal_texture != null:
				sm.set_shader_parameter(&"normal_tex", src.normal_texture)
				sm.set_shader_parameter(&"normal_scale", src.normal_scale)
			sm.set_shader_parameter(&"base_roughness", src.roughness)
			sm.set_shader_parameter(&"cutoff", src.alpha_scissor_threshold)
			mi.set_surface_override_material(surf_i, sm)
			_rim_mats.append(sm)


## Tiñe el borde con las luces que de verdad alcanzan al personaje; cambia con suavidad al moverse entre ellas.
func _update_rim_light(delta: float) -> void:
	_rim_timer -= delta
	if _rim_timer > 0.0 or _rim_mats.is_empty() or not is_inside_tree():
		return
	_rim_timer = RIM_INTERVAL
	var now: int = Time.get_ticks_msec()
	if now - _stage_lights_ms > 6000:
		_stage_lights_ms = now
		_stage_lights.clear()
		for n: Node in get_tree().root.find_children("*", "Light3D", true, false):
			_stage_lights.append(n as Light3D)
	var at: Vector3 = _visual_root.global_position + Vector3.UP * 1.2
	var col: Vector3 = Vector3(0.30, 0.34, 0.40) * 0.01 # tono neutro si no hay ninguna luz
	var lit: float = 0.0
	var dir: Vector3 = Vector3.UP * 0.02
	for i: int in range(_stage_lights.size()):
		if not is_instance_valid(_stage_lights[i]):
			_stage_lights_ms = -100000
			continue
		var l: Light3D = _stage_lights[i]
		if not l.is_visible_in_tree() or l.light_energy <= 0.01:
			continue
		var to_light: Vector3 = l.global_basis.z
		var w: float = l.light_energy
		if not (l is DirectionalLight3D):
			var delta_p: Vector3 = l.global_position - at
			var dist: float = delta_p.length()
			var reach: float = (l as SpotLight3D).spot_range if l is SpotLight3D else (l as OmniLight3D).omni_range
			if dist < 0.05:
				continue
			to_light = delta_p / dist
			# Más allá de su alcance la luz ya no ilumina, pero su color sigue siendo el del ambiente
			var near: float = pow(maxf(1.0 - dist / reach, 0.0), 1.5)
			w *= near + 0.03 / (1.0 + pow(dist / reach, 4.0))
			if l is SpotLight3D and rad_to_deg(l.global_basis.z.angle_to(to_light)) > (l as SpotLight3D).spot_angle * 1.3:
				w *= 0.15 # fuera del cono solo llega el rebote
		var c: Color = l.light_color
		col += Vector3(c.r, c.g, c.b) * w
		dir += to_light * w
		lit += w * c.get_luminance()
	col /= maxf(maxf(col.x, col.y), maxf(col.z, 0.001))
	col = Vector3(pow(col.x, 1.5), pow(col.y, 1.5), pow(col.z, 1.5)).lerp(Vector3.ONE, 0.06)
	# Sostiene la silueta en penumbra; a plena luz casi desaparece y sin luz cerca se apaga, porque un borde no brilla solo
	var strength: float = lerpf(0.30, 0.15, smoothstep(0.8, 5.0, lit)) * lerpf(0.25, 1.0, smoothstep(0.1, 1.6, lit))
	var k: float = 1.0 if _rim_strength < 0.0 else 0.35
	_rim_strength = lerpf(maxf(_rim_strength, 0.0), strength, k)
	_rim_color = _rim_color.lerp(col, k)
	_rim_dir = _rim_dir.lerp(dir.normalized(), k)
	for sm: ShaderMaterial in _rim_mats:
		sm.set_shader_parameter(&"rim_color", _rim_color)
		sm.set_shader_parameter(&"rim_dir", _rim_dir)
		sm.set_shader_parameter(&"rim_strength", _rim_strength)


func _channel_to_mask(ch: BaseMaterial3D.TextureChannel) -> Vector4:
	match ch:
		BaseMaterial3D.TEXTURE_CHANNEL_RED:
			return Vector4(1.0, 0.0, 0.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN:
			return Vector4(0.0, 1.0, 0.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE:
			return Vector4(0.0, 0.0, 1.0, 0.0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA:
			return Vector4(0.0, 0.0, 0.0, 1.0)
		_:
			return Vector4(0.0, 1.0, 0.0, 0.0)


func _create_unified_wound_shader_mat(sh: Shader, src: StandardMaterial3D, rain_w: float) -> ShaderMaterial:
	var sm: ShaderMaterial = ShaderMaterial.new()
	sm.shader = sh
	sm.set_shader_parameter(&"albedo_color", src.albedo_color)
	sm.set_shader_parameter(&"use_albedo_tex", src.albedo_texture != null)
	if src.albedo_texture != null:
		sm.set_shader_parameter(&"albedo_tex", src.albedo_texture)
	sm.set_shader_parameter(&"use_normal_tex", src.normal_enabled and src.normal_texture != null)
	if src.normal_texture != null:
		sm.set_shader_parameter(&"normal_tex", src.normal_texture)
	sm.set_shader_parameter(&"normal_scale", src.normal_scale)
	sm.set_shader_parameter(&"use_roughness_tex", src.roughness_texture != null)
	if src.roughness_texture != null:
		sm.set_shader_parameter(&"roughness_tex", src.roughness_texture)
	sm.set_shader_parameter(&"roughness_channel_mask", _channel_to_mask(src.roughness_texture_channel))
	sm.set_shader_parameter(&"use_metallic_tex", src.metallic_texture != null)
	if src.metallic_texture != null:
		sm.set_shader_parameter(&"metallic_tex", src.metallic_texture)
	sm.set_shader_parameter(&"metallic_channel_mask", _channel_to_mask(src.metallic_texture_channel))
	sm.set_shader_parameter(&"base_roughness", src.roughness)
	sm.set_shader_parameter(&"base_metallic", src.metallic)
	sm.set_shader_parameter(&"base_specular", src.metallic_specular)
	sm.set_shader_parameter(&"rain_wetness", rain_w)
	sm.set_shader_parameter(&"rest_bounds_min", _wound_rest_bounds_min)
	sm.set_shader_parameter(&"rest_bounds_size", _wound_rest_bounds_size)
	return sm


func _push_wound_uniforms() -> void:
	if _wound_shader_mats.is_empty():
		return
	var hp: Vector3 = _wound_rest_centers.get("Head", Vector3(0.0, 1.54, 0.0)) as Vector3
	var tp: Vector3 = _wound_rest_centers.get("Spine2", Vector3(0.0, 1.31, 0.0)) as Vector3
	var lap: Vector3 = _wound_rest_centers.get("LeftForeArm", Vector3(0.45, 1.40, 0.0)) as Vector3
	var rap: Vector3 = _wound_rest_centers.get("RightForeArm", Vector3(-0.45, 1.40, 0.0)) as Vector3
	var lhp: Vector3 = _wound_rest_centers.get("LeftHand", Vector3(0.68, 1.41, 0.0)) as Vector3
	var rhp: Vector3 = _wound_rest_centers.get("RightHand", Vector3(-0.68, 1.41, 0.0)) as Vector3
	var legp: Vector3 = (_wound_rest_centers.get("Hips", Vector3(0.0, 0.94, 0.0)) as Vector3) - Vector3(0.0, 0.24, 0.0)

	for sm: ShaderMaterial in _wound_shader_mats:
		if sm == null:
			continue
		sm.set_shader_parameter(&"zone_head", Vector4(hp.x, hp.y, hp.z, _wound_zone_head))
		sm.set_shader_parameter(&"zone_torso", Vector4(tp.x, tp.y, tp.z, _wound_zone_torso))
		sm.set_shader_parameter(&"zone_larm", Vector4(lap.x, lap.y, lap.z, _wound_zone_larm))
		sm.set_shader_parameter(&"zone_rarm", Vector4(rap.x, rap.y, rap.z, _wound_zone_rarm))
		sm.set_shader_parameter(&"zone_lhand", Vector4(lhp.x, lhp.y, lhp.z, _wound_knuckle_l))
		sm.set_shader_parameter(&"zone_rhand", Vector4(rhp.x, rhp.y, rhp.z, _wound_knuckle_r))
		sm.set_shader_parameter(&"zone_legs", Vector4(legp.x, legp.y, legp.z, _wound_zone_legs))

		for i: int in range(8):
			var pname: StringName = StringName("mark_%d" % i)
			if i < _wound_marks.size():
				var m: Dictionary = _wound_marks[i]
				var rp: Vector3 = m["rest_pos"] as Vector3
				var sev: float = float(m["severity"])
				sm.set_shader_parameter(pname, Vector4(rp.x, rp.y, rp.z, sev))
			else:
				sm.set_shader_parameter(pname, Vector4.ZERO)
