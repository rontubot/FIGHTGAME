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
var _throw_cooldown: float = 0.0


func _physics_process(delta: float) -> void:
	if _throw_cooldown > 0.0:
		_throw_cooldown = maxf(0.0, _throw_cooldown - delta)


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
	if owner_body == null or is_vaulting:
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


func try_pickup_nearest_weapon() -> bool:
	var weapon: WeaponProp = find_nearest_weapon(pickup_radius)
	if weapon == null:
		return false

	var payload: Dictionary = weapon.consume_pickup(owner_body)
	if payload.is_empty():
		return false

	var moveset_path: String = str(payload.get("moveset_path", ""))
	var moveset: MovesetResource = DataLoader.load_moveset(moveset_path)
	equipped_weapon_name = str(payload.get("weapon_name", "Weapon"))
	equipped_weapon_durability = int(payload.get("durability", 6))
	equipped_weapon_max_durability = equipped_weapon_durability
	weapon_equipped.emit(equipped_weapon_name, moveset, equipped_weapon_durability)
	return true


func try_use_nearest_throwable(preferred_target: Node3D) -> bool:
	if _throw_cooldown > 0.0:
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

	_consume_throw_stamina(8.0)
	_throw_cooldown = 0.55
	SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 1.35, 0.0), 0.0, 1.04, 80)
	prop.launch_toward(target_pos, owner_body, 1.0)
	throwable_launched.emit(prop, target_pos)
	return true


## Lanza un objeto cercano directamente al punto 3D exacto que el jugador está apuntando (rueda del mouse).
func try_use_nearest_throwable_toward(target_world_pos: Vector3) -> bool:
	if _throw_cooldown > 0.0:
		return false
	var prop: ThrowableProp = find_nearest_throwable(throwable_kick_radius)
	if prop == null or not prop.can_be_thrown():
		return false
	_consume_throw_stamina(8.0)
	_throw_cooldown = 0.55
	SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 1.35, 0.0), 0.0, 1.04, 80)
	prop.launch_toward(target_world_pos, owner_body, 1.05)
	throwable_launched.emit(prop, target_world_pos)
	return true


## Lanza el arma equipada (tubo/bate) girando en el aire hacia el objetivo o punto 3D apuntado al pulsar la ruedita del mouse.
func try_throw_equipped_weapon(target_world_pos: Vector3) -> bool:
	if owner_body == null or not has_weapon_equipped() or _throw_cooldown > 0.0:
		return false

	var thrown_name: String = equipped_weapon_name
	var prev_durability: int = equipped_weapon_durability
	equipped_weapon_name = ""
	equipped_weapon_durability = 0
	equipped_weapon_max_durability = 0
	weapon_broken.emit(thrown_name)

	_consume_throw_stamina(10.0)
	_throw_cooldown = 0.55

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

	var spawn_pos: Vector3 = owner_body.global_position + fwd * 0.68 + Vector3(0.0, 1.32, 0.0)
	proj.global_position = spawn_pos

	SoundManager.play_sfx_3d(&"whoosh_heavy", spawn_pos, 1.0, 0.96, 60)
	SoundManager.play_sfx_3d(&"exert_heavy", owner_body.global_position + Vector3(0.0, 1.55, 0.0), 0.0, 1.0, 120)

	proj.launch_toward(target_world_pos, owner_body, 1.05)
	# Giro rápido horizontal tipo arma lanzada
	proj.angular_velocity = Vector3(14.0, 6.0, 12.0)

	weapon_thrown.emit(thrown_name, proj, target_world_pos)
	throwable_launched.emit(proj, target_world_pos)
	return true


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
			if wep.is_picked_up:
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
