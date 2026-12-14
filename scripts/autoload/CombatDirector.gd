extends Node
## Pilar D (Autoload): Director de Combate por Tokens de Ataque para peleas contra 8-9 enemigos simultáneos.
## Limita los atacantes concurrentes (máx. 2-3 tokens) mientras organiza al resto en un anillo radial
## manteniendo distancia, intimidando o buscando objetos arrojadizos (`env_throwable`) cercanos.

signal tokens_changed(active_tokens: int, max_tokens: int, total_enemies: int)
signal token_granted(enemy: FighterBase)
signal token_revoked(enemy: FighterBase)
signal tactical_assignment_updated(enemy: FighterBase, role: CombatEnums.EnemyTacticalRole, target_pos: Vector3, prop: ThrowableProp)
signal noise_emitted(world_pos: Vector3, radius: float, loudness: float, source_node: Node3D, noise_type: StringName)

@export var max_attack_tokens: int = 2
@export var token_hold_timeout_sec: float = 3.2
@export var post_attack_cooldown_sec: float = 1.65
@export var standby_ring_radius: float = 4.1
@export var outer_ring_radius: float = 5.4
@export var throwable_seek_radius: float = 8.5
@export var max_concurrent_throwable_seekers: int = 1

var player_target: FighterBase = null

var _registered_enemies: Array[FighterBase] = []
## enemy_instance_id -> expires_at_msec
var _token_holders: Dictionary = {}
## enemy_instance_id -> ready_at_msec
var _attack_cooldowns: Dictionary = {}
## enemy_instance_id -> FighterBase
var _enemy_by_id: Dictionary = {}
## enemy_instance_id -> CombatEnums.EnemyTacticalRole
var _roles: Dictionary = {}

var _director_tick: float = 0.0
var _ring_rotation_offset: float = 0.0


func _physics_process(delta: float) -> void:
	if player_target == null or not is_instance_valid(player_target):
		return
	if _registered_enemies.is_empty():
		return

	_ring_rotation_offset += delta * 0.22
	_director_tick -= delta
	if _director_tick <= 0.0:
		_director_tick = 0.22
		_update_director()


func set_player(player: FighterBase) -> void:
	player_target = player


## Emite un evento acústico 3D (pasos, carrera, caída, distracción de objeto) que escuchan los NPCs cercanos.
func emit_noise(
	world_pos: Vector3,
	radius: float,
	loudness: float,
	source_node: Node3D = null,
	noise_type: StringName = &"footstep"
) -> void:
	if radius <= 0.1 or loudness <= 0.01:
		return
	noise_emitted.emit(world_pos, radius, loudness, source_node, noise_type)


func set_max_tokens(count: int) -> void:
	max_attack_tokens = clampi(count, 1, 4)
	tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func register_enemy(enemy: FighterBase) -> void:
	if enemy == null or _registered_enemies.has(enemy):
		return
	_registered_enemies.append(enemy)
	var eid: int = enemy.get_instance_id()
	_enemy_by_id[eid] = enemy
	_roles[eid] = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
	if enemy.combat_component != null and not enemy.combat_component.died.is_connected(_on_enemy_died):
		enemy.combat_component.died.connect(_on_enemy_died)
	tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func unregister_enemy(enemy: FighterBase) -> void:
	if enemy == null:
		return
	var eid: int = enemy.get_instance_id()
	if not _registered_enemies.has(enemy) and not _enemy_by_id.has(eid):
		return
	if _token_holders.has(eid):
		_token_holders.erase(eid)
		token_revoked.emit(enemy)
	_attack_cooldowns.erase(eid)
	_roles.erase(eid)
	_enemy_by_id.erase(eid)
	_registered_enemies.erase(enemy)
	tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func has_attack_token(enemy: FighterBase) -> bool:
	if enemy == null:
		return false
	return _token_holders.has(enemy.get_instance_id())


func release_attack_token(enemy: FighterBase, custom_cooldown: float = -1.0) -> void:
	if enemy == null:
		return
	var eid: int = enemy.get_instance_id()
	var cd: float = custom_cooldown if custom_cooldown >= 0.0 else post_attack_cooldown_sec
	var target_until: int = Time.get_ticks_msec() + int(cd * 1000.0)
	_attack_cooldowns[eid] = maxi(int(_attack_cooldowns.get(eid, 0)), target_until)
	if _token_holders.has(eid):
		_token_holders.erase(eid)
		_roles[eid] = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
		token_revoked.emit(enemy)
		tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func set_enemy_attack_cooldown(enemy: FighterBase, cooldown_sec: float) -> void:
	if enemy == null or cooldown_sec <= 0.0:
		return
	var eid: int = enemy.get_instance_id()
	var target_until: int = Time.get_ticks_msec() + int(cooldown_sec * 1000.0)
	_attack_cooldowns[eid] = maxi(int(_attack_cooldowns.get(eid, 0)), target_until)
	if _token_holders.has(eid):
		_token_holders.erase(eid)
		_roles[eid] = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
		token_revoked.emit(enemy)
		tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func get_active_enemy_count() -> int:
	_prune_invalid_enemies()
	return _registered_enemies.size()


func get_active_token_count() -> int:
	return _token_holders.size()


func reset_encounter() -> void:
	_registered_enemies.clear()
	_token_holders.clear()
	_attack_cooldowns.clear()
	_enemy_by_id.clear()
	_roles.clear()
	tokens_changed.emit(0, max_attack_tokens, 0)


func _update_director() -> void:
	_prune_invalid_enemies()
	if _registered_enemies.is_empty():
		return

	var now_ms: int = Time.get_ticks_msec()

	# 1. Reclamar tokens expirados o de enemigos incapacitados (stun / estructura rota / wall slam)
	var expired_ids: Array[int] = []
	for eid_var: Variant in _token_holders.keys():
		var eid: int = int(eid_var)
		var enemy: FighterBase = _enemy_by_id.get(eid, null) as FighterBase
		if enemy == null or not _is_enemy_combat_capable(enemy) or now_ms >= int(_token_holders[eid]):
			expired_ids.append(eid)

	for eid: int in expired_ids:
		var enemy: FighterBase = _enemy_by_id.get(eid, null) as FighterBase
		_token_holders.erase(eid)
		_attack_cooldowns[eid] = now_ms + int(post_attack_cooldown_sec * 1000.0)
		if enemy != null:
			_roles[eid] = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE
			token_revoked.emit(enemy)

	# 2. Asignar tokens libres a los mejores candidatos (cercanía + arquetipo + sin cooldown)
	while _token_holders.size() < max_attack_tokens:
		var candidate: FighterBase = _pick_best_token_candidate(now_ms)
		if candidate == null:
			break
		var cid: int = candidate.get_instance_id()
		_token_holders[cid] = now_ms + int(token_hold_timeout_sec * 1000.0)
		_roles[cid] = CombatEnums.EnemyTacticalRole.ATTACKER
		token_granted.emit(candidate)

	# 3. Distribuir posiciones radiales y roles secundarios a los enemigos sin token
	_assign_crowd_slots_and_roles()
	tokens_changed.emit(_token_holders.size(), max_attack_tokens, _registered_enemies.size())


func _pick_best_token_candidate(now_ms: int) -> FighterBase:
	var best: FighterBase = null
	var best_score: float = -9999.0

	for enemy: FighterBase in _registered_enemies:
		var eid: int = enemy.get_instance_id()
		if _token_holders.has(eid):
			continue
		if not _is_enemy_combat_capable(enemy):
			continue
		if int(_attack_cooldowns.get(eid, 0)) > now_ms:
			continue

		var dist: float = enemy.global_position.distance_to(player_target.global_position)
		var score: float = 12.0 - dist
		# Penalizar rivales bloqueados tras una pared o en otro piso para priorizar a quienes están en el mismo cuarto/pasillo
		if absf(enemy.global_position.y - player_target.global_position.y) > 1.85:
			score -= 9.0
		elif not _has_world_los(enemy, player_target):
			score -= 6.5

		# Prioridad según agresividad del arquetipo y oportunidad táctica
		if enemy.stats != null:
			score += (enemy.stats.aggression_level - 1.0) * 3.0
			match enemy.stats.archetype:
				CombatEnums.EnemyArchetype.RUSHER:
					score += 1.6
				CombatEnums.EnemyArchetype.HEAVY_LEADER:
					score += 1.2
		if enemy is EnemyAIController and (enemy as EnemyAIController).is_boss:
			score += 2.2

		# Los rivales que flanquean el punto ciego intentan aprovechar la espalda expuesta (prioridad alta si están en rol de emboscada)
		if player_target.threat_perception != null and player_target.threat_perception.is_node_in_blind_spot(enemy) and dist < 4.8:
			var prev_role: CombatEnums.EnemyTacticalRole = _roles.get(eid, CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE) as CombatEnums.EnemyTacticalRole
			score += 2.6 if prev_role == CombatEnums.EnemyTacticalRole.FLANK_AMBUSH else 1.45

		if score > best_score:
			best_score = score
			best = enemy

	return best


func _assign_crowd_slots_and_roles() -> void:
	var non_attackers: Array[FighterBase] = []
	for enemy: FighterBase in _registered_enemies:
		var eid: int = enemy.get_instance_id()
		if _token_holders.has(eid):
			tactical_assignment_updated.emit(enemy, CombatEnums.EnemyTacticalRole.ATTACKER, player_target.global_position, null)
		elif _is_enemy_combat_capable(enemy):
			non_attackers.append(enemy)

	if non_attackers.is_empty():
		return

	# Ordenar por ángulo actual alrededor del jugador para evitar cruces torpes al rodearlo
	non_attackers.sort_custom(func(a: FighterBase, b: FighterBase) -> bool:
		var va: Vector3 = a.global_position - player_target.global_position
		var vb: Vector3 = b.global_position - player_target.global_position
		return atan2(va.z, va.x) < atan2(vb.z, vb.x)
	)

	var available_throwables: Array[ThrowableProp] = _find_unclaimed_throwables()
	var seekers_assigned: int = 0
	var flankers_assigned: int = 0
	var distractors_assigned: int = 0
	var count: int = non_attackers.size()
	var claimed_slots: Array[Vector3] = []

	var p_fwd: Vector3 = -player_target.visual_root.global_transform.basis.z if player_target.visual_root != null else -player_target.global_transform.basis.z
	p_fwd.y = 0.0
	p_fwd = p_fwd.normalized() if p_fwd.length_squared() > 0.001 else Vector3.FORWARD
	var p_right: Vector3 = Vector3(-p_fwd.z, 0.0, p_fwd.x)

	for i: int in range(count):
		var enemy: FighterBase = non_attackers[i]
		var eid: int = enemy.get_instance_id()
		var assigned_prop: ThrowableProp = null
		var role: CombatEnums.EnemyTacticalRole = CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE

		# 1. Evaluar si este enemigo busca un objeto arrojadizo (`env_throwable`)
		if seekers_assigned < max_concurrent_throwable_seekers and not available_throwables.is_empty():
			var closest_prop: ThrowableProp = _pop_nearest_throwable_for(enemy, available_throwables)
			if closest_prop != null:
				role = CombatEnums.EnemyTacticalRole.SEEK_THROWABLE
				assigned_prop = closest_prop
				seekers_assigned += 1

		# Calcular posición táctica inteligente según rol coordinado
		var angle: float = _ring_rotation_offset + (TAU / float(count)) * float(i)
		var ring_r: float = standby_ring_radius if (i % 2 == 0) else outer_ring_radius
		var raw_slot: Vector3 = player_target.global_position + Vector3(cos(angle) * ring_r, 0.0, sin(angle) * ring_r)

		# 2. Coordinación de escuadrón inteligente:
		# - Un aliado rápido/flanqueador rodea activamente hacia el PUNTO CIEGO / ESPALDA para ataque sorpresa (`FLANK_AMBUSH`).
		# - Otro aliado se coloca al frente haciendo amagues, gritos y golpes a paredes/puertas para DISTRAER (`DISTRACT_FEINT`).
		if role == CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE:
			var is_flank_pref: bool = false
			if enemy is EnemyAIController:
				var ai_e: EnemyAIController = enemy as EnemyAIController
				is_flank_pref = (ai_e.personality == EnemyAIController.NPCPersonality.FLANKER) or (ai_e.stats != null and ai_e.stats.archetype == CombatEnums.EnemyArchetype.RUSHER)
			if flankers_assigned < 1 and (is_flank_pref or count >= 2):
				role = CombatEnums.EnemyTacticalRole.FLANK_AMBUSH
				flankers_assigned += 1
				var side_s: float = -1.0 if (i % 2 == 0) else 1.0
				var ambush_dir: Vector3 = (-p_fwd * 0.85 + p_right * side_s * 0.55).normalized()
				raw_slot = player_target.global_position + ambush_dir * 2.55
			elif distractors_assigned < 1 and count >= 2:
				role = CombatEnums.EnemyTacticalRole.DISTRACT_FEINT
				distractors_assigned += 1
				var side_d: float = 1.0 if (i % 2 == 0) else -1.0
				var distract_dir: Vector3 = (p_fwd * 0.88 + p_right * side_d * 0.45).normalized()
				raw_slot = player_target.global_position + distract_dir * 2.85

		var slot_pos: Vector3 = _clamp_slot_inside_walls(player_target.global_position, raw_slot)
		# Des-solapar slots entre aliados (>= 1.85m) para que nunca converjan al mismo rincón ni choquen rigs
		for prev_s: Vector3 in claimed_slots:
			var d_s: Vector3 = slot_pos - prev_s
			d_s.y = 0.0
			if d_s.length() < 1.85:
				var push_s: Vector3 = d_s.normalized() if d_s.length_squared() > 0.001 else p_right
				slot_pos = _clamp_slot_inside_walls(player_target.global_position, slot_pos + push_s * (1.85 - d_s.length() + 0.15))
		claimed_slots.append(slot_pos)

		# Algunos enemigos en el anillo exterior intimidan periódicamente
		if role == CombatEnums.EnemyTacticalRole.CIRCLE_STRAFE and (i % 3 == 2) and enemy.global_position.distance_to(slot_pos) < 1.2:
			role = CombatEnums.EnemyTacticalRole.TAUNT_INTIMIDATE

		_roles[eid] = role
		tactical_assignment_updated.emit(enemy, role, slot_pos, assigned_prop)


func _find_unclaimed_throwables() -> Array[ThrowableProp]:
	var props: Array[ThrowableProp] = []
	for node: Node in get_tree().get_nodes_in_group(&"env_throwable"):
		if node is ThrowableProp:
			var tp: ThrowableProp = node as ThrowableProp
			if tp.can_be_thrown() and not tp.is_claimed:
				var vert_diff: float = absf(tp.global_position.y - player_target.global_position.y)
				if vert_diff < 1.85 and tp.global_position.distance_to(player_target.global_position) <= throwable_seek_radius + 4.0:
					props.append(tp)
	return props


func _pop_nearest_throwable_for(enemy: FighterBase, list: Array[ThrowableProp]) -> ThrowableProp:
	var best_idx: int = -1
	var best_dist: float = throwable_seek_radius
	for i: int in range(list.size()):
		var tp: ThrowableProp = list[i]
		if absf(tp.global_position.y - enemy.global_position.y) > 1.85:
			continue
		var d: float = enemy.global_position.distance_to(tp.global_position)
		if d < best_dist:
			best_dist = d
			best_idx = i
	if best_idx >= 0:
		var chosen: ThrowableProp = list[best_idx]
		list.remove_at(best_idx)
		return chosen
	return null


func _is_enemy_combat_capable(enemy: FighterBase) -> bool:
	if enemy == null or not is_instance_valid(enemy) or enemy.combat_component == null:
		return false
	if not enemy.combat_component.is_alive():
		return false
	if enemy is EnemyAIController and (enemy as EnemyAIController).is_recovering_from_knockdown():
		return false
	return enemy.combat_component.current_state not in [
		CombatEnums.CombatState.KNOCKED_DOWN,
		CombatEnums.CombatState.GRAPPLED_VICTIM,
		CombatEnums.CombatState.STRUCTURE_BROKEN,
		CombatEnums.CombatState.TAKEDOWN_VICTIM,
		CombatEnums.CombatState.WALL_SLAMMED,
		CombatEnums.CombatState.DEAD,
	]


func _prune_invalid_enemies() -> void:
	var valid: Array[FighterBase] = []
	for enemy: FighterBase in _registered_enemies:
		if is_instance_valid(enemy) and enemy.combat_component != null and enemy.combat_component.is_alive():
			valid.append(enemy)
		elif enemy != null:
			var eid: int = enemy.get_instance_id()
			_token_holders.erase(eid)
			_attack_cooldowns.erase(eid)
			_roles.erase(eid)
			_enemy_by_id.erase(eid)
	_registered_enemies = valid


func _has_world_los(from_node: Node3D, to_node: Node3D) -> bool:
	if from_node == null or to_node == null or not is_instance_valid(from_node) or not is_instance_valid(to_node):
		return false
	var space: PhysicsDirectSpaceState3D = from_node.get_world_3d().direct_space_state
	var excl: Array[RID] = []
	if from_node is CollisionObject3D:
		excl.append((from_node as CollisionObject3D).get_rid())
	if to_node is CollisionObject3D:
		excl.append((to_node as CollisionObject3D).get_rid())
	# Excluir hojas de puertas abiertas o muy cercanas para que jamás cieguen al director táctico
	for d_node: Node in get_tree().get_nodes_in_group(&"env_door"):
		if d_node is InteractiveDoor:
			var door: InteractiveDoor = d_node as InteractiveDoor
			if door.door_body != null and (door.is_open or door.global_position.distance_squared_to(from_node.global_position) < 3.6):
				excl.append(door.door_body.get_rid())
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from_node.global_position + Vector3(0.0, 1.25, 0.0),
		to_node.global_position + Vector3(0.0, 1.25, 0.0),
		1
	)
	q.exclude = excl
	var hit: Dictionary = space.intersect_ray(q)
	return hit.is_empty()


func _clamp_slot_inside_walls(center_pos: Vector3, desired_pos: Vector3) -> Vector3:
	if player_target == null or not is_instance_valid(player_target):
		return desired_pos
	var from_p: Vector3 = center_pos + Vector3(0.0, 1.05, 0.0)
	var to_p: Vector3 = desired_pos + Vector3(0.0, 1.05, 0.0)
	if from_p.distance_squared_to(to_p) < 0.04:
		return desired_pos
	var space: PhysicsDirectSpaceState3D = player_target.get_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return desired_pos
	var hit_pos: Vector3 = hit["position"] as Vector3
	var back_dir: Vector3 = (from_p - to_p).normalized()
	var safe_p: Vector3 = hit_pos + back_dir * 0.68
	return Vector3(safe_p.x, center_pos.y, safe_p.z)


func _on_enemy_died(victim: Node3D) -> void:
	if victim is FighterBase:
		unregister_enemy(victim as FighterBase)
