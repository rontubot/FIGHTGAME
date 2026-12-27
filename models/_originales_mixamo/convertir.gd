extends SceneTree
## FBX de Mixamo -> GLB ligero: quita piezas, repinta ropa, añade chaleco/delantal, texturas <=1024.
## Uso: godot --headless --path . -s convert.gd -- <personaje> <carpeta_fbx> <carpeta_salida>
const TEX := 1024
var n1 := FastNoiseLite.new()
var n2 := FastNoiseLite.new()
var who: String
var skel: Skeleton3D
const CFG := {
	"james": {"src": "Ch06_nonPBR", "rough": 0.74},
	"adam": {"src": "Ch08_nonPBR", "rough": 0.84, "rename": {"Ch08_Beard": "Ch08_Hair_Beard"}},
	"brian": {"src": "Ch01_nonPBR", "rough": 0.82},
	"alex": {"src": "alex", "rough": 0.70},
	"brute": {"src": "Brute", "rough": 0.72, "scale": 0.843, "drop": ["BattleAxe_GEO"],
		"rename": {"MaleBruteA_Moustaches": "MaleBruteA_Hair_Moustache", "MaleBruteA_Bottoms": "MaleBruteA_Pants"}},
	"chad": {"src": "chad", "rough": 0.80},
	"joe": {"src": "joe", "rough": 0.66},
}
func _init() -> void:
	var a := OS.get_cmdline_user_args()
	who = a[0]
	n1.seed = 7; n1.frequency = 6.0; n1.fractal_octaves = 4
	n2.seed = 21; n2.frequency = 28.0; n2.fractal_octaves = 3
	var c: Dictionary = CFG[who]
	var d := FBXDocument.new(); var s := FBXState.new()
	if d.append_from_file("%s/%s.fbx" % [a[1], c["src"]], s) != OK: quit(1); return
	var root: Node = d.generate_scene(s)
	root.name = who
	for x in root.find_children("*", "AnimationPlayer", true, false): x.get_parent().remove_child(x); x.free()
	skel = root.find_children("*", "Skeleton3D", true, false)[0]
	var meshes: Array = root.find_children("*", "MeshInstance3D", true, false)
	for m: MeshInstance3D in meshes.duplicate():
		if String(m.name) in c.get("drop", []): meshes.erase(m); m.get_parent().remove_child(m); m.free()
	for x in root.get_children():
		if x is Node3D and x.get_child_count() == 0 and not (x is Skeleton3D): root.remove_child(x); x.free()
	if c.has("scale"): _scale(float(c["scale"]), meshes)
	_paint(meshes)
	_materials(meshes, float(c["rough"]))
	if who == "brute": _garment(_piece(meshes, "MaleBruteA_Body"), "Vest_Leather", _vest_fields(), 0.013, _vest_tex())
	if who == "chad":
		_garment(_piece(meshes, "Ch16_Shirt"), "Apron_Top_Cloth", _apron_top(), 0.009, _apron_tex())
		_garment(_piece(meshes, "Ch16_Shirt"), "Apron_Strap_Cloth", _apron_strap(), 0.010, _apron_tex())
		_garment(_piece(meshes, "Ch16_Pants"), "Apron_Legs_Cloth", _apron_legs(), 0.011, _apron_tex())
	# Sin peso de piel, el exportador descarta los huesos de las puntas (HeadTop_End, dedos): se registran a mano
	var all_binds := {}
	for m: MeshInstance3D in meshes:
		if m.skin: for i in m.skin.get_bind_count(): all_binds[_bind_bone(m.skin, i)] = true
	var sk0: Skin = (meshes[0] as MeshInstance3D).skin
	if all_binds.size() < 60:
		for b in skel.get_bone_count():
			if not all_binds.has(b): sk0.add_named_bind(skel.get_bone_name(b), skel.get_bone_global_rest(b).affine_inverse())
	for m: MeshInstance3D in meshes:
		var r: Dictionary = c.get("rename", {})
		if r.has(String(m.name)): m.name = r[String(m.name)]
	var g := GLTFDocument.new(); g.image_format = "Lossy WebP"; g.lossy_quality = 0.92
	var gs := GLTFState.new()
	g.append_from_scene(root, gs)
	print(who, " -> ", g.write_to_filesystem(gs, "%s/%s.glb" % [a[2], who]))
	quit()
func _bind_bone(s: Skin, i: int) -> int:
	var n := s.get_bind_name(i)
	return skel.find_bone(n) if n != &"" else s.get_bind_bone(i)
func _piece(ms: Array, n: String) -> MeshInstance3D:
	for m: MeshInstance3D in ms: if String(m.name) == n: return m
	return null
func _scale(k: float, ms: Array) -> void:
	for b in skel.get_bone_count():
		var r := skel.get_bone_rest(b); r.origin *= k; skel.set_bone_rest(b, r)
		skel.set_bone_pose_position(b, skel.get_bone_pose_position(b) * k)
	var done := {}
	for m: MeshInstance3D in ms:
		if m.skin and not done.has(m.skin):
			done[m.skin] = true
			for i in m.skin.get_bind_count():
				var t := m.skin.get_bind_pose(i); t.origin *= k; m.skin.set_bind_pose(i, t)
		var src := m.mesh as ArrayMesh; var am := ArrayMesh.new()
		for i in src.get_surface_count():
			var ar := src.surface_get_arrays(i); var v: PackedVector3Array = ar[Mesh.ARRAY_VERTEX]
			for j in v.size(): v[j] *= k
			ar[Mesh.ARRAY_VERTEX] = v
			if ar[Mesh.ARRAY_INDEX] == null or (ar[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty(): ar[Mesh.ARRAY_INDEX] = null
			for q in ar.size(): if ar[q] != null and ar[q].is_empty(): ar[q] = null
			for q in range(Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM3 + 1): ar[q] = null
			var nw: int = (ar[Mesh.ARRAY_WEIGHTS] as PackedFloat32Array).size() / v.size()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ar, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if nw == 8 else 0)
			am.surface_set_material(i, src.surface_get_material(i))
		m.mesh = am
# ---------- pintura ----------
func _lum(c: Color) -> float: return c.r * 0.3 + c.g * 0.59 + c.b * 0.11
func _tint(c: Color, t: Color, ref: float) -> Color:
	var l := clampf(_lum(c) / ref, 0.0, 1.35); return Color(t.r * l, t.g * l, t.b * l, c.a)
func _grime(c: Color, p: Vector3, amt: float) -> Color:
	var g := smoothstep(0.05, 0.55, n1.get_noise_3dv(p) + n2.get_noise_3dv(p) * 0.35 + (0.25 if p.y < 0.35 else 0.0)) * amt
	return c.lerp(Color(0.13, 0.10, 0.07, c.a), g)
func _blood(c: Color, p: Vector3, amt: float) -> Color:
	var f := smoothstep(-0.02, 0.06, p.z)
	var b := n1.get_noise_3dv(p * 1.3 + Vector3(9, 3, 1)) + n2.get_noise_3dv(p * 0.9) * 0.55
	var k := smoothstep(0.20, 0.30, b + amt - 0.35) * f
	return c.lerp(Color(0.21, 0.018, 0.015, c.a), k * 0.88)
func _px(m: String, c: Color, p: Vector3) -> Color:
	match m:
		"Ch08_Hoodie": return _grime(_tint(c, Color(0.27, 0.29, 0.23), 0.78), p, 0.55)
		"Ch08_Pants": return _grime(_tint(c, Color(0.17, 0.17, 0.19), 0.78), p, 0.6)
		"Ch01_Shirt": return _grime(_tint(c, Color(0.36, 0.075, 0.07), 0.80), p, 0.55)
		"Ch01_Pants": return _grime(Color(c.r * 0.72, c.g * 0.72, c.b * 0.74, c.a), p, 0.5)
		"Ch16_Shirt": return _blood(_grime(_tint(c, Color(0.70, 0.67, 0.60), 0.66), p, 0.45), p, 0.42)
		"Ch16_Pants": return _blood(_grime(_tint(c, Color(0.60, 0.58, 0.52), 0.66), p, 0.5), p, 0.36)
		"Ch16_Cap": return _grime(_tint(c, Color(0.70, 0.67, 0.60), 0.62), p, 0.5)
		"Ch16_Mask": return _blood(_grime(_tint(c, Color(0.66, 0.64, 0.58), 0.78), p * 1.7, 0.4), p * 1.7, 0.38)
		"Ch33_Suit", "Ch33_Pants":
			var t := _tint(c, Color(0.075, 0.075, 0.085), 0.15 if m == "Ch33_Suit" else 0.24)
			var s := absf(fposmod(p.x * (1.0 if absf(p.x) < 0.24 else 0.0) + (p.y if absf(p.x) >= 0.24 else 0.0), 0.022) - 0.011)
			return t.lerp(Color(0.30, 0.30, 0.33, c.a), smoothstep(0.0016, 0.0006, s) * 0.55)
		"Ch33_Tie": return Color(0.40, 0.03, 0.04, c.a)
		"MaleBruteA_Bottoms": return _grime(_tint(c, Color(0.13, 0.125, 0.13), 0.30), p, 0.4)
		"MaleBruteA_Shoes": return _grime(_tint(c, Color(0.10, 0.085, 0.075), 0.30), p, 0.35)
		"Ch33_Shoes": return _tint(c, Color(0.05, 0.04, 0.035), 0.2)
	return c
const PAINTED := ["Ch08_Hoodie", "Ch08_Pants", "Ch01_Shirt", "Ch01_Pants", "Ch16_Shirt", "Ch16_Pants", "Ch16_Cap", "Ch16_Mask", "Ch33_Suit", "Ch33_Pants", "Ch33_Tie", "Ch33_Shoes", "MaleBruteA_Bottoms", "MaleBruteA_Shoes"]
var _img := {} # textura origen -> Image reducida
var _tex := {}
func _small(t: Texture2D) -> Image:
	if not _img.has(t):
		var im := t.get_image()
		if im.is_compressed(): im.decompress()
		im.clear_mipmaps()
		if im.get_width() > TEX: im.resize(TEX, TEX, Image.INTERPOLATE_LANCZOS)
		im.convert(Image.FORMAT_RGBA8); _img[t] = im
	return _img[t]
func _paint(ms: Array) -> void:
	for m: MeshInstance3D in ms:
		var nm := String(m.name)
		if not nm in PAINTED: continue
		for si in m.mesh.get_surface_count():
			var im := _small((m.mesh.surface_get_material(si) as StandardMaterial3D).albedo_texture)
			var src := im.duplicate() as Image
			var w := im.get_width(); var ar := m.mesh.surface_get_arrays(si)
			var v: PackedVector3Array = ar[Mesh.ARRAY_VERTEX]; var uv: PackedVector2Array = ar[Mesh.ARRAY_TEX_UV]; var ix: PackedInt32Array = ar[Mesh.ARRAY_INDEX]
			for t in range(0, ix.size(), 3):
				var A := uv[ix[t]] * w; var B := uv[ix[t+1]] * w; var C := uv[ix[t+2]] * w
				var den := (B.y - C.y) * (A.x - C.x) + (C.x - B.x) * (A.y - C.y)
				if absf(den) < 0.0001: continue
				var mn := A.min(B).min(C).floor() - Vector2.ONE; var mx := A.max(B).max(C).ceil() + Vector2.ONE
				var pad := 1.5 * maxf(maxf(A.distance_to(B), B.distance_to(C)), C.distance_to(A)) / absf(den)
				for y in range(int(mn.y), int(mx.y) + 1):
					for x in range(int(mn.x), int(mx.x) + 1):
						var q := Vector2(x + 0.5, y + 0.5)
						var u := ((B.y - C.y) * (q.x - C.x) + (C.x - B.x) * (q.y - C.y)) / den
						var o := ((C.y - A.y) * (q.x - C.x) + (A.x - C.x) * (q.y - C.y)) / den
						if u < -pad or o < -pad or 1.0 - u - o < -pad: continue
						var p := v[ix[t]] * u + v[ix[t+1]] * o + v[ix[t+2]] * (1.0 - u - o)
						var X := posmod(x, w); var Y := posmod(y, w)
						im.set_pixel(X, Y, _px(nm, src.get_pixel(X, Y), p))
func _t(t: Texture2D, opaque: bool) -> Texture2D:
	var k := [t, opaque]
	if not _tex.has(k):
		var im := _small(t).duplicate() as Image
		if opaque: im.convert(Image.FORMAT_RGB8)
		var it := ImageTexture.create_from_image(im); it.resource_name = "%s_t%d" % [who, _tex.size()]; _tex[k] = it
	return _tex[k]
func _materials(ms: Array, rough: float) -> void:
	var made := {}
	for m: MeshInstance3D in ms:
		for si in m.mesh.get_surface_count():
			var o := m.mesh.surface_get_material(si) as StandardMaterial3D
			if not made.has(o):
				var n := StandardMaterial3D.new(); var low := (o.resource_name + String(m.name)).to_lower()
				var hair := low.contains("hair") or low.contains("lash") or low.contains("moustache")
				n.resource_name = o.resource_name + ("_hair" if low.contains("moustache") else "")
				n.albedo_color = Color.WHITE if o.albedo_texture else Color(0.62, 0.60, 0.55)
				if o.albedo_texture: n.albedo_texture = _t(o.albedo_texture, not hair)
				if o.normal_texture and not hair: n.normal_enabled = true; n.normal_texture = _t(o.normal_texture, true)
				n.roughness = rough if o.albedo_texture else 0.35; n.metallic = 0.0 if o.albedo_texture else 0.9
				if hair: n.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; n.alpha_scissor_threshold = 0.3; n.cull_mode = BaseMaterial3D.CULL_DISABLED
				made[o] = n
			m.mesh.surface_set_material(si, made[o])
# ---------- prendas sacadas del propio cuerpo ----------
func _vest_fields() -> Array: return [
	func(p: Vector3) -> float: return p.y - 1.078,
	func(p: Vector3) -> float: return (0.215 + maxf(0.0, 1.30 - p.y) * 0.8) - absf(p.x),
	func(p: Vector3) -> float: return Vector2(p.x, (p.z + 0.055) * 0.9).length() - 0.088 if p.y > 1.45 else 0.02,
	func(p: Vector3) -> float: return absf(p.x) - (0.045 + maxf(0.0, p.y - 1.25) * 0.16) if p.z > -0.03 else 0.02]
func _apron_top() -> Array: return [
	func(p: Vector3) -> float: return 1.37 - p.y,
	func(p: Vector3) -> float: return p.z - 0.015,
	func(p: Vector3) -> float: return 0.105 + maxf(0.0, 1.37 - p.y) * 0.22 - absf(p.x)]
func _apron_strap() -> Array: return [
	func(p: Vector3) -> float: return p.y - (1.35 if p.z > 0.0 else 1.12),
	func(p: Vector3) -> float: return 0.017 - absf(absf(p.x) - 0.088)]
func _apron_legs() -> Array: return [
	func(p: Vector3) -> float: return p.y - 0.60,
	func(p: Vector3) -> float: return p.z + 0.005,
	func(p: Vector3) -> float: return 0.20 - absf(p.x)]
func _mix(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var w := {}
	for k in a["w"]: w[k] = w.get(k, 0.0) + a["w"][k] * (1.0 - t)
	for k in b["w"]: w[k] = w.get(k, 0.0) + b["w"][k] * t
	return {"p": (a["p"] as Vector3).lerp(b["p"], t), "n": (a["n"] as Vector3).lerp(b["n"], t).normalized(), "w": w}
func _garment(src: MeshInstance3D, nm: String, fields: Array, off: float, tex: Array) -> void:
	var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for si in src.mesh.get_surface_count():
		if String(src.mesh.surface_get_material(si).resource_name).contains("Eye"): continue
		var ar := src.mesh.surface_get_arrays(si)
		var v: PackedVector3Array = ar[Mesh.ARRAY_VERTEX]; var nn: PackedVector3Array = ar[Mesh.ARRAY_NORMAL]; var ix: PackedInt32Array = ar[Mesh.ARRAY_INDEX]
		var bo: PackedInt32Array = ar[Mesh.ARRAY_BONES]; var we: PackedFloat32Array = ar[Mesh.ARRAY_WEIGHTS]; var per := bo.size() / v.size()
		var avg := {}
		for i in v.size(): var k := Vector3i((v[i] * 5000.0).round()); avg[k] = avg.get(k, Vector3.ZERO) + nn[i]
		for t in range(0, ix.size(), 3):
			var poly: Array = []
			for j in 3:
				var i := ix[t + j]; var w := {}
				for b in per: if we[i * per + b] > 0.0: w[bo[i * per + b]] = w.get(bo[i * per + b], 0.0) + we[i * per + b]
				poly.append({"p": v[i], "n": (avg[Vector3i((v[i] * 5000.0).round())] as Vector3).normalized(), "w": w})
			for f: Callable in fields:
				var o: Array = []
				for j in poly.size():
					var A: Dictionary = poly[j]; var B: Dictionary = poly[(j + 1) % poly.size()]
					var fa: float = f.call(A["p"]); var fb: float = f.call(B["p"])
					if fa >= 0.0: o.append(A)
					if (fa >= 0.0) != (fb >= 0.0): o.append(_mix(A, B, fa / (fa - fb)))
				poly = o
				if poly.size() < 3: break
			for j in range(1, poly.size() - 1):
				for side in 2:
					var tri := [poly[0], poly[j], poly[j + 1]] if side == 0 else [poly[0], poly[j + 1], poly[j]]
					var nz: float = poly[0]["n"].z + poly[j]["n"].z + poly[j + 1]["n"].z
					for q: Dictionary in tri: _emit(st, q, off if side == 0 else off * 0.45, 1.0 if side == 0 else -1.0, nz)
	st.index(); st.generate_tangents()
	var mi := MeshInstance3D.new(); mi.name = nm
	if tex.size() < 3:
		var nmat := StandardMaterial3D.new(); nmat.resource_name = who + "_cuero"; tex.append(nmat)
	var m: StandardMaterial3D = tex[2]
	m.albedo_texture = tex[0]; m.normal_enabled = true; m.normal_texture = tex[1]; m.roughness = 0.6
	st.set_material(m); mi.mesh = st.commit(); mi.skin = src.skin
	src.get_parent().add_child(mi); mi.owner = src.owner; mi.skeleton = src.skeleton
func _emit(st: SurfaceTool, q: Dictionary, off: float, sgn: float, nz: float) -> void:
	var ks: Array = q["w"].keys(); ks.sort_custom(func(a, b): return q["w"][a] > q["w"][b])
	var b := PackedInt32Array(); var w := PackedFloat32Array(); var tot := 0.0
	for i in 4: b.append(ks[i] if i < ks.size() else 0); w.append(q["w"][ks[i]] if i < ks.size() else 0.0); tot += w[i]
	for i in 4: w[i] /= tot
	var p: Vector3 = q["p"]; var n: Vector3 = q["n"]
	if who == "brute": off += 0.020 * clampf((1.18 - p.y) / 0.07, 0.0, 1.0) # el bajo cae por fuera del cinturón
	# mitad izquierda = espalda, mitad derecha = frente (proyección plana, 0.6 m por mitad)
	var u := (0.25 - p.x / 1.2) if nz < 0.0 else (0.75 + p.x / 1.2)
	st.set_uv(Vector2(u, (1.60 - p.y) / 1.2)); st.set_normal(n * sgn); st.set_bones(b); st.set_weights(w)
	st.add_vertex(p + n * off)
func _leather(col: Color, deco: Callable) -> Array:
	var im := Image.create(1024, 1024, false, Image.FORMAT_RGB8); var h := Image.create(1024, 1024, false, Image.FORMAT_RGB8)
	for y in 1024:
		for x in 1024:
			var P := Vector3(x, y, 0) / 1024.0
			var a := n2.get_noise_3dv(P * 4.0); var b := n1.get_noise_3dv(P * 1.5)
			var k := 1.0 + a * 0.35 + b * 0.5
			var g := clampf(0.5 + a * 0.35, 0, 1); h.set_pixel(x, y, Color(g, g, g))
			# metros sobre la prenda: x desde el centro de la mitad, y altura real
			var half := 0.25 if x < 512 else 0.75
			var mx := (x / 1024.0 - half) * 1.2 * (-1.0 if x < 512 else 1.0); var my := 1.60 - y / 1024.0 * 1.2
			im.set_pixel(x, y, deco.call(Color(col.r * k, col.g * k, col.b * k), Vector2(mx, my), x < 512))
	h.bump_map_to_normal_map(3.0); h.convert(Image.FORMAT_RGB8)
	var A := ImageTexture.create_from_image(im); A.resource_name = who + "_prenda"
	var B := ImageTexture.create_from_image(h); B.resource_name = who + "_prenda_n"
	return [A, B]
var _cache: Array = []
func _vest_tex() -> Array:
	# Parche de la espalda: aro, dos bandas curvas y una cabeza de perro
	var head := PackedVector2Array([Vector2(-0.050,0.062),Vector2(-0.030,0.030),Vector2(0,0.036),Vector2(0.030,0.030),Vector2(0.050,0.062),Vector2(0.052,0.005),Vector2(0.030,-0.022),Vector2(0.020,-0.056),Vector2(0,-0.064),Vector2(-0.020,-0.056),Vector2(-0.030,-0.022),Vector2(-0.052,0.005)])
	return _leather(Color(0.060, 0.052, 0.048), func(c: Color, p: Vector2, back: bool) -> Color:
		var bone := Color(0.62, 0.57, 0.46)
		if back:
			var q := p - Vector2(0, 1.295); var r := q.length()
			if Geometry2D.is_point_in_polygon(q, head):
				var eye := Vector2(absf(q.x) - 0.020, q.y - 0.006); eye.y -= eye.x * 0.5
				if absf(eye.x) < 0.010 and absf(eye.y) < 0.005: return Color(0.55, 0.03, 0.02)
				if Vector2(q.x, (q.y + 0.050) * 1.6).length() < 0.012: return Color(0.05, 0.04, 0.04)
				return bone * (0.85 + c.r * 2.0)
			if absf(r - 0.088) < 0.005: return bone
			if absf(r - 0.125) < 0.017 and absf(q.y) > 0.055: return Color(0.42, 0.035, 0.03) if absf(r - 0.125) < 0.013 else bone
		else:
			if absf(p.x - 0.12) < 0.034 and absf(p.y - 1.36) < 0.015: return bone if absf(p.x - 0.12) > 0.030 or absf(p.y - 1.36) > 0.011 else Color(0.42, 0.035, 0.03)
		return c)
func _apron_tex() -> Array:
	if _cache.is_empty():
		_cache = _leather(Color(0.20, 0.115, 0.065), func(c: Color, p: Vector2, _b: bool) -> Color:
			var P := Vector3(p.x, p.y, 0.2)
			return _blood(c, P * 1.2, 0.47))
	return _cache
