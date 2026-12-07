class_name EnemySpawner
extends Marker3D
## Punto de aparición modular de enemigos parametrizable por `spawner_id` y `CharacterStatsResource`.
## Permite configurar oleadas completas desde JSON sin acoplar posiciones fijas en código.

@export var spawner_id: StringName = &"alley_front"
@export var enemy_scene: PackedScene = preload("res://scenes/actors/EnemyBase.tscn")
@export var spawn_scatter_radius: float = 0.85


func spawn_enemy(stats_resource: CharacterStatsResource, parent_container: Node, start_active: bool = true) -> EnemyAIController:
	if enemy_scene == null or parent_container == null:
		push_error("EnemySpawner '%s': enemy_scene o parent_container nulo." % String(spawner_id))
		return null

	var instance: Node = enemy_scene.instantiate()
	if not (instance is EnemyAIController):
		instance.queue_free()
		return null

	var enemy: EnemyAIController = instance as EnemyAIController
	enemy.stats = stats_resource
	enemy.start_active = start_active

	var angle: float = randf() * TAU
	var offset: Vector3 = Vector3(cos(angle), 0.0, sin(angle)) * randf_range(0.0, spawn_scatter_radius)
	parent_container.add_child(enemy)
	enemy.global_position = global_position + offset

	# Si el punto de aparición está junto a una puerta interactiva (`env_door`), la patea/abre dramáticamente al salir
	if start_active:
		for node: Node in get_tree().get_nodes_in_group(&"env_door"):
			if node is InteractiveDoor:
				var door: InteractiveDoor = node as InteractiveDoor
				if door.global_position.distance_to(global_position) <= 2.65:
					door.burst_open_for_spawn()
					break

	return enemy
