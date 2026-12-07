class_name AttackData
extends Resource
## Definición Data-Driven de un ataque individual.
## Emitido hacia AdaptiveDodgeComponent durante `impact_window` para habilitar esquives contextuales.

@export var attack_id: StringName = &"default_strike"
@export var display_name: String = "Strike"
@export var attack_type: CombatEnums.AttackType = CombatEnums.AttackType.LIGHT
@export var attack_height: CombatEnums.AttackHeight = CombatEnums.AttackHeight.MID
@export var attack_direction: CombatEnums.AttackDirection = CombatEnums.AttackDirection.CENTER

@export_group("Damage & Impact")
@export var hp_damage: float = 10.0
@export var structure_damage: float = 14.0
@export var guard_break: bool = false
@export var uncounterable: bool = false
@export var is_ko_finisher: bool = false
@export var knockback_force: float = 3.5
@export var hitstop_duration: float = 0.045

@export_group("Frame Timings (Seconds)")
@export var startup_time: float = 0.16
@export var active_time: float = 0.12
@export var recovery_time: float = 0.22
## Ventana previa a la fase activa en la que el defensor puede activar un Esquive Adaptativo perfecto.
@export var impact_window: float = 0.28
## Los ataques ligeros suelen permitir cancelación instantánea hacia defensa o esquive.
@export var cancellable_to_defense: bool = true

@export_group("Spatial Reach & Soft-Lock")
@export var range_distance: float = 1.65
@export var hit_radius: float = 0.75
## Distancia máxima a la que el Soft-Lock desplaza magnéticamente al atacante hacia su objetivo.
@export var magnet_range: float = 3.6

@export_group("Animation & 3D Socket Hooks")
## Nombre del estado esperado en AnimationTree (StateMachine).
@export var animation_state: StringName = &"light_jab_r"
## Nombre del Marker3D origen del impacto (hand_r, hand_l, foot_r, foot_l, weapon_socket).
@export var hitbox_socket: StringName = &"hand_r"


static func from_dict(data: Dictionary) -> AttackData:
	var attack: AttackData = AttackData.new()
	attack.attack_id = StringName(str(data.get("attack_id", "default_strike")))
	attack.display_name = str(data.get("display_name", "Strike"))
	attack.attack_type = CombatEnums.parse_attack_type(str(data.get("attack_type", "LIGHT")))
	attack.attack_height = CombatEnums.parse_attack_height(str(data.get("attack_height", "MID")))
	attack.attack_direction = CombatEnums.parse_attack_direction(str(data.get("attack_direction", "CENTER")))

	attack.hp_damage = float(data.get("hp_damage", 10.0))
	attack.structure_damage = float(data.get("structure_damage", 14.0))
	attack.guard_break = bool(data.get("guard_break", false))
	attack.uncounterable = bool(data.get("uncounterable", false))
	attack.is_ko_finisher = bool(data.get("is_ko_finisher", false))
	attack.knockback_force = float(data.get("knockback_force", 3.5))
	attack.hitstop_duration = float(data.get("hitstop_duration", 0.045))

	attack.startup_time = float(data.get("startup_time", 0.16))
	attack.active_time = float(data.get("active_time", 0.12))
	attack.recovery_time = float(data.get("recovery_time", 0.22))
	attack.impact_window = float(data.get("impact_window", 0.28))
	attack.cancellable_to_defense = bool(data.get("cancellable_to_defense", attack.attack_type == CombatEnums.AttackType.LIGHT))

	attack.range_distance = float(data.get("range_distance", 1.65))
	attack.hit_radius = float(data.get("hit_radius", 0.75))
	attack.magnet_range = float(data.get("magnet_range", 3.6))

	attack.animation_state = StringName(str(data.get("animation_state", "light_jab_r")))
	attack.hitbox_socket = StringName(str(data.get("hitbox_socket", "hand_r")))
	return attack
