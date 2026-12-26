class_name VistaHarvest
extends RefCounted
## Gathering rocks (and clearing plants where the ground is dug): hides the thing in its
## MultiMesh.


## Hides every copy (near, far, billboard) of the instance standing at `origin` (landscape
## space). Returns what it hid: mesh, material, transform, custom.
static func hide_instance(container: Node, kind: String, origin: Vector3) -> Dictionary:
	var found := {}
	var hidden := Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), origin - Vector3(0, 500, 0))
	for lod in container.get_children():
		if lod is VistaTreeLod:
			var f := (lod as VistaTreeLod).hide_at(kind, origin)
			if not f.is_empty() and found.is_empty():
				found = f
	for mmi in container.get_children():
		if not (mmi is MultiMeshInstance3D) or mmi.get_meta("kind", "") != kind:
			continue
		var mm: MultiMesh = mmi.multimesh
		if mm == null:
			continue
		if mmi.has_meta("data"):
			# the landscape keeps the instance data on the CPU side too
			var data: PackedFloat32Array = mmi.get_meta("data")
			for k in range(0, data.size(), 16):
				if absf(data[k + 3] - origin.x) < 0.05 and absf(data[k + 11] - origin.z) < 0.05 and absf(data[k + 7] - origin.y) < 0.05:
					if found.is_empty() and mmi.get_meta("near", false):
						var b := Basis(Vector3(data[k], data[k + 4], data[k + 8]), Vector3(data[k + 1], data[k + 5], data[k + 9]), Vector3(data[k + 2], data[k + 6], data[k + 10]))
						found = {"mesh": mm.mesh, "material": mmi.material_override, "xform": Transform3D(b, origin),
							"custom": Color(data[k + 12], data[k + 13], data[k + 14], data[k + 15])}
					mm.set_instance_transform(k / 16, hidden)
					break
			continue
		for i in mm.instance_count:
			var xf := mm.get_instance_transform(i)
			if xf.origin.distance_squared_to(origin) < 0.01:
				if found.is_empty() and mmi.get_meta("near", false):
					found = {"mesh": mm.mesh, "material": mmi.material_override, "xform": xf,
						"custom": mm.get_instance_custom_data(i) if mm.use_custom_data else Color()}
				mm.set_instance_transform(i, hidden)
				break
	return found
