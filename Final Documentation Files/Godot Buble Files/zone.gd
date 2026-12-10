@tool
class_name Zone
extends Node3D

## A box-shaped area the game logic checks against, e.g. "the window opening" or
## "where the boss can see into the cubicle". It shows as a see-through coloured box
## in the editor so you can move and resize it to fit the Blender model; it's invisible in game.
## Use position / rotation to place it and `size` to resize it (keep the node's scale at 1).

@export var size := Vector3.ONE:
	set(value):
		size = value
		_update_preview()
@export var color := Color(0.3, 0.7, 1.0, 0.25):
	set(value):
		color = value
		_update_preview()

var _preview: MeshInstance3D


func _ready() -> void:
	_update_preview()


## True if `point` (in world space) is inside the box, shrunk by `margin` on each side.
func contains(point: Vector3, margin := Vector3.ZERO) -> bool:
	var p := global_transform.affine_inverse() * point
	var half := size / 2.0 - margin
	return absf(p.x) <= half.x and absf(p.y) <= half.y and absf(p.z) <= half.z


func _update_preview() -> void:
	if not is_inside_tree():
		return
	if not Engine.is_editor_hint():
		if _preview:
			_preview.queue_free()
			_preview = null
		return
	if _preview == null:
		_preview = MeshInstance3D.new()
		_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_preview)
	var mesh := BoxMesh.new()
	mesh.size = size
	_preview.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = true
	_preview.material_override = m
