class_name ThreatPerceptionComponent
extends Node
## Sistema de Percepción de Amenazas y Puntos Ciegos (Blind Spots).
## Evalúa enemigos según el campo de visión real hacia donde apunta el mouse/cuerpo:
## - Lo más cercano a la vista se fija automáticamente como amenaza principal (`primary_threat`).
## - Pondera proximidad, alineación con la mirada, tamaño físico (`visual_scale`/`weight`),
##   nivel de agresividad (`aggression_level`, Attack Token, ataque activo) y armas.
## - Todo enemigo fuera del campo visual cae en PUNTO CIEGO (sin soft-lock, sin esquive perfecto
##   automático y sus golpes por la espalda atraviesan la guardia frontal).

signal primary_threat_changed(new_threat: Node3D, threat_info: Dictionary)
signal visible_threats_updated(visible_count: int, primary_info: Dictionary)
signal surround_context_updated(context: Dictionary)

@export_group("Vision Cone & Blind Spots")
## Semiapertura del cono de visión frontal nítida (ej. 55° => 110° de visión frontal).
@export_range(25.0, 85.0) var focused_fov_half_angle_deg: float = 55.0
## Semiapertura máxima de visión periférica (ej. 95° => más allá de los hombros es Punto Ciego).
@export_range(60.0, 125.0) var peripheral_fov_half_angle_deg: float = 95.0
## Distancia máxima de percepción visual.
@export var perception_range: float = 15.0
## Distancia a la que el acercamiento fija automáticamente al rival más amenazante a la vista.
@export var proximity_lock_range: float = 7.0
## Si es true, verifica obstrucciones del escenario (Layer 1: World) con RayCast.
@export var check_line_of_sight: bool = true

@export_group("Stealth & Acoustic Detection (Symmetric)")
@export var hearing_radius_standing: float = 5.8
@export var hearing_radius_sprinting: float = 12.5
@export var hearing_radius_stealth: float = 1.65
@export var hearing_radius_stealth_fast: float = 3.5
@export var vertical_perception_range: float = 5.5

@export_group("Threat Scoring Weights")
@export var hysteresis_bonus: float = 0.75
@export var update_interval: float = 0.08

@export_group("360 Surround Guard Awareness")
@export var surround_awareness_radius: float = 5.2
@export var close_pressure_radius: float = 2.75

var owner_body: CharacterBody3D = null
var visual_root: Node3D = null
var target_group: StringName = &"enemies"

var primary_threat: Node3D = null
var primary_threat_info: Dictionary = {}
## Lista ordenada descendentemente por `threat_score` de enemigos actualmente visibles.
var visible_threats: Array[Dictionary] = []
## Contexto espacial 360° de enemigos cercanos por flanco para adaptar la guardia física.
var surround_context: Dictionary = {}

var _eval_timer: float = 0.0
var _cos_focused: float = 0.57
var _cos_peripheral: float = -0.08


func setup(body: CharacterBody3D, visual: Node3D, enemy_group: StringName) -> void:
	owner_body = body
	visual_root = visual
	target_group = enemy_group
	_cos_focused = cos(deg_to_rad(focused_fov_half_angle_deg))
	_cos_peripheral = cos(deg_to_rad(peripheral_fov_half_angle_deg))


func _physics_process(delta: float) -> void:
	if owner_body == null:
		return
	_eval_timer -= delta
	if _eval_timer <= 0.0:
		_eval_timer = update_interval
		evaluate_threats()


func evaluate_threats() -> void:
	visible_threats.clear()
	if owner_body == null:
		return

	var forward: Vector3 = _get_look_forward()
	var origin: Vector3 = owner_body.global_position
	var best_entry: Dictionary = {}
	var best_score: float = -1.0

	for node: Node in get_tree().get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		var enemy: Node3D = node as Node3D
		var profile: Dictionary = _query_enemy_profile(enemy)
		if not bool(profile.get("alive", true)):
			continue

		var to_enemy: Vector3 = enemy.global_position - origin
		if absf(to_enemy.y) > vertical_perception_range:
			continue
		to_enemy.y = 0.0
		var dist: float = to_enemy.length()
		if dist > perception_range or dist < 0.05:
			continue

		var dir_to_enemy: Vector3 = to_enemy / dist
		var dot_val: float = forward.dot(dir_to_enemy)

		# Fuera de visión periférica => PUNTO CIEGO (ignorado para fijado visual)
		if dot_val < _cos_peripheral:
			continue

		if check_line_of_sight and not _has_line_of_sight(enemy):
			continue

		var in_focus_cone: bool = dot_val >= _cos_focused
		var score: float = _compute_threat_score(dist, dot_val, in_focus_cone, profile, enemy == primary_threat)
		var tier: String = _score_to_tier(score)

		var entry: Dictionary = {
			"node": enemy,
			"display_name": str(profile.get("display_name", enemy.name)),
			"distance": dist,
			"dot": dot_val,
			"in_focus_cone": in_focus_cone,
			"threat_score": score,
			"threat_tier": tier,
			"is_attacking": bool(profile.get("is_attacking", false)),
			"has_attack_token": bool(profile.get("has_attack_token", false)),
			"is_structure_broken": bool(profile.get("is_structure_broken", false)),
			"visual_scale": float(profile.get("visual_scale", 1.0)),
			"aggression_level": float(profile.get("aggression_level", 1.0)),
		}
		visible_threats.append(entry)

		# Solo se fija automáticamente al acercarse dentro de `proximity_lock_range` y en visión frontal
		if dist <= proximity_lock_range and (in_focus_cone or dist <= 2.4):
			if score > best_score:
				best_score = score
				best_entry = entry

	visible_threats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["threat_score"]) > float(b["threat_score"])
	)

	var new_primary: Node3D = best_entry.get("node", null) as Node3D if not best_entry.is_empty() else null
	if new_primary != primary_threat:
		primary_threat = new_primary
		primary_threat_info = best_entry
		primary_threat_changed.emit(primary_threat, primary_threat_info)
	else:
		primary_threat_info = best_entry

	visible_threats_updated.emit(visible_threats.size(), primary_threat_info)
	_evaluate_surround_context()


## Analiza en 360° quién está cerca en cada flanco (Frente, Izquierda, Derecha, Espalda)
## para adaptar dinámicamente la guardia, postura y cobertura de brazos del personaje.
func _evaluate_surround_context() -> void:
	if owner_body == null:
		return

	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var inv_basis: Basis = ref_basis.inverse()
	var origin: Vector3 = owner_body.global_position

	var front_p: float = 0.0
	var left_p: float = 0.0
	var right_p: float = 0.0
	var back_p: float = 0.0

	var front_c: int = 0
	var left_c: int = 0
	var right_c: int = 0
	var back_c: int = 0

	var nearby_count: int = 0
	var close_count: int = 0
	var nearest_dist: float = 99.0
	var nearest_local_dir: Vector2 = Vector2(0.0, 1.0)

	for node: Node in get_tree().get_nodes_in_group(target_group):
		if not (node is Node3D) or node == owner_body:
			continue
		var enemy: Node3D = node as Node3D
		var profile: Dictionary = _query_enemy_profile(enemy)
		if not bool(profile.get("alive", true)):
			continue
		# Ignorar NPCs desprevenidos que no están en combate ni dentro de visión (respeta el sigilo)
		var is_unaware: bool = bool(profile.get("is_unaware_for_stealth", false))
		var to_enemy: Vector3 = enemy.global_position - origin
		if absf(to_enemy.y) > vertical_perception_range:
			continue
		to_enemy.y = 0.0
		var dist: float = to_enemy.length()
		if dist > surround_awareness_radius or dist < 0.05:
			continue
		if check_line_of_sight and not _has_line_of_sight(enemy):
			continue
		if is_unaware and is_node_in_blind_spot(enemy):
			continue

		nearby_count += 1
		if dist <= close_pressure_radius:
			close_count += 1

		var local_v: Vector3 = inv_basis * (to_enemy / dist)
		# En Godot -Z es frente, +Z espalda, -X izquierda, +X derecha
		var fwd_comp: float = -local_v.z
		var right_comp: float = local_v.x

		if dist < nearest_dist:
			nearest_dist = dist
			nearest_local_dir = Vector2(right_comp, fwd_comp)

		var prox: float = pow(clampf(1.0 - (dist / surround_awareness_radius), 0.0, 1.0), 1.35)
		if bool(profile.get("is_attacking", false)):
			prox += 0.85
		elif bool(profile.get("has_attack_token", false)):
			prox += 0.35

		if fwd_comp >= 0.48:
			front_p += prox
			front_c += 1
		elif fwd_comp <= -0.45:
			back_p += prox
			back_c += 1
		elif right_comp < 0.0:
			left_p += prox
			left_c += 1
		else:
			right_p += prox
			right_c += 1

	var occupied_flanks: int = (1 if front_c > 0 else 0) + (1 if left_c > 0 else 0) + (1 if right_c > 0 else 0) + (1 if back_c > 0 else 0)
	var formation: CombatEnums.GuardFormation = CombatEnums.GuardFormation.RELAXED
	if nearby_count >= 3 or (occupied_flanks >= 2 and nearby_count >= 2) or (left_c > 0 and right_c > 0) or (front_c > 0 and back_c > 0):
		formation = CombatEnums.GuardFormation.SURROUNDED_360
	elif back_p > 0.25 and back_p >= front_p:
		formation = CombatEnums.GuardFormation.REAR_ALERT
	elif left_p > 0.22 and left_p > right_p + 0.12 and left_p >= front_p * 0.72:
		formation = CombatEnums.GuardFormation.FLANK_LEFT_COVER
	elif right_p > 0.22 and right_p > left_p + 0.12 and right_p >= front_p * 0.72:
		formation = CombatEnums.GuardFormation.FLANK_RIGHT_COVER
	elif nearby_count >= 1:
		formation = CombatEnums.GuardFormation.FRONT_DUEL

	var surround_intensity: float = clampf((float(nearby_count - 1) * 0.45) + (float(occupied_flanks - 1) * 0.35), 0.0, 1.0)
	var guard_bias_x: float = clampf(right_p - left_p, -1.0, 1.0)

	surround_context = {
		"formation": formation,
		"nearby_count": nearby_count,
		"close_count": close_count,
		"occupied_flanks": occupied_flanks,
		"surround_intensity": surround_intensity,
		"front_pressure": clampf(front_p, 0.0, 2.5),
		"left_pressure": clampf(left_p, 0.0, 2.5),
		"right_pressure": clampf(right_p, 0.0, 2.5),
		"back_pressure": clampf(back_p, 0.0, 2.5),
		"guard_bias_x": guard_bias_x,
		"nearest_dist": nearest_dist,
		"nearest_local_dir": nearest_local_dir,
	}
	surround_context_updated.emit(surround_context)


## Devuelve true si el nodo atacante está en el PUNTO CIEGO (detrás del campo de visión del jugador).
func is_node_in_blind_spot(other: Node3D) -> bool:
	if owner_body == null or other == null or not is_instance_valid(other):
		return false
	var to_other: Vector3 = other.global_position - owner_body.global_position
	to_other.y = 0.0
	if to_other.length_squared() < 0.001:
		return false
	var dot_val: float = _get_look_forward().dot(to_other.normalized())
	return dot_val < _cos_peripheral


## Devuelve true si el objetivo está dentro del cono frontal nítido de visión del jugador.
func is_node_in_focused_sight(other: Node3D) -> bool:
	if owner_body == null or other == null or not is_instance_valid(other):
		return false
	var to_other: Vector3 = other.global_position - owner_body.global_position
	to_other.y = 0.0
	var dist: float = to_other.length()
	if dist > perception_range or dist < 0.05:
		return false
	var dot_val: float = _get_look_forward().dot(to_other / dist)
	if dot_val < _cos_focused:
		return false
	if check_line_of_sight and not _has_line_of_sight(other):
		return false
	return true


## Obtiene el mejor objetivo visible dentro de un rango dado (para Soft-Lock, Takedown o Arrojadizos).
## Nunca devuelve enemigos que estén en el punto ciego.
func get_best_visible_target(max_range: float, prefer_structure_broken: bool = false, exclude_bosses: bool = false) -> Node3D:
	if primary_threat != null and is_instance_valid(primary_threat):
		var p_dist: float = float(primary_threat_info.get("distance", 999.0))
		var p_broken: bool = bool(primary_threat_info.get("is_structure_broken", false))
		var p_is_boss: bool = primary_threat is EnemyAIController and (primary_threat as EnemyAIController).is_boss
		if p_dist <= max_range and (not prefer_structure_broken or p_broken) and (not exclude_bosses or not p_is_boss):
			return primary_threat

	for entry: Dictionary in visible_threats:
		var node: Node3D = entry.get("node", null) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		if exclude_bosses and node is EnemyAIController and (node as EnemyAIController).is_boss:
			continue
		if float(entry.get("distance", 999.0)) > max_range:
			continue
		if prefer_structure_broken and not bool(entry.get("is_structure_broken", false)):
			continue
		return node

	return null


func get_threat_info_for(enemy: Node3D) -> Dictionary:
	for entry: Dictionary in visible_threats:
		if entry.get("node", null) == enemy:
			return entry
	return {}


func _compute_threat_score(
	dist: float,
	dot_val: float,
	in_focus_cone: bool,
	profile: Dictionary,
	is_current_primary: bool
) -> float:
	# 1. Proximidad (factor dominante al acercarse)
	var prox_norm: float = clampf(1.0 - (dist / perception_range), 0.0, 1.0)
	var proximity_score: float = pow(prox_norm, 1.75) * 6.2
	if dist <= proximity_lock_range:
		proximity_score += (1.0 - dist / proximity_lock_range) * 2.2

	# 2. Tamaño físico y masa del rival (un Heavy intimida más que un Brawler estándar)
	var v_scale: float = clampf(float(profile.get("visual_scale", 1.0)), 0.7, 2.2)
	var mass: float = clampf(float(profile.get("weight", 75.0)), 40.0, 200.0)
	var size_factor: float = v_scale * (0.72 + (mass / 100.0) * 0.36)

	# 3. Agresividad intrínseca + estado táctico actual (Token / Atacando / Arma)
	var aggression: float = clampf(float(profile.get("aggression_level", 1.0)), 0.5, 3.0)
	var tactical_bonus: float = 0.0
	if bool(profile.get("has_attack_token", false)):
		tactical_bonus += 1.65
	if bool(profile.get("is_attacking", false)):
		tactical_bonus += 3.2
	if bool(profile.get("has_weapon", false)):
		tactical_bonus += 1.1

	# 4. Alineación con la mira (mouse)
	var sight_norm: float = clampf((dot_val - _cos_peripheral) / maxf(0.05, 1.0 - _cos_peripheral), 0.1, 1.0)
	var sight_mult: float = lerpf(0.45, 1.32, sight_norm)
	if not in_focus_cone:
		sight_mult *= 0.6

	var mult: float = clampf(float(profile.get("threat_weight_multiplier", 1.0)), 0.5, 3.0)
	var total: float = (proximity_score * size_factor * (0.62 + aggression * 0.38) + tactical_bonus) * sight_mult * mult

	# Pequeña histéresis para que el foco no parpadee entre dos enemigos idénticos
	if is_current_primary:
		total += hysteresis_bonus

	return total


func _score_to_tier(score: float) -> String:
	if score >= 8.5:
		return "CRÍTICA"
	if score >= 5.5:
		return "ALTA"
	if score >= 3.0:
		return "MEDIA"
	return "BAJA"


func _query_enemy_profile(enemy: Node3D) -> Dictionary:
	if enemy.has_method(&"get_threat_profile"):
		var res: Variant = enemy.call(&"get_threat_profile")
		if res is Dictionary:
			return res as Dictionary
	return {
		"alive": true,
		"display_name": enemy.name,
		"visual_scale": 1.0,
		"weight": 75.0,
		"aggression_level": 1.0,
		"threat_weight_multiplier": 1.0,
		"is_attacking": false,
		"has_attack_token": false,
		"has_weapon": false,
		"is_structure_broken": false,
	}


## Evaluación simétrica de detección visual 3D (incluye alturas/plataformas) y sonora
## respetando cobertura física, sigilo agachado, velocidad de pasos/carrera y puntos ciegos.
func detect_target_presence(target: Node3D) -> Dictionary:
	if owner_body == null or target == null or not is_instance_valid(target):
		return {"seen": false, "heard": false, "distance": 99.0, "detection_rate": 0.0}

	var profile: Dictionary = _query_enemy_profile(target)
	if not bool(profile.get("alive", true)):
		return {"seen": false, "heard": false, "distance": 99.0, "detection_rate": 0.0}

	var is_stealth: bool = bool(profile.get("is_stealthing", false))
	var is_stealth_fast: bool = bool(profile.get("is_stealth_fast", false))
	var is_sprinting_t: bool = bool(profile.get("is_sprinting", false))
	var move_speed_now: float = float(profile.get("current_speed", 0.0))

	var to_target: Vector3 = target.global_position - owner_body.global_position
	var dy: float = to_target.y
	if absf(dy) > vertical_perception_range:
		return {"seen": false, "heard": false, "distance": 99.0, "detection_rate": 0.0}
	var flat_to: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
	var dist: float = flat_to.length()
	var dist_3d: float = to_target.length()
	if dist_3d > perception_range + 1.5:
		return {"seen": false, "heard": false, "distance": dist_3d, "detection_rate": 0.0}

	var dir_to_target: Vector3 = flat_to / maxf(0.01, dist)
	var dot_val: float = _get_look_forward().dot(dir_to_target)

	# Ángulo vertical de visión (permite detectar jugadores subidos a cajas, contenedores o balcones hasta ~56°)
	var elev_angle_deg: float = rad_to_deg(atan2(dy, maxf(0.35, dist)))
	var within_pitch: bool = elev_angle_deg >= -52.0 and elev_angle_deg <= 58.0

	# En altura abierta sin agacharse el jugador destaca contra el cielo; en sigilo agachado se reduce el rango visual
	var height_vis_mult: float = 1.08 if (dy > 1.2 and not is_stealth) else (0.72 if (dy > 1.2 and is_stealth) else 1.0)
	var effective_sight_range: float = perception_range * (0.64 if is_stealth else 1.0) * height_vis_mult
	var in_focus: bool = dot_val >= _cos_focused and within_pitch
	var in_peripheral: bool = dot_val >= _cos_peripheral and within_pitch

	var has_los_wall: bool = not check_line_of_sight or _has_line_of_sight(target, false)
	var seen: bool = false
	if dist_3d <= effective_sight_range and (in_focus or (in_peripheral and dist_3d < 5.2)):
		if not check_line_of_sight or _has_line_of_sight(target, is_stealth):
			seen = true

	# Detección auditiva continua según postura y velocidad (pasos normales < carrera; sigilo muy silencioso):
	# - Sin paredes: 100% del radio auditivo.
	# - Con pared/esquina intermedia: atenuado al 48% (correr cerca de una esquina sí se oye, sigilo no).
	var hear_rad: float = hearing_radius_standing
	var min_audible_speed: float = 0.85
	if is_sprinting_t or move_speed_now >= 4.0:
		hear_rad = hearing_radius_sprinting
		min_audible_speed = 1.6
	elif is_stealth:
		hear_rad = hearing_radius_stealth_fast if is_stealth_fast else hearing_radius_stealth
		min_audible_speed = 2.65 if is_stealth_fast else 3.15
	if not has_los_wall:
		hear_rad *= 0.48

	var heard: bool = (not seen) and dist_3d <= hear_rad and move_speed_now >= min_audible_speed

	var rate: float = 0.0
	if seen:
		var prox: float = clampf(1.0 - (dist_3d / maxf(1.0, effective_sight_range)), 0.16, 1.0)
		rate = (1.15 + prox * 2.45) * (1.0 if in_focus else 0.52) * (0.58 if is_stealth else 1.0)
		if dist_3d < 3.0 and not is_stealth:
			rate *= 1.85
	elif heard:
		var h_prox: float = clampf(1.0 - (dist_3d / maxf(0.5, hear_rad)), 0.18, 1.0)
		var sprint_boost: float = 1.75 if (is_sprinting_t or move_speed_now >= 4.0) else 0.82
		rate = (0.55 + h_prox * 1.15) * sprint_boost * (1.0 if has_los_wall else 0.62)

	return {
		"seen": seen,
		"heard": heard,
		"in_focus": in_focus,
		"distance": dist_3d,
		"detection_rate": rate,
	}


## Evalúa un evento sonoro puntual (pisada, carrera, caída o lanzamiento de objeto de distracción).
func evaluate_noise_event(
	noise_pos: Vector3,
	noise_radius: float,
	loudness: float,
	noise_type: StringName = &"footstep"
) -> Dictionary:
	if owner_body == null or noise_radius <= 0.1:
		return {"heard": false, "awareness_gain": 0.0, "distance": 99.0, "is_distraction": false}
	var diff: Vector3 = noise_pos - owner_body.global_position
	if absf(diff.y) > vertical_perception_range + 1.0:
		return {"heard": false, "awareness_gain": 0.0, "distance": 99.0, "is_distraction": false}
	var dist_3d: float = diff.length()
	if dist_3d > noise_radius:
		return {"heard": false, "awareness_gain": 0.0, "distance": dist_3d, "is_distraction": false}

	# Atenuación acústica realista a través de paredes
	var occluded: bool = false
	if check_line_of_sight and owner_body.get_world_3d() != null and owner_body.get_world_3d().direct_space_state != null:
		var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			owner_body.global_position + Vector3(0.0, 1.42, 0.0),
			noise_pos + Vector3(0.0, 0.45, 0.0),
			1
		)
		q.exclude = [owner_body.get_rid()]
		occluded = not space.intersect_ray(q).is_empty()

	var eff_radius: float = noise_radius * (0.52 if occluded else 1.0)
	if dist_3d > eff_radius:
		return {"heard": false, "awareness_gain": 0.0, "distance": dist_3d, "is_distraction": false}

	var prox: float = clampf(1.0 - (dist_3d / maxf(0.5, eff_radius)), 0.15, 1.0)
	var is_distraction: bool = (noise_type == &"distraction")
	var gain: float = loudness * (0.28 + prox * 0.65) * (0.62 if occluded else 1.0)
	if is_distraction:
		# Las distracciones llaman fuertemente la atención hacia el objeto pero no revelan al jugador al instante
		gain = clampf(gain, 0.36, 0.72)

	return {
		"heard": true,
		"awareness_gain": gain,
		"distance": dist_3d,
		"is_distraction": is_distraction,
	}


func _has_line_of_sight(target: Node3D, target_crouched: bool = false) -> bool:
	if owner_body == null:
		return true
	var space: PhysicsDirectSpaceState3D = owner_body.get_world_3d().direct_space_state
	var from_pos: Vector3 = owner_body.global_position + Vector3(0.0, 1.46, 0.0)
	# Si el objetivo está agachado en sigilo, las mesas/obstáculos (0.90m) bloquean la vista real
	var target_h: float = 0.68 if target_crouched else 1.28
	var to_pos: Vector3 = target.global_position + Vector3(0.0, target_h, 0.0)
	var excl: Array[RID] = [owner_body.get_rid()]
	if target is CollisionObject3D:
		excl.append((target as CollisionObject3D).get_rid())
	var tree: SceneTree = owner_body.get_tree()
	if tree != null:
		for d_node: Node in tree.get_nodes_in_group(&"env_door"):
			if d_node is InteractiveDoor:
				var door: InteractiveDoor = d_node as InteractiveDoor
				if door.door_body != null and door.is_open:
					excl.append(door.door_body.get_rid())
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_pos, to_pos, 1)
	query.exclude = excl
	var hit: Dictionary = space.intersect_ray(query)
	return hit.is_empty()


func _get_look_forward() -> Vector3:
	var ref_basis: Basis = visual_root.global_transform.basis if visual_root != null else owner_body.global_transform.basis
	var fwd: Vector3 = -ref_basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.001 else Vector3.FORWARD
