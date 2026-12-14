class_name EnvironmentInteractionComponent
extends Node
## Pilar C: Interacción con el Entorno basada en Grupos de Godot y Metadata.
## Soporta piezas modulares UGC: `env_wall`, `env_ledge`, `env_low_obstacle`, `env_throwable` y `env_weapon`.

signal wall_slam_occurred(victim: Node3D, wall_node: Node, bonus_hp: float, bonus_structure: float)
signal ledge_throw_executed(attacker: Node3D, victim: Node3D, ledge_node: Node)
signal vault_started(obstacle: Node)
signal vault_finished(obstacle: Node)
signal obstacle_bumped(obstacle: Node3D, bump_dir: Vector3, obstacle_shattered: bool)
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
const GROUP_NO_CLIMB: StringName = &"env_no_climb"
const GROUP_BOUNDARY: StringName = &"env_boundary"
const GROUP_PLAYER_BLOCKER: StringName = &"env_player_blocker"
const GROUP_PARKOUR_PLATFORM: StringName = &"env_parkour_platform"
const LAYER_WORLD_AND_BLOCKER: int = 65

@export_group("Interaction Radii")
@export var pickup_radius: float = 1.72
@export var throwable_kick_radius: float = 1.38
@export var medium_obstacle_kick_radius: float = 1.48
@export var ledge_check_radius: float = 2.6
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
var equipped_weapon_moveset_path: String = "res://data/movesets/weapon_lead_pipe.json"
var equipped_weapon_durability: int = 0
var equipped_weapon_max_durability: int = 0
var is_vaulting: bool = false
var is_interacting_env: bool = false
var active_vault_style: StringName = &""
var _throw_cooldown: float = 0.0
var _env_action_timer: float = 0.0
var _bump_cooldown: float = 0.0
var _active_grabbed_prop: ThrowableProp = null
var _active_grab_socket: StringName = &"hand_r"
var _held_small_prop: ThrowableProp = null
var _held_small_socket: StringName = &"hand_r"

var _vault_obstacle: Node3D = null
var _vault_start_pos: Vector3 = Vector3.ZERO
var _vault_apex_pos: Vector3 = Vector3.ZERO
var _vault_end_pos: Vector3 = Vector3.ZERO
var _vault_dir: Vector3 = Vector3.FORWARD
var _vault_elapsed: float = 0.0
var _vault_total_duration: float = 0.42
var _vault_start_yaw: float = 0.0
var _vault_target_yaw: float = 0.0
var _vault_keep_combat_facing: bool = false
var _vault_style_cycle: int = 0
var _vault_push_reacted: bool = false
var _vault_uses_ledge_ik: bool = false
var _vault_hang_pos: Vector3 = Vector3.ZERO
var _vault_ledge_grip_l: Vector3 = Vector3.ZERO
var _vault_ledge_grip_r: Vector3 = Vector3.ZERO
var _vault_ledge_normal: Vector3 = Vector3.UP
var _vault_catch_sfx_done: bool = false
var _vault_pull_sfx_done: bool = false


func _ready() -> void:
	# Ejecutar después de ProceduralStickmanAnimator (0) y HumanoidSkeletonDriver (10) para que el objeto
	# sujetado viaje pegado al milímetro con la mano real durante todo el movimiento y el lanzamiento.
	process_priority = 20


func _process(_delta: float) -> void:
	if _active_grabbed_prop != null:
		if is_instance_valid(_active_grabbed_prop) and owner_body != null and not _active_grabbed_prop.is_thrown:
			_snap_prop_to_hand(_active_grabbed_prop, _active_grab_socket)
		else:
			_active_grabbed_prop = null
	if _held_small_prop != null:
		if is_instance_valid(_held_small_prop) and owner_body != null and not _held_small_prop.is_thrown:
			var cc: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
			if cc != null and (not cc.is_alive() or cc.current_state in [CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED, CombatEnums.CombatState.GRAPPLED_VICTIM]):
				drop_held_small_prop()
			else:
				_snap_prop_to_hand(_held_small_prop, _held_small_socket)
		else:
			_held_small_prop = null
			_sync_held_prop_anim(0)


func _physics_process(delta: float) -> void:
	if _throw_cooldown > 0.0:
		_throw_cooldown = maxf(0.0, _throw_cooldown - delta)
	if _bump_cooldown > 0.0:
		_bump_cooldown = maxf(0.0, _bump_cooldown - delta)
	if _env_action_timer > 0.0:
		_env_action_timer = maxf(0.0, _env_action_timer - delta)
		if _env_action_timer <= 0.0:
			is_interacting_env = false
	if is_vaulting:
		_step_active_vault(delta)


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


## Evalúa interacción contextual con `[E]` exigiendo que la vista/mouse apunte al objeto pequeño o arma
## (nunca roba el `[E]` de contraataque ni ejecuta agarres/estampados sin que un NPC esté atacando).
func try_contextual_interact(preferred_target: Node3D, _preferred_move_dir: Vector3 = Vector3.ZERO, cam_origin: Vector3 = Vector3.ZERO, cam_fwd: Vector3 = Vector3.ZERO) -> StringName:
	if owner_body == null or is_vaulting or is_interacting_env:
		return &""

	var use_view_aim: bool = cam_fwd.length_squared() > 0.01
	if use_view_aim:
		var aimed_wep: WeaponProp = find_aimed_weapon(cam_origin, cam_fwd, pickup_radius)
		if aimed_wep != null and _pickup_specific_weapon(aimed_wep):
			return GROUP_WEAPON
		var aimed_prop: ThrowableProp = find_aimed_small_prop(cam_origin, cam_fwd, pickup_radius)
		if aimed_prop != null and try_grab_small_prop(aimed_prop):
			return &"grab_small_prop"
		return &""

	if try_pickup_nearest_weapon():
		return GROUP_WEAPON

	if try_use_nearest_throwable(preferred_target):
		return GROUP_THROWABLE

	return &""


func has_held_small_prop() -> bool:
	return _held_small_prop != null and is_instance_valid(_held_small_prop) and not _held_small_prop.is_thrown


func drop_held_small_prop() -> void:
	if _held_small_prop != null and is_instance_valid(_held_small_prop):
		_held_small_prop.set_held_in_hand(false, owner_body)
		_held_small_prop.is_claimed = false
	_held_small_prop = null
	_sync_held_prop_anim(0)


func _sync_held_prop_anim(hand_side: int) -> void:
	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.set_held_prop_hand(hand_side)


func _snap_prop_to_hand(prop: ThrowableProp, socket_name: StringName) -> void:
	var hand_xf: Transform3D = _get_hand_socket_transform(socket_name)
	var hand_basis: Basis = hand_xf.basis.orthonormalized()
	var hold_off: Vector3 = prop.get_hand_hold_local_offset()
	# Colocar el punto de agarre justo en el centro de la palma siguiendo posición y rotación real de la mano
	prop.global_transform = Transform3D(hand_basis, hand_xf.origin + hand_basis * hold_off)
	prop.linear_velocity = Vector3.ZERO
	prop.angular_velocity = Vector3.ZERO


## Agarra un objeto pequeño con la mano al apuntarle y pulsar `[E]` (listo para lanzar con `[LMB]`, `[Rueda]` o `[E]`).
func try_grab_small_prop(prop: ThrowableProp) -> bool:
	if prop == null or not is_instance_valid(prop) or not prop.can_be_thrown() or owner_body == null or is_interacting_env:
		return false
	if has_held_small_prop():
		drop_held_small_prop()

	var rel_y: float = prop.global_position.y - owner_body.global_position.y
	var is_ground: bool = rel_y < 0.48
	var total_dur: float = 0.26 if is_ground else 0.20
	var grab_delay: float = 0.12 if is_ground else 0.08
	var use_left: bool = has_weapon_equipped()
	var hand_sock: StringName = &"hand_l" if use_left else &"hand_r"

	prop.is_claimed = true
	is_interacting_env = true
	_env_action_timer = total_dur
	_face_world_position(prop.global_position)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"pickup_ground" if is_ground else &"pickup_mid", total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		prop.is_claimed = false
		is_interacting_env = false
		return false

	tree.create_timer(grab_delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body) or not is_instance_valid(prop):
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			prop.is_claimed = false
			return
		prop.set_held_in_hand(true, owner_body)
		_held_small_socket = hand_sock
		_held_small_prop = prop
		_sync_held_prop_anim(-1 if use_left else 1)
		_snap_prop_to_hand(prop, hand_sock)
		SoundManager.play_sfx_3d(&"whoosh_light", owner_body.global_position + Vector3(0.0, 1.0, 0.0), -2.5, 1.28, 70)
	)
	return true


## Lanza el objeto pequeño que el personaje lleva agarrado en la mano:
## hace el armado y latigazo completo mientras el objeto viaja pegado a la mano y sale disparado justo en el punto de vuelo.
func try_throw_held_small_prop(target_world_pos: Vector3) -> bool:
	if not has_held_small_prop() or owner_body == null or is_interacting_env:
		return false
	var prop: ThrowableProp = _held_small_prop
	var use_left: bool = (_held_small_socket == &"hand_l")
	var hand_sock: StringName = _held_small_socket
	_held_small_prop = null
	_sync_held_prop_anim(0)
	_active_grab_socket = hand_sock
	_active_grabbed_prop = prop

	var total_dur: float = 0.42
	# u = 0.62 -> pico exacto de extensión del brazo hacia adelante (punto de vuelo)
	var release_delay: float = 0.26
	_consume_throw_stamina(6.0)
	_throw_cooldown = 0.50
	is_interacting_env = true
	_env_action_timer = total_dur
	_face_world_position(target_world_pos)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"prop_throw_l" if use_left else &"prop_throw_r", total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		_active_grabbed_prop = null
		prop.set_held_in_hand(false, owner_body)
		prop.is_claimed = false
		is_interacting_env = false
		return false

	tree.create_timer(release_delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body):
			_active_grabbed_prop = null
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			_active_grabbed_prop = null
			if is_instance_valid(prop):
				prop.set_held_in_hand(false, owner_body)
				prop.is_claimed = false
			return
		var released_from: Vector3 = _get_hand_socket_world_pos(hand_sock)
		_active_grabbed_prop = null
		if not is_instance_valid(prop) or prop.is_thrown:
			return
		# Si el jugador movió la cámara durante el armado, respetar el destino actualizado hacia donde manda el tiro
		var final_target: Vector3 = target_world_pos
		if owner_body.has_method(&"_get_aim_target_world_position"):
			var live_t: Variant = owner_body.call(&"_get_aim_target_world_position")
			if live_t is Vector3:
				final_target = live_t as Vector3
		SoundManager.play_sfx_3d(&"whoosh_heavy", released_from, 0.2, 1.08, 80)
		prop.launch_toward(final_target, owner_body, 1.15, false, released_from)
		throwable_launched.emit(prop, final_target)
	)
	return true


## Patada contextual con `[Q]` a distancia CORTA y realista:
## - Objeto PEQUEÑO (<= 1.38m): puntapié rápido que lo dispara al objetivo y se rompe al impactar.
## - Objeto MEDIANO (mesa/caja mediana <= 1.48m): patada pesada que lo arrastra poco y aplica micro-stun sin daño.
func try_kick_nearby_object(aim_target_pos: Vector3, preferred_target: Node3D = null) -> StringName:
	if _throw_cooldown > 0.0 or is_interacting_env or is_vaulting or owner_body == null:
		return &""

	# 1. Objeto pequeño al alcance real del pie (<= 1.38m y a ras de suelo)
	var small_prop: ThrowableProp = find_nearest_throwable(throwable_kick_radius)
	if small_prop != null and small_prop.can_be_thrown():
		var rel_y: float = small_prop.global_position.y - owner_body.global_position.y
		if rel_y < 0.52:
			var target_pos: Vector3 = preferred_target.global_position if (preferred_target != null and is_instance_valid(preferred_target)) else aim_target_pos
			if _execute_forced_small_prop_kick(small_prop, target_pos):
				return &"kick_small"

	# 2. Objeto mediano (mesa o caja mediana) justo delante para empujarlo con patada pesada
	var med_obs: InteractiveObstacle = find_kickable_medium_obstacle(medium_obstacle_kick_radius)
	if med_obs != null and med_obs.body != null:
		var kick_dir: Vector3 = med_obs.body.global_position - owner_body.global_position
		kick_dir.y = 0.0
		if preferred_target != null and is_instance_valid(preferred_target):
			var to_enemy: Vector3 = preferred_target.global_position - med_obs.body.global_position
			to_enemy.y = 0.0
			if to_enemy.length_squared() > 0.04 and to_enemy.normalized().dot(kick_dir.normalized()) > 0.35:
				kick_dir = to_enemy
		kick_dir = kick_dir.normalized() if kick_dir.length_squared() > 0.001 else _get_forward_dir()

		_consume_throw_stamina(9.0)
		_throw_cooldown = 0.62
		is_interacting_env = true
		_env_action_timer = 0.32
		_face_world_position(med_obs.body.global_position)
		var anim: ProceduralStickmanAnimator = _get_stickman_animator()
		if anim != null:
			anim.play_env_interaction(&"prop_kick_r", 0.32)

		var tree: SceneTree = get_tree()
		if tree != null:
			tree.create_timer(0.13).timeout.connect(func() -> void:
				if not is_instance_valid(self) or not is_instance_valid(owner_body) or not is_instance_valid(med_obs):
					return
				SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 0.85, 0.0), 0.4, 0.92, 80)
				med_obs.kick_shove(kick_dir, owner_body)
			)
		return &"kick_medium"

	return &""


func _execute_forced_small_prop_kick(prop: ThrowableProp, target_world_pos: Vector3) -> bool:
	if prop == null or not is_instance_valid(prop) or owner_body == null:
		return false
	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var local_prop: Vector3 = ref_basis.inverse() * (prop.global_position - owner_body.global_position)
	var use_left: bool = local_prop.x < -0.08
	var anim_action: StringName = &"prop_kick_l" if use_left else &"prop_kick_r"
	var total_dur: float = 0.28
	var release_delay: float = 0.12

	prop.is_claimed = true
	_consume_throw_stamina(7.0)
	_throw_cooldown = 0.52
	is_interacting_env = true
	_env_action_timer = total_dur
	_face_world_position(prop.global_position)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(anim_action, total_dur)

	var tree: SceneTree = get_tree()
	if tree == null:
		prop.is_claimed = false
		is_interacting_env = false
		return false

	tree.create_timer(release_delay).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(owner_body) or not is_instance_valid(prop) or prop.is_thrown:
			return
		var combat_c: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if combat_c != null and (not combat_c.is_alive() or combat_c.current_state in [CombatEnums.CombatState.STUNNED, CombatEnums.CombatState.KNOCKED_DOWN, CombatEnums.CombatState.WALL_SLAMMED]):
			prop.is_claimed = false
			return
		SoundManager.play_sfx_3d(&"punch_light", prop.global_position, -1.0, 0.90, 70)
		SoundManager.play_sfx_3d(&"whoosh_heavy", owner_body.global_position + Vector3(0.0, 0.75, 0.0), 0.2, 1.12, 80)
		prop.launch_toward(target_world_pos, owner_body, 1.05, true, Vector3.ZERO)
		throwable_launched.emit(prop, target_world_pos)
	)
	return true


## Recoge físicamente un arma del suelo/mesa: el personaje se orienta, baja la mano hasta el arma
## y solo al hacer contacto la levanta y equipa (jamás aparece por teletransporte en la mano).
func try_pickup_nearest_weapon() -> bool:
	if is_interacting_env or owner_body == null:
		return false
	var weapon: WeaponProp = find_nearest_weapon(pickup_radius)
	return _pickup_specific_weapon(weapon)


func _pickup_specific_weapon(weapon: WeaponProp) -> bool:
	if is_interacting_env or owner_body == null:
		return false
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
		equipped_weapon_moveset_path = moveset_path if not moveset_path.is_empty() else "res://data/movesets/weapon_lead_pipe.json"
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

	var total_dur: float = 0.30 if should_kick else 0.42
	var release_delay: float = 0.13 if should_kick else 0.26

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
		# Fase de agarre con una mano: levanta físicamente el objeto a la mano durante todo el armado y latigazo
		var hand_sock: StringName = &"hand_l" if use_left else &"hand_r"
		tree.create_timer(0.04).timeout.connect(func() -> void:
			if not is_instance_valid(self) or not is_instance_valid(prop) or prop.is_thrown:
				return
			prop.set_held_in_hand(true, owner_body)
			_active_grab_socket = hand_sock
			_active_grabbed_prop = prop
			_snap_prop_to_hand(prop, hand_sock)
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
	var thrown_moveset_path: String = equipped_weapon_moveset_path
	var prev_durability: int = equipped_weapon_durability

	_consume_throw_stamina(10.0)
	_throw_cooldown = 0.62
	is_interacting_env = true
	_env_action_timer = 0.42
	_face_world_position(target_world_pos)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"prop_throw_r", 0.42)

	var tree: SceneTree = get_tree()
	if tree == null:
		is_interacting_env = false
		return false

	tree.create_timer(0.26).timeout.connect(func() -> void:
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
		proj.is_thrown_weapon = true
		proj.weapon_moveset_path = thrown_moveset_path
		proj.throw_damage = 22.0
		proj.throw_structure_damage = 46.0
		proj.throw_speed = 18.5
		proj.impact_knockback = 5.6
		proj.max_uses = maxi(1, prev_durability)
		proj.remaining_uses = maxi(1, prev_durability)
		proj.break_on_impact = false
		proj.collision_layer = 8
		proj.collision_mask = 9
		proj.mass = 2.6

		var col: CollisionShape3D = CollisionShape3D.new()
		var cyl_col: CylinderShape3D = CylinderShape3D.new()
		cyl_col.radius = 0.030
		cyl_col.height = 0.94
		col.shape = cyl_col
		proj.add_child(col)

		var parent_node: Node = owner_body.get_parent()
		if parent_node == null:
			parent_node = get_tree().current_scene
		parent_node.add_child(proj)

		var spawn_pos: Vector3 = hand_spawn + fwd * 0.16 if hand_spawn != Vector3.ZERO else (owner_body.global_position + fwd * 0.68 + Vector3(0.0, 1.32, 0.0))
		proj.global_position = spawn_pos

		var live_target: Vector3 = target_world_pos
		if owner_body.has_method(&"_get_aim_target_world_position"):
			var lt: Variant = owner_body.call(&"_get_aim_target_world_position")
			if lt is Vector3:
				live_target = lt as Vector3

		SoundManager.play_sfx_3d(&"whoosh_heavy", spawn_pos, 1.0, 0.96, 60)
		SoundManager.play_sfx_3d(&"exert_heavy", owner_body.global_position + Vector3(0.0, 1.55, 0.0), 0.0, 1.0, 120)

		proj.launch_toward(live_target, owner_body, 1.05, false, spawn_pos)

		weapon_thrown.emit(thrown_name, proj, live_target)
		throwable_launched.emit(proj, live_target)
	)
	return true


func _get_stickman_animator() -> ProceduralStickmanAnimator:
	if visual_root == null:
		return null
	return visual_root.get_node_or_null("StickmanAnimator") as ProceduralStickmanAnimator


func _get_humanoid_driver() -> HumanoidSkeletonDriver:
	if owner_body is FighterBase:
		return (owner_body as FighterBase).humanoid_driver
	if visual_root != null:
		return visual_root.get_node_or_null("HumanoidSkeletonDriver") as HumanoidSkeletonDriver
	return null


func _get_hand_socket_world_pos(socket_name: StringName) -> Vector3:
	if owner_body != null:
		if owner_body.has_method(&"get_socket_global_position"):
			var pos_v: Variant = owner_body.call(&"get_socket_global_position", socket_name)
			if pos_v is Vector3:
				return pos_v as Vector3
		elif owner_body.has_method(&"get_socket_world_position"):
			var pos_v2: Variant = owner_body.call(&"get_socket_world_position", socket_name)
			if pos_v2 is Vector3:
				return pos_v2 as Vector3
	var fwd: Vector3 = _get_forward_dir()
	return owner_body.global_position + fwd * 0.45 + Vector3(0.0, 1.28, 0.0) if owner_body != null else Vector3.ZERO


func _get_hand_socket_transform(socket_name: StringName) -> Transform3D:
	if owner_body != null and owner_body.has_method(&"get_socket_global_transform"):
		var xf_v: Variant = owner_body.call(&"get_socket_global_transform", socket_name)
		if xf_v is Transform3D:
			return xf_v as Transform3D
	var basis_fb: Basis = visual_root.global_transform.basis.orthonormalized() if visual_root != null else (owner_body.global_transform.basis.orthonormalized() if owner_body != null else Basis.IDENTITY)
	return Transform3D(basis_fb, _get_hand_socket_world_pos(socket_name))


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


func try_vault_low_obstacle(preferred_world_dir: Vector3 = Vector3.ZERO, from_dodge: bool = false, is_sprinting_in: bool = false) -> bool:
	var res: Dictionary = try_parkour_vault(preferred_world_dir, from_dodge, is_sprinting_in)
	return bool(res.get("vaulted", false))


## Detecta un obstáculo bajo (`env_low_obstacle`) en cualquier dirección 360° (frente, costado o ESPALDA).
func detect_obstacle_in_direction(world_dir: Vector3, max_dist: float = 1.48) -> Dictionary:
	if owner_body == null:
		return {"found": false}
	var flat_dir: Vector3 = Vector3(world_dir.x, 0.0, world_dir.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = _get_forward_dir()
	else:
		flat_dir = flat_dir.normalized()

	var space_state: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	if space_state == null:
		return {"found": false}
	var right_dir: Vector3 = flat_dir.cross(Vector3.UP).normalized()

	# Probar centro + bordes laterales a altura de espinilla y cintura para capturar cajas y mesas con precisión
	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.56, 0.0),
		Vector3(0.0, 0.34, 0.0),
		right_dir * 0.24 + Vector3(0.0, 0.52, 0.0),
		-right_dir * 0.24 + Vector3(0.0, 0.52, 0.0),
	]
	var best_dist: float = max_dist + 1.0
	var best_hit: Dictionary = {"found": false}
	for off: Vector3 in offsets:
		var origin: Vector3 = owner_body.global_position + off
		var target: Vector3 = origin + flat_dir * max_dist
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, target, 1)
		q.exclude = [owner_body.get_rid()]
		var hit: Dictionary = space_state.intersect_ray(q)
		if hit.is_empty():
			continue
		var col: Object = hit.get("collider", null)
		if col is Node3D and (col as Node3D).is_in_group(GROUP_LOW_OBSTACLE):
			var hp: Vector3 = hit["position"] as Vector3
			var d: float = origin.distance_to(hp)
			if d < best_dist:
				best_dist = d
				best_hit = {
					"found": true,
					"obstacle": col as Node3D,
					"hit_pos": hp,
					"hit_normal": hit.get("normal", -flat_dir) as Vector3,
					"dist": d,
					"dir": flat_dir,
				}
	return best_hit


## Sistema fluido de Parkour Multi-Estilo (5 estilos automáticos según situación y orientación):
##   1. `parkour_speed_vault`: salto ágil a 1 mano (izq/der) cruzando en carrera o caminando.
##   2. `parkour_kong_vault`: salto explosivo de tigre a 2 manos en carrera o sobre caja ancha.
##   3. `parkour_combat_roll`: voltereta/rueda táctica de 360° sobre la caja al esquivar o con impulso.
##   4. `parkour_side_slide`: deslizamiento lateral de cadera al esquivar o cruzar de costado.
##   5. `parkour_back_vault`: de ESPALDAS al objeto -> se monta atrás y gira/rueda hacia atrás aterrizando listo para pelear.
## Si el otro lado está bloqueado (pared/radiador pegado), devuelve `blocked=true` y puede disparar choque físico realista.
func try_parkour_vault(preferred_world_dir: Vector3 = Vector3.ZERO, from_dodge: bool = false, is_sprinting_in: bool = false) -> Dictionary:
	if owner_body == null or is_vaulting:
		return {"vaulted": false, "blocked": false}

	var fwd: Vector3 = _get_forward_dir()
	var right_dir: Vector3 = fwd.cross(Vector3.UP).normalized()
	var search_dir: Vector3 = Vector3(preferred_world_dir.x, 0.0, preferred_world_dir.z)
	if search_dir.length_squared() < 0.01:
		var vel_flat: Vector3 = Vector3(owner_body.velocity.x, 0.0, owner_body.velocity.z)
		search_dir = vel_flat.normalized() if vel_flat.length() > 0.35 else fwd
	else:
		search_dir = search_dir.normalized()

	var probe_dist: float = 1.68 if from_dodge else vault_check_distance + 0.15
	var hit_info: Dictionary = detect_obstacle_in_direction(search_dir, probe_dist)
	# Si pulsó [Shift] sin moverse y tiene una caja pegada detrás de la espalda, permitir montarse y dar la vuelta atrás!
	if not bool(hit_info.get("found", false)) and preferred_world_dir.length_squared() < 0.01:
		var back_hit: Dictionary = detect_obstacle_in_direction(-fwd, 1.30)
		if bool(back_hit.get("found", false)):
			hit_info = back_hit
			search_dir = -fwd

	if not bool(hit_info.get("found", false)):
		return {"vaulted": false, "blocked": false}

	var obstacle: Node3D = hit_info["obstacle"] as Node3D
	if obstacle == null or not is_instance_valid(obstacle):
		return {"vaulted": false, "blocked": false}

	var hit_normal: Vector3 = hit_info.get("hit_normal", -search_dir) as Vector3
	hit_normal.y = 0.0
	var vault_dir: Vector3 = search_dir
	if hit_normal.length_squared() > 0.01:
		# Alinear ligeramente el cruce con la cara del objeto para no rozar esquinas en diagonal extrema
		vault_dir = (search_dir * 0.65 + (-hit_normal.normalized()) * 0.35).normalized()

	var obs_size: Vector3 = _get_obstacle_box_size(obstacle)
	var top_y: float = obstacle.global_position.y + obs_size.y * 0.5
	var rel_top_h: float = top_y - owner_body.global_position.y
	if rel_top_h < 0.25 or rel_top_h > 1.38:
		return {"vaulted": false, "blocked": true, "obstacle": obstacle, "dir": vault_dir}

	# Elegir estilo de Parkour fluido ANTES de calcular la curva para ajustar el roce exacto con la caja (cero "volar" alto)
	var local_vdir: Vector3 = obstacle.global_transform.basis.inverse() * vault_dir
	var half_span: float = (
		absf(local_vdir.x) * obs_size.x * 0.5
		+ absf(local_vdir.z) * obs_size.z * 0.5
	)
	var facing_dot: float = fwd.dot(vault_dir)
	var side_dot: float = right_dir.dot(vault_dir)
	var planar_speed: float = Vector2(owner_body.velocity.x, owner_body.velocity.z).length()
	var style: StringName = _choose_parkour_style(facing_dot, side_dot, planar_speed, half_span * 2.0, from_dodge, is_sprinting_in)

	var to_center: Vector3 = obstacle.global_position - owner_body.global_position
	to_center.y = 0.0
	var dist_to_center: float = maxf(0.35, to_center.dot(vault_dir))
	var far_travel: float = clampf(dist_to_center + half_span + 0.56, 1.55, 3.00)

	# Altura pegada a la superficie de la caja (los pies/manos/cadera apoyan y rozan la tapa sin levitar arriba)
	var apex_h: float = maxf(0.34, rel_top_h - 0.08)
	var duration: float = 0.42
	match style:
		&"parkour_speed_vault_l", &"parkour_speed_vault_r":
			apex_h = maxf(0.34, rel_top_h - 0.08)
			duration = 0.38
		&"parkour_kong_vault":
			apex_h = maxf(0.38, rel_top_h - 0.04)
			duration = 0.43
		&"parkour_combat_roll":
			apex_h = maxf(0.30, rel_top_h - 0.14)
			duration = 0.50
		&"parkour_side_slide_l", &"parkour_side_slide_r":
			apex_h = maxf(0.26, rel_top_h - 0.18)
			duration = 0.40
		&"parkour_back_vault":
			apex_h = maxf(0.32, rel_top_h - 0.12)
			duration = 0.52

	var start_pos: Vector3 = owner_body.global_position
	# El vértice de Bézier cuadrática (2x altura efectiva al punto medio) se calibra para que el cuerpo roce la tapa real
	var apex_pos: Vector3 = start_pos + vault_dir * (dist_to_center * 0.94) + Vector3(0.0, apex_h * 1.45, 0.0)
	var end_pos: Vector3 = start_pos + vault_dir * far_travel

	# Verificar físicamente que el aterrizaje esté despejado y tenga suelo debajo
	var landing_check: Dictionary = _validate_vault_landing(obstacle, start_pos + vault_dir * dist_to_center + Vector3(0.0, rel_top_h + 0.25, 0.0), end_pos, start_pos.y)
	if not bool(landing_check.get("valid", false)):
		return {"vaulted": false, "blocked": true, "obstacle": obstacle, "dir": vault_dir}
	end_pos.y = float(landing_check.get("ground_y", start_pos.y))

	is_vaulting = true
	active_vault_style = style
	_vault_obstacle = obstacle
	_vault_start_pos = start_pos
	_vault_apex_pos = apex_pos
	_vault_end_pos = end_pos
	_vault_dir = vault_dir
	_vault_elapsed = 0.0
	_vault_total_duration = duration
	_vault_push_reacted = false
	_vault_uses_ledge_ik = false
	_vault_catch_sfx_done = false
	_vault_pull_sfx_done = false
	_vault_start_yaw = visual_root.rotation.y if visual_root != null else owner_body.rotation.y
	_vault_keep_combat_facing = (style == &"parkour_back_vault" or style == &"parkour_side_slide_l" or style == &"parkour_side_slide_r")
	if _vault_keep_combat_facing:
		_vault_target_yaw = _vault_start_yaw
	else:
		_vault_target_yaw = atan2(-vault_dir.x, -vault_dir.z)

	if obstacle is PhysicsBody3D:
		owner_body.add_collision_exception_with(obstacle as PhysicsBody3D)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(style, duration)

	# Conceder i-frames breves al hacer parkour en combate para esquivar golpes saltando cajas
	var dodge_c: AdaptiveDodgeComponent = owner_body.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
	if dodge_c != null:
		dodge_c.is_evade_iframe_active = true

	SoundManager.play_sfx_3d(&"dodge_slip", start_pos + Vector3(0.0, 1.0, 0.0), 0.5, 1.04, 90)
	SoundManager.play_sfx_3d(&"exert_light", start_pos + Vector3(0.0, 1.45, 0.0), -1.2, 1.0, 180)

	vault_started.emit(obstacle)
	return {"vaulted": true, "blocked": false, "style": style, "obstacle": obstacle, "duration": duration}


## Detecta cualquier superficie caminable, cornisa o borde de pared elevado delante del personaje (escaneo directo top-down + borde):
## - Nivel 1 (`0.14m .. 0.62m`): paso ágil con pies (`parkour_step_up`, automático al caminar o con `[Shift]`).
## - Nivel 2 (`0.62m .. 1.15m`): apoyo rápido de manos sobre el borde y rodilla (`parkour_mantle_low`, con IK de manos).
## - Nivel 3 (`1.15m .. 1.72m`): salto y agarre rápido de borde + dominada (`parkour_mantle_high`, con IK de manos).
## - Nivel 4 (`1.72m .. 3.20m`): patada de muro + agarre rápido de cornisa a 2 manos + escalada y acomodo (`parkour_cornice_climb`, exige `[Shift]`).
func try_platform_mantle(preferred_world_dir: Vector3 = Vector3.ZERO, allow_high_climb: bool = true) -> Dictionary:
	if owner_body == null or is_vaulting or is_interacting_env:
		return {"climbed": false}
	var world: World3D = owner_body.get_world_3d()
	if world == null or world.direct_space_state == null:
		return {"climbed": false}
	var space: PhysicsDirectSpaceState3D = world.direct_space_state

	var search_dir: Vector3 = Vector3(preferred_world_dir.x, 0.0, preferred_world_dir.z)
	if search_dir.length_squared() < 0.01:
		search_dir = _get_forward_dir()
	else:
		search_dir = search_dir.normalized()
	var right_dir: Vector3 = search_dir.cross(Vector3.UP).normalized()

	var mask: int = _get_parkour_collision_mask()
	var max_rise: float = 2.95 if allow_high_climb else 1.12
	var min_rise: float = 0.14
	var base_y: float = owner_body.global_position.y

	# Escaneo directo de superficie caminable / cornisa delante del personaje
	var probe_dists: Array[float] = [0.48, 0.78, 1.08, 1.38]
	var lat_offsets: Array[float] = [0.0, 0.22, -0.22]
	var best_hit: Dictionary = {}
	var best_dist: float = 999.0
	var best_rise: float = 0.0

	for pd: float in probe_dists:
		for lat: float in lat_offsets:
			var sample_xz: Vector3 = owner_body.global_position + search_dir * pd + right_dir * lat
			var ray_from: Vector3 = Vector3(sample_xz.x, base_y + max_rise + 0.36, sample_xz.z)
			var ray_to: Vector3 = Vector3(sample_xz.x, base_y + min_rise - 0.04, sample_xz.z)
			var q_down: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_from, ray_to, mask)
			q_down.exclude = [owner_body.get_rid()]
			var h: Dictionary = space.intersect_ray(q_down)
			if h.is_empty():
				continue
			var col_obj: Object = h.get("collider", null)
			if not (col_obj is StaticBody3D):
				continue
			var col_body: StaticBody3D = col_obj as StaticBody3D
			if not _is_collider_climbable(col_body):
				continue
			var nrm: Vector3 = h.get("normal", Vector3.UP) as Vector3
			if nrm.y < 0.72:
				continue
			var hp: Vector3 = h["position"] as Vector3
			var rise_c: float = hp.y - base_y
			if rise_c < min_rise or rise_c > max_rise:
				continue

			# Rechazar muros finos / barandillas: exigir profundidad caminable real >= 0.44m detrás del borde
			var depth_pt: Vector3 = hp + search_dir * 0.42
			var q_depth: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				depth_pt + Vector3(0.0, 0.38, 0.0),
				depth_pt - Vector3(0.0, 0.35, 0.0),
				1
			)
			q_depth.exclude = [owner_body.get_rid()]
			var h_depth: Dictionary = space.intersect_ray(q_depth)
			if h_depth.is_empty():
				continue
			var depth_col: Object = h_depth.get("collider", null)
			if depth_col is StaticBody3D and not _is_collider_climbable(depth_col as StaticBody3D):
				continue
			if (h_depth.get("normal", Vector3.UP) as Vector3).y < 0.70 or absf((h_depth["position"] as Vector3).y - hp.y) > 0.24:
				continue

			# Verificar espacio libre (headroom) encima del punto de aterrizaje para no atravesar techos ni muros cerrados
			var q_head: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				hp + Vector3(0.0, 0.14, 0.0),
				hp + Vector3(0.0, 1.76, 0.0),
				mask
			)
			q_head.exclude = [owner_body.get_rid()]
			if not space.intersect_ray(q_head).is_empty():
				continue

			# Verificar que no haya pared, techo ni barrera invisible bloqueando el acceso al borde (a dos alturas)
			var clear_y: float = maxf(base_y + 1.38, hp.y + 0.55)
			var q_path: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				Vector3(owner_body.global_position.x, clear_y, owner_body.global_position.z),
				Vector3(hp.x, clear_y, hp.z),
				mask
			)
			q_path.exclude = [owner_body.get_rid()]
			if not space.intersect_ray(q_path).is_empty():
				continue

			var q_head_path: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				Vector3(owner_body.global_position.x, hp.y + 1.35, owner_body.global_position.z),
				Vector3(hp.x, hp.y + 1.35, hp.z),
				mask
			)
			q_head_path.exclude = [owner_body.get_rid()]
			if not space.intersect_ray(q_head_path).is_empty():
				continue

			# Comprobar que la cápsula real del jugador cabe sin solapar muros ni barreras arriba de la plataforma
			var test_land: Vector3 = Vector3(depth_pt.x, (h_depth["position"] as Vector3).y + 0.04, depth_pt.z)
			if not _is_capsule_clear_at(space, test_land, mask, [owner_body.get_rid()], 0.34, 1.66):
				continue

			var horiz_d: float = Vector2(hp.x - owner_body.global_position.x, hp.z - owner_body.global_position.z).length()
			if horiz_d < best_dist:
				best_dist = horiz_d
				best_hit = h
				best_rise = rise_c
		if not best_hit.is_empty():
			break

	if best_hit.is_empty():
		return {"climbed": false}

	var hit_col: StaticBody3D = best_hit["collider"] as StaticBody3D
	var top_pos: Vector3 = best_hit["position"] as Vector3
	var rise: float = best_rise
	var climb_dir: Vector3 = Vector3(top_pos.x - owner_body.global_position.x, 0.0, top_pos.z - owner_body.global_position.z)
	climb_dir = climb_dir.normalized() if climb_dir.length_squared() > 0.001 else search_dir

	# Localizar con precisión el filo exacto de la cornisa/pared justo debajo de `top_pos.y` para clavar las manos con IK
	var wall_out_normal: Vector3 = -climb_dir
	var lip_world: Vector3 = Vector3(top_pos.x, top_pos.y, top_pos.z) - climb_dir * 0.06
	var edge_probe_y: float = top_pos.y - minf(0.14, rise * 0.45)
	var q_edge: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(owner_body.global_position.x, edge_probe_y, owner_body.global_position.z),
		Vector3(top_pos.x, edge_probe_y, top_pos.z) + climb_dir * 0.25,
		1
	)
	q_edge.exclude = [owner_body.get_rid()]
	var edge_hit: Dictionary = space.intersect_ray(q_edge)
	if not edge_hit.is_empty():
		var eh_pos: Vector3 = edge_hit["position"] as Vector3
		var eh_nrm: Vector3 = edge_hit.get("normal", -climb_dir) as Vector3
		var flat_en: Vector3 = Vector3(eh_nrm.x, 0.0, eh_nrm.z)
		if flat_en.length_squared() > 0.02:
			wall_out_normal = flat_en.normalized()
			climb_dir = -wall_out_normal
		lip_world = Vector3(eh_pos.x, top_pos.y, eh_pos.z) + climb_dir * 0.05

	var ledge_right: Vector3 = climb_dir.cross(Vector3.UP).normalized()

	# Empujar el punto de aterrizaje 0.34m hacia adentro del techo/plataforma (si hay superficie firme)
	var inward_pos: Vector3 = lip_world + climb_dir * 0.34
	var q_in: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		inward_pos + Vector3(0.0, 0.45, 0.0),
		inward_pos - Vector3(0.0, 0.55, 0.0),
		1
	)
	q_in.exclude = [owner_body.get_rid()]
	var in_hit: Dictionary = space.intersect_ray(q_in)
	var end_pos: Vector3 = top_pos + Vector3(0.0, 0.02, 0.0)
	if not in_hit.is_empty() and (in_hit.get("normal", Vector3.UP) as Vector3).y >= 0.65:
		var ihp: Vector3 = in_hit["position"] as Vector3
		if absf(ihp.y - top_pos.y) < 0.35:
			end_pos = ihp + Vector3(0.0, 0.02, 0.0)

	# Validación final de cápsula en el destino exacto (evita incrustar al jugador dentro de paredes/techos)
	if not _is_capsule_clear_at(space, end_pos, mask, [owner_body.get_rid()], 0.34, 1.66):
		return {"climbed": false}

	var style: StringName
	var duration: float
	var stamina_cost: float
	var is_high: bool = false
	var use_ledge_ik: bool = false
	var hang_drop: float = 0.52
	if rise <= 0.62:
		style = &"parkour_step_up"
		duration = clampf(0.20 + (rise - 0.14) * 0.24, 0.20, 0.32)
		stamina_cost = 0.0
	elif rise <= 1.15:
		style = &"parkour_mantle_low"
		duration = clampf(0.36 + (rise - 0.62) * 0.24, 0.36, 0.49)
		stamina_cost = 4.5
		use_ledge_ik = true
		hang_drop = 0.56
	elif rise <= 1.72:
		is_high = true
		style = &"parkour_mantle_high"
		duration = clampf(0.50 + (rise - 1.15) * 0.28, 0.50, 0.68)
		stamina_cost = 8.5
		use_ledge_ik = true
		hang_drop = 0.94
	else:
		is_high = true
		style = &"parkour_cornice_climb"
		duration = clampf(0.66 + (rise - 1.72) * 0.20, 0.66, 0.94)
		stamina_cost = 12.5
		use_ledge_ik = true
		hang_drop = 1.24

	var start_pos: Vector3 = owner_body.global_position
	var hang_xz: Vector3 = Vector3(lip_world.x, 0.0, lip_world.z) - climb_dir * 0.42
	var hang_y: float = maxf(start_pos.y + 0.10, top_pos.y - hang_drop)
	var hang_pos: Vector3 = Vector3(hang_xz.x, hang_y, hang_xz.z)
	var mid_xz: Vector3 = start_pos.lerp(end_pos, 0.52)
	var apex_pos: Vector3 = Vector3(mid_xz.x, end_pos.y + (0.16 if is_high else (0.12 if rise > 0.62 else 0.07)), mid_xz.z)

	is_vaulting = true
	active_vault_style = style
	_vault_obstacle = hit_col
	_vault_start_pos = start_pos
	_vault_hang_pos = hang_pos
	_vault_apex_pos = apex_pos
	_vault_end_pos = end_pos
	_vault_dir = climb_dir
	_vault_elapsed = 0.0
	_vault_total_duration = duration
	_vault_push_reacted = false
	_vault_uses_ledge_ik = use_ledge_ik
	_vault_ledge_grip_l = lip_world - ledge_right * 0.24
	_vault_ledge_grip_r = lip_world + ledge_right * 0.24
	_vault_ledge_normal = (Vector3.UP * 0.72 + wall_out_normal * 0.69).normalized()
	_vault_catch_sfx_done = false
	_vault_pull_sfx_done = false
	_vault_start_yaw = visual_root.rotation.y if visual_root != null else owner_body.rotation.y
	_vault_keep_combat_facing = false
	_vault_target_yaw = atan2(-climb_dir.x, -climb_dir.z)

	owner_body.add_collision_exception_with(hit_col)

	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(style, duration)

	if style == &"parkour_cornice_climb":
		SoundManager.play_sfx_3d(&"parkour_wall_kick", start_pos + climb_dir * 0.35 + Vector3(0.0, 0.85, 0.0), -1.5, 1.02, 70)
	elif is_high:
		SoundManager.play_sfx_3d(&"parkour_wall_kick", start_pos + climb_dir * 0.30 + Vector3(0.0, 0.75, 0.0), -3.2, 1.08, 70)
	elif rise > 0.62:
		SoundManager.play_sfx_3d(&"parkour_ledge_grab", top_pos, -3.5, 1.06, 70)
	else:
		SoundManager.play_sfx_3d(&"parkour_land_dry", top_pos, -4.5, 1.12, 70)

	vault_started.emit(hit_col)
	return {
		"climbed": true,
		"is_high": is_high,
		"rise": rise,
		"stamina_cost": stamina_cost,
		"style": style,
		"duration": duration,
	}


func _choose_parkour_style(
	facing_dot: float,
	side_dot: float,
	planar_speed: float,
	obstacle_depth: float,
	from_dodge: bool,
	is_sprinting_in: bool
) -> StringName:
	_vault_style_cycle += 1

	# 1. DE ESPALDAS AL OBJETO -> Back-Vault (se monta atrás y gira/rueda hacia atrás mirando al combate)
	if facing_dot < -0.32:
		return &"parkour_back_vault"

	# 2. LATERAL / ESQUIVE DE COSTADO -> Deslizamiento lateral fluido de cadera (Lazy/Side Slide)
	if absf(side_dot) > 0.52:
		return &"parkour_side_slide_r" if side_dot > 0.0 else &"parkour_side_slide_l"

	# 3. BARRIDO / SHIFT FRONTAL -> Alterna Voltereta 360° (Combat Roll), Kong Vault a 2 manos y Speed Vault a 1 mano
	if from_dodge:
		var pick_shift: int = _vault_style_cycle % 4
		match pick_shift:
			0, 2:
				return &"parkour_combat_roll"
			1:
				return &"parkour_kong_vault"
			_:
				return &"parkour_speed_vault_r" if side_dot >= 0.0 else &"parkour_speed_vault_l"

	# 4. CARRERA O CAJA ANCHA -> Kong Vault (2 manos), Combat Roll o Speed Vault dinámico
	if is_sprinting_in or planar_speed > 2.25 or obstacle_depth > 1.35:
		var pick_fast: int = _vault_style_cycle % 3
		if pick_fast == 0:
			return &"parkour_kong_vault"
		if pick_fast == 1:
			return &"parkour_combat_roll"
		return &"parkour_speed_vault_r" if side_dot >= 0.0 else &"parkour_speed_vault_l"

	# 5. NORMAL / EXPLORACIÓN -> Variedad orgánica entre Speed Vault (izq/der), Kong y Roll
	var pick: int = _vault_style_cycle % 4
	match pick:
		0:
			return &"parkour_speed_vault_r"
		1:
			return &"parkour_kong_vault"
		2:
			return &"parkour_speed_vault_l"
		_:
			return &"parkour_combat_roll"


func _step_active_vault(delta: float) -> void:
	if owner_body == null:
		is_vaulting = false
		return

	_vault_elapsed += delta
	var u: float = clampf(_vault_elapsed / maxf(0.10, _vault_total_duration), 0.0, 1.0)
	var next_pos: Vector3
	var driver: HumanoidSkeletonDriver = _get_humanoid_driver()

	if _vault_uses_ledge_ik:
		# Trayectoria biomecánica real en 3 fases para escalar muros/cornisas SIN atravesar el bloque:
		# 0.00..0.28 Impulso vertical / patada de pared hasta colgarse/agarrar el borde con las 2 manos
		# 0.28..0.72 Dominada explosiva (muscle-up): sube verticalmente el torso y monta la rodilla sobre el borde
		# 0.72..1.00 Soltado de manos, apoyo de pies arriba y acomodo firme de postura
		var top_lip_pos: Vector3 = Vector3(_vault_hang_pos.x, _vault_end_pos.y + 0.04, _vault_hang_pos.z).lerp(_vault_end_pos, 0.42)
		if u < 0.28:
			var p1: float = smoothstep(0.0, 1.0, u / 0.28)
			next_pos = _vault_start_pos.lerp(_vault_hang_pos, p1)
		elif u < 0.72:
			var p2: float = smoothstep(0.0, 1.0, (u - 0.28) / 0.44)
			var rise_y: float = lerpf(_vault_hang_pos.y, _vault_end_pos.y + 0.05, pow(p2, 0.78))
			var horiz_x: float = lerpf(_vault_hang_pos.x, top_lip_pos.x, pow(p2, 1.35))
			var horiz_z: float = lerpf(_vault_hang_pos.z, top_lip_pos.z, pow(p2, 1.35))
			next_pos = Vector3(horiz_x, rise_y, horiz_z)
		else:
			var p3: float = smoothstep(0.0, 1.0, (u - 0.72) / 0.28)
			next_pos = top_lip_pos.lerp(_vault_end_pos, p3)

		# IK exacto de ambas manos clavadas al borde 3D de la cornisa durante el agarre y la dominada!
		if driver != null:
			var grip_in: float = smoothstep(0.10, 0.20, u)
			var grip_out: float = 1.0 - smoothstep(0.66, 0.78, u)
			var hand_ik_w: float = clampf(grip_in * grip_out, 0.0, 1.0)
			if hand_ik_w > 0.01:
				driver.set_parkour_ledge_hand_ik(hand_ik_w, _vault_ledge_grip_l, hand_ik_w, _vault_ledge_grip_r, _vault_ledge_normal)
			else:
				driver.clear_parkour_ledge_hand_ik()

		# Sonido táctil limpio y seco de agarre de manos en cornisa + roce de subida (cero sonidos de combate ni chapoteo!)
		if not _vault_catch_sfx_done and u >= 0.16:
			_vault_catch_sfx_done = true
			var mid_grip: Vector3 = (_vault_ledge_grip_l + _vault_ledge_grip_r) * 0.5
			SoundManager.play_sfx_3d(&"parkour_ledge_grab", mid_grip, -1.8, 1.0, 75)
		if not _vault_pull_sfx_done and u >= 0.36:
			_vault_pull_sfx_done = true
			SoundManager.play_sfx_3d(&"parkour_climb_pull", next_pos + Vector3(0.0, 1.25, 0.0), -2.5, 1.0, 90)
			if active_vault_style == &"parkour_cornice_climb":
				SoundManager.play_sfx_3d(&"exert_light", next_pos + Vector3(0.0, 1.48, 0.0), -5.0, 0.96, 180)
	else:
		# Curva cuadrática suave para vaults / step-up
		var t: float = smoothstep(0.0, 1.0, u)
		var omt: float = 1.0 - t
		next_pos = (omt * omt) * _vault_start_pos + (2.0 * omt * t) * _vault_apex_pos + (t * t) * _vault_end_pos

	# Protección anti-clipping en vivo: nunca atravesar paredes sólidas ni barreras invisibles durante el salto/escalada
	var prev_pos: Vector3 = owner_body.global_position
	var world_v: World3D = owner_body.get_world_3d()
	if world_v != null and world_v.direct_space_state != null and prev_pos.distance_squared_to(next_pos) > 0.0004:
		var excl_v: Array[RID] = [owner_body.get_rid()]
		if _vault_obstacle != null and is_instance_valid(_vault_obstacle) and _vault_obstacle is CollisionObject3D:
			excl_v.append((_vault_obstacle as CollisionObject3D).get_rid())
		var seg_q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			prev_pos + Vector3(0.0, 1.05, 0.0),
			next_pos + Vector3(0.0, 1.05, 0.0),
			_get_parkour_collision_mask()
		)
		seg_q.exclude = excl_v
		if not world_v.direct_space_state.intersect_ray(seg_q).is_empty():
			_abort_active_vault(prev_pos)
			return

	owner_body.global_position = next_pos
	owner_body.velocity = _vault_dir * (3.2 if not _vault_uses_ledge_ik else 1.8)

	# Reacción física real de la caja justo cuando las manos/cadera se apoyan encima (u ~ 0.24)
	if not _vault_push_reacted and u >= 0.24:
		_vault_push_reacted = true
		if _vault_obstacle != null and is_instance_valid(_vault_obstacle):
			var obs_ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(_vault_obstacle)
			if obs_ctrl != null:
				var push_str: float = 1.35 if active_vault_style in [&"parkour_kong_vault", &"parkour_combat_roll"] else 1.0
				obs_ctrl.react_to_vault(_vault_dir, push_str)

	if visual_root != null and not _vault_keep_combat_facing:
		visual_root.rotation.y = lerp_angle(visual_root.rotation.y, _vault_target_yaw, clampf(16.0 * delta, 0.0, 1.0))

	if u >= 1.0:
		if driver != null:
			driver.clear_parkour_ledge_hand_ik()
		var finished_obs: Node3D = _vault_obstacle
		if finished_obs != null and is_instance_valid(finished_obs) and finished_obs is PhysicsBody3D:
			owner_body.remove_collision_exception_with(finished_obs as PhysicsBody3D)
		var dodge_c: AdaptiveDodgeComponent = owner_body.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
		if dodge_c != null:
			dodge_c.is_evade_iframe_active = false
		owner_body.global_position = _vault_end_pos
		# Conservar momento de parkour fluido al caer/acomodarse SOLO si el jugador realmente mantiene [Shift] presionado
		var hold_sprint: bool = false
		if owner_body.has_method(&"is_sprint_input_held"):
			hold_sprint = bool(owner_body.call(&"is_sprint_input_held"))
		else:
			hold_sprint = Input.is_action_pressed(&"sprint") and Input.is_physical_key_pressed(KEY_SHIFT) and Input.is_key_pressed(KEY_SHIFT)
		var exit_spd: float = (3.7 if not _vault_uses_ledge_ik else 2.5) if hold_sprint else (2.0 if not _vault_uses_ledge_ik else 0.9)
		owner_body.velocity = _vault_dir * exit_spd
		var land_anim: ProceduralStickmanAnimator = _get_stickman_animator()
		if land_anim != null:
			land_anim.notify_landing_impact(4.8 if _vault_uses_ledge_ik else 4.3)
		SoundManager.play_sfx_3d(&"parkour_land_dry" if _vault_uses_ledge_ik or active_vault_style == &"parkour_step_up" else &"footstep_wet", _vault_end_pos, -1.5, 0.96, 70)
		is_vaulting = false
		_vault_uses_ledge_ik = false
		active_vault_style = &""
		_vault_obstacle = null
		vault_finished.emit(finished_obs)


## Choque físico realista contra un obstáculo (cuando el otro lado está bloqueado o se golpea la caja en pleno dodge/carrera):
## el luchador amortigua/tropieza contra el mueble y la caja se desliza, sacude y puede incluso romperse.
func trigger_obstacle_bump(obstacle: Node3D, move_dir: Vector3, impact_strength: float = 1.0) -> bool:
	if owner_body == null or obstacle == null or not is_instance_valid(obstacle) or _bump_cooldown > 0.0:
		return false
	_bump_cooldown = 0.42

	var flat_dir: Vector3 = Vector3(move_dir.x, 0.0, move_dir.z)
	if flat_dir.length_squared() < 0.001:
		flat_dir = _get_forward_dir()
	else:
		flat_dir = flat_dir.normalized()

	var shattered: bool = false
	var obs_ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(obstacle)
	if obs_ctrl != null:
		shattered = obs_ctrl.apply_physical_impact(flat_dir, impact_strength, 26.0 * impact_strength)
	else:
		SoundManager.play_sfx_3d(&"wall_slam", obstacle.global_position + Vector3(0.0, 0.5, 0.0), -2.5, 1.05, 80)

	# Pequeño rebote físico y pose de tropiezo/apoyo contra el objeto
	owner_body.velocity.x = -flat_dir.x * (2.6 * clampf(impact_strength, 0.7, 1.4))
	owner_body.velocity.z = -flat_dir.z * (2.6 * clampf(impact_strength, 0.7, 1.4))
	var anim: ProceduralStickmanAnimator = _get_stickman_animator()
	if anim != null:
		anim.play_env_interaction(&"env_obstacle_bump", 0.28)
	SoundManager.play_sfx_3d(&"shove_impact", owner_body.global_position + Vector3(0.0, 0.95, 0.0), -2.2, 1.06, 90)
	obstacle_bumped.emit(obstacle, flat_dir, shattered)
	return true


func _get_obstacle_box_size(obstacle: Node3D) -> Vector3:
	if obstacle == null:
		return Vector3(1.2, 0.9, 1.2)
	var obs_ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(obstacle)
	if obs_ctrl != null:
		return obs_ctrl.box_size
	if obstacle.has_meta(&"env_box_size"):
		var sv: Variant = obstacle.get_meta(&"env_box_size")
		if sv is Vector3:
			return sv as Vector3
	for child: Node in obstacle.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			if cs.shape is BoxShape3D:
				return (cs.shape as BoxShape3D).size
	return Vector3(1.2, float(obstacle.get_meta(&"env_vault_height", 0.92)), 1.2)


func _abort_active_vault(safe_pos: Vector3) -> void:
	var driver: HumanoidSkeletonDriver = _get_humanoid_driver()
	if driver != null:
		driver.clear_parkour_ledge_hand_ik()
	if _vault_obstacle != null and is_instance_valid(_vault_obstacle) and _vault_obstacle is PhysicsBody3D and owner_body != null:
		owner_body.remove_collision_exception_with(_vault_obstacle as PhysicsBody3D)
	if owner_body != null:
		var dodge_c: AdaptiveDodgeComponent = owner_body.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
		if dodge_c != null:
			dodge_c.is_evade_iframe_active = false
		owner_body.global_position = safe_pos
		owner_body.velocity = Vector3.ZERO
	var finished_obs: Node3D = _vault_obstacle
	is_vaulting = false
	_vault_uses_ledge_ik = false
	active_vault_style = &""
	_vault_obstacle = null
	vault_finished.emit(finished_obs)


func _get_parkour_collision_mask() -> int:
	if owner_body != null and owner_body.is_in_group(&"player"):
		return LAYER_WORLD_AND_BLOCKER
	return 1


func _is_collider_climbable(col: StaticBody3D) -> bool:
	if col == null:
		return false
	if (
		col.is_in_group(GROUP_NO_CLIMB)
		or col.is_in_group(GROUP_BOUNDARY)
		or col.is_in_group(GROUP_PLAYER_BLOCKER)
		or col.is_in_group(GROUP_DOOR)
		or col.is_in_group(GROUP_LEDGE)
	):
		return false
	if (col.collision_layer & 64) != 0:
		return false
	if col.is_in_group(GROUP_PARKOUR_PLATFORM) or bool(col.get_meta(&"env_climbable", false)):
		return true
	# Los muros estructurales (`env_wall`) NO son escalables salvo que se marquen explícitamente como `env_climbable`
	if col.is_in_group(GROUP_WALL):
		return false
	return true


func _is_capsule_clear_at(
	space: PhysicsDirectSpaceState3D,
	foot_pos: Vector3,
	mask: int,
	excl: Array[RID],
	radius: float = 0.34,
	height: float = 1.66
) -> bool:
	if space == null:
		return true
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = radius
	cap.height = height
	var sq: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	sq.shape = cap
	sq.transform = Transform3D(Basis.IDENTITY, foot_pos + Vector3(0.0, height * 0.5 + 0.08, 0.0))
	sq.collision_mask = mask
	sq.exclude = excl
	sq.collide_with_areas = false
	sq.collide_with_bodies = true
	return space.intersect_shape(sq, 2).is_empty()


func _validate_vault_landing(obstacle: Node3D, apex_pos: Vector3, end_pos: Vector3, start_y: float) -> Dictionary:
	if owner_body == null:
		return {"valid": false}
	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	if space == null:
		return {"valid": true, "ground_y": start_y}

	var mask: int = _get_parkour_collision_mask()
	var excl: Array[RID] = [owner_body.get_rid()]
	if obstacle is CollisionObject3D:
		excl.append((obstacle as CollisionObject3D).get_rid())

	# 0. Comprobar que el tramo directo desde el pecho del jugador hacia el aterrizaje no atraviese un muro o barrera
	var q_direct: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		owner_body.global_position + Vector3(0.0, 1.32, 0.0),
		end_pos + Vector3(0.0, 1.32, 0.0),
		mask
	)
	q_direct.exclude = excl
	if not space.intersect_ray(q_direct).is_empty():
		return {"valid": false}

	# 1. Comprobar que el arco superior hacia la zona de aterrizaje no golpea una pared/puerta/barrera
	var q_arc: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		apex_pos + Vector3(0.0, 0.35, 0.0),
		end_pos + Vector3(0.0, 0.95, 0.0),
		mask
	)
	q_arc.exclude = excl
	if not space.intersect_ray(q_arc).is_empty():
		return {"valid": false}

	# 2. Comprobar que el punto de aterrizaje no esté pegado dentro de un muro u otra caja
	var q_low: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		apex_pos + Vector3(0.0, 0.15, 0.0),
		end_pos + Vector3(0.0, 0.35, 0.0),
		mask
	)
	q_low.exclude = excl
	if not space.intersect_ray(q_low).is_empty():
		return {"valid": false}

	# 3. Comprobar que exista suelo firme bajo `end_pos` (sin saltar al vacío)
	var q_floor: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		end_pos + Vector3(0.0, 1.0, 0.0),
		end_pos - Vector3(0.0, 1.35, 0.0),
		1
	)
	q_floor.exclude = excl
	var floor_hit: Dictionary = space.intersect_ray(q_floor)
	if floor_hit.is_empty():
		return {"valid": false}
	var gy: float = (floor_hit["position"] as Vector3).y
	if absf(gy - start_y) > 0.85:
		return {"valid": false}

	# 4. Verificación 3D real de cápsula libre en el aterrizaje (cero clipping contra paredes/esquinas)
	var land_foot: Vector3 = Vector3(end_pos.x, gy + 0.02, end_pos.z)
	if not _is_capsule_clear_at(space, land_foot, mask, excl, 0.34, 1.62):
		return {"valid": false}
	return {"valid": true, "ground_y": gy}


## Evalúa colisiones del último `move_and_slide()` cuando el dueño recibe knockback, tambaleo o desequilibrio.
## Soporta: Puertas (`env_door`), Paredes (`env_wall`), Obstáculos (`env_low_obstacle`), Props físicos y Choque dominó entre luchadores.
func check_knockback_environment_collision(knockback_speed: float, knockback_dir: Vector3 = Vector3.ZERO) -> Dictionary:
	if owner_body == null or knockback_speed < 1.30:
		return {"hit": false}

	var impact_scale: float = clampf(knockback_speed / 4.8, 0.55, 1.55)
	var impact_dir: Vector3 = Vector3(knockback_dir.x, 0.0, knockback_dir.z)
	impact_dir = impact_dir.normalized() if impact_dir.length_squared() > 0.01 else -_get_forward_dir()

	var count: int = owner_body.get_slide_collision_count()
	for i: int in range(count):
		var col: KinematicCollision3D = owner_body.get_slide_collision(i)
		var collider: Object = col.get_collider()
		if not (collider is Node):
			continue
		var col_node: Node = collider as Node
		var col_n: Vector3 = col.get_normal()
		var col_p: Vector3 = col.get_position()
		var flat_n: Vector3 = Vector3(col_n.x, 0.0, col_n.z)
		flat_n = flat_n.normalized() if flat_n.length_squared() > 0.01 else -impact_dir

		# 1. PUERTA INTERACTIVA (`env_door`): la puerta se azota/abre violentamente al chocar el cuerpo
		if col_node.is_in_group(GROUP_DOOR):
			var door_ctrl: InteractiveDoor = _resolve_door_controller(col_node)
			if door_ctrl != null:
				door_ctrl.slam_with_body(owner_body, impact_dir, impact_scale * 1.15)
			var hp_door: float = float(col_node.get_meta(&"env_damage_bonus", 12.0)) * clampf(impact_scale, 0.65, 1.35)
			var st_door: float = float(col_node.get_meta(&"env_structure_bonus", 32.0)) * clampf(impact_scale, 0.72, 1.35)
			wall_slam_occurred.emit(owner_body, col_node, hp_door, st_door)
			return {
				"hit": true,
				"group": GROUP_DOOR,
				"hp_bonus": hp_door,
				"structure_bonus": st_door,
				"node": col_node,
				"wall_normal": flat_n,
				"hit_pos": col_p,
				"impact_speed": knockback_speed,
				"hard_slam": knockback_speed >= 3.0,
			}

		# 2. PARED / COLUMNA / BARANDILLA (`env_wall` o cualquier muro sólido vertical en Capa 1)
		var is_solid_vertical_wall: bool = (
			col_node.is_in_group(GROUP_WALL)
			or (
				col_node is StaticBody3D
				and (((col_node as StaticBody3D).collision_layer & 1) != 0)
				and absf(col_n.y) < 0.45
				and not col_node.is_in_group(GROUP_LOW_OBSTACLE)
				and impact_dir.dot(-flat_n) > 0.22
			)
		)
		if is_solid_vertical_wall:
			var hp_bonus: float = float(col_node.get_meta(&"env_damage_bonus", default_wall_hp_bonus)) * clampf(impact_scale, 0.55, 1.35)
			var st_bonus: float = float(col_node.get_meta(&"env_structure_bonus", default_wall_structure_bonus)) * clampf(impact_scale, 0.68, 1.35)
			wall_slam_occurred.emit(owner_body, col_node, hp_bonus, st_bonus)
			return {
				"hit": true,
				"group": GROUP_WALL,
				"hp_bonus": hp_bonus,
				"structure_bonus": st_bonus,
				"node": col_node,
				"wall_normal": flat_n,
				"hit_pos": col_p,
				"impact_speed": knockback_speed,
				"hard_slam": knockback_speed >= 3.0,
			}

		# 3. OBSTÁCULO / MOBILIARIO (`env_low_obstacle`): choque físico real con caja, mesa o radiador (se mueve, astilla y puede romperse!)
		if col_node.is_in_group(GROUP_LOW_OBSTACLE):
			var shattered_obs: bool = false
			var obs_ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(col_node)
			if obs_ctrl != null:
				shattered_obs = obs_ctrl.apply_physical_impact(impact_dir, impact_scale * 1.35, 38.0 * impact_scale)
			var hp_obs: float = (10.0 if shattered_obs else 6.0) * clampf(impact_scale, 0.6, 1.35)
			var st_bonus_obs: float = (float(col_node.get_meta(&"env_structure_bonus", default_obstacle_structure_bonus)) + (12.0 if shattered_obs else 0.0)) * clampf(impact_scale, 0.7, 1.35)
			wall_slam_occurred.emit(owner_body, col_node, hp_obs, st_bonus_obs)
			return {
				"hit": true,
				"group": GROUP_LOW_OBSTACLE,
				"hp_bonus": hp_obs,
				"structure_bonus": st_bonus_obs,
				"node": col_node,
				"wall_normal": flat_n,
				"hit_pos": col_p,
				"impact_speed": knockback_speed,
				"hard_slam": knockback_speed >= 3.0 or shattered_obs,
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
				"wall_normal": flat_n,
				"hit_pos": col_p,
				"impact_speed": knockback_speed,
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
				"wall_normal": flat_n,
				"hit_pos": col_p,
				"impact_speed": knockback_speed,
				"hard_slam": false,
			}

	# 6. RESPALDO POR RAYCAST DE PROXIMIDAD: si el luchador ya estaba pegado a una pared al recibir el golpe potente,
	# garantizar rebote físico y micro-stun inmediato aunque la cápsula ya estuviera rozando el muro.
	var world: World3D = owner_body.get_world_3d()
	if world != null and world.direct_space_state != null:
		var ray_orig: Vector3 = owner_body.global_position + Vector3(0.0, 1.05, 0.0)
		var q_wall: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(ray_orig, ray_orig + impact_dir * 0.62, 1)
		q_wall.exclude = [owner_body.get_rid()]
		var hit_w: Dictionary = world.direct_space_state.intersect_ray(q_wall)
		if not hit_w.is_empty():
			var w_n: Vector3 = hit_w["normal"] as Vector3
			if absf(w_n.y) < 0.45:
				var flat_wn: Vector3 = Vector3(w_n.x, 0.0, w_n.z).normalized()
				var hit_col: Object = hit_w.get("collider", null)
				var hit_node: Node = hit_col as Node if hit_col is Node else null
				var hp_b: float = default_wall_hp_bonus * clampf(impact_scale, 0.55, 1.35)
				var st_b: float = default_wall_structure_bonus * clampf(impact_scale, 0.68, 1.35)
				if hit_node != null and hit_node.is_in_group(GROUP_DOOR):
					var d_ctrl: InteractiveDoor = _resolve_door_controller(hit_node)
					if d_ctrl != null:
						d_ctrl.slam_with_body(owner_body, impact_dir, impact_scale * 1.15)
				if hit_node != null:
					wall_slam_occurred.emit(owner_body, hit_node, hp_b, st_b)
				return {
					"hit": true,
					"group": GROUP_WALL,
					"hp_bonus": hp_b,
					"structure_bonus": st_b,
					"node": hit_node,
					"wall_normal": flat_wn,
					"hit_pos": hit_w["position"] as Vector3,
					"impact_speed": knockback_speed,
					"hard_slam": knockback_speed >= 3.0,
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


## Busca un objeto pequeño arrojable (`env_throwable`) adyacente a la pelea para usarlo dentro de un contraataque `[E]`.
func find_adjacent_counter_prop(defender_pos: Vector3, attacker_pos: Vector3, max_dist: float = 2.15) -> ThrowableProp:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var mid_pos: Vector3 = (defender_pos + attacker_pos) * 0.5
	var best: ThrowableProp = null
	var best_d: float = max_dist
	for node: Node in tree.get_nodes_in_group(GROUP_THROWABLE):
		if not (node is ThrowableProp):
			continue
		var prop: ThrowableProp = node as ThrowableProp
		if not prop.can_be_thrown() or prop.is_thrown_weapon:
			continue
		if absf(prop.global_position.y - defender_pos.y) > 1.35:
			continue
		var d: float = minf(defender_pos.distance_to(prop.global_position), mid_pos.distance_to(prop.global_position))
		if d < best_d:
			best_d = d
			best = prop
	return best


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
			if absf(prop.global_position.y - owner_body.global_position.y) > 1.35:
				continue
			var d_sq: float = owner_body.global_position.distance_squared_to(prop.global_position)
			if d_sq < best_dist_sq:
				best_dist_sq = d_sq
				best = prop
	return best


## Busca un objeto PEQUEÑO solo si está al alcance físico de la mano Y el mouse/cámara lo está apuntando con la vista.
func find_aimed_small_prop(cam_origin: Vector3, cam_fwd: Vector3, max_radius: float) -> ThrowableProp:
	if owner_body == null or cam_fwd.length_squared() < 0.01:
		return null
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var fwd_n: Vector3 = cam_fwd.normalized()
	var best: ThrowableProp = null
	var best_score: float = -1.0
	for node: Node in tree.get_nodes_in_group(GROUP_THROWABLE):
		if not (node is ThrowableProp):
			continue
		var prop: ThrowableProp = node as ThrowableProp
		if not prop.can_be_thrown():
			continue
		var dist_player: float = owner_body.global_position.distance_to(prop.global_position)
		if dist_player > max_radius or absf(prop.global_position.y - owner_body.global_position.y) > 1.45:
			continue
		var to_p: Vector3 = (prop.global_position + Vector3(0.0, 0.14, 0.0)) - cam_origin
		var cam_d: float = to_p.length()
		if cam_d < 0.25:
			continue
		var aim_dot: float = (to_p / cam_d).dot(fwd_n)
		# Debe estar claramente dentro de la línea de vista del mouse (~26° de cono o < 0.42m del rayo)
		var perp_dist: float = (to_p - fwd_n * to_p.dot(fwd_n)).length()
		if aim_dot < 0.89 and perp_dist > 0.42:
			continue
		var score: float = aim_dot * 2.4 - dist_player * 0.45 - perp_dist * 0.8
		if score > best_score:
			best_score = score
			best = prop
	return best


## Busca un arma en el suelo/mesa solo si está al alcance físico Y el mouse/cámara la está apuntando.
func find_aimed_weapon(cam_origin: Vector3, cam_fwd: Vector3, max_radius: float) -> WeaponProp:
	if owner_body == null or cam_fwd.length_squared() < 0.01:
		return null
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var fwd_n: Vector3 = cam_fwd.normalized()
	var best: WeaponProp = null
	var best_score: float = -1.0
	for node: Node in tree.get_nodes_in_group(GROUP_WEAPON):
		if not (node is WeaponProp):
			continue
		var w: WeaponProp = node as WeaponProp
		if w.is_picked_up or w.is_reserved:
			continue
		var dist_player: float = owner_body.global_position.distance_to(w.global_position)
		if dist_player > max_radius:
			continue
		var to_w: Vector3 = (w.global_position + Vector3(0.0, 0.12, 0.0)) - cam_origin
		var cam_d: float = to_w.length()
		if cam_d < 0.25:
			continue
		var aim_dot: float = (to_w / cam_d).dot(fwd_n)
		var perp_dist: float = (to_w - fwd_n * to_w.dot(fwd_n)).length()
		if aim_dot < 0.88 and perp_dist > 0.48:
			continue
		var score: float = aim_dot * 2.4 - dist_player * 0.45 - perp_dist * 0.8
		if score > best_score:
			best_score = score
			best = w
	return best


## Encuentra un objeto MEDIANO (mesa o caja mediana) justo al frente al alcance de patada con `[Q]`.
func find_kickable_medium_obstacle(max_dist: float) -> InteractiveObstacle:
	if owner_body == null:
		return null
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var fwd: Vector3 = _get_forward_dir()
	var best: InteractiveObstacle = null
	var best_dist: float = max_dist
	for node: Node in tree.get_nodes_in_group(GROUP_LOW_OBSTACLE):
		var ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(node)
		if ctrl == null or ctrl.is_broken or ctrl.body == null:
			continue
		if ctrl.size_tier != InteractiveObstacle.SizeTier.MEDIUM or ctrl.kind == InteractiveObstacle.ObstacleKind.METAL_FIXTURE:
			continue
		var diff: Vector3 = ctrl.body.global_position - owner_body.global_position
		if absf(diff.y) > 1.15:
			continue
		var horiz_d: float = Vector2(diff.x, diff.z).length()
		var edge_d: float = maxf(0.0, horiz_d - maxf(ctrl.box_size.x, ctrl.box_size.z) * 0.45)
		if edge_d > best_dist:
			continue
		var flat_d: Vector3 = Vector3(diff.x, 0.0, diff.z).normalized()
		if flat_d.dot(fwd) < 0.35:
			continue
		best_dist = edge_d
		best = ctrl
	return best


## Devuelve `&"small"` o `&"medium"` si el jugador tiene un objeto pateable justo a distancia de pie `[Q]`.
func find_kickable_object_hint() -> StringName:
	var sp: ThrowableProp = find_nearest_throwable(throwable_kick_radius)
	if sp != null and sp.can_be_thrown() and (sp.global_position.y - owner_body.global_position.y) < 0.52:
		return &"small"
	if find_kickable_medium_obstacle(medium_obstacle_kick_radius) != null:
		return &"medium"
	return &""


## Encuentra una caja/objeto GRANDE (o mesa robusta) junto a un rival en combate para combinaciones de contraataque KO.
func find_nearby_large_combat_obstacle(center_pos: Vector3, max_dist: float = 2.75) -> InteractiveObstacle:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var best: InteractiveObstacle = null
	var best_score: float = 1e9
	for node: Node in tree.get_nodes_in_group(GROUP_LOW_OBSTACLE):
		var ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(node)
		if ctrl == null or ctrl.is_broken or ctrl.body == null:
			continue
		var diff: Vector3 = ctrl.body.global_position - center_pos
		if absf(diff.y) > 1.25:
			continue
		var horiz_d: float = Vector2(diff.x, diff.z).length()
		var edge_d: float = maxf(0.0, horiz_d - maxf(ctrl.box_size.x, ctrl.box_size.z) * 0.48)
		if edge_d > max_dist:
			continue
		# Priorizar objetos GRANDES (cajas pesadas/fijas) y luego mesas robustas si están pegadas al combate
		var tier_bias: float = 0.0 if ctrl.size_tier == InteractiveObstacle.SizeTier.LARGE else 0.55
		var score: float = edge_d + tier_bias
		if score < best_score:
			best_score = score
			best = ctrl
	return best


## Busca la mejor superficie cercana para agarrar y estampar a un rival (`table`, `crate`, `railing` o `wall`/`door`).
## Permite hacer estampados físicos con `[E]` en muchos lugares (paredes, pilares, mesas, cajas, barandales y puertas).
func find_environmental_slam_surface(center_pos: Vector3, prefer_dir: Vector3 = Vector3.ZERO, max_dist: float = 3.6) -> Dictionary:
	if owner_body == null:
		return {"found": false}
	var tree: SceneTree = get_tree()
	if tree == null:
		return {"found": false}

	var pref: Vector3 = Vector3(prefer_dir.x, 0.0, prefer_dir.z)
	pref = pref.normalized() if pref.length_squared() > 0.01 else _get_forward_dir()

	var best_score: float = 1e9
	var best_res: Dictionary = {"found": false}

	# 1. Mesas y Cajas Interactivas (`env_low_obstacle`)
	for node: Node in tree.get_nodes_in_group(GROUP_LOW_OBSTACLE):
		var ctrl: InteractiveObstacle = InteractiveObstacle.get_controller(node)
		if ctrl == null or ctrl.is_broken or ctrl.body == null:
			continue
		var diff: Vector3 = ctrl.body.global_position - center_pos
		if absf(diff.y) > 1.25:
			continue
		var flat: Vector3 = Vector3(diff.x, 0.0, diff.z)
		var horiz_d: float = flat.length()
		var dir_to: Vector3 = flat / maxf(0.01, horiz_d)
		var local_d: Vector3 = ctrl.body.global_transform.basis.inverse() * dir_to
		var half_ext: float = absf(local_d.x) * ctrl.box_size.x * 0.5 + absf(local_d.z) * ctrl.box_size.z * 0.5
		var edge_d: float = maxf(0.0, horiz_d - half_ext)
		if edge_d > max_dist:
			continue
		var align_bonus: float = clampf(dir_to.dot(pref), -1.0, 1.0) * 0.85
		var kind_str: String = "table" if ctrl.kind == InteractiveObstacle.ObstacleKind.INDUSTRIAL_TABLE else "crate"
		var score: float = edge_d - align_bonus - (0.35 if kind_str == "table" else 0.15)
		if score < best_score:
			best_score = score
			var contact_pt: Vector3 = ctrl.body.global_position - dir_to * half_ext
			contact_pt.y = center_pos.y
			best_res = {
				"found": true,
				"kind": kind_str,
				"node": ctrl.body,
				"obstacle": ctrl,
				"contact_point": contact_pt,
				"surface_normal": -dir_to,
				"top_y": ctrl.get_top_world_y(),
				"drive_dir": dir_to,
				"dist": edge_d,
			}

	# 2. Barandales y Bordes (`env_ledge`)
	for node_l: Node in tree.get_nodes_in_group(GROUP_LEDGE):
		if not (node_l is Node3D):
			continue
		var l3d: Node3D = node_l as Node3D
		var diff_l: Vector3 = l3d.global_position - center_pos
		if absf(diff_l.y) > 1.35:
			continue
		var flat_l: Vector3 = Vector3(diff_l.x, 0.0, diff_l.z)
		var d_l: float = flat_l.length()
		if d_l > max_dist + 0.5:
			continue
		var dir_l: Vector3 = flat_l / maxf(0.01, d_l)
		var align_l: float = clampf(dir_l.dot(pref), -1.0, 1.0) * 0.90
		var score_l: float = maxf(0.0, d_l - 0.5) - align_l - 0.28
		if score_l < best_score:
			best_score = score_l
			var contact_l: Vector3 = l3d.global_position - dir_l * 0.28
			contact_l.y = center_pos.y
			best_res = {
				"found": true,
				"kind": "railing",
				"node": l3d,
				"obstacle": null,
				"contact_point": contact_l,
				"surface_normal": -dir_l,
				"top_y": center_pos.y + 1.05,
				"drive_dir": dir_l,
				"dist": maxf(0.0, d_l - 0.3),
			}

	# 3. Paredes, Pilares y Puertas Interactivas (barrido radial de 8 direcciones sobre Capa 1)
	var world: World3D = owner_body.get_world_3d()
	if world != null and world.direct_space_state != null:
		var space: PhysicsDirectSpaceState3D = world.direct_space_state
		var probe_orig: Vector3 = center_pos + Vector3(0.0, 1.08, 0.0)
		var angles: Array[float] = [0.0, 35.0, -35.0, 75.0, -75.0, 120.0, -120.0, 180.0]
		for ang_deg: float in angles:
			var rdir: Vector3 = pref.rotated(Vector3.UP, deg_to_rad(ang_deg)).normalized()
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(probe_orig, probe_orig + rdir * max_dist, 1)
			q.exclude = [owner_body.get_rid()]
			var hit: Dictionary = space.intersect_ray(q)
			if hit.is_empty():
				continue
			var nrm: Vector3 = hit.get("normal", -rdir) as Vector3
			if absf(nrm.y) > 0.48:
				continue
			var col_obj: Object = hit.get("collider", null)
			if not (col_obj is Node3D):
				continue
			var col_n: Node3D = col_obj as Node3D
			if col_n.is_in_group(GROUP_LOW_OBSTACLE) or col_n.is_in_group(GROUP_LEDGE):
				continue
			var hp: Vector3 = hit["position"] as Vector3
			var flat_n: Vector3 = Vector3(nrm.x, 0.0, nrm.z)
			flat_n = flat_n.normalized() if flat_n.length_squared() > 0.01 else -rdir
			var d_w: float = Vector2(hp.x - center_pos.x, hp.z - center_pos.z).length()
			var drive_w: Vector3 = -flat_n
			var align_w: float = clampf(drive_w.dot(pref), -1.0, 1.0) * 0.90
			var score_w: float = d_w - align_w + 0.12
			if score_w < best_score:
				best_score = score_w
				var cp_w: Vector3 = Vector3(hp.x, center_pos.y, hp.z)
				best_res = {
					"found": true,
					"kind": "wall",
					"node": col_n,
					"obstacle": null,
					"contact_point": cp_w,
					"surface_normal": flat_n,
					"top_y": center_pos.y + 1.55,
					"drive_dir": drive_w,
					"dist": d_w,
				}

	return best_res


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
