class_name EnemySpawner
extends Marker3D
## Punto de aparición modular de enemigos parametrizable por `spawner_id` y `CharacterStatsResource`.
## Soporta aparición realista sin pop-in: detrás de puertas cerradas (`DOOR_BREACH`), subiendo escaleras
## desde un tramo ciego (`STAIR_ASCENT`) o doblando una esquina oculta (`CORNER_EMERGE`), con verificación
## real de línea de visión (oclusión física) y waypoints de entrada hacia el combate.

enum EntryMode {
	NONE,
	DOOR_BREACH,
	STAIR_ASCENT,
	CORNER_EMERGE,
}

@export var spawner_id: StringName = &"alley_front"
@export var enemy_scene: PackedScene = preload("res://scenes/actors/EnemyBase.tscn")
@export var spawn_scatter_radius: float = 0.45
@export var entry_mode: EntryMode = EntryMode.NONE
@export var entry_door_path: NodePath
@export var entry_waypoints_local: PackedVector3Array = PackedVector3Array()
@export var already_knows_target: bool = false
@export var require_occlusion: bool = true


func is_occluded_from_viewer(viewer_pos: Vector3) -> bool:
	var world: World3D = get_world_3d()
	if world == null or world.direct_space_state == null:
		return true
	var from_p: Vector3 = viewer_pos + Vector3(0.0, 1.48, 0.0)
	var to_p: Vector3 = global_position + Vector3(0.0, 1.32, 0.0)
	if from_p.distance_squared_to(to_p) < 2.25:
		return false
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return true
	return false


func spawn_enemy(
	stats_resource: CharacterStatsResource,
	parent_container: Node,
	start_active: bool = true,
	force_knows_target: bool = false
) -> EnemyAIController:
	if enemy_scene == null or parent_container == null:
		push_error("EnemySpawner '%s': enemy_scene o parent_container nulo." % String(spawner_id))
		return null

	var instance: Node = enemy_scene.instantiate()
	if not (instance is EnemyAIController):
		instance.queue_free()
		return null

	var enemy: EnemyAIController = instance as EnemyAIController
	enemy.stats = stats_resource
	var should_hunt: bool = start_active or already_knows_target or force_knows_target
	enemy.start_active = should_hunt

	var spawn_pos: Vector3 = _pick_non_overlapping_spawn_position()
	parent_container.add_child(enemy)
	enemy.global_position = spawn_pos

	# Si el spawner está en un pasillo oscuro de refuerzo (entry_mode == CORNER_EMERGE), solo añadir ruta cuando sale a pelear
	var world_waypoints: Array[Vector3] = []
	if should_hunt:
		for wp_local: Vector3 in entry_waypoints_local:
			world_waypoints.append(global_position + wp_local)

	# Si el modo es DOOR_BREACH o hay puerta física junto al spawner, patearla abriéndola dramáticamente
	if should_hunt:
		var breach_door: InteractiveDoor = _resolve_entry_door()
		if breach_door != null:
			breach_door.burst_open_for_spawn()
			if world_waypoints.is_empty():
				var door_n: Vector3 = breach_door.global_transform.basis.z
				door_n.y = 0.0
				door_n = door_n.normalized() if door_n.length_squared() > 0.001 else Vector3.FORWARD
				var to_spawner: Vector3 = global_position - breach_door.global_position
				to_spawner.y = 0.0
				var out_sign: float = -1.0 if to_spawner.dot(door_n) >= 0.0 else 1.0
				world_waypoints.append(breach_door.global_position + Vector3(0.0, 0.05, 0.0))
				world_waypoints.append(breach_door.global_position + door_n * (out_sign * 1.35) + Vector3(0.0, 0.05, 0.0))
		elif entry_mode == EntryMode.STAIR_ASCENT or entry_mode == EntryMode.CORNER_EMERGE:
			if SoundManager != null:
				SoundManager.play_sfx_3d(&"aggro_threat", global_position + Vector3(0.0, 1.55, 0.0), -1.0, randf_range(0.86, 1.06), 450)

	if not world_waypoints.is_empty():
		var face_dir: Vector3 = world_waypoints[0] - enemy.global_position
		face_dir.y = 0.0
		if face_dir.length_squared() > 0.01:
			enemy.rotate_visual_toward(face_dir, 1.0)
		enemy.set_entry_route(world_waypoints, 6.5)

	return enemy


func _resolve_entry_door() -> InteractiveDoor:
	if not entry_door_path.is_empty():
		var explicit_door: Node = get_node_or_null(entry_door_path)
		if explicit_door is InteractiveDoor:
			return explicit_door as InteractiveDoor

	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	var max_dist: float = 3.25 if entry_mode == EntryMode.DOOR_BREACH else 2.65
	var best_door: InteractiveDoor = null
	var best_d: float = max_dist
	for node: Node in tree.get_nodes_in_group(&"env_door"):
		if node is InteractiveDoor:
			var door: InteractiveDoor = node as InteractiveDoor
			if absf(door.global_position.y - global_position.y) > 1.6:
				continue
			var d: float = door.global_position.distance_to(global_position)
			if d <= best_d:
				best_d = d
				best_door = door
	return best_door


## Elige una posición libre de solapamiento (>= 1.38m de cualquier aliado vivo y sin atravesar muros)
## para que varios refuerzos dentro de un cuarto jamás nazcan pegados ni se atasquen al cruzar la puerta.
func _pick_non_overlapping_spawn_position() -> Vector3:
	var base_p: Vector3 = global_position
	var min_ally_dist: float = 1.38
	var tree: SceneTree = get_tree()
	if tree == null:
		return base_p

	var nearby_allies: Array[Vector3] = []
	for node: Node in tree.get_nodes_in_group(&"enemies"):
		if node is FighterBase:
			var fb: FighterBase = node as FighterBase
			if fb.combat_component != null and fb.combat_component.is_alive():
				if absf(fb.global_position.y - base_p.y) <= 1.6 and fb.global_position.distance_squared_to(base_p) <= 20.0:
					nearby_allies.append(fb.global_position)

	if nearby_allies.is_empty():
		var a0: float = randf() * TAU
		var r0: float = minf(spawn_scatter_radius, 0.24) if entry_mode != EntryMode.NONE else spawn_scatter_radius
		return base_p + Vector3(cos(a0), 0.0, sin(a0)) * randf_range(0.0, r0)

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if get_world_3d() != null else null
	var best_pos: Vector3 = base_p
	var best_clearance: float = -1.0
	for ring_i: int in range(2):
		var rad: float = 1.42 + float(ring_i) * 0.95
		for k: int in range(12):
			var ang: float = (TAU / 12.0) * float(k) + float(ring_i) * 0.26
			var cand: Vector3 = base_p + Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
			if space != null:
				var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					base_p + Vector3(0.0, 1.0, 0.0),
					cand + Vector3(0.0, 1.0, 0.0),
					1
				)
				if not space.intersect_ray(q).is_empty():
					continue
			var min_d: float = 99.0
			for ap: Vector3 in nearby_allies:
				var d: float = Vector2(cand.x - ap.x, cand.z - ap.z).length()
				min_d = minf(min_d, d)
			if min_d >= min_ally_dist:
				return cand
			if min_d > best_clearance:
				best_clearance = min_d
				best_pos = cand
	return best_pos
