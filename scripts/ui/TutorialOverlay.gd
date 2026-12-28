class_name TutorialOverlay
extends CanvasLayer
## Panel del tutorial. Tres usos: `prompt` (imagen congelada, espera una tecla), `guide` (instrucción que se
## queda mientras se juega, con progreso) y `toast` (mensaje breve que se va solo).

const ACCENT: Color = Color(1.0, 0.78, 0.36)
const INK: Color = Color(0.96, 0.95, 0.92)
const DONE: Color = Color(0.42, 0.90, 0.58)

@export var hud_path: NodePath
@export var pause_menu_path: NodePath

## Calla los avisos de teclas del HUD aunque no haya panel (lecciones que aún no han explicado esas teclas)
var mute_hud_keys: bool = true
## Explicando las barras: se apaga todo menos ellas, el texto y la tecla
var bars_spotlight: bool = false

var _hud: CombatHUD = null
var _menu: StagePauseMenu = null
var _dim: DimMask = null
var _card: VBoxContainer = null
var _title: Label = null
var _body: Label = null
var _keys_row: HBoxContainer = null
var _marker: BarMarker = null
var _toast_box: VBoxContainer = null
var _toast_title: Label = null
var _toast_body: Label = null
var _toast_left: float = 0.0
var _caps: Array[KeyCap] = []
var _is_frozen: bool = false
var _t: float = 0.0


func _ready() -> void:
	layer = 12
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hud = get_node_or_null(hud_path) as CombatHUD
	_menu = get_node_or_null(pause_menu_path) as StagePauseMenu

	_dim = DimMask.new()
	_dim.modulate.a = 0.0
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)

	_marker = BarMarker.new()
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker.visible = false
	add_child(_marker)

	_card = _column(0.70)
	_keys_row = HBoxContainer.new()
	_keys_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_keys_row.add_theme_constant_override("separation", 14)
	_keys_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title = _label(_card, 30, INK)
	_card.add_child(_keys_row)
	_body = _label(_card, 17, Color(INK, 0.90))
	_card.visible = false

	_toast_box = _column(0.17)
	_toast_title = _label(_toast_box, 28, ACCENT)
	_toast_body = _label(_toast_box, 17, Color(INK, 0.90))
	_toast_box.modulate.a = 0.0


func _process(delta: float) -> void:
	_t += delta
	visible = not is_menu_open()
	var dim_goal: float = 0.86 if bars_spotlight else (0.16 if _is_frozen else 0.0)
	_dim.modulate.a = move_toward(_dim.modulate.a, dim_goal, delta * 3.5)
	if bars_spotlight and _hud != null:
		var bars: Array[Rect2] = _hud.get_vital_bar_rects()
		_dim.set_hole(bars[0].merge(bars[1]).merge(bars[2]).grow(7.0))
	elif _dim.modulate.a <= 0.16:
		_dim.set_hole(Rect2())
	if not get_tree().paused:
		_toast_left -= delta
	_toast_box.modulate.a = move_toward(_toast_box.modulate.a, 1.0 if _toast_left > 0.0 and not _is_frozen else 0.0, delta * 5.0)
	if _hud != null:
		_hud.set_key_prompt_suppressed(_card.visible or mute_hud_keys)
	if _is_frozen:
		for cap: KeyCap in _caps:
			cap.pulse = 0.5 + 0.5 * sin(_t * 5.0)
			cap.queue_redraw()
	if _marker.visible:
		_marker.pulse = 0.5 + 0.5 * sin(_t * 5.0)
		_marker.queue_redraw()


func is_menu_open() -> bool:
	return (_menu != null and _menu.is_open()) or (SettingsManager != null and SettingsManager.is_open())


func prompt(keys: Array[String], title: String, body: String) -> void:
	_is_frozen = true
	_fill(keys, title, body)


func guide(keys: Array[String], title: String, body: String) -> void:
	_is_frozen = false
	_fill(keys, title, body)


## Marca las teclas ya pulsadas de una secuencia y resalta la siguiente.
func set_guide_progress(step: int) -> void:
	for i: int in range(_caps.size()):
		_caps[i].set_state(i < step, i == step)


## Marca teclas sueltas, sin orden.
func set_guide_done(done: Array[bool]) -> void:
	for i: int in range(mini(_caps.size(), done.size())):
		_caps[i].set_state(done[i], not done[i])


## Contador bajo cada tecla ("1 / 2").
func set_guide_counts(counts: Array[int], goal: int) -> void:
	for i: int in range(mini(_caps.size(), counts.size())):
		_caps[i].count_text = "%d / %d" % [counts[i], goal]
		_caps[i].set_state(counts[i] >= goal, false)


func toast(title: String, body: String, seconds: float = 3.2) -> void:
	_toast_title.text = title
	_toast_body.text = body
	_toast_left = seconds


func hide_toast() -> void:
	_toast_left = 0.0


func clear() -> void:
	_is_frozen = false
	_card.visible = false


## 0 vida, 1 estamina, 2 equilibrio; -1 quita la marca.
func highlight_bar(index: int) -> void:
	_marker.visible = index >= 0 and _hud != null
	if _marker.visible:
		_marker.target = _hud.get_vital_bar_rects()[index]
		_marker.queue_redraw()


func _fill(keys: Array[String], title: String, body: String) -> void:
	for cap: KeyCap in _caps:
		cap.queue_free()
	_caps.clear()
	for k: String in keys:
		var cap: KeyCap = KeyCap.new()
		cap.setup(k)
		_keys_row.add_child(cap)
		_caps.append(cap)
	_keys_row.visible = not keys.is_empty()
	_title.text = title
	_title.visible = not title.is_empty()
	_body.text = body
	_card.visible = true


func _column(anchor_y: float) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.anchor_left = 0.5
	box.anchor_right = 0.5
	box.anchor_top = anchor_y
	box.anchor_bottom = anchor_y
	box.offset_left = -330.0
	box.offset_right = 330.0
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	return box


func _label(parent: Control, font_px: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.80))
	l.add_theme_constant_override("outline_size", 7)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


## Tecla dibujada; los clics se dibujan como un ratón con el botón correspondiente encendido.
class KeyCap extends Control:
	var text: String = ""
	var count_text: String = "":
		set(v):
			if v != count_text:
				count_text = v
				custom_minimum_size.y = 78.0
				queue_redraw()
	var pulse: float = 0.0
	var _done: bool = false
	var _next: bool = true

	func setup(key: String) -> void:
		text = key
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var w: float = 46.0 if _is_mouse() else maxf(52.0, 30.0 + get_theme_default_font().get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x)
		custom_minimum_size = Vector2(w, 62.0 if _is_mouse() else 52.0)

	func set_state(done: bool, next: bool) -> void:
		if done != _done or next != _next:
			_done = done
			_next = next
			queue_redraw()

	func _is_mouse() -> bool:
		return text.begins_with("CLIC")

	func _draw() -> void:
		var col: Color = DONE if _done else (ACCENT if _next else Color(INK, 0.55))
		var h: float = 62.0 if _is_mouse() else 52.0
		var r: Rect2 = Rect2(Vector2.ZERO, Vector2(size.x, h)).grow(-2.0)
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.035, 0.045, 0.88).lerp(Color(col, 0.88), 0.10 + 0.22 * pulse)
		sb.border_color = col
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(20 if _is_mouse() else 8)
		if not _is_mouse():
			sb.border_width_bottom = 5
		draw_style_box(sb, r)
		var font: Font = get_theme_default_font()
		if _is_mouse():
			var left: bool = text.ends_with("IZQ")
			var btn: StyleBoxFlat = StyleBoxFlat.new()
			btn.bg_color = col
			btn.corner_radius_top_left = 15 if left else 2
			btn.corner_radius_top_right = 2 if left else 15
			var half: float = r.size.x * 0.5
			draw_style_box(btn, Rect2(r.position + Vector2(4.0 if left else half + 2.0, 4.0), Vector2(half - 6.0, 22.0)))
			draw_line(r.position + Vector2(2.0, 30.0), r.position + Vector2(r.size.x - 2.0, 30.0), Color(col, 0.5), 1.5)
		else:
			draw_string(font, Vector2(0.0, 32.0), text, HORIZONTAL_ALIGNMENT_CENTER, size.x, 20, col if _done else INK)
		if not count_text.is_empty():
			draw_string_outline(font, Vector2(-20.0, h + 20.0), count_text, HORIZONTAL_ALIGNMENT_CENTER, size.x + 40.0, 16, 6, Color(0, 0, 0, 0.8))
			draw_string(font, Vector2(-20.0, h + 20.0), count_text, HORIZONTAL_ALIGNMENT_CENTER, size.x + 40.0, 16, col)


## Velo oscuro de pantalla completa con un hueco rectangular.
class DimMask extends Control:
	const COLOR: Color = Color(0.0, 0.004, 0.012, 1.0)
	var _hole: Rect2 = Rect2()

	func set_hole(r: Rect2) -> void:
		if r != _hole:
			_hole = r
			queue_redraw()

	func _draw() -> void:
		if not _hole.has_area():
			draw_rect(Rect2(Vector2.ZERO, size), COLOR)
			return
		draw_rect(Rect2(0.0, 0.0, size.x, _hole.position.y), COLOR)
		draw_rect(Rect2(0.0, _hole.end.y, size.x, size.y - _hole.end.y), COLOR)
		draw_rect(Rect2(0.0, _hole.position.y, _hole.position.x, _hole.size.y), COLOR)
		draw_rect(Rect2(_hole.end.x, _hole.position.y, size.x - _hole.end.x, _hole.size.y), COLOR)


## Recuadro que late alrededor de una barra del HUD.
class BarMarker extends Control:
	var target: Rect2 = Rect2()
	var pulse: float = 0.0

	func _draw() -> void:
		var r: Rect2 = target.grow_individual(6.0, 2.5, 6.0 + 2.0 * pulse, 2.5)
		draw_rect(r, ACCENT, false, 2.0)
		var a: Vector2 = Vector2(r.end.x + 8.0, r.get_center().y)
		draw_colored_polygon(PackedVector2Array([a, a + Vector2(13.0, -8.0), a + Vector2(13.0, 8.0)]), ACCENT)
