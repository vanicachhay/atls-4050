@tool
class_name Mirror
extends Node3D

## A real mirror: a second camera sits at the main camera's reflection behind the glass
## and renders what it sees onto the mirror. This is how you spot the boss coming
## while you're facing the window.
## Place it on the front of the mirror in the Blender model, facing into the room (blue arrow out).

@export var size := Vector2(0.6, 1.1):
	set(value):
		size = value
		if is_inside_tree():
			_build()
@export var resolution := 640   ## pixels tall
@export var show_frame := false ## add a dark frame (turn off if the model already has one)

var viewport: SubViewport
var cam: Camera3D


func _ready() -> void:
	_build()


func _build() -> void:
	Shapes.clear(self)
	viewport = null

	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_color = Color(0.92, 0.95, 0.97)
	if not Engine.is_editor_hint():
		viewport = SubViewport.new()
		viewport.size = Vector2i(int(resolution * size.x / size.y), resolution)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		viewport.msaa_3d = Viewport.MSAA_2X
		add_child(viewport)
		cam = Camera3D.new()
		cam.projection = Camera3D.PROJECTION_FRUSTUM
		viewport.add_child(cam)
		cam.current = true
		glass.albedo_texture = viewport.get_texture()
		glass.uv1_scale = Vector3(-1, 1, 1)   # mirrors flip left and right
		glass.uv1_offset = Vector3(1, 0, 0)
	else:
		glass.albedo_color = Color(0.75, 0.85, 0.95)   # just a silvery placeholder in the editor

	var quad := QuadMesh.new()
	quad.size = size
	var surface := Shapes.add(self, quad, Vector3.ZERO, glass)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if show_frame:
		var frame := Shapes.box(self, Vector3(size.x + 0.06, size.y + 0.06, 0.03), Vector3(0, 0, -0.017), Shapes.mat(Color("3a3530"), 0.4))
		frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(_delta: float) -> void:
	if viewport == null:
		return
	var main_cam := get_viewport().get_camera_3d()
	if main_cam == null:
		return
	# work in world units even if the mirror sits under a scaled parent
	var scale_xy := global_basis.get_scale()
	var world_size := Vector2(size.x * scale_xy.x, size.y * scale_xy.y)
	var t := global_transform.orthonormalized()
	var p := t.affine_inverse() * main_cam.global_position
	if p.z <= 0.01:
		return
	# Reflect the main camera through the mirror and look straight through the glass.
	var reflected := Vector3(p.x, p.y, -p.z)
	var b := Basis(-t.basis.x, t.basis.y, -t.basis.z)
	cam.global_transform = Transform3D(b, t * reflected)
	# Off-centre frustum whose near plane is exactly the mirror's rectangle.
	cam.set_frustum(world_size.y, Vector2(p.x, -p.y), p.z, 60.0)
