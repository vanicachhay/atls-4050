@tool
class_name Shapes
extends RefCounted

## Small helpers for building placeholder meshes from code (boxes, spheres, cylinders).
## Used for things that don't have a Blender model yet: the boss, the desk props, the pump bottle.


static func mat(color: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


static func box(parent: Node3D, size: Vector3, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return add(parent, mesh, pos, material)


static func cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, material: Material, bottom_radius := -1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius if bottom_radius < 0.0 else bottom_radius
	mesh.height = height
	return add(parent, mesh, pos, material)


static func sphere(parent: Node3D, radius: float, pos: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	return add(parent, mesh, pos, material)


static func add(parent: Node3D, mesh: Mesh, pos: Vector3, material: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	parent.add_child(mi)
	return mi


## Deletes the children a @tool script built last time, so editing a value in the inspector rebuilds cleanly.
static func clear(parent: Node) -> void:
	for c in parent.get_children():
		if c.owner == null:
			c.queue_free()


## Fits an imported prop to the requested longest dimension. Its base rests on the anchor.
static func place_prop(parent: Node3D, model: Node3D, prop_name: String, at: Vector3, extent: float, yaw := 0.0) -> Node3D:
	var bounds := AABB()
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		var local := Transform3D.IDENTITY
		var part: Node3D = mesh
		while part != model:
			local = part.transform * local
			part = part.get_parent_node_3d()
		var box: AABB = model.transform * local * mesh.get_aabb()
		bounds = box if bounds == AABB() else bounds.merge(box)

	var longest := maxf(maxf(bounds.size.x, bounds.size.y), bounds.size.z)
	var factor := extent / maxf(longest, 0.0001)
	var bottom := bounds.get_center()
	bottom.y = bounds.position.y

	var anchor := Node3D.new()
	anchor.name = prop_name
	anchor.position = at
	anchor.rotation.y = yaw
	var fitted := Node3D.new()
	fitted.position = -bottom * factor
	fitted.scale = Vector3.ONE * factor
	anchor.add_child(fitted)
	fitted.add_child(model)
	parent.add_child(anchor)
	return anchor
