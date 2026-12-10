@tool
class_name WorkDesk
extends Node3D

## The work side of the cubicle: desk, monitor, keyboard and clutter (placeholders until
## there's a Blender model for it). The real "work" happens on the physical controller
## (touching anything on the work side); the report and typing sounds respond to it.
##
## Place the node at the front edge of the desk top, in the middle, with the blue arrow
## pointing away from the chair.

@export var width := 1.8:
	set(value):
		width = value
		if is_inside_tree():
			_build()
@export var depth := 0.6:
	set(value):
		depth = value
		if is_inside_tree():
			_build()
@export var build_desk_top := true:   ## turn off once the Blender model has its own desk
	set(value):
		build_desk_top = value
		if is_inside_tree():
			_build()

const KEYBOARD := preload("res://art/office/keyboard.glb")
const PHONE := preload("res://art/office/cisco_phone_cp_6941.glb")
const MUG := preload("res://art/office/coffee_mug.glb")
const PAPERS := preload("res://art/office/paper_-_3mb.glb")
const STAPLER := preload("res://art/office/stapler.glb")

const TYPE_SPEED := 10.0                # report characters per second while working
const SHOWN_CHARS := 240                # how much of the report fits on the screen

const REPORT :=  "How did I get here? My wife gets to spend her days surrounded by children who scream, shit themselves, and eat glue. I work in corporate finance, where we expect those people to wear ties. She says I’m emotionally unavailable. That’s unfair. I’m available Monday through Friday, nine to five. She just needs to submit a ticket. I used to have dreams. Now I have dental coverage and a preferred brand of printer paper. Somewhere along the way, that became a personality.
Last Tuesday, management emailed us about burnout. There was a picture of a candle. They asked us to consider what fuels our flame, which felt threatening coming from people who keep reducing the fire exits to storage space.
The bubbles call to me.
Nothing ambitious. No side hustle. No pretentious podcast about rediscovering intimacy. I just want to blow.
I want to watch something escape this building without giving two weeks’ notice.
My manager is a divorced alcoholic who hates bubbles. This is a man who scheduled a meeting to discuss why we spend so much time near windows.
He stands behind my desk now, breathing like an aging monkey. I minimize the spreadsheet. Beneath it: another spreadsheet. We both seem reassured.
In my drawer, the bubble wand waits beside my antidepressants and a certificate recognizing five years of service.
Five years.
The certificate is printed crooked.
I dip the wand.
I'll let the bubbles guide me."
	


var sfx: Sfx
var key_timer := 0.0
var typed := 0.0
var screen_text: Label3D
var screen_title: Label3D
var monitor_screen: MeshInstance3D
var report_material: StandardMaterial3D
var messenger: DeskMessenger


func _ready() -> void:
	_build()


func _build() -> void:
	Shapes.clear(self)
	if build_desk_top:
		var wood := Shapes.mat(Color("cdb48f"), 0.6)
		Shapes.box(self, Vector3(width, 0.04, depth), Vector3(0, -0.02, depth / 2.0), wood)
		Shapes.box(self, Vector3(0.4, 0.7, depth - 0.05), Vector3(width / 2.0 - 0.25, -0.39, depth / 2.0), Shapes.mat(Color("6c6f75"), 0.5))
		Shapes.box(self, Vector3(width - 0.6, 0.45, 0.02), Vector3(-0.2, -0.3, depth - 0.03), Shapes.mat(Color("6c6f75"), 0.5))
	_build_monitor()
	_build_keyboard()
	_build_clutter()


func _build_monitor() -> void:
	var dark := Shapes.mat(Color("2a2c30"), 0.4)
	var z := depth - 0.14
	Shapes.box(self, Vector3(0.22, 0.015, 0.16), Vector3(-0.1, 0.008, z), dark)
	Shapes.box(self, Vector3(0.05, 0.22, 0.03), Vector3(-0.1, 0.12, z + 0.02), dark)
	Shapes.box(self, Vector3(0.66, 0.42, 0.04), Vector3(-0.1, 0.35, z), dark)

	report_material = StandardMaterial3D.new()
	report_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	report_material.albedo_color = Color("f4f7fb")
	var quad := QuadMesh.new()
	quad.size = Vector2(0.6, 0.36)
	monitor_screen = Shapes.add(self, quad, Vector3(-0.1, 0.35, z - 0.021), report_material)
	monitor_screen.rotation.y = PI   # face the chair

	screen_title = Label3D.new()
	screen_title.text = "I'm putting in my 2 weeks. F-You Todd."
	screen_title.font_size = 26
	screen_title.pixel_size = 0.0008
	screen_title.modulate = Color("000000ff")
	screen_title.outline_size = 0
	screen_title.position = Vector3(0, 0.155, 0.002)
	monitor_screen.add_child(screen_title)

	screen_text = Label3D.new()
	screen_text.font_size = 26
	screen_text.pixel_size = 0.0008
	screen_text.modulate = Color("1d2433")
	screen_text.outline_size = 0
	screen_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen_text.width = 680
	screen_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	screen_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	# Left-aligned text starts at this position, so move left by half its width to centre the block.
	screen_text.position = Vector3(-screen_text.width * screen_text.pixel_size / 2.0, 0.12, 0.002)
	monitor_screen.add_child(screen_text)
	_show_report()


func show_messenger(messages: Array[String], count: int) -> void:
	if not is_instance_valid(messenger):
		messenger = DeskMessenger.new()
		monitor_screen.add_child(messenger)
		monitor_screen.material_override = messenger.display_material
		screen_title.hide()
		screen_text.hide()
	messenger.show_messages(messages, count)


func close_messenger() -> void:
	if not is_instance_valid(messenger):
		return
	monitor_screen.material_override = report_material
	screen_title.show()
	screen_text.show()
	messenger.queue_free()
	messenger = null


func _build_keyboard() -> void:
	Shapes.place_prop(self, KEYBOARD.instantiate(), "Keyboard", Vector3(-0.1, 0, 0.17), 0.46, PI)

	# mouse and mousepad, on the chair's right
	Shapes.box(self, Vector3(0.22, 0.004, 0.18), Vector3(-0.55, 0.002, 0.18), Shapes.mat(Color("2f5d8a"), 1.0))
	var mouse := Shapes.sphere(self, 0.03, Vector3(-0.55, 0.016, 0.18), Shapes.mat(Color("d8d8dc"), 0.4))
	mouse.scale = Vector3(1.0, 0.55, 1.6)


func _build_clutter() -> void:
	var edge := width / 2.0
	Shapes.place_prop(self, MUG.instantiate(), "CoffeeMug", Vector3(-edge + 0.15, 0, 0.22), 0.14,  PI - deg_to_rad(40.0))
	var stack := PAPERS.instantiate() as Node3D
	# The supplied scene includes separate samples beside its central stack.
	stack.find_child("01_1_all_0").free()
	stack.find_child("02_3_all_0").free()
	Shapes.place_prop(self, stack, "Papers", Vector3(0.50, 0, 0.17), 0.22, -0.10)
	Shapes.place_prop(self, STAPLER.instantiate(), "Stapler", Vector3(0.29, 0, depth - 0.14), 0.14, -PI / 2.0)
	Shapes.place_prop(self, PHONE.instantiate(), "Phone", Vector3(edge - 0.18, 0, depth - 0.15), 0.21, PI + 0.9)
	# pen cup
	Shapes.cylinder(self, 0.04, 0.1, Vector3(-edge + 0.12, 0.05, depth - 0.1), Shapes.mat(Color("2f5d8a"), 0.5))
	for c in [Color("c8202f"), Color("1d2433"), Color("2d6a4f")]:
		var pen := Shapes.cylinder(self, 0.005, 0.15, Vector3(-edge + 0.12 + randf_range(-0.02, 0.02), 0.12, depth - 0.1 + randf_range(-0.02, 0.02)), Shapes.mat(c, 0.4))
		pen.rotation = Vector3(randf_range(-0.2, 0.2), 0, randf_range(-0.2, 0.2))



## Called every frame. `working` is true while the player is touching the work side.
func update_work(delta: float, working: bool) -> void:
	if working:
		typed += delta * TYPE_SPEED
		key_timer -= delta
		if key_timer <= 0.0:
			key_timer = randf_range(0.05, 0.11)
			if sfx:
				sfx.play("type", -14.0, randf_range(0.8, 1.3))
		_show_report()


func _show_report() -> void:
	var count := int(typed)
	var text := ""
	while text.length() < count:
		text += REPORT
	text = text.substr(0, count)
	if text.length() > SHOWN_CHARS:
		text = "..." + text.substr(text.length() - SHOWN_CHARS)
	screen_text.text = text + "|"
