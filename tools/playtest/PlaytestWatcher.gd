extends Node
## Vigila una partida normal y escribe lo raro en la carpeta indicada. No cambia nada del juego.
## Uso: Godot --path . res://tools/playtest/PlaytestWatcher.tscn -- --out=<carpeta> [--auto] [--stage=<ruta .tscn>] [--measure]
## --measure: sin capturas periódicas (cada una detiene el juego un instante) y con detalle de cada tirón
## Escribe eventos.log (una línea por suceso) y captura_NNN.jpg (cada 6 s y en cada aviso).

var _stage: String = "res://scenes/stages/alley_stage_01.tscn"
var _measure: bool = false
var _prev: Array = [0, 0, 0]
var _last_shot_us: int = 0

var _dir: String = "user://playtest"
var _auto: bool = false
var _log: FileAccess = null
var _shot: int = 0
var _shot_t: float = 0.0
var _beat_t: float = 0.0
var _scan_t: float = 0.0
var _seen: Dictionary = {}
var _track: Dictionary = {}
var _cooldown: Dictionary = {}
var _slow_frames: int = 0
var _frames: int = 0
var _worst_ms: float = 0.0
var _last_us: int = 0
var _slow_scale_t: float = 0.0


func _ready() -> void:
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_dir = a.trim_prefix("--out=")
		elif a.begins_with("--stage="):
			_stage = a.trim_prefix("--stage=")
		elif a == "--measure":
			_measure = true
		elif a == "--auto":
			_auto = true
	DirAccess.make_dir_recursive_absolute(_dir)
	_log = FileAccess.open(_dir.path_join("eventos.log"), FileAccess.WRITE)
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Cuelga de la raíz para sobrevivir a los cambios de escena
	reparent.call_deferred(get_tree().root)
	_start.call_deferred()


func _start() -> void:
	name = "PlaytestWatcher"
	var holder: Node = Node.new()
	get_tree().root.add_child(holder)
	get_tree().current_scene = holder
	SceneTransitionLoader.load_scene(_stage, "LA JAULA" if _stage.contains("cage") else "EL CALLEJÓN", "Partida vigilada", Color(0.18, 0.94, 0.52), not _auto)
	_say("INICIO", "calidad %d" % SettingsManager.graphics_quality)


func _say(kind: String, text: String, shot: bool = false) -> void:
	_log.store_line("%7.1f %-9s %s%s" % [Time.get_ticks_msec() / 1000.0, kind, text, "  [captura_%03d]" % _shot if shot else ""])
	_log.flush()
	if shot:
		_capture()


func _warn(key: String, text: String) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if now < float(_cooldown.get(key, 0.0)):
		return
	_cooldown[key] = now + 12.0
	_say("AVISO", text, true)


func _capture() -> void:
	_last_shot_us = Time.get_ticks_usec()
	var img: Image = get_viewport().get_texture().get_image()
	if img == null:
		return
	img.resize(960, int(960.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_BILINEAR)
	var path: String = _dir.path_join("captura_%03d.jpg" % _shot)
	_shot += 1
	WorkerThreadPool.add_task(func() -> void: img.save_jpg(path, 0.8))


func _process(delta: float) -> void:
	if SceneTransitionLoader.is_loading():
		_last_us = 0
		return
	var now_us: int = Time.get_ticks_usec()
	if _last_us > 0:
		var ms: float = (now_us - _last_us) / 1000.0
		_frames += 1
		_worst_ms = maxf(_worst_ms, ms)
		if ms > 33.0:
			_slow_frames += 1
		var cur: Array = [int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), _fighters().size() if ms > 80.0 else 0, int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE) + Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH))]
		if ms > (80.0 if _measure else 180.0):
			_say("TIRON", "%.0f ms | luchadores %d | nodos %+d | shaders compilados %d | proceso %.0f ms, física %.0f ms%s" % [ms, cur[1], cur[0] - _prev[0], cur[2] - _prev[2], Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, " | (captura del vigilante)" if now_us - _last_shot_us < 300000 and _last_shot_us > 0 else ""])
		_prev = cur
	_last_us = now_us
	var real: float = delta / maxf(Engine.time_scale, 0.01)
	_slow_scale_t = _slow_scale_t + real if Engine.time_scale < 0.95 and not get_tree().paused else 0.0
	if _slow_scale_t > 4.0:
		_warn("escala", "tiempo ralentizado (%.2f) más de 4 s" % Engine.time_scale)
	_shot_t += real
	_beat_t += real
	_scan_t += real
	if _scan_t >= 0.1:
		_scan(_scan_t)
		_scan_t = 0.0
	if _shot_t >= 6.0 and not _measure:
		_shot_t = 0.0
		_capture()
	if _beat_t >= 10.0:
		_heartbeat()


func _fighters() -> Array[FighterBase]:
	var out: Array[FighterBase] = []
	for g: StringName in [&"player", &"enemies"]:
		for n: Node in get_tree().get_nodes_in_group(g):
			if n is FighterBase:
				out.append(n as FighterBase)
	return out


func _state(f: FighterBase) -> String:
	return CombatEnums.CombatState.keys()[f.combat_component.current_state]


func _p(v: Vector3) -> String:
	return "(%.1f, %.1f, %.1f)" % [v.x, v.y, v.z]


func _heartbeat() -> void:
	_beat_t = 0.0
	var t: String = "fps %d · lentos %d/%d · peor %.0f ms" % [Engine.get_frames_per_second(), _slow_frames, _frames, _worst_ms]
	for f: FighterBase in _fighters():
		t += " | %s %s vida %.0f %s" % [f.name, _state(f), f.combat_component.current_hp, _p(f.global_position)]
	_say("ESTADO", t)
	_frames = 0
	_slow_frames = 0
	_worst_ms = 0.0


func _hook(f: FighterBase) -> void:
	_seen[f.get_instance_id()] = true
	var c: CombatComponent = f.combat_component
	var n: String = f.name
	_say("APARECE", "%s en %s" % [n, _p(f.global_position)])
	c.state_changed.connect(func(a: CombatEnums.CombatState, b: CombatEnums.CombatState) -> void:
		if f.actor_group == &"player" or b >= CombatEnums.CombatState.COUNTERING:
			_say("estado", "%s %s -> %s" % [n, CombatEnums.CombatState.keys()[a], CombatEnums.CombatState.keys()[b]]))
	c.attack_landed.connect(func(target: Node3D, atk: AttackData, blocked: bool) -> void:
		var d: float = f.global_position.distance_to(target.global_position) if target != null else -1.0
		_say("golpe", "%s -> %s %s a %.2f m%s" % [n, target.name if target != null else &"nadie", atk.attack_id if atk != null else &"?", d, " (bloqueado)" if blocked else ""])
		if d > 2.6:
			_warn("lejos" + n, "%s conecta un golpe a %.2f m" % [n, d]))
	c.died.connect(func(_v: Node3D) -> void: _say("CAE", n, true))


func _scan(dt: float) -> void:
	if get_tree().paused:
		return
	var list: Array[FighterBase] = _fighters()
	var cam: Camera3D = get_viewport().get_camera_3d()
	for f: FighterBase in list:
		if f.combat_component == null:
			continue
		var id: int = f.get_instance_id()
		if not _seen.has(id):
			_hook(f)
		var p: Vector3 = f.global_position
		var st: CombatEnums.CombatState = f.combat_component.current_state
		var tr: Dictionary = _track.get_or_add(id, {"p": p, "st": st, "t": 0.0, "stuck": 0.0, "air": 0.0})
		if not p.is_finite():
			_warn("nan%d" % id, "%s tiene posición inválida" % f.name)
			continue
		var step: float = p.distance_to(tr["p"])
		if step > 14.0 * maxf(dt, 0.1):
			_warn("salto%d" % id, "%s salta %.1f m de golpe: %s -> %s (%s)" % [f.name, step, _p(tr["p"]), _p(p), _state(f)])
		if p.y < -1.0:
			_warn("caida%d" % id, "%s está bajo el suelo: %s" % [f.name, _p(p)])
		tr["t"] = float(tr["t"]) + dt if st == tr["st"] else 0.0
		var timed: bool = st not in [CombatEnums.CombatState.IDLE, CombatEnums.CombatState.MOVING, CombatEnums.CombatState.GUARDING, CombatEnums.CombatState.DEAD, CombatEnums.CombatState.PLANTED_SLIP]
		if timed and float(tr["t"]) > 7.0:
			_warn("atasco%d" % id, "%s lleva %.0f s en %s" % [f.name, tr["t"], _state(f)])
		# Quiere moverse pero no avanza
		var wants: bool = st == CombatEnums.CombatState.MOVING and Vector2(f.velocity.x, f.velocity.z).length() > 0.8
		tr["stuck"] = float(tr["stuck"]) + dt if wants and step < 0.15 * dt else 0.0
		if float(tr["stuck"]) > 2.0:
			_warn("bloq%d" % id, "%s camina sin avanzar en %s" % [f.name, _p(p)])
		tr["air"] = float(tr["air"]) + dt if not f.is_on_floor() and absf(f.velocity.y) < 0.05 and st != CombatEnums.CombatState.DEAD else 0.0
		if float(tr["air"]) > 2.5:
			_warn("flota%d" % id, "%s flota sin suelo en %s (%s)" % [f.name, _p(p), _state(f)])
		tr["p"] = p
		tr["st"] = st
	for i: int in list.size():
		for j: int in range(i + 1, list.size()):
			var a: FighterBase = list[i]
			var b: FighterBase = list[j]
			var both_up: bool = a.combat_component.current_state < CombatEnums.CombatState.COUNTERING and b.combat_component.current_state < CombatEnums.CombatState.COUNTERING
			if both_up and a.global_position.distance_to(b.global_position) < 0.28:
				_warn("encima%d%d" % [a.get_instance_id(), b.get_instance_id()], "%s y %s están uno dentro del otro" % [a.name, b.name])
	if cam != null and not list.is_empty() and list[0].actor_group == &"player":
		var q: PhysicsPointQueryParameters3D = PhysicsPointQueryParameters3D.new()
		q.position = cam.global_position
		q.collision_mask = 1
		if not cam.get_world_3d().direct_space_state.intersect_point(q, 1).is_empty():
			_warn("camara", "la cámara está dentro de una pared en %s" % _p(cam.global_position))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _log != null:
		_say("FIN", "ventana cerrada")
