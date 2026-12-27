class_name InteractiveDoor
extends Node3D
## Puerta física interactiva modular (100% reutilizable en cualquier Stage / UGC).
## - Pertenece al grupo `env_door` (y su hoja rígida `DoorBody` también está en `env_door` y `env_wall`).
## - Se abre/cierra con `[E]`, cede al pasar corriendo o empujarla, y se AZOTA VIOLENTAMENTE con daño extra
##   cuando un luchador es golpeado, empujado o contraatacado contra ella (estilo pelea del pasillo de Daredevil).

signal door_slammed(door: InteractiveDoor, victim: Node3D, slam_dir: Vector3)
signal door_toggled(door: InteractiveDoor, is_open: bool)

@export var door_width: float = 1.05
@export var door_height: float = 2.28
@export var door_thickness: float = 0.08
@export var open_angle_deg: float = 96.0
@export var swing_sign: float = 1.0
@export var starts_open: bool = false
@export var door_color: Color = Color(0.28, 0.20, 0.14, 1.0)
@export var frame_color: Color = Color(0.14, 0.12, 0.10, 1.0)
@export var wall_hp_bonus: float = 13.0
@export var wall_structure_bonus: float = 36.0

var hinge_pivot: Node3D = null
var door_body: StaticBody3D = null
var is_open: bool = false

var _current_angle_deg: float = 0.0
var _angular_vel_deg: float = 0.0
var _built: bool = false
var _slam_cooldown: float = 0.0
var _creak_cooldown: float = 0.0
var _push_active_this_frame: bool = false
## Cola exclusiva de cruce 1-a-1 para NPCs: impide que dos aliados se atasquen saliendo a la vez por el mismo marco
var _passage_owner: Node3D = null
## Cierre automático (portones de arena): segundos que faltan para volver a encajar la hoja; <0 = no se cierra sola
var _close_in: float = -1.0
var _passage_expire_msec: int = 0


func _ready() -> void:
	add_to_group(&"env_door")
	ensure_built()
	if starts_open:
		is_open = true
		_current_angle_deg = open_angle_deg * swing_sign
		if hinge_pivot != null:
			hinge_pivot.rotation.y = deg_to_rad(_current_angle_deg)


func ensure_built() -> void:
	if _built:
		return
	_built = true

	var gritty_sh: Shader = load("res://shaders/gritty_industrial_surface.gdshader") as Shader
	var is_metal_door: bool = (door_color.b >= door_color.r * 0.85)
	var frame_mat: Material = null
	var wood_mat: Material = null
	if gritty_sh != null:
		var prefix: String = "dock_concrete" if is_metal_door else "wainscot_wood"
		var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % prefix) as Texture2D
		var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % prefix) as Texture2D
		var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % prefix) as Texture2D

		var fm: ShaderMaterial = ShaderMaterial.new()
		fm.shader = gritty_sh
		fm.set_shader_parameter(&"surface_mode", 2 if is_metal_door else 1)
		if alb != null and nrm != null and orm != null:
			fm.set_shader_parameter(&"albedo_tex", alb)
			fm.set_shader_parameter(&"normal_tex", nrm)
			fm.set_shader_parameter(&"orm_tex", orm)
			fm.set_shader_parameter(&"use_textures", true)
		fm.set_shader_parameter(&"base_color", frame_color.lightened(0.35))
		fm.set_shader_parameter(&"wear_color", Color(0.10, 0.07, 0.05, 1.0))
		fm.set_shader_parameter(&"uv_scale", 0.65)
		fm.set_shader_parameter(&"rust_grime", 0.55)
		fm.set_shader_parameter(&"wetness", 0.35 if is_metal_door else 0.14)
		fm.set_shader_parameter(&"base_roughness", 0.68)
		fm.set_shader_parameter(&"base_metallic", 0.65 if is_metal_door else 0.05)
		frame_mat = fm

		var wm: ShaderMaterial = ShaderMaterial.new()
		wm.shader = gritty_sh
		wm.set_shader_parameter(&"surface_mode", 2 if is_metal_door else 1)
		if alb != null and nrm != null and orm != null:
			wm.set_shader_parameter(&"albedo_tex", alb)
			wm.set_shader_parameter(&"normal_tex", nrm)
			wm.set_shader_parameter(&"orm_tex", orm)
			wm.set_shader_parameter(&"use_textures", true)
			wm.set_shader_parameter(&"normal_strength", 1.35)
		wm.set_shader_parameter(&"base_color", Color(0.82, 0.74, 0.66, 1.0) if not is_metal_door else Color(0.42, 0.48, 0.50, 1.0))
		wm.set_shader_parameter(&"wear_color", Color(0.14, 0.08, 0.05, 1.0))
		wm.set_shader_parameter(&"uv_scale", 0.70)
		wm.set_shader_parameter(&"rust_grime", 0.55)
		wm.set_shader_parameter(&"wetness", 0.40 if is_metal_door else 0.16)
		wm.set_shader_parameter(&"base_roughness", 0.54 if is_metal_door else 0.64)
		wm.set_shader_parameter(&"base_metallic", 0.62 if is_metal_door else 0.04)
		wood_mat = wm
	else:
		var f_std: StandardMaterial3D = StandardMaterial3D.new()
		f_std.albedo_color = frame_color.darkened(0.18)
		f_std.roughness = 0.76
		frame_mat = f_std
		var w_std: StandardMaterial3D = StandardMaterial3D.new()
		w_std.albedo_color = door_color.darkened(0.22)
		w_std.roughness = 0.68
		wood_mat = w_std

	var brass_mat: StandardMaterial3D = StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.46, 0.36, 0.18, 1.0)
	brass_mat.metallic = 0.85
	brass_mat.roughness = 0.38

	var kick_mat: StandardMaterial3D = StandardMaterial3D.new()
	kick_mat.albedo_color = Color(0.11, 0.10, 0.09, 1.0)
	kick_mat.metallic = 0.78
	kick_mat.roughness = 0.48

	# Marco de puerta (jambas izquierda, derecha y dintel superior)
	_add_frame_box(Vector3(-door_width * 0.5 - 0.04, door_height * 0.5, 0.0), Vector3(0.09, door_height + 0.08, 0.18), frame_mat)
	_add_frame_box(Vector3(door_width * 0.5 + 0.04, door_height * 0.5, 0.0), Vector3(0.09, door_height + 0.08, 0.18), frame_mat)
	_add_frame_box(Vector3(0.0, door_height + 0.05, 0.0), Vector3(door_width + 0.18, 0.10, 0.20), frame_mat)

	# Bisagra en el borde izquierdo (-door_width * 0.5)
	hinge_pivot = Node3D.new()
	hinge_pivot.name = "HingePivot"
	hinge_pivot.position = Vector3(-door_width * 0.5, 0.0, 0.0)
	add_child(hinge_pivot)

	# Cuerpo colisionable de la hoja de puerta
	door_body = StaticBody3D.new()
	door_body.name = "DoorBody"
	door_body.collision_layer = 1
	door_body.collision_mask = 0
	door_body.add_to_group(&"env_door")
	door_body.add_to_group(&"env_wall")
	door_body.set_meta(&"door_controller", self)
	door_body.set_meta(&"env_damage_bonus", wall_hp_bonus)
	door_body.set_meta(&"env_structure_bonus", wall_structure_bonus)
	hinge_pivot.add_child(door_body)

	var col: CollisionShape3D = CollisionShape3D.new()
	var box_shape: BoxShape3D = BoxShape3D.new()
	box_shape.size = Vector3(door_width, door_height, door_thickness)
	col.shape = box_shape
	col.position = Vector3(door_width * 0.5, door_height * 0.5, 0.0)
	door_body.add_child(col)

	# Panel visual de madera con molduras y picaporte metálico
	var panel: MeshInstance3D = MeshInstance3D.new()
	var pm: BoxMesh = BoxMesh.new()
	pm.size = Vector3(door_width, door_height, door_thickness)
	pm.material = wood_mat
	panel.mesh = pm
	panel.position = Vector3(door_width * 0.5, door_height * 0.5, 0.0)
	door_body.add_child(panel)

	# Molduras rehundidas sutiles para lectura visual clara en pasillos oscuros
	for py: float in [0.65, 1.62]:
		var trim: MeshInstance3D = MeshInstance3D.new()
		var tm: BoxMesh = BoxMesh.new()
		tm.size = Vector3(door_width * 0.68, 0.68, door_thickness + 0.018)
		tm.material = frame_mat
		trim.mesh = tm
		trim.position = Vector3(door_width * 0.5, py, 0.0)
		door_body.add_child(trim)

	# Picaporte + cerrojo superior + mirilla + placa protectora metálica inferior + bisagras visibles
	var knob: MeshInstance3D = MeshInstance3D.new()
	var km: BoxMesh = BoxMesh.new()
	km.size = Vector3(0.08, 0.05, door_thickness + 0.12)
	km.material = brass_mat
	knob.mesh = km
	knob.position = Vector3(door_width - 0.14, 1.02, 0.0)
	door_body.add_child(knob)

	var deadbolt: MeshInstance3D = MeshInstance3D.new()
	var dm: CylinderMesh = CylinderMesh.new()
	dm.top_radius = 0.028
	dm.bottom_radius = 0.028
	dm.height = door_thickness + 0.036
	dm.radial_segments = 10
	dm.material = brass_mat
	deadbolt.mesh = dm
	deadbolt.position = Vector3(door_width - 0.14, 1.18, 0.0)
	deadbolt.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	door_body.add_child(deadbolt)

	var peephole: MeshInstance3D = MeshInstance3D.new()
	var phm: CylinderMesh = CylinderMesh.new()
	phm.top_radius = 0.018
	phm.bottom_radius = 0.018
	phm.height = door_thickness + 0.022
	phm.radial_segments = 10
	phm.material = brass_mat
	peephole.mesh = phm
	peephole.position = Vector3(door_width * 0.5, 1.56, 0.0)
	peephole.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	door_body.add_child(peephole)

	var kickplate: MeshInstance3D = MeshInstance3D.new()
	var kpm: BoxMesh = BoxMesh.new()
	kpm.size = Vector3(door_width - 0.08, 0.24, door_thickness + 0.012)
	kpm.material = kick_mat
	kickplate.mesh = kpm
	kickplate.position = Vector3(door_width * 0.5, 0.13, 0.0)
	door_body.add_child(kickplate)

	for hy: float in [0.38, 1.14, 1.92]:
		var hinge_b: MeshInstance3D = MeshInstance3D.new()
		var hbm: CylinderMesh = CylinderMesh.new()
		hbm.top_radius = 0.016
		hbm.bottom_radius = 0.016
		hbm.height = 0.11
		hbm.radial_segments = 8
		hbm.material = kick_mat
		hinge_b.mesh = hbm
		hinge_b.position = Vector3(0.008, hy, door_thickness * 0.52)
		door_body.add_child(hinge_b)


func _physics_process(delta: float) -> void:
	if _slam_cooldown > 0.0:
		_slam_cooldown = maxf(0.0, _slam_cooldown - delta)
	if _creak_cooldown > 0.0:
		_creak_cooldown = maxf(0.0, _creak_cooldown - delta)
	if hinge_pivot == null:
		return

	# Bisagra física libre con rozamiento realista: la puerta se mueve exactamente según el empuje recibido
	# y se frena/asienta naturalmente donde la dejes sin volver mágicamente a un ángulo prefijado.
	var damping: float = 3.2 if _push_active_this_frame else 5.8
	_angular_vel_deg *= exp(-damping * delta)
	if not _push_active_this_frame:
		_angular_vel_deg = move_toward(_angular_vel_deg, 0.0, 95.0 * delta)
	# Cierre por muelle: solo cuando nadie está empujando ni cruzando el marco
	if _close_in >= 0.0:
		if _push_active_this_frame or get_passage_owner() != null:
			_close_in = maxf(_close_in, 0.8)
		else:
			_close_in = maxf(0.0, _close_in - delta)
			if _close_in <= 0.0:
				_angular_vel_deg = clampf(-_current_angle_deg * 3.4, -150.0, 150.0)
				if absf(_current_angle_deg) < 1.2:
					_current_angle_deg = 0.0
					_angular_vel_deg = 0.0
					_close_in = -1.0
	_push_active_this_frame = false

	_current_angle_deg += _angular_vel_deg * delta

	var min_ang: float = -112.0
	var max_ang: float = 112.0
	if _current_angle_deg < min_ang:
		_current_angle_deg = min_ang
		_angular_vel_deg = absf(_angular_vel_deg) * 0.25
	elif _current_angle_deg > max_ang:
		_current_angle_deg = max_ang
		_angular_vel_deg = -absf(_angular_vel_deg) * 0.25

	hinge_pivot.rotation.y = deg_to_rad(_current_angle_deg)
	is_open = absf(_current_angle_deg) > 22.0


## Devuelve el punto más cercano sobre la hoja física de la puerta a una posición dada (en coordenadas globales).
func get_closest_point_on_panel(world_pos: Vector3) -> Vector3:
	if hinge_pivot == null:
		return global_position + Vector3(0.0, 1.05, 0.0)
	var hinge_p: Vector3 = hinge_pivot.global_position
	var panel_dir: Vector3 = hinge_pivot.global_transform.basis.x
	panel_dir.y = 0.0
	panel_dir = panel_dir.normalized() if panel_dir.length_squared() > 0.001 else Vector3.RIGHT
	var along: float = clampf((world_pos - hinge_p).dot(panel_dir), 0.12, door_width - 0.08)
	return hinge_p + panel_dir * along + Vector3(0.0, 1.05, 0.0)


## Empuje físico real por contacto/brazo del jugador o NPC:
## convierte la velocidad real del personaje en par angular de bisagra para que la puerta ceda al ritmo exacto de tu movimiento.
func push_by_actor(actor_pos: Vector3, intended_world_vel: Vector3, delta: float) -> bool:
	if hinge_pivot == null:
		return false
	var flat_vel: Vector3 = Vector3(intended_world_vel.x, 0.0, intended_world_vel.z)
	if flat_vel.length_squared() < 0.02:
		return false

	var hinge_p: Vector3 = hinge_pivot.global_position
	var panel_dir: Vector3 = hinge_pivot.global_transform.basis.x
	panel_dir.y = 0.0
	panel_dir = panel_dir.normalized() if panel_dir.length_squared() > 0.001 else Vector3.RIGHT

	var panel_normal: Vector3 = hinge_pivot.global_transform.basis.z
	panel_normal.y = 0.0
	panel_normal = panel_normal.normalized() if panel_normal.length_squared() > 0.001 else Vector3.BACK

	var to_actor: Vector3 = actor_pos - hinge_p
	to_actor.y = 0.0
	var along: float = to_actor.dot(panel_dir)
	var signed_perp: float = to_actor.dot(panel_normal)
	if along < -0.25 or along > door_width + 0.35 or absf(signed_perp) > 0.98:
		return false

	# Solo empujar si el personaje se mueve HACIA la hoja de la puerta (no alejándose de ella)
	var push_speed: float = flat_vel.dot(panel_normal)
	if signed_perp * push_speed > 0.0:
		return false

	var lever_arm: float = clampf(along, 0.30, door_width)
	# En Godot (+Y arriba), rotar +X hacia +Z corresponde a ángulo negativo (-Y)
	var target_ang_vel: float = -rad_to_deg(push_speed / lever_arm) * 1.48
	target_ang_vel = clampf(target_ang_vel, -320.0, 320.0)

	var was_nearly_still: bool = absf(_angular_vel_deg) < 18.0
	_angular_vel_deg = lerpf(_angular_vel_deg, target_ang_vel, clampf(delta * 16.0, 0.0, 1.0))
	_push_active_this_frame = true

	if was_nearly_still and absf(target_ang_vel) > 26.0 and _creak_cooldown <= 0.0:
		_creak_cooldown = 0.70
		SoundManager.play_sfx_3d(&"door_open", global_position + Vector3(0.0, 1.1, 0.0), -3.5, randf_range(0.92, 1.08), 180)
	return true


## Patada / irrupción dramática cuando refuerzos enemigos salen de una habitación hacia el pasillo.
func burst_open_for_spawn() -> void:
	is_open = true
	_angular_vel_deg = 440.0 * swing_sign
	SoundManager.play_sfx_3d(&"door_slam", global_position + Vector3(0.0, 1.1, 0.0), 1.0, 0.96, 180)
	door_toggled.emit(self, true)


## Deja la puerta con muelle: pasados `delay_sec` segundos sin que nadie la cruce, vuelve a cerrarse sola.
func close_after(delay_sec: float) -> void:
	_close_in = maxf(0.1, delay_sec)


## Apertura decidida de puerta por un NPC que la atraviesa rumbo a `target_pos`:
## empuja la hoja completamente fuera de su trayectoria para jamás quedar atascado ni rebotar.
func npc_open_through(actor_pos: Vector3, target_pos: Vector3, aggressive: bool = false) -> void:
	if hinge_pivot == null:
		return
	var local_actor: Vector3 = to_local(actor_pos)
	var local_target: Vector3 = to_local(target_pos)
	var swing_dir: float = -1.0 if (local_target.z - local_actor.z) >= 0.0 else 1.0
	var desired_ang: float = 98.0 * swing_dir
	var angle_diff: float = desired_ang - _current_angle_deg
	if absf(angle_diff) > 12.0:
		var spd: float = 520.0 if aggressive else 340.0
		_angular_vel_deg = clampf(signf(angle_diff) * spd, -560.0, 560.0)
		_push_active_this_frame = true
		if _creak_cooldown <= 0.0:
			_creak_cooldown = 0.65
			SoundManager.play_sfx_3d(&"door_slam" if aggressive else &"door_open", global_position + Vector3(0.0, 1.1, 0.0), 0.5 if aggressive else -2.5, randf_range(0.92, 1.08), 160)
	is_open = true


## Reserva exclusiva de paso (fila india 1-a-1): solo un NPC cruza el umbral a la vez mientras los aliados esperan a distancia.
func try_claim_passage(actor: Node3D, duration_sec: float = 2.4) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	var now_ms: int = Time.get_ticks_msec()
	_refresh_passage_owner(now_ms)
	if _passage_owner == null or _passage_owner == actor:
		_passage_owner = actor
		_passage_expire_msec = now_ms + int(maxf(0.5, duration_sec) * 1000.0)
		return true
	# Si `actor` ya está físicamente mucho más cerca del umbral que el dueño anterior, ceder prioridad al que está delante
	var d_actor: float = Vector2(actor.global_position.x - global_position.x, actor.global_position.z - global_position.z).length()
	var d_owner: float = Vector2(_passage_owner.global_position.x - global_position.x, _passage_owner.global_position.z - global_position.z).length()
	if d_actor + 0.45 < d_owner and d_owner > 1.05:
		_passage_owner = actor
		_passage_expire_msec = now_ms + int(maxf(0.5, duration_sec) * 1000.0)
		return true
	return false


func release_passage(actor: Node3D) -> void:
	if actor != null and _passage_owner == actor:
		_passage_owner = null
		_passage_expire_msec = 0


func is_passage_occupied_by_other(actor: Node3D) -> bool:
	_refresh_passage_owner(Time.get_ticks_msec())
	return _passage_owner != null and _passage_owner != actor


func get_passage_owner() -> Node3D:
	_refresh_passage_owner(Time.get_ticks_msec())
	return _passage_owner


func _refresh_passage_owner(now_ms: int) -> void:
	if _passage_owner == null:
		return
	if not is_instance_valid(_passage_owner) or now_ms >= _passage_expire_msec:
		_passage_owner = null
		_passage_expire_msec = 0
		return
	if _passage_owner is FighterBase:
		var fb: FighterBase = _passage_owner as FighterBase
		if fb.combat_component == null or not fb.combat_component.is_alive():
			_passage_owner = null
			_passage_expire_msec = 0
			return
	var d_xz: float = Vector2(_passage_owner.global_position.x - global_position.x, _passage_owner.global_position.z - global_position.z).length()
	if d_xz > 1.75 or absf(_passage_owner.global_position.y - global_position.y) > 1.65:
		_passage_owner = null
		_passage_expire_msec = 0


## Emboscada ambiental con puerta: si el NPC está de un lado y el objetivo pegado al otro,
## patea/azota la hoja directamente contra el rival con daño real y aturdimiento.
func npc_slam_at_target(attacker: Node3D, victim: Node3D) -> bool:
	if hinge_pivot == null or attacker == null or victim == null or not is_instance_valid(victim):
		return false
	if _slam_cooldown > 0.0:
		return false
	var local_att: Vector3 = to_local(attacker.global_position)
	var local_vic: Vector3 = to_local(victim.global_position)
	# Deben estar en lados opuestos de la hoja (o el objetivo pegado a la trayectoria de apertura)
	if absf(local_vic.z) > 1.45 or absf(local_vic.x) > door_width * 0.95:
		return false
	if local_att.z * local_vic.z > 0.18:
		return false

	_slam_cooldown = 1.65
	var swing_dir: float = -1.0 if (local_vic.z - local_att.z) >= 0.0 else 1.0
	is_open = true
	_angular_vel_deg = 640.0 * swing_dir
	SoundManager.play_sfx_3d(&"door_slam", global_position + Vector3(0.0, 1.15, 0.0), 2.5, randf_range(0.88, 1.02), 140)
	door_slammed.emit(self, victim, (victim.global_position - global_position).normalized())

	if victim.has_method(&"receive_hit"):
		var slam_atk: AttackData = AttackData.new()
		slam_atk.attack_id = &"env_door_slam_ambush"
		slam_atk.display_name = "Portazo Sorpresa"
		slam_atk.attack_type = CombatEnums.AttackType.ENVIRONMENTAL
		slam_atk.attack_height = CombatEnums.AttackHeight.MID
		slam_atk.attack_direction = CombatEnums.AttackDirection.CENTER
		slam_atk.hp_damage = 9.0
		slam_atk.structure_damage = 26.0
		slam_atk.knockback_force = 5.2
		slam_atk.hitstop_duration = 0.055
		var push_d: Vector3 = victim.global_position - attacker.global_position
		push_d.y = 0.0
		push_d = push_d.normalized() if push_d.length_squared() > 0.001 else Vector3.FORWARD
		victim.call(&"receive_hit", attacker, slam_atk, push_d, get_closest_point_on_panel(victim.global_position), int(CombatEnums.BodyPart.TORSO))
	return true


## Impacto violento de un cuerpo (golpe, empujón o contraataque `[E]`) contra la puerta:
## la puerta vuela abierta con golpe seco y rebote físico real.
func slam_with_body(victim: Node3D, impact_dir: Vector3, impact_strength: float = 1.0) -> void:
	if _slam_cooldown > 0.0:
		return
	_slam_cooldown = 0.32
	var local_dir: Vector3 = global_transform.basis.inverse() * impact_dir
	var dir_sign: float = 1.0 if local_dir.z <= 0.0 else -1.0
	is_open = true
	_angular_vel_deg = clampf(520.0 * impact_strength, 300.0, 760.0) * dir_sign
	SoundManager.play_sfx_3d(&"door_slam", global_position + Vector3(0.0, 1.15, 0.0), 2.0, randf_range(0.90, 1.04), 120)
	door_slammed.emit(self, victim, impact_dir)


func _compute_swing_away_from(actor_pos: Vector3) -> float:
	var local_p: Vector3 = to_local(actor_pos)
	return -1.0 if local_p.z < 0.0 else 1.0


func _add_frame_box(pos: Vector3, box_size: Vector3, mat: Material) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = box_size
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	add_child(mi)
