class_name MovesetResource
extends Resource
## Contenedor Data-Driven de todo el árbol de combate de un personaje o arma (`env_weapon`).
## Soporta combos base, ataques situacionales por posición física, contraataques por flanco y remates.

@export var moveset_id: StringName = &"unarmed_default"
@export var display_name: String = "Unarmed Street Brawler"
@export var is_weapon_moveset: bool = false
@export var combo_reset_time: float = 1.05

@export var light_combo: Array[AttackData] = []
@export var heavy_combo: Array[AttackData] = []
## Claves String ("SLIP_LEFT", "SLIP_RIGHT", "DUCK", "STEP_BACK", "PARRY") -> AttackData
@export var counter_attacks: Dictionary = {}
## Claves String ("CROUCHED_LIGHT", "CROUCHED_HEAVY", "INFIGHTING_LIGHT", "INFIGHTING_HEAVY",
## "OUTSIDE_LIGHT", "OUTSIDE_HEAVY", "RETREATING_LIGHT", "FLANK_LEFT_LIGHT", "FLANK_RIGHT_LIGHT",
## "WALL_PUSH_HEAVY", "GUARD_BREAK_BODY", "WALL_LEFT_BLOCKED_LIGHT", "WALL_RIGHT_BLOCKED_LIGHT") -> AttackData
@export var situational_attacks: Dictionary = {}
@export var takedown_attack: AttackData = null


func get_light_attack(step_index: int) -> AttackData:
	if light_combo.is_empty():
		return _create_fallback_attack(CombatEnums.AttackType.LIGHT)
	return light_combo[posmod(step_index, light_combo.size())]


func get_heavy_attack(step_index: int) -> AttackData:
	if heavy_combo.is_empty():
		return _create_fallback_attack(CombatEnums.AttackType.HEAVY)
	return heavy_combo[posmod(step_index, heavy_combo.size())]


func get_situational_attack(situation_key: String) -> AttackData:
	var key: String = situation_key.to_upper()
	if situational_attacks.has(key):
		var candidate: Variant = situational_attacks[key]
		if candidate is AttackData:
			return candidate as AttackData
	return null


func get_counter_attack(maneuver: CombatEnums.DodgeManeuver) -> AttackData:
	var key: String = CombatEnums.dodge_maneuver_to_string(maneuver)
	if counter_attacks.has(key):
		var candidate: Variant = counter_attacks[key]
		if candidate is AttackData:
			return candidate as AttackData
	if counter_attacks.has("DEFAULT"):
		var fallback: Variant = counter_attacks["DEFAULT"]
		if fallback is AttackData:
			return fallback as AttackData
	return get_light_attack(0)


func get_takedown_attack() -> AttackData:
	if takedown_attack != null:
		return takedown_attack
	var td: AttackData = _create_fallback_attack(CombatEnums.AttackType.TAKEDOWN)
	td.hp_damage = 999.0
	td.structure_damage = 100.0
	td.animation_state = &"takedown_finisher"
	return td


static func from_dict(data: Dictionary) -> MovesetResource:
	var moveset: MovesetResource = MovesetResource.new()
	moveset.moveset_id = StringName(str(data.get("moveset_id", "custom_moveset")))
	moveset.display_name = str(data.get("display_name", "Custom Moveset"))
	moveset.is_weapon_moveset = bool(data.get("is_weapon_moveset", false))
	moveset.combo_reset_time = float(data.get("combo_reset_time", 1.05))

	var raw_lights: Variant = data.get("light_combo", [])
	if raw_lights is Array:
		for item: Variant in raw_lights:
			if item is Dictionary:
				moveset.light_combo.append(AttackData.from_dict(item as Dictionary))

	var raw_heavies: Variant = data.get("heavy_combo", [])
	if raw_heavies is Array:
		for item: Variant in raw_heavies:
			if item is Dictionary:
				moveset.heavy_combo.append(AttackData.from_dict(item as Dictionary))

	var raw_counters: Variant = data.get("counter_attacks", {})
	if raw_counters is Dictionary:
		var counters_dict: Dictionary = raw_counters as Dictionary
		for key: Variant in counters_dict.keys():
			var val: Variant = counters_dict[key]
			if val is Dictionary:
				moveset.counter_attacks[str(key).to_upper()] = AttackData.from_dict(val as Dictionary)

	var raw_situational: Variant = data.get("situational_attacks", {})
	if raw_situational is Dictionary:
		var sit_dict: Dictionary = raw_situational as Dictionary
		for key: Variant in sit_dict.keys():
			var val: Variant = sit_dict[key]
			if val is Dictionary:
				moveset.situational_attacks[str(key).to_upper()] = AttackData.from_dict(val as Dictionary)

	var raw_takedown: Variant = data.get("takedown_attack", null)
	if raw_takedown is Dictionary:
		moveset.takedown_attack = AttackData.from_dict(raw_takedown as Dictionary)

	return moveset


func _create_fallback_attack(attack_type: CombatEnums.AttackType) -> AttackData:
	var atk: AttackData = AttackData.new()
	atk.attack_type = attack_type
	if attack_type == CombatEnums.AttackType.HEAVY:
		atk.display_name = "Heavy Strike"
		atk.hp_damage = 20.0
		atk.structure_damage = 32.0
		atk.guard_break = true
		atk.knockback_force = 7.5
		atk.cancellable_to_defense = false
		atk.startup_time = 0.28
		atk.recovery_time = 0.34
	return atk
