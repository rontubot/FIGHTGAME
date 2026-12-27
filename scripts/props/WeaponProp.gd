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
var _pipe_main_mat: StandardMaterial3D = null
var _label_3d: Label3D = null
var _fall_vel_y: float = 0.0
var _is_grounded_settled: bool = false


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
		elif child is Label3D:
			_label_3d = child as Label3D
			_label_3d.layers = PlanarReflection.LAYER_HIDDEN # sin reflejo en los charcos
			_label_3d.modulate = Color(0.90, 0.72, 0.34, 0.92)
			_label_3d.position = Vector3(0.0, 0.42, 0.0)
			if durability < 6:
				_label_3d.text = "[E] %s (%d)" % [weapon_name, durability]
			else:
				_label_3d.text = "[E] %s" % weapon_name
	_build_detailed_pipe_visual()
	call_deferred("_snap_initial_ground")


func _snap_initial_ground() -> void:
	if not is_inside_tree():
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0.0, 0.35, 0.0),
		global_position - Vector3(0.0, 4.0, 0.0),
		1
	)
	var hit: Dictionary = space.intersect_ray(q)
	if not hit.is_empty():
		var gy: float = (hit["position"] as Vector3).y
		# Si está a menos de 0.35m del suelo/mesa, apoyar al ras exacto; si está más alto, dejarlo caer con gravedad real
		if global_position.y - gy <= 0.35:
			global_position.y = gy
			_fall_vel_y = 0.0
			_is_grounded_settled = true


func _physics_process(delta: float) -> void:
	if is_picked_up or not is_inside_tree():
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		global_position + Vector3(0.0, 0.25, 0.0),
		global_position - Vector3(0.0, 6.0, 0.0),
		1
	)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return
	var gy: float = (hit["position"] as Vector3).y
	var gap: float = global_position.y - gy
	if gap > 0.008 or _fall_vel_y > 0.05:
		_is_grounded_settled = false
		_fall_vel_y -= 13.8 * delta
		global_position.y += _fall_vel_y * delta
		if global_position.y <= gy:
			global_position.y = gy
			if _fall_vel_y < -2.2:
				# Pequeño rebote metálico realista al tocar el suelo
				_fall_vel_y = -_fall_vel_y * 0.24
				if SoundManager != null:
					SoundManager.play_sfx_3d(&"block_impact", global_position, -4.5, randf_range(1.12, 1.28), 70)
			else:
				_fall_vel_y = 0.0
				_is_grounded_settled = true
	elif not _is_grounded_settled:
		global_position.y = gy
		_fall_vel_y = 0.0
		_is_grounded_settled = true


func _build_detailed_pipe_visual() -> void:
	if _visual_mesh != null:
		_visual_mesh.visible = false

	var root: Node3D = Node3D.new()
	root.name = "DetailedPipeVisual"
	# Radio real del tubo = 0.028m -> apoyado exactamente al ras del suelo (sin flotar)
	root.position = Vector3(0.0, 0.028, 0.0)
	root.rotation_degrees = Vector3(0.0, 12.0, 0.0)
	add_child(root)

	_pipe_main_mat = StandardMaterial3D.new()
	_pipe_main_mat.albedo_color = Color(0.18, 0.19, 0.21, 1.0)
	_pipe_main_mat.metallic = 0.84
	_pipe_main_mat.roughness = 0.42

	var rust_mat: StandardMaterial3D = StandardMaterial3D.new()
	rust_mat.albedo_color = Color(0.22, 0.11, 0.07, 1.0)
	rust_mat.metallic = 0.56
	rust_mat.roughness = 0.68

	var tape_mat: StandardMaterial3D = StandardMaterial3D.new()
	tape_mat.albedo_color = Color(0.06, 0.06, 0.065, 1.0)
	tape_mat.roughness = 0.92

	# Tubo principal de acero oscuro apoyado en el suelo
	var shaft: MeshInstance3D = MeshInstance3D.new()
	var sc: CylinderMesh = CylinderMesh.new()
	sc.top_radius = 0.024
	sc.bottom_radius = 0.024
	sc.height = 0.94
	sc.radial_segments = 14
	sc.material = _pipe_main_mat
	shaft.mesh = sc
	shaft.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	root.add_child(shaft)

	# Cinta negra gastada en la empuñadura
	var grip: MeshInstance3D = MeshInstance3D.new()
	var gc: CylinderMesh = CylinderMesh.new()
	gc.top_radius = 0.028
	gc.bottom_radius = 0.028
	gc.height = 0.22
	gc.radial_segments = 14
	gc.material = tape_mat
	grip.mesh = gc
	grip.position = Vector3(0.0, 0.0, 0.30)
	grip.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	root.add_child(grip)

	# Collarín roscado oxidado y codo de hierro en el extremo de impacto
	var collar: MeshInstance3D = MeshInstance3D.new()
	var cc: CylinderMesh = CylinderMesh.new()
	cc.top_radius = 0.032
	cc.bottom_radius = 0.032
	cc.height = 0.065
	cc.radial_segments = 14
	cc.material = rust_mat
	collar.mesh = cc
	collar.position = Vector3(0.0, 0.0, -0.44)
	collar.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	root.add_child(collar)

	var elbow: MeshInstance3D = MeshInstance3D.new()
	var ec: CylinderMesh = CylinderMesh.new()
	ec.top_radius = 0.027
	ec.bottom_radius = 0.027
	ec.height = 0.10
	ec.radial_segments = 12
	ec.material = rust_mat
	elbow.mesh = ec
	elbow.position = Vector3(0.042, 0.0, -0.47)
	elbow.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	root.add_child(elbow)


func set_interactive_highlight(enabled: bool) -> void:
	if _pipe_main_mat != null:
		_pipe_main_mat.emission_enabled = enabled
		_pipe_main_mat.emission = highlight_color
		_pipe_main_mat.emission_energy_multiplier = 0.32 if enabled else 0.0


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
