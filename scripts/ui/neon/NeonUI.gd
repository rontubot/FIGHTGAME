class_name NeonUI
extends RefCounted
## Línea gráfica de los menús: todo es tubo de neón. Lo que no está elegido es vidrio apagado y al elegirlo se enciende.

const GREEN: Color = Color(0.16, 1.0, 0.50)
const CYAN: Color = Color(0.26, 0.84, 1.0)
const AMBER: Color = Color(1.0, 0.70, 0.24)
const RED: Color = Color(1.0, 0.27, 0.24)
const WHITE: Color = Color(0.86, 1.0, 0.93)
const GLASS: Color = Color(0.40, 0.47, 0.45)
const GLASS_OFF: Color = Color(0.20, 0.24, 0.24)
const PANEL: Color = Color(0.012, 0.020, 0.024, 0.86)
const INK: Color = Color(0.84, 0.91, 0.89)
const INK_SOFT: Color = Color(0.60, 0.70, 0.67)

static var _wide_font: FontVariation = null
static var _knob: GradientTexture2D = null


## Cebado del tubo: dos chispazos y se queda fijo. `t` en segundos desde que se enciende.
static func ignition(t: float) -> float:
	if t < 0.05:
		return 0.75
	if t < 0.10:
		return 0.08
	if t < 0.16:
		return 0.95
	if t < 0.21:
		return 0.30
	return 1.0


static func panel(accent: Color, margin: Vector2 = Vector2(26.0, 22.0), fill: Color = PANEL) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	var sb: StyleBoxEmpty = StyleBoxEmpty.new()
	sb.content_margin_left = margin.x
	sb.content_margin_right = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_bottom = margin.y
	p.add_theme_stylebox_override("panel", sb)
	var frame: NeonFrame = NeonFrame.new()
	frame.name = "NeonFrame"
	frame.accent = accent
	frame.fill = fill
	frame.outset = margin
	frame.lit = true
	p.add_child(frame)
	return p


static func frame_of(p: PanelContainer) -> NeonFrame:
	return p.get_node("NeonFrame") as NeonFrame


## Texto pequeño y espaciado para epígrafes; los párrafos usan la letra normal, que se lee mejor.
static func caption(text: String, font_px: int = 12, color: Color = INK_SOFT) -> Label:
	if _wide_font == null:
		_wide_font = FontVariation.new()
		_wide_font.base_font = ThemeDB.fallback_font
		_wide_font.spacing_glyph = 2
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_override("font", _wide_font)
	l.add_theme_font_size_override("font_size", font_px)
	l.modulate = color
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func body(text: String, font_px: int = 14, color: Color = INK) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_px)
	l.modulate = color
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Tubo recto encendido para barras y separadores.
static func tube_fill(accent: Color, glow_px: int = 7) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	sb.shadow_size = glow_px
	tint_tube(sb, accent)
	return sb


static func tint_tube(sb: StyleBoxFlat, accent: Color) -> void:
	sb.bg_color = accent.lerp(Color.WHITE, 0.55)
	sb.border_color = accent
	sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.34)


static func tube_track() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.07, 0.95)
	sb.border_color = Color(0.22, 0.27, 0.26, 0.9)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	return sb


static func bar(accent: Color, height: float) -> ProgressBar:
	var b: ProgressBar = ProgressBar.new()
	b.custom_minimum_size = Vector2(0.0, height)
	b.show_percentage = false
	b.max_value = 100.0
	b.value = 100.0
	b.add_theme_stylebox_override("background", tube_track())
	b.add_theme_stylebox_override("fill", tube_fill(accent, 5))
	return b


static func style_slider(s: HSlider, accent: Color) -> void:
	var track: StyleBoxFlat = tube_track()
	track.content_margin_top = 4.0
	track.content_margin_bottom = 4.0
	s.add_theme_stylebox_override("slider", track)
	for id: String in ["grabber_area", "grabber_area_highlight"]:
		var on: StyleBoxFlat = tube_fill(accent, 9 if id == "grabber_area_highlight" else 7)
		on.content_margin_top = 4.0
		on.content_margin_bottom = 4.0
		s.add_theme_stylebox_override(id, on)
	if _knob == null:
		var g: Gradient = Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.60, 0.74, 1.0])
		g.colors = PackedColorArray([Color.WHITE, Color(0.93, 1.0, 0.97), Color(0.80, 1.0, 0.92, 0.0), Color(1.0, 1.0, 1.0, 0.0)])
		_knob = GradientTexture2D.new()
		_knob.gradient = g
		_knob.fill = GradientTexture2D.FILL_RADIAL
		_knob.fill_from = Vector2(0.5, 0.5)
		_knob.fill_to = Vector2(1.0, 0.5)
		_knob.width = 24
		_knob.height = 24
	for id: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		s.add_theme_icon_override(id, _knob)
	s.custom_minimum_size.y = 24.0


## Foto del escenario (misma base de nombre que su escena) o null si no tiene.
static func stage_picture(scene_path: String) -> Texture2D:
	var path: String = "res://assets/ui/stages/%s.jpg" % scene_path.get_file().get_basename()
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


static func click_sound(volume_db: float, pitch: float) -> void:
	if SoundManager != null:
		SoundManager.play_sfx(&"neon_tick", volume_db, pitch, 70)
