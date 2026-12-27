extends Node3D
## Banco de movimiento del protagonista (solo desarrollo): repite cada golpe y desplazamiento en las mismas condiciones,
## mide lo que delata un movimiento falso y guarda una tira de imágenes de perfil y desde la cámara trasera.
## Uso: godot --fixed-fps 60 --path . res://tools/motion_lab/MotionLab.tscn -- --out=<carpeta> [--only=jab,walk] [--noshots]

const COLS: int = 12
const CELL: Vector2i = Vector2i(230, 300)
## [clave, tipo, dato, segundos, distancia al rival]
var _cases: Array = [
	["jab", "atk", &"boxing_jab_l", 0.60, 1.15], ["cross", "atk", &"boxing_cross_r", 0.62, 1.15],
	["hook_l", "atk", &"boxing_hook_l", 0.66, 1.1], ["hook_r", "atk", &"boxing_hook_r", 0.66, 1.1],
	["body_l", "atk", &"boxing_body_hook_l", 0.68, 1.1], ["body_r", "atk", &"boxing_body_hook_r", 0.68, 1.1],
	["upper_r", "atk", &"boxing_uppercut_r", 0.95, 1.1], ["upper_l", "atk", &"boxing_uppercut_l", 0.90, 1.1],
	["overhand", "atk", &"boxing_overhand_r", 0.95, 1.2], ["stepjab", "atk", &"sit_outside_step_in_jab", 0.62, 1.8],
	["air_cross", "atk", &"boxing_cross_r", 0.62, 0.0],
	["combo", "combo", 4, 1.60, 1.15],
	["combo_h", "combo", [0, 0, 1, 0, 1], 1.80, 1.15], ["combo_far", "combo", 5, 1.80, 1.9], ["combo_air", "combo", 5, 1.60, 0.0],
	["walk", "move", {"move_forward": [0.0, 1.4]}, 2.2, 0.0],
	["back", "move", {"move_backward": [0.0, 1.4]}, 2.2, 0.0],
	["strafe", "move", {"move_right": [0.0, 1.0], "move_left": [1.0, 2.0]}, 2.6, 0.0],
	["g_walk", "move", {"move_forward": [0.0, 1.1]}, 1.9, 4.2],
	["g_strafe", "move", {"move_right": [0.0, 1.0], "move_left": [1.0, 2.0]}, 2.6, 2.4],
	["dodge_l", "dodge", Vector2(-1, 0), 0.9, 1.3], ["dodge_b", "dodge", Vector2(0, 1), 0.9, 1.3],
	["duck", "dodge", Vector2(0, -1), 0.9, 1.3], ["dash", "dash", "move_right", 0.9, 1.6], ["dash_f", "dash", "move_forward", 0.9, 3.4],
	["dodge_hit", "dodge_atk", Vector2(-1, 0), 1.1, 1.3],
]
var _out: String = "user://motion"
var _only: PackedStringArray = []
var _shots: bool = true
var _seed: int = 1 # misma semilla = mismos golpes elegidos, para comparar antes y después
var _evade: String = "" # "duck", "left", "right" o "back": cuántos golpes del enemigo esquiva esa maniobra a tiempo
var _hits: String = "" # "0/3" = primera de tres partes de la prueba de acierto (combinar con --noshots)
var _views: Array[SubViewport] = []
var _cams: Array[Camera3D] = []
var _player: PlayerController = null
var _foe: EnemyAIController = null
var _hit_frame: int = -1
var _hit_part: String = ""


## Se emite cuando todos los luchadores ya han movido su esqueleto: medir antes daría resbalones falsos al acelerar.
signal _late


func _process(_dt: float) -> void:
	_late.emit()


func _ready() -> void:
	process_priority = 1000
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	SettingsManager.graphics_quality = 1
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--only="):
			_only = a.trim_prefix("--only=").split(",")
		elif a.begins_with("--evade="):
			_evade = a.trim_prefix("--evade=")
		elif a.begins_with("--hits="):
			_hits = a.trim_prefix("--hits=")
		elif a.begins_with("--seed="):
			_seed = int(a.trim_prefix("--seed="))
		elif a == "--noshots":
			_shots = false
	DirAccess.make_dir_recursive_absolute(_out)
	_build_room()
	if _evade != "":
		await _run_evade()
		get_tree().quit()
		return
	if _hits != "":
		await _run_hits()
		get_tree().quit()
		return
	for c: Array in _cases:
		if _only.is_empty() or _only.has(c[0]):
			await _run_case(c)
	get_tree().quit()


func _build_room() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(60, 1, 60)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(60, 60)
	mesh.mesh = plane
	var sh: Shader = Shader.new()
	sh.code = "shader_type spatial; varying vec3 w; void vertex(){w=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;} void fragment(){vec2 g=abs(fract(w.xz*2.0)-0.5); float l=step(0.48,max(g.x,g.y)); ALBEDO=mix(vec3(0.42),vec3(0.15),l); ROUGHNESS=1.0;}"
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = sh
	mesh.material_override = m
	add_child(mesh)
	for ang: Vector3 in [Vector3(-50, 40, 0), Vector3(-30, -130, 0)]:
		var sun: DirectionalLight3D = DirectionalLight3D.new()
		sun.rotation_degrees = ang
		sun.light_energy = 1.3
		sun.shadow_enabled = ang.x < -40.0
		add_child(sun)
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color(0.62, 0.66, 0.70)
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color.WHITE
	we.environment.ambient_light_energy = 0.7
	add_child(we)
	if not _shots:
		return
	for i: int in range(2):
		var v: SubViewport = SubViewport.new()
		v.size = CELL
		v.world_3d = get_world_3d()
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		v.msaa_3d = Viewport.MSAA_4X
		add_child(v)
		var cam: Camera3D = Camera3D.new()
		cam.fov = 38.0
		v.add_child(cam)
		cam.make_current()
		_views.append(v)
		_cams.append(cam)


func _spawn(dist: float) -> void:
	if _player != null:
		_player.free()
	if _foe != null:
		_foe.free()
	_foe = null
	CombatDirector.reset_encounter()
	Engine.time_scale = 1.0
	_player = (load("res://scenes/actors/Player.tscn") as PackedScene).instantiate() as PlayerController
	add_child(_player)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if dist > 0.0:
		_foe = (load("res://scenes/actors/EnemyBase.tscn") as PackedScene).instantiate() as EnemyAIController
		_foe.stats = (load("res://resources/stats_enemy_brawler.tres") as Resource).duplicate()
		_foe.stats.max_hp = 9000.0
		_foe.is_practice_dummy = true
		add_child(_foe)
		_foe.global_position = Vector3(0, 0, -dist)
		_foe.combat_component.hit_received.connect(func(_a: Variant, d: AttackData, _h: float, _s: float, _b: bool) -> void:
			if _hit_frame < 0:
				_hit_frame = -2
				_hit_part = String(d.attack_id))
		_player.set_exploration_mode(false)
		CombatDirector.register_enemy(_foe)
		_foe.is_combat_active = true


func _find_attack(id: StringName) -> AttackData:
	var ms: Variant = _player.combat_component.current_moveset
	var pool: Array = []
	pool.append_array(ms.light_combo)
	pool.append_array(ms.heavy_combo)
	pool.append_array(ms.situational_attacks.values())
	pool.append_array(ms.counter_attacks.values())
	for a: Variant in pool:
		if a is AttackData and (a as AttackData).attack_id == id:
			return (a as AttackData).duplicate() as AttackData
	return null


## Golpes altos y al cuerpo del enemigo contra una esquiva lanzada 0,10 s antes de que el puño salga.
func _run_evade() -> void:
	var dirs: Dictionary = {"duck": Vector2(0, -1), "left": Vector2(-1, 0), "right": Vector2(1, 0), "back": Vector2(0, 1), "none": Vector2.ZERO}
	var tally: Dictionary = {}
	for id: StringName in [&"boxing_jab_l", &"boxing_cross_r", &"boxing_hook_l", &"boxing_hook_r", &"boxing_overhand_r", &"boxing_body_hook_l", &"boxing_uppercut_r"]:
		var hits: int = 0
		for n: int in range(4):
			_spawn(1.0 + 0.1 * n)
			var got: Array = [0]
			_player.combat_component.hit_received.connect(func(_a: Variant, _d: AttackData, _h: float, _s: float, _b: bool) -> void: got[0] = 1)
			for i: int in range(20):
				await get_tree().process_frame
			var foe: CombatComponent = _foe.combat_component
			foe.request_custom_attack(_find_attack(id), Vector3.BACK, _player)
			var done: bool = _evade == "none"
			for i: int in range(80):
				if not done and foe.current_state == CombatEnums.CombatState.STARTUP and foe._state_timer <= 0.10:
					done = true
					_player.combat_component.request_smart_tap_dodge(dirs[_evade])
				await get_tree().process_frame
			hits += got[0]
		tally[id] = "%d/4" % hits
	print("[E] %-6s recibe %s" % [_evade, tally])


## ¿Conecta cada golpe del jugador y de los enemigos a varias distancias contra un rival quieto?
func _run_hits() -> void:
	var part: PackedStringArray = _hits.split("/")
	_spawn(1.0)
	var jobs: Array = []
	for who: int in range(2):
		var ms: Variant = (_player if who == 0 else _foe).combat_component.current_moveset
		var seen: Dictionary = {}
		var pool: Array = []
		pool.append_array(ms.light_combo)
		pool.append_array(ms.heavy_combo)
		pool.append_array(ms.situational_attacks.values())
		pool.append_array(ms.counter_attacks.values())
		for a: Variant in pool:
			if a is AttackData and not seen.has((a as AttackData).attack_id):
				seen[(a as AttackData).attack_id] = true
				jobs.append([who, (a as AttackData).duplicate()])
	for j: int in range(jobs.size()):
		if j % int(part[1]) != int(part[0]):
			continue
		var line: String = ""
		for dist: float in [0.8, 1.0, 1.3, 1.6]:
			_spawn(dist)
			var got: Array = [false]
			var att: FighterBase = _player if jobs[j][0] == 0 else _foe
			var vic: FighterBase = _foe if jobs[j][0] == 0 else _player
			vic.combat_component.hit_received.connect(func(_a: Variant, _d: AttackData, _h: float, _s: float, _b: bool) -> void: got[0] = true)
			for i: int in range(20):
				await get_tree().process_frame
			var dir: Vector3 = Vector3.FORWARD if att == _player else Vector3.BACK
			var ok: bool = att.combat_component.request_custom_attack((jobs[j][1] as AttackData).duplicate(), dir, vic)
			for i: int in range(75):
				await get_tree().process_frame
			line += " %.1f:%s" % [dist, "SI" if got[0] else ("no" if ok else "rechazado")]
		print("[H] %s %-34s%s" % ["jugador" if jobs[j][0] == 0 else "enemigo", (jobs[j][1] as AttackData).attack_id, line])


func _bone(who: FighterBase, b: String) -> Vector3:
	return who.humanoid_driver.get_bone_world_position(b)


func _run_case(c: Array) -> void:
	seed(_seed)
	_spawn(float(c[4]))
	_hit_frame = -1
	_hit_part = "-"
	for i: int in range(60):
		await get_tree().process_frame
	var comb: CombatComponent = _player.combat_component
	var kind: String = c[1]
	var secs: float = float(c[3])
	var frames: int = int(secs * 60.0)
	if kind == "atk":
		var atk: AttackData = _find_attack(c[2])
		comb.request_custom_attack(atk, Vector3.FORWARD, _foe)
	elif kind == "dodge" or kind == "dodge_atk":
		comb.request_smart_tap_dodge(c[2])
	elif kind == "dash":
		Input.action_press(c[2])
		await get_tree().physics_frame
		_player.call(&"_try_start_combat_dash")
		Input.action_release(c[2])
	var strip: Image = Image.create(CELL.x * COLS, CELL.y * 2, false, Image.FORMAT_RGB8) if _shots else null
	var rows: Array[Dictionary] = []
	var csv: FileAccess = FileAccess.open(_out.path_join("%s.csv" % c[0]), FileAccess.WRITE)
	csv.store_line("f,state,hlx,hly,hlz,hrx,hry,hrz,flx,fly,flz,frx,fry,frz,headx,heady,headz,hipx,hipy,hipz,elbL,elbR,kneeL,kneeR,spine,rootz,atk")
	var next_col: int = 0
	for f: int in range(frames):
		var tsec: float = f / 60.0
		if kind == "move":
			for act: String in (c[2] as Dictionary):
				var w: Array = c[2][act]
				if tsec >= w[0] and tsec < w[1]:
					Input.action_press(act)
				else:
					Input.action_release(act)
		elif kind == "combo" and f % 8 == 0:
			if c[2] is Array and f >= 0 and int(c[2][(f / 16) % (c[2] as Array).size()]) == 1:
				comb.request_heavy_attack(Vector3.FORWARD, -1, _foe)
			else:
				comb.request_light_attack(Vector3.FORWARD, -1, _foe)
		elif kind == "dodge_atk" and f % 6 == 0 and f >= 12 and f < 30:
			comb.request_light_attack(Vector3.FORWARD, -1, _foe)
		if _shots:
			var base: Vector3 = _player.global_position
			var mid: Vector3 = base + Vector3(0, 0.92, -float(c[4]) * 0.35 if float(c[4]) < 2.0 else 0.0)
			_cams[0].look_at_from_position(mid + Vector3(3.5, 0.25, 0.0), mid)
			_cams[1].look_at_from_position(mid + Vector3(-1.7, 0.9, 3.2) if kind == "move" else mid + Vector3(2.0, 0.6, -2.9), mid)
		await _late
		if _hit_frame == -2:
			_hit_frame = f
		var r: Dictionary = _sample(f)
		rows.append(r)
		csv.store_line(_csv(r))
		if _shots and next_col < COLS and f >= int(float(next_col) * float(frames - 1) / float(COLS - 1)):
			await RenderingServer.frame_post_draw
			for v: int in range(2):
				var im: Image = _views[v].get_texture().get_image()
				im.convert(Image.FORMAT_RGB8)
				strip.blit_rect(im, Rect2i(Vector2i.ZERO, CELL), Vector2i(next_col * CELL.x, v * CELL.y))
			next_col += 1
	for act2: String in ["move_forward", "move_backward", "move_left", "move_right"]:
		Input.action_release(act2)
	if _shots:
		strip.save_jpg(_out.path_join("%s.jpg" % c[0]), 0.88)
	_report(c, rows)


func _angle(a: Vector3, b: Vector3, d: Vector3) -> float:
	return 180.0 - rad_to_deg((a - b).angle_to(d - b))


func _sample(f: int) -> Dictionary:
	var p: PlayerController = _player
	var hips: Vector3 = _bone(p, "Hips")
	var up: Vector3 = _bone(p, "Neck") - hips
	return {
		"atk": String(p.combat_component.active_attack.attack_id) if p.combat_component.active_attack != null else "-", "sock": String(p.combat_component.active_attack.hitbox_socket) if p.combat_component.active_attack != null else "", "f": f, "st": int(p.combat_component.current_state),
		"hl": _bone(p, "LeftHand"), "hr": _bone(p, "RightHand"), "fl": _bone(p, "LeftFoot"), "fr": _bone(p, "RightFoot"),
		"pl": [p.stickman_animator._ft_planted[0], p.stickman_animator._ft_planted[1]], "tl": _bone(p, "LeftToeBase"), "tr": _bone(p, "RightToeBase"),
		"head": _bone(p, "Head"), "hip": hips,
		"el": _angle(_bone(p, "LeftArm"), _bone(p, "LeftForeArm"), _bone(p, "LeftHand")),
		"er": _angle(_bone(p, "RightArm"), _bone(p, "RightForeArm"), _bone(p, "RightHand")),
		"kl": _angle(_bone(p, "LeftUpLeg"), _bone(p, "LeftLeg"), _bone(p, "LeftFoot")),
		"kr": _angle(_bone(p, "RightUpLeg"), _bone(p, "RightLeg"), _bone(p, "RightFoot")),
		"sp": rad_to_deg(up.angle_to(Vector3.UP)), "root": p.global_position,
		"sh": _bone(p, "RightArm") - _bone(p, "LeftArm"), "pel": _bone(p, "RightUpLeg") - _bone(p, "LeftUpLeg"),
	}


func _csv(r: Dictionary) -> String:
	var s: PackedStringArray = [str(r["f"]), CombatEnums.CombatState.keys()[r["st"]]]
	for k: String in ["hl", "hr", "fl", "fr", "head", "hip"]:
		var v: Vector3 = r[k]
		s.append("%.3f,%.3f,%.3f" % [v.x, v.y, v.z])
	for k: String in ["el", "er", "kl", "kr", "sp"]:
		s.append("%.1f" % float(r[k]))
	s.append("%.3f" % (r["root"] as Vector3).z)
	s.append(r["atk"])
	return ",".join(s)


func _yaw(v: Vector3) -> float:
	return rad_to_deg(atan2(v.z, v.x))


## Resumen de una línea: contacto, extensión, giro, deslizamiento de pies apoyados, sacudidas y equilibrio.
func _report(c: Array, rows: Array[Dictionary]) -> void:
	var slip: Array[float] = [0.0, 0.0]
	var peak_v: float = 0.0
	var peak_a: float = 0.0
	var peak_a_f: int = 0
	var head_v: float = 0.0
	var spine: float = 0.0
	var knee: float = 0.0
	var act_f: int = -1
	var min_fist: float = 9.0
	var ext: float = 180.0
	var ext_f: int = -1
	var left: bool = kind_left(c)
	var hk: String = "hl" if left else "hr"
	var ek: String = "el" if left else "er"
	var both_up: int = 0
	for i: int in range(rows.size()):
		var r: Dictionary = rows[i]
		if act_f < 0 and r["st"] == CombatEnums.CombatState.ACTIVE:
			act_f = i
		spine = maxf(spine, r["sp"])
		knee = maxf(knee, maxf(r["kl"], r["kr"]))
		if act_f >= 0 and float(r[ek]) < ext and i < act_f + 16:
			ext = r[ek]
			ext_f = i
		if _foe != null:
			min_fist = minf(min_fist, (r[hk] as Vector3).distance_to(_bone(_foe, "Head")))
		if i == 0:
			continue
		var q: Dictionary = rows[i - 1]
		var ground: int = 0
		for side: int in range(2):
			var tk: String = "tl" if side == 0 else "tr"
			var a: Vector3 = q[tk]
			var b: Vector3 = r[tk]
			if q["pl"][side] and r["pl"][side]:
				ground += 1
				slip[side] += Vector2(b.x - a.x, b.z - a.z).length()
		if not r["pl"][0] and not r["pl"][1]:
			both_up += 1
		var rel_b: Vector3 = (r[hk] as Vector3) - (r["root"] as Vector3)
		var rel_a: Vector3 = (q[hk] as Vector3) - (q["root"] as Vector3)
		var v: Vector3 = (rel_b - rel_a) * 60.0
		peak_v = maxf(peak_v, v.length())
		head_v = maxf(head_v, ((r["head"] as Vector3) - (r["root"] as Vector3) - (q["head"] as Vector3) + (q["root"] as Vector3)).length() * 60.0)
		if i > 1:
			var z: Dictionary = rows[i - 2]
			var v0: Vector3 = (rel_a - ((z[hk] as Vector3) - (z["root"] as Vector3))) * 60.0
			if (v - v0).length() > peak_a:
				peak_a = (v - v0).length()
				peak_a_f = i
	var hit: String = "sin contacto"
	if _hit_frame >= 0 and act_f >= 0:
		var h: Dictionary = rows[_hit_frame]
		var h0: Dictionary = rows[0]
		hit = "contacto f%d (act+%d) codo %.0f° hombros %.0f° cadera %.0f°" % [_hit_frame, _hit_frame - act_f, h[ek], wrapf(_yaw(h["sh"]) - _yaw(h0["sh"]), -180, 180), wrapf(_yaw(h["pel"]) - _yaw(h0["pel"]), -180, 180)]
	var travel: float = (rows[-1]["root"] as Vector3).distance_to(rows[0]["root"])
	if c[1] == "combo":
		_report_chain(c[0], rows)
	print("[M] %-9s %s | max ext codo %.0f° f%d | mano %.1f m/s salto %.1f f%d | cabeza %.1f m/s | desliza izq %.2f der %.2f m, viaje %.2f, aire %d f | tronco %.0f° rodilla %.0f°" % [c[0], hit, ext, ext_f, peak_v, peak_a, peak_a_f, head_v, slip[0], slip[1], travel, both_up, spine, knee])


## Encadenados: los peores momentos de cada pie y cada mano, con el fotograma y el golpe en curso.
func _report_chain(id: String, rows: Array[Dictionary]) -> void:
	var ev: Array = []
	var total: Dictionary = {"tl": 0.0, "tr": 0.0}
	var rough: float = 0.0
	for i: int in range(2, rows.size()):
		var a: Dictionary = rows[i - 2]
		var b: Dictionary = rows[i - 1]
		var r: Dictionary = rows[i]
		for s: int in range(2):
			var tk: String = ["tl", "tr"][s]
			if b["pl"][s] and r["pl"][s]:
				var d: float = Vector2(r[tk].x - b[tk].x, r[tk].z - b[tk].z).length()
				total[tk] += d
				if d > 0.008:
					ev.append([d * 300.0, "pie %s f%d %.1f cm %s / %s" % [tk, i, d * 100.0, CombatEnums.CombatState.keys()[r["st"]], r["atk"]]])
			var hk: String = ["hl", "hr"][s]
			if r["st"] == CombatEnums.CombatState.ACTIVE and r["sock"] == ["hand_l", "hand_r"][s]:
				continue # el puño que pega debe salir y frenar de golpe
			var j: float = ((r[hk] - r["root"]) - 2.0 * (b[hk] - b["root"]) + (a[hk] - a["root"])).length() * 60.0
			rough += j
			if j > 4.5:
				ev.append([j, "mano %s f%d %.1f m/s %s / %s" % [hk, i, j, CombatEnums.CombatState.keys()[r["st"]], r["atk"]]])
	ev.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	print("[C] %s resbala izq %.2f der %.2f m, aspereza mano libre %.2f, eventos %d" % [id, total["tl"], total["tr"], rough / rows.size(), ev.size()])
	for e: Array in ev.slice(0, 14):
		print("    ", e[1])


func kind_left(c: Array) -> bool:
	return c[1] == "atk" and (String(c[2]).contains("_l") or String(c[2]).contains("jab"))
