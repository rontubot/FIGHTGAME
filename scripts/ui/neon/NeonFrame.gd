class_name NeonFrame
extends Control
## Tubo de neón que rodea a su padre. Apagado queda el vidrio gris. No recibe el ratón.

const HALO_PX: float = 26.0

static var _shader: Shader = null

var accent: Color = NeonUI.GREEN:
	set(v):
		accent = v
		_mat.set_shader_parameter(&"accent", v)
var fill: Color = NeonUI.PANEL:
	set(v):
		fill = v
		_mat.set_shader_parameter(&"fill", v)
var radius: float = 12.0:
	set(v):
		radius = v
		_mat.set_shader_parameter(&"radius", v)
## Cuánto sobresale del rectángulo propio (márgenes del panel que lo contiene)
var outset: Vector2 = Vector2.ZERO
## Los botones y las fotos van con el tubo cerrado, sin electrodos
var closed: bool = false:
	set(v):
		closed = v
		_mat.set_shader_parameter(&"gap_px", 0.0 if v else 16.0)
var lit: bool = false:
	set(v):
		if v != lit:
			lit = v
			_since = 0.0
			set_process(true)

var _mat: ShaderMaterial = null
var _power: float = 0.0
var _since: float = 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _shader == null:
		_shader = load("res://shaders/ui_neon_frame.gdshader") as Shader
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter(&"halo_px", HALO_PX)
	_mat.set_shader_parameter(&"power", 0.0)
	material = _mat
	accent = accent
	fill = fill
	radius = radius
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _process(delta: float) -> void:
	var dt: float = minf(delta / maxf(Engine.time_scale, 0.05), 0.05)
	_since += dt
	_power = NeonUI.ignition(_since) if lit else maxf(0.0, _power - dt * 7.0)
	_mat.set_shader_parameter(&"power", _power)
	if _since > 0.5:
		set_process(false)


func _draw() -> void:
	var box: Vector2 = size + outset * 2.0
	_mat.set_shader_parameter(&"box_size", box)
	draw_rect(Rect2(-outset, box).grow(HALO_PX), Color.WHITE)
