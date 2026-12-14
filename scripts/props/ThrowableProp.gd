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
var is_held: bool = false
var is_thrown_weapon: bool = false
var weapon_moveset_path: String = "res://data/movesets/weapon_lead_pipe.json"
var thrower: Node3D = null
var remaining_uses: int = 2
var _armed_timer: float = 0.0
var _launch_grace_timer: float = 0.0
var _rethrow_cooldown: float = 0.0
var _needs_ground_settle: bool = false
var _ground_settle_timer: float = 0.0
var _weapon_reconvert_timer: float = 0.0
var _weapon_settled_hold: float = 0.0
var _weapon_reconverted: bool = false
var _clatter_sfx_cooldown: float = 0.0
var _is_broken: bool = false
var _visual_mesh: MeshInstance3D = null
var _visual_root_node: Node3D = null
var _highlight_mats: Array[StandardMaterial3D] = []
var _fighter_sensor: Area3D = null
var _foot_kick_cooldown: float = 0.0
var _evaded_by: Array[Node] = []
var _notified_targets: Array[Node3D] = []


func _ready() -> void:
	add_to_group(&"env_throwable")
	# Colisión sólida SOLO contra Mundo (1) y otros Props (8): JAMÁS bloquea ni dispara al jugador/enemigos al pisarlo
	collision_layer = 8
	collision_mask = 9
	gravity_scale = 1.28
	linear_damp = 0.16 if is_thrown_weapon else 0.28
	angular_damp = 0.35 if is_thrown_weapon else 0.65
	var pmat: PhysicsMaterial = PhysicsMaterial.new()
	pmat.bounce = 0.34 if is_thrown_weapon else 0.20
	pmat.friction = 0.56 if is_thrown_weapon else 0.68
	physics_material_override = pmat
	contact_monitor = true
	max_contacts_reported = 6
	body_entered.connect(_on_body_entered)
	_setup_fighter_hit_sensor()

	if has_meta(&"throw_damage"):
		throw_damage = float(get_meta(&"throw_damage"))
	if has_meta(&"throw_structure_damage"):
		throw_structure_damage = float(get_meta(&"throw_structure_damage"))

	if is_thrown_weapon:
		# Un arma arrojada (tubo/barra) conserva sus cargas reales y daño de arma pesada
		max_uses = maxi(1, max_uses)
		remaining_uses = clampi(remaining_uses if remaining_uses > 0 else max_uses, 1, max_uses)
		break_on_impact = false
	else:
		# Balancear daño de props del escenario para que sean herramienta táctica (no daño excesivo)
		throw_damage = clampf(throw_damage * 0.56, 7.0, 13.0)
		throw_structure_damage = clampf(throw_structure_damage * 0.48, 14.0, 26.0)
		# Todos los objetos pequeños arrojables/pateables se rompen tras impactar a un luchador (1 uso efectivo en combate)
		max_uses = 1
		remaining_uses = 1

	for child: Node in get_children():
		if child is MeshInstance3D:
			_visual_mesh = child as MeshInstance3D
			break
	_build_detailed_prop_model()


func _physics_process(delta: float) -> void:
	if _is_broken:
		return
	if _launch_grace_timer > 0.0:
		_launch_grace_timer = maxf(0.0, _launch_grace_timer - delta)
	if _rethrow_cooldown > 0.0:
		_rethrow_cooldown = maxf(0.0, _rethrow_cooldown - delta)
	if _foot_kick_cooldown > 0.0:
		_foot_kick_cooldown = maxf(0.0, _foot_kick_cooldown - delta)
	if _clatter_sfx_cooldown > 0.0:
		_clatter_sfx_cooldown = maxf(0.0, _clatter_sfx_cooldown - delta)

	if is_thrown:
		_armed_timer -= delta
		if _fighter_sensor != null:
			for b: Node3D in _fighter_sensor.get_overlapping_bodies():
				if b != thrower and not _evaded_by.has(b) and b.has_method(&"receive_hit"):
					_on_body_entered(b)
					break
		if is_thrown and (_armed_timer <= 0.0 or (_launch_grace_timer <= 0.0 and linear_velocity.length() < 1.8)):
			_end_flight(true)
			if is_thrown_weapon and remaining_uses > 0:
				_weapon_reconvert_timer = 3.2
				_weapon_settled_hold = 0.0
	else:
		if is_thrown_weapon and not _weapon_reconverted and remaining_uses > 0:
			_weapon_reconvert_timer -= delta
			var on_ground: bool = _is_resting_on_ground()
			var nearly_still: bool = linear_velocity.length() < 0.32 and angular_velocity.length() < 0.95
			if on_ground and nearly_still:
				_weapon_settled_hold += delta
			else:
				_weapon_settled_hold = 0.0
			# Solo convertir en WeaponProp recogible cuando el tubo realmente terminó de rebotar/rodar y apoya en el suelo
			if _weapon_settled_hold >= 0.24 or (_weapon_reconvert_timer <= 0.0 and on_ground):
				_convert_back_to_weapon_pickup()
				return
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
	if _is_broken or is_thrown or is_claimed or is_held or remaining_uses <= 0:
		return false
	if _needs_ground_settle or _rethrow_cooldown > 0.0:
		return false
	if linear_velocity.length() > 0.85 or absf(linear_velocity.y) > 0.35:
		return false
	return true


## Sujeta o suelta físicamente el objeto en la mano del personaje (sin colisionar ni empujar mientras se lleva).
func set_held_in_hand(held: bool, holder: Node3D = null) -> void:
	is_held = held
	if held:
		is_claimed = true
		is_thrown = false
		_needs_ground_settle = false
		_ground_settle_timer = 0.0
		_rethrow_cooldown = 0.0
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
		collision_layer = 0
		collision_mask = 0
		if _fighter_sensor != null:
			_fighter_sensor.monitoring = false
		if holder != null and holder is PhysicsBody3D:
			add_collision_exception_with(holder as PhysicsBody3D)
		set_interactive_highlight(false)
	else:
		collision_layer = 8
		collision_mask = 9
		if _fighter_sensor != null:
			_fighter_sensor.monitoring = true
		freeze = false
		sleeping = false


## Desplazamiento local desde el origen del prop al punto de agarre natural en la palma.
func get_hand_hold_local_offset() -> Vector3:
	var low: String = display_name.to_lower()
	if low.contains("extintor") or low.contains("extinguisher"):
		return Vector3(0.0, -0.22, 0.0)
	if low.contains("microondas") or low.contains("microwave"):
		return Vector3(0.0, -0.15, 0.0)
	if low.contains("herramienta") or low.contains("toolbox"):
		return Vector3(0.0, -0.24, 0.0)
	if low.contains("bidón") or low.contains("bidon") or low.contains("drum"):
		return Vector3(0.0, -0.24, 0.0)
	if low.contains("caja") or low.contains("crate"):
		return Vector3(0.0, -0.16, 0.0)
	# Botella / ladrillo / objeto pequeño
	return Vector3(0.0, -0.16, 0.0)


func launch_toward(target_world_pos: Vector3, source_actor: Node3D, speed_multiplier: float = 1.0, is_kick_launch: bool = false, custom_origin: Vector3 = Vector3.ZERO) -> void:
	if _is_broken or is_thrown or remaining_uses <= 0:
		return
	if not is_held and (_needs_ground_settle or _rethrow_cooldown > 0.0):
		return
	if is_held:
		set_held_in_hand(false, source_actor)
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

	var origin: Vector3
	if custom_origin != Vector3.ZERO:
		# Sale desde la posición exacta de la mano al final del latigazo (sin saltos ni teletransporte)
		global_position = custom_origin
		origin = custom_origin
	else:
		# Elevar levemente del suelo al patear para evitar roce inmediato en el frame 0
		global_position += Vector3(0.0, 0.16 if is_kick_launch else 0.14, 0.0)
		origin = global_position + Vector3(0.0, 0.14 if is_kick_launch else 0.18, 0.0)
	var target_h: float = 0.78 if is_kick_launch else 1.05
	var to_target: Vector3 = (target_world_pos + Vector3(0.0, target_h, 0.0)) - origin
	var dist: float = to_target.length()
	var dir: Vector3 = to_target.normalized() if dist > 0.05 else (-source_actor.global_transform.basis.z if source_actor != null else Vector3.FORWARD)
	# Compensación balística real de gravedad (0.5 * g * gravity_scale * t / v) para que siga exactamente hacia donde se mandó
	var launch_spd: float = throw_speed * speed_multiplier
	var flight_t: float = clampf(dist / maxf(6.0, launch_spd), 0.04, 1.25)
	var grav_comp: float = clampf(4.9 * gravity_scale * flight_t / maxf(6.0, launch_spd), 0.02, 0.34)
	var arc_lift: float = clampf(dist * 0.055, 0.10, 0.30) if is_kick_launch else grav_comp
	var launch_dir: Vector3 = (dir + Vector3(0.0, arc_lift, 0.0)).normalized()

	freeze = false
	sleeping = false
	continuous_cd = true
	linear_damp = 0.03
	angular_damp = 0.06
	linear_velocity = launch_dir * launch_spd
	if is_kick_launch:
		angular_velocity = Vector3(randf_range(9.0, 15.0), randf_range(-5.0, 5.0), randf_range(-10.0, 10.0))
	elif is_thrown_weapon:
		# Giro realista punta-sobre-punta alrededor del eje lateral del tiro (como un tubo de acero real lanzado)
		var right_axis: Vector3 = launch_dir.cross(Vector3.UP)
		right_axis = right_axis.normalized() if right_axis.length_squared() > 0.01 else Vector3.RIGHT
		angular_velocity = right_axis * -15.5 + Vector3(0.0, 2.2, 0.0)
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
	var active_hl: bool = enabled and can_be_thrown()
	for std_mat: StandardMaterial3D in _highlight_mats:
		if std_mat != null:
			std_mat.emission_enabled = active_hl
			std_mat.emission = highlight_color
			std_mat.emission_energy_multiplier = 0.28 if active_hl else 0.0
	if _highlight_mats.is_empty() and _visual_mesh != null:
		var mat: Material = _visual_mesh.get_active_material(0)
		if mat is StandardMaterial3D:
			var fallback_m: StandardMaterial3D = mat as StandardMaterial3D
			fallback_m.emission_enabled = active_hl
			fallback_m.emission = highlight_color
			fallback_m.emission_energy_multiplier = 0.28 if active_hl else 0.0


## Reemplaza el cilindro genérico por un modelo 3D detallado y desgastado acorde al `display_name`
## (botella de vidrio oscura, extintor, caja de herramientas, microondas, bidón o caja metálica).
func _build_detailed_prop_model() -> void:
	if _visual_mesh != null:
		_visual_mesh.visible = false
	_highlight_mats.clear()

	_visual_root_node = Node3D.new()
	_visual_root_node.name = "DetailedPropVisual"
	add_child(_visual_root_node)

	var low: String = display_name.to_lower()
	var dark_iron: StandardMaterial3D = _make_prop_mat(Color(0.08, 0.085, 0.095, 1.0), 0.44, 0.82, false)
	var rust_metal: StandardMaterial3D = _make_prop_mat(Color(0.18, 0.095, 0.06, 1.0), 0.72, 0.48, false)
	var brass_m: StandardMaterial3D = _make_prop_mat(Color(0.56, 0.44, 0.20, 1.0), 0.34, 0.86, false)
	var rubber_m: StandardMaterial3D = _make_prop_mat(Color(0.045, 0.045, 0.05, 1.0), 0.88, 0.0, false)

	if low.contains("extintor") or low.contains("extinguisher"):
		# Extintor industrial rojo oscuro gastado + manguera curva + válvula de latón + manómetro
		var red_tank: StandardMaterial3D = _make_prop_mat(Color(0.36, 0.055, 0.05, 1.0), 0.40, 0.48, true)
		var label_m: StandardMaterial3D = _make_prop_mat(Color(0.58, 0.54, 0.44, 1.0), 0.78, 0.0, false)
		_add_prop_cyl(Vector3(0.0, 0.21, 0.0), 0.092, 0.095, 0.36, red_tank)
		_add_prop_cyl(Vector3(0.0, 0.39, 0.0), 0.036, 0.090, 0.05, red_tank)
		_add_prop_cyl(Vector3(0.0, 0.025, 0.0), 0.098, 0.098, 0.035, dark_iron)
		_add_prop_cyl(Vector3(0.0, 0.24, 0.0), 0.095, 0.095, 0.09, label_m)
		_add_prop_cyl(Vector3(0.0, 0.44, 0.0), 0.024, 0.028, 0.06, brass_m)
		_add_prop_box(Vector3(0.045, 0.475, 0.0), Vector3(0.11, 0.018, 0.022), dark_iron, Vector3(0.0, 0.0, 14.0))
		_add_prop_box(Vector3(-0.045, 0.455, 0.0), Vector3(0.08, 0.016, 0.018), dark_iron, Vector3(0.0, 0.0, -8.0))
		_add_prop_cyl(Vector3(-0.105, 0.30, 0.02), 0.015, 0.018, 0.24, rubber_m, Vector3(0.0, 0.0, 12.0))
		_add_prop_cyl(Vector3(0.0, 0.44, 0.03), 0.018, 0.018, 0.012, label_m, Vector3(90.0, 0.0, 0.0))

	elif low.contains("microondas") or low.contains("microwave"):
		# Microondas sucio gris carbón + puerta de vidrio ahumado + manija + reloj LED ámbar tenue
		var body_m: StandardMaterial3D = _make_prop_mat(Color(0.13, 0.135, 0.145, 1.0), 0.46, 0.55, true)
		var glass_m: StandardMaterial3D = _make_prop_mat(Color(0.025, 0.035, 0.042, 1.0), 0.10, 0.25, false)
		var led_m: StandardMaterial3D = _make_prop_mat(Color(0.75, 0.34, 0.12, 1.0), 0.30, 0.0, false)
		led_m.emission_enabled = true
		led_m.emission = Color(0.95, 0.38, 0.10, 1.0)
		led_m.emission_energy_multiplier = 1.6
		_add_prop_box(Vector3(0.0, 0.17, 0.0), Vector3(0.50, 0.30, 0.34), body_m)
		_add_prop_box(Vector3(-0.06, 0.17, 0.173), Vector3(0.32, 0.22, 0.016), glass_m)
		_add_prop_box(Vector3(0.10, 0.17, 0.188), Vector3(0.022, 0.19, 0.024), dark_iron)
		_add_prop_box(Vector3(0.18, 0.17, 0.172), Vector3(0.10, 0.24, 0.014), dark_iron)
		_add_prop_box(Vector3(0.18, 0.24, 0.181), Vector3(0.068, 0.028, 0.008), led_m)
		for fx: float in [-0.20, 0.20]:
			for fz: float in [-0.12, 0.12]:
				_add_prop_cyl(Vector3(fx, 0.012, fz), 0.022, 0.022, 0.024, rubber_m)

	elif low.contains("herramienta") or low.contains("toolbox"):
		# Caja de herramientas metálica roja oxidada con tapa a dos aguas, broches de acero y asa
		var box_red: StandardMaterial3D = _make_prop_mat(Color(0.30, 0.075, 0.065, 1.0), 0.52, 0.56, true)
		_add_prop_box(Vector3(0.0, 0.11, 0.0), Vector3(0.46, 0.20, 0.22), box_red)
		_add_prop_box(Vector3(0.0, 0.23, 0.0), Vector3(0.45, 0.06, 0.18), box_red)
		_add_prop_box(Vector3(0.0, 0.265, 0.0), Vector3(0.42, 0.025, 0.12), rust_metal)
		_add_prop_box(Vector3(0.0, 0.305, 0.0), Vector3(0.18, 0.020, 0.022), dark_iron)
		_add_prop_box(Vector3(-0.085, 0.285, 0.0), Vector3(0.020, 0.045, 0.020), dark_iron)
		_add_prop_box(Vector3(0.085, 0.285, 0.0), Vector3(0.020, 0.045, 0.020), dark_iron)
		for lx: float in [-0.13, 0.13]:
			_add_prop_box(Vector3(lx, 0.195, 0.114), Vector3(0.036, 0.055, 0.016), brass_m)
			_add_prop_box(Vector3(lx, 0.195, -0.114), Vector3(0.036, 0.055, 0.016), brass_m)

	elif low.contains("bidón") or low.contains("bidon") or low.contains("drum"):
		# Bidón metálico industrial abollado/oxidado con aros de refuerzo y franja de peligro
		var drum_m: StandardMaterial3D = _make_prop_mat(Color(0.11, 0.15, 0.12, 1.0), 0.54, 0.62, true)
		var warn_m: StandardMaterial3D = _make_prop_mat(Color(0.48, 0.34, 0.08, 1.0), 0.68, 0.12, false)
		_add_prop_cyl(Vector3(0.0, 0.24, 0.0), 0.165, 0.165, 0.46, drum_m)
		for ry: float in [0.04, 0.18, 0.31, 0.45]:
			_add_prop_cyl(Vector3(0.0, ry, 0.0), 0.175, 0.175, 0.026, rust_metal)
		_add_prop_cyl(Vector3(0.0, 0.245, 0.0), 0.168, 0.168, 0.075, warn_m)
		_add_prop_cyl(Vector3(0.06, 0.48, 0.04), 0.024, 0.024, 0.022, dark_iron)
		_add_prop_cyl(Vector3(-0.07, 0.48, -0.03), 0.016, 0.016, 0.022, dark_iron)

	elif is_thrown_weapon or low.contains("pipe") or low.contains("tubo") or low.contains("barra") or low.contains("bate"):
		# Tubo metálico de acero oscuro con empuñadura encintada, collarín roscado y codo de hierro (idéntico al arma equipada)
		var pipe_steel: StandardMaterial3D = _make_prop_mat(Color(0.20, 0.22, 0.25, 1.0), 0.36, 0.86, true)
		var tape_m: StandardMaterial3D = _make_prop_mat(Color(0.06, 0.06, 0.068, 1.0), 0.92, 0.04, false)
		_add_prop_cyl(Vector3(0.0, 0.0, 0.0), 0.025, 0.025, 0.94, pipe_steel)
		_add_prop_cyl(Vector3(0.0, -0.30, 0.0), 0.029, 0.029, 0.22, tape_m)
		_add_prop_cyl(Vector3(0.0, 0.43, 0.0), 0.033, 0.033, 0.065, rust_metal)
		_add_prop_cyl(Vector3(0.044, 0.46, 0.0), 0.027, 0.027, 0.10, rust_metal, Vector3(0.0, 0.0, 90.0))

	elif low.contains("caja") or low.contains("crate"):
		# Caja metálica / militar de contrabando con cantoneras de hierro, cierres y costillas
		var crate_m: StandardMaterial3D = _make_prop_mat(Color(0.13, 0.145, 0.125, 1.0), 0.58, 0.46, true)
		var stencil_m: StandardMaterial3D = _make_prop_mat(Color(0.42, 0.34, 0.16, 1.0), 0.78, 0.05, false)
		_add_prop_box(Vector3(0.0, 0.17, 0.0), Vector3(0.42, 0.32, 0.32), crate_m)
		_add_prop_box(Vector3(0.0, 0.335, 0.0), Vector3(0.44, 0.035, 0.34), dark_iron)
		_add_prop_box(Vector3(0.0, 0.018, 0.0), Vector3(0.44, 0.036, 0.34), dark_iron)
		_add_prop_box(Vector3(0.0, 0.17, 0.163), Vector3(0.28, 0.045, 0.010), stencil_m)
		_add_prop_box(Vector3(0.0, 0.17, -0.163), Vector3(0.28, 0.045, 0.010), stencil_m)
		for cx: float in [-0.20, 0.20]:
			for cz: float in [-0.15, 0.15]:
				_add_prop_box(Vector3(cx, 0.17, cz), Vector3(0.045, 0.33, 0.045), rust_metal)

	else:
		# Botella de vidrio oscuro nocturno (verde esmeralda/ámbar sucio) con cuello, tapa oxidada y etiqueta vieja
		var glass_col: Color = Color(0.045, 0.18, 0.09, 1.0) if (hash(name) % 2 == 0) else Color(0.20, 0.11, 0.035, 1.0)
		var bottle_glass: StandardMaterial3D = _make_prop_mat(glass_col, 0.14, 0.12, true)
		bottle_glass.clearcoat_enabled = true
		bottle_glass.clearcoat = 0.72
		bottle_glass.clearcoat_roughness = 0.12
		var paper_lbl: StandardMaterial3D = _make_prop_mat(Color(0.48, 0.44, 0.35, 1.0), 0.88, 0.0, false)
		_add_prop_cyl(Vector3(0.0, 0.11, 0.0), 0.052, 0.055, 0.22, bottle_glass)
		_add_prop_cyl(Vector3(0.0, 0.255, 0.0), 0.022, 0.052, 0.075, bottle_glass)
		_add_prop_cyl(Vector3(0.0, 0.34, 0.0), 0.019, 0.022, 0.10, bottle_glass)
		_add_prop_cyl(Vector3(0.0, 0.398, 0.0), 0.022, 0.022, 0.022, brass_m)
		_add_prop_cyl(Vector3(0.0, 0.12, 0.0), 0.0545, 0.0545, 0.095, paper_lbl)


func _make_prop_mat(col: Color, rough: float, met: float, track_highlight: bool) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = met
	# Añadir textura PBR real (normal + ORM) a cada objeto interactivo para eliminar aspecto de plástico liso
	var tex_prefix: String = "shutter" if met >= 0.35 else ("cardboard" if rough >= 0.70 else "dock_concrete")
	var alb: Texture2D = load("res://assets/textures/pbr/%s_albedo.jpg" % tex_prefix) as Texture2D
	var nrm: Texture2D = load("res://assets/textures/pbr/%s_normal.png" % tex_prefix) as Texture2D
	var orm: Texture2D = load("res://assets/textures/pbr/%s_orm.png" % tex_prefix) as Texture2D
	if alb != null and met < 0.70 and rough >= 0.25:
		m.albedo_texture = alb
		m.albedo_color = col.lightened(0.28)
	if nrm != null:
		m.normal_enabled = true
		m.normal_texture = nrm
		m.normal_scale = 0.85 if rough < 0.25 else 1.20
	if orm != null:
		m.ao_enabled = true
		m.ao_texture = orm
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		m.roughness_texture = orm
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_scale = Vector3(1.5, 1.5, 1.0)
	if track_highlight:
		_highlight_mats.append(m)
	return m


func _add_prop_box(pos: Vector3, sz: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	_visual_root_node.add_child(mi)
	return mi


func _add_prop_cyl(pos: Vector3, top_r: float, bot_r: float, h: float, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = top_r
	cm.bottom_radius = bot_r
	cm.height = h
	cm.radial_segments = 14
	cm.material = mat
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	_visual_root_node.add_child(mi)
	return mi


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
	if _is_broken:
		return
	if not is_thrown:
		# Sonido metálico sutil cuando el tubo rebota y rueda por el suelo tras caer
		if is_thrown_weapon and _clatter_sfx_cooldown <= 0.0 and linear_velocity.length() > 1.15:
			_clatter_sfx_cooldown = 0.14
			var vol: float = clampf(-7.0 + linear_velocity.length() * 1.1, -9.0, 0.5)
			SoundManager.play_sfx_3d(&"block_impact", global_position, vol, randf_range(1.08, 1.32), 70)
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
		if is_thrown_weapon:
			# Un tubo/arma gasta 1 carga al golpear; solo se rompe si sus cargas llegan a 0, si no rebota y cae recogible
			SoundManager.play_sfx_3d(&"block_impact", global_position, 2.5, 0.84, 90)
			remaining_uses = maxi(0, remaining_uses - 1)
			if remaining_uses <= 0:
				_end_flight(false)
				_shatter_prop()
			else:
				_end_flight(true)
				var side_deflect: Vector3 = hit_dir.cross(Vector3.UP)
				side_deflect = side_deflect.normalized() if side_deflect.length_squared() > 0.01 else Vector3.RIGHT
				linear_velocity = (-hit_dir * 2.6 + side_deflect * randf_range(-1.1, 1.1) + Vector3(0.0, 2.6, 0.0))
				angular_velocity = side_deflect * 10.5 + Vector3(0.0, randf_range(-4.0, 4.0), 0.0)
				_weapon_reconvert_timer = 3.2
				_weapon_settled_hold = 0.0
				_apply_wear_visual()
		else:
			# Al impactar contra una persona el objeto pequeño se rompe de inmediato (jamás vuelve a lanzarse/patearse)
			remaining_uses = 0
			_end_flight(false)
			_shatter_prop()
	elif body.is_in_group(&"env_door"):
		if body.has_meta(&"door_controller"):
			var door_v: Variant = body.get_meta(&"door_controller")
			if door_v is InteractiveDoor:
				(door_v as InteractiveDoor).slam_with_body(self, linear_velocity.normalized(), 0.9)
		if is_thrown_weapon:
			SoundManager.play_sfx_3d(&"block_impact", global_position, 1.5, 0.90, 80)
			_finish_weapon_surface_impact(true)
		else:
			_finish_impact(true)
	elif _launch_grace_timer <= 0.0 and (body.is_in_group(&"env_wall") or linear_velocity.length() > 5.5):
		SoundManager.play_sfx_3d(&"block_impact" if is_thrown_weapon else &"wall_slam", global_position, -1.5 if is_thrown_weapon else -3.5, 0.95 if is_thrown_weapon else 1.15, 90)
		if CombatDirector != null:
			CombatDirector.emit_noise(global_position, 11.5, 1.12, thrower, &"distraction")
		if is_thrown_weapon:
			_finish_weapon_surface_impact(body.is_in_group(&"env_wall"))
		else:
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
	continuous_cd = is_thrown_weapon
	linear_damp = 0.18 if is_thrown_weapon else 0.34
	angular_damp = 0.42 if is_thrown_weapon else 0.85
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


func _finish_weapon_surface_impact(consume_charge: bool) -> void:
	_end_flight(true)
	if consume_charge:
		remaining_uses = maxi(0, remaining_uses - 1)
	if remaining_uses <= 0:
		_shatter_prop()
	else:
		_weapon_reconvert_timer = 3.2
		_weapon_settled_hold = 0.0
		_apply_wear_visual()


## Cuando un tubo/arma arrojado aún conserva cargas y terminó de rodar/caer en el suelo, vuelve a ser un WeaponProp recogible al ras del piso.
func _convert_back_to_weapon_pickup() -> void:
	if _weapon_reconverted or _is_broken or remaining_uses <= 0:
		return
	_weapon_reconverted = true
	var parent_n: Node = get_parent()
	if parent_n == null:
		queue_free()
		return
	var wep_scene: PackedScene = load("res://scenes/props/WeaponPickup.tscn") as PackedScene
	if wep_scene == null:
		queue_free()
		return
	var inst: Node = wep_scene.instantiate()
	if inst is WeaponProp:
		var wp: WeaponProp = inst as WeaponProp
		wp.weapon_name = display_name
		wp.weapon_moveset_path = weapon_moveset_path
		wp.durability = remaining_uses
		wp.set_meta(&"weapon_moveset_path", weapon_moveset_path)
		wp.set_meta(&"weapon_durability", remaining_uses)
		parent_n.add_child(wp)
		var drop_pos: Vector3 = global_position
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		if space != null:
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
				global_position + Vector3(0.0, 0.45, 0.0),
				global_position - Vector3(0.0, 3.0, 0.0),
				1
			)
			q.exclude = [get_rid()]
			var gh: Dictionary = space.intersect_ray(q)
			if not gh.is_empty():
				# Apoyar exactamente al ras del suelo (WeaponProp ya tiene el centro del tubo en y=+0.028m)
				drop_pos = gh["position"] as Vector3
		wp.global_position = drop_pos
		# Alinear la orientación horizontal del WeaponProp con la dirección exacta en la que quedó acostado el tubo
		var pipe_axis: Vector3 = global_transform.basis.y
		pipe_axis.y = 0.0
		var rest_yaw: float = atan2(pipe_axis.x, pipe_axis.z) if pipe_axis.length_squared() > 0.001 else rotation.y
		wp.rotation = Vector3(0.0, rest_yaw, 0.0)
	queue_free()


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
	for std_mat: StandardMaterial3D in _highlight_mats:
		if std_mat != null:
			std_mat.albedo_color = std_mat.albedo_color.darkened(0.24)
			std_mat.roughness = minf(0.95, std_mat.roughness + 0.18)


func _shatter_prop() -> void:
	if _is_broken:
		return
	_is_broken = true
	SoundManager.play_sfx_3d(&"wall_slam", global_position, 0.5, randf_range(1.25, 1.50), 60)
	if CombatDirector != null:
		CombatDirector.emit_noise(global_position, 12.0, 1.18, thrower, &"distraction")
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

	var particles: CPUParticles3D = CPUParticles3D.new()
	particles.one_shot = true
	particles.explosiveness = 0.96
	particles.amount = 14
	particles.lifetime = 0.55
	particles.direction = Vector3(0.0, 0.55, 0.0)
	particles.spread = 140.0
	particles.initial_velocity_min = 2.2
	particles.initial_velocity_max = 5.4
	particles.gravity = Vector3(0.0, -11.5, 0.0)
	particles.scale_amount_min = 0.65
	particles.scale_amount_max = 1.35

	var shard: BoxMesh = BoxMesh.new()
	shard.size = Vector3(0.07, 0.05, 0.09)
	var smat: StandardMaterial3D = StandardMaterial3D.new()
	smat.albedo_color = debris_col
	smat.roughness = 0.45
	shard.material = smat
	particles.mesh = shard

	tree.current_scene.add_child(particles)
	particles.global_position = global_position + Vector3(0.0, 0.18, 0.0)
	particles.emitting = true
	tree.create_timer(0.85).timeout.connect(func() -> void:
		if is_instance_valid(particles):
			particles.queue_free()
	)
