extends Node

## Everything the player does comes from here.
##
## The Alt Controller sends one line of sensor data at a time over serial,
## and tools/serial_bridge.py forwards each line to this script over UDP:
##
##   pump, blow, chair degrees, work touch
##   e.g.  "0,0.42,183.5,1"
##
##   pump          -> 1 while the pump is pushed down. Each push = one pump of bubble juice.
##   blow          -> 0-1, how hard the player is blowing. Gentle and steady makes big bubbles,
##                    too hard risks popping them.
##   chair degrees -> which way the chair faces. 0 = the window, 180 = the desk.
##                    Set CHAIR_IS_SWITCH to true if the chair only sends 0 / 1 instead.
##   work touch    -> 1 while the player is touching anything on the work side of the cubicle.
##
## While no controller is connected, the keyboard and mouse stand in for it so the game
## can still be tested.
## The bubble wand sends ROTATIONS:25,RPS:1.8,SIDE:BUBBLE (or SIDE:WORK).
## Firmware with a tilt switch appends DIP:0/1,SHAKES:<total>.

signal pumped   ## one push of the pump (or Space on the keyboard)
signal wand_shaken(shakes: int)
signal work_key_pressed ## non-repeating keyboard key down

const PORT := 4210
const TIMEOUT := 0.5            # seconds without good data before the controller counts as unplugged
const WAND_TIMEOUT_MS := 1000
const SHAKE_TIMEOUT_MS := 500

const CHAIR_IS_SWITCH := false  # true = the chair sends 0 (window) or 1 (desk) instead of degrees
const CHAIR_DIRECTION := 1.0    # set to -1.0 if spinning the real chair spins the view the wrong way
const BLOW_DEADZONE := 0.08     # blow readings below this count as not blowing (ignores sensor noise)

const KEYBOARD_SPIN_TIME := 0.45  # seconds for the keyboard chair spin
const STEADY_BLOW := 0.6          # mouse / B held
const HARD_BLOW := 1.0            # mouse / B held with Shift
const WORK_PULSE := 0.22           # seconds one key press or click counts as "working"

const PRINT_ACTIONS := true     # also print the status to Godot's Output panel whenever it changes

# What the player is doing right now.
var blow: float = 0.0           # 0 = not blowing, 1 = blowing as hard as possible
var chair_angle: float = 0.0    # degrees; 0 = facing the window, 180 = facing the desk
var working: bool = false       # touching something on the work side

var connected: bool = false
var udp := PacketPeerUDP.new()
var time_since_message: float = TIMEOUT

var blower_connected: bool = false
var blower_rotations: int = 0
var blower_rps: float = 0.0
var blower_last_packet_ms: int = 0
var blower_initialized: bool = false
var wand_side := ""
var wand_last_side_ms := 0
var wand_dip := false
var wand_shakes := 0
var wand_shake_packet_ms := -1

var chair_offset: float = 0.0   # lines the real chair up with the game's "window" direction
var pump_down: bool = false

var spin_from: float = 0.0
var spin_to: float = 0.0
var spin_t: float = 1.0
var work_timer: float = 0.0



var last_report: String = ""
var status: String = ""          # e.g. "[Controller] blowing 42% | chair 183° | working" (shown on screen by hud.gd)
var last_line: String = "(nothing yet)"   # the last raw line received from the controller


func _ready() -> void:
	if udp.bind(PORT, "0.0.0.0") != OK:
		print("Alt Controller: couldn't listen on port %d" % PORT)
	else:
		print("Alt Controller: listening for Wi-Fi data on port %d" % PORT)


func _process(delta: float) -> void:
	time_since_message += delta

	while udp.get_available_packet_count() > 0:
		_read_line(udp.get_packet().get_string_from_utf8())

	# Check whether the bubble blower has stopped sending data.
	if blower_connected:
		if Time.get_ticks_msec() - blower_last_packet_ms > 1500:
			blower_connected = false
			blower_rps = 0.0

	if time_since_message >= TIMEOUT:
		connected = false
	if has_wand_side() and not is_wand_dipping() and spin_t >= 1.0:
		var target := 180.0 if wand_side == "WORK" else 0.0
		var turn := wrapf(target - chair_angle, -180.0, 180.0)
		if not is_zero_approx(turn):
			_spin(180.0 if is_equal_approx(turn, -180.0) else turn)
	_update_keyboard_and_spin(delta)
	work_timer = maxf(0.0, work_timer - delta)
	working = work_timer > 0.0

	_update_status()


## Makes the chair's current direction count as "facing the window" (e.g. at the start of a run).
func reset_chair() -> void:
	if connected:
		chair_offset -= chair_angle
	chair_angle = 0.0
	spin_from = 0.0
	spin_to = 0.0
	spin_t = 1.0


func has_wand_side() -> bool:
	return not wand_side.is_empty() and Time.get_ticks_msec() - wand_last_side_ms <= WAND_TIMEOUT_MS


func has_wand_shake_input() -> bool:
	return wand_shake_packet_ms >= 0 and Time.get_ticks_msec() - wand_shake_packet_ms <= SHAKE_TIMEOUT_MS


func is_wand_dipping() -> bool:
	return wand_dip and has_wand_shake_input()


func get_blow_rps() -> float:
	return 0.0 if is_wand_dipping() else blower_rps


func _read_wand_shakes(fields: PackedStringArray) -> void:
	if fields.size() < 5 or not fields[3].begins_with("DIP:") or not fields[4].begins_with("SHAKES:"):
		wand_shake_packet_ms = -1
		return

	var dip := fields[3].get_slice(":", 1)
	var count := fields[4].get_slice(":", 1)
	if dip not in ["0", "1"] or not count.is_valid_int() or count.to_int() < 0:
		wand_shake_packet_ms = -1
		return

	var new_count := count.to_int()
	var new_shakes := new_count - wand_shakes if is_wand_dipping() else 0
	wand_dip = dip == "1"
	wand_shakes = new_count
	wand_shake_packet_ms = blower_last_packet_ms
	if wand_dip and new_shakes > 0 and new_shakes <= 16:
		wand_shaken.emit(new_shakes)


## Reads a line like "0,0.42,183.5,1". Blank or garbled lines are ignored.
func _read_line(line: String) -> void:
	if line.strip_edges().begins_with("ROTATIONS:"):
		var fields := line.strip_edges().split(",")

		if fields.size() >= 2:
			var rotation_value = fields[0].get_slice(":", 1)
			var speed_value = fields[1].get_slice(":", 1)

			if rotation_value.is_valid_int() and speed_value.is_valid_float():
				blower_rotations = rotation_value.to_int()
				blower_rps = speed_value.to_float()

				blower_connected = true
				blower_last_packet_ms = Time.get_ticks_msec()
				if fields.size() >= 3 and fields[2].begins_with("SIDE:"):
					var side: String = fields[2].get_slice(":", 1)
					if side == "BUBBLE" or side == "WORK":
						wand_side = side
						wand_last_side_ms = blower_last_packet_ms
					elif side in ["WAITING", "UNCALIBRATED", "NO_SENSOR"]:
						wand_side = ""

				_read_wand_shakes(fields)

				if not blower_initialized:
					blower_initialized = true

				return
	if not line.strip_edges().is_empty():
		last_line = line.strip_edges()
	var values: Array[float] = []
	for field in line.split(","):
		field = field.strip_edges()
		if not field.is_valid_float():
			return
		values.append(field.to_float())
	if values.size() < 4:
		return

	var pump_now := values[0] > 0.5
	if pump_now and not pump_down:
		pumped.emit()
	pump_down = pump_now

	blow = clampf(values[1], 0.0, 1.0)
	if blow < BLOW_DEADZONE:
		blow = 0.0

	var chair := 180.0 * values[2] if CHAIR_IS_SWITCH else values[2] * CHAIR_DIRECTION
	if not connected:
		chair_offset = chair_angle - chair   # just plugged in: keep facing the same way
	if not has_wand_side():
		chair_angle = chair + chair_offset

	# Keyboard is the sole busy-work input in the scoped game.

	time_since_message = 0.0
	connected = true


## Mouse turning is available when the wand is not reporting a valid pose.
## Busy work requires fresh key presses. Holding a key does NOT generate work.
func _update_keyboard_and_spin(delta: float) -> void:
	blow = STEADY_BLOW if Input.is_key_pressed(KEY_B) and not blower_connected else 0.0
	if spin_t < 1.0:
		spin_t = minf(1.0, spin_t + delta / KEYBOARD_SPIN_TIME)
		chair_angle = lerpf(spin_from, spin_to, smoothstep(0.0, 1.0, spin_t))


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			pumped.emit()
		elif event.keycode not in [KEY_ESCAPE, KEY_SHIFT, KEY_CTRL, KEY_ALT, KEY_META, KEY_CAPSLOCK]:
			# Rapid individual presses keep the work meter alive; one held key does not.
			work_timer = WORK_PULSE
			work_key_pressed.emit()
	elif event is InputEventMouseButton and event.pressed and not has_wand_side():
		if event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_spin()


func _spin(turn: float = 180.0) -> void:
	if spin_t < 1.0:
		return
	spin_from = chair_angle
	spin_to = chair_angle + turn
	spin_t = 0.0


## Describes what the player is doing, e.g. "[Controller] blowing 42% | chair 183° | working".
## Prints it whenever the player starts or stops blowing or working, or the chair changes side.
func _update_status() -> void:
	var source := "Wand" if has_wand_side() else ("Controller" if connected else "Keyboard")
	var blowing := "blowing %d%%" % roundi(blow * 100) if blow > 0.0 else "not blowing"
	var work := "working" if working else "not working"
	var facing := fposmod(chair_angle, 360.0)
	var side := "window" if facing < 90.0 or facing > 270.0 else "desk"

	var report := "[%s] %s | facing %s | %s" % [source, blowing, side, work]
	status = "[%s] %s | chair %d° | %s" % [source, blowing, roundi(facing), work]
	if PRINT_ACTIONS and report != last_report:
		print(report)
	last_report = report
