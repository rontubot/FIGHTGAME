class_name AdaptiveDodgeComponent
extends Node
## Pilar B (Simulador):
## 1) Modo Plantado de Cabeza y Cintura (`[ ESPACIO ]` mantenido + `WASD`):
##    Planta ambos pies firmes en el suelo y permite inclinar cintura/cabeza en 360° en tiempo real
##    (A: Slip Izq, D: Slip Der, W: Duck/Bob&Weave abajo, S: Pull-Back atrás, diagonales: Rolling).
##    Evadir físicamente un puño abre ventana de contraataque natural desde esa misma inclinación.
## 2) Prompt `[ E ]` de Llave / Contraataque situacional (con coste de estamina y timing real).

signal defense_prompt_shown(attacker: Node3D, plan: Dictionary, duration: float)
signal defense_prompt_cleared()
signal planted_stance_changed(active: bool, lean_vec: Vector2)
signal planted_evade_succeeded(maneuver: CombatEnums.DodgeManeuver, attacker: Node3D)
signal dodge_started(maneuver: CombatEnums.DodgeManeuver, is_perfect_evade: bool, threat_attacker: Node3D)
signal dodge_failed(maneuver: CombatEnums.DodgeManeuver, fail_reason: String)
signal dodge_finished(maneuver: CombatEnums.DodgeManeuver)
signal stance_changed(new_stance: CombatEnums.Stance)
signal counter_window_opened(maneuver: CombatEnums.DodgeManeuver, target_attacker: Node3D, duration: float)
signal counter_window_closed()

@export_group("Sensor References (4 RayCast3D)")
@export var ray_left_path: NodePath
@export var ray_right_path: NodePath
@export var ray_back_path: NodePath
@export var ray_down_path: NodePath

@export_group("3D Art Integration Hooks")
@export var animation_tree_path: NodePath
@export var physical_bone_simulator_path: NodePath

@export_group("Planted Slip Tuning")
@export var lean_response_speed: float = 14.0
@export var duck_hold_duration: float = 0.55
@export var planted_counter_window: float = 0.80

var owner_body: CharacterBody3D = null
var visual_root: Node3D = null
var situational_detector: SituationalCombatDetector = null
var floating_prompt: FloatingDefensePrompt3D = null

var ray_left: RayCast3D = null
var ray_right: RayCast3D = null
var ray_back: RayCast3D = null
var ray_down: RayCast3D = null

var animation_tree: AnimationTree = null
var physical_bone_simulator: Node = null

var current_stance: CombatEnums.Stance = CombatEnums.Stance.STANDING
var active_maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.NONE
var is_dodging: bool = false
var is_evade_iframe_active: bool = false

## Estado del Modo Plantado (ESPACIO mantenido + WASD)
var is_planted_stance: bool = false
## x: -1 (Slip Izq) .. +1 (Slip Der) | y: -1 (Duck/Abajo con W) .. +1 (Pull-Back/Atrás con S)
var planted_lean: Vector2 = Vector2.ZERO

## Ventana de contraataque tras esquive real en Modo Plantado o tras bloquear un golpe suave de Jefe
var counter_ready: bool = false
var counter_maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.NONE
var counter_target: Node3D = null
var _block_counter_target: Node3D = null
var _block_counter_attack: AttackData = null
var _block_counter_timer: float = 0.0

var _duck_stance_timer: float = 0.0
var _counter_timer: float = 0.0
var _projectile_evade_timer: float = 0.0
var _feint_cycle_idx: int = 0
var _incoming_threats: Array[Dictionary] = []


func setup(body: CharacterBody3D, visual: Node3D) -> void:
	owner_body = body
	visual_root = visual
	_resolve_sensors()
	_resolve_art_hooks()


func bind_situational_detector(detector: SituationalCombatDetector) -> void:
	situational_detector = detector


func bind_floating_prompt(prompt: FloatingDefensePrompt3D) -> void:
	floating_prompt = prompt
	if floating_prompt != null and owner_body != null:
		floating_prompt.bind_owner(owner_body)


func _physics_process(delta: float) -> void:
	var had_threats: bool = not _incoming_threats.is_empty()
	var prev_attacker: Node3D = _get_most_urgent_threat().get("attacker", null) as Node3D if had_threats else null
	_prune_expired_threats()
	if had_threats and _incoming_threats.is_empty():
		if floating_prompt != null and not floating_prompt.is_showing_result_flash():
			floating_prompt.hide_prompt()
		defense_prompt_cleared.emit()
	elif not _incoming_threats.is_empty():
		var cur_threat: Dictionary = _get_most_urgent_threat()
		var cur_anchor: Node3D = cur_threat.get("projectile", cur_threat.get("attacker", null)) as Node3D
		if cur_anchor != prev_attacker and floating_prompt != null and cur_anchor != null:
			var rem_sec: float = maxf(0.10, float(int(cur_threat.get("expires_at", 0)) - Time.get_ticks_msec()) / 1000.0)
			floating_prompt.show_counter_opportunity(cur_anchor, cur_threat.get("plan", {}) as Dictionary, rem_sec)

	if _projectile_evade_timer > 0.0:
		_projectile_evade_timer -= delta
		if _projectile_evade_timer <= 0.0:
			var finished_m: CombatEnums.DodgeManeuver = active_maneuver
			is_dodging = false
			is_evade_iframe_active = false
			active_maneuver = CombatEnums.DodgeManeuver.NONE
			dodge_finished.emit(finished_m)

	if _counter_timer > 0.0:
		_counter_timer -= delta
		if _counter_timer <= 0.0:
			clear_counter_window()

	if _block_counter_timer > 0.0:
		_block_counter_timer -= delta
		if _block_counter_timer <= 0.0:
			_block_counter_target = null
			_block_counter_attack = null

	if not is_planted_stance:
		planted_lean = planted_lean.lerp(Vector2.ZERO, clampf(12.0 * delta, 0.0, 1.0))
		if current_stance == CombatEnums.Stance.CROUCHED:
			_duck_stance_timer -= delta
			if _duck_stance_timer <= 0.0:
				set_stance(CombatEnums.Stance.STANDING)


## Actualiza cada frame el Modo Plantado (`[ ESPACIO ]` mantenido + `WASD` para Slip/Duck/Pull-Back).
## Devuelve true si el personaje está inclinando activamente el torso (para coste mínimo de estamina).
func update_planted_stance(active: bool, raw_wasd: Vector2, delta: float) -> bool:
	var was_planted: bool = is_planted_stance
	is_planted_stance = active

	if not is_planted_stance:
		if was_planted:
			planted_lean = Vector2.ZERO
			active_maneuver = CombatEnums.DodgeManeuver.NONE
			set_stance(CombatEnums.Stance.STANDING)
			planted_stance_changed.emit(false, Vector2.ZERO)
		return false

	# Respetar físicamente las paredes cercanas (no atravesar muros con la cabeza)
	var clearance: Dictionary = sample_spatial_sensors()
	var target_lean: Vector2 = raw_wasd
	if target_lean.x < 0.0 and not bool(clearance["left_clear"]):
		target_lean.x = maxf(target_lean.x, -0.22)
	if target_lean.x > 0.0 and not bool(clearance["right_clear"]):
		target_lean.x = minf(target_lean.x, 0.22)
	if target_lean.y > 0.0 and not bool(clearance["back_clear"]):
		target_lean.y = minf(target_lean.y, 0.20)
	if target_lean.length() > 1.0:
		target_lean = target_lean.normalized()

	planted_lean = planted_lean.lerp(target_lean, clampf(lean_response_speed * delta, 0.0, 1.0))

	# Determinar maniobra física dominante actual y postura
	if planted_lean.y < -0.42:
		active_maneuver = CombatEnums.DodgeManeuver.DUCK
		set_stance(CombatEnums.Stance.CROUCHED)
	elif planted_lean.y > 0.42:
		active_maneuver = CombatEnums.DodgeManeuver.STEP_BACK
		set_stance(CombatEnums.Stance.STANDING)
	elif planted_lean.x < -0.38:
		active_maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
		set_stance(CombatEnums.Stance.STANDING)
	elif planted_lean.x > 0.38:
		active_maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
		set_stance(CombatEnums.Stance.STANDING)
	else:
		active_maneuver = CombatEnums.DodgeManeuver.NONE
		set_stance(CombatEnums.Stance.STANDING)

	planted_stance_changed.emit(true, planted_lean)
	return planted_lean.length() > 0.30


func register_incoming_attack(attacker: Node3D, attack_data: AttackData, custom_window: float = -1.0) -> void:
	if attacker == null or attack_data == null:
		return

	# Reemplazar cualquier amenaza previa del mismo atacante para evitar duplicados viejos
	clear_incoming_threat_from(attacker)

	var window_sec: float = custom_window if custom_window > 0.0 else maxf(0.32, attack_data.impact_window)
	var now_ms: int = Time.get_ticks_msec()
	var window_ms: int = int(window_sec * 1000.0)

	var plan: Dictionary = _compute_counter_plan(attacker, attack_data)
	# - Ataque de Jefe en buen estado / incontraatacable -> rojo [ESPACIO] (SOLO esquivar)
	# - Ataque suave de Jefe con poco equilibrio -> dorado-cian [Q / E] (se puede bloquear para contraatacar o atrapar)
	# - Jugador sin equilibrio -> ámbar [ESPACIO] (esquive crítico)
	var owner_combat: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent if owner_body != null else null
	if attack_data.uncounterable:
		plan["uncounterable"] = true
		plan["is_critical_recovery"] = true
		plan["prompt_key"] = "ESPACIO"
		plan["accent_color"] = Color(1.0, 0.22, 0.20, 1.0)
	elif owner_combat != null and owner_combat.is_in_critical_balance():
		plan["is_critical_recovery"] = true
		plan["prompt_key"] = "ESPACIO"
		plan["accent_color"] = Color(1.0, 0.80, 0.24, 1.0)
	elif bool(attack_data.get_meta(&"boss_soft_low_balance_attack", false)):
		plan["prompt_key"] = "Q / E"
		plan["accent_color"] = Color(1.0, 0.84, 0.28, 1.0)
	_incoming_threats.append({
		"attacker": attacker,
		"attack_data": attack_data,
		"plan": plan,
		"expires_at": now_ms + window_ms,
	})

	if floating_prompt != null:
		floating_prompt.show_counter_opportunity(attacker, plan, window_sec)
	defense_prompt_shown.emit(attacker, plan, window_sec)


## Cancela inmediatamente la oportunidad de contraataque de un atacante concreto
## (cuando su golpe ya conectó, fue bloqueado, esquivado o interrumpido).
func clear_incoming_threat_from(attacker: Node3D) -> void:
	if _incoming_threats.is_empty():
		return
	var kept: Array[Dictionary] = []
	var removed_any: bool = false
	for item: Dictionary in _incoming_threats:
		var att_var: Variant = item.get("attacker", null)
		if att_var == attacker or not is_instance_valid(att_var):
			removed_any = true
		else:
			kept.append(item)
	if not removed_any:
		return
	_incoming_threats = kept
	if _incoming_threats.is_empty():
		if floating_prompt != null and not floating_prompt.is_showing_result_flash():
			floating_prompt.hide_prompt()
		defense_prompt_cleared.emit()
	elif floating_prompt != null:
		var next_t: Dictionary = _get_most_urgent_threat()
		var next_att: Node3D = next_t.get("attacker", null) as Node3D
		if next_att != null:
			var rem_sec: float = maxf(0.10, float(int(next_t.get("expires_at", 0)) - Time.get_ticks_msec()) / 1000.0)
			floating_prompt.show_counter_opportunity(next_att, next_t.get("plan", {}) as Dictionary, rem_sec)


func clear_all_incoming_threats() -> void:
	if _incoming_threats.is_empty():
		return
	_incoming_threats.clear()
	if floating_prompt != null and not floating_prompt.is_showing_result_flash():
		floating_prompt.hide_prompt()
	defense_prompt_cleared.emit()


## Registra un objeto o arma volando hacia este luchador para habilitar su esquive en el aire con `[E]`.
func register_incoming_projectile(
	projectile: ThrowableProp,
	thrower: Node3D,
	attack_data: AttackData,
	window_sec: float
) -> void:
	if projectile == null or not is_instance_valid(projectile) or attack_data == null:
		return
	clear_incoming_projectile(projectile)

	var now_ms: int = Time.get_ticks_msec()
	var dur: float = clampf(window_sec, 0.30, 1.40)
	var owner_combat: CombatComponent = owner_body.get_node_or_null("Components/CombatComponent") as CombatComponent if owner_body != null else null
	var crit_mode: bool = owner_combat != null and owner_combat.is_in_critical_balance()
	var plan: Dictionary = {
		"style": CombatEnums.CounterStyle.SLIP_RIGHT_PULL_CROSS,
		"prompt_key": "ESPACIO" if crit_mode else "E",
		"is_projectile_evade": true,
		"is_critical_recovery": crit_mode,
		"accent_color": Color(1.0, 0.80, 0.24, 1.0) if crit_mode else Color(0.30, 0.96, 0.74, 1.0),
	}
	_incoming_threats.append({
		"is_projectile": true,
		"projectile": projectile,
		"attacker": thrower,
		"attack_data": attack_data,
		"plan": plan,
		"expires_at": now_ms + int(dur * 1000.0),
	})

	if floating_prompt != null:
		floating_prompt.show_counter_opportunity(projectile, plan, dur)
	defense_prompt_shown.emit(projectile, plan, dur)


func clear_incoming_projectile(projectile: Node3D) -> void:
	if _incoming_threats.is_empty():
		return
	var kept: Array[Dictionary] = []
	var removed_any: bool = false
	for item: Dictionary in _incoming_threats:
		if bool(item.get("is_projectile", false)) and item.get("projectile", null) == projectile:
			removed_any = true
		else:
			kept.append(item)
	if not removed_any:
		return
	_incoming_threats = kept
	if _incoming_threats.is_empty():
		if floating_prompt != null and not floating_prompt.is_showing_result_flash():
			floating_prompt.hide_prompt()
		defense_prompt_cleared.emit()


## Si la amenaza entrante más urgente es un objeto volando en el aire, lo esquiva al pulsar `[E]`
## (marca el proyectil como evadido para que pase de largo sin daño y dispara animación de esquive).
func try_evade_incoming_projectile() -> Dictionary:
	_prune_expired_threats()
	var threat: Dictionary = _get_most_urgent_threat()
	if threat.is_empty() or not bool(threat.get("is_projectile", false)):
		return {}

	var proj: ThrowableProp = threat.get("projectile", null) as ThrowableProp
	_incoming_threats.erase(threat)
	if proj == null or not is_instance_valid(proj) or not proj.is_thrown:
		return {}

	# Marcar proyectil como evadido: al llegar al personaje pasará de largo sin daño ni empuje
	proj.mark_evaded_by(owner_body)

	var clearance: Dictionary = sample_spatial_sensors()
	var maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.DUCK
	if bool(clearance.get("right_clear", true)):
		maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
	elif bool(clearance.get("left_clear", true)):
		maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT

	is_dodging = true
	active_maneuver = maneuver
	_projectile_evade_timer = 0.36
	if maneuver == CombatEnums.DodgeManeuver.DUCK:
		set_stance(CombatEnums.Stance.CROUCHED)
		_duck_stance_timer = 0.38

	dodge_started.emit(maneuver, true, proj)
	planted_evade_succeeded.emit(maneuver, proj)
	if floating_prompt != null:
		floating_prompt.show_executed_flash(proj, "", Color(0.32, 0.98, 0.68, 1.0), 0.36)

	return {
		"evaded": true,
		"projectile": proj,
		"maneuver": maneuver,
	}


func has_active_incoming_threat() -> bool:
	_prune_expired_threats()
	return not _incoming_threats.is_empty()


func is_most_urgent_threat_uncounterable() -> bool:
	_prune_expired_threats()
	var threat: Dictionary = _get_most_urgent_threat()
	if threat.is_empty() or bool(threat.get("is_projectile", false)):
		return false
	var atk: AttackData = threat.get("attack_data", null) as AttackData
	return atk != null and atk.uncounterable


## Abre ventana directa de contraataque tras bloquear [Q] un golpe suave de un Jefe con poco equilibrio.
func open_block_counter_window(attacker: Node3D, attack_data: AttackData, duration: float = 0.95) -> void:
	if attacker == null or not is_instance_valid(attacker):
		return
	var dur: float = clampf(duration, 0.35, 1.25)
	_block_counter_target = attacker
	_block_counter_attack = attack_data
	_block_counter_timer = dur
	counter_ready = true
	counter_maneuver = CombatEnums.DodgeManeuver.PARRY
	counter_target = attacker
	_counter_timer = dur
	var plan: Dictionary = _compute_counter_plan(attacker, attack_data) if attack_data != null else {}
	plan["prompt_key"] = "E"
	plan["accent_color"] = Color(1.0, 0.86, 0.26, 1.0)
	if floating_prompt != null:
		floating_prompt.show_counter_opportunity(attacker, plan, dur)
	counter_window_opened.emit(CombatEnums.DodgeManeuver.PARRY, attacker, dur)


func consume_block_counter_opportunity() -> Dictionary:
	if _block_counter_timer <= 0.0 or _block_counter_target == null or not is_instance_valid(_block_counter_target):
		_block_counter_target = null
		_block_counter_attack = null
		_block_counter_timer = 0.0
		return {}
	var att: Node3D = _block_counter_target
	var atk: AttackData = _block_counter_attack
	_block_counter_target = null
	_block_counter_attack = null
	_block_counter_timer = 0.0
	clear_counter_window()
	var fresh_plan: Dictionary = _compute_counter_plan(att, atk) if atk != null else {}
	if floating_prompt != null:
		floating_prompt.show_executed_flash(att, "", Color(1.0, 0.84, 0.24, 1.0), 0.48)
	return {
		"attacker": att,
		"attack_data": atk,
		"plan": fresh_plan,
	}


func consume_arkham_counter_opportunity() -> Dictionary:
	_prune_expired_threats()
	var threat: Dictionary = _get_most_urgent_threat()
	if threat.is_empty():
		return {}

	var attacker: Node3D = threat.get("attacker", null) as Node3D
	var atk: AttackData = threat.get("attack_data", null) as AttackData
	_incoming_threats.erase(threat)

	if attacker == null or not is_instance_valid(attacker) or atk == null:
		return {}

	var fresh_plan: Dictionary = _compute_counter_plan(attacker, atk)
	if floating_prompt != null:
		floating_prompt.show_executed_flash(
			attacker,
			str(fresh_plan.get("title", "LLAVE")),
			fresh_plan.get("accent_color", Color(0.25, 0.9, 1.0, 1.0)) as Color,
			0.58
		)

	return {
		"attacker": attacker,
		"attack_data": atk,
		"plan": fresh_plan,
	}


func show_counter_feedback_failure(reason: String) -> void:
	if floating_prompt != null:
		floating_prompt.show_failure_flash(reason, 0.55)
	dodge_failed.emit(CombatEnums.DodgeManeuver.PARRY, reason)


## Esquive inteligente / Finta al tocar `[ESPACIO]` una vez (sin avisos ni texto en pantalla):
## - Sin ataque entrante: ejecuta una pequeña finta natural de boxeo al aire.
## - Con ataque entrante o proyectil: elige automáticamente el punto más cómodo y seguro según tu postura
##   (avanzando/golpeando vs parado cuadrado), la dirección del golpe (Jab, Cross, Hook, Cuerpo) y las paredes cercanas.
func perform_smart_tap_dodge(wasd_input: Vector2, is_mid_attack: bool, is_advancing: bool, is_critical_recovery: bool = false) -> Dictionary:
	_prune_expired_threats()
	var clearance: Dictionary = sample_spatial_sensors()
	var left_clear: bool = bool(clearance.get("left_clear", true))
	var right_clear: bool = bool(clearance.get("right_clear", true))
	var back_clear: bool = bool(clearance.get("back_clear", true))

	var threat: Dictionary = _get_most_urgent_threat()
	var maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
	var duration: float = 0.25
	var had_threat: bool = false
	var was_projectile: bool = false
	var threat_actor: Node3D = null

	if not threat.is_empty():
		had_threat = true
		duration = 0.42 if is_critical_recovery else 0.36
		if bool(threat.get("is_projectile", false)):
			was_projectile = true
			var proj: ThrowableProp = threat.get("projectile", null) as ThrowableProp
			_incoming_threats.erase(threat)
			if proj != null and is_instance_valid(proj):
				proj.mark_evaded_by(owner_body)
				threat_actor = proj
			if right_clear and (wasd_input.x >= 0.0 or not left_clear):
				maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
			elif left_clear:
				maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
			else:
				maneuver = CombatEnums.DodgeManeuver.DUCK
			if _incoming_threats.is_empty() and floating_prompt != null:
				floating_prompt.hide_prompt()
		else:
			var atk: AttackData = threat.get("attack_data", null) as AttackData
			threat_actor = threat.get("attacker", null) as Node3D
			maneuver = _choose_best_evade_for_attack(atk, is_mid_attack, is_advancing, left_clear, right_clear, back_clear, wasd_input)
			# Ventana silenciosa de contraataque tras esquivar limpiamente
			counter_ready = true
			counter_maneuver = maneuver
			counter_target = threat_actor
			_counter_timer = planted_counter_window
			if is_critical_recovery and floating_prompt != null and threat_actor != null:
				floating_prompt.show_executed_flash(threat_actor, "", Color(1.0, 0.84, 0.28, 1.0), 0.34)
	else:
		# Pequeña finta natural esquivando a la nada cuando nadie está atacando
		if wasd_input.length() > 0.35:
			if wasd_input.y < -0.45:
				maneuver = CombatEnums.DodgeManeuver.DUCK
			elif wasd_input.y > 0.45 and back_clear:
				maneuver = CombatEnums.DodgeManeuver.STEP_BACK
			elif wasd_input.x < -0.35 and left_clear:
				maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
			elif wasd_input.x > 0.35 and right_clear:
				maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
			else:
				maneuver = CombatEnums.DodgeManeuver.DUCK
		else:
			var cycle: Array[CombatEnums.DodgeManeuver] = [
				CombatEnums.DodgeManeuver.SLIP_RIGHT,
				CombatEnums.DodgeManeuver.SLIP_LEFT,
				CombatEnums.DodgeManeuver.DUCK,
			]
			maneuver = cycle[_feint_cycle_idx % cycle.size()]
			_feint_cycle_idx += 1
			if maneuver == CombatEnums.DodgeManeuver.SLIP_RIGHT and not right_clear:
				maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT if left_clear else CombatEnums.DodgeManeuver.DUCK
			elif maneuver == CombatEnums.DodgeManeuver.SLIP_LEFT and not left_clear:
				maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT if right_clear else CombatEnums.DodgeManeuver.DUCK

	is_dodging = true
	is_evade_iframe_active = true
	active_maneuver = maneuver
	_projectile_evade_timer = duration
	if maneuver == CombatEnums.DodgeManeuver.DUCK:
		set_stance(CombatEnums.Stance.CROUCHED)
		_duck_stance_timer = duration + 0.04
	else:
		set_stance(CombatEnums.Stance.STANDING)

	dodge_started.emit(maneuver, had_threat, threat_actor)
	return {
		"maneuver": maneuver,
		"duration": duration,
		"had_threat": had_threat,
		"was_projectile": was_projectile,
		"threat_actor": threat_actor,
	}


## Paso explosivo / Dodge-Step 360° en posición de combate al pulsar `[Shift]` una sola vez:
## Mantiene la guardia alta y la vista clavada en el objetivo mientras desplaza el cuerpo en cualquier dirección.
func perform_combat_step_dash(local_dir_2d: Vector2, duration: float = 0.24, is_critical_recovery: bool = false) -> Dictionary:
	_prune_expired_threats()
	var threat: Dictionary = _get_most_urgent_threat()
	var had_threat: bool = false
	var was_projectile: bool = false
	var threat_actor: Node3D = null

	# Mapear la dirección local 2D (x: -1 izq..+1 der, y: +1 adelante..-1 atrás) a la maniobra más afín
	var maneuver: CombatEnums.DodgeManeuver = CombatEnums.DodgeManeuver.STEP_BACK
	if absf(local_dir_2d.x) >= absf(local_dir_2d.y):
		maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT if local_dir_2d.x < 0.0 else CombatEnums.DodgeManeuver.SLIP_RIGHT
	elif local_dir_2d.y < 0.0:
		maneuver = CombatEnums.DodgeManeuver.STEP_BACK
	else:
		maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT if local_dir_2d.x >= 0.0 else CombatEnums.DodgeManeuver.SLIP_LEFT

	var eff_dur: float = maxf(0.20, duration)
	if not threat.is_empty():
		had_threat = true
		if is_critical_recovery:
			eff_dur = maxf(eff_dur, 0.30)
		if bool(threat.get("is_projectile", false)):
			was_projectile = true
			var proj: ThrowableProp = threat.get("projectile", null) as ThrowableProp
			_incoming_threats.erase(threat)
			if proj != null and is_instance_valid(proj):
				proj.mark_evaded_by(owner_body)
				threat_actor = proj
			if _incoming_threats.is_empty() and floating_prompt != null:
				floating_prompt.hide_prompt()
		else:
			threat_actor = threat.get("attacker", null) as Node3D
			counter_ready = true
			counter_maneuver = maneuver
			counter_target = threat_actor
			_counter_timer = planted_counter_window
			if is_critical_recovery and floating_prompt != null and threat_actor != null:
				floating_prompt.show_executed_flash(threat_actor, "", Color(1.0, 0.84, 0.28, 1.0), 0.34)

	is_dodging = true
	is_evade_iframe_active = true
	active_maneuver = maneuver
	_projectile_evade_timer = eff_dur
	set_stance(CombatEnums.Stance.STANDING)
	dodge_started.emit(maneuver, had_threat, threat_actor)
	return {
		"maneuver": maneuver,
		"duration": eff_dur,
		"had_threat": had_threat,
		"was_projectile": was_projectile,
		"threat_actor": threat_actor,
	}


func _choose_best_evade_for_attack(
	atk: AttackData,
	is_mid_attack: bool,
	is_advancing: bool,
	left_clear: bool,
	right_clear: bool,
	back_clear: bool,
	wasd_input: Vector2
) -> CombatEnums.DodgeManeuver:
	if atk == null:
		return CombatEnums.DodgeManeuver.SLIP_RIGHT if right_clear else CombatEnums.DodgeManeuver.DUCK

	var anim_s: String = String(atk.animation_state).to_lower()
	var is_jab: bool = anim_s.contains("jab")
	var is_cross: bool = anim_s.contains("cross") or anim_s.contains("overhand")
	var is_hook: bool = anim_s.contains("hook") and not anim_s.contains("body")
	var is_body_or_upper: bool = atk.attack_height == CombatEnums.AttackHeight.MID or anim_s.contains("uppercut") or anim_s.contains("body")

	# 1. Si estás lanzando un golpe o inclinado hacia delante y viene un Jab/recto -> slip lateral limpio al lado cómodo
	if (is_mid_attack or is_advancing) and (is_jab or atk.attack_height == CombatEnums.AttackHeight.HIGH):
		if wasd_input.x < -0.35 and left_clear:
			return CombatEnums.DodgeManeuver.SLIP_LEFT
		if wasd_input.x > 0.35 and right_clear:
			return CombatEnums.DodgeManeuver.SLIP_RIGHT
		if atk.attack_direction == CombatEnums.AttackDirection.LEFT and right_clear:
			return CombatEnums.DodgeManeuver.SLIP_RIGHT
		if atk.attack_direction == CombatEnums.AttackDirection.RIGHT and left_clear:
			return CombatEnums.DodgeManeuver.SLIP_LEFT
		if right_clear:
			return CombatEnums.DodgeManeuver.SLIP_RIGHT
		if left_clear:
			return CombatEnums.DodgeManeuver.SLIP_LEFT
		return CombatEnums.DodgeManeuver.DUCK

	# 2. Si estás parado cuadrado y te lanzan un Cross / Overhand -> echarte hacia atrás (Pull-Back) o agacharte (Duck)
	if is_cross:
		if wasd_input.y < -0.45:
			return CombatEnums.DodgeManeuver.DUCK
		if back_clear and randf() < 0.62:
			return CombatEnums.DodgeManeuver.STEP_BACK
		return CombatEnums.DodgeManeuver.DUCK

	# 3. Hook alto circular -> pasar por debajo (Duck) o retroceder
	if is_hook:
		if back_clear and randf() < 0.30:
			return CombatEnums.DodgeManeuver.STEP_BACK
		return CombatEnums.DodgeManeuver.DUCK

	# 4. Golpe al cuerpo o uppercut -> sacar el torso atrás o salir por un flanco libre
	if is_body_or_upper:
		if back_clear:
			return CombatEnums.DodgeManeuver.STEP_BACK
		if right_clear:
			return CombatEnums.DodgeManeuver.SLIP_RIGHT
		if left_clear:
			return CombatEnums.DodgeManeuver.SLIP_LEFT
		return CombatEnums.DodgeManeuver.DUCK

	# 5. Resto de golpes altos (jabs en postura cuadrada) -> slip natural al flanco contrario o pull-back
	if atk.attack_direction == CombatEnums.AttackDirection.LEFT and right_clear:
		return CombatEnums.DodgeManeuver.SLIP_RIGHT
	if atk.attack_direction == CombatEnums.AttackDirection.RIGHT and left_clear:
		return CombatEnums.DodgeManeuver.SLIP_LEFT
	if back_clear:
		return CombatEnums.DodgeManeuver.STEP_BACK
	return CombatEnums.DodgeManeuver.DUCK


## Permite a los NPCs ejecutar el mismo esquive físico (Slip/Duck/Step-Back) que el jugador.
func trigger_ai_evade(maneuver: CombatEnums.DodgeManeuver, duration: float, attacker: Node3D) -> void:
	is_dodging = true
	is_evade_iframe_active = true
	active_maneuver = maneuver
	_projectile_evade_timer = clampf(duration, 0.22, 0.45)
	if maneuver == CombatEnums.DodgeManeuver.DUCK:
		set_stance(CombatEnums.Stance.CROUCHED)
		_duck_stance_timer = _projectile_evade_timer + 0.04
	dodge_started.emit(maneuver, true, attacker)


func request_dodge(_input_dir_world: Vector3) -> CombatEnums.DodgeManeuver:
	return CombatEnums.DodgeManeuver.NONE


func request_duck() -> CombatEnums.DodgeManeuver:
	set_stance(CombatEnums.Stance.CROUCHED)
	_duck_stance_timer = duck_hold_duration
	active_maneuver = CombatEnums.DodgeManeuver.DUCK
	dodge_started.emit(CombatEnums.DodgeManeuver.DUCK, false, null)
	return CombatEnums.DodgeManeuver.DUCK


func sample_spatial_sensors() -> Dictionary:
	if situational_detector != null:
		return situational_detector.sample_clearance()
	_force_update_rays()
	return {
		"left_clear": ray_left == null or not ray_left.is_colliding(),
		"right_clear": ray_right == null or not ray_right.is_colliding(),
		"back_clear": ray_back == null or not ray_back.is_colliding(),
		"ground_below": ray_down == null or ray_down.is_colliding(),
	}


## Evalúa físicamente si el Modo Plantado (cabeza/cintura inclinada) evade el golpe entrante.
func can_evade_attack(attack_data: AttackData, attacker: Node3D = null) -> bool:
	if attack_data == null:
		return false

	var evaded: bool = false
	var used_maneuver: CombatEnums.DodgeManeuver = active_maneuver

	var is_raw_ko_evade: bool = bool(attack_data.get_meta(&"stationary_ko_strike", false))
	var lean_min: float = 0.28 if is_raw_ko_evade else 0.36
	var lean_edge_bonus: float = 0.08 if is_raw_ko_evade else 0.0

	if is_evade_iframe_active and attack_data.attack_type != CombatEnums.AttackType.COUNTER and attack_data.attack_type != CombatEnums.AttackType.TAKEDOWN:
		is_evade_iframe_active = false
		evaded = true
		used_maneuver = active_maneuver if active_maneuver != CombatEnums.DodgeManeuver.NONE else CombatEnums.DodgeManeuver.SLIP_RIGHT
	elif is_planted_stance and planted_lean.length() > lean_min:
		match attack_data.attack_height:
			CombatEnums.AttackHeight.HIGH:
				# Duck bajo el golpe, Pull-Back atrás, o Slip alejándose del flanco del puño
				if planted_lean.y < -(0.40 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.DUCK
				elif planted_lean.y > (0.44 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.STEP_BACK
				elif attack_data.attack_direction == CombatEnums.AttackDirection.LEFT and planted_lean.x > (0.38 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
				elif attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT and planted_lean.x < -(0.38 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
				elif (attack_data.attack_direction == CombatEnums.AttackDirection.CENTER or is_raw_ko_evade) and absf(planted_lean.x) > (0.46 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT if planted_lean.x > 0.0 else CombatEnums.DodgeManeuver.SLIP_LEFT
			CombatEnums.AttackHeight.MID:
				if planted_lean.y > (0.48 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.STEP_BACK
				elif attack_data.attack_direction == CombatEnums.AttackDirection.LEFT and planted_lean.x > (0.50 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT
				elif attack_data.attack_direction == CombatEnums.AttackDirection.RIGHT and planted_lean.x < -(0.50 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_LEFT
				elif is_raw_ko_evade and absf(planted_lean.x) > 0.42:
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.SLIP_RIGHT if planted_lean.x > 0.0 else CombatEnums.DodgeManeuver.SLIP_LEFT
			CombatEnums.AttackHeight.LOW:
				if planted_lean.y > (0.48 - lean_edge_bonus):
					evaded = true
					used_maneuver = CombatEnums.DodgeManeuver.STEP_BACK
	elif current_stance == CombatEnums.Stance.CROUCHED and attack_data.attack_height == CombatEnums.AttackHeight.HIGH:
		evaded = true
		used_maneuver = CombatEnums.DodgeManeuver.DUCK

	if evaded:
		# Esquive limpio en Modo Plantado -> abre ventana de contraataque desde la postura actual
		counter_ready = true
		counter_maneuver = used_maneuver
		counter_target = attacker
		_counter_timer = planted_counter_window
		planted_evade_succeeded.emit(used_maneuver, attacker)
		counter_window_opened.emit(used_maneuver, attacker, planted_counter_window)
		return true

	return false


## Llamado cuando un golpe físico real pasa de largo junto al cuerpo que esquivó (sin conectar con los hurtboxes 3D).
func notify_physical_evade_miss(attacker: Node3D, _attack_data: AttackData) -> void:
	if attacker == null or not is_instance_valid(attacker):
		return
	var used_m: CombatEnums.DodgeManeuver = active_maneuver if active_maneuver != CombatEnums.DodgeManeuver.NONE else CombatEnums.DodgeManeuver.SLIP_RIGHT
	counter_ready = true
	counter_maneuver = used_m
	counter_target = attacker
	_counter_timer = planted_counter_window
	planted_evade_succeeded.emit(used_m, attacker)
	counter_window_opened.emit(used_m, attacker, planted_counter_window)


func consume_counter_window() -> Dictionary:
	if not counter_ready:
		return {}
	var payload: Dictionary = {
		"maneuver": counter_maneuver,
		"target": counter_target,
	}
	clear_counter_window()
	return payload


func clear_counter_window() -> void:
	if not counter_ready:
		return
	counter_ready = false
	counter_maneuver = CombatEnums.DodgeManeuver.NONE
	counter_target = null
	_counter_timer = 0.0
	counter_window_closed.emit()


func set_stance(new_stance: CombatEnums.Stance) -> void:
	if current_stance == new_stance:
		return
	current_stance = new_stance
	stance_changed.emit(current_stance)
	if animation_tree != null and animation_tree.active:
		var stance_name: String = "crouched" if current_stance == CombatEnums.Stance.CROUCHED else "standing"
		animation_tree.set("parameters/stance/transition_request", stance_name)


func bind_animation_tree(tree: AnimationTree) -> void:
	animation_tree = tree


func bind_physical_bone_simulator(simulator: Node) -> void:
	physical_bone_simulator = simulator


func _compute_counter_plan(attacker: Node3D, attack_data: AttackData) -> Dictionary:
	if situational_detector != null:
		return situational_detector.compute_batman_counter_plan(attacker, attack_data, current_stance)
	return {
		"style": CombatEnums.CounterStyle.ARM_TRAP_TAKEDOWN,
		"prompt_key": "[ E ]",
		"outcome_badge": "LLAVE / CONTRA",
		"title": "ATRAPE + EMPUJÓN",
		"is_ko_finisher": false,
		"causes_knockdown": false,
		"hit_zone": CombatEnums.HitZone.BODY,
		"hp_damage": 12.0,
		"structure_damage": 28.0,
		"knockback": 6.0,
		"stun_duration": 0.90,
		"accent_color": Color(0.22, 0.88, 1.0, 1.0),
	}


func _get_most_urgent_threat() -> Dictionary:
	if _incoming_threats.is_empty():
		return {}
	var best: Dictionary = _incoming_threats[0]
	var earliest: int = int(best["expires_at"])
	for item: Dictionary in _incoming_threats:
		var exp_time: int = int(item["expires_at"])
		if exp_time < earliest:
			earliest = exp_time
			best = item
	return best


func _prune_expired_threats() -> void:
	var now_ms: int = Time.get_ticks_msec()
	var kept: Array[Dictionary] = []
	for item: Dictionary in _incoming_threats:
		if int(item.get("expires_at", 0)) < now_ms:
			continue
		if bool(item.get("is_projectile", false)):
			var proj_v: Variant = item.get("projectile", null)
			if is_instance_valid(proj_v) and (proj_v is ThrowableProp):
				var tp: ThrowableProp = proj_v as ThrowableProp
				if tp.is_thrown and not tp.is_evaded_by(owner_body):
					kept.append(item)
			continue

		var attacker_var: Variant = item.get("attacker", null)
		if not is_instance_valid(attacker_var):
			continue
		# El ataque cuerpo a cuerpo SOLO es contraatacable mientras el rival siga en STARTUP
		var att_node: Node = attacker_var as Node
		var att_combat: CombatComponent = att_node.get_node_or_null("Components/CombatComponent") as CombatComponent if att_node != null else null
		if att_combat != null:
			if not att_combat.is_alive() or att_combat.current_state != CombatEnums.CombatState.STARTUP:
				continue
		kept.append(item)
	_incoming_threats = kept


func _resolve_sensors() -> void:
	if not ray_left_path.is_empty():
		ray_left = get_node_or_null(ray_left_path) as RayCast3D
	if not ray_right_path.is_empty():
		ray_right = get_node_or_null(ray_right_path) as RayCast3D
	if not ray_back_path.is_empty():
		ray_back = get_node_or_null(ray_back_path) as RayCast3D
	if not ray_down_path.is_empty():
		ray_down = get_node_or_null(ray_down_path) as RayCast3D

	if owner_body != null:
		if ray_left == null:
			ray_left = owner_body.get_node_or_null("DodgeSensors/RayLeft") as RayCast3D
		if ray_right == null:
			ray_right = owner_body.get_node_or_null("DodgeSensors/RayRight") as RayCast3D
		if ray_back == null:
			ray_back = owner_body.get_node_or_null("DodgeSensors/RayBack") as RayCast3D
		if ray_down == null:
			ray_down = owner_body.get_node_or_null("DodgeSensors/RayDown") as RayCast3D


func _resolve_art_hooks() -> void:
	if not animation_tree_path.is_empty():
		animation_tree = get_node_or_null(animation_tree_path) as AnimationTree
	if not physical_bone_simulator_path.is_empty():
		physical_bone_simulator = get_node_or_null(physical_bone_simulator_path)


func _force_update_rays() -> void:
	if visual_root != null and ray_left != null:
		var sensors_parent: Node = ray_left.get_parent()
		if sensors_parent is Node3D:
			(sensors_parent as Node3D).global_rotation.y = visual_root.global_rotation.y

	for ray: RayCast3D in [ray_left, ray_right, ray_back, ray_down]:
		if ray != null:
			ray.force_raycast_update()
