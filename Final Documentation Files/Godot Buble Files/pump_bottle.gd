@tool
class_name PumpBottle
extends Node3D

## The refill jug on the window counter. The sight strip shows how much solution is left.

const LIQUID_HEIGHT := 0.19

var liquid: MeshInstance3D
var refill_anim := 0.0
var spout: MeshInstance3D


func _ready() -> void:
	Shapes.clear(self)
	var red := Shapes.mat(Color("ba172a"), 0.36)
	var dark_red := Shapes.mat(Color("691422"), 0.55)
	var cream := Shapes.mat(Color("fff1d8"), 0.75)
	Shapes.cylinder(self, 0.2, 0.33, Vector3(0, 0.165, 0), red)
	Shapes.cylinder(self, 0.125, 0.09, Vector3(0, 0.375, 0), red, 0.2)
	Shapes.cylinder(self, 0.095, 0.07, Vector3(0, 0.445, 0), dark_red)
	spout = Shapes.cylinder(self, 0.067, 0.005, Vector3(0, 0.482, 0), Shapes.mat(Color("46101a")))

	# Raised carry handle on the shoulder.
	var handle := MeshInstance3D.new()
	var grip := TorusMesh.new()
	grip.inner_radius = 0.046
	grip.outer_radius = 0.079
	handle.mesh = grip
	handle.material_override = red
	handle.position = Vector3(-0.12, 0.405, 0)
	handle.rotation.x = PI / 2.0
	add_child(handle)

	Shapes.box(self, Vector3(0.26, 0.125, 0.013), Vector3(0, 0.264, 0.207), cream)
	var label := Label3D.new()
	label.text = "CORPORATE\nTEARS"
	label.font_size = 41
	label.pixel_size = 0.00084
	label.modulate = Color("741222")
	label.outline_size = 0
	label.no_depth_test = false
	label.shaded = false
	label.position = Vector3(0, 0.263, 0.215)
	add_child(label)

	var gauge := Node3D.new()
	gauge.rotation.y = PI / 5.0
	add_child(gauge)
	Shapes.box(gauge, Vector3(0.031, LIQUID_HEIGHT + 0.014, 0.008), Vector3(0, 0.145, 0.2), dark_red)
	var solution := Shapes.mat(Color("7bdadd"), 0.4)
	liquid = Shapes.box(gauge, Vector3(0.018, 1.0, 0.006), Vector3(0, 0, 0.206), solution)
	show_juice(35.0)


func press() -> void:
	refill_anim = 1.0


func mouth_position() -> Vector3:
	return spout.global_position


func show_juice(amount: float) -> void:
	var height := LIQUID_HEIGHT * clampf(amount / 100.0, 0.0, 1.0)
	liquid.scale.y = maxf(height, 0.001)
	liquid.position.y = 0.05 + height / 2.0


func _process(delta: float) -> void:
	refill_anim = maxf(0.0, refill_anim - delta * 3.0)
	if spout:
		spout.scale.x = 1.0 - 0.18 * sin(refill_anim * PI)
		spout.scale.z = spout.scale.x
