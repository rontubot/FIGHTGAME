class_name FogBeam
extends RefCounted
## Haz de lámpara sobre la niebla volumétrica: un foco estrecho que solo ilumina la niebla, no las superficies
## (`light_cull_mask = 0`). SettingsManager lo enciende cuando hay niebla real (calidad Alta) y oculta los conos falsos.


static func add(parent: Node3D, pos: Vector3, target: Vector3, angle_deg: float, color: Color, fog_energy: float) -> SpotLight3D:
	var beam: SpotLight3D = SpotLight3D.new()
	beam.name = "FogBeam"
	beam.light_color = color
	beam.light_energy = 1.0
	beam.light_volumetric_fog_energy = fog_energy
	beam.light_specular = 0.0
	beam.light_cull_mask = 0
	beam.shadow_enabled = false
	beam.spot_range = pos.distance_to(target) * 1.15
	beam.spot_angle = angle_deg
	beam.spot_attenuation = 1.0
	beam.spot_angle_attenuation = 0.8
	beam.distance_fade_enabled = true
	beam.distance_fade_begin = 34.0
	beam.distance_fade_length = 6.0
	beam.visible = false
	beam.add_to_group(&"fog_beam")
	parent.add_child(beam)
	var dir: Vector3 = (target - pos).normalized()
	beam.position = pos
	beam.basis = Basis.looking_at(dir, Vector3.RIGHT if absf(dir.y) > 0.98 else Vector3.UP)
	return beam
