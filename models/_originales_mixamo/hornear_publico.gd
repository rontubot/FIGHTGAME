extends SceneTree
## Hornea el público de la jaula: posa cada pandillero, simplifica la malla y guarda en CUSTOM0
## el desplazamiento hasta la postura de celebración. Salida: models/crowd/publico_*.res
## Uso: godot --headless --path . -s models/_originales_mixamo/hornear_publico.gd -- <modelo.glb> <salida.res> <pose> <tris>
var skel: Skeleton3D
func _init() -> void: _run.call_deferred()
func _bone(suffix: String) -> int:
	for i in skel.get_bone_count():
		if skel.get_bone_name(i).ends_with(suffix): return i
	return -1
func _turn(suffix: String, axis: Vector3, deg: float) -> void:
	var b := _bone(suffix)
	if b < 0: print("SIN HUESO ", suffix); return
	var g := skel.get_bone_global_pose(b).basis.orthonormalized()
	var p := skel.get_bone_parent(b)
	var pg := skel.get_bone_global_pose(p).basis.orthonormalized() if p >= 0 else Basis()
	skel.set_bone_pose_rotation(b, (pg.inverse() * Basis(axis, deg_to_rad(deg)) * g).get_rotation_quaternion())
## up_l/up_r: 0 = manos al pecho, 1 = brazo en alto
func _pose(up_l: float, up_r: float, lean: float) -> void:
	skel.reset_bone_poses()
	_turn("Spine", Vector3.RIGHT, lean)
	for s: Array in [["Left", 1.0, up_l], ["Right", -1.0, up_r]]:
		var sg: float = s[1]; var u: float = s[2]
		_turn(s[0] + "Arm", Vector3.BACK, sg * lerpf(-62.0, 58.0, u))
		_turn(s[0] + "Arm", Vector3.RIGHT, lerpf(-22.0, 6.0, u))
		_turn(s[0] + "ForeArm", Vector3.RIGHT, lerpf(-95.0, -8.0, u))
		_turn(s[0] + "ForeArm", Vector3.UP, sg * lerpf(-34.0, 0.0, u))
		_turn(s[0] + "ForeArm", Vector3.BACK, sg * lerpf(0.0, 22.0, u))
func _skin(mi: MeshInstance3D, arr: Array, normals: bool) -> PackedVector3Array:
	var src: PackedVector3Array = arr[Mesh.ARRAY_NORMAL if normals else Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]; var w: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var n := bones.size() / src.size()
	var sk := mi.skin; var mats: Array[Transform3D] = []
	for i in sk.get_bind_count():
		var b := sk.get_bind_bone(i)
		if b < 0: b = skel.find_bone(sk.get_bind_name(i))
		mats.append(skel.global_transform * skel.get_bone_global_pose(b) * sk.get_bind_pose(i))
	var out := PackedVector3Array(); out.resize(src.size())
	for v in src.size():
		var acc := Vector3.ZERO; var tw := 0.0
		for k in n:
			var ww := w[v * n + k]
			if ww <= 0.0: continue
			tw += ww
			acc += (mats[bones[v * n + k]].basis * src[v] if normals else mats[bones[v * n + k]] * src[v]) * ww
		acc /= maxf(tw, 0.0001)
		out[v] = acc.normalized() if normals else acc
	return out
func _run() -> void:
	var a := OS.get_cmdline_user_args()
	var node: Node3D = (load(a[0]) as PackedScene).instantiate(); root.add_child(node)
	skel = node.find_children("*", "Skeleton3D", true, false)[0]
	var up: Array = {"ambos": [1.0, 0.92], "puno": [0.12, 1.0], "abierto": [0.80, 0.80]}[a[2]]
	var total := 0; var parts: Array = []
	for mi: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			total += idx.size() / 3
			var mat: Material = mi.get_active_material(s)
			parts.append([mi, arr, mat])
	var goal := float(a[3]); var out := ArrayMesh.new(); var kept := 0
	for p: Array in parts:
		var mi: MeshInstance3D = p[0]; var arr: Array = p[1]
		var bm := p[2] as BaseMaterial3D
		if bm != null and bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and String(mi.name).to_lower().contains("lash"): continue
		_pose(0.0, 0.0, 5.0); var calm := _skin(mi, arr, false); var nrm := _skin(mi, arr, true)
		_pose(up[0], up[1], -4.0); var cheer := _skin(mi, arr, false)
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var target := int(maxf(60.0, goal * (idx.size() / 3.0) / total)) * 3
		var im := ImporterMesh.new(); var base := []; base.resize(Mesh.ARRAY_MAX)
		base[Mesh.ARRAY_VERTEX] = calm; base[Mesh.ARRAY_NORMAL] = nrm; base[Mesh.ARRAY_TEX_UV] = arr[Mesh.ARRAY_TEX_UV]; base[Mesh.ARRAY_INDEX] = idx
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, base)
		im.generate_lods(60.0, 60.0, [])
		var best := idx
		for l in im.get_surface_lod_count(0):
			var li := im.get_surface_lod_indices(0, l)
			if absi(li.size() - target) < absi(best.size() - target): best = li
		var remap := {}; var fv := PackedVector3Array(); var fn := PackedVector3Array(); var fu := PackedVector2Array(); var fc := PackedFloat32Array(); var fi := PackedInt32Array()
		var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
		for i in best:
			if not remap.has(i):
				remap[i] = fv.size(); fv.append(calm[i]); fn.append(nrm[i]); fu.append(uv[i])
				var d := cheer[i] - calm[i]; fc.append_array([d.x, d.y, d.z])
			fi.append(remap[i])
		var fa := []; fa.resize(Mesh.ARRAY_MAX)
		fa[Mesh.ARRAY_VERTEX] = fv; fa[Mesh.ARRAY_NORMAL] = fn; fa[Mesh.ARRAY_TEX_UV] = fu; fa[Mesh.ARRAY_CUSTOM0] = fc; fa[Mesh.ARRAY_INDEX] = fi
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, fa, [], {}, Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		var sm := ShaderMaterial.new(); sm.shader = load("res://shaders/crowd_spectator.gdshader")
		if bm != null:
			sm.set_shader_parameter("albedo_color", bm.albedo_color)
			if bm.albedo_texture != null: sm.set_shader_parameter("albedo_tex", bm.albedo_texture)
		out.surface_set_material(out.get_surface_count() - 1, sm)
		kept += fi.size() / 3
	out.custom_aabb = out.get_aabb().grow(0.6)
	print(a[1], " tris ", total, " -> ", kept, " superficies ", out.get_surface_count(), " caja ", out.get_aabb(), " err ", ResourceSaver.save(out, a[1]))
	quit()
