class_name MeshMerge
extends RefCounted
## Une mallas quietas que comparten material para que cueste un dibujo por material (y no uno por pieza) en la cámara,
## en el espejo del suelo y en cada sombra. El aspecto no cambia.


## Sustituye `list` por mallas unidas bajo `parent`. `cell` (m, eje Z) las trocea para poder descartar lo que no se ve;
## 0 = sin trocear. Devuelve las mallas nuevas.
static func merge(list: Array[MeshInstance3D], parent: Node3D, cell: float = 0.0) -> Array[MeshInstance3D]:
	var groups: Dictionary[String, Array] = {}
	for mi: MeshInstance3D in list:
		var mat: Material = mi.get_active_material(0)
		if mi.mesh == null or mi.mesh.get_surface_count() != 1 or mat == null:
			continue
		var slot: int = floori(mi.global_position.z / cell) if cell > 0.0 else 0
		var key: String = "%d_%d_%d_%d" % [mat.get_instance_id(), slot, mi.cast_shadow, mi.layers]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(mi)
	var made: Array[MeshInstance3D] = []
	var to_parent: Transform3D = parent.global_transform.affine_inverse()
	for key: String in groups:
		var members: Array = groups[key]
		if members.size() < 2:
			made.append(members[0] as MeshInstance3D)
			continue
		var first: MeshInstance3D = members[0] as MeshInstance3D
		var st: SurfaceTool = SurfaceTool.new()
		for mi: MeshInstance3D in members:
			st.append_from(mi.mesh, 0, to_parent * mi.global_transform)
		var out: MeshInstance3D = MeshInstance3D.new()
		out.mesh = st.commit()
		out.mesh.surface_set_material(0, first.get_active_material(0))
		out.cast_shadow = first.cast_shadow
		out.layers = first.layers
		parent.add_child(out)
		out.name = "Merged_%d" % made.size()
		made.append(out)
		for mi: MeshInstance3D in members:
			mi.free()
	return made
