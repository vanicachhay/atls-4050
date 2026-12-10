extends Node3D

## Bubble Blowing Game.
##
## You're stuck in your cubicle. Face the window to blow bubbles out of it for points;
## spin your chair round to the desk and look busy whenever the boss comes down the aisle.
## Watch the mirror and listen for footsteps. You're caught if the boss is close and:
##   - you're not facing the desk,
##   - there are still bubbles inside your cubicle, or
##   - you're facing the desk but not doing anything for too long.
## Survive until 5 PM.
##
## Testing from the command line (after "--"):
##   --play                skip the title, tutorial and messenger
##   --screenshot=path.png save a screenshot after a few seconds, then quit
##   --chair=180           start facing the desk (with --screenshot)
##   --bubbles             launch a few test bubbles (with --screenshot)
##   --boss=CheckIn        park the boss at that BossPath marker (with --screenshot)
##
## Everything you can see is in main.tscn: the Blender cubicle (Level/Cubicle), and markers and
## zones you can move in the editor (Chair, Mirror, PumpBottle, WorkDesk, the zones, BossPath).

enum State { TITLE, TUTORIAL, CHAT, PLAY, CAUGHT, WON }
enum Lesson { BLOW, REFILL, FLIP, BOSS, TYPE, COWORKER }
const PRACTICE_BUBBLE_RADIUS := 0.035
const PRACTICE_DIPS := 3
const PRACTICE_KEYSTROKES := 10

@export var day_length := 120.0        ## seconds from 9 AM to 5 PM
@export var catch_grace := 0.2         ## seconds the boss has to be in range before he notices anything
@export var suspicion_limit := 1.4     ## seconds of sitting at the desk doing nothing before he catches you
@export var facing_slack := 45.0       ## degrees either side that still count as facing the window / desk
@export var window_pitch := 0.06       ## radians the camera looks up while facing the window
@export var glance_amount := 0.2       ## how far the mouse can turn your head (keyboard play only)

const END_SCREEN_DELAY := 1.6   # seconds of the boss staring at you before the game-over screen
const INTRO_MESSAGES: Array[String] = [
	"9:00 AM. Fluorescent lights. Cramped cubicles. All your life choices led to this.",
	"I can make you forget that",
	"You yearn to blow bubbles",
	"Bubbles are love, Bubbles are life",
	"Blow bubbles or get fired trying.",
]

static var skip_title := false   # retries go straight into the tutorial

@onready var camera: Camera3D = %Camera
@onready var sfx: Sfx = %Sfx
@onready var bubbles: BubbleSystem = %Bubbles
@onready var desk: WorkDesk = %WorkDesk
@onready var patrol: Patrol = %Patrol
@onready var hud: Hud = %Hud
@onready var boss_sight: Zone = %BossSight
@onready var action_art: Control = %ActionArt

var state := State.TITLE
var clock := 0.0
var score := 0
var count := 0
var biggest := 0.0
var watch_t := 0.0
var suspicion := 0.0
var play_from_command_line := false
var lesson := Lesson.BLOW
var practice_dips := 0
var practice_keys := 0
var cutscene_walker: Walker
var message_count := 0
var camera_home: Vector3
var camera_transition := 0.0
var end_t := 0.0

var screenshot_path := ""
var screenshot_t := 0.0


func _ready() -> void:
	camera.current = true
	camera_home = camera.position
	patrol.boss.footstepped.connect(_on_boss_footstep)
	desk.sfx = sfx
	bubbles.setup(sfx)
	# Keep 3D bubbles, hide the old 3D wand model behind the 2D art.
	bubbles.wand.visible = false
	bubbles.scored.connect(_on_scored)
	bubbles.released.connect(_on_bubble_released)
	bubbles.splatted.connect(_on_splat)

	AltController.pumped.connect(_on_pumped)
	AltController.wand_shaken.connect(_on_wand_shaken)
	AltController.work_key_pressed.connect(_on_work_key_pressed)
	AltController.reset_chair()
	_read_test_args()

	if play_from_command_line:
		_start_play()
	elif skip_title:
		_start_tutorial()
	else:
		_show_title()


func _read_test_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--play":
			play_from_command_line = true
		elif arg.begins_with("--screenshot="):
			screenshot_path = arg.get_slice("=", 1)
		elif arg.begins_with("--chair="):
			AltController.chair_angle = arg.get_slice("=", 1).to_float()
		elif arg == "--bubbles":
			bubbles.wand.position.y = -0.14
			for i in 4:
				bubbles.juice = 100.0
				bubbles.update_bubbles(0.0, true, 1.0)
				bubbles.current.r = 0.04 + i * 0.045
				bubbles.current.pop_r = 1.0
				bubbles.update_bubbles(0.016, true, 0.0)
				bubbles.bubbles[-1].node.global_position += Vector3(-0.15 * i, 0.1 * i, -0.25 * i)
		elif arg.begins_with("--boss="):
			var stop := patrol.stop_at(arg.get_slice("=", 1), 99.0, "", 0.0)
			patrol.boss.start(stop.pos, [stop], 1.0)


# ---------- states ----------

func _show_title() -> void:
	state = State.TITLE
	hud.show_play_ui(false)
	hud.show_screen("buble", "", "Press any key")


func _start_tutorial() -> void:
	AltController.reset_chair()
	state = State.TUTORIAL
	hud.hide_screen()
	_set_lesson(Lesson.BLOW)


func _set_lesson(next: Lesson) -> void:
	lesson = next
	match lesson:
		Lesson.BOSS, Lesson.COWORKER:
			cutscene_walker = patrol.stage_walkby(lesson == Lesson.BOSS)
			camera_transition = 0.7
		Lesson.TYPE:
			camera_transition = 0.7
	_update_tutorial_caption()


func _update_tutorial_caption() -> void:
	var caption: String
	match lesson:
		Lesson.BLOW:
			caption = "Blow the wand to blow a bubble. Stop blowing to release it."
			if not _facing_window():
				caption += "\nFace the window to practice." if AltController.has_wand_side() else "\nClick to face the window."
			elif not AltController.blower_connected:
				caption += "\nKeyboard  ·  Hold B, then release"
		Lesson.REFILL:
			caption = "Dip the wand in Corporate's Tears, then move it up and down to refill your wand."
			var progress := ""
			if not _facing_window():
				progress += "  ·  Return to the window" if AltController.has_wand_side() else "  ·  Click to face the window"
			elif not AltController.has_wand_shake_input():
				progress += "  ·  Keyboard: tap R to dip"
			caption += "\n" + progress
		Lesson.FLIP:
			caption = "Flip your wand to the work side."
			if not AltController.has_wand_side():
				caption += "\nMouse  ·  Click to turn"
		Lesson.BOSS:
			caption = "Your boss isn't cool, he hates bubbles. Make sure you’re working when he comes by."
		Lesson.TYPE:
			caption = "Type on the keyboard to do 'work'. Type to look busy."
			if _facing_desk():
				caption += ""
			else:
				caption += "\nFlip your wand to the work side." if AltController.has_wand_side() else "\nClick to face the desk."
		Lesson.COWORKER:
			caption = "Your coworkers use this aisle, too. Keep an eye on who’s coming."
	hud.set_tutorial_caption(caption, true)


func _update_tutorial(delta: float) -> void:
	var at_window := _facing_window()
	match lesson:
		Lesson.BLOW:
			if bubbles.juice < bubbles.start_cost and bubbles.current == null:
				bubbles.juice = bubbles.start_juice
			_update_bubbles(delta, at_window)
		Lesson.REFILL:
			bubbles.update_bubbles(delta, at_window, 0.0)
		Lesson.FLIP:
			bubbles.update_bubbles(delta, false, 0.0)
			if _facing_desk() and not AltController.is_wand_dipping():
				_set_lesson(Lesson.BOSS)
		Lesson.BOSS, Lesson.COWORKER:
			if not cutscene_walker.active:
				cutscene_walker = null
				if lesson == Lesson.BOSS:
					_set_lesson(Lesson.TYPE)
				else:
					_start_chat()
					return
		Lesson.TYPE:
			desk.update_work(delta, _facing_desk() and AltController.working)
	_update_tutorial_caption()


func _on_bubble_released(radius: float) -> void:
	if state == State.TUTORIAL and lesson == Lesson.BLOW and radius >= PRACTICE_BUBBLE_RADIUS:
		# Leave room to refill even after a very small practice bubble.
		bubbles.juice = minf(bubbles.juice, 55.0)
		_set_lesson(Lesson.REFILL)


func _start_chat() -> void:
	state = State.CHAT
	cutscene_walker = null
	patrol.end_lesson()
	bubbles.reset_practice(AltController.blower_rotations)
	hud.set_tutorial_caption("")
	camera_transition = 0.8
	message_count = 1
	_show_chat_message()


func _show_chat_message() -> void:
	desk.show_messenger(INTRO_MESSAGES, message_count)
	sfx.play("ding", -12.0)
	hud.set_key_prompt("Press any key to start your shift" if message_count == INTRO_MESSAGES.size() else "Press any key")


func _start_play() -> void:
	if state == State.CHAT:
		desk.close_messenger()
		if not AltController.has_wand_side() and not AltController.connected:
			AltController.chair_angle = 180.0
			AltController.spin_t = 1.0
		camera_transition = 0.55
	state = State.PLAY
	hud.hide_screen()
	hud.show_play_ui(true)
	patrol.running = true



func _caught(reason: String) -> void:
	state = State.CAUGHT
	end_t = 0.0
	patrol.stop()
	patrol.boss.catch_player(camera.global_position, true)
	sfx.set_blow(0.0)
	sfx.play("caught", -2.0)
	hud.set_status("")
	hud.set_hint("")
	await get_tree().create_timer(END_SCREEN_DELAY).timeout
	hud.show_play_ui(false)
	hud.show_screen("You're Fired.", reason + "\n\n" + _stats(), "Press any key to try again")


func _win() -> void:
	state = State.WON
	end_t = 0.0
	patrol.stop()
	patrol.boss.active = false      # or their footsteps carry on over the win screen
	patrol.coworker.active = false
	patrol.boss.visible = false
	patrol.coworker.visible = false
	sfx.play("win")
	hud.show_play_ui(false)
	hud.show_screen("5:00 PM", "Time to clock out and do it again tomorrow.\n\n" + _stats(), "Press any key to play again")


func _stats() -> String:
	var big := "none" if biggest <= 0.0 else "%d cm" % roundi(biggest * 200.0)
	return "Score: %d\nBubbles out the window: %d\nBiggest bubble: %s\nClocked out at: %s" % [score, count, big, _clock_text()]


func _restart() -> void:
	skip_title = true
	get_tree().reload_current_scene()


func _advance() -> void:
	match state:
		State.TITLE:
			_start_tutorial()
		State.CAUGHT, State.WON:
			if end_t > END_SCREEN_DELAY + 0.4:
				_restart()


func _on_work_key_pressed() -> void:
	if not _facing_desk():
		return
	if state == State.PLAY:
		action_art.on_work_key()
	elif state == State.TUTORIAL and lesson == Lesson.TYPE:
		action_art.on_work_key()
		practice_keys += 1
		if practice_keys >= PRACTICE_KEYSTROKES:
			_set_lesson(Lesson.COWORKER)


func _on_pumped() -> void:
	if state == State.PLAY:
		if _facing_window():
			_refill_wand(1)
	elif AltController.connected and state in [State.TITLE, State.CAUGHT, State.WON]:
		_advance()


func _on_wand_shaken(shakes: int) -> void:
	if not _facing_window():
		return
	if state == State.PLAY and bubbles.juice < 100.0:
		_refill_wand(shakes)
	elif state == State.TUTORIAL and lesson == Lesson.REFILL:
		_refill_wand(shakes)
		practice_dips += shakes
		if practice_dips >= PRACTICE_DIPS:
			_set_lesson(Lesson.FLIP)


func _refill_wand(shakes: int) -> void:
	bubbles.pump(shakes)
	action_art.on_dunk(camera.unproject_position(bubbles.bottle.mouth_position()))


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if state == State.TUTORIAL:
		if event.keycode == KEY_SPACE:
			get_viewport().set_input_as_handled()
			_start_chat()
		elif lesson == Lesson.REFILL and event.keycode == KEY_R and not AltController.has_wand_shake_input():
			get_viewport().set_input_as_handled()
			_on_wand_shaken(1)
	elif state == State.CHAT:
		get_viewport().set_input_as_handled()
		if message_count < INTRO_MESSAGES.size():
			message_count += 1
			_show_chat_message()
			sfx.play("type", -10.0)
		else:
			_start_play()


func _unhandled_input(event: InputEvent) -> void:
	if state not in [State.TITLE, State.CAUGHT, State.WON]:
		return
	if (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed):
		_advance()


# ---------- every frame ----------

func _process(delta: float) -> void:
	end_t += delta
	_update_camera(delta)
	# Align the 3D growing bubble with the opening of the 2D wand.
	# Turn this off in the Inspector by setting bubble_depth to 0 if needed.
	var shows_hands := state == State.PLAY or (state == State.TUTORIAL and lesson in [Lesson.BLOW, Lesson.REFILL, Lesson.FLIP, Lesson.TYPE])
	bubbles.screen_wand_spawn_enabled = shows_hands and _facing_window()
	if bubbles.screen_wand_spawn_enabled:
		bubbles.screen_wand_spawn_position = action_art.get_bubble_spawn_position(camera)

	match state:
		State.TITLE:
			if AltController.blower_connected and AltController.get_blow_rps() > 0.05:
				_advance()   # spinning the wand disc counts as "anything" too
		State.TUTORIAL:
			_update_tutorial(delta)
		State.PLAY:
			_play(delta)
		_:
			bubbles.update_bubbles(delta, false, 0.0)

	action_art.visible = shows_hands
	if shows_hands:
		var at_window := _facing_window()
		var at_desk := _facing_desk()
		var radius := bubbles.current.r if bubbles.current != null else 0.0
		action_art.set_action_state(at_window, at_desk, AltController.working, false, radius, bubbles.juice)
		action_art.update_blow_animation_input(at_window, AltController.blow, AltController.blower_connected, AltController.blower_rotations, AltController.get_blow_rps())
	hud.set_controller(AltController.status)
	for desk_clock in [$Level/WindowClock, $Level/WorkClock]:
		desk_clock.set_shift_time(clock, day_length)
	_maybe_screenshot(delta)


func _play(delta: float) -> void:
	clock += delta
	patrol.progress = clock / day_length
	var at_window := _facing_window()
	var at_desk := _facing_desk()

	_update_bubbles(delta, at_window)
	desk.update_work(delta, at_desk and AltController.working)
	
	_check_boss(delta, at_desk)
	if state != State.PLAY:
		return

	hud.set_score(score, count, biggest)
	hud.set_clock(_clock_text())
	hud.set_juice(bubbles.juice)
	var turn_hint := "flip the wand to turn" if AltController.has_wand_side() else "click / scroll to turn"
	if at_desk:
		if AltController.working:
			hud.set_status("LOOKING BUSY", "busy")
		else:
			hud.set_status("IDLE")
		hud.set_hint("Spam any keyboard key to work · " + turn_hint)
	elif at_window:
		hud.set_status("")
		var refill_hint := "Point down and shake to refill" if AltController.has_wand_shake_input() else "Space to refill"
		hud.set_hint("Spin disc to blow · " + refill_hint + " · " + turn_hint)
	else:
		hud.set_status("spinning...")

	if clock >= day_length:
		_win()


func _update_bubbles(delta: float, at_window: bool) -> void:
	if AltController.blower_connected:
		bubbles.update_bubbles_from_rotations(delta, at_window, AltController.blower_rotations, AltController.get_blow_rps())
	else:
		bubbles.update_bubbles(delta, at_window, AltController.blow)


func _check_boss(delta: float, at_desk: bool) -> void:
	if patrol.boss.is_patrolling() and boss_sight.contains(patrol.boss.global_position):
		watch_t += delta
		if watch_t > catch_grace:
			if not at_desk:
				_caught("Daydreaming is not allowed.")
				return
			if AltController.working:
				suspicion = maxf(0.0, suspicion - delta * 0.6)
			else:
				suspicion += delta
			if suspicion > suspicion_limit:
				_caught("\"Are you actually working, or just sitting there?\"")
				return
	else:
		watch_t = 0.0
		suspicion = maxf(0.0, suspicion - delta * 0.4)
	patrol.boss.set_suspicion(suspicion / suspicion_limit)


func _update_camera(delta: float) -> void:
	var yaw := deg_to_rad(AltController.chair_angle)
	var desk_amount := (1.0 - cos(yaw)) * 0.5   # 0 = facing the window, 1 = facing the desk

	# with the keyboard, the mouse lets you glance around a little
	var glance := Vector2.ZERO
	if not AltController.connected and screenshot_path.is_empty():
		var vp := get_viewport()
		glance = (vp.get_mouse_position() / vp.get_visible_rect().size) * 2.0 - Vector2.ONE
		glance = glance.clamp(-Vector2.ONE, Vector2.ONE)

	# facing the desk, look down at the keyboard
	var home := camera.get_parent_node_3d().to_global(camera_home)
	var keyboard := desk.global_position + desk.global_basis.z * 0.3 - home
	var desk_pitch := atan2(keyboard.y, Vector2(keyboard.x, keyboard.z).length())
	var pitch := lerpf(window_pitch, desk_pitch, desk_amount) - glance.y * 0.1
	var target := Vector3(pitch, yaw - glance.x * lerpf(glance_amount, glance_amount * 0.4, desk_amount), 0.0)
	if state == State.CAUGHT:
		# turn to face the boss
		var to := patrol.boss.global_position + Vector3(0, 1.7, 0) - camera.global_position
		var look_yaw := atan2(-to.x, -to.z)
		var look_pitch := atan2(to.y, Vector2(to.x, to.z).length())
		target = Vector3(look_pitch, camera.rotation.y + angle_difference(camera.rotation.y, look_yaw), 0.0)
		camera.rotation = camera.rotation.lerp(target, minf(1.0, delta * 4.0))
		return

	var view := Transform3D(Basis.from_euler(target), home)
	if state == State.CHAT:
		var monitor := desk.monitor_screen
		var eye := monitor.global_position + monitor.global_basis.z * 0.39
		view = Transform3D(Basis.IDENTITY, eye).looking_at(monitor.global_position)
	elif state == State.TUTORIAL and is_instance_valid(cutscene_walker):
		var eye := home + Vector3(0.24, 0.12, 0.0)
		var actor := cutscene_walker.global_position + Vector3(0, 1.30, 0)
		view = Transform3D(Basis.IDENTITY, eye).looking_at(actor)

	if camera_transition > 0.0:
		var weight := minf(1.0, delta / camera_transition)
		camera.global_transform = camera.global_transform.interpolate_with(view, weight)
		camera_transition = maxf(0.0, camera_transition - delta)
	else:
		camera.global_transform = view


func _facing_window() -> bool:
	var a := fposmod(AltController.chair_angle, 360.0)
	return a < facing_slack or a > 360.0 - facing_slack


func _facing_desk() -> bool:
	return absf(fposmod(AltController.chair_angle, 360.0) - 180.0) < facing_slack


func _clock_text() -> String:
	var minutes := 9 * 60 + int(clampf(clock / day_length, 0.0, 1.0) * 8 * 60)
	var h := minutes / 60
	var m := minutes % 60
	var suffix := "AM" if h < 12 else "PM"
	var h12 := h if h <= 12 else h - 12
	return "%d:%02d %s" % [h12, m, suffix]


func _on_scored(points: int, label: String, at: Vector3, radius: float) -> void:
	if state != State.PLAY:
		return   # the end screen has already shown the final score
	score += points
	count += 1
	biggest = maxf(biggest, radius)
	if not camera.is_position_behind(at):
		hud.popup("+%d %s" % [points, label], camera.unproject_position(at), radius >= 0.14)


func _on_splat() -> void:
	hud.flash_splat()
	if state == State.PLAY:
		hud.show_bubble_pop()


## Test helper: save a screenshot after a few seconds, then quit.
func _maybe_screenshot(delta: float) -> void:
	if screenshot_path.is_empty():
		return
	screenshot_t += delta
	if screenshot_t > 1.2:
		var path := screenshot_path
		screenshot_path = ""
		get_viewport().get_texture().get_image().save_png(path)
		print("Saved screenshot to ", path)
		get_tree().quit()


func _on_boss_footstep(at: Vector3) -> void:
	if state == State.PLAY or (state == State.TUTORIAL and lesson == Lesson.BOSS):
		sfx.vibrate_boss_step(at.distance_to(camera.global_position))
