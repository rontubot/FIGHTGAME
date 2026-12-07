class_name WeaponProp
extends Area3D
## Arma recogible del entorno perteneciente al grupo `env_weapon` (tubos, bates, barras).
## Al recogerse, reemplaza temporalmente el `MovesetResource` del luchador hasta agotar su durabilidad.

signal weapon_picked_up(weapon: WeaponProp, picker: Node3D)

@export var weapon_name: String = "Lead Pipe"
@export_file("*.json", "*.tres") var weapon_moveset_path: String = "res://data/movesets/weapon_lead_pipe.json"
@export var durability: int = 6
@export var highlight_color: Color = Color(1.0, 0.65, 0.15, 1.0)

var is_picked_up: bool = false
var is_reserved: bool = false
var _visual_mesh: MeshInstance3D = null


func reserve_pickup() -> bool:
	if is_picked_up or is_reserved:
		return false
	is_reserved = true
	return true


func release_reserve() -> void:
	if not is_picked_up:
		is_reserved = false


func _ready() -> void:
	add_to_group(&"env_weapon")

	if has_meta(&"weapon_moveset_path"):
		weapon_moveset_path = str(get_meta(&"weapon_moveset_path"))
	if has_meta(&"weapon_durability"):
		durability = int(get_meta(&"weapon_durability"))

	for child: Node in get_children():
		if child is MeshInstance3D:
			_visual_mesh = child as MeshInstance3D
			break


func set_interactive_highlight(enabled: bool) -> void:
	if _visual_mesh == null:
		return
	var mat: Material = _visual_mesh.get_active_material(0)
	if mat is StandardMaterial3D:
		var std_mat: StandardMaterial3D = mat as StandardMaterial3D
		std_mat.emission_enabled = enabled
		std_mat.emission = highlight_color
		std_mat.emission_energy_multiplier = 0.7 if enabled else 0.0


func consume_pickup(picker: Node3D) -> Dictionary:
	if is_picked_up:
		return {}
	is_picked_up = true
	var payload: Dictionary = {
		"weapon_name": weapon_name,
		"moveset_path": weapon_moveset_path,
		"durability": durability,
	}
	weapon_picked_up.emit(self, picker)
	queue_free()
	return payload
