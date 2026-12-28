class_name SurvivalStageManager
extends StageFlowManager
## Prueba de resistencia sin final ("La Jaula"). Hereda de `StageFlowManager`, así que HUD y menú de pausa funcionan igual.
## Reglas (todas en el bloque `survival` del JSON del stage):
## - Siempre hay al menos unos pocos rivales dentro; cada baja trae un relevo por otro portón.
## - Un reloj de presión mete gente de más cada cierto tiempo, y cada vez más seguido: si tardas, la jaula se llena.
## - Cada baja retrasa ese reloj: pelear rápido te da aire.
## - Cada cierto número de bajas entra un jefe. Nunca termina: acaba cuando cae el jugador.

signal rival_entered(enemy: EnemyAIController, is_boss_rival: bool)
signal rival_incapacitated(total: int, victim: Node3D, was_boss: bool)
signal run_finished(report: Dictionary)

const RECORD_PATH: String = "user://survival_records.cfg"

@export var arena_path: NodePath

var elapsed: float = 0.0
var _arena: CageAtmosphereBuilder = null
var _gate_spawners: Array[EnemySpawner] = []
var _running: bool = false
var _start_timer: float = 0.0
var _relief_timer: float = 0.0
var _pressure_timer: float = 0.0
var _boss_pending: bool = false
var _boss_index: int = 0
var _boss_alive: EnemyAIController = null
var _boss_kos: int = 0
var _last_gate: int = -1
var _gate_busy_until: Array[float] = []
var _bodies: Array[EnemyAIController] = []
var _bodies_since: Array[float] = []
var _report: Dictionary = {}
var _rules: Dictionary = {}


func _ready() -> void:
	super()
	if _player != null and _player.combat_component != null:
		_player.combat_component.died.connect(_on_player_fell)


func _enter_phase_exploration() -> void:
	current_phase = CombatEnums.StagePhase.GANG_ESCALATION
	_rules = stage_config.survival
	_arena = get_node_or_null(arena_path) as CageAtmosphereBuilder
	_build_gate_spawners()
	CombatDirector.set_max_tokens(stage_config.ignition_max_tokens)
	if _player != null:
		_player.set_exploration_mode(false)
		_player.transition_camera_spring(stage_config.combat_spring_length, 0.4, -12.0)
	_start_timer = _rule("start_delay", 2.5)
	_pressure_timer = _pressure_interval()
	_running = true


## La jaula no tiene oleadas ni final: toda la entrada de gente se decide en `_physics_process`.
func _evaluate_escalation_waves() -> void:
	pass


func _physics_process(delta: float) -> void:
	_tidy_bodies(delta)
	if not _running or is_intro_playing():
		return
	if _start_timer > 0.0:
		_start_timer -= delta
		return
	elapsed += delta

	CombatDirector.max_attack_tokens = 2 + int(elapsed >= _rule("three_attackers_at", 75.0)) + int(elapsed >= _rule("four_attackers_at", 210.0))
	var alive: int = _count_total_alive_enemies()
	var hard_cap: int = int(_rule("max_alive_low_perf" if _is_low_perf() else "max_alive", 12.0))
	var wanted: int = mini(int(_rule("min_alive_cap", 5.0)), int(_rule("min_alive_start", 2.0)) + int(elapsed / _rule("min_alive_growth_sec", 45.0)))

	_relief_timer = maxf(0.0, _relief_timer - delta)
	if alive < wanted and _relief_timer <= 0.0:
		if _send_rival():
			_relief_timer = _rule("relief_delay", 1.5)
			alive += 1

	_pressure_timer -= delta
	if _pressure_timer <= 0.0:
		if alive >= hard_cap:
			_pressure_timer = 1.0
		elif _send_rival():
			_pressure_timer = _pressure_interval()
		else:
			_pressure_timer = 0.4


func get_progress_line() -> String:
	return "TIEMPO %s   •   %d INCAPACITADOS" % [format_time(elapsed), _total_defeated]


func get_defeat_report() -> Dictionary:
	return _report


static func format_time(seconds: float) -> String:
	var s: int = int(seconds)
	return "%02d:%02d" % [s / 60, s % 60]


func _rule(key: String, fallback: float) -> float:
	return float(_rules.get(key, fallback))


func _is_low_perf() -> bool:
	return OS.has_feature("web") or (SettingsManager != null and SettingsManager.is_low_perf_mode())


func _pressure_interval() -> float:
	var u: float = clampf(elapsed / _rule("pressure_ramp_sec", 300.0), 0.0, 1.0)
	return lerpf(_rule("pressure_start_sec", 14.0), _rule("pressure_end_sec", 5.0), u)


func _build_gate_spawners() -> void:
	if _arena == null:
		push_error("SurvivalStageManager: falta la arena en `arena_path`.")
		return
	for gate: InteractiveDoor in _arena.get_gates():
		var sp: EnemySpawner = EnemySpawner.new()
		sp.name = "Entrada_%s" % gate.name
		sp.spawner_id = StringName(gate.name)
		sp.spawn_scatter_radius = 0.2
		sp.entry_mode = EnemySpawner.EntryMode.DOOR_BREACH
		sp.require_occlusion = false
		_arena.add_child(sp)
		var outward: Vector3 = gate.global_transform.basis.z
		sp.global_position = gate.global_position + outward * 4.2 + Vector3(0.0, 0.05, 0.0)
		sp.entry_door_path = sp.get_path_to(gate)
		sp.entry_waypoints_local = PackedVector3Array([-outward * 3.4, -outward * 4.2, -outward * 5.9])
		_gate_spawners.append(sp)
		_gate_busy_until.append(0.0)


## Elige portón: libre, distinto del último y preferiblemente a la espalda o lejos del jugador.
func _pick_gate() -> int:
	var best: int = -1
	var best_score: float = -INF
	for i: int in range(_gate_spawners.size()):
		if _gate_busy_until[i] > elapsed:
			continue
		var score: float = randf() * 5.0 - (6.0 if i == _last_gate else 0.0)
		if _player != null:
			score += _gate_spawners[i].global_position.distance_to(_player.global_position) * 0.35
		if score > best_score:
			best_score = score
			best = i
	return best


func _send_rival() -> bool:
	var gi: int = _pick_gate()
	if gi < 0:
		return false
	var as_boss: bool = _boss_pending and (_boss_alive == null or not is_instance_valid(_boss_alive))
	var path: String = _pick_boss_path() if as_boss else _pick_rival_path()
	var stats_res: CharacterStatsResource = _load_character_stats(path, "BRAWLER")
	var enemy: EnemyAIController = _gate_spawners[gi].spawn_enemy(stats_res, _enemies_container, true, true)
	if enemy == null:
		return false
	_last_gate = gi
	_gate_busy_until[gi] = elapsed + _rule("gate_cooldown", 2.6)
	_arena.flash_gate(gi)
	_arena.get_gates()[gi].close_after(3.2)
	enemy.combat_component.died.connect(_on_rival_down.bind(enemy, as_boss))
	if as_boss:
		_boss_pending = false
		_boss_alive = enemy
		enemy.boss_duel_started.connect(_on_boss_duel_started)
		enemy.configure_as_boss(false)
	rival_entered.emit(enemy, as_boss)
	return true


func _pick_boss_path() -> String:
	var list: Array = _rules.get("bosses", []) as Array
	if list.is_empty():
		return _pick_rival_path()
	var path: String = str(list[_boss_index % list.size()])
	_boss_index += 1
	return path


## Mezcla de rivales según el minuto: cada tramo del JSON da pesos por ficha de personaje.
func _pick_rival_path() -> String:
	var weights: Dictionary = {}
	for tier_v: Variant in (_rules.get("mix", []) as Array):
		var tier: Dictionary = tier_v as Dictionary
		if elapsed >= float(tier.get("from_sec", 0.0)):
			weights = tier.get("weights", {}) as Dictionary
	var total: float = 0.0
	for w: Variant in weights.values():
		total += float(w)
	var roll: float = randf() * total
	for key: Variant in weights.keys():
		roll -= float(weights[key])
		if roll <= 0.0:
			return str(key)
	return "res://resources/stats_enemy_brawler.tres"


func _on_rival_down(_victim: Node3D, enemy: EnemyAIController, was_boss: bool) -> void:
	_bodies.append(enemy)
	_bodies_since.append(0.0)
	if not _running:
		return
	_total_defeated += 1
	_relief_timer = maxf(_relief_timer, _rule("relief_delay", 1.5))
	_pressure_timer = minf(_pressure_timer + _rule("ko_relief_sec", 2.0), _pressure_interval() * 1.25)
	if was_boss:
		_boss_kos += 1
		_boss_alive = null
	if _total_defeated % int(_rule("boss_every_kos", 12.0)) == 0:
		_boss_pending = true
	rival_incapacitated.emit(_total_defeated, enemy, was_boss)


## Retira cuerpos viejos solo cuando la cámara no los mira, para que el suelo y la memoria no se saturen.
func _tidy_bodies(delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var max_bodies: int = int(_rule("max_bodies", 9.0))
	for i: int in range(_bodies.size() - 1, -1, -1):
		_bodies_since[i] += delta
	var i: int = 0
	while i < _bodies.size() and _bodies.size() > max_bodies:
		var body: EnemyAIController = _bodies[i]
		var gone: bool = not is_instance_valid(body)
		if not gone and _bodies_since[i] > 6.0:
			var p: Vector3 = body.humanoid_driver.get_bone_world_position("Hips") if body.humanoid_driver != null else body.global_position
			var hidden: bool = cam == null or not (cam.is_position_in_frustum(p) or cam.is_position_in_frustum(p + Vector3(0.0, 0.8, 0.0)))
			if hidden or _bodies.size() > max_bodies + 5:
				body.queue_free()
				gone = true
		if gone:
			_bodies.remove_at(i)
			_bodies_since.remove_at(i)
		else:
			i += 1


func _on_player_fell(_victim: Node3D) -> void:
	if not _running:
		return
	_running = false
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(RECORD_PATH)
	var sec: String = String(stage_config.stage_id)
	var best_time: float = float(cfg.get_value(sec, "time", 0.0))
	var best_kos: int = int(cfg.get_value(sec, "kos", 0))
	_report = {
		"time": elapsed,
		"kos": _total_defeated,
		"boss_kos": _boss_kos,
		"best_time": maxf(best_time, elapsed),
		"best_kos": maxi(best_kos, _total_defeated),
		"record_time": elapsed > best_time and best_time > 0.0,
		"record_kos": _total_defeated > best_kos and best_kos > 0,
	}
	cfg.set_value(sec, "time", _report["best_time"])
	cfg.set_value(sec, "kos", _report["best_kos"])
	cfg.save(RECORD_PATH)
	run_finished.emit(_report)
