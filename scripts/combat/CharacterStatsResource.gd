class_name CharacterStatsResource
extends Resource
## Atributos base desacoplados para el protagonista y cada arquetipo enemigo.
## Permite balancear salud, postura, velocidad y peso sin tocar scripts ni escenas.

@export var character_id: StringName = &"protagonist"
@export var display_name: String = "Fighter"
@export var archetype: CombatEnums.EnemyArchetype = CombatEnums.EnemyArchetype.BRAWLER

@export_group("Vitality, Stamina & Posture")
@export var max_hp: float = 120.0
@export var max_stamina: float = 100.0
@export var stamina_regen_rate: float = 24.0
@export var stamina_regen_delay: float = 0.85
@export var max_structure: float = 100.0
@export var structure_regen_rate: float = 12.0
@export var structure_regen_delay: float = 2.4

@export_group("Kinematics & Mass")
@export var exploration_walk_speed: float = 3.2
@export var move_speed: float = 5.4
@export var weight: float = 75.0
@export var rotation_speed: float = 14.0

@export_group("Moveset Reference (Data-Driven)")
@export_file("*.json", "*.tres") var base_moveset_path: String = "res://data/movesets/protagonist_unarmed.json"
@export var visual_tint: Color = Color(0.25, 0.55, 0.95, 1.0)
@export var visual_scale: float = 1.0
## Modelos 3D posibles para este tipo de luchador. Con varios, se van alternando para no repetir clones.
## Vacío = se usa el modelo asignado en la escena del actor.
@export var model_scenes: Array[PackedScene] = []

@export_group("Threat & Aggression Profile")
## Nivel de agresividad intrínseca del rival (influye en frecuencia de ataque y nivel de amenaza).
@export_range(0.5, 3.0) var aggression_level: float = 1.0
## Multiplicador adicional de peligrosidad (tamaño, rango de líder, intimidación).
@export_range(0.5, 3.0) var threat_weight_multiplier: float = 1.0
