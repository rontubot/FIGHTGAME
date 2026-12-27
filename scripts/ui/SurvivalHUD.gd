class_name SurvivalHUD
extends CanvasLayer
## Marcador discreto de la prueba de resistencia: tiempo aguantado y rivales incapacitados.

@export var stage_manager_path: NodePath

var _manager: SurvivalStageManager = null
var _box: VBoxContainer = null
var _time_lbl: Label = null
var _ko_lbl: Label = null
var _pulse: float = 0.0


func _ready() -> void:
	layer = 6
	_manager = get_node_or_null(stage_manager_path) as SurvivalStageManager
	_box = VBoxContainer.new()
	_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_box.offset_left = -260.0
	_box.offset_right = -26.0
	_box.offset_top = 18.0
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_theme_constant_override("separation", -4)
	add_child(_box)
	_time_lbl = _label(38, Color(0.97, 0.95, 0.90, 0.95))
	_ko_lbl = _label(15, Color(1.0, 0.62, 0.36, 0.95))
	if _manager != null:
		_manager.rival_incapacitated.connect(func(_total: int, _victim: Node3D, _boss: bool) -> void: _pulse = 1.0)
		_manager.run_finished.connect(func(_report: Dictionary) -> void: visible = false)


func _process(delta: float) -> void:
	if _manager == null:
		return
	_time_lbl.text = SurvivalStageManager.format_time(_manager.elapsed)
	var n: int = _manager.get_total_defeated()
	_ko_lbl.text = "%d %s" % [n, "INCAPACITADO" if n == 1 else "INCAPACITADOS"]
	_pulse = maxf(0.0, _pulse - delta * 2.2)
	_ko_lbl.modulate = Color(1.0, 1.0, 1.0).lerp(Color(1.7, 1.5, 1.1), _pulse)


func _label(font_px: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.add_theme_font_size_override("font_size", font_px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(l)
	return l
