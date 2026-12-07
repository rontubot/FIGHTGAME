class_name EnvironmentInteractionComponent
extends Node
## Pilar C: Interacción con el Entorno basada en Grupos de Godot y Metadata.
## Soporta piezas modulares UGC: `env_wall`, `env_ledge`, `env_low_obstacle`, `env_throwable` y `env_weapon`.

signal wall_slam_occurred(victim: Node3D, wall_node: Node, bonus_hp: float, bonus_structure: float)
signal ledge_throw_executed(attacker: Node3D, victim: Node3D, ledge_node: Node)
signal vault_started(obstacle: Node)
signal vault_finished(obstacle: Node)
signal throwable_launched(prop: ThrowableProp, target_pos: Vector3)
signal weapon_thrown(weapon_name: String, projectile: ThrowableProp, target_pos: Vector3)
signal weapon_equipped(weapon_name: String, moveset: MovesetResource, durability: int)
signal weapon_durability_changed(weapon_name: String, remaining: int, max_durability: int)
signal weapon_broken(weapon_name: String)

const GROUP_WALL: StringName = &"env_wall"
const GROUP_DOOR: StringName = &"env_door"
const GROUP_LEDGE: StringName = &"env_ledge"
const GROUP_LOW_OBSTACLE: StringName = &"env_low_obstacle"
const GROUP_THROWABLE: StringName = &"env_throwable"
const GROUP_WEAPON: StringName = &"env_weapon"

@export_group("Interaction Radii")
@export var pickup_radius: float = 2.4
@export var throwable_kick_radius: float = 2.6
@export var ledge_check_radius: float = 2.8
@export var door_interact_radius: float = 2.05
@export var vault_check_distance: float = 1.45

@export_group("Default Environmental Bonuses")
@export var default_wall_hp_bonus: float = 10.0
@export var default_wall_structure_bonus: float = 28.0
@export var default_obstacle_structure_bonus: float = 20.0
@export var default_ledge_drop_force: float = 10.5
@export var vault_duration: float = 0.36

var owner_body: CharacterBody3D = null
var visual_root: Node3D = null

var equipped_weapon_name: String = ""
var equipped_weapon_durability: int = 0
var equipped_weapon_max_durability: int = 0
var is_vaulting: bool = false
var is_interacting_env: bool = false
var _throw_cooldown: float = 0.0
var _env_action_timer: float = 0.0
var _active_grabbed_prop: ThrowableProp = null
var _active_grab_socket: StringName = &"hand_r"


func _physics_process(delta: float) -> void:
	if _throw_cooldown > 0.0:
		_throw_cooldown = maxf(0.0, _throw_cooldown - delta)
	if _env_action_timer > 0.0:
		_env_action_timer = maxf(0.0, _env_action_timer - delta)
		if _env_action_timer <= 0.0:
			is_interacting_env = false
	if _active_grabbed_prop != null:
		if is_instance_valid(_active_grabbed_prop) and owner_body != null:
			var hand_pos: Vector3 = _get_hand_socket_world_pos(_active_grab_socket)
			_active_grabbed_prop.global_position = _active_grabbed_prop.global_position.lerp(hand_pos, clampf(26.0 * delta, 0.0, 1.0))
		else:
			_active_grabbed_prop = null


func setup(body: CharacterBody3D, visual: Node3D) -> void:
	owner_body = body
	visual_root = visual


func has_weapon_equipped() -> bool:
	return equipped_weapon_durability > 0 and not equipped_weapon_name.is_empty()


func consume_weapon_durability(amount: int = 1) -> bool:
	if not has_weapon_equipped():
		return false
	equipped_weapon_durability = maxi(0, equipped_weapon_durability - amount)
	weapon_durability_changed.emit(equipped_weapon_name, equipped_weapon_durability, equipped_weapon_max_durability)
	if equipped_weapon_durability <= 0:
		var broken_name: String = equipped_weapon_name
		equipped_weapon_name = ""
		equipped_weapon_max_durability = 0
		weapon_broken.emit(broken_name)
		return true
	return false


## Evalúa automáticamente la mejor interacción contextual al pulsar Interact (`E`):
## Prioridad: 1) Lanzar enemigo aturdido por `env_ledge`, 2) Recoger `env_weapon`,
## 3) Patear/Arrojar `env_throwable`, 4) Hacer Vault sobre `env_low_obstacle`.
func try_contextual_interact(preferred_target: Node3D) -> StringName:
	if owner_body == null or is_vaulting or is_interacting_env:
		return &""

	if preferred_target != null and try_ledge_throw(preferred_target):
		return GROUP_LEDGE

	if try_pickup_nearest_weapon():
		return GROUP_WEAPON

	if try_use_nearest_throwable(preferred_target):
		return GROUP_THROWABLE

	if try_vault_low_obstacle():
		return GROUP_LOW_OBSTACLE

	return &""


## Recoge físicamente un arma del suelo/mesa: el personaje se orienta, baja la mano hasta el arma
## y solo al hacer contacto la levanta y equipa (jamás aparece por teletransporte en la mano).
func try_pickup_nearest_weapon() -> bool:
	if is_interacting_env or owner_body == null:
		return false
	var weapon: WeaponProp = find_nearest_weapon(pickup_radius)
	if weapon == null or weapon.is_picked_up or weapon.is_reserved:
		return false
	if not weapon.reserve_pickup():
		return false

	var rel_y: float = weapon.global_position.y - owner_body.global_position.y
	var is_ground_pickup: bool = rel_y < 0.48
	var total_dur: float = 0.30 if is_ground_pickup else 0.24
	var grab_delay: float = 0.15 if is_ground_pickup else 0.11

	is_interacting_env = true
	_env_action_timer = total_dur
	_face_world_position(weapon.global_position)

	# Dar un paso corto natural si el arma está a > 0.88m para que la mano alcance físicamente el objeto
	var to_wep: Vector3 = weapon.global_position - owner_body.global_position
	to_wep.y = 0.0
	var dist_h: float = to_wep.length()
	if dist_h > 0.88 and dist_h < pickup_radius + 0.2:
		var step_dir: Vector3 = to_wep / dist_h
		var step_dest: Vector3 = owner_body.global_position + step_dir * minf(dist_h - 0.68, 0.72)
		var step_tw: Tween = create_tween()
		step_tw.tween_property(owner_body, "global_position", step_dest, grab_delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"pickup_ground" if is_ground_pickup else &"pickup_mid", total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		weapon.release_reserve()
		is_interacting_env = false
		return false

	tree.create_timer(grab_delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body):
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			if is_instance_valid(weapon):
				weapon.release_reserve()
			is_interacting_env = false
			return
		if not is_instance_valid(weapon) or weapon.is_picked_up:
			return
		var payload: Dictionary = weapon.consume_pickup(owner_body)
		if payload.is_empty():
			return
		var moveset_path: String = str(payload.get("moveset_path", ""))
		var moveset: MovesetResource = DataLoader.load_moveset(moveset_path)
		equipped_weapon_name = str(payload.get("weapon_name", "Weapon"))
		equipped_weapon_durability = int(payload.get("durability", 6))
		equipped_weapon_max_durability = equipped_weapon_durability
		SoundManager.play_sfx_3d(&"whoosh_light", owner_body.global_position + Vector3(0.0, 0.95, 0.0), -1.0, 1.22, 80)
		weapon_equipped.emit(equipped_weapon_name, moveset, equipped_weapon_durability)
	)
	return true


func try_use_nearest_throwable(preferred_target: Node3D) -> bool:
	if _throw_cooldown > 0.0 or is_interacting_env or owner_body == null:
		return false
	var prop: ThrowableProp = find_nearest_throwable(throwable_kick_radius)
	if prop == null or not prop.can_be_thrown():
		return false

	var target_pos: Vector3
	if preferred_target != null and is_instance_valid(preferred_target):
		target_pos = preferred_target.global_position
	else:
		var fwd: Vector3 = _get_forward_dir()
		target_pos = owner_body.global_position + fwd * 8.0

	return _execute_contextual_prop_launch(prop, target_pos, 1.0)


## Lanza o patea un objeto cercano directamente al punto 3D exacto que el jugador está apuntando (rueda del mouse).
func try_use_nearest_throwable_toward(target_world_pos: Vector3) -> bool:
	if _throw_cooldown > 0.0 or is_interacting_env or owner_body == null:
		return false
	var prop: ThrowableProp = find_nearest_throwable(throwable_kick_radius)
	if prop == null or not prop.can_be_thrown():
		return false
	return _execute_contextual_prop_launch(prop, target_world_pos, 1.05)


## Decide automáticamente según posición del jugador y altura/lado del objeto si debe PATEARLO del suelo
## o AGARRARLO Y LANZARLO CON UNA MANO (izquierda o derecha), sincronizando el impulso físico con el contacto 3D.
func _execute_contextual_prop_launch(prop: ThrowableProp, target_world_pos: Vector3, speed_mult: float) -> bool:
	if prop == null or not is_instance_valid(prop) or owner_body == null:
		return false

	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var local_prop: Vector3 = ref_basis.inverse() * (prop.global_position - owner_body.global_position)
	var rel_y: float = prop.global_position.y - owner_body.global_position.y
	var horiz_dist: float = Vector2(local_prop.x, local_prop.z).length()
	var player_speed: float = Vector2(owner_body.velocity.x, owner_body.velocity.z).length()
	var armed_right: bool = has_weapon_equipped()

	# Priorización automática según posición y altura:
	# - En el suelo frente/cerca de los pies (o corriendo, o con arma en mano derecha y objeto a la derecha) -> PATEARLO
	# - En mesa/caja/altura de mano (>= 0.44m) o junto al costado parado -> AGARRAR Y LANZAR CON UNA MANO
	var should_kick: bool = false
	if rel_y < 0.44:
		if (local_prop.z < 0.42 and horiz_dist <= 1.75) or player_speed > 0.85 or (armed_right and local_prop.x >= -0.05):
			should_kick = true

	var use_left: bool = false
	if should_kick:
		use_left = local_prop.x < -0.10
	else:
		use_left = armed_right or local_prop.x < -0.14

	var anim_action: StringName
	if should_kick:
		anim_action = &"prop_kick_l" if use_left else &"prop_kick_r"
	else:
		anim_action = &"prop_throw_l" if use_left else &"prop_throw_r"

	var total_dur: float = 0.30 if should_kick else 0.32
	var release_delay: float = 0.13 if should_kick else 0.16

	prop.is_claimed = true
	_consume_throw_stamina(8.0)
	_throw_cooldown = 0.58
	is_interacting_env = true
	_env_action_timer = total_dur
	_face_world_position(target_world_pos)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(anim_action, total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		prop.is_claimed = false
		is_interacting_env = false
		return false

	if not should_kick:
		# Fase de agarre con una mano: levanta físicamente el objeto hacia la mano durante el armado del tiro
		var hand_sock: StringName = &"hand_l" if use_left else &"hand_r"
		tree.create_timer(0.05).timeout.connect(func() -> void:
			if not is_instance_valid(self) or not is_instance_valid(prop) or prop.is_thrown:
				return
			prop.freeze = true
			prop.linear_velocity = Vector3.ZERO
			prop.angular_velocity = Vector3.ZERO
			_active_grab_socket = hand_sock
			_active_grabbed_prop = prop
		)

	tree.create_timer(release_delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body):
			_active_grabbed_prop = null
			return
		var released_from: Vector3 = Vector3.ZERO
		if not should_kick:
			_active_grabbed_prop = null
			released_from = _get_hand_socket_world_pos(&"hand_l" if use_left else &"hand_r")
		if not is_instance_valid(prop) or prop.is_thrown:
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			prop.freeze = false
			prop.is_claimed = false
			return
		if should_kick:
			SoundManager.play_sfx_3d(&"punch_light", prop.global_position, -1.5, 0.88, 70)
			SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 0.75, 0.0), 0.2, 1.10, 80)
		else:
			SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 1.38, 0.0), 0.2, 1.06, 80)
		prop.launch_toward(target_world_pos, owner_body, speed_mult, should_kick, released_from)
		throwable_launched.emit(prop, target_world_pos)
	)
	return true


## Lanza el arma equipada (tubo/bate) con animación real de brazo derecho, soltándola en el pico del lanzamiento.
func try_throw_equipped_weapon(target_world_pos: Vector3) -> bool:
	if owner_body == null or not has_weapon_equipped() or _throw_cooldown > 0.0 or is_interacting_env:
		return false

	var thrown_name: String = equipped_weapon_name
	var prev_durability: int = equipped_weapon_durability

	_consume_throw_stamina(10.0)
	_throw_cooldown = 0.60
	is_interacting_env = true
	_env_action_timer = 0.30
	_face_world_position(target_world_pos)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"prop_throw_r", 0.30)

	var tree: SceneTree = get_tree()
	if tree == null:
		is_interacting_env = false
		return false

	tree.create_timer(0.14).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body) or not has_weapon_equipped():
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			return

		var hand_spawn: Vector3 = _get_hand_socket_world_pos(&"hand_r")
		equipped_weapon_name = ""
		equipped_weapon_durability = 0
		equipped_weapon_max_durability = 0
		weapon_broken.emit(thrown_name)

		var fwd: Vector3 = (target_world_pos - owner_body.global_position)
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 0.01 else _get_forward_dir()

		var proj: ThrowableProp = ThrowableProp.new()
		proj.name = "ThrownWeapon_" + thrown_name.replace(" ", "")
		proj.display_name = thrown_name
		proj.throw_damage = 22.0
		proj.throw_structure_damage = 46.0
		proj.throw_speed = 18.5
		proj.impact_knockback = 5.6
		proj.max_uses = 1 if prev_durability <= 2 else 2
		proj.break_on_impact = true
		proj.collision_layer = 8
		proj.collision_mask = 7
		proj.mass = 2.2

		var col: CollisionShape3D = CollisionShape3D.new()
		var cap: CapsuleShape3D = CapsuleShape3D.new()
		cap.radius = 0.09
		cap.height = 0.78
		col.shape = cap
		proj.add_child(col)

		var mi: MeshInstance3D = MeshInstance3D.new()
		var cyl: CylinderMesh = CylinderMesh.new()
		cyl.top_radius = 0.032
		cyl.bottom_radius = 0.032
		cyl.height = 0.80
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = Color(0.28, 0.30, 0.34, 1.0)
		mat.metallic = 0.86
		mat.roughness = 0.26
		cyl.material = mat
		mi.mesh = cyl
		proj.add_child(mi)

		var parent_node: Node = owner_body.get_parent()
		if parent_node == null:
			parent_node = get_tree().current_scene
		parent_node.add_child(proj)

		var spawn_pos: Vector3 = hand_spawn + fwd * 0.16 if hand_spawn != Vector3.ZERO else (owner_body.global_position + fwd * 0.68 + Vector3(0.0, 1.32, 0.0))
		proj.global_position = spawn_pos

		SoundManager.play_sfx_3d(&"whoosh_heavy", spawn_pos, 1.0, 0.96, 60)
		SoundManager.play_sfx_3d(&"exert_heavy", owner_body.global_position + Vector3(0.0, 1.55, 0.0), 0.0, 1.0, 120)

		proj.launch_toward(target_world_pos, owner_body, 1.05, false, spawn_pos)
		proj.angular_velocity = Vector3(14.0, 6.0, 12.0)

		weapon_thrown.emit(thrown_name, proj, target_world_pos)
		throwable_launched.emit(proj, target_world_pos)
	)
	return true


func _get_stickman_animator() -> ProceduralStickmanAnimator:
	if visual_root == null:
		return null
	return visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator


func _get_hand_socket_world_pos(socket_name: StringName) -> Vector3:
	if owner_body != null and owner_body.has_method(&"get_socket_world_position"):
		var pos_v: Variant = owner_body.call(&"get_socket_world_position", socket_name)
		if pos_v is Vector3:
			return pos_v as Vector3
	var fwd: Vector3 = _get_forward_dir()
	return owner_body.global_position + fwd * 0.45 + Vector3(0.0, 1.28, 0.0) if owner_body != null else Vector3.ZERO


func _face_world_position(world_pos: Vector3) -> void:
	if owner_body == null or visual_root == null:
		return
	var d: Vector3 = world_pos - owner_body.global_position
	d.y = 0.0
	if d.length_squared() < 0.01:
		return
	var target_yaw: float = atan2(-d.x, -d.z)
	visual_root.rotation.y = lerp_angle(visual_root.rotation.y, target_yaw, 0.72)


func try_ledge_throw(victim: Node3D) -> bool:
	if victim == null or not is_instance_valid(victim) or owner_body == null:
		return false
	# Los Jefes no pueden ser ejecutados ni arrojados al vacío con un botón
	if victim is EnemyAIController and (victim as EnemyAIController).is_boss:
		return false
	if owner_body.global_position.distance_to(victim.global_position) > 2.6:
		return false

	var ledge: Node3D = find_nearest_node_in_group(GROUP_LEDGE, victim.global_position, ledge_check_radius)
	if ledge == null:
		return false

	var throw_dir: Vector3 = (ledge.global_position - owner_body.global_position)
	throw_dir.y = 0.0
	if ledge.has_meta(&"env_ledge_direction"):
		var meta_dir: Variant = ledge.get_meta(&"env_ledge_direction")
		if meta_dir is Vector3 and (meta_dir as Vector3).length_squared() > 0.01:
			throw_dir = (meta_dir as Vector3).normalized()
	elif throw_dir.length_squared() > 0.01:
		throw_dir = throw_dir.normalized()
	else:
		throw_dir = _get_forward_dir()

	var drop_force: float = float(ledge.get_meta(&"env_ledge_drop_force", default_ledge_drop_force))
	var ledge_attack: AttackData = AttackData.new()
	ledge_attack.attack_id = &"env_ledge_throw"
	ledge_attack.display_name = "Ledge Throw"
	ledge_attack.attack_type = CombatEnums.AttackType.ENVIRONMENTAL
	ledge_attack.hp_damage = 35.0
	ledge_attack.structure_damage = 100.0
	ledge_attack.guard_break = true
	ledge_attack.knockback_force = drop_force

	if victim.has_method(&"receive_hit"):
		victim.call(&"receive_hit", owner_body, ledge_attack, (throw_dir + Vector3(0.0, 0.35, 0.0)).normalized())

	ledge_throw_executed.emit(owner_body, victim, ledge)
	return true


func try_vault_low_obstacle() -> bool:
	if owner_body == null or is_vaulting:
		return false

	var obstacle: Node3D = _detect_low_obstacle_ahead()
	if obstacle == null:
		return false

	is_vaulting = true
	vault_started.emit(obstacle)

	var fwd: Vector3 = _get_forward_dir()
	var vault_height: float = float(obstacle.get_meta(&"env_vault_height", 1.0))
	var start_pos: Vector3 = owner_body.global_position
	var mid_pos: Vector3 = start_pos + fwd * 1.15 + Vector3(0.0, vault_height + 0.25, 0.0)
	var end_pos: Vector3 = start_pos + fwd * 2.35

	var tween: Tween = create_tween()
	tween.tween_property(owner_body, "global_position", mid_pos, vault_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(owner_body, "global_position", end_pos, vault_duration * 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.finished.connect(func() -> void:
		is_vaulting = false
		vault_finished.emit(obstacle)
	)
	return true


## Evalúa colisiones del último `move_and_slide()` cuando el dueño recibe knockback, tambaleo o desequilibrio.
## Soporta: Puertas (`env_door`), Paredes (`env_wall`), Obstáculos (`env_low_obstacle`), Props físicos y Choque dominó entre luchadores.
func check_knockback_environment_collision(knockback_speed: float, knockback_dir: Vector3 = Vector3.ZERO) -> Dictionary:
	if owner_body == null or knockback_speed < 1.15:
		return {"hit": false}

	var impact_scale: float = clampf(knockback_speed / 5.2, 0.55, 1.45)
	var impact_dir: Vector3 = knockback_dir.normalized() if knockback_dir.length_squared() > 0.01 else -_get_forward_dir()

	var count: int = owner_body.get_slide_collision_count()
	for i: int in range(count):
		var col: KinematicCollision3D = owner_body.get_slide_collision(i)
		var collider: Object = col.get_collider()
		if not (collider is Node):
			continue
		var col_node: Node = collider as Node

		# 1. PUERTA INTERACTIVA (`env_door`): la puerta se azota/abre violentamente al chocar el cuerpo
		if col_node.is_in_group(GROUP_DOOR):
			var door_ctrl: InteractiveDoor = _resolve_door_controller(col_node)
			if door_ctrl != null:
				door_ctrl.slam_with_body(owner_body, impact_dir, impact_scale * 1.15)
			var hp_door: float = float(col_node.get_meta(&"env_damage_bonus", 13.0)) * clampf(impact_scale, 0.7, 1.35)
			var st_door: float = float(col_node.get_meta(&"env_structure_bonus", 36.0)) * clampf(impact_scale, 0.75, 1.35)
			wall_slam_occurred.emit(owner_body, col_node, hp_door, st_door)
			return {
				"hit": true,
				"group": GROUP_DOOR,
				"hp_bonus": hp_door,
				"structure_bonus": st_door,
				"node": col_node,
				"hard_slam": knockback_speed >= 2.2,
			}

		# 2. PARED (`env_wall`): impacto fuerte o rebote por desequilibrio contra la pared
		if col_node.is_in_group(GROUP_WALL):
			var hp_bonus: float = float(col_node.get_meta(&"env_damage_bonus", default_wall_hp_bonus)) * clampf(impact_scale, 0.55, 1.35)
			var st_bonus: float = float(col_node.get_meta(&"env_structure_bonus", default_wall_structure_bonus)) * clampf(impact_scale, 0.65, 1.35)
			wall_slam_occurred.emit(owner_body, col_node, hp_bonus, st_bonus)
			return {
				"hit": true,
				"group": GROUP_WALL,
				"hp_bonus": hp_bonus,
				"structure_bonus": st_bonus,
				"node": col_node,
				"hard_slam": knockback_speed >= 2.1,
			}

		# 3. OBSTÁCULO / MOBILIARIO (`env_low_obstacle`): tropiezo y golpe contra radiador, caja o mueble
		if col_node.is_in_group(GROUP_LOW_OBSTACLE):
			var hp_obs: float = 6.0 * clampf(impact_scale, 0.6, 1.3)
			var st_bonus_obs: float = float(col_node.get_meta(&"env_structure_bonus", default_obstacle_structure_bonus)) * clampf(impact_scale, 0.7, 1.3)
			wall_slam_occurred.emit(owner_body, col_node, hp_obs, st_bonus_obs)
			return {
				"hit": true,
				"group": GROUP_LOW_OBSTACLE,
				"hp_bonus": hp_obs,
				"structure_bonus": st_bonus_obs,
				"node": col_node,
				"hard_slam": knockback_speed >= 2.4,
			}

		# 4. PROP ARROJABLE FÍSICO (`RigidBody3D`): sale volando por el impacto y hace tropezar al luchador
		if col_node is RigidBody3D:
			var rb: RigidBody3D = col_node as RigidBody3D
			rb.apply_central_impulse((impact_dir + Vector3(0.0, 0.35, 0.0)).normalized() * maxf(4.0, knockback_speed * 1.6))
			wall_slam_occurred.emit(owner_body, col_node, 4.5, 16.0)
			return {
				"hit": true,
				"group": GROUP_THROWABLE,
				"hp_bonus": 4.5,
				"structure_bonus": 16.0,
				"node": col_node,
				"hard_slam": false,
			}

		# 5. CHOQUE DOMINÓ CONTRA OTRO LUCHADOR (`FighterBase`): desequilibra al segundo en pasillos estrechos
		if knockback_speed >= 3.2 and col_node is FighterBase and col_node != owner_body:
			var other_f: FighterBase = col_node as FighterBase
			if other_f.combat_component != null and other_f.combat_component.is_alive():
				var domino_atk: AttackData = AttackData.new()
				domino_atk.attack_id = &"domino_body_bump"
				domino_atk.display_name = "Choque de Cuerpos"
				domino_atk.attack_type = CombatEnums.AttackType.ENVIRONMENTAL
				domino_atk.attack_height = CombatEnums.AttackHeight.MID
				domino_atk.hp_damage = 5.0
				domino_atk.structure_damage = 24.0
				domino_atk.knockback_force = maxf(3.2, knockback_speed * 0.58)
				other_f.receive_hit(owner_body, domino_atk, impact_dir, owner_body.global_position + Vector3(0.0, 1.1, 0.0))
			return {
				"hit": true,
				"group": &"fighter_bump",
				"hp_bonus": 3.0,
				"structure_bonus": 14.0,
				"node": col_node,
				"hard_slam": false,
			}

	return {"hit": false}


func _resolve_door_controller(col_node: Node) -> InteractiveDoor:
	if col_node is InteractiveDoor:
		return col_node as InteractiveDoor
	if col_node.has_meta(&"door_controller"):
		var ctrl_v: Variant = col_node.get_meta(&"door_controller")
		if ctrl_v is InteractiveDoor:
			return ctrl_v as InteractiveDoor
	var p: Node = col_node.get_parent()
	while p != null:
		if p is InteractiveDoor:
			return p as InteractiveDoor
		p = p.get_parent()
	return null


func find_nearest_throwable(max_radius: float) -> ThrowableProp:
	if owner_body == null:
		return null
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: ThrowableProp = null
	var best_dist_sq: float = max_radius * max_radius
	for node: Node in tree.get_nodes_in_group(GROUP_THROWABLE):
		if node is ThrowableProp:
			var prop: ThrowableProp = node as ThrowableProp
			if not prop.can_be_thrown():
				continue
			if absf(prop.global_position.y - owner_body.global_position.y) > 1.65:
				continue
			var d_sq: float = owner_body.global_position.distance_squared_to(prop.global_position)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = prop
	return best


func _consume_throw_stamina(cost: float) -> void:
	if owner_body == null:
		return
	var cc: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
	if cc != null:
		cc.drain_stamina(cost)


func find_nearest_weapon(max_radius: float) -> WeaponProp:
	if owner_body == null:
		return null
	var best: WeaponProp = null
	var best_dist_sq: float = max_radius * max_radius
	for node: Node in get_tree().get_nodes_in_group(GROUP_WEAPON):
		if node is WeaponProp:
			var wep: WeaponProp = node as WeaponProp
			if wep.is_picked_up or wep.is_reserved:
				continue
			if absf(wep.global_position.y - owner_body.global_position.y) > 1.65:
				continue
			var d_sq: float = owner_body.global_position.distance_squared_to(wep.global_position)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = wep
	return best


func find_nearest_node_in_group(group_name: StringName, origin: Vector3, max_radius: float) -> Node3D:
	var best: Node3D = null
	var best_dist_sq: float = max_radius * max_radius
	for node: Node in get_tree().get_nodes_in_group(group_name):
		if node is Node3D:
			var n3d: Node3D = node as Node3D
			var d_sq: float = origin.distance_squared_to(n3d.global_position)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = n3d
	return best


func _detect_low_obstacle_ahead() -> Node3D:
	if owner_body == null:
		return null
	var space_state: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var origin: Vector3 = owner_body.global_position + Vector3(0.0, 0.55, 0.0)
	var target: Vector3 = origin + _get_forward_dir() * vault_check_distance
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, target, 1)
	query.exclude = [owner_body.get_rid()]
	var hit: Dictionary = space_state.intersect_ray(query)
	if hit.is_empty():
		return null
	var collider: Object = hit.get("collider", null)
	if collider is Node3D and (collider as Node3D).is_in_group(GROUP_LOW_OBSTACLE):
		return collider as Node3D
	return null


func _get_forward_dir() -> Vector3:
	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var fwd: Vector3 = -ref_basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
