class_name HumanoidSkeletonDriver
extends Node3D
## Adaptador universal de Skeleton3D humanoide (Mixamo / Blender GLB) conectado a nuestro rig físico procedural.
## - Detecta automáticamente huesos con cualquier prefijo (`mixamorig:`, `mixamorig10:`, sin prefijo).
## - Transfiere en cada frame las rotaciones físicas con resortes (boxeo, guardia 360°, brazos inerciales,
##   llaves en 3 fases, sprint, sigilo, stuns y caídas direccionales de Equilibrio) sin distorsionar la malla.
## - Cierra los puños automáticamente al entrar en guardia y adjunta sockets reales (`hand_l`, `hand_r`, `weapon_socket`, `foot_l`, `foot_r`).

@export var model_scene: PackedScene = null
@export var model_yaw_offset_deg: float = 180.0
@export var apply_wet_rain_sheen: bool = true
@export var hips_rest_height_ref: float = 0.92

var skeleton: Skeleton3D = null
var weapon_visual: Node3D = null
var hurtbox_areas: Array[Area3D] = []

const HURTBOX_COLLISION_LAYER: int = 64

var _visual_root: Node3D = null
var _stickman: ProceduralStickmanAnimator = null
var _model_holder: Node3D = null
var _initialized: bool = false
var _is_low_perf: bool = false
var _is_player_owner: bool = false
var _owner_combat: CombatComponent = null
var _dead_settle_timer: float = 0.0
var _lod_frame_counter: int = 0
var _bone_index_cache: Dictionary = {}

## Mapeo jerárquico padre -> hijo: cada entrada enlaza un hueso del Skeleton3D con un joint del rig procedural
var _bone_links: Array[Dictionary] = []
var _hips_bone_idx: int = -1
var _hips_rest_pose_pos: Vector3 = Vector3.ZERO
var _hips_parent_global_rest_char: Basis = Basis.IDENTITY
var _skel_to_visual_xform: Transform3D = Transform3D.IDENTITY
var _skel_to_visual_basis_ortho: Basis = Basis.IDENTITY
var _visual_to_skel_pos_basis: Basis = Basis.IDENTITY

## Solver de contacto exacto pies-suelo (evita pies flotando o hundidos en asfalto al agacharse/caminar/esprintar)
var _foot_bone_l: int = -1
var _foot_bone_r: int = -1
var _foot_rest_y_char: float = 0.10
var _toe_rest_y_char: float = 0.03
var _foot_rest_fwd_l: Vector3 = Vector3(0.0, 0.0, -1.0)
var _foot_rest_fwd_r: Vector3 = Vector3(0.0, 0.0, -1.0)
var _ground_offset_y: float = 0.0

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
			_is_player_owner = (owner_node is PlayerController) or owner_node.is_in_group(&"player")
			_owner_combat = owner_node.get_node_or_null("Components/CombatComponent") as CombatComponent

	# En el rig procedural, los brazos cuelgan hacia (0, -1, 0).
	# Rz(-90°) lleva (0,-1,0) a (-1,0,0) [Brazo Izq T-Pose] -> su inversa es Rz(+90°)
	# Rz(+90°) lleva (0,-1,0) a (+1,0,0) [Brazo Der T-Pose] -> su inversa es Rz(-90°)
	_tpose_left_arm_inv = Basis.from_euler(Vector3(0.0, 0.0, PI * 0.5))
	_tpose_right_arm_inv = Basis.from_euler(Vector3(0.0, 0.0, -PI * 0.5))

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


func set_weapon_visible(show_weapon: bool) -> void:
	if weapon_visual != null:
		weapon_visual.visible = show_weapon


func _process(delta: float) -> void:
	if skeleton == null or _stickman == null or _visual_root == null or _bone_links.is_empty():
		return

	# Congelar animación de cadáveres una vez asentados en el suelo (ahorra 100% CPU/skinning)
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
			var hips_alpha: float = 1.0 - exp(-24.0 * dt)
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

		# Mezcla suave progresiva para vértebras (Spine/Spine1) y clavículas (LeftShoulder/RightShoulder)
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
			if _stickman.is_parkour_airborne():
				slerp_rate = maxf(slerp_rate, 46.0)
			var alpha: float = 1.0 - exp(-slerp_rate * dt)
			applied_q = prev_q.slerp(target_q, alpha).normalized()
		_smoothed_bone_rot[bone_idx] = applied_q
		skeleton.set_bone_pose_rotation(bone_idx, applied_q)

	# 3. Articulación anatómica viva de dedos, pulgares y puntas de pie
	# En modo Rendimiento/Web solo se animan los 30 huesos de dedos en el protagonista (invisible en enemigos)
	_hand_anim_time += dt
	if not _is_low_perf or _is_player_owner:
		_update_finger_fists(dt, applied_delta_char)

	# 4. Solver de contacto exacto pies-suelo: mantiene el pie de apoyo plantado al milímetro en el asfalto
	_apply_exact_foot_grounding(dt, base_hips_pose_pos)


func _compute_local_basis_to_visual(node: Node3D) -> Basis:
	var acc: Basis = Basis.IDENTITY
	var cur: Node = node
	while cur != null and cur != _visual_root:
		if cur is Node3D:
			acc = (cur as Node3D).transform.basis * acc
		cur = cur.get_parent()
	return acc.orthonormalized()


func _apply_exact_foot_grounding(dt: float, base_hips_pose_pos: Vector3) -> void:
	if _hips_bone_idx < 0 or _foot_bone_l < 0 or _foot_bone_r < 0:
		return

	var target_corr_y: float = 0.0
	if _stickman.is_parkour_airborne() or _stickman.is_airborne_free():
		# En vuelo de parkour / voltereta / salto libre: desactivar anclaje al piso para que los pies despeguen limpios
		_ground_offset_y = lerpf(_ground_offset_y, 0.0, 1.0 - exp(-22.0 * dt))
	elif _stickman.is_upright_grounded():
		var fl_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_foot_bone_l).origin
		var fr_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_foot_bone_r).origin
		target_corr_y = maxf(_foot_rest_y_char - fl_char.y, _foot_rest_y_char - fr_char.y)

		if _toe_bone_l >= 0:
			var tl_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_toe_bone_l).origin
			target_corr_y = maxf(target_corr_y, _toe_rest_y_char - tl_char.y)
		if _toe_bone_r >= 0:
			var tr_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_toe_bone_r).origin
			target_corr_y = maxf(target_corr_y, _toe_rest_y_char - tr_char.y)

		target_corr_y = clampf(target_corr_y, -0.46, 0.36)
		var ground_alpha: float = 1.0 - exp(-22.0 * dt)
		_ground_offset_y = lerpf(_ground_offset_y, target_corr_y, ground_alpha)
	else:
		# Caído / KO: desactivar grounding de pies pero evitar hundir la cadera bajo el asfalto
		var hips_char: Vector3 = _skel_to_visual_xform * skeleton.get_bone_global_pose(_hips_bone_idx).origin
		var floor_guard: float = maxf(0.0, 0.11 - hips_char.y)
		_ground_offset_y = lerpf(_ground_offset_y, floor_guard, 1.0 - exp(-14.0 * dt))

	if absf(_ground_offset_y) > 0.0004:
		var corr_skel: Vector3 = _visual_to_skel_pos_basis * Vector3(0.0, _ground_offset_y, 0.0)
		skeleton.set_bone_pose_position(_hips_bone_idx, base_hips_pose_pos + corr_skel)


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
	_foot_bone_l = -1
	_foot_bone_r = -1
	_toe_bend_l = 0.0
	_toe_bend_r = 0.0
	_smoothed_bone_rot.clear()
	_hips_pos_initialized = false
	_ground_offset_y = 0.0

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
			slerp_rate = 34.0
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
	_cache_hand_finger_rig(true)
	_cache_hand_finger_rig(false)

	# Calibrar pies y ejes locales exactos de dorsiflexión de las puntas de pie (LeftToeBase / RightToeBase)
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


## Adjunta Hurtboxes 3D físicos (`Area3D` en Capa 64) directamente sobre los huesos del modelo 3D real (`david.glb` / `ninja.glb`).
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
		{"bone": "LeftArm", "child": "LeftForeArm", "part": CombatEnums.BodyPart.LEFT_ARM, "radius": 0.125, "height": 0.0, "mid_t": 0.50},
		{"bone": "LeftForeArm", "child": "LeftHand", "part": CombatEnums.BodyPart.LEFT_ARM, "radius": 0.125, "height": 0.0, "mid_t": 0.55},
		{"bone": "RightArm", "child": "RightForeArm", "part": CombatEnums.BodyPart.RIGHT_ARM, "radius": 0.125, "height": 0.0, "mid_t": 0.50},
		{"bone": "RightForeArm", "child": "RightHand", "part": CombatEnums.BodyPart.RIGHT_ARM, "radius": 0.125, "height": 0.0, "mid_t": 0.55},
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
		elif _is_low_perf and not _is_player_owner:
			# En Web/Rendimiento usar LODs automáticos más ligeros en enemigos para reducir triángulos skinned
			mi.lod_bias = 0.55

		if mi.mesh != null:
			var model_key: String = model_scene.resource_path if model_scene != null else "model"
			for surf_i: int in range(mi.mesh.get_surface_count()):
				var base_mat: Material = mi.get_active_material(surf_i)
				if base_mat is StandardMaterial3D:
					var cache_key: String = "%s|%s|%d|%d|%d" % [
						model_key,
						mi.name,
						surf_i,
						1 if apply_wet_rain_sheen else 0,
						1 if _is_low_perf else 0,
					]
					var mat_cache: Dictionary = SettingsManager.runtime_material_cache if SettingsManager != null else {}
					var cached_mat: StandardMaterial3D = mat_cache.get(cache_key, null) as StandardMaterial3D
					if cached_mat != null:
						mi.set_surface_override_material(surf_i, cached_mat)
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
						dup.roughness = clampf(maxf(dup.roughness, 0.70), 0.70, 0.88)
					elif surf_is_lash:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
						dup.alpha_scissor_threshold = 0.28
						dup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						dup.cull_mode = BaseMaterial3D.CULL_DISABLED
						dup.clearcoat_enabled = false
					else:
						dup.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
						dup.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
						if apply_wet_rain_sheen:
							dup.roughness = clampf(dup.roughness * 0.72, 0.26, 0.78)
							if not _is_low_perf:
								dup.clearcoat_enabled = true
								dup.clearcoat = 0.28
								dup.clearcoat_roughness = 0.28
							else:
								dup.clearcoat_enabled = false
					if SettingsManager != null:
						SettingsManager.runtime_material_cache[cache_key] = dup
					mi.set_surface_override_material(surf_i, dup)
	for child: Node in root_node.get_children():
		_configure_character_meshes_and_materials(child)
