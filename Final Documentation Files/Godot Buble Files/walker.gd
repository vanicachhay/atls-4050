class_name Walker
extends Node3D

## Someone walking around the office: the boss, or a harmless coworker.
## Follows a route of stops; each stop can make them wait, face a direction and say something.
##
## A route stop is a Dictionary:
##   {"pos": Vector2(x, z), "wait": seconds, "face": radians, "say": "text"}
## Only "pos" is required.

const WALKING_SPEECH_HEIGHT := 2.15
const CAUGHT_SPEECH_HEIGHT := 2.50
const MUG := preload("res://art/office/coffee_mug.glb")
const EXCLAMATION := preload("res://art/office/exclamation_bubble.glb")

signal footstepped(at: Vector3)
signal finished

var is_boss := false
var floor_y := 0.0
var speed := 1.5
var route: Array = []
var stop_i := 0
var wait_t := 0.0
var active := false
var frozen := false
var phase := 0.0
var last_step_sign := 1.0

var body: Node3D
var leg_l: Node3D
var leg_r: Node3D
var arm_l: Node3D
var arm_r: Node3D
var speech: Label3D
var mark: Label3D
var caught_symbol: Node3D
var steps: AudioStreamPlayer3D


## look: {"shirt", "pants", "hair": Color, "tie", "glasses", "mug", "headphones": bool}
func setup(look: Dictionary, boss: bool) -> void:
	is_boss = boss
	visible = false
	_build_person(look)

	speech = Label3D.new()
	speech.position = Vector3(0, WALKING_SPEECH_HEIGHT, 0)
	speech.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	speech.no_depth_test = true
	speech.font_size = 64
	speech.pixel_size = 0.0035
	speech.outline_size = 18
	speech.modulate = Color("1d2433")
	speech.outline_modulate = Color.WHITE
	speech.visible = false
	add_child(speech)

	mark = Label3D.new()
	mark.position = Vector3(0, 2.45, 0)
	mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	mark.no_depth_test = true
	mark.font_size = 160
	mark.pixel_size = 0.004
	mark.outline_size = 24
	mark.outline_modulate = Color.BLACK
	mark.visible = false
	add_child(mark)
	if boss:
		caught_symbol = Shapes.place_prop(self, EXCLAMATION.instantiate(), "CaughtExclamation", Vector3(0, 1.89, 0), 0.45)
		caught_symbol.hide()

	steps = AudioStreamPlayer3D.new()
	steps.stream = Sfx.get_stream("step")
	steps.unit_size = 4.0
	steps.max_distance = 26.0
	steps.volume_db = 6.0 if boss else 0.0
	steps.pitch_scale = 0.8 if boss else 1.25
	steps.position = Vector3(0, 0.1, 0)
	add_child(steps)


func _build_person(look: Dictionary) -> void:
	var skin := Shapes.mat(look.get("skin", Color("e8b896")), 0.7)
	var shirt := Shapes.mat(look.get("shirt", Color.WHITE), 0.8)
	var pants := Shapes.mat(look.get("pants", Color("2b2f3a")), 0.8)
	var hair := Shapes.mat(look.get("hair", Color("4a3020")), 0.9)
	var dark := Shapes.mat(Color("1b1b1f"), 0.5)
	var hip := 0.9

	body = Node3D.new()
	add_child(body)

	leg_l = _limb(body, Vector3(-0.1, hip, 0), Vector3(0.14, 0.9, 0.16), pants)
	leg_r = _limb(body, Vector3(0.1, hip, 0), Vector3(0.14, 0.9, 0.16), pants)
	for leg in [leg_l, leg_r]:
		Shapes.box(leg, Vector3(0.15, 0.06, 0.25), Vector3(0, -0.87, 0.04), dark)

	Shapes.box(body, Vector3(0.44, 0.62, 0.26), Vector3(0, hip + 0.31, 0), shirt)
	Shapes.box(body, Vector3(0.45, 0.05, 0.27), Vector3(0, hip + 0.02, 0), dark)
	if look.get("tie", false):
		Shapes.box(body, Vector3(0.07, 0.42, 0.012), Vector3(0, hip + 0.36, 0.135), Shapes.mat(Color("c8202f"), 0.5))
		Shapes.box(body, Vector3(0.08, 0.06, 0.02), Vector3(0, hip + 0.58, 0.135), Shapes.mat(Color("a01826"), 0.5))

	arm_l = _limb(body, Vector3(-0.28, hip + 0.58, 0), Vector3(0.1, 0.6, 0.11), shirt)
	arm_r = _limb(body, Vector3(0.28, hip + 0.58, 0), Vector3(0.1, 0.6, 0.11), shirt)
	for arm in [arm_l, arm_r]:
		Shapes.sphere(arm, 0.055, Vector3(0, -0.63, 0), skin)
	if look.get("mug", false):
		Shapes.place_prop(arm_r, MUG.instantiate(), "BossMug", Vector3(0, -0.70, 0.075), 0.14, PI / 2.0)

	if look.get("badge", false):
		Shapes.box(body, Vector3(0.08, 0.1, 0.018), Vector3(0.13, hip + 0.44, 0.138), Shapes.mat(Color("fcf0cd")))
	if look.get("folder", false):
		Shapes.box(arm_r, Vector3(0.17, 0.24, 0.04), Vector3(0, -0.53, 0.09), Shapes.mat(Color("c5a76d")))

	Shapes.cylinder(body, 0.05, 0.08, Vector3(0, hip + 0.66, 0), skin)
	var head_y := hip + 0.82
	var head := Shapes.sphere(body, 0.13, Vector3(0, head_y, 0), skin)
	head.scale = Vector3(1, 1.12, 1)
	var hair_cap := MeshInstance3D.new()
	var cap_mesh := SphereMesh.new()
	cap_mesh.radius = 0.138
	cap_mesh.height = 0.276
	cap_mesh.is_hemisphere = true
	hair_cap.mesh = cap_mesh
	hair_cap.material_override = hair
	hair_cap.position = Vector3(0, head_y + 0.02, -0.01)
	hair_cap.rotation.x = PI   # the hemisphere mesh is the bottom half; flip it onto the top of the head
	body.add_child(hair_cap)
	if look.get("long_hair", false):
		var back := Shapes.sphere(body, 0.135, Vector3(0, head_y - 0.10, -0.07), hair)
		back.scale = Vector3(0.94, 1.5, 0.65)

	for side in [-1.0, 1.0]:
		Shapes.sphere(body, 0.016, Vector3(side * 0.045, head_y + 0.02, 0.12), dark)
		if look.get("glasses", false):
			var lens := MeshInstance3D.new()
			var torus := TorusMesh.new()
			torus.inner_radius = 0.022
			torus.outer_radius = 0.028
			lens.mesh = torus
			lens.material_override = dark
			lens.rotation.x = PI / 2.0
			lens.position = Vector3(side * 0.048, head_y + 0.02, 0.135)
			body.add_child(lens)
	Shapes.box(body, Vector3(0.06, 0.012, 0.01), Vector3(0, head_y - 0.06, 0.125), dark)

	if look.get("headphones", false):
		var band := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.135
		torus.outer_radius = 0.155
		band.mesh = torus
		band.material_override = dark
		band.rotation.z = PI / 2.0
		band.position = Vector3(0, head_y + 0.01, 0)
		body.add_child(band)
		for side in [-1.0, 1.0]:
			var cup := Shapes.cylinder(body, 0.05, 0.04, Vector3(side * 0.14, head_y, 0), Shapes.mat(Color("ff5fa2"), 0.4))
			cup.rotation.z = PI / 2.0


## A limb that swings from its top end.
func _limb(parent: Node3D, pivot: Vector3, size: Vector3, material: Material) -> Node3D:
	var joint := Node3D.new()
	joint.position = pivot
	parent.add_child(joint)
	Shapes.box(joint, size, Vector3(0, -size.y / 2.0, 0), material)
	return joint


func start(start_pos: Vector2, stops: Array, walk_speed: float) -> void:
	route = stops
	stop_i = 0
	wait_t = 0.0
	speed = walk_speed
	active = true
	frozen = false
	visible = true
	phase = 0.0
	position = Vector3(start_pos.x, floor_y, start_pos.y)
	speech.position.y = WALKING_SPEECH_HEIGHT
	speech.visible = false
	mark.hide()
	if caught_symbol:
		caught_symbol.hide()


## Out walking around (not waiting off-screen, and hasn't caught you yet).
func is_patrolling() -> bool:
	return active and not frozen


## The boss caught you: stop, stare at you, exclamation mark.
func catch_player(player_pos: Vector3, show_alert: bool) -> void:
	frozen = true
	var to := player_pos - global_position
	rotation.y = atan2(to.x, to.z)
	mark.hide()
	if caught_symbol and show_alert:
		caught_symbol.show()
		speech.position.y = CAUGHT_SPEECH_HEIGHT
	say(["My office. NOW.", "AHAH! BUSTED", "Is that... BUBBLES?!","bro are we serious rn","You think you can have fun here?","bro what the hell","nice try pal","get a load of this guy"].pick_random())


## 0 = not suspicious, 1 = about to catch you. Shows a growing "?" over his head.
func set_suspicion(amount: float) -> void:
	if frozen:
		return
	mark.visible = amount > 0.05
	mark.text = "?"
	mark.modulate = Color("ffd23b")
	mark.scale = Vector3.ONE * (0.5 + amount * 0.8)


func say(text: String) -> void:
	speech.text = text
	speech.visible = not text.is_empty()


func _process(delta: float) -> void:
	if not active:
		return
	if frozen:
		_relax(delta)
		return

	var stop: Dictionary = route[stop_i]
	if wait_t > 0.0:
		wait_t -= delta
		rotation.y = rotate_toward(rotation.y, stop.get("face", rotation.y), delta * 5.0)
		_relax(delta)
		if wait_t <= 0.0:
			speech.visible = false
			_next_stop()
		return

	var here := Vector2(position.x, position.z)
	var target: Vector2 = stop["pos"]
	var to := target - here
	var dist := to.length()
	if dist < 0.05:
		var wait: float = stop.get("wait", 0.0)
		if wait > 0.0:
			wait_t = wait
			say(stop.get("say", ""))
		else:
			_next_stop()
		return

	here += to / dist * minf(dist, speed * delta)
	position = Vector3(here.x, floor_y, here.y)
	rotation.y = rotate_toward(rotation.y, atan2(to.x, to.y), delta * 8.0)

	phase += delta * speed * 4.2
	var s := sin(phase)
	leg_l.rotation.x = s * 0.5
	leg_r.rotation.x = -s * 0.5
	arm_l.rotation.x = -s * 0.4
	arm_r.rotation.x = s * 0.15 - 0.3   # holding the mug out a bit
	body.position.y = absf(cos(phase)) * 0.03
	if signf(s) != last_step_sign:
		last_step_sign = signf(s)
		steps.pitch_scale = (0.8 if is_boss else 1.25) * randf_range(0.93, 1.07)
		steps.play()
		if is_boss:
			footstepped.emit(global_position)


func _relax(delta: float) -> void:
	for limb in [leg_l, leg_r, arm_l]:
		limb.rotation.x = lerpf(limb.rotation.x, 0.0, delta * 8.0)
	arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.5, delta * 4.0)
	body.position.y = lerpf(body.position.y, 0.0, delta * 8.0)


func _next_stop() -> void:
	stop_i += 1
	if stop_i >= route.size():
		active = false
		visible = false
		mark.visible = false
		finished.emit()
