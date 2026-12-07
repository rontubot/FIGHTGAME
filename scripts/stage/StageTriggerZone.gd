class_name StageTriggerZone
extends Area3D
## Zona `Area3D` reutilizable para detonar fases de un Stage cuando el protagonista la cruza.

signal player_entered_zone(trigger_id: StringName, player: PlayerController)

@export var trigger_id: StringName = &"alley_ignition_trigger"
@export var one_shot: bool = true

var _triggered: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _triggered and one_shot:
		return
	if body is PlayerController:
		_triggered = true
		player_entered_zone.emit(trigger_id, body as PlayerController)
		if one_shot:
			set_deferred(&"monitoring", false)
