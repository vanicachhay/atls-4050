@tool
extends Node3D

## Local +Z is the display face; origin rests on the desktop.
const CLOCK := preload("res://art/office/digital_alarm_clock.glb")

var time_label: Label3D
var remaining_label: Label3D
var last_minute := -1

func _ready() -> void:
	Shapes.place_prop(self, CLOCK.instantiate(), "ClockModel", Vector3.ZERO, 0.30)
	# Cover the static numbers on the model's face with the running shift display.
	var display := StandardMaterial3D.new()
	display.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	display.albedo_color = Color("160b0c")
	var face := QuadMesh.new()
	face.size = Vector2(0.2335, 0.1085)
	Shapes.add(self, face, Vector3(0, 0.090, 0.044), display)
	time_label = _label(36, 0.001, Vector3(0, 0.110, 0.0455), Color("ff765e"))
	remaining_label = _label(19, 0.00074, Vector3(0, 0.068, 0.0455), Color("ffb69b"))
	set_shift_time(0.0, 120.0)

func _label(size: int, pixels: float, pos: Vector3, color: Color) -> Label3D:
	var label := Label3D.new()
	label.font_size = size
	label.pixel_size = pixels
	label.position = pos
	label.modulate = color
	label.outline_size = 0
	label.no_depth_test = false
	add_child(label)
	return label

func set_shift_time(elapsed: float, duration: float) -> void:
	var shift_minute := int(clampf(elapsed / maxf(duration, 0.001), 0.0, 1.0) * 480.0)
	if shift_minute == last_minute:
		return
	last_minute = shift_minute
	var minutes := 540 + shift_minute
	var hour := int(minutes / 60.0)
	var hour12 := hour if hour <= 12 else hour - 12
	time_label.text = "%d:%02d %s" % [hour12, minutes % 60, "AM" if hour < 12 else "PM"]
	var left := 480 - shift_minute
	remaining_label.text = "%dh %02dm TO 5 PM" % [int(left / 60.0), left % 60] if left > 0 else "SHIFT COMPLETE"
