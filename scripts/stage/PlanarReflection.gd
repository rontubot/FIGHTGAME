extends Node
class_name PlanarReflection
## Reflexión planar para suelos con charcos: una segunda cámara, espejada bajo el plano del suelo, dibuja la escena
## a media resolución y el shader del suelo la muestra. Refleja también lo que queda fuera de pantalla, que el SSR no puede.
## Solo en calidad Alta y en escritorio; en el resto el suelo conserva la sonda de reflexión.

const GROUP: StringName = &"planar_reflection"
const RESOLUTION: float = 0.5
## Distancia (m) al suelo a partir de la cual se apaga: de lejos los charcos no se distinguen
const ACTIVE_MARGIN: float = 10.0
## Capas de render reservadas: el suelo que refleja y lo que no debe aparecer en el reflejo
const LAYER_FLOOR: int = 1 << 18
const LAYER_HIDDEN: int = 1 << 19

var plane_y: float = 0.0
var _floors: Array[MeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []
var _bounds: AABB
## Zona fija donde funciona, si no hay suelos que la definan (agua del mar vista desde el barco)
var _area: AABB
var _probes: Array[ReflectionProbe] = []
var _view: SubViewport = null
var _cam: Camera3D = null
var _env_source: Environment = null
var _active: bool = false


## `floors`: mallas con charcos a la altura `height`. `extra`: otros materiales que también muestran el reflejo.
static func attach(stage: Node3D, floors: Array[MeshInstance3D], height: float, extra: Array[ShaderMaterial] = [], area: AABB = AABB()) -> PlanarReflection:
	var node: PlanarReflection = PlanarReflection.new()
	node.name = "PlanarReflection"
	node.plane_y = height
	node._floors = floors
	node._materials = extra.duplicate()
	node._area = area
	stage.add_child(node)
	return node


func _ready() -> void:
	add_to_group(GROUP)
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000 # después de que la cámara del juego se haya movido
	for f: MeshInstance3D in _floors:
		var box: AABB = f.global_transform * f.get_aabb()
		_bounds = box if _bounds.size == Vector3.ZERO else _bounds.merge(box)
		var m: ShaderMaterial = f.get_active_material(0) as ShaderMaterial
		if m != null and not _materials.has(m):
			_materials.append(m)
	_bounds = _bounds.grow(ACTIVE_MARGIN)
	if _area.has_volume():
		_bounds = _area


func _process(_delta: float) -> void:
	var src: Camera3D = get_viewport().get_camera_3d()
	var wanted: bool = src != null and not OS.has_feature("web") \
		and SettingsManager.graphics_quality == SettingsManager.QUALITY_HIGH \
		and src.global_position.y > plane_y + 0.05 and _bounds.has_point(src.global_position)
	if wanted != _active:
		_set_active(wanted)
	if _active:
		_follow(src)


func _set_active(on: bool) -> void:
	if on and _view == null:
		_build()
	_active = on
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	# El motor pone la sonda por encima del reflejo del shader: mientras hay espejo, el suelo sale de la sonda
	for f: MeshInstance3D in _floors:
		f.layers = LAYER_FLOOR if on else LAYER_HIDDEN
	for m: ShaderMaterial in _materials:
		# Si otro espejo ya se ha quedado con este material, no se lo quita
		if not on and m.get_shader_parameter(&"planar_tex") != _view.get_texture():
			continue
		m.set_shader_parameter(&"planar_tex", _view.get_texture() if on else null)
		m.set_shader_parameter(&"planar_amount", 1.0 if on else 0.0)


func _build() -> void:
	var stage: Node = get_parent()
	while stage.get_parent() is Node3D:
		stage = stage.get_parent()
	for p: ReflectionProbe in stage.find_children("*", "ReflectionProbe", true, false):
		p.reflection_mask &= ~LAYER_FLOOR
	for g: GeometryInstance3D in stage.find_children("*", "GeometryInstance3D", true, false):
		if g is MeshInstance3D and _floors.has(g):
			continue
		# La lluvia solo añadiría ruido, y lo que está bajo el suelo taparía la cámara espejada
		if g is GPUParticles3D or g is CPUParticles3D or (g.global_transform * g.get_aabb()).end.y <= plane_y + 0.03:
			g.layers = LAYER_HIDDEN

	_view = SubViewport.new()
	_view.name = "Mirror"
	_view.use_hdr_2d = true # el reflejo llega en luz lineal y pasa por el mismo ACES que el resto
	_view.positional_shadow_atlas_size = 0
	_view.mesh_lod_threshold = 4.0
	_view.msaa_3d = Viewport.MSAA_DISABLED
	add_child(_view)
	_cam = Camera3D.new()
	_cam.cull_mask = 0xFFFFF & ~(LAYER_FLOOR | LAYER_HIDDEN)
	_view.add_child(_cam)
	_cam.make_current()
	for we: WorldEnvironment in stage.find_children("*", "WorldEnvironment", true, false):
		_env_source = we.environment
	if _env_source != null:
		var e: Environment = _env_source.duplicate() as Environment
		e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		e.tonemap_exposure = 1.0
		e.adjustment_enabled = false
		e.ssr_enabled = false
		e.ssao_enabled = false
		e.glow_enabled = false
		e.volumetric_fog_enabled = false
		_cam.environment = e


func _follow(src: Camera3D) -> void:
	var size: Vector2i = Vector2i(get_viewport().get_texture().get_size() * RESOLUTION)
	if _view.size != size:
		_view.size = size.max(Vector2i(64, 64))
	_cam.fov = src.fov
	_cam.keep_aspect = src.keep_aspect
	_cam.near = src.near
	_cam.far = src.far
	# Espejo en Y. Una cámara no admite bases invertidas, así que se gira el eje X y el shader lee la imagen al revés
	var t: Transform3D = src.get_camera_transform()
	var flip: Vector3 = Vector3(1.0, -1.0, 1.0)
	t.basis = Basis(-t.basis.x * flip, t.basis.y * flip, t.basis.z * flip)
	t.origin.y = 2.0 * plane_y - t.origin.y
	_cam.global_transform = t
