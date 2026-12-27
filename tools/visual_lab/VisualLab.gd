extends Node
## Visor en vivo para trabajar el apartado visual (solo desarrollo).
## - Los `.gdshader` guardados en disco se recargan al momento, sin cerrar el juego.
## - `live.json` cambia escenario, cámara fija y valores del Environment en caliente.
## - Si cambia un `.gd` o `.tscn`, el visor se reinicia solo.
## Teclas: F2 = siguiente escenario, F4 = ocultar panel.
## Medición: godot --path . res://tools/visual_lab/VisualLab.tscn -- --bench --out=<carpeta>
## Con --base mide solo el coste total de cada escenario.
## Con --calidad=0..2 usa Rendimiento, Equilibrado o Alta (por defecto).
## Capturas repetibles y parpadeo: ... -- --shots --out=<carpeta> [--stages=alley,docks]
## Personajes: ... -- --chars --out=<carpeta> [--stages=...] [--lineup]
## Luz: ... -- --light --out=<carpeta> [--stages=...]
## Agua: ... -- --water --out=<carpeta> [--stages=alley,docks]

const LIVE_PATH: String = "res://tools/visual_lab/live.json"
const POLL_SECONDS: float = 0.4
const STAGES: Dictionary = {
	"alley": "res://scenes/stages/alley_stage_01.tscn",
	"hallway": "res://scenes/stages/daredevil_hallway_stage_02.tscn",
	"docks": "res://scenes/stages/docks_stage_03.tscn",
	"stairwell": "res://scenes/stages/daredevil_stairwell_stage_04.tscn",
	"cage": "res://scenes/stages/cage_arena_stage_05.tscn",
	"practice": "res://scenes/stages/practice_sandbox_stage.tscn",
}

var _stage: Node = null
var _stage_key: String = ""
var _live: Dictionary = {}
var _mtimes: Dictionary = {}
var _poll_left: float = 0.0
var _shot_cam: Camera3D = null
var _env_defaults: Dictionary = {}
var _label: Label = null
var _panel: PanelContainer = null
var _loaded_ms: int = 0
var _last_event: String = "Esperando cambios"
var _bench: bool = false
var _out_dir: String = "user://"
var _shots: bool = false
var _chars: bool = false
var _only: PackedStringArray = []


func _ready() -> void:
	# Calidad alta solo en memoria: no se toca la configuración guardada del jugador
	SettingsManager.graphics_quality = SettingsManager.QUALITY_HIGH
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--bench":
			_bench = true
		elif arg == "--shots":
			_shots = true
		elif arg == "--water":
			_shots = true
			_chars = true
		elif arg == "--light":
			_shots = true
			_chars = true
		elif arg == "--chars":
			_shots = true
			_chars = true
		elif arg.begins_with("--calidad="):
			# Nombre distinto del --quality del juego, que guarda el ajuste del jugador
			SettingsManager.graphics_quality = int(arg.trim_prefix("--calidad="))
		elif arg.begins_with("--stages="):
			_only = arg.trim_prefix("--stages=").split(",")
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if _bench or _shots:
		if _chars: _run_chars.call_deferred()
		elif _shots: _run_shots.call_deferred()
		else: _run_bench.call_deferred()
		return
	_build_panel()
	_scan(true)
	_read_live()


func _process(delta: float) -> void:
	if _bench or _shots:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	# Se espera a que adopten su postura; congelarlos al nacer los deja con los brazos en cruz
	if _live.get("freeze_enemies", false) and Time.get_ticks_msec() - _loaded_ms > 2500:
		for e: Node in get_tree().get_nodes_in_group(&"enemies"):
			e.process_mode = Node.PROCESS_MODE_DISABLED
	if _shot_cam != null:
		_shot_cam.make_current()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_poll_left -= delta
	if _poll_left <= 0.0:
		_poll_left = POLL_SECONDS
		_scan(false)
		_refresh_panel()


func _unhandled_key_input(event: InputEvent) -> void:
	var k: InputEventKey = event as InputEventKey
	if k == null or not k.pressed or k.echo or _bench or _shots:
		return
	if k.keycode == KEY_F2:
		var keys: Array = STAGES.keys()
		_load_stage(str(keys[(keys.find(_stage_key) + 1) % keys.size()]))
	elif k.keycode == KEY_F4:
		_panel.visible = not _panel.visible


# --- Recarga en caliente -----------------------------------------------------

func _scan(first: bool) -> void:
	for path: String in _watched_files():
		var t: int = FileAccess.get_modified_time(path)
		var old: int = int(_mtimes.get(path, 0))
		_mtimes[path] = t
		if first or t == old:
			continue
		if path == LIVE_PATH:
			_read_live()
		elif path.ends_with(".gdshaderinc"):
			(load(path) as ShaderInclude).code = FileAccess.get_file_as_string(path)
			_last_event = "Biblioteca actualizada: %s" % path.get_file()
			print("[VisualLab] ", _last_event)
		elif path.ends_with(".gdshader"):
			var sh: Shader = load(path) as Shader
			var code: String = FileAccess.get_file_as_string(path)
			if sh != null and code.length() > 0:
				sh.code = code
				_last_event = "Shader actualizado: %s" % path.get_file()
				print("[VisualLab] ", _last_event)
		else:
			print("[VisualLab] Reinicio por ", path)
			OS.set_restart_on_exit(true, OS.get_cmdline_args())
			get_tree().quit()
			return


func _watched_files() -> PackedStringArray:
	var out: PackedStringArray = [LIVE_PATH]
	for dir: String in ["res://shaders", "res://shaders/lib", "res://scripts/stage", "res://scripts/combat", "res://scripts/props", "res://scripts/autoload", "res://scenes/stages", "res://tools/visual_lab"]:
		for f: String in DirAccess.get_files_at(dir):
			if f.get_extension() in ["gdshader", "gdshaderinc", "gd", "tscn"]:
				out.append(dir + "/" + f)
	return out


func _read_live() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LIVE_PATH))
	if not (parsed is Dictionary):
		_last_event = "live.json con error de formato"
		return
	_live = parsed
	var key: String = str(_live.get("stage", "docks"))
	if key != _stage_key:
		_load_stage(key)
	else:
		_apply_live()
	_last_event = "Ajustes actualizados"


func _load_stage(key: String) -> void:
	if not STAGES.has(key):
		_last_event = "Escenario desconocido: " + key
		return
	if _stage != null:
		remove_child(_stage)
		_stage.queue_free()
	_env_defaults.clear()
	_stage_key = key
	_loaded_ms = Time.get_ticks_msec()
	_stage = (load(STAGES[key]) as PackedScene).instantiate()
	add_child(_stage)
	SettingsManager._apply_scene_video_settings.call_deferred()
	if not _bench and not _shots:
		_apply_live.call_deferred()


func _find_env() -> Environment:
	for n: Node in _stage.find_children("*", "WorldEnvironment", true, false):
		return (n as WorldEnvironment).environment
	return null


func _apply_live() -> void:
	var env: Environment = _find_env()
	if env != null:
		for p: String in _env_defaults:
			env.set(p, _env_defaults[p])
		var wanted: Dictionary = _live.get("env", {})
		for p: String in wanted:
			if not _env_defaults.has(p):
				_env_defaults[p] = env.get(p)
			env.set(p, wanted[p])
	if _shot_cam != null:
		_shot_cam.queue_free()
		_shot_cam = null
	var shot: Variant = _live.get("shot", null)
	if shot is Dictionary:
		_shot_cam = Camera3D.new()
		_shot_cam.fov = float(shot.get("fov", 60.0))
		add_child(_shot_cam)
		var p: Array = shot["pos"]
		var l: Array = shot["look"]
		_shot_cam.look_at_from_position(Vector3(p[0], p[1], p[2]), Vector3(l[0], l[1], l[2]))
		_shot_cam.make_current()
	# "snap": ruta de un PNG para guardar lo que se ve tras aplicar los ajustes
	var snap: String = str(_live.get("snap", ""))
	if snap != "":
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(snap)
		print("[VisualLab] Captura ", snap)




# --- Panel -------------------------------------------------------------------

func _build_panel() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.modulate.a = 0.88
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_panel)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 13)
	_panel.add_child(_label)


func _refresh_panel() -> void:
	var txt: String = "VISOR EN VIVO  ·  %s\n%d FPS  ·  GPU %.1f ms\n%s\n%s\n" % [
		_stage_key, Engine.get_frames_per_second(), _gpu_ms(), str(_live.get("note", "")), _last_event]
	for e: Array in _live.get("effects", []):
		txt += "\n%s  %s" % [{"hecho": "[x]", "en curso": "[>]"}.get(e[1], "[  ]"), e[0]]
	_label.text = txt + "\n\nF2 escenario  ·  F4 ocultar"


func _gpu_ms() -> float:
	var ms: float = RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	# La cámara espejada dibuja en su propia vista y también cuenta
	for p: Node in get_tree().get_nodes_in_group(&"planar_reflection"):
		for sv: Node in p.get_children():
			if (sv as SubViewport).render_target_update_mode == SubViewport.UPDATE_ALWAYS:
				RenderingServer.viewport_set_measure_render_time((sv as SubViewport).get_viewport_rid(), true)
				ms += RenderingServer.viewport_get_measured_render_time_gpu((sv as SubViewport).get_viewport_rid())
	return ms


# --- Medición ----------------------------------------------------------------

func _run_bench() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var rows: Array = []
	for key: String in _selected_stages():
		_load_stage(key)
		await _wait_s(1.5)
		for i: int in 40: # los shaders deben estar compilados antes de medir
			await RenderingServer.frame_post_draw
		var env: Environment = _find_env()
		var base: Dictionary = {}
		for p: String in ["ssr_enabled", "ssao_enabled", "volumetric_fog_enabled", "glow_enabled"]:
			base[p] = env.get(p)
		get_viewport().get_texture().get_image().save_png(_out_dir.path_join("antes_%s.png" % key))
		var row: Dictionary = {"stage": key, "draws": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "config": base}
		# Cada efecto se compara con una base medida justo antes: así no cuenta la deriva de reloj y temperatura
		row["base"] = await _sample(null)
		if OS.get_cmdline_user_args().has("--base"):
			row["base"] = snappedf((float(row["base"]) + await _sample(null) + await _sample(null)) / 3.0, 0.01)
			rows.append(row)
			print("[Bench] ", key, " ", row["base"])
			continue
		for p: String in base:
			row[p.trim_suffix("_enabled")] = await _ab(func(on: bool) -> SubViewport:
				env.set(p, on)
				return null)
			env.set(p, base[p])
		var lights: Array[Node] = _stage.find_children("*", "Light3D", true, false)
		row["pcss"] = await _ab(func(on: bool) -> SubViewport:
			for l: Light3D in lights:
				if l is DirectionalLight3D: l.light_angular_distance = 1.0 if on else 0.0
				elif l.shadow_enabled: l.light_size = 0.12 if on else 0.0
			return null)
		# Reflexión planar: segunda cámara espejada en Y a media resolución
		row["planar_media"] = await _ab(func(on: bool) -> SubViewport: return _make_mirror(env) if on else null)
		rows.append(row)
		print("[Bench] ", JSON.stringify(row))
	var f: FileAccess = FileAccess.open(_out_dir.path_join("bench.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(rows, "\t"))
	f.close()
	get_tree().quit()


func _make_mirror(env: Environment) -> SubViewport:
	var sv: SubViewport = SubViewport.new()
	sv.size = get_viewport().get_visible_rect().size * 0.5
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sv)
	RenderingServer.viewport_set_measure_render_time(sv.get_viewport_rid(), true)
	var src: Camera3D = get_viewport().get_camera_3d()
	var cam: Camera3D = Camera3D.new()
	var e: Environment = env.duplicate() as Environment
	for p: String in ["ssr_enabled", "ssao_enabled", "volumetric_fog_enabled", "glow_enabled"]:
		e.set(p, false)
	cam.environment = e
	cam.fov = src.fov
	sv.add_child(cam)
	var pos: Vector3 = src.global_position
	var fwd: Vector3 = -src.global_basis.z
	pos.y = -pos.y
	fwd.y = -fwd.y
	cam.look_at_from_position(pos, pos + fwd)
	cam.make_current()
	return sv


## Coste en ms de GPU de activar un efecto. Orden ABBA (apagado, encendido, encendido, apagado): cancela la deriva.
func _ab(setter: Callable) -> float:
	setter.call(false)
	var off: float = await _sample(null)
	var sv: SubViewport = setter.call(true)
	var on: float = await _sample(sv)
	on += await _sample(sv)
	if sv != null:
		sv.queue_free()
	setter.call(false)
	off += await _sample(null)
	return snappedf((on - off) * 0.5, 0.01)


func _wait_s(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


## Mediana de los ms de GPU durante ~0,3 s, tras 0,15 s de estabilización.
func _sample(extra: SubViewport) -> float:
	await _wait_s(0.15)
	var v: Array[float] = []
	var end: int = Time.get_ticks_msec() + 300
	while Time.get_ticks_msec() < end or v.size() < 9:
		await RenderingServer.frame_post_draw
		var ms: float = _gpu_ms()
		if extra != null:
			ms += RenderingServer.viewport_get_measured_render_time_gpu(extra.get_viewport_rid())
		v.append(ms)
	v.sort()
	return snappedf(v[v.size() / 2], 0.01)


func _selected_stages() -> Array:
	return STAGES.keys() if _only.is_empty() else Array(_only)


# --- Capturas repetibles -----------------------------------------------------

## Tres encuadres por escenario con el tiempo detenido y sin lluvia ni HUD. En cada uno avanza la cámara 2 mm
## cuatro veces y cuenta los píxeles que cambian de golpe: destellos y moiré.
func _run_shots() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(7)
	var result: Dictionary = {}
	for key: String in _selected_stages():
		Engine.time_scale = 1.0
		get_tree().paused = false
		_load_stage(key)
		await _wait_s(2.0)
		for i: int in 30:
			await RenderingServer.frame_post_draw
		var src: Transform3D = get_viewport().get_camera_3d().global_transform
		for n: Node in _stage.find_children("*", "GPUParticles3D", true, false) + _stage.find_children("*", "CPUParticles3D", true, false) + _stage.find_children("*", "Label3D", true, false):
			(n as Node3D).visible = false
		for n: Node in _stage.find_children("*", "CanvasLayer", true, false):
			(n as CanvasLayer).visible = false
		get_tree().paused = true
		Engine.time_scale = 0.0
		var cam: Camera3D = Camera3D.new()
		cam.fov = get_viewport().get_camera_3d().fov
		add_child(cam)
		cam.make_current()
		var fwd: Vector3 = (-src.basis.z * Vector3(1, 0, 1)).normalized()
		var side: Vector3 = fwd.cross(Vector3.UP)
		var base: Vector3 = src.origin + fwd * 4.5
		var views: Dictionary = {
			"juego": src,
			"pared": Transform3D(Basis.looking_at(fwd + side * 0.55), base),
			"suelo": Transform3D(Basis.looking_at(fwd - side * 0.25 - Vector3.UP * 0.55), base),
		}
		for v: String in views:
			var flicker: int = 0
			var prev: Image = null
			var heat: Image = null # dónde parpadea: rojo sobre la imagen oscurecida
			for step: int in 4:
				cam.global_transform = (views[v] as Transform3D).translated(fwd * 0.002 * step)
				for i: int in 4:
					await RenderingServer.frame_post_draw
				var img: Image = get_viewport().get_texture().get_image()
				if step == 0:
					img.save_png(_out_dir.path_join("%s_%s.png" % [key, v]))
				if step == 0:
					heat = img.duplicate()
					heat.convert(Image.FORMAT_RGB8)
					heat.adjust_bcs(0.6, 1.0, 0.3)
				img.convert(Image.FORMAT_L8)
				if prev != null:
					flicker += _count_flicker(prev, img, heat)
				prev = img
			heat.save_png(_out_dir.path_join("mapa_%s_%s.png" % [key, v]))
			result[key + "_" + v] = flicker
			print("[Shots] %s_%s parpadeo=%d" % [key, v, flicker])
		cam.queue_free()
	Engine.time_scale = 1.0
	get_tree().quit()


## Píxeles cuyo brillo no aparece en ningún vecino del fotograma siguiente (el desplazamiento normal no cuenta).
func _count_flicker(a: Image, b: Image, heat: Image) -> int:
	var w: int = a.get_width()
	var h: int = a.get_height()
	var da: PackedByteArray = a.get_data()
	var db: PackedByteArray = b.get_data()
	var total: int = 0
	for y: int in range(1, h - 1):
		var row: int = y * w
		for i: int in range(row + 1, row + w - 1):
			var v: int = da[i]
			if absi(v - db[i]) < 24:
				continue
			var hit: bool = false
			for o: int in [-1, 1, -w, w, -w - 1, -w + 1, w - 1, w + 1]:
				if absi(v - db[i + o]) < 24:
					hit = true
					break
			if not hit:
				total += 1
				heat.set_pixel(i - row, y, Color.RED)
	return total


# --- Personajes --------------------------------------------------------------

const MODELS: Array[String] = ["models/david", "models/enemies/brawler_adam", "models/enemies/brawler_brian", "models/enemies/rusher_james", "models/enemies/lider_alex", "models/ninja", "models/enemies/jefe_carnicero", "models/enemies/jefe_don_moretti", "models/enemies/jefe_perro_mayor"]


## Protagonista en cada escenario (vista de juego, espalda y cara) y, con --lineup, los nueve modelos sanos y heridos.
## "contorno" es el % del borde de la silueta que se distingue del fondo inmediato.
func _run_chars() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	seed(7)
	for key: String in _selected_stages():
		Engine.time_scale = 1.0
		get_tree().paused = false
		_load_stage(key)
		await _wait_s(0.3)
		var row: Array[Node3D] = []
		var lineup: bool = OS.get_cmdline_user_args().has("--lineup")
		if lineup:
			for m: String in MODELS:
				var e: Node3D = (load("res://scenes/actors/EnemyBase.tscn") as PackedScene).instantiate()
				var st: Resource = e.get("stats").duplicate()
				var scenes: Array[PackedScene] = [load("res://%s.glb" % m)]
				st.set("model_scenes", scenes)
				st.set("character_id", StringName(m))
				e.set("stats", st)
				e.position = Vector3(row.size() * 1.1 - 4.4, 0.05, 0.0)
				_stage.add_child(e)
				row.append(e)
		await _wait_s(1.6)
		var game: Transform3D = get_viewport().get_camera_3d().global_transform
		var fov: float = get_viewport().get_camera_3d().fov
		for n: Node in _stage.find_children("*", "GPUParticles3D", true, false) + _stage.find_children("*", "CPUParticles3D", true, false) + _stage.find_children("*", "Label3D", true, false) + _stage.find_children("*", "Sprite3D", true, false):
			(n as Node3D).visible = false
		for n: Node in _stage.find_children("*", "CanvasLayer", true, false):
			(n as CanvasLayer).visible = false
		get_tree().paused = true
		Engine.time_scale = 0.0
		var cam: Camera3D = Camera3D.new()
		add_child(cam)
		cam.make_current()
		if lineup:
			await _lineup_shots(cam, row, key)
		elif OS.get_cmdline_user_args().has("--water"):
			await _water_shots(cam, game, fov, key)
		elif OS.get_cmdline_user_args().has("--light"):
			await _light_shots(cam, game, fov, key)
		else:
			await _hero_shots(cam, game, fov, key)
		cam.queue_free()
	Engine.time_scale = 1.0
	get_tree().quit()


func _grab(file: String) -> Image:
	for i: int in 8:
		await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if file != "":
		img.save_png(_out_dir.path_join(file + ".png"))
	return img


func _hero_shots(cam: Camera3D, game: Transform3D, fov: float, key: String) -> void:
	var hero: Node3D = get_tree().get_first_node_in_group(&"player") as Node3D
	var drv: HumanoidSkeletonDriver = hero.find_children("*", "HumanoidSkeletonDriver", true, false)[0]
	var head: Vector3 = _bone_pos(drv, "Head")
	var fwd: Vector3 = (-game.basis.z * Vector3(1, 0, 1)).normalized()
	var side: Vector3 = fwd.cross(Vector3.UP)
	cam.fov = fov
	cam.global_transform = game
	var meshes: Array[Node] = drv.skeleton.find_children("*", "MeshInstance3D", true, false)
	print("[Chars] %s contorno=%d%%" % [key, await _outline(meshes, "ch_%s_juego" % key)])
	cam.fov = 40.0
	cam.look_at_from_position(head - fwd * 1.7 + side * 0.9 + Vector3.UP * 0.1, head - Vector3.UP * 0.35)
	await _grab("ch_%s_espalda" % key)
	cam.look_at_from_position(head + fwd * 0.95 + side * 0.45, head - Vector3.UP * 0.05)
	await _grab("ch_%s_cara" % key)


func _bone_pos(drv: HumanoidSkeletonDriver, bone: String) -> Vector3:
	return (drv.skeleton.global_transform * drv.skeleton.get_bone_global_pose(drv._find_bone_by_suffix(bone))).origin


## Compara dentro y fuera del contorno (3 px a cada lado) y cuenta dónde la diferencia es visible (≥ 6 de 255).
func _outline(meshes: Array[Node], file: String) -> int:
	var img: Image = await _grab(file)
	var flat: StandardMaterial3D = StandardMaterial3D.new()
	flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flat.albedo_color = Color(1, 0, 1)
	flat.disable_fog = true
	for m: MeshInstance3D in meshes: m.material_override = flat
	var mask: Image = await _grab("")
	for m: MeshInstance3D in meshes: m.material_override = null
	var seen: int = 0
	var total: int = 0
	for y: int in range(4, img.get_height() - 4):
		for x: int in range(4, img.get_width() - 4):
			if not _is_mask(mask.get_pixel(x, y)):
				continue
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				if _is_mask(mask.get_pixel(x + d.x, y + d.y)):
					continue
				var a: Color = img.get_pixel(x - d.x, y - d.y)
				var b: Color = img.get_pixel(x + d.x * 3, y + d.y * 3)
				total += 1
				if maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) >= 6.0 / 255.0:
					seen += 1
	return int(100.0 * seen / maxi(total, 1))


func _is_mask(c: Color) -> bool:
	return c.r > 0.45 and c.b > 0.45 and c.g < minf(c.r, c.b) * 0.6


func _lineup_shots(cam: Camera3D, row: Array[Node3D], key: String) -> void:
	for a: Node in get_tree().get_nodes_in_group(&"enemies") + get_tree().get_nodes_in_group(&"player"):
		(a as Node3D).visible = row.has(a)
	var drivers: Array[HumanoidSkeletonDriver] = []
	for i: int in row.size():
		row[i].global_position = Vector3(i * 1.1 - 4.4, 0.05, 0.0)
		row[i].global_rotation = Vector3.ZERO
		(row[i].get_node("VisualRoot") as Node3D).global_rotation = Vector3.ZERO
		drivers.append(row[i].find_children("*", "HumanoidSkeletonDriver", true, false)[0])
	for state: String in ["sano", "herido"]:
		if state == "herido":
			for d: HumanoidSkeletonDriver in drivers:
				var z: Vector3 = Vector3(0, 0, -0.12)
				d.record_wound_impact(CombatEnums.BodyPart.HEAD, _bone_pos(d, "Head") + z + Vector3(0.03, 0.06, 0), 0.8)
				d.record_wound_impact(CombatEnums.BodyPart.TORSO, _bone_pos(d, "Spine2") + z, 0.8)
				d.set_body_part_wound_ratio(CombatEnums.BodyPart.HEAD, 0.5)
				d.record_knuckle_blood(true, 0.8)
		for g: int in 3:
			var c: Vector3 = Vector3(g * 3.3 - 3.3, 1.0, 0.0)
			cam.fov = 45.0
			cam.look_at_from_position(c + Vector3(0.0, 0.35, -2.9), c)
			await _grab("mod_%s_%s_%d" % [key, state, g])
	cam.fov = 26.0
	for i: int in [1, 3, 4, 8]:
		var h: Vector3 = _bone_pos(drivers[i], "Head") + Vector3(0, 0.05, 0)
		cam.look_at_from_position(h + Vector3(0.35, 0.0, -1.1), h)
		await _grab("mod_%s_cara_%d" % [key, i])
	print("[Chars] modelos ", key)


# --- Luz ---------------------------------------------------------------------

## Tres vistas por escenario (juego, sombras del protagonista y general) y cuatro cifras de la vista de juego:
## velo = brillo que el resplandor añade a las zonas oscuras (0-255), medio = brillo medio,
## negro = % de píxeles sin detalle por oscuros, quemado = % sin detalle por claros.
func _light_shots(cam: Camera3D, game: Transform3D, fov: float, key: String) -> void:
	var hero: Vector3 = (get_tree().get_first_node_in_group(&"player") as Node3D).global_position
	var fwd: Vector3 = (-game.basis.z * Vector3(1, 0, 1)).normalized()
	var side: Vector3 = fwd.cross(Vector3.UP)
	cam.fov = fov
	cam.look_at_from_position(hero - fwd * 1.6 + side * 1.3 + Vector3.UP * 2.3, hero + fwd * 0.9 + Vector3.UP * 0.3)
	await _grab("luz_%s_sombra" % key)
	cam.look_at_from_position(hero + fwd * 1.5 + Vector3.UP * 1.9, hero + fwd * 9.0 + Vector3.UP * 1.3)
	await _grab("luz_%s_general" % key)
	cam.global_transform = game
	var on: Image = await _grab("luz_%s_juego" % key)
	var env: Environment = _find_env()
	var had: bool = env.glow_enabled
	env.glow_enabled = false
	var off: Image = await _grab("")
	env.glow_enabled = had
	on.convert(Image.FORMAT_L8)
	off.convert(Image.FORMAT_L8)
	var a: PackedByteArray = on.get_data()
	var b: PackedByteArray = off.get_data()
	var veil: float = 0.0
	var dark: int = 0
	var sum: int = 0
	var black: int = 0
	var burnt: int = 0
	for i: int in a.size():
		sum += a[i]
		black += int(a[i] <= 3)
		burnt += int(a[i] >= 250)
		if b[i] < 40:
			dark += 1
			veil += a[i] - b[i]
	var n: float = a.size()
	print("[Luz] %s velo=%.1f medio=%.1f negro=%.1f%% quemado=%.2f%%" % [key, veil / maxi(dark, 1), sum / n, 100.0 * black / n, 100.0 * burnt / n])


# --- Agua --------------------------------------------------------------------

## Encuadres fijos: [nombre, posición, punto de mira]
const WATER_VIEWS: Dictionary = {
	"alley": [["neon", Vector3(0.6, 1.5, 7.5), Vector3(-1.6, 0.2, 1.2)], ["charco", Vector3(1.8, 1.2, 9.0), Vector3(0.6, 0.0, 4.5)], ["muro", Vector3(0.0, 1.4, 4.0), Vector3(-4.8, 0.7, 1.0)], ["fondo", Vector3(-1.2, 1.5, 9.5), Vector3(-5.2, 0.5, 5.0)]],
	"docks": [["trato", Vector3(0.0, 1.6, 9.5), Vector3(0.0, 0.2, 2.5)], ["caseta", Vector3(-0.5, 1.6, -18.0), Vector3(-4.6, 0.6, -25.0)], ["casco", Vector3(8.6, 0.6, -43.0), Vector3(5.0, -0.2, -50.0)], ["pilotes", Vector3(9.5, 0.4, -20.0), Vector3(4.0, -1.0, -27.0)]],
}


func _water_shots(cam: Camera3D, game: Transform3D, fov: float, key: String) -> void:
	cam.fov = fov
	cam.global_transform = game
	await _grab("agua_%s_juego" % key)
	for v: Array in WATER_VIEWS.get(key, []):
		cam.look_at_from_position(v[1], v[2])
		await _grab("agua_%s_%s" % [key, v[0]])
