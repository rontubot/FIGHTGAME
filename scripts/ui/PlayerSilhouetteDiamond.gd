class_name PlayerSilhouetteDiamond
extends Control
## Emblema romboidal táctico AAA con silueta humana anatómica por zonas (Cabeza, Torso/Espalda, Brazos, Piernas):
## - Cada extremidad cambia de color individualmente según la resistencia real de esa parte del cuerpo en combate.
## - Al recibir un golpe en una zona exacta, esa parte pulsa brevemente sin añadir texto ni ruido en pantalla.

var silhouette_color: Color = Color(0.90, 0.94, 0.96, 0.96)
var border_color: Color = Color(0.68, 0.80, 0.84, 0.88)
var _is_critical: bool = false
var _pulse_t: float = 0.0

## Resistencia normalizada (0..1) por zona anatómica
var _part_ratios: Dictionary = {
	CombatEnums.BodyPart.HEAD: 1.0,
	CombatEnums.BodyPart.TORSO: 1.0,
	CombatEnums.BodyPart.BACK: 1.0,
	CombatEnums.BodyPart.LEFT_ARM: 1.0,
	CombatEnums.BodyPart.RIGHT_ARM: 1.0,
	CombatEnums.BodyPart.LEGS: 1.0,
}
var _part_flash: Dictionary = {}


func _ready() -> void:
	custom_minimum_size = Vector2(70, 70)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	var needs_redraw: bool = false
	if _is_critical:
		_pulse_t += delta * 6.0
		needs_redraw = true
	if not _part_flash.is_empty():
		var expired: Array[Variant] = []
		for k: Variant in _part_flash.keys():
			var next_t: float = float(_part_flash[k]) - delta
			if next_t <= 0.0:
				expired.append(k)
			else:
				_part_flash[k] = next_t
		for k: Variant in expired:
			_part_flash.erase(k)
		needs_redraw = true
	if needs_redraw:
		queue_redraw()


func set_body_part_integrity(part: CombatEnums.BodyPart, ratio: float, flash_hit: bool = false) -> void:
	_part_ratios[part] = clampf(ratio, 0.0, 1.0)
	if flash_hit:
		_part_flash[part] = 0.30
	queue_redraw()


func set_damage_status(status: CombatEnums.DamageStatus) -> void:
	_is_critical = (status == CombatEnums.DamageStatus.CRITICAL)
	match status:
		CombatEnums.DamageStatus.INTACT:
			silhouette_color = Color(0.92, 0.95, 0.97, 0.98)
			border_color = Color(0.68, 0.84, 0.78, 0.86)
		CombatEnums.DamageStatus.BRUISED:
			silhouette_color = Color(0.96, 0.92, 0.58, 0.98)
			border_color = Color(0.92, 0.86, 0.38, 0.92)
		CombatEnums.DamageStatus.DAMAGED:
			silhouette_color = Color(1.0, 0.64, 0.22, 0.98)
			border_color = Color(1.0, 0.54, 0.16, 0.96)
		CombatEnums.DamageStatus.CRITICAL:
			silhouette_color = Color(1.0, 0.28, 0.24, 1.0)
			border_color = Color(1.0, 0.20, 0.18, 1.0)
		_:
			silhouette_color = Color(0.45, 0.22, 0.24, 0.85)
			border_color = Color(0.60, 0.22, 0.24, 0.80)
	queue_redraw()


func _color_for_part(part: CombatEnums.BodyPart) -> Color:
	var r: float = float(_part_ratios.get(part, 1.0))
	if part == CombatEnums.BodyPart.TORSO:
		r = minf(r, float(_part_ratios.get(CombatEnums.BodyPart.BACK, 1.0)))
	var col: Color = Color(0.92, 0.95, 0.97, 0.98)
	if r < 0.28:
		col = Color(1.0, 0.22, 0.20, 1.0)
	elif r < 0.56:
		col = Color(1.0, 0.58, 0.18, 0.98)
	elif r < 0.82:
		col = Color(0.98, 0.88, 0.42, 0.98)
	var flash_t: float = float(_part_flash.get(part, 0.0))
	if part == CombatEnums.BodyPart.TORSO:
		flash_t = maxf(flash_t, float(_part_flash.get(CombatEnums.BodyPart.BACK, 0.0)))
	if flash_t > 0.0:
		col = col.lerp(Color(1.0, 0.28, 0.24, 1.0), clampf(flash_t / 0.30, 0.0, 1.0))
	return col


func _draw() -> void:
	var c: Vector2 = size * 0.5
	var r: float = minf(size.x, size.y) * 0.45
	var pulse_alpha: float = (0.20 + 0.18 * sin(_pulse_t)) if _is_critical else 0.14

	var halo_r: float = r * 1.09
	var halo: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -halo_r),
		c + Vector2(halo_r, 0.0),
		c + Vector2(0.0, halo_r),
		c + Vector2(-halo_r, 0.0),
	])
	draw_colored_polygon(halo, Color(border_color.r, border_color.g, border_color.b, pulse_alpha))

	var outer: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -r),
		c + Vector2(r, 0.0),
		c + Vector2(0.0, r),
		c + Vector2(-r, 0.0),
	])
	draw_colored_polygon(outer, Color(0.025, 0.036, 0.050, 0.86))

	var outer_closed: PackedVector2Array = PackedVector2Array([outer[0], outer[1], outer[2], outer[3], outer[0]])
	draw_polyline(outer_closed, border_color, 1.8, true)

	var ri: float = r * 0.83
	var inner_closed: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -ri),
		c + Vector2(ri, 0.0),
		c + Vector2(0.0, ri),
		c + Vector2(-ri, 0.0),
		c + Vector2(0.0, -ri),
	])
	draw_polyline(inner_closed, Color(border_color.r, border_color.g, border_color.b, 0.30), 1.0, true)

	# Silueta anatómica por zonas reales (Cabeza, Torso/Espalda, Brazo Izq, Brazo Der, Piernas)
	var s: float = r * 0.030
	var head_col: Color = _color_for_part(CombatEnums.BodyPart.HEAD)
	var torso_col: Color = _color_for_part(CombatEnums.BodyPart.TORSO)
	var larm_col: Color = _color_for_part(CombatEnums.BodyPart.LEFT_ARM)
	var rarm_col: Color = _color_for_part(CombatEnums.BodyPart.RIGHT_ARM)
	var legs_col: Color = _color_for_part(CombatEnums.BodyPart.LEGS)

	draw_circle(c + Vector2(0.0, -14.2 * s), 3.6 * s, head_col)
	var torso: PackedVector2Array = PackedVector2Array([
		c + Vector2(-5.6 * s, -8.5 * s),
		c + Vector2(5.6 * s, -8.5 * s),
		c + Vector2(4.1 * s, 3.6 * s),
		c + Vector2(-4.1 * s, 3.6 * s),
	])
	draw_colored_polygon(torso, torso_col)
	draw_line(c + Vector2(-5.6 * s, -7.2 * s), c + Vector2(-7.1 * s, 4.6 * s), larm_col, 2.3 * s, true)
	draw_line(c + Vector2(5.6 * s, -7.2 * s), c + Vector2(7.1 * s, 4.6 * s), rarm_col, 2.3 * s, true)
	draw_line(c + Vector2(-2.2 * s, 3.2 * s), c + Vector2(-3.0 * s, 17.5 * s), legs_col, 2.7 * s, true)
	draw_line(c + Vector2(2.2 * s, 3.2 * s), c + Vector2(3.0 * s, 17.5 * s), legs_col, 2.7 * s, true)
