class_name ArenaCrowd
extends Node3D
## Público vivo de la jaula: cuerpos en las gradas + sonido, movidos por UNA emoción compartida.
## La emoción es un muelle con masa: cada momento de la pelea le da un empujón, sobrepasa, y se calma sola.
## - Bajas, golpes fuertes, contras, Inspiración, jefes y rachas la disparan.
## - Rivales acumulados y poca vida del jugador suben la tensión de base.

const BODY_MESHES: Array[String] = [
	"res://models/crowd/publico_a.res",
	"res://models/crowd/publico_b.res",
	"res://models/crowd/publico_c.res",
	"res://models/crowd/publico_d.res",
]
const STREAK_WINDOW: float = 7.0

@export var arena_path: NodePath
@export var player_path: NodePath
@export var stage_manager_path: NodePath

var excitement: float = 0.12
var _velocity: float = 0.0
var _heat: float = 0.0
var _time: float = 0.0
var _player: PlayerController = null
var _manager: SurvivalStageManager = null
var _materials: Array[ShaderMaterial] = []
var _murmur: AudioStreamPlayer = null
var _hype: AudioStreamPlayer = null
var _shots: Array[AudioStreamPlayer] = []
var _shot_rank: Array[int] = []
var _cooldowns: Dictionary = {}
var _ko_times: Array[float] = []
var _silenced: bool = false


func _ready() -> void:
	_player = get_node_or_null(player_path) as PlayerController
	_manager = get_node_or_null(stage_manager_path) as SurvivalStageManager
	var arena: CageAtmosphereBuilder = get_node_or_null(arena_path) as CageAtmosphereBuilder
	if arena != null:
		_seat_people(arena.get_crowd_slots())
	_build_audio()
	if _player != null and _player.combat_component != null:
		_connect_player(_player)
	if _manager != null:
		_manager.rival_entered.connect(_on_rival_entered)
		_manager.rival_incapacitated.connect(_on_rival_incapacitated)


func _process(delta: float) -> void:
	_time += delta
	_heat = maxf(0.0, _heat - delta * lerpf(0.10, 0.24, clampf(_heat, 0.0, 1.0)))
	var goal: float = clampf(_base_tension() + _heat, 0.05, 1.15)
	# Muelle subamortiguado: la grada salta de golpe, se pasa un poco y vuelve
	var dt: float = minf(delta, 0.033)
	_velocity += ((goal - excitement) * 26.0 - _velocity * 6.2) * dt
	excitement = clampf(excitement + _velocity * dt, 0.0, 1.35)
	for m: ShaderMaterial in _materials:
		m.set_shader_parameter(&"excitement", excitement)
		m.set_shader_parameter(&"crowd_time", _time)

	var w: float = clampf(excitement, 0.0, 1.0)
	var hype: float = smoothstep(0.34, 0.92, w)
	_murmur.volume_db = linear_to_db(lerpf(0.30, 0.52, w) * (1.0 - hype * 0.45))
	_hype.volume_db = linear_to_db(maxf(0.0005, hype * 0.62))
	for key: Variant in _cooldowns.keys():
		_cooldowns[key] = maxf(0.0, float(_cooldowns[key]) - delta)


## Empujón de emoción: `amount` 0..1. El público ya caliente se enciende más fácil.
## `ceiling` limita hasta dónde calienta ese tipo de momento: ver cómo te pegan tensa a la grada, pero no la lleva al delirio.
func excite(amount: float, ceiling: float = 1.05) -> void:
	if _silenced:
		return
	if _heat < ceiling:
		_heat = minf(ceiling, _heat + amount * lerpf(0.8, 1.15, clampf(_heat, 0.0, 1.0)))
	_velocity += amount * 2.4


func _base_tension() -> float:
	if _silenced:
		return 0.05
	var t: float = 0.13
	t += minf(0.16, float(CombatDirector.get_active_enemy_count()) * 0.016)
	if _player != null and is_instance_valid(_player) and _player.combat_component != null:
		var hp: float = _player.combat_component.current_hp / maxf(1.0, _player.combat_component.max_hp)
		t += smoothstep(0.40, 0.08, hp) * 0.20
	return t


## --- Momentos de la pelea --------------------------------------------------------------------------

func _connect_player(p: PlayerController) -> void:
	var cc: CombatComponent = p.combat_component
	cc.attack_landed.connect(_on_player_landed)
	cc.hit_received.connect(_on_player_hurt)
	cc.lucidity_focus_triggered.connect(func(_real: float, _insp: float) -> void:
		excite(0.75)
		_shout(&"crowd_epic", 3, -1.0, 2.5)
	)
	cc.inspired_strike_executed.connect(func(_atk: AttackData) -> void:
		excite(0.30)
		_shout(&"crowd_cheer", 2, -2.0, 1.0)
	)
	cc.arkham_counter_executed.connect(func(_target: Node3D, _plan: Dictionary) -> void:
		excite(0.32)
		_shout(&"crowd_cheer", 2, -4.0, 1.2)
	)
	cc.parry_executed.connect(func(_attacker: Node3D, _atk: AttackData) -> void:
		excite(0.16)
		_shout(&"crowd_ooh", 1, -7.0, 1.0)
	)
	cc.critical_recovery_evade.connect(func(_m: CombatEnums.DodgeManeuver, _a: Node3D) -> void:
		excite(0.24)
		_shout(&"crowd_ooh", 1, -3.0, 1.0)
	)
	cc.takedown_started.connect(func(_a: Node3D, _v: Node3D) -> void: excite(0.25))
	cc.balance_lost.connect(func(_dir: CombatEnums.BalanceLossDirection, fell: bool) -> void:
		if fell:
			excite(0.26, 0.55)
			_shout(&"crowd_ooh", 2, 0.0, 0.9)
	)
	cc.died.connect(_on_player_fell)
	if p.env_component != null:
		p.env_component.wall_slam_occurred.connect(func(_v: Node3D, _w: Node, _hp: float, _st: float) -> void:
			excite(0.22)
			_shout(&"crowd_ooh", 1, -2.0, 0.9)
		)


func _on_player_landed(_target: Node3D, atk: AttackData, was_blocked: bool) -> void:
	if was_blocked or atk == null:
		return
	if atk.is_ko_finisher or atk.attack_type != CombatEnums.AttackType.LIGHT:
		var power: float = clampf(atk.hp_damage / 26.0, 0.25, 1.0)
		excite(0.10 + 0.18 * power, 0.70)
		_shout(&"crowd_ooh", 1, lerpf(-7.0, -1.0, power), 0.85)
	else:
		excite(0.025, 0.40)


func _on_player_hurt(_attacker: Node3D, _atk: AttackData, hp_damage: float, _st: float, was_blocked: bool) -> void:
	if was_blocked or _player == null:
		return
	var bite: float = clampf(hp_damage / (_player.combat_component.max_hp * 0.16), 0.0, 1.0)
	if bite < 0.18:
		return
	excite(0.06 + 0.16 * bite, 0.42)
	_shout(&"crowd_ooh", 1, lerpf(-8.0, 0.0, bite), 0.85)


func _on_rival_entered(enemy: EnemyAIController, is_boss_rival: bool) -> void:
	if is_boss_rival:
		excite(0.70)
		_shout(&"crowd_epic", 3, -1.5, 2.0)
	enemy.combat_component.state_changed.connect(func(_old: CombatEnums.CombatState, now: CombatEnums.CombatState) -> void:
		if now == CombatEnums.CombatState.KNOCKED_DOWN:
			excite(0.20)
			_shout(&"crowd_ooh", 1, -1.5, 0.9)
	)


func _on_rival_incapacitated(total: int, _victim: Node3D, was_boss: bool) -> void:
	_ko_times.append(_time)
	while not _ko_times.is_empty() and _time - _ko_times[0] > STREAK_WINDOW:
		_ko_times.remove_at(0)
	var hp: float = _player.combat_component.current_hp / maxf(1.0, _player.combat_component.max_hp) if _player != null else 1.0
	# Momento épico: jefe, racha de tres, cifra redonda o remontada con el cuerpo destrozado
	if was_boss or _ko_times.size() >= 3 or total % 10 == 0 or hp < 0.22:
		excite(1.0)
		_shout(&"crowd_epic", 3, 0.0, 3.0)
		_ko_times.clear()
	else:
		excite(0.52)
		_shout(&"crowd_cheer", 2, -1.0, 0.6)


func _on_player_fell(_victim: Node3D) -> void:
	_shout(&"crowd_groan", 4, 1.0, 0.0)
	_silenced = true
	_heat = 0.0


## --- Cuerpos y sonido --------------------------------------------------------------------------------

func _seat_people(slots: Array[Transform3D]) -> void:
	var low: bool = OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77
	# Por cuadrante y por cuerpo: lo que la cámara no ve no se dibuja
	var buckets: Dictionary = {}
	for xf: Transform3D in slots:
		if low and rng.randf() < 0.55:
			continue
		var quad: int = int(xf.origin.x > 0.0) + 2 * int(xf.origin.z > 0.0)
		var key: int = quad * 10 + rng.randi() % BODY_MESHES.size()
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(xf)
	for key_v: Variant in buckets.keys():
		var mesh: ArrayMesh = load(BODY_MESHES[int(key_v) % 10]) as ArrayMesh
		if mesh == null:
			continue
		var list: Array = buckets[key_v] as Array
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i: int in range(list.size()):
			mm.set_instance_transform(i, list[i] as Transform3D)
			mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
		var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		for s: int in range(mesh.get_surface_count()):
			var sm: ShaderMaterial = mesh.surface_get_material(s) as ShaderMaterial
			if sm != null and not _materials.has(sm):
				_materials.append(sm)


func _build_audio() -> void:
	_murmur = _loop_player(&"crowd_murmur_loop")
	_hype = _loop_player(&"crowd_hype_loop")
	for i: int in range(4):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		# El lamento final debe terminar de sonar aunque el juego ya esté en pausa
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_shots.append(p)
		_shot_rank.append(0)


func _loop_player(sound_id: StringName) -> AudioStreamPlayer:
	var p: AudioStreamPlayer = AudioStreamPlayer.new()
	p.stream = SoundManager.get_stream(sound_id)
	p.volume_db = -60.0
	add_child(p)
	p.play(randf() * 4.0)
	return p


## Reacción puntual de la grada. `rank` alto puede tapar a uno menor; el enfriamiento evita la metralleta de "uuuh".
func _shout(sound_id: StringName, rank: int, volume_db: float, cooldown: float) -> void:
	if _silenced or float(_cooldowns.get(sound_id, 0.0)) > 0.0:
		return
	_cooldowns[sound_id] = cooldown
	var pick: int = -1
	for i: int in range(_shots.size()):
		if not _shots[i].playing:
			pick = i
			break
	if pick < 0:
		for i: int in range(_shots.size()):
			if _shot_rank[i] < rank and (pick < 0 or _shot_rank[i] < _shot_rank[pick]):
				pick = i
	if pick < 0:
		return
	_shot_rank[pick] = rank
	_shots[pick].stream = SoundManager.get_stream(sound_id)
	_shots[pick].volume_db = volume_db + SoundManager.get_volume_db(sound_id)
	_shots[pick].pitch_scale = randf_range(0.94, 1.06)
	_shots[pick].play()
