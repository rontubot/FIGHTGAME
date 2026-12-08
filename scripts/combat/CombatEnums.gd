class_name CombatEnums
extends RefCounted
## Enums compartidos y utilidades de conversión para el sistema de combate 100% Data-Driven.
## Centralizar los enums evita dependencias circulares entre componentes y recursos JSON.

enum AttackHeight {
	HIGH,
	MID,
	LOW,
}

enum AttackDirection {
	LEFT,
	RIGHT,
	CENTER,
}

enum AttackType {
	LIGHT,
	HEAVY,
	COUNTER,
	TAKEDOWN,
	THROW,
	ENVIRONMENTAL,
}

enum HitZone {
	HEAD,
	CHIN_UP,
	BODY,
	GUARD,
}

enum BodyPart {
	HEAD,
	TORSO,
	BACK,
	LEFT_ARM,
	RIGHT_ARM,
	LEGS,
}

enum BalanceLossDirection {
	NONE,
	LEFT,
	RIGHT,
	BACK,
	FORWARD,
}

enum Stance {
	STANDING,
	CROUCHED,
}

enum DodgeManeuver {
	NONE,
	SLIP_LEFT,
	SLIP_RIGHT,
	DUCK,
	STEP_BACK,
	PARRY,
}

## Métodos de respuesta situacional estilo Batman Arkham elegidos automáticamente al pulsar [E].
enum CounterStyle {
	SLIP_LEFT_CHECK_HOOK,
	SLIP_RIGHT_PULL_CROSS,
	DUCK_UPPERCUT,
	PARRY_BODY_CRUSH,
	WALL_REDIRECT_SLAM,
	LEDGE_THROW_COUNTER,
	ARM_TRAP_TAKEDOWN,
	PULL_BACK_SNAP_CROSS,
	FINISHER_KO_COMBO,
}

enum CombatRangeBand {
	INFIGHTING,
	MID_POCKET,
	OUTSIDE_RANGE,
}

enum RelativeFlank {
	FRONT,
	FLANK_LEFT,
	FLANK_RIGHT,
	BEHIND,
}

enum CombatState {
	IDLE,
	MOVING,
	PLANTED_SLIP,
	STARTUP,
	ACTIVE,
	RECOVERY,
	GUARDING,
	DODGING,
	COUNTERING,
	COUNTER_WHIFF,
	GRAPPLED_VICTIM,
	STUNNED,
	KNOCKED_DOWN,
	STRUCTURE_BROKEN,
	TAKEDOWN_ATTACKER,
	TAKEDOWN_VICTIM,
	VAULTING,
	WALL_SLAMMED,
	DEAD,
}

enum DamageStatus {
	INTACT,
	BRUISED,
	DAMAGED,
	CRITICAL,
	INCAPACITATED,
}

enum PainCategory {
	NONE,
	MILD,
	MODERATE,
	SEVERE,
	CRITICAL,
}

enum GuardFormation {
	RELAXED,
	FRONT_DUEL,
	FLANK_LEFT_COVER,
	FLANK_RIGHT_COVER,
	REAR_ALERT,
	SURROUNDED_360,
}

enum EnemyArchetype {
	BRAWLER,
	RUSHER,
	HEAVY_LEADER,
}

enum NPCAlertState {
	CONVERSING_IDLE,
	SUSPICIOUS,
	CONFRONTING,
	SHOVE_WARNING,
	COMBAT_ALERT,
	UNCONSCIOUS,
}

enum CharacterVisualPreset {
	PROTAGONIST,
	NPC_BRAWLER,
	NPC_RUSHER,
	NPC_HEAVY,
}

enum EnemyTacticalRole {
	ATTACKER,
	CIRCLE_STRAFE,
	TAUNT_INTIMIDATE,
	SEEK_THROWABLE,
	FLANK_AMBUSH,
	DISTRACT_FEINT,
}

enum StagePhase {
	EXPLORATION,
	IGNITION_1V2,
	GANG_ESCALATION,
	STAGE_CLEAR,
}


static func parse_attack_height(value: String) -> AttackHeight:
	match value.to_upper():
		"HIGH":
			return AttackHeight.HIGH
		"LOW":
			return AttackHeight.LOW
		_:
			return AttackHeight.MID


static func parse_attack_direction(value: String) -> AttackDirection:
	match value.to_upper():
		"LEFT":
			return AttackDirection.LEFT
		"RIGHT":
			return AttackDirection.RIGHT
		_:
			return AttackDirection.CENTER


static func parse_attack_type(value: String) -> AttackType:
	match value.to_upper():
		"HEAVY":
			return AttackType.HEAVY
		"COUNTER":
			return AttackType.COUNTER
		"TAKEDOWN":
			return AttackType.TAKEDOWN
		"THROW":
			return AttackType.THROW
		"ENVIRONMENTAL":
			return AttackType.ENVIRONMENTAL
		_:
			return AttackType.LIGHT


static func parse_enemy_archetype(value: String) -> EnemyArchetype:
	match value.to_upper():
		"RUSHER":
			return EnemyArchetype.RUSHER
		"HEAVY_LEADER", "HEAVY", "LEADER":
			return EnemyArchetype.HEAVY_LEADER
		_:
			return EnemyArchetype.BRAWLER


static func dodge_maneuver_to_string(maneuver: DodgeManeuver) -> String:
	match maneuver:
		DodgeManeuver.SLIP_LEFT:
			return "SLIP_LEFT"
		DodgeManeuver.SLIP_RIGHT:
			return "SLIP_RIGHT"
		DodgeManeuver.DUCK:
			return "DUCK"
		DodgeManeuver.STEP_BACK:
			return "STEP_BACK"
		DodgeManeuver.PARRY:
			return "PARRY"
		_:
			return "NONE"


static func range_band_to_label(band: CombatRangeBand) -> String:
	match band:
		CombatRangeBand.INFIGHTING:
			return "DISTANCIA CORTA (Infighting)"
		CombatRangeBand.OUTSIDE_RANGE:
			return "LARGA DISTANCIA"
		_:
			return "MEDIA DISTANCIA (Pocket)"


static func flank_to_label(flank: RelativeFlank) -> String:
	match flank:
		RelativeFlank.FLANK_LEFT:
			return "FLANCO IZQ"
		RelativeFlank.FLANK_RIGHT:
			return "FLANCO DER"
		RelativeFlank.BEHIND:
			return "ESPALDA RIVAL"
		_:
			return "FRENTE"


static func damage_status_to_label(status: DamageStatus) -> String:
	match status:
		DamageStatus.INTACT:
			return "COMO NUEVO"
		DamageStatus.BRUISED:
			return "TOCADO"
		DamageStatus.DAMAGED:
			return "DAÑADO"
		DamageStatus.CRITICAL:
			return "MUY DAÑADO"
		_:
			return "INCAPACITADO"


static func damage_status_to_color(status: DamageStatus) -> Color:
	match status:
		DamageStatus.INTACT:
			return Color(0.24, 0.88, 0.48, 1.0)
		DamageStatus.BRUISED:
			return Color(0.78, 0.90, 0.28, 1.0)
		DamageStatus.DAMAGED:
			return Color(0.96, 0.60, 0.14, 1.0)
		DamageStatus.CRITICAL:
			return Color(0.96, 0.22, 0.24, 1.0)
		_:
			return Color(0.62, 0.24, 0.30, 1.0)


static func guard_formation_to_label(formation: GuardFormation) -> String:
	match formation:
		GuardFormation.FRONT_DUEL:
			return "GUARDIA DUELO"
		GuardFormation.FLANK_LEFT_COVER:
			return "CUBRE FLANCO IZQ"
		GuardFormation.FLANK_RIGHT_COVER:
			return "CUBRE FLANCO DER"
		GuardFormation.REAR_ALERT:
			return "ALERTA ESPALDA"
		GuardFormation.SURROUNDED_360:
			return "RODEADO • GUARDIA 360°"
		_:
			return "RELAJADA"


static func body_part_to_label(part: BodyPart) -> String:
	match part:
		BodyPart.HEAD:
			return "CARA / CABEZA"
		BodyPart.TORSO:
			return "TORSO / COSTILLAS"
		BodyPart.BACK:
			return "ESPALDA"
		BodyPart.LEFT_ARM:
			return "BRAZO IZQ"
		BodyPart.RIGHT_ARM:
			return "BRAZO DER"
		BodyPart.LEGS:
			return "PIERNAS"
		_:
			return "CUERPO"


static func pain_value_to_category(pain_val: float) -> PainCategory:
	if pain_val >= 85.0:
		return PainCategory.CRITICAL
	if pain_val >= 62.0:
		return PainCategory.SEVERE
	if pain_val >= 38.0:
		return PainCategory.MODERATE
	if pain_val >= 16.0:
		return PainCategory.MILD
	return PainCategory.NONE


static func pain_category_to_label(cat: PainCategory) -> String:
	match cat:
		PainCategory.MILD:
			return "DOLOR LEVE"
		PainCategory.MODERATE:
			return "DOLOR MODERADO"
		PainCategory.SEVERE:
			return "DOLOR INTENSO"
		PainCategory.CRITICAL:
			return "DOLOR CRÍTICO"
		_:
			return "SIN DOLOR"
