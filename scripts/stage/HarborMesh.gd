class_name HarborMesh
extends RefCounted
## Junta muchas piezas sencillas (cajas, cilindros, cascos) en una sola malla: un único dibujo por sector del puerto.
## UV va en metros sobre cada cara y UV2 lleva (tipo de superficie, semilla) para `harbor_backdrop.gdshader`.

enum Kind { PLAIN, CITY, CORRUGATED, CABIN, GLOW, ROCK, SMALL_CABIN, HULL }

const ORDER: PackedInt32Array = [0, 1, 2, 0, 2, 3]
const ORDER_FLIP: PackedInt32Array = [0, 2, 1, 0, 3, 2]

var _v: PackedVector3Array = PackedVector3Array()
var _n: PackedVector3Array = PackedVector3Array()
var _c: PackedColorArray = PackedColorArray()
var _uv: PackedVector2Array = PackedVector2Array()
var _uv2: PackedVector2Array = PackedVector2Array()
## Medidas de la cara (m): el shader las usa para gastar los cantos
var _size: PackedFloat32Array = PackedFloat32Array()


## Cuadrilátero a-b (base) y d-c (techo). `out` indica hacia dónde mira.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color, kind: int = Kind.PLAIN, seed_v: float = 0.0, normals: PackedVector3Array = PackedVector3Array()) -> void:
	var cr: Vector3 = (b - a).cross(c - a)
	if cr.length_squared() < 0.000001:
		cr = (c - a).cross(d - a)
	var w: float = a.distance_to(b)
	var h: float = a.distance_to(d)
	var pts: Array[Vector3] = [a, b, c, d]
	var uvs: Array[Vector2] = [Vector2.ZERO, Vector2(w, 0.0), Vector2(w, h), Vector2(0.0, h)]
	var order: PackedInt32Array = ORDER_FLIP if cr.dot(out) > 0.0 else ORDER
	var n: Vector3 = cr.normalized() * (1.0 if cr.dot(out) > 0.0 else -1.0)
	for i: int in order:
		_v.append(pts[i])
		_n.append(n if normals.is_empty() else normals[i])
		_c.append(col)
		_uv.append(uvs[i])
		_uv2.append(Vector2(float(kind), seed_v))
		_size.append(w)
		_size.append(h)


## Caja centrada en `xf`.
func box(xf: Transform3D, size: Vector3, col: Color, kind: int = Kind.PLAIN, seed_v: float = 0.0) -> void:
	var e: Vector3 = size * 0.5
	for side: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var t: Vector3 = Vector3.UP.cross(side)
		var c0: Vector3 = side * (e.x if side.x != 0.0 else e.z)
		var tw: Vector3 = t * (e.z if side.x != 0.0 else e.x)
		var up: Vector3 = Vector3.UP * e.y
		quad(xf * (c0 - tw - up), xf * (c0 + tw - up), xf * (c0 + tw + up), xf * (c0 - tw + up), xf.basis * side, col, kind, seed_v)
	var cap: int = Kind.PLAIN if kind in [Kind.CITY, Kind.CABIN, Kind.SMALL_CABIN] else kind
	for y: float in [e.y, -e.y]:
		quad(xf * Vector3(-e.x, y, -e.z), xf * Vector3(e.x, y, -e.z), xf * Vector3(e.x, y, e.z), xf * Vector3(-e.x, y, e.z), xf.basis * Vector3(0.0, signf(y), 0.0), col, cap, seed_v)


func box_at(pos: Vector3, size: Vector3, col: Color, kind: int = Kind.PLAIN, seed_v: float = 0.0, yaw: float = 0.0) -> void:
	box(Transform3D(Basis(Vector3.UP, yaw), pos), size, col, kind, seed_v)


## Viga de sección cuadrada entre dos puntos.
func beam(from: Vector3, to: Vector3, thick: float, col: Color, kind: int = Kind.PLAIN) -> void:
	var dir: Vector3 = to - from
	if dir.length_squared() < 0.0001:
		return
	var up: Vector3 = Vector3.RIGHT if absf(dir.normalized().y) > 0.98 else Vector3.UP
	box(Transform3D(Basis.looking_at(dir, up), (from + to) * 0.5), Vector3(thick, thick, dir.length()), col, kind)


## Cilindro o cono vertical con la base en `pos`.
func cylinder(pos: Vector3, r_bottom: float, r_top: float, height: float, sides: int, col: Color, kind: int = Kind.PLAIN) -> void:
	for i: int in sides:
		var a0: float = TAU * float(i) / float(sides)
		var a1: float = TAU * float(i + 1) / float(sides)
		var d0: Vector3 = Vector3(cos(a0), 0.0, sin(a0))
		var d1: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
		var up: Vector3 = Vector3.UP * height
		quad(pos + d0 * r_bottom, pos + d1 * r_bottom, pos + d1 * r_top + up, pos + d0 * r_top + up, d0 + d1, col, kind, 0.0, PackedVector3Array([d0, d1, d1, d0]))
		quad(pos + up, pos + d0 * r_top + up, pos + d1 * r_top + up, pos + up, Vector3.UP, col, kind)


## Aro tumbado sobre una cara (neumáticos de defensa, salvavidas). `axis` es la dirección a la que mira.
func ring(pos: Vector3, axis: Vector3, radius: float, thick: float, sides: int, col: Color) -> void:
	var u: Vector3 = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var w: Vector3 = axis.cross(u).normalized()
	var tube: int = 6
	for i: int in sides:
		var r0: Vector3 = u * cos(TAU * float(i) / float(sides)) + w * sin(TAU * float(i) / float(sides))
		var r1: Vector3 = u * cos(TAU * float(i + 1) / float(sides)) + w * sin(TAU * float(i + 1) / float(sides))
		for k: int in tube:
			var c0: Vector2 = Vector2.from_angle(TAU * float(k) / float(tube))
			var c1: Vector2 = Vector2.from_angle(TAU * float(k + 1) / float(tube))
			var n00: Vector3 = r0 * c0.x + axis * c0.y
			var n10: Vector3 = r1 * c0.x + axis * c0.y
			var n11: Vector3 = r1 * c1.x + axis * c1.y
			var n01: Vector3 = r0 * c1.x + axis * c1.y
			var t: float = thick * 0.5
			quad(pos + r0 * radius + n00 * t, pos + r1 * radius + n10 * t, pos + r1 * radius + n11 * t, pos + r0 * radius + n01 * t, n00 + n11, col, Kind.PLAIN, 0.0, PackedVector3Array([n00, n10, n11, n01]))


## Casco con proa afilada hacia -Z y popa plana en +Z. `y0` es el fondo y `height` la altura de la borda.
func hull(length: float, width: float, y0: float, height: float, col: Color, low_col: Color, low_height: float, xf: Transform3D = Transform3D.IDENTITY) -> void:
	var stations: Array[Vector3] = [ # (posición 0 popa..1 proa, manga, arrufo)
		Vector3(0.0, 0.86, 0.06), Vector3(0.06, 0.97, 0.03), Vector3(0.18, 1.0, 0.0), Vector3(0.70, 1.0, 0.0),
		Vector3(0.80, 0.90, 0.05), Vector3(0.88, 0.68, 0.13), Vector3(0.95, 0.36, 0.22), Vector3(1.0, 0.03, 0.32)]
	for i: int in stations.size() - 1:
		var s0: Vector3 = stations[i]
		var s1: Vector3 = stations[i + 1]
		var z0: float = length * (0.5 - s0.x)
		var z1: float = length * (0.5 - s1.x)
		for side: float in [-1.0, 1.0]:
			# La línea de flotación es más estrecha que la borda en la proa: así se inclina hacia fuera
			var low0: Vector3 = Vector3(side * width * 0.5 * s0.y * lerpf(1.0, s0.y, 0.55), y0, z0 + s0.z * height * 0.9)
			var low1: Vector3 = Vector3(side * width * 0.5 * s1.y * lerpf(1.0, s1.y, 0.55), y0, z1 + s1.z * height * 0.9)
			var top0: Vector3 = Vector3(side * width * 0.5 * s0.y, y0 + height * (1.0 + s0.z), z0)
			var top1: Vector3 = Vector3(side * width * 0.5 * s1.y, y0 + height * (1.0 + s1.z), z1)
			var f: float = clampf(low_height / height, 0.0, 1.0)
			var mid0: Vector3 = low0.lerp(top0, f)
			var mid1: Vector3 = low1.lerp(top1, f)
			var out: Vector3 = xf.basis * Vector3(side, 0.0, 0.0)
			quad(xf * low0, xf * low1, xf * mid1, xf * mid0, out, low_col, Kind.HULL)
			quad(xf * mid0, xf * mid1, xf * top1, xf * top0, out, col, Kind.HULL)
		var hw0: float = width * 0.5 * s0.y
		var hw1: float = width * 0.5 * s1.y
		var dy0: float = y0 + height * (0.90 + s0.z)
		var dy1: float = y0 + height * (0.90 + s1.z)
		quad(xf * Vector3(-hw0, dy0, z0), xf * Vector3(hw0, dy0, z0), xf * Vector3(hw1, dy1, z1), xf * Vector3(-hw1, dy1, z1), Vector3.UP, low_col * 0.6)
	var hw: float = width * 0.5 * stations[0].y
	var zs: float = length * 0.5
	quad(xf * Vector3(-hw, y0, zs), xf * Vector3(hw, y0, zs), xf * Vector3(hw, y0 + height * 1.06, zs), xf * Vector3(-hw, y0 + height * 1.06, zs), xf.basis * Vector3.BACK, col, Kind.HULL)


func is_empty() -> bool:
	return _v.is_empty()


## Crea el nodo con todo lo acumulado y lo cuelga de `parent`.
func commit(parent: Node3D, node_name: String, mat: Material, shadows: bool = false) -> MeshInstance3D:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _v
	arrays[Mesh.ARRAY_NORMAL] = _n
	arrays[Mesh.ARRAY_COLOR] = _c
	arrays[Mesh.ARRAY_TEX_UV] = _uv
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2
	arrays[Mesh.ARRAY_CUSTOM0] = _size
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, mat)
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = node_name
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node
