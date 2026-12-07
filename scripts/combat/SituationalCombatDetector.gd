class_name SituationalCombatDetector
extends Node
## Detector físico-situacional de combate en tiempo real.
## Evalúa los 4 RayCast3D del entorno, la geometría relativa con el rival (distancia, flanco,
## pared o baranda cerca del rival, guardia), la postura (STANDING/CROUCHED) y el movimiento para:
##   1) Elegir automáticamente la respuesta de Contraataque / Derribo / Noqueo más cómoda y realista
##      estilo Batman Arkham al pulsar [E].
##   2) Seleccionar el golpe de boxeo situacional exacto según tu posición física en el combate.

signal situation_updated(situation: Dictionary)

@export_group("Range Band Thresholds (Meters)")
@export var infighting_max_distance: float = 1.40
@export var mid_pocket_max_distance: float = 2.30
@export var rival_wall_check_distance: float = 2.55
@export var rival_ledge_check_distance: float = 2.85

@export_group("KO / Takedown Thresholds")
## Solo permite Llave de Incapacitación / Noqueo cuando el rival ya está MUY DAÑADO o roto.
@export var ko_finisher_hp_ratio: float = 0.28
@export var ko_finisher_structure_ratio: float = 0.14

@export_group("Sensor Paths")
@export var ray_left_path: NodePath
@export var ray_right_path: NodePath
@export var ray_back_path: NodePath
@export var ray_down_path: NodePath

var owner_body: CharacterBody3D = null
var visual_root: Node3D = null

var ray_left: RayCast3D = null
var ray_right: RayCast3D = null
var ray_back: RayCast3D = null
var ray_down: RayCast3D = null

var last_situation: Dictionary = {}


func setup(body: CharacterBody3D, visual: Node3D) -> void:
	owner_body = body
	visual_root = visual
	_resolve_sensors()


func sample_clearance() -> Dictionary:
	_force_update_rays()
	var left_col: Object = ray_left.get_collider() if (ray_left != null and ray_left.is_colliding()) else null
	var right_col: Object = ray_right.get_collider() if (ray_right != null and ray_right.is_colliding()) else null
	var back_col: Object = ray_back.get_collider() if (ray_back != null and ray_back.is_colliding()) else null
	var ground_hit: bool = ray_down == null or ray_down.is_colliding()

	var left_clear: bool = left_col == null
	var right_clear: bool = right_col == null
	var back_clear: bool = back_col == null

	return {
		"left_clear": left_clear,
		"right_clear": right_clear,
		"back_clear": back_clear,
		"ground_below": ground_hit,
		"is_cornered": (not left_clear) and (not right_clear) and (not back_clear),
		"left_collider": left_col,
		"right_collider": right_col,
		"back_collider": back_col,
	}


func sample_situation(target: Node3D, world_velocity: Vector3, current_stance: CombatEnums.Stance) -> Dictionary:
	var clearance: Dictionary = sample_clearance()
	var local_vel: Vector3 = Vector3.ZERO
	if visual_root != null:
		local_vel = visual_root.global_transform.basis.inverse() * world_velocity

	var has_target: bool = target != null and is_instance_valid(target) and owner_body != null
	var distance: float = 99.0
	var range_band: CombatEnums.CombatRangeBand = CombatEnums.CombatRangeBand.MID_POCKET
	var relative_flank: CombatEnums.RelativeFlank = CombatEnums.RelativeFlank.FRONT
	var rival_back_against_wall: bool = false
	var rival_near_ledge: bool = false
	var rival_guarding: bool = false

	if has_target:
		var to_target: Vector3 = target.global_position - owner_body.global_position
		to_target.y = 0.0
		distance = to_target.length()
		if distance <= infighting_max_distance:
			range_band = CombatEnums.CombatRangeBand.INFIGHTING
		elif distance <= mid_pocket_max_distance:
			range_band = CombatEnums.CombatRangeBand.MID_POCKET
		else:
			range_band = CombatEnums.CombatRangeBand.OUTSIDE_RANGE

		relative_flank = _compute_relative_flank(target)
		rival_back_against_wall = _check_wall_near_target(target)
		rival_near_ledge = _find_ledge_near_target(target) != null
		rival_guarding = _is_target_guarding(target)

	var situation: Dictionary = {
		"has_target": has_target,
		"distance": distance,
		"range_band": range_band,
		"relative_flank": relative_flank,
		"rival_back_against_wall": rival_back_against_wall,
		"rival_near_ledge": rival_near_ledge,
		"rival_guarding": rival_guarding,
		"stance": current_stance,
		"is_advancing": local_vel.z < -1.15,
		"is_retreating": local_vel.z > 1.0,
		"is_strafing_left": local_vel.x < -1.0,
		"is_strafing_right": local_vel.x > 1.0,
		"left_clear": bool(clearance["left_clear"]),
		"right_clear": bool(clearance["right_clear"]),
		"back_clear": bool(clearance["back_clear"]),
		"ground_below": bool(clearance["ground_below"]),
		"is_cornered": bool(clearance["is_cornered"]),
	}
	last_situation = situation
	situation_updated.emit(situation)
	return situation


## Elige automáticamente el método de respuesta de Contraataque / Derribo / Noqueo más cómodo y físico
## según la vida del rival, el entorno (env_wall / env_ledge), la distancia, la postura y el golpe entrante.
func compute_batman_counter_plan(
	attacker: Node3D,
	attack_data: AttackData,
	current_stance: CombatEnums.Stance
) -> Dictionary:
	var clearance: Dictionary = sample_clearance()
	var left_clear: bool = bool(clearance["left_clear"])
	var right_clear: bool = bool(clearance["right_clear"])
	var back_clear: bool = bool(clearance["back_clear"])

	var profile: Dictionary = _query_fighter_profile(attacker)
	var hp_ratio: float = float(profile.get("hp_ratio", 1.0))
	var structure_ratio: float = float(profile.get("structure_ratio", 1.0))
	var rival_weight: float = float(profile.get("weight", 75.0))

	# Evaluar condición física real del defensor (estamina, salud, equilibrio y si acaba de recibir un golpe)
	var defender_power: float = 1.0
	var defender_weak_reason: String = ""
	if owner_body != null:
		var def_combat: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent
		if def_combat != null:
			defender_power = def_combat.get_counter_power_factor()
			defender_weak_reason = def_combat.get_counter_weakness_reason()

	# La mayoría de los contraataques limpios INCAPACITAN al rival;
	# los Jefes JAMÁS pueden ser incapacitados/ejecutados ni derribados de un contraataque.
	var attacker_is_boss: bool = attacker is EnemyAIController and (attacker as EnemyAIController).is_boss
	var rival_is_fresh_boss: bool = attacker_is_boss or (rival_weight >= 100.0 and hp_ratio > 0.72 and structure_ratio > 0.45)
	var can_incapacitate: bool = (not attacker_is_boss) and ((defender_power >= 0.58 and not rival_is_fresh_boss) or (hp_ratio <= 0.42) or (structure_ratio <= 0.25))
	var is_ko_finisher: bool = can_incapacitate

	var dist: float = owner_body.global_position.distance_to(attacker.global_position) if (owner_body != null and attacker != null) else 2.0
	var ledge_node: Node3D = _find_ledge_near_target(attacker)
	var wall_info: Dictionary = _find_nearest_wall_or_door_for_target(attacker)
	var wall_near_rival: bool = bool(wall_info.get("found", false))
	var wall_is_door: bool = bool(wall_info.get("is_door", false))
	var wall_slam_dir: Vector3 = wall_info.get("dir", Vector3.ZERO) as Vector3

	var style: CombatEnums.CounterStyle = CombatEnums.CounterStyle.ARM_TRAP_TAKEDOWN
	var title: String = "LLAVE DE BRAZO"
	var outcome_badge: String = "INCAPACITACIÓN" if is_ko_finisher else ("CONTRA DEBILITADO (%s)" % defender_weak_reason if not defender_weak_reason.is_empty() else "LLAVE / EMPUJÓN")
	var hit_zone: CombatEnums.HitZone = CombatEnums.HitZone.BODY
	var causes_knockdown: bool = is_ko_finisher
	var hp_damage: float = 18.0
	var structure_damage: float = 36.0
	var knockback: float = 5.4
	var stun_duration: float = 0.95
	var accent: Color = Color(1.0, 0.78, 0.16, 1.0) if is_ko_finisher else Color(0.32, 0.84, 1.0, 1.0)

	# 1. Oportunidad de Borde (env_ledge): sujeta el brazo y proyecta hacia la baranda
	if ledge_node != null:
		style = CombatEnums.CounterStyle.LEDGE_THROW_COUNTER
		title = "LLAVE + PROYECCIÓN POR BORDE"
		outcome_badge = "INCAPACITAR" if is_ko_finisher else "PROYECCIÓN"
		hit_zone = CombatEnums.HitZone.BODY
		causes_knockdown = true
		hp_damage = 18.0
		structure_damage = 44.0
		knockback = 9.5
		stun_duration = 1.15
		accent = Color(1.0, 0.65, 0.18, 1.0)
	# 2. Pared o Puerta cerca del rival (`env_wall` / `env_door`): redirige y estampa al rival directo contra ella
	elif wall_near_rival:
		style = CombatEnums.CounterStyle.WALL_REDIRECT_SLAM
		title = "LLAVE CONTRA PUERTA" if wall_is_door else "LLAVE CONTRA PARED"
		outcome_badge = "INCAPACITAR" if is_ko_finisher else ("ESTAMPAR PUERTA" if wall_is_door else "CONTROL A PARED")
		hit_zone = CombatEnums.HitZone.HEAD
		causes_knockdown = is_ko_finisher
		hp_damage = 18.0 if wall_is_door else 16.0
		structure_damage = 44.0
		knockback = 11.4
		stun_duration = 1.15
		accent = Color(1.0, 0.48, 0.16, 1.0)
	# 3. Golpe pesado de carga larga -> atrapa el brazo extendido, palanca y aleja/derriba
	elif attack_data.attack_type == CombatEnums.AttackType.HEAVY:
		style = CombatEnums.CounterStyle.ARM_TRAP_TAKEDOWN
		title = "ATRAPE DE BRAZO + LLAVE"
		outcome_badge = "INCAPACITAR" if is_ko_finisher else "LLAVE + DERRIBO"
		hit_zone = CombatEnums.HitZone.BODY
		causes_knockdown = is_ko_finisher or (structure_ratio <= 0.35)
		hp_damage = 15.0
		structure_damage = 36.0
		knockback = 6.8
		stun_duration = 1.0
	# 4. Lados bloqueados o golpe alto central -> desvío bajo + palanca al codo
	elif (attack_data.attack_height == CombatEnums.AttackHeight.HIGH) and ((not left_clear and not right_clear) or attack_data.attack_direction == CombatEnums.AttackDirection.CENTER):
		style = CombatEnums.CounterStyle.DUCK_UPPERCUT
		title = "AGACHAR + PALANCA DE CODO"
		hit_zone = CombatEnums.HitZone.CHIN_UP
		causes_knockdown = is_ko_finisher
		hp_damage = 14.0
		structure_damage = 32.0
		knockback = 5.4
		stun_duration = 0.90
	# 5. Distancia corta (Infighting) -> llave corta de muñeca + empuje para separar
	elif dist <= infighting_max_distance or (not left_clear and not right_clear and not back_clear):
		style = CombatEnums.CounterStyle.PARRY_BODY_CRUSH
		title = "LLAVE CORTA + SEPARACIÓN"
		hit_zone = CombatEnums.HitZone.BODY
		causes_knockdown = is_ko_finisher
		hp_damage = 12.0
		structure_damage = 30.0
		knockback = 7.4
		stun_duration = 0.85
	# 6. Golpe desde derecha -> atrapa muñeca por izquierda y gira cadera
	elif attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT and left_clear:
		style = CombatEnums.CounterStyle.SLIP_LEFT_CHECK_HOOK
		title = "ATRAPE IZQ + TORSIÓN"
		hit_zone = CombatEnums.HitZone.HEAD
		causes_knockdown = is_ko_finisher
		hp_damage = 13.0
		structure_damage = 30.0
		knockback = 6.0
		stun_duration = 0.90
	# 7. Golpe desde izquierda -> atrapa muñeca por derecha y aleja con empuje
	elif right_clear:
		style = CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS
		title = "ATRAPE DER + EMPUJÓN"
		hit_zone = CombatEnums.HitZone.HEAD
		causes_knockdown = is_ko_finisher
		hp_damage = 13.0
		structure_damage = 30.0
		knockback = 6.4
		stun_duration = 0.90
	else:
		style = CombatEnums.CounterStyle.PULL_BACK_SNAP_CROSS
		title = "DESVÍO + EMPUJÓN"
		hit_zone = CombatEnums.HitZone.BODY
		causes_knockdown = is_ko_finisher
		hp_damage = 11.0
		structure_damage = 26.0
		knockback = 6.8
		stun_duration = 0.85

	# Escalar potencia final según estamina/salud/daño reciente del defensor
	if is_ko_finisher:
		hp_damage = maxf(hp_damage, 48.0) * clampf(defender_power, 0.75, 1.20)
		structure_damage = 100.0
		causes_knockdown = true
		accent = Color(1.0, 0.78, 0.16, 1.0)
		title = "INCAPACITACIÓN: " + title
	elif attacker_is_boss:
		# Contraataque merecido sobre ataque suave de un Jefe con poco equilibrio: daño sólido, jamás ejecución KO
		hp_damage = clampf(maxf(hp_damage, 20.0) * clampf(defender_power, 0.75, 1.15), 18.0, 30.0)
		structure_damage = maxf(24.0, structure_damage * 0.85)
		causes_knockdown = false
		accent = Color(1.0, 0.78, 0.24, 1.0)
	else:
		hp_damage = maxf(10.0, hp_damage * clampf(defender_power, 0.48, 0.88))
		structure_damage = maxf(20.0, structure_damage * clampf(defender_power, 0.55, 0.90))
		causes_knockdown = false
		accent = Color(0.35, 0.82, 0.98, 1.0)

	return {
		"style": style,
		"prompt_key": "[ E ]",
		"outcome_badge": outcome_badge,
		"title": title,
		"is_ko_finisher": is_ko_finisher,
		"causes_knockdown": causes_knockdown,
		"hit_zone": hit_zone,
		"hp_damage": hp_damage,
		"structure_damage": structure_damage,
		"knockback": knockback,
		"stun_duration": stun_duration,
		"accent_color": accent,
		"ledge_node": ledge_node,
		"wall_slam_dir": wall_slam_dir,
		"wall_is_door": wall_is_door,
		"clearance": clearance,
	}


func _compute_relative_flank(target: Node3D) -> CombatEnums.RelativeFlank:
	var target_visual: Node3D = target.get_node_or_null("VisualRoot") as Node3D
	var ref_basis: Basis = target_visual.global_transform.basis if target_visual != null else target.global_transform.basis
	var to_player_world: Vector3 = owner_body.global_position - target.global_position
	to_player_world.y = 0.0
	if to_player_world.length_squared() < 0.001:
		return CombatEnums.RelativeFlank.FRONT
	var local_dir: Vector3 = ref_basis.inverse() * to_player_world.normalized()
	if local_dir.z < -0.55:
		return CombatEnums.RelativeFlank.FRONT
	if local_dir.z > 0.55:
		return CombatEnums.RelativeFlank.BEHIND
	if local_dir.x < 0.0:
		return CombatEnums.RelativeFlank.FLANK_LEFT
	return CombatEnums.RelativeFlank.FLANK_RIGHT


func _check_wall_near_target(target: Node3D) -> bool:
	var info: Dictionary = _find_nearest_wall_or_door_for_target(target)
	return bool(info.get("found", false))


## Escanea 360° (8 direcciones) alrededor del rival para encontrar la pared o puerta más cercana
## hacia donde redirigirlo limpiamente en un contraataque `[E]` (ideal en pasillos estrechos y callejones).
func _find_nearest_wall_or_door_for_target(target: Node3D) -> Dictionary:
	if owner_body == null or target == null or not is_instance_valid(target):
		return {"found": false, "dir": Vector3.ZERO, "is_door": false, "node": null}
	var push_dir: Vector3 = target.global_position - owner_body.global_position
	push_dir.y = 0.0
	if push_dir.length_squared() < 0.01:
		return {"found": false, "dir": Vector3.ZERO, "is_door": false, "node": null}
	push_dir = push_dir.normalized()

	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var origin: Vector3 = target.global_position + Vector3(0.0, 1.05, 0.0)
	var right_dir: Vector3 = push_dir.cross(Vector3.UP).normalized()

	# Priorizar direcciones hacia atrás y hacia ambos flancos (paredes laterales de pasillo o puertas)
	var check_dirs: Array[Vector3] = [
		push_dir,
		(push_dir + right_dir * 0.72).normalized(),
		(push_dir - right_dir * 0.72).normalized(),
		right_dir,
		-right_dir,
		(-push_dir + right_dir * 0.85).normalized(),
		(-push_dir - right_dir * 0.85).normalized(),
	]

	var best_score: float = 999.0
	var best_result: Dictionary = {"found": false, "dir": Vector3.ZERO, "is_door": false, "node": null}

	for dir: Vector3 in check_dirs:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, origin + dir * rival_wall_check_distance, 1)
		if target is CollisionObject3D:
			query.exclude = [(target as CollisionObject3D).get_rid(), owner_body.get_rid()]
		else:
			query.exclude = [owner_body.get_rid()]
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			continue
		var col: Object = hit.get("collider", null)
		if not (col is Node):
			continue
		var col_node: Node = col as Node
		var is_door: bool = col_node.is_in_group(&"env_door")
		var is_wall: bool = col_node.is_in_group(&"env_wall") or col_node.is_in_group(&"env_low_obstacle")
		if not is_door and not is_wall:
			continue

		var hit_pos: Vector3 = hit["position"] as Vector3
		var d: float = origin.distance_to(hit_pos)
		# Pequeño bonus a puertas interactivas para favorecer estampados cinematográficos por puertas
		var score: float = d - (0.35 if is_door else 0.0)
		if score < best_score:
			best_score = score
			best_result = {
				"found": true,
				"dir": dir,
				"is_door": is_door,
				"node": col_node,
			}

	return best_result


func _find_ledge_near_target(target: Node3D) -> Node3D:
	if target == null or not is_instance_valid(target):
		return null
	var best: Node3D = null
	var best_sq: float = rival_ledge_check_distance * rival_ledge_check_distance
	for node: Node in get_tree().get_nodes_in_group(&"env_ledge"):
		if node is Node3D:
			var n3d: Node3D = node as Node3D
			var d_sq: float = target.global_position.distance_squared_to(n3d.global_position)
			if d_sq < best_sq:
				best_sq = d_sq
				best = n3d
	return best


func _query_fighter_profile(node: Node3D) -> Dictionary:
	if node != null and node.has_method(&"get_threat_profile"):
		var res: Variant = node.call(&"get_threat_profile")
		if res is Dictionary:
			return res as Dictionary
	return {"hp_ratio": 1.0, "structure_ratio": 1.0}


func _is_target_guarding(target: Node3D) -> bool:
	var comp: Node = target.get_node_or_null("Components/CombatComponent")
	if comp != null and comp.get("current_state") != null:
		return int(comp.get("current_state")) == CombatEnums.CombatState.GUARDING
	return false


func _resolve_sensors() -> void:
	if not ray_left_path.is_empty():
		ray_left = get_node_or_null(ray_left_path) as RayCast3D
	if not ray_right_path.is_empty():
		ray_right = get_node_or_null(ray_right_path) as RayCast3D
	if not ray_back_path.is_empty():
		ray_back = get_node_or_null(ray_back_path) as RayCast3D
	if not ray_down_path.is_empty():
		ray_down = get_node_or_null(ray_down_path) as RayCast3D

	if owner_body != null:
		if ray_left == null:
			ray_left = owner_body.get_node_or_null("DodgeSensors/RayLeft") as RayCast3D
		if ray_right == null:
			ray_right = owner_body.get_node_or_null("DodgeSensors/RayRight") as RayCast3D
		if ray_back == null:
			ray_back = owner_body.get_node_or_null("DodgeSensors/RayBack") as RayCast3D
		if ray_down == null:
			ray_down = owner_body.get_node_or_null("DodgeSensors/RayDown") as RayCast3D


func _force_update_rays() -> void:
	if visual_root != null and ray_left != null:
		var sensors_parent: Node = ray_left.get_parent()
		if sensors_parent is Node3D:
			(sensors_parent as Node3D).global_rotation.y = visual_root.global_rotation.y

	for ray: RayCast3D in [ray_left, ray_right, ray_back, ray_down]:
		if ray != null:
			ray.force_raycast_update()
