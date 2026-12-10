class_name CustomStageStorage
extends RefCounted
## Persistencia y gestión de escenarios creados por el usuario ("Mis Creaciones") en `user://custom_stages/`.
## Funciona de forma idéntica en Escritorio (.exe) y Navegador (WebGL2 / IndexedDB).

const CUSTOM_STAGES_DIR: String = "user://custom_stages"
const PRACTICE_SCENE_PATH: String = "res://scenes/stages/practice_sandbox_stage.tscn"

## Estado de sesión para abrir una creación específica al cargar la escena de práctica/editor.
static var pending_stage_path: String = ""
static var pending_open_editor: bool = false


static func clear_pending() -> void:
	pending_stage_path = ""
	pending_open_editor = false


static func ensure_dir() -> Error:
	var user_dir: DirAccess = DirAccess.open("user://")
	if user_dir != null:
		return user_dir.make_dir_recursive("custom_stages")
	return DirAccess.make_dir_recursive_absolute(CUSTOM_STAGES_DIR)


static func list_creations() -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	ensure_dir()
	var dir: DirAccess = DirAccess.open(CUSTOM_STAGES_DIR)
	if dir == null:
		return results
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".json"):
			var full_path: String = CUSTOM_STAGES_DIR + "/" + fname
			var parsed: Dictionary = load_creation(full_path)
			if not parsed.is_empty():
				var items_v: Variant = parsed.get("items", [])
				var enemies_v: Variant = parsed.get("enemies", [])
				var obj_count: int = (items_v as Array).size() if items_v is Array else 0
				var ene_count: int = (enemies_v as Array).size() if enemies_v is Array else 0
				results.append({
					"stage_id": str(parsed.get("id", fname.get_basename())),
					"title": str(parsed.get("title", "Escenario sin título")),
					"subtitle": str(parsed.get("subtitle", "%d objetos  •  %d enemigos" % [obj_count, ene_count])),
					"description": str(parsed.get("description", "Escenario personalizado creado en el Modo Práctica / Editor.")),
					"difficulty": str(parsed.get("difficulty", "PRÁCTICA")),
					"theme": str(parsed.get("theme", "night_studio")),
					"object_count": obj_count,
					"enemy_count": ene_count,
					"updated_at": int(parsed.get("updated_at", 0)),
					"file_path": full_path,
					"scene_path": PRACTICE_SCENE_PATH,
					"unlocked": true,
					"is_custom_creation": true,
				})
		fname = dir.get_next()
	dir.list_dir_end()

	results.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("updated_at", 0)) > int(b.get("updated_at", 0))
	)
	return results


static func save_creation(data: Dictionary, existing_path: String = "") -> String:
	ensure_dir()
	var title: String = str(data.get("title", "Mi Escenario")).strip_edges()
	if title.is_empty():
		title = "Mi Escenario"

	var target_path: String = existing_path
	var stage_id: String = str(data.get("id", ""))
	if target_path.is_empty() or not target_path.begins_with(CUSTOM_STAGES_DIR):
		var slug: String = _slugify(title)
		var ts: int = int(Time.get_unix_time_from_system())
		stage_id = "custom_%s_%d" % [slug, ts]
		target_path = "%s/%s.json" % [CUSTOM_STAGES_DIR, stage_id]
	elif stage_id.is_empty():
		stage_id = target_path.get_file().get_basename()

	var payload: Dictionary = data.duplicate(true)
	payload["version"] = 1
	payload["id"] = stage_id
	payload["title"] = title
	payload["updated_at"] = int(Time.get_unix_time_from_system())

	var file: FileAccess = FileAccess.open(target_path, FileAccess.WRITE)
	if file == null:
		push_error("CustomStageStorage: No se pudo guardar en %s" % target_path)
		return ""
	file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	return target_path


static func load_creation(file_path: String) -> Dictionary:
	if file_path.is_empty() or not FileAccess.file_exists(file_path):
		return {}
	var file: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if file == null:
		return {}
	var raw: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


static func delete_creation(file_path: String) -> bool:
	if file_path.is_empty() or not file_path.begins_with(CUSTOM_STAGES_DIR):
		return false
	if not FileAccess.file_exists(file_path):
		return false
	return DirAccess.remove_absolute(file_path) == OK


static func _slugify(text: String) -> String:
	var low: String = text.to_lower().strip_edges()
	var out: String = ""
	for i: int in range(low.length()):
		var ch: String = low[i]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif ch == " " or ch == "-" or ch == "_":
			if not out.ends_with("_") and not out.is_empty():
				out += "_"
	if out.is_empty():
		out = "nivel"
	return out.substr(0, mini(28, out.length()))
