class_name Patrol
extends Node3D

## Decides when the boss (and a harmless coworker) come down the aisle, and how.
##
## Boss routes:
##   walk-by  - walks all the way to the window, looks out, walks back
##   check-in - stops at your cubicle's opening and talks at you
##   fake-out - gets partway down the aisle, stops, turns back
##   ambush   - (later in the day) appears closer, with less warning
## He's only dangerous while he's inside the BossSight zone; you have to keep working
## until he's walked back out of it.
##
## The route comes from the markers under `path` (move them in the editor to change it):
##   Start, Window, CheckIn, FakeOutNear, FakeOutFar, Ambush
## At a stop, people face the way the marker's blue (Z) arrow points.

@export var path: Node3D
@export var floor_y := 0.0           ## height of the office floor
@export var first_visit := 7.0       ## seconds into the day before the boss first shows up
@export var speed_morning := 1.1     ## boss walking speed at 9 AM (m/s)
@export var speed_evening := 1.6     ## and at 5 PM
@export var gap_morning := 9.0       ## seconds between visits at 9 AM (plus up to 5 random)
@export var gap_evening := 4.0       ## and at 5 PM

const WINDOW_LINES := ["Beautiful day to be indoors.", "Ahh. Synergy.", "*sip*"]
const CHECK_IN_LINES := ["How's that TPS report?", "Love the hustle.", "Did you get my memo?", "Is that... soap I smell?"]
const FAKE_OUT_LINES := ["Hm. Forgot my mug.", "*checks phone*", ""]
const COWORKERS := [
	{"shirt": Color("6aa36f"), "pants": Color("b59b6f"), "hair": Color("4a3020"), "headphones": true, "say": "Is it Friday yet?"},
	{"shirt": Color("803f77"), "pants": Color("424762"), "skin": Color("a56b50"), "hair": Color("241921"), "long_hair": true, "folder": true, "height": 0.95, "say": "Has anyone seen my stapler?"},
	{"shirt": Color("be8442"), "pants": Color("323b32"), "skin": Color("754933"), "hair": Color("211c1e"), "glasses": true, "badge": true, "height": 1.08, "say": "Another meeting that could've been an email."},
	{"shirt": Color("417a9f"), "pants": Color("594e5f"), "skin": Color("d7a181"), "hair": Color("ab4c29"), "long_hair": true, "badge": true, "height": 1.03, "say": "I'm on my way to the printer. Again."},
]

var boss: Walker
var coworker: Walker
var coworkers: Array[Walker] = []
var coworker_index := 0
var running := false
var progress := 0.0        # 0 = 9 AM, 1 = 5 PM. The boss gets faster and more frequent.
var boss_timer := 0.0
var coworker_timer := 4.0


func _ready() -> void:
	boss_timer = first_visit
	boss = Walker.new()
	add_child(boss)
	boss.floor_y = floor_y
	boss.setup({"shirt": Color("cfe0f5"), "pants": Color("2b2f3a"), "hair": Color("8a8580"), "tie": true, "glasses": true, "mug": true}, true)
	boss.finished.connect(func(): boss_timer = lerpf(gap_morning, gap_evening, progress) + randf() * 5.0)

	for look in COWORKERS:
		var walker := Walker.new()
		add_child(walker)
		walker.floor_y = floor_y
		walker.setup(look, false)
		walker.scale = Vector3.ONE * look.get("height", 1.0)
		walker.set_meta("greeting", look.say)
		walker.finished.connect(func(): coworker_timer = randf_range(6.0, 12.0))
		coworkers.append(walker)
	coworkers.shuffle()
	coworker = coworkers[0]


func stage_walkby(is_boss: bool) -> Walker:
	var actor := boss if is_boss else coworker
	var start := stop_at("Ambush", 0.0, "", 0.0)
	var exit := stop_at("Window", 0.0, "", 0.0)
	actor.start(start.pos, [exit], 0.9)
	return actor


func end_lesson() -> void:
	for actor in [boss, coworker]:
		actor.active = false
		actor.hide()
		actor.steps.stop()
	boss_timer = first_visit
	coworker_timer = 4.0


func _process(delta: float) -> void:
	if not running:
		return
	if not boss.active:
		boss_timer -= delta
		if boss_timer <= 0.0:
			_send_boss()
	# the coworker only wanders by when the boss is well out of the way
	if not coworker.active and not boss.active and boss_timer > 6.0:
		coworker_timer -= delta
		if coworker_timer <= 0.0:
			_send_coworker()


func stop() -> void:
	running = false


## A route stop at a marker. `jitter` shifts it a little sideways so walks don't look identical.
func stop_at(marker_name: String, wait := 0.0, say := "", jitter := 0.1) -> Dictionary:
	var m: Node3D = path.get_node(marker_name)
	var side := m.global_basis.x.normalized() * randf_range(-jitter, jitter)
	var p := m.global_position + side
	return {"pos": Vector2(p.x, p.z), "wait": wait, "face": m.global_rotation.y, "say": say}


func _send_boss() -> void:
	var walk := lerpf(speed_morning, speed_evening, progress) * randf_range(0.9, 1.1)
	var roll := randf()
	var start: Dictionary = stop_at("Start")
	var leave: Dictionary = stop_at("Start")

	if progress > 0.35 and roll < 0.2:
		start = stop_at("Ambush")
		boss.start(start.pos, [_check_in(), leave], walk)
	elif roll < 0.5:
		boss.start(start.pos, [stop_at("Window", randf_range(1.0, 2.2), WINDOW_LINES.pick_random()), leave], walk)
	elif roll < 0.75:
		boss.start(start.pos, [_check_in(), leave], walk)
	else:
		var near: Dictionary = stop_at("FakeOutNear")
		var far: Dictionary = stop_at("FakeOutFar")
		var turn_back := {"pos": near.pos.lerp(far.pos, randf()), "wait": randf_range(1.0, 2.5), "face": randf_range(-PI, PI), "say": FAKE_OUT_LINES.pick_random()}
		boss.start(start.pos, [turn_back, leave], walk)


func _check_in() -> Dictionary:
	return stop_at("CheckIn", randf_range(1.8, 3.2), CHECK_IN_LINES.pick_random(), 0.0)


func _send_coworker() -> void:
	coworker = coworkers[coworker_index]
	coworker_index = (coworker_index + 1) % coworkers.size()
	var start: Dictionary = stop_at("Start", 0.0, "", 0.15)
	var visit := stop_at("Window", randf_range(0.8, 2.0), coworker.get_meta("greeting"), 0.15)
	var near: Dictionary = stop_at("CheckIn")
	visit.pos = visit.pos.lerp(near.pos, randf())
	coworker.start(start.pos, [visit, {"pos": start.pos}], randf_range(1.0, 1.4))
