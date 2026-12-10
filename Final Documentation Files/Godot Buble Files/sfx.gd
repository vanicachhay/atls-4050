class_name Sfx
extends Node

## Plays recorded and synthesized sound effects and sends boss-step vibration.

const RATE := 22050
const BUBBLE_BLOW := preload("res://art/audio/bubble_blow.mp3")
const OFFICE_AMBIENCE := preload("res://art/audio/office_ambience.mp3")
const FOOTSTEP := preload("res://art/audio/footstep.wav")

static var streams: Dictionary = {}

var pool: Array[AudioStreamPlayer] = []
var blow_player: AudioStreamPlayer
var vibration_udp := PacketPeerUDP.new()

@export var vibration_enabled: bool = true
@export var vibration_duration_ms: int = 100

@export var vibration_far_distance: float = 14.0
@export var vibration_near_distance: float = 2


static func get_stream(sound: String) -> AudioStream:
	if streams.is_empty():
		_build()
	return streams[sound]


func _ready() -> void:
	vibration_udp.set_dest_address("127.0.0.1", 4211)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		pool.append(p)

	blow_player = AudioStreamPlayer.new()
	blow_player.stream = get_stream("blow")
	blow_player.volume_db = -80.0
	add_child(blow_player)

	var ambience := AudioStreamPlayer.new()
	ambience.stream = get_stream("hum")
	ambience.volume_db = -15.0
	add_child(ambience)
	ambience.play()


func play(sound: String, volume_db := -15.0, pitch := 1.0) -> void:
	for p in pool:
		if not p.playing:
			p.stream = get_stream(sound)
			p.volume_db = volume_db
			p.pitch_scale = pitch
			p.play()

			return


func vibrate_boss_step(distance: float) -> void:
	if not vibration_enabled or distance >= vibration_far_distance:
		return
	var span := maxf(vibration_far_distance - vibration_near_distance, 0.01)
	var closeness := clampf((vibration_far_distance - distance) / span, 0.0, 1.0)
	var strength := roundi(lerpf(120.0, 255.0, closeness))
	var duration := clampi(vibration_duration_ms, 1, 1000)
	var command := "VIB:%d,%d" % [strength, duration]
	var error := vibration_udp.put_packet(command.to_utf8_buffer())
	if error != OK:
		push_warning("Could not send vibration command: %s" % error)


## 0 = silent, 1 = blowing as hard as possible.
func set_blow(amount: float) -> void:
	if amount <= 0.0:
		if blow_player.playing:
			blow_player.stop()
		return

	blow_player.volume_db = linear_to_db(amount) + 4.0
	blow_player.pitch_scale = 0.8 + amount * 0.5
	if not blow_player.playing:
		blow_player.play()


# ---------- sound generation ----------

static func _build() -> void:
	streams["step"] = FOOTSTEP
	streams["pump"] = _wav(_pump())
	streams["pop"] = _wav(_pop())
	streams["ding"] = _wav(_ding())
	streams["type"] = _wav(_click())
	streams["caught"] = _wav(_caught())
	streams["win"] = _wav(_win())
	streams["blow"] = BUBBLE_BLOW
	streams["hum"] = OFFICE_AMBIENCE


static func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav


static func _samples(seconds: float) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(seconds * RATE))
	return s


static func _pump() -> PackedFloat32Array:
	var dur := 0.16
	var s := _samples(dur)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		lp += lerpf(0.35, 0.04, t / dur) * (randf_range(-1, 1) - lp)
		s[i] = lp * sin(PI * t / dur) * 1.6
	return s


static func _pop() -> PackedFloat32Array:
	var s := _samples(0.08)
	var phase := 0.0
	for i in s.size():
		var t := float(i) / RATE
		phase += TAU * lerpf(1700.0, 500.0, t / 0.08) / RATE
		var click := randf_range(-1, 1) * 0.6 if t < 0.004 else 0.0
		s[i] = (sin(phase) * 0.5 + click) * exp(-t * 55.0)
	return s


static func _ding() -> PackedFloat32Array:
	var s := _samples(0.35)
	for i in s.size():
		var t := float(i) / RATE
		var a := sin(TAU * 880.0 * t) * exp(-t * 14.0)
		var b := sin(TAU * 1320.0 * t) * exp(-maxf(t - 0.07, 0.0) * 12.0) if t > 0.07 else 0.0
		s[i] = (a + b) * 0.25
	return s


static func _click() -> PackedFloat32Array:
	var s := _samples(0.03)
	var lp := 0.0
	for i in s.size():
		var t := float(i) / RATE
		var n := randf_range(-1, 1)
		lp += 0.3 * (n - lp)
		s[i] = (n - lp) * exp(-t * 180.0) * 0.5
	return s


static func _caught() -> PackedFloat32Array:
	var s := _samples(1.0)
	var phase := 0.0
	for i in s.size():
		var t := float(i) / RATE
		phase += (lerpf(320.0, 110.0, t) + sin(t * 40.0) * 6.0) / RATE
		var saw := fposmod(phase, 1.0) * 2.0 - 1.0
		s[i] = saw * 0.35 * minf(1.0, (1.0 - t) * 4.0)
	return s


static func _win() -> PackedFloat32Array:
	var notes := [523.0, 659.0, 784.0, 1047.0]
	var s := _samples(0.8)
	for i in s.size():
		var t := float(i) / RATE
		var v := 0.0
		for n in notes.size():
			var start := n * 0.12
			if t >= start:
				v += sin(TAU * notes[n] * t) * exp(-(t - start) * 6.0)
		s[i] = v * 0.2
	return s
