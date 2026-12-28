class_name NeonButton
extends Button
## Botón de neón: vidrio apagado en reposo y encendido al pasar el ratón, con el foco o si está seleccionado.
## Se sigue usando `text`, `disabled` y `pressed` como en cualquier botón.

var accent: Color = NeonUI.GREEN:
	set(v):
		accent = v
		label.accent = v
		if frame != null:
			frame.accent = v
## Encendido fijo: opción elegida, pestaña activa o acción principal
var selected: bool = false
## Falso cuando la selección la lleva el menú (así nunca hay dos encendidos a la vez)
var lights_on_hover: bool = true
var label: NeonText = null
var frame: NeonFrame = null
var text_margin: Vector2 = Vector2(18.0, 18.0)
## Sube el texto para dejar sitio a una segunda línea
var text_lift: float = 0.0
var _was_lit: bool = false


func _init(p_text: String = "", p_accent: Color = NeonUI.GREEN, cap_px: float = 14.0, framed: bool = true) -> void:
	text = p_text
	clip_text = true
	# El texto propio del botón no se ve: lo dibuja el neón
	add_theme_font_size_override("font_size", 1)
	for id: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color", "font_disabled_color"]:
		add_theme_color_override(id, Color.TRANSPARENT)
	for id: String in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		add_theme_stylebox_override(id, StyleBoxEmpty.new())
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if framed:
		frame = NeonFrame.new()
		frame.closed = true
		frame.radius = 9.0
		add_child(frame)
	label = NeonText.new(p_text, cap_px)
	label.align = HORIZONTAL_ALIGNMENT_CENTER
	label.lit = false
	add_child(label)
	accent = p_accent
	custom_minimum_size.y = cap_px * 3.1
	mouse_entered.connect(func() -> void:
		if focus_mode != Control.FOCUS_NONE and not disabled:
			grab_focus()
	)
	pressed.connect(func() -> void: NeonUI.click_sound(-1.0, 0.82))


func is_lit() -> bool:
	return not disabled and (selected or (lights_on_hover and (is_hovered() or has_focus())))


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	label.text = text
	label.position = Vector2(text_margin.x, -text_lift)
	var room: float = size.x - text_margin.x - text_margin.y
	if room > 8.0:
		label.max_width = room
		label.size = Vector2(room, size.y)
	var now: bool = is_lit()
	label.lit = now
	if now != _was_lit:
		_was_lit = now
		if now and (is_hovered() or has_focus()):
			NeonUI.click_sound(-7.0, randf_range(1.0, 1.15))
	label.glass = NeonUI.GLASS_OFF if disabled else Color(0.58, 0.66, 0.63)
	if frame != null:
		frame.lit = now
		var deep: float = 0.26 if is_pressed() else (0.15 if is_hovered() else 0.08)
		var want: Color = Color(accent.r * deep, accent.g * deep, accent.b * deep, 0.90) if now else Color(0.018, 0.026, 0.030, 0.82)
		if not want.is_equal_approx(frame.fill):
			frame.fill = want
