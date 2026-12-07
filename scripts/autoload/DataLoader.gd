extends Node
## Autoload singleton encargado de cargar y cachear datos externos (JSON / Custom Resources).
## Habilita contenido UGC (User-Generated Content) leyendo rutas `res://` y `user://`.

var _moveset_cache: Dictionary = {}
var _stage_cache: Dictionary = {}


func load_moveset(path: String) -> MovesetResource:
	if path.is_empty():
		return _build_emergency_moveset()

	if _moveset_cache.has(path):
		var cached: Variant = _moveset_cache[path]
		if cached is MovesetResource:
			return cached as MovesetResource

	if path.ends_with(".tres") or path.ends_with(".res"):
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is MovesetResource:
			_moveset_cache[path] = loaded
			return loaded as MovesetResource

	var parsed: Dictionary = _read_json_dict(path)
	if parsed.is_empty():
		push_warning("DataLoader: No se pudo cargar moveset en '%s'. Usando fallback." % path)
		return _build_emergency_moveset()

	var moveset: MovesetResource = MovesetResource.from_dict(parsed)
	_moveset_cache[path] = moveset
	return moveset


func load_stage_config(path: String) -> StageWaveResource:
	if path.is_empty():
		return StageWaveResource.new()

	if _stage_cache.has(path):
		var cached: Variant = _stage_cache[path]
		if cached is StageWaveResource:
			return cached as StageWaveResource

	if path.ends_with(".tres") or path.ends_with(".res"):
		var loaded: Resource = ResourceLoader.load(path)
		if loaded is StageWaveResource:
			_stage_cache[path] = loaded
			return loaded as StageWaveResource

	var parsed: Dictionary = _read_json_dict(path)
	if parsed.is_empty():
		push_warning("DataLoader: No se pudo cargar configuración de stage en '%s'." % path)
		return StageWaveResource.new()

	var stage_cfg: StageWaveResource = StageWaveResource.from_dict(parsed)
	_stage_cache[path] = stage_cfg
	return stage_cfg


func clear_cache() -> void:
	_moveset_cache.clear()
	_stage_cache.clear()


func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: Archivo no encontrado -> %s" % path)
		return {}

	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("DataLoader: Error abriendo archivo -> %s" % path)
		return {}

	var text: String = file.get_as_text()
	file.close()

	var json: JSON = JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		push_error("DataLoader: JSON inválido en %s (línea %d): %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}

	if json.data is Dictionary:
		return json.data as Dictionary
	return {}


func _build_emergency_moveset() -> MovesetResource:
	var fallback: MovesetResource = MovesetResource.new()
	fallback.moveset_id = &"emergency_unarmed"
	fallback.display_name = "Emergency Unarmed"
	var jab: AttackData = AttackData.new()
	jab.attack_id = &"fallback_jab"
	jab.display_name = "Quick Jab"
	fallback.light_combo.append(jab)
	return fallback
