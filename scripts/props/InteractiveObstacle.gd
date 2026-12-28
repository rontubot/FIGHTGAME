class_name InteractiveObstacle
extends Node
## Controlador físico y visual modular para todo obstáculo interactivo del escenario (`env_low_obstacle`):
## cajas de madera, mesas industriales, pallets de carga y radiadores.
## - Mejora automáticamente bloques greybox a cajas reforzadas con tablones/esquineros o mesas con patas metálicas.
## - Reacciona físicamente a saltos parkour, empujones, choques en dodge y estampados de enemigos:
##   se desplaza por el suelo (sin atravesar paredes), se inclina/vibra con resorte amortiguado,
##   empuja objetos apoyados encima y, si es de madera/mobiliario, se astilla y rompe en pedazos al recibir impactos duros.

enum ObstacleKind {
	WOOD_CRATE,
	INDUSTRIAL_TABLE,
	METAL_FIXTURE,
}

enum SizeTier {
	MEDIUM,
	LARGE,
}

const META_CONTROLLER: StringName = &"interactive_obstacle_ctrl"

var body: StaticBody3D = null
var kind: ObstacleKind = ObstacleKind.WOOD_CRATE
var size_tier: SizeTier = SizeTier.MEDIUM
var box_size: Vector3 = Vector3(1.2, 0.9, 1.2)
var max_durability: float = 100.0
var durability: float = 100.0
var is_breakable: bool = true
var is_broken: bool = false

var _visual_pivot: Node3D = null
var _tilt_angles: Vector2 = Vector2.ZERO
var _tilt_vel: Vector2 = Vector2.ZERO
var _squash_y: float = 0.0
var _squash_vel: float = 0.0
var _slide_vel: Vector3 = Vector3.ZERO
var _shove_active_timer: float = 0.0
var _shove_kicker: Node3D = null
var _shove_hit_victims: Array[int] = []
var _last_impact_ms: int = 0
var _damage_tint_meshes: Array[MeshInstance3D] = []


## Escanea todos los nodos `env_low_obstacle` de la escena actual y los actualiza con físicas y detalle 3D real.
static func upgrade_scene_obstacles(tree: SceneTree) -> void:
	if tree == null:
		return
	var nodes: Array[Node] = tree.get_nodes_in_group(&"env_low_obstacle")
	for node: Node in nodes:
		if not is_instance_valid(node) or not (node is StaticBody3D):
			continue
		var sb: StaticBody3D = node as StaticBody3D
		if sb.has_meta(META_CONTROLLER):
			continue
		var ctrl: InteractiveObstacle = InteractiveObstacle.new()
		ctrl.name = "InteractiveObstacleCtrl"
		sb.add_child(ctrl)
		ctrl.initialize_on_body(sb)


static func get_controller(node: Node) -> InteractiveObstacle:
	if node == null or not is_instance_valid(node):
		return null
	if node.has_meta(META_CONTROLLER):
		var v: Variant = node.get_meta(META_CONTROLLER)
		if v is InteractiveObstacle and is_instance_valid(v):
			return v as InteractiveObstacle
	return null


func initialize_on_body(target_body: StaticBody3D) -> void:
	body = target_body
	if body == null:
		return
	body.set_meta(META_CONTROLLER, self)

	# Leer tamaño real del BoxShape3D
	for child: Node in body.get_children():
		if child is CollisionShape3D:
			var cs: CollisionShape3D = child as CollisionShape3D
			if cs.shape is BoxShape3D:
				box_size = (cs.shape as BoxShape3D).size
				break

	var lname: String = body.name.to_lower()
	var footprint_area: float = box_size.x * box_size.z
	if lname.contains("radiator") or lname.contains("metal") or lname.contains("steel") or lname.contains("concrete"):
		kind = ObstacleKind.METAL_FIXTURE
		size_tier = SizeTier.LARGE
		is_breakable = false
		max_durability = 999.0
	elif lname.contains("table") or lname.contains("desk") or lname.contains("mesa"):
		kind = ObstacleKind.INDUSTRIAL_TABLE
		# Las mesas son medianas: pueden patearse de cerca (arrastre corto + micro-stun) y también usarse en contraataques
		size_tier = SizeTier.MEDIUM
		is_breakable = true
		max_durability = 100.0
	else:
		kind = ObstacleKind.WOOD_CRATE
		# Cajas grandes (huella >= 1.85 m2, p.ej. AlleyCrateNorth / cajas pesadas de carga) -> LARGE; pallets/cajas compactas -> MEDIUM
		size_tier = SizeTier.LARGE if footprint_area >= 1.85 else SizeTier.MEDIUM
		is_breakable = true
		max_durability = 120.0 if size_tier == SizeTier.LARGE else 90.0

	durability = max_durability
	if not body.has_meta(&"env_vault_height"):
		body.set_meta(&"env_vault_height", box_size.y)
	body.set_meta(&"env_box_size", box_size)

	_upgrade_visuals()


func _physics_process(delta: float) -> void:
	if is_broken or body == null or not is_instance_valid(body):
		return

	var dt: float = minf(delta, 0.05)

	# 1. Deslizamiento físico real por el suelo (con comprobación de pared y choque micro-stun contra luchadores si fue pateado)
	if _shove_active_timer > 0.0:
		_shove_active_timer = maxf(0.0, _shove_active_timer - dt)
	if _slide_vel.length_squared() > 0.0004:
		var step: Vector3 = _slide_vel * dt
		step.y = 0.0
		if _can_slide_step(step):
			body.global_position += step
			_nudge_resting_throwables(step, _slide_vel)
			if _shove_active_timer > 0.0:
				_check_shove_fighter_collision(_slide_vel)
		else:
			# Rebote sordo al topar la caja contra la pared
			_tilt_vel += Vector2(-_slide_vel.z * 2.4, _slide_vel.x * 2.4)
			_slide_vel = Vector3.ZERO
			_shove_active_timer = 0.0
		var drag_rate: float = 11.8 if _shove_active_timer > 0.0 else 9.5
		_slide_vel = _slide_vel.move_toward(Vector3.ZERO, drag_rate * dt)
		if _slide_vel.length_squared() <= 0.04:
			_shove_active_timer = 0.0

	# 2. Resorte amortiguado de balanceo/inclinación y compresión vertical del mueble/caja
	if _visual_pivot != null:
		var stiffness: float = 82.0
		var damping: float = 11.5
		_tilt_vel.x += (-stiffness * _tilt_angles.x - damping * _tilt_vel.x) * dt
		_tilt_vel.y += (-stiffness * _tilt_angles.y - damping * _tilt_vel.y) * dt
		_tilt_angles += _tilt_vel * dt
		_tilt_angles.x = clampf(_tilt_angles.x, -0.32, 0.32)
		_tilt_angles.y = clampf(_tilt_angles.y, -0.32, 0.32)

		_squash_vel += (-110.0 * _squash_y - 13.0 * _squash_vel) * dt
		_squash_y = clampf(_squash_y + _squash_vel * dt, -0.14, 0.08)

		_visual_pivot.rotation.x = _tilt_angles.x
		_visual_pivot.rotation.z = _tilt_angles.y
		_visual_pivot.position.y = _squash_y * 0.35
		_visual_pivot.scale = Vector3(1.0 - _squash_y * 0.25, 1.0 + _squash_y, 1.0 - _squash_y * 0.25)


## Devuelve la altura Y exacta de la superficie superior en coordenadas del mundo.
func get_top_world_y() -> float:
	if body == null:
		return 0.9
	return body.global_position.y + box_size.y * 0.5


## Reacción táctil cuando un luchador hace Parkour / Vault / Roll apoyándose en la caja o mesa.
func react_to_vault(push_dir: Vector3, strength: float = 1.0) -> void:
	if is_broken or body == null:
		return
	var flat_dir: Vector3 = Vector3(push_dir.x, 0.0, push_dir.z)
	if flat_dir.length_squared() > 0.001:
		flat_dir = flat_dir.normalized()
	else:
		flat_dir = Vector3.FORWARD

	# Compresión del apoyo + leve vaivén y desplazamiento realista
	_squash_vel -= 1.35 * clampf(strength, 0.6, 1.6)
	var local_dir: Vector3 = body.global_transform.basis.inverse() * flat_dir
	_tilt_vel += Vector2(local_dir.z * 2.1, -local_dir.x * 2.1) * clampf(strength, 0.6, 1.5)
	if kind != ObstacleKind.METAL_FIXTURE:
		_slide_vel += flat_dir * (0.45 * clampf(strength, 0.5, 1.4))

	var top_pos: Vector3 = body.global_position + Vector3(0.0, box_size.y * 0.5, 0.0)
	SoundManager.play_sfx_3d(&"footstep_wet", top_pos, -1.5, 0.84 if kind == ObstacleKind.WOOD_CRATE else 1.08, 70)
	_spawn_impact_chips(top_pos, flat_dir, 5)
	_jostle_nearby_throwables(flat_dir, 2.2 * strength)


## Patada pesada a un objeto MEDIANO (mesa o caja mediana): se arrastra poco por su peso
## y si golpea a alguien lo empuja con micro-stun sin hacerle daño letal.
func kick_shove(push_dir: Vector3, kicker: Node3D) -> bool:
	if is_broken or body == null or size_tier != SizeTier.MEDIUM or kind == ObstacleKind.METAL_FIXTURE:
		return false
	var flat_dir: Vector3 = Vector3(push_dir.x, 0.0, push_dir.z)
	if flat_dir.length_squared() < 0.001:
		return false
	flat_dir = flat_dir.normalized()

	var local_dir: Vector3 = body.global_transform.basis.inverse() * flat_dir
	_tilt_vel += Vector2(local_dir.z * 3.4, -local_dir.x * 3.4)
	_squash_vel -= 0.95
	# Empuje pesado corto (~0.65-0.95m de arrastre con alta fricción)
	_slide_vel = flat_dir * 3.95
	_shove_active_timer = 0.36
	_shove_kicker = kicker
	_shove_hit_victims.clear()

	var hit_pos: Vector3 = body.global_position + Vector3(0.0, box_size.y * 0.35, 0.0)
	SoundManager.play_sfx_3d(&"wall_slam", hit_pos, -2.2, 0.78 if kind == ObstacleKind.INDUSTRIAL_TABLE else 0.86, 80)
	_spawn_impact_chips(hit_pos, flat_dir, 4)
	_jostle_nearby_throwables(flat_dir, 2.6)
	return true


func _check_shove_fighter_collision(vel: Vector3) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or body == null:
		return
	var push_dir: Vector3 = Vector3(vel.x, 0.0, vel.z)
	if push_dir.length_squared() < 0.04:
		return
	push_dir = push_dir.normalized()
	var hit_radius: float = maxf(box_size.x, box_size.z) * 0.52 + 0.44

	for grp: StringName in [&"enemies", &"player"]:
		for node: Node in tree.get_nodes_in_group(grp):
			if not (node is FighterBase) or node == _shove_kicker:
				continue
			var f: FighterBase = node as FighterBase
			var fid: int = f.get_instance_id()
			if _shove_hit_victims.has(fid):
				continue
			var diff: Vector3 = f.global_position - body.global_position
			if absf(diff.y) > 1.25:
				continue
			if Vector2(diff.x, diff.z).length() > hit_radius:
				continue
			if f.combat_component != null and f.combat_component.is_alive():
				_shove_hit_victims.append(fid)
				# 0 daño de HP: solo empuje físico + micro-stun por el peso de la mesa/caja arrastrada
				f.combat_component.apply_heavy_object_shove_microstun(push_dir, 4.1, 0.65, 16.0)
				SoundManager.play_sfx_3d(&"block_impact", f.global_position + Vector3(0.0, 0.95, 0.0), 0.5, 0.82, 90)
				_slide_vel *= 0.42
				var local_d: Vector3 = body.global_transform.basis.inverse() * push_dir
				_tilt_vel -= Vector2(local_d.z * 2.2, -local_d.x * 2.2)


## Reacción física fuerte cuando un luchador choca al esquivar, tropieza o es estampado contra el objeto.
## Devuelve true si el objeto se rompió en pedazos por este impacto.
func apply_physical_impact(impact_dir: Vector3, impact_strength: float, damage_amount: float = 28.0) -> bool:
	if is_broken or body == null:
		return false
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_impact_ms < 110:
		return false
	_last_impact_ms = now_ms

	var flat_dir: Vector3 = Vector3(impact_dir.x, 0.0, impact_dir.z)
	if flat_dir.length_squared() > 0.001:
		flat_dir = flat_dir.normalized()
	else:
		flat_dir = Vector3.FORWARD

	var s: float = clampf(impact_strength, 0.4, 2.2)
	var local_dir: Vector3 = body.global_transform.basis.inverse() * flat_dir
	_tilt_vel += Vector2(local_dir.z * 4.8 * s, -local_dir.x * 4.8 * s)
	_squash_vel -= 1.8 * s

	if kind != ObstacleKind.METAL_FIXTURE:
		_slide_vel += flat_dir * clampf(1.85 * s, 0.6, 3.6)

	var hit_pos: Vector3 = body.global_position + Vector3(0.0, box_size.y * 0.35, 0.0)
	SoundManager.play_sfx_3d(&"wall_slam", hit_pos, -2.5 + s * 1.4, 0.92 if kind == ObstacleKind.WOOD_CRATE else 1.26, 80)
	_spawn_impact_chips(hit_pos, flat_dir, int(round(6.0 + s * 6.0)))
	_jostle_nearby_throwables(flat_dir, 4.2 * s)

	if is_breakable and damage_amount > 0.0:
		durability = maxf(0.0, durability - damage_amount)
		_apply_damage_visual_wear()
		if durability <= 0.0:
			_shatter_obstacle(flat_dir, s)
			return true
	return false


func _can_slide_step(step: Vector3) -> bool:
	if body == null or step.length_squared() < 0.00001:
		return false
	var space: PhysicsDirectSpaceState3D = body.get_world_3d().direct_space_state
	if space == null:
		return false
	var dir: Vector3 = step.normalized()
	var half_extent: float = maxf(absf(dir.x) * box_size.x * 0.5, absf(dir.z) * box_size.z * 0.5)
	var from_p: Vector3 = body.global_position + Vector3(0.0, 0.12, 0.0)
	var to_p: Vector3 = from_p + dir * (half_extent + step.length() + 0.14)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	q.exclude = [body.get_rid()]
	if not space.intersect_ray(q).is_empty():
		return false

	# Comprobar que sigue habiendo suelo bajo la nueva posición
	var dest_center: Vector3 = body.global_position + step
	var q_floor: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		dest_center + Vector3(0.0, 0.25, 0.0),
		dest_center - Vector3(0.0, box_size.y * 0.5 + 0.45, 0.0),
		1
	)
	q_floor.exclude = [body.get_rid()]
	return not space.intersect_ray(q_floor).is_empty()


func _nudge_resting_throwables(step: Vector3, vel: Vector3) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or body == null:
		return
	var top_y: float = get_top_world_y()
	var radius: float = maxf(box_size.x, box_size.z) * 0.65
	for node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if not (node is ThrowableProp):
			continue
		var prop: ThrowableProp = node as ThrowableProp
		if prop.is_thrown or prop.freeze:
			continue
		var diff: Vector3 = prop.global_position - body.global_position
		if absf(prop.global_position.y - top_y) < 0.45 and Vector2(diff.x, diff.z).length() <= radius:
			prop.global_position += step * 0.85
			prop.apply_central_impulse(vel * 0.35 + Vector3(0.0, 0.4, 0.0))


func _jostle_nearby_throwables(push_dir: Vector3, impulse: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or body == null:
		return
	var radius: float = maxf(box_size.x, box_size.z) * 0.85 + 0.45
	for node: Node in tree.get_nodes_in_group(&"env_throwable"):
		if not (node is ThrowableProp):
			continue
		var prop: ThrowableProp = node as ThrowableProp
		if prop.is_thrown or prop.freeze:
			continue
		var diff: Vector3 = prop.global_position - body.global_position
		if absf(diff.y) < 1.25 and Vector2(diff.x, diff.z).length() <= radius:
			var kick_v: Vector3 = (push_dir + Vector3(randf_range(-0.35, 0.35), 0.55, randf_range(-0.35, 0.35))).normalized() * impulse
			prop.apply_central_impulse(kick_v)
			prop.apply_torque_impulse(Vector3(randf_range(-2.5, 2.5), randf_range(-2.5, 2.5), randf_range(-2.5, 2.5)))


func _apply_damage_visual_wear() -> void:
	var ratio: float = clampf(durability / maxf(1.0, max_durability), 0.0, 1.0)
	var darken: float = (1.0 - ratio) * 0.28
	for mi: MeshInstance3D in _damage_tint_meshes:
		if not is_instance_valid(mi):
			continue
		var mat: Material = mi.get_active_material(0)
		if mat is StandardMaterial3D:
			var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
			dup.albedo_color = dup.albedo_color.darkened(darken * 0.45)
			dup.roughness = minf(0.96, dup.roughness + 0.08)
			mi.set_surface_override_material(0, dup)


func _shatter_obstacle(impact_dir: Vector3, strength: float) -> void:
	if is_broken or body == null:
		return
	is_broken = true
	var center: Vector3 = body.global_position
	SoundManager.play_sfx_3d(&"wall_slam", center + Vector3(0.0, 0.4, 0.0), 2.5, 0.78, 40)
	_spawn_broken_planks(center, impact_dir, strength)
	_spawn_impact_chips(center + Vector3(0.0, 0.3, 0.0), impact_dir, 22)
	_jostle_nearby_throwables(impact_dir, 6.2)

	# Desactivar colisión al instante y retirar el obstáculo destruido
	body.remove_from_group(&"env_low_obstacle")
	body.collision_layer = 0
	body.collision_mask = 0
	body.queue_free()


func _spawn_broken_planks(center: Vector3, impact_dir: Vector3, strength: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var plank_col: Color = Color(0.32, 0.22, 0.14, 1.0) if kind == ObstacleKind.WOOD_CRATE else Color(0.24, 0.22, 0.20, 1.0)
	var plank_count: int = 7
	for i: int in range(plank_count):
		var plank: RigidBody3D = RigidBody3D.new()
		plank.collision_layer = 8
		plank.collision_mask = 1
		plank.mass = 1.1

		var p_size: Vector3 = Vector3(
			randf_range(0.32, 0.68),
			randf_range(0.04, 0.08),
			randf_range(0.10, 0.18)
		)
		var col: CollisionShape3D = CollisionShape3D.new()
		var sh: BoxShape3D = BoxShape3D.new()
		sh.size = p_size
		col.shape = sh
		plank.add_child(col)

		var mi: MeshInstance3D = MeshInstance3D.new()
		var bm: BoxMesh = BoxMesh.new()
		bm.size = p_size
		var mat: StandardMaterial3D = _make_pbr_obstacle_mat("wainscot_wood", Color(0.86, 0.78, 0.68, 1.0).darkened(randf_range(0.0, 0.22)), 0.76, 0.02, Vector3(1.2, 1.0, 1.0))
		bm.material = mat
		mi.mesh = bm
		plank.add_child(mi)

		tree.current_scene.add_child(plank)
		plank.global_position = center + Vector3(
			randf_range(-box_size.x * 0.35, box_size.x * 0.35),
			randf_range(-0.10, box_size.y * 0.42),
			randf_range(-box_size.z * 0.35, box_size.z * 0.35)
		)
		var burst_dir: Vector3 = (impact_dir * 0.85 + Vector3(randf_range(-0.7, 0.7), randf_range(0.45, 1.05), randf_range(-0.7, 0.7))).normalized()
		plank.linear_velocity = burst_dir * randf_range(2.8, 5.8) * clampf(strength, 0.8, 1.5)
		plank.angular_velocity = Vector3(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))

		tree.create_timer(4.5).timeout.connect(func() -> void:
			if is_instance_valid(plank):
				plank.queue_free()
		)


func _spawn_impact_chips(origin: Vector3, push_dir: Vector3, amount: int) -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.94
	particles.amount = maxi(4, amount)
	particles.lifetime = 0.48

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	var dir_n: Vector3 = (push_dir + Vector3(0.0, 0.55, 0.0)).normalized()
	pmat.direction = dir_n
	pmat.spread = 75.0
	pmat.initial_velocity_min = 1.6
	pmat.initial_velocity_max = 4.6
	pmat.gravity = Vector3(0.0, -11.0, 0.0)
	pmat.angular_velocity_min = -280.0
	pmat.angular_velocity_max = 280.0
	particles.process_material = pmat

	var chip: BoxMesh = BoxMesh.new()
	chip.size = Vector3(0.06, 0.03, 0.09)
	var smat: StandardMaterial3D = StandardMaterial3D.new()
	if kind == ObstacleKind.METAL_FIXTURE:
		smat.albedo_color = Color(1.0, 0.76, 0.34, 1.0)
		smat.emission_enabled = true
		smat.emission = Color(1.0, 0.65, 0.20, 1.0)
		smat.emission_energy_multiplier = 2.0
	else:
		smat.albedo_color = Color(0.42, 0.28, 0.16, 1.0)
		smat.roughness = 0.82
	chip.material = smat
	particles.draw_pass_1 = chip

	tree.current_scene.add_child(particles)
	particles.global_position = origin
	particles.emitting = true
	tree.create_timer(0.75).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)


func _upgrade_visuals() -> void:
	if body == null:
		return

	# Para radiadores u objetos metálicos ya estilizados, solo agrupar sus mallas existentes en un pivote reactivo
	var existing_meshes: Array[MeshInstance3D] = []
	for child: Node in body.get_children():
		if child is MeshInstance3D:
			existing_meshes.append(child as MeshInstance3D)

	_visual_pivot = Node3D.new()
	_visual_pivot.name = "PhysicalVisualPivot"
	body.add_child(_visual_pivot)

	if kind == ObstacleKind.METAL_FIXTURE:
		for mi: MeshInstance3D in existing_meshes:
			mi.reparent(_visual_pivot, false)
			_damage_tint_meshes.append(mi)
		return

	# Reemplazar el cubo plano greybox por una caja de carga detallada o mesa industrial con patas reales y texturas PBR
	var base_color: Color = Color(0.84, 0.76, 0.68, 1.0)
	for mi: MeshInstance3D in existing_meshes:
		var m: Material = mi.get_active_material(0)
		if m is StandardMaterial3D:
			base_color = (m as StandardMaterial3D).albedo_color.lightened(0.32)
		mi.visible = false

	if kind == ObstacleKind.INDUSTRIAL_TABLE:
		_build_industrial_table_visual(_visual_pivot, base_color)
	else:
		_build_reinforced_crate_visual(_visual_pivot, base_color)
	# Una caja son unas 30 piezas: se unen por material
	var parts: Array[MeshInstance3D] = []
	var worn: Dictionary[Material, bool] = {}
	for child: Node in _visual_pivot.get_children():
		parts.append(child as MeshInstance3D)
	for mi: MeshInstance3D in _damage_tint_meshes:
		worn[mi.get_active_material(0)] = true
	_damage_tint_meshes.clear()
	for mi: MeshInstance3D in MeshMerge.merge(parts, _visual_pivot):
		if worn.has(mi.get_active_material(0)):
			_damage_tint_meshes.append(mi)


func _build_reinforced_crate_visual(parent: Node3D, base_color: Color) -> void:
	var sx: float = box_size.x
	var sy: float = box_size.y
	var sz: float = box_size.z

	var inner_mat: StandardMaterial3D = _make_pbr_obstacle_mat("wainscot_wood", base_color.darkened(0.08), 0.68, 0.03, Vector3(1.2, 1.2, 1.0))
	var frame_mat: StandardMaterial3D = _make_pbr_obstacle_mat("wainscot_wood", base_color.lightened(0.08), 0.56, 0.05, Vector3(1.6, 1.6, 1.0))
	var iron_mat: StandardMaterial3D = _make_pbr_obstacle_mat("shutter", Color(0.58, 0.64, 0.70, 1.0), 0.72, 0.78, Vector3(1.4, 1.4, 1.0))

	# Núcleo de tablones interiores (ligeramente remetido para crear sombra real)
	_add_part(parent, Vector3.ZERO, Vector3(sx * 0.90, sy * 0.92, sz * 0.90), inner_mat, true)

	# 4 postes verticales de esquina
	var post_t: float = clampf(minf(sx, sz) * 0.10, 0.06, 0.12)
	for ix: float in [-1.0, 1.0]:
		for iz: float in [-1.0, 1.0]:
			var px: float = ix * (sx * 0.5 - post_t * 0.5)
			var pz: float = iz * (sz * 0.5 - post_t * 0.5)
			_add_part(parent, Vector3(px, 0.0, pz), Vector3(post_t, sy, post_t), frame_mat, true)
			# Esquineros metálicos superior e inferior
			_add_part(parent, Vector3(px, sy * 0.5 - 0.045, pz), Vector3(post_t + 0.018, 0.09, post_t + 0.018), iron_mat, false)
			_add_part(parent, Vector3(px, -sy * 0.5 + 0.045, pz), Vector3(post_t + 0.018, 0.09, post_t + 0.018), iron_mat, false)

	# Marcos horizontales (arriba, medio y abajo) en las 4 caras
	var rail_h: float = clampf(sy * 0.12, 0.07, 0.11)
	var rail_d: float = 0.055
	for y_off: float in [sy * 0.5 - rail_h * 0.5, 0.0, -sy * 0.5 + rail_h * 0.5]:
		_add_part(parent, Vector3(0.0, y_off, sz * 0.5 - rail_d * 0.45), Vector3(sx, rail_h, rail_d), frame_mat, true)
		_add_part(parent, Vector3(0.0, y_off, -sz * 0.5 + rail_d * 0.45), Vector3(sx, rail_h, rail_d), frame_mat, true)
		_add_part(parent, Vector3(sx * 0.5 - rail_d * 0.45, y_off, 0.0), Vector3(rail_d, rail_h, sz), frame_mat, true)
		_add_part(parent, Vector3(-sx * 0.5 + rail_d * 0.45, y_off, 0.0), Vector3(rail_d, rail_h, sz), frame_mat, true)

	# Tapa superior con tablones separados (se ve increíble al hacer vault/parkour encima)
	var slat_count: int = 3
	var slat_z: float = (sz * 0.92) / float(slat_count) - 0.025
	for i: int in range(slat_count):
		var z_pos: float = -sz * 0.46 + (float(i) + 0.5) * ((sz * 0.92) / float(slat_count))
		_add_part(parent, Vector3(0.0, sy * 0.5 - 0.02, z_pos), Vector3(sx * 0.96, 0.04, maxf(0.08, slat_z)), frame_mat, true)

	# Refuerzos diagonales en caras frontal y trasera
	var diag_len: float = sqrt(pow(sx * 0.78, 2.0) + pow(sy * 0.76, 2.0))
	var diag_ang: float = atan2(sy * 0.76, sx * 0.78)
	for fz: float in [sz * 0.47, -sz * 0.47]:
		var diag: MeshInstance3D = _add_part(parent, Vector3(0.0, 0.0, fz), Vector3(diag_len, 0.075, 0.04), frame_mat, true)
		diag.rotation.z = diag_ang


func _build_industrial_table_visual(parent: Node3D, base_color: Color) -> void:
	var sx: float = box_size.x
	var sy: float = box_size.y
	var sz: float = box_size.z

	var top_mat: StandardMaterial3D = _make_pbr_obstacle_mat("hallway_wood", base_color.lightened(0.10), 0.40, 0.08, Vector3(1.5, 1.2, 1.0))
	var steel_mat: StandardMaterial3D = _make_pbr_obstacle_mat("shutter", Color(0.56, 0.62, 0.68, 1.0), 0.55, 0.80, Vector3(1.4, 1.4, 1.0))

	# Tablero superior sólido con borde metálico
	var top_h: float = 0.085
	_add_part(parent, Vector3(0.0, sy * 0.5 - top_h * 0.5, 0.0), Vector3(sx, top_h, sz), top_mat, true)
	_add_part(parent, Vector3(0.0, sy * 0.5 - top_h - 0.025, 0.0), Vector3(sx * 0.94, 0.05, sz * 0.90), steel_mat, false)

	# 4 patas de acero + barras de refuerzo inferior
	var leg_h: float = maxf(0.25, sy - top_h)
	var leg_t: float = 0.068
	var leg_y: float = -sy * 0.5 + leg_h * 0.5
	for ix: float in [-1.0, 1.0]:
		for iz: float in [-1.0, 1.0]:
			_add_part(parent, Vector3(ix * (sx * 0.5 - 0.08), leg_y, iz * (sz * 0.5 - 0.08)), Vector3(leg_t, leg_h, leg_t), steel_mat, false)

	var brace_y: float = -sy * 0.5 + 0.18
	_add_part(parent, Vector3(0.0, brace_y, 0.0), Vector3(sx - 0.16, 0.045, 0.045), steel_mat, false)
	_add_part(parent, Vector3(sx * 0.5 - 0.08, brace_y, 0.0), Vector3(0.045, 0.045, sz - 0.16), steel_mat, false)
	_add_part(parent, Vector3(-sx * 0.5 + 0.08, brace_y, 0.0), Vector3(0.045, 0.045, sz - 0.16), steel_mat, false)


func _add_part(parent: Node3D, local_pos: Vector3, sz: Vector3, mat: Material, track_damage: bool) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = local_pos
	parent.add_child(mi)
	if track_damage:
		_damage_tint_meshes.append(mi)
	return mi


func _make_pbr_obstacle_mat(tex_prefix: String, tint: Color, rough: float, metal: float, uv_sc: Vector3) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = tint
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % tex_prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % tex_prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % tex_prefix) as Texture2D
	if alb != null:
		m.albedo_texture = alb
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 1.25
	if orm != null:
		m.ao_enabled = true
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.roughness = rough
	m.metallic = metal
	m.metallic_specular = 0.72
	m.uv1_scale = uv_sc
	return m


func _make_std_mat(col: Color, rough: float, met: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	return m
