class_name ThrowableProp
extends RigidBody3D
## Objeto físico interactivo perteneciente al grupo `env_throwable` (botellas, ladrillos, microondas, armas lanzadas).
## - Puede ser lanzado por el jugador (rueda del mouse o `[E]`) o por enemigos.
## - Al volar hacia un luchador, activa su aviso `[E]` en el aire para que pueda esquivarlo limpiamente sin daño.

signal prop_hit_fighter(prop: ThrowableProp, victim: Node3D, damage: float)
signal prop_shattered(prop: ThrowableProp)

@export var display_name: String = "Bottle"
@export var throw_damage: float = 10.0
@export var throw_structure_damage: float = 20.0
@export var throw_speed: float = 16.5
@export var break_on_impact: bool = true
@export var max_uses: int = 2
@export var impact_knockback: float = 4.6
@export var highlight_color: Color = Color(0.15, 0.85, 0.95, 1.0)

var is_thrown: bool = false
var is_claimed: bool = false
var thrower: Node3D = null
var remaining_uses: int = 2
var _armed_timer: float = 0.0
var _launch_grace_timer: float = 0.0
var _rethrow_cooldown: float = 0.0
var _needs_ground_settle: bool = false
var _ground_settle_timer: float = 0.0
var _is_broken: bool = false
var _visual_mesh: MeshInstance3D = null
var _fighter_sensor: Area3D = null
var _foot_kick_cooldown: float = 0.0
var _evaded_by: Array[Node] = []
var _notified_targets: Array[Node3D] = []


func _ready() -> void:
	add_to_group(&"env_throwable")
	# Colisión sólida SOLO contra Mundo (1) y otros Props (8): JAMÁS bloquea ni dispara al jugador/enemigos al pisarlo
	collision_layer = 8
	collision_mask = 9
	linear_damp = 0.65
	angular_damp = 1.4
	contact_monitor = true
	max_contacts_reported = 6
	body_entered.connect(_on_body_entered)
	_setup_fighter_hit_sensor()

	if has_meta(&"throw_damage"):
		throw_damage = float(get_meta(&"throw_damage"))
	if has_meta(&"throw_structure_damage"):
		throw_structure_damage = float(get_meta(&"throw_structure_damage"))

	# Balancear daño de props del escenario para que sean herramienta táctica (no daño excesivo)
	throw_damage = clampf(throw_damage * 0.56, 7.0, 13.0)
	throw_structure_damage = clampf(throw_structure_damage * 0.48, 14.0, 26.0)

	# Botellas/vidrio se rompen al 1er impacto; objetos duros (microondas/cajas/extintores/armas) aguantan max_uses (2) antes de partirse
	var lower_name: String = display_name.to_lower()
	if lower_name.contains("bottle") or lower_name.contains("botella") or lower_name.contains("glass") or lower_name.contains("vidrio"):
		max_uses = 1
	remaining_uses = maxi(1, max_uses)

	for child: Node in get_children():
		if child is MeshInstance3D:
			_visual_mesh = child as MeshInstance3D
			break


func _physics_process(delta: float) -> void:
	if _is_broken:
		return
	if _launch_grace_timer > 0.0:
		_launch_grace_timer = maxf(0.0, _launch_grace_timer - delta)
	if _rethrow_cooldown > 0.0:
		_rethrow_cooldown = maxf(0.0, _rethrow_cooldown - delta)
	if _foot_kick_cooldown > 0.0:
		_foot_kick_cooldown = maxf(0.0, _foot_kick_cooldown - delta)

	if is_thrown:
		_armed_timer -= delta
		if _fighter_sensor != null:
			for b: Node3D in _fighter_sensor.get_overlapping_bodies():
				if b != thrower and not _evaded_by.has(b) and b.has_method(&"receive_hit"):
					_on_body_entered(b)
					break
		if is_thrown and (_armed_timer <= 0.0 or (_launch_grace_timer <= 0.0 and linear_velocity.length() < 2.2)):
			_end_flight(true)
	else:
		# Si un luchador camina encima del vaso/objeto en el suelo, el objeto rueda suavemente sin afectar al personaje
		if _foot_kick_cooldown <= 0.0 and not freeze and _fighter_sensor != null:
			for b: Node3D in _fighter_sensor.get_overlapping_bodies():
				if b is CharacterBody3D:
					_nudge_prop_from_footstep(b as CharacterBody3D)
					break
		if _needs_ground_settle:
			# Debe caer bien al suelo y quedar prácticamente quieto durante 0.55s antes de poder relanzarse
			var speed_now: float = linear_velocity.length()
			var settled_now: bool = speed_now < 0.45 and absf(linear_velocity.y) < 0.25 and _is_resting_on_ground()
			if settled_now:
				_ground_settle_timer += delta
				if _ground_settle_timer >= 0.55:
					_needs_ground_settle = false
					_ground_settle_timer = 0.0
			else:
				_ground_settle_timer = 0.0


## True solo si el objeto está entero, apoyado y quieto en el suelo y fuera de cooldown (jamás relanzable en el aire).
func can_be_thrown() -> bool:
	if _is_broken or is_thrown or is_claimed or remaining_uses <= 0:
		return false
	if _needs_ground_settle or _rethrow_cooldown > 0.0:
		return false
	if linear_velocity.length() > 0.85 or absf(linear_velocity.y) > 0.35:
		return false
	return true


func launch_toward(target_world_pos: Vector3, source_actor: Node3D, speed_multiplier: float = 1.0, is_kick_launch: bool = false, custom_origin: Vector3 = Vector3.ZERO) -> void:
	if _is_broken or is_thrown or remaining_uses <= 0:
		return
	if _needs_ground_settle or _rethrow_cooldown > 0.0:
		return
	_clear_evaded_exceptions()
	_clear_projectile_notifications()
	thrower = source_actor
	is_thrown = true
	is_claimed = true
	_needs_ground_settle = true
	_ground_settle_timer = 0.0
	_armed_timer = 2.4
	_launch_grace_timer = 0.09

	if source_actor is PhysicsBody3D:
		add_collision_exception_with(source_actor)

	if custom_origin != Vector3.ZERO:
		global_position = custom_origin
	else:
		# Elevar levemente del suelo al lanzar/patear para evitar roce inmediato en el frame 0
		global_position += Vector3(0.0, 0.16 if is_kick_launch else 0.14, 0.0)
	var origin: Vector3 = global_position + Vector3(0.0, 0.14 if is_kick_launch else 0.24, 0.0)
	var target_h: float = 0.78 if is_kick_launch else 1.05
	var to_target: Vector3 = (target_world_pos + Vector3(0.0, target_h, 0.0)) - origin
	var dist: float = to_target.length()
	var dir: Vector3 = to_target.normalized() if dist > 0.05 else (-source_actor.global_transform.basis.z if source_actor != null else Vector3.FORWARD)
	var arc_lift: float = clampf(dist * (0.055 if is_kick_launch else 0.042), 0.10 if is_kick_launch else 0.07, 0.34)
	var launch_dir: Vector3 = (dir + Vector3(0.0, arc_lift, 0.0)).normalized()

	freeze = false
	continuous_cd = true
	linear_damp = 0.12
	angular_damp = 0.25
	linear_velocity = launch_dir * (throw_speed * speed_multiplier)
	if is_kick_launch:
		angular_velocity = Vector3(randf_range(9.0, 15.0), randf_range(-5.0, 5.0), randf_range(-10.0, 10.0))
	else:
		angular_velocity = Vector3(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0), randf_range(-8.0, 8.0))

	_notify_incoming_projectile_targets(origin, target_world_pos, linear_velocity.length())


## Marca que un luchador esquivó este objeto en el aire: pasa de largo sin colisionar ni hacer daño.
func mark_evaded_by(actor: Node) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	if not _evaded_by.has(actor):
		_evaded_by.append(actor)
	if actor is PhysicsBody3D:
		add_collision_exception_with(actor as PhysicsBody3D)


func is_evaded_by(actor: Node) -> bool:
	return _evaded_by.has(actor)


func set_interactive_highlight(enabled: bool) -> void:
	if _visual_mesh == null:
		return
	var mat: Material = _visual_mesh.get_active_material(0)
	if mat is StandardMaterial3D:
		var std_mat: StandardMaterial3D = mat as StandardMaterial3D
		std_mat.emission_enabled = enabled and can_be_thrown()
		std_mat.emission = highlight_color
		std_mat.emission_energy_multiplier = 0.65 if (enabled and can_be_thrown()) else 0.0


func _build_hit_attack() -> AttackData:
	var hit_attack: AttackData = AttackData.new()
	hit_attack.attack_id = &"env_throwable_hit"
	hit_attack.display_name = display_name + " Impact"
	hit_attack.attack_type = CombatEnums.AttackType.THROW
	hit_attack.attack_height = CombatEnums.AttackHeight.HIGH
	hit_attack.attack_direction = CombatEnums.AttackDirection.CENTER
	hit_attack.hp_damage = throw_damage
	hit_attack.structure_damage = throw_structure_damage
	hit_attack.guard_break = false
	hit_attack.knockback_force = impact_knockback
	return hit_attack


func _notify_incoming_projectile_targets(origin: Vector3, target_pos: Vector3, speed: float) -> void:
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var target_group: StringName = &"player" if (thrower != null and thrower.is_in_group(&"enemies")) else &"enemies"
	var seg: Vector3 = target_pos - origin
	seg.y = 0.0
	var seg_len: float = maxf(0.1, seg.length())
	var seg_dir: Vector3 = seg / seg_len
	var preview_atk: AttackData = _build_hit_attack()

	for node: Node in tree.get_nodes_in_group(target_group):
		if not (node is Node3D) or node == thrower:
			continue
		var cand: Node3D = node as Node3D
		var to_cand: Vector3 = cand.global_position - origin
		to_cand.y = 0.0
		var along: float = to_cand.dot(seg_dir)
		if along < 0.35 or along > seg_len + 2.6:
			continue
		var closest_pt: Vector3 = origin + seg_dir * clampf(along, 0.0, seg_len + 1.5)
		closest_pt.y = cand.global_position.y
		if cand.global_position.distance_to(closest_pt) > 2.35:
			continue

		var dodge_c: AdaptiveDodgeComponent = cand.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
		if dodge_c != null:
			var flight_window: float = clampf(along / maxf(4.0, speed) + 0.14, 0.36, 1.35)
			dodge_c.register_incoming_projectile(self, thrower, preview_atk, flight_window)
			_notified_targets.append(cand)


func _clear_projectile_notifications() -> void:
	for t: Node3D in _notified_targets:
		if is_instance_valid(t):
			var dodge_c: AdaptiveDodgeComponent = t.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
			if dodge_c != null:
				dodge_c.clear_incoming_projectile(self)
	_notified_targets.clear()


func _clear_evaded_exceptions() -> void:
	for actor: Node in _evaded_by:
		if is_instance_valid(actor) and actor is PhysicsBody3D:
			remove_collision_exception_with(actor as PhysicsBody3D)
	_evaded_by.clear()


func _on_body_entered(body: Node) -> void:
	if not is_thrown or _is_broken:
		return
	if body == thrower or _evaded_by.has(body):
		return

	if body.has_method(&"receive_hit"):
		var hit_attack: AttackData = _build_hit_attack()
		# Un Jefe en buen estado es muy ágil y suele esquivar proyectiles frontales si no está atacando
		if body is EnemyAIController:
			var boss_ai: EnemyAIController = body as EnemyAIController
			if boss_ai.is_boss and not boss_ai.is_boss_low_balance() and boss_ai.combat_component != null and boss_ai.combat_component.can_move():
				if randf() < 0.72 and boss_ai.dodge_component != null:
					mark_evaded_by(body)
					boss_ai.combat_component.enter_evade_state(0.28)
					boss_ai.dodge_component.trigger_ai_evade(CombatEnums.DodgeManeuver.SLIP_RIGHT if randf() < 0.5 else CombatEnums.DodgeManeuver.SLIP_LEFT, 0.28, thrower)
					return

		# Si el luchador está inclinado en Guardia Plantada / Agachado justo al llegar, también lo evade limpio en el aire
		var dodge_c: AdaptiveDodgeComponent = body.get_node_or_null("Components/AdaptiveDodgeComponent") as AdaptiveDodgeComponent
		if dodge_c != null and dodge_c.can_evade_attack(hit_attack, thrower):
			mark_evaded_by(body)
			dodge_c.clear_incoming_projectile(self)
			return

		var hit_dir: Vector3 = linear_velocity.normalized() if linear_velocity.length_squared() > 0.01 else Vector3.FORWARD
		body.call(&"receive_hit", thrower, hit_attack, hit_dir, global_position)
		if body is Node3D:
			prop_hit_fighter.emit(self, body as Node3D, throw_damage)
		# Rebote físico realista hacia atrás/arriba al golpear al rival antes de caer al suelo
		linear_velocity = (-hit_dir * 2.4) + Vector3(randf_range(-1.1, 1.1), 1.8, randf_range(-1.1, 1.1))
		angular_velocity = Vector3(randf_range(-10.0, 10.0), randf_range(-10.0, 10.0), randf_range(-10.0, 10.0))
		_finish_impact(true)
	elif body.is_in_group(&"env_door"):
		if body.has_meta(&"door_controller"):
			var door_v: Variant = body.get_meta(&"door_controller")
			if door_v is InteractiveDoor:
				(door_v as InteractiveDoor).slam_with_body(self, linear_velocity.normalized(), 0.9)
		_finish_impact(true)
	elif _launch_grace_timer <= 0.0 and (body.is_in_group(&"env_wall") or linear_velocity.length() > 5.5):
		SoundManager.play_sfx_3d(&"wall_slam", global_position, -3.5, 1.15, 90)
		_finish_impact(true)


func _setup_fighter_hit_sensor() -> void:
	if _fighter_sensor != null:
		return
	_fighter_sensor = Area3D.new()
	_fighter_sensor.name = "FighterHitSensor"
	_fighter_sensor.collision_layer = 0
	_fighter_sensor.collision_mask = 6 # Capa 2 (Player) + Capa 3 (Enemy)
	_fighter_sensor.monitoring = true
	_fighter_sensor.monitorable = false
	add_child(_fighter_sensor)

	var col: CollisionShape3D = CollisionShape3D.new()
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = 0.26
	col.shape = sph
	col.position = Vector3(0.0, 0.21, 0.0)
	_fighter_sensor.add_child(col)
	_fighter_sensor.body_entered.connect(_on_fighter_sensor_entered)


func _on_fighter_sensor_entered(body: Node) -> void:
	if _is_broken:
		return
	if is_thrown:
		_on_body_entered(body)
	elif body is CharacterBody3D and not freeze:
		_nudge_prop_from_footstep(body as CharacterBody3D)


func _nudge_prop_from_footstep(mover: CharacterBody3D) -> void:
	if _foot_kick_cooldown > 0.0 or is_thrown or freeze:
		return
	var mv: Vector3 = Vector3(mover.velocity.x, 0.0, mover.velocity.z)
	var spd: float = mv.length()
	if spd < 0.35:
		return
	var away: Vector3 = global_position - mover.global_position
	away.y = 0.0
	var push_dir: Vector3 = (mv / spd) * 0.65 + (away.normalized() if away.length_squared() > 0.001 else (mv / spd)) * 0.35
	push_dir = (push_dir.normalized() + Vector3(0.0, 0.16, 0.0)).normalized()
	var kick_str: float = clampf(spd * 0.82, 0.9, 3.6)
	sleeping = false
	apply_central_impulse(push_dir * kick_str)
	apply_torque_impulse(Vector3(randf_range(-1.8, 1.8), randf_range(-1.8, 1.8), randf_range(-1.8, 1.8)))
	_foot_kick_cooldown = 0.14


func _end_flight(require_settle: bool = true) -> void:
	is_thrown = false
	is_claimed = false
	continuous_cd = false
	linear_damp = 0.65
	angular_damp = 1.4
	if require_settle:
		_needs_ground_settle = true
		_ground_settle_timer = 0.0
		_rethrow_cooldown = 0.95
	_clear_projectile_notifications()
	_clear_evaded_exceptions()
	if thrower != null and is_instance_valid(thrower) and thrower is PhysicsBody3D:
		remove_collision_exception_with(thrower as PhysicsBody3D)
	thrower = null


func _finish_impact(consume_use: bool = true) -> void:
	_end_flight(true)
	if consume_use:
		remaining_uses = maxi(0, remaining_uses - 1)
	if remaining_uses <= 0 or (break_on_impact and max_uses <= 1):
		_shatter_prop()
	else:
		# Mostrar desgaste visual leve al quedar 1 último uso
		_apply_wear_visual()


func _is_resting_on_ground() -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return true
	var from_p: Vector3 = global_position + Vector3(0.0, 0.16, 0.0)
	var to_p: Vector3 = global_position + Vector3(0.0, -0.42, 0.0)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
	q.exclude = [get_rid()]
	return not space.intersect_ray(q).is_empty()


func _apply_wear_visual() -> void:
	if _visual_mesh == null:
		return
	var mat: Material = _visual_mesh.get_active_material(0)
	if mat is StandardMaterial3D:
		var dup: StandardMaterial3D = (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
		dup.albedo_color = dup.albedo_color.darkened(0.22)
		dup.roughness = minf(0.95, dup.roughness + 0.20)
		_visual_mesh.set_surface_override_material(0, dup)


func _shatter_prop() -> void:
	if _is_broken:
		return
	_is_broken = true
	SoundManager.play_sfx_3d(&"wall_slam", global_position, 0.5, randf_range(1.25, 1.50), 60)
	_spawn_shatter_debris()
	prop_shattered.emit(self)
	queue_free()


func _spawn_shatter_debris() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.current_scene == null:
		return
	var debris_col: Color = Color(0.72, 0.78, 0.82, 0.95)
	if _visual_mesh != null:
		var mat: Material = _visual_mesh.get_active_material(0)
		if mat is StandardMaterial3D:
			debris_col = (mat as StandardMaterial3D).albedo_color

	var particles: GPUParticles3D = GPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.96
	particles.amount = 16
	particles.lifetime = 0.55

	var pmat: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pmat.direction = Vector3(0.0, 0.55, 0.0)
	pmat.spread = 140.0
	pmat.initial_velocity_min = 2.2
	pmat.initial_velocity_max = 5.4
	pmat.gravity = Vector3(0.0, -11.5, 0.0)
	pmat.angular_velocity_min = -320.0
	pmat.angular_velocity_max = 320.0
	pmat.scale_min = 0.65
	pmat.scale_max = 1.35
	particles.process_material = pmat

	var shard: BoxMesh = BoxMesh.new()
	shard.size = Vector3(0.07, 0.05, 0.09)
	var smat: StandardMaterial3D = StandardMaterial3D.new()
	smat.albedo_color = debris_col
	smat.roughness = 0.45
	shard.material = smat
	particles.draw_pass_1 = shard

	tree.current_scene.add_child(particles)
	particles.global_position = global_position + Vector3(0.0, 0.18, 0.0)
	particles.emitting = true
	tree.create_timer(0.85).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)
