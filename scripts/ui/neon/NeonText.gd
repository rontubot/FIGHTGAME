class_name NeonText
extends Control
## Texto hecho con tubos de neón (abecedario horneado en `assets/ui/neon/neon_letras.png`).
## Apagado se ve el vidrio gris; al encender, cada letra ceba con un pequeño desfase, como el letrero del callejón.

const ATLAS_PATH: String = "res://assets/ui/neon/neon_letras.png"
const META_PATH: String = "res://data/ui/neon_letras.json"
const SPACING: float = 0.30
const SPACE_WIDTH: float = 0.34

static var _atlas: Texture2D = null
static var _meta: Dictionary = {}
static var _halo_mat: ShaderMaterial = null
static var _tube_mat: ShaderMaterial = null

var text: String = "":
	set(v):
		if v != text:
			text = v
			_layout()
var cap_height: float = 24.0:
	set(v):
		cap_height = v
		_layout()
## Si el texto no cabe se encoge hasta esta anchura (0 = sin límite)
var max_width: float = 0.0:
	set(v):
		if not is_equal_approx(v, max_width):
			max_width = v
			_layout()
var accent: Color = NeonUI.GREEN:
	set(v):
		accent = v
		_redraw()
var glass: Color = NeonUI.GLASS:
	set(v):
		glass = v
		_redraw()
var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
## De vez en cuando titila una letra: solo para títulos
var faulty: bool = false
var lit: bool = true:
	set(v):
		if v != lit:
			lit = v
			_since = 0.0

var _tubes: Control = null
var _plain: Label = null
var _glyphs: Array[Array] = []
var _powers: PackedFloat32Array = PackedFloat32Array()
var _cap: float = 24.0
var _width: float = 0.0
var _since: float = 10.0
var _fault_at: float = 3.0
var _fault_letter: int = -1
var _fault_time: float = 0.0


func _init(p_text: String = "", p_cap: float = 24.0, p_accent: Color = NeonUI.GREEN) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _atlas == null:
		_atlas = load(ATLAS_PATH) as Texture2D
		_meta = JSON.parse_string(FileAccess.get_file_as_string(META_PATH)) as Dictionary
		_halo_mat = _make_material(true)
		_tube_mat = _make_material(false)
	material = _halo_mat
	_tubes = Control.new()
	_tubes.material = _tube_mat
	_tubes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tubes.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tubes.draw.connect(func() -> void: _draw_letters(_tubes))
	add_child(_tubes)
	resized.connect(_redraw)
	cap_height = p_cap
	accent = p_accent
	text = p_text


## Vuelve a encenderse desde cero.
func ignite() -> void:
	lit = true
	_since = 0.0


func get_text_width() -> float:
	return _width


static func _make_material(is_halo: bool) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load("res://shaders/ui_neon_text.gdshader") as Shader
	m.set_shader_parameter(&"halo", is_halo)
	return m


func _layout() -> void:
	_glyphs.clear()
	var table: Dictionary = _meta.get("glyphs", {})
	var x: float = 0.0
	var known: bool = true
	for ch: String in text.to_upper():
		if ch == " ":
			x += SPACE_WIDTH
			continue
		if not table.has(ch):
			known = false
			break
		var g: Array = table[ch]
		_glyphs.append([x, Vector2(float(g[0]), float(g[1]))])
		x += float(g[2]) + SPACING
	var units: float = maxf(0.0, x - SPACING)
	_cap = cap_height
	if max_width > 0.0 and units * _cap > max_width:
		_cap = max_width / units
	_width = units * _cap
	_use_plain_label(not known)
	_powers.resize(_glyphs.size())
	_powers.fill(1.0 if lit else 0.0)
	custom_minimum_size = Vector2(_width, cap_height * 1.3)
	_redraw()


## Un nombre con símbolos que no tenemos en tubo (creaciones del jugador) se escribe con la letra normal.
func _use_plain_label(on: bool) -> void:
	if on:
		_glyphs.clear()
		if _plain == null:
			_plain = Label.new()
			_plain.set_anchors_preset(Control.PRESET_FULL_RECT)
			_plain.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			_plain.clip_text = true
			add_child(_plain)
		_plain.text = text
		_plain.add_theme_font_size_override("font_size", int(cap_height * 1.35))
		_width = _plain.get_theme_font("font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, int(cap_height * 1.35)).x
		if max_width > 0.0:
			_width = minf(_width, max_width)
	if _plain != null:
		_plain.visible = on
		_plain.horizontal_alignment = align


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	var dt: float = minf(delta / maxf(Engine.time_scale, 0.05), 0.05)
	_since += dt
	if faulty and lit:
		_fault_at -= dt
		if _fault_at <= 0.0 and not _glyphs.is_empty():
			_fault_at = randf_range(2.5, 6.5)
			_fault_letter = randi() % _glyphs.size()
			_fault_time = 0.0
		_fault_time += dt
	var changed: bool = false
	for i: int in range(_powers.size()):
		var want: float = 0.0
		if lit:
			want = NeonUI.ignition(maxf(0.0, _since - float((i * 7) % 5) * 0.022)) if _since < 0.5 else 1.0
			if i == _fault_letter and _fault_time < 0.42:
				want = 0.12 if fmod(_fault_time, 0.14) < 0.07 else 0.85
		elif _since < 0.5:
			want = maxf(0.0, _powers[i] - dt * 7.0)
		if absf(want - _powers[i]) > 0.004:
			_powers[i] = want
			changed = true
	if changed:
		_redraw()


func _redraw() -> void:
	queue_redraw()
	if _tubes != null:
		_tubes.queue_redraw()
	if _plain != null:
		_plain.modulate = accent.lerp(Color.WHITE, 0.5) if lit else glass


func _draw() -> void:
	_draw_letters(self)


func _draw_letters(target: Control) -> void:
	if _glyphs.is_empty():
		return
	var scale_px: float = _cap / float(_meta["cap"])
	var cell: Vector2 = Vector2(float(_meta["cell"][0]), float(_meta["cell"][1]))
	var start: Vector2 = Vector2(0.0, (size.y - _cap) * 0.5)
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		start.x = (size.x - _width) * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		start.x = size.x - _width
	start -= Vector2(float(_meta["pad"]), float(_meta["top"])) * _cap
	for i: int in range(_glyphs.size()):
		var power: float = _powers[i]
		if target == self and power < 0.05:
			continue
		target.draw_texture_rect_region(
			_atlas,
			Rect2(start + Vector2(float(_glyphs[i][0]) * _cap, 0.0), cell * scale_px),
			Rect2(_glyphs[i][1] as Vector2, cell),
			glass.lerp(accent, power)
		)
