class_name StageWaveResource
extends Resource
## Definición Data-Driven de un Stage completo (fases, cámaras, encuentro detonante y oleadas de refuerzos).
## Reutilizable para cualquier escenario futuro o nivel UGC.

@export var stage_id: StringName = &"stage_01_alley"
@export var stage_name: String = "El Callejón"
@export var next_stage_scene: String = ""
@export var start_alert_banner: String = ""
@export var ignition_already_alert: bool = false
@export var stealth_exit_trigger_id: String = ""

@export_group("Camera SpringArm Presets")
@export var exploration_spring_length: float = 3.2
@export var combat_spring_length: float = 5.4
@export var escalation_spring_length: float = 6.2
@export var camera_transition_duration: float = 0.85

@export_group("Combat Director Token Budget")
@export var ignition_max_tokens: int = 2
@export var escalation_max_tokens: int = 3

@export_group("Wave Definitions (Array of Dictionaries)")
## Cada entrada de `ignition_spawns` contiene: {"spawner_id": String, "archetype": String, "stats_path": String}
@export var ignition_spawns: Array[Dictionary] = []
## Cada entrada de `escalation_waves` contiene:
## {"wave_name": String, "trigger_when_alive_lte": int, "delay": float, "spawns": Array[Dictionary]}
@export var escalation_waves: Array[Dictionary] = []


@export_group("Survival (prueba de resistencia sin final)")
## Reglas de `SurvivalStageManager`; vacío en los stages normales.
@export var survival: Dictionary = {}


static func from_dict(data: Dictionary) -> StageWaveResource:
	var cfg: StageWaveResource = StageWaveResource.new()
	cfg.stage_id = StringName(str(data.get("stage_id", "stage_01_alley")))
	cfg.stage_name = str(data.get("stage_name", "Unnamed Stage"))
	cfg.next_stage_scene = str(data.get("next_stage_scene", ""))
	cfg.start_alert_banner = str(data.get("start_alert_banner", ""))
	cfg.ignition_already_alert = bool(data.get("ignition_already_alert", false))
	cfg.stealth_exit_trigger_id = str(data.get("stealth_exit_trigger_id", ""))

	var survival_val: Variant = data.get("survival", {})
	if survival_val is Dictionary:
		cfg.survival = survival_val as Dictionary

	var cam_val: Variant = data.get("camera", {})
	if cam_val is Dictionary:
		var cam: Dictionary = cam_val as Dictionary
		cfg.exploration_spring_length = float(cam.get("exploration_spring_length", 3.2))
		cfg.combat_spring_length = float(cam.get("combat_spring_length", 5.4))
		cfg.escalation_spring_length = float(cam.get("escalation_spring_length", 6.2))
		cfg.camera_transition_duration = float(cam.get("transition_duration", 0.85))

	var director_val: Variant = data.get("combat_director", {})
	if director_val is Dictionary:
		var dir_cfg: Dictionary = director_val as Dictionary
		cfg.ignition_max_tokens = int(dir_cfg.get("ignition_max_tokens", 2))
		cfg.escalation_max_tokens = int(dir_cfg.get("escalation_max_tokens", 3))

	var raw_ignition: Variant = data.get("ignition_spawns", [])
	if raw_ignition is Array:
		for entry: Variant in raw_ignition:
			if entry is Dictionary:
				cfg.ignition_spawns.append(entry as Dictionary)

	var raw_waves: Variant = data.get("escalation_waves", [])
	if raw_waves is Array:
		for entry: Variant in raw_waves:
			if entry is Dictionary:
				cfg.escalation_waves.append(entry as Dictionary)

	return cfg
