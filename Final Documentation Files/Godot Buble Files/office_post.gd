extends CanvasLayer

## Lightweight screen effect. UI and hand art are drawn afterward and remain readable.
@export var enabled := true
@export_range(0.5, 1.2) var brightness := 0.92
@export_range(0.0, 1.2) var saturation := 0.86
@export_range(0.0, 0.8) var vignette := 0.23
@export_range(0.0, 2.0) var softness := 0.4
@export_range(0.0, 16.0) var turn_blur_strength := 7.0
@export var camera: Camera3D

var effect: ColorRect
var shader_material: ShaderMaterial
var previous_rotation := Vector2.ZERO
var motion := Vector2.ZERO

func _ready() -> void:
	layer = 0
	effect = ColorRect.new()
	effect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shader_material = ShaderMaterial.new()
	shader_material.shader = preload("res://shaders/office_post.gdshader")
	effect.material = shader_material
	add_child(effect)
	if camera:
		previous_rotation = Vector2(camera.rotation.y, camera.rotation.x)
	# Sample after the game has set this frame's camera rotation.
	process_priority = 10

func _process(delta: float) -> void:
	effect.visible = enabled
	if camera:
		var current := Vector2(camera.rotation.y, camera.rotation.x)
		var velocity := Vector2(angle_difference(previous_rotation.x, current.x), angle_difference(previous_rotation.y, current.y)) / maxf(delta, 0.001)
		previous_rotation = current
		var target := Vector2(-velocity.x, velocity.y).limit_length(3.0) * turn_blur_strength / 3.0
		motion = motion.lerp(target, 1.0 - exp(-delta * 18.0))
	shader_material.set_shader_parameter("brightness", brightness)
	shader_material.set_shader_parameter("saturation", saturation)
	shader_material.set_shader_parameter("vignette", vignette)
	shader_material.set_shader_parameter("softness", softness)
	shader_material.set_shader_parameter("motion_pixels", motion)
