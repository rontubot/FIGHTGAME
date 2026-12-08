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

	var angle: float = randf() * TAU
	var scatter_r: float = minf(spawn_scatter_radius, 0.28) if entry_mode != EntryMode.NONE else spawn_scatter_radius
	var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * randf_range(0.0, scatter_r)
	parent_container.add_child(enemy)
	enemy.global_position = global_position + offset

	# Configurar ruta de entrada física (salir del cuarto por la puerta, subir escalera o doblar esquina)
	var world_waypoints: Array[Vector3] = []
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
