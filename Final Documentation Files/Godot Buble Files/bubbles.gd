class_name BubbleSystem
extends Node3D
## The bubble side: the wand in your hand, the bubble juice, and every bubble in the air.
##
## Pump to fill the bubble juice. Blow to grow a bubble on the wand (it uses juice);
## stop blowing to let it go. It drifts toward the window and scores once it's through.
## Every bubble has a hidden size where it pops; it wobbles more the closer it gets.
## Bubbles still inside the cubicle count as evidence if the boss looks in.
##
## Where things are comes from the scene: `window_zone` is the open window (its -Z side,
## the blue arrow's opposite, is outside), `cubicle_zone` is the air inside the cubicle
## (a bubble that leaves it any other way than through the window pops).

signal scored(points: int, label: String, at: Vector3, radius: float)
signal released(radius: float)
signal splatted   ## a bubble popped right on the wand (in your face)

@export var camera: Camera3D
@export var bottle: PumpBottle
@export var window_zone: Zone
@export var cubicle_zone: Zone

@export_group("Bubbles")
@export var min_radius := 0.022      ## a fresh bubble on the wand (metres)
@export var max_radius := 0.32       ## bubbles can't grow past this
@export var grow_rate := 0.56        ## metres per second at full blow
@export var hard_blow := 0.70       ## blowing harder than this makes bubbles pop sooner
@export var draft := 0.2             ## how fast the air drifts out the window (m/s)
@export var max_inside_time := 15.0  ## a bubble stuck inside this long pops on its own

@export_group("Wand Rotation")
@export_range(0.1, 100.0, 0.1, "or_greater", "suffix:RPS") var max_blow_rps := 12.0 ## Spinning above this rate pops the bubble.

@export_group("Juice")
@export var start_juice := 100.0
@export var pump_amount := 8.0       ## juice per pump
@export var start_cost := 5.0        ## juice to dip the wand

const LAUNCH_GRACE := 1.5   # seconds after release before a bubble can hit anything
const SIZE_LABELS :=[[0.05, "tiny"], [0.09, "nice"], [0.14, "big!"], [0.2, "HUGE!"], [99.0, "LEGENDARY!!"]]

# Rotation-based bubble controls
const ROTATION_SLOW_GROWTH := 0.010
const ROTATION_NORMAL_GROWTH := 0.018
const ROTATION_STEADY_GROWTH := 0.024

const TARGET_MIN_RPS := 1.0

var last_rotation_total: int = 0
var rotation_input_initialized: bool = false
var previous_rotation_rps: float = 0.0

const BUBBLE_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;

instance uniform float fade = 1.0;
instance uniform float seed = 0.0;

vec3 hue(float h) {
    return clamp(abs(fract(h + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
}

void fragment() {
    float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
    float swirl = sin(UV.y * 14.0 + TIME * 1.5 + seed * 6.0) * 0.08 + UV.x * 0.4;
    vec3 film = mix(vec3(1.0), hue(rim * 1.6 + swirl + seed + TIME * 0.05), 0.8);
    ALBEDO = film * 0.7;
    EMISSION = film * pow(rim, 2.0) * 0.4;
    ROUGHNESS = 0.03;
    METALLIC = 0.0;
    SPECULAR = 1.0;
    ALPHA = clamp(0.05 + pow(rim, 2.5) * 0.85, 0.0, 1.0) * fade;
}
"""


class Bubble:
	var node: MeshInstance3D
	var r := 0.022
	var pop_r := 0.2           # the size this bubble pops at
	var vel := Vector3.ZERO
	var target := Vector3.ZERO # the spot in the window it's drifting toward
	var age := 0.0
	var in_window := false
	var outside := false
	var out_t := 0.0
	var life := 5.0            # seconds it floats around outside
	var wob := 0.0
	var amp := 0.03
	var seed := 0.0


var juice := 0.0
var sfx: Sfx
var bubbles: Array[Bubble] = []
var current: Bubble = null     # the bubble growing on the wand
var must_release := false      # after a pop, stop blowing before starting a new bubble

var wand: Node3D
var ring_anchor: Node3D
var screen_wand_spawn_enabled := false
var screen_wand_spawn_position := Vector3.ZERO
var film: MeshInstance3D

var bubble_mat: ShaderMaterial
var sphere_mesh: SphereMesh
var drop_mesh: SphereMesh


func setup(sound: Sfx) -> void:
	sfx = sound
	juice = start_juice

	var shader := Shader.new()
	shader.code = BUBBLE_SHADER
	bubble_mat = ShaderMaterial.new()
	bubble_mat.shader = shader
	sphere_mesh = SphereMesh.new()
	sphere_mesh.radius = 1.0
	sphere_mesh.height = 2.0
	sphere_mesh.radial_segments = 48
	sphere_mesh.rings = 24

	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.9, 0.96, 1.0, 0.8)
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop_mesh = SphereMesh.new()
	drop_mesh.radius = 0.004
	drop_mesh.height = 0.008
	drop_mesh.radial_segments = 6
	drop_mesh.rings = 3
	drop_mesh.material = drop_mat

	_build_wand()


func _build_wand() -> void:
	var pink := Shapes.mat(Color("ff5fa2"), 0.35)
	wand = Node3D.new()
	wand.position = Vector3(-0.02, -0.6, -0.38)
	wand.rotation.z = 0.2
	camera.add_child(wand)

	var torus := TorusMesh.new()
	torus.inner_radius = 0.029
	torus.outer_radius = 0.036
	var ring := MeshInstance3D.new()
	ring.mesh = torus
	ring.material_override = pink
	ring.rotation.x = PI / 2.0   # TorusMesh lies flat; stand it up to face the camera
	wand.add_child(ring)

	Shapes.cylinder(wand, 0.0035, 0.24, Vector3(0, -0.035 - 0.12, 0), pink, 0.0045)

	var disc := CylinderMesh.new()
	disc.top_radius = 0.03
	disc.bottom_radius = 0.03
	disc.height = 0.0005
	film = MeshInstance3D.new()
	film.mesh = disc
	film.material_override = bubble_mat
	film.rotation.x = PI / 2.0
	wand.add_child(film)

	ring_anchor = Node3D.new()
	wand.add_child(ring_anchor)


func pump(pushes: int = 1) -> void:
	if juice >= 100.0:
		return
	juice = minf(100.0, juice + pump_amount * pushes)
	bottle.press()
	sfx.play("pump", -4.0, randf_range(0.9, 1.1))


func reset_practice(rotation_total: int) -> void:
	if current != null:
		current.node.queue_free()
		current = null
	for bubble in bubbles:
		bubble.node.queue_free()
	bubbles.clear()
	juice = start_juice
	must_release = false
	previous_rotation_rps = 0.0
	last_rotation_total = rotation_total
	sfx.set_blow(0.0)
	bottle.show_juice(juice)


## True if the boss would see bubbles: one on the wand or any still inside the cubicle.
func has_evidence() -> bool:
	if current != null:
		return true
	for b in bubbles:
		if not b.outside:
			return true
	return false


## Called every frame. `active` is false while the chair isn't facing the window.
func update_bubbles(delta: float, active: bool, blow: float) -> void:
	_update_wand(delta, active)
	if not active and current != null:
		_pop(current, false)   # spun around mid-bubble
		current = null
	if not active:
		blow = 0.0

	if blow <= 0.0:
		must_release = false
	if active and blow > 0.0 and current == null and not must_release and juice >= start_cost:
		_start_bubble()
	if current != null:
		_grow(delta, blow)
	sfx.set_blow(blow if current != null and juice > 0.0 else 0.0)

	for i in range(bubbles.size() - 1, -1, -1):
		_fly(bubbles[i], delta)


func _update_wand(delta: float, active: bool) -> void:
	var target_y := -0.14 if active else -0.6
	wand.position.y = lerpf(wand.position.y, target_y, minf(1.0, delta * 10.0))
	film.visible = juice >= start_cost and current == null
	bottle.show_juice(juice)


func _start_bubble() -> void:
	juice -= start_cost
	var b := Bubble.new()
	b.r = min_radius
	b.node = MeshInstance3D.new()
	b.node.mesh = sphere_mesh
	b.node.material_override = bubble_mat
	b.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.seed = randf()
	b.node.set_instance_shader_parameter("seed", b.seed)
	b.pop_r = 0.07 + 0.24 * pow(randf(), 0.75)
	b.wob = randf() * TAU
	b.life = randf_range(4.0, 7.0)
	add_child(b.node)
	current = b
	_place_on_wand(b)
	previous_rotation_rps = 0.0


func _grow(delta: float, blow: float) -> void:
	var b := current
	if blow > 0.0 and juice > 0.0:
		b.r += grow_rate * blow * (1.0 - b.r / max_radius) * delta
		juice = maxf(0.0, juice - delta * (4.0 + b.r * 70.0) * blow)
	elif blow <= 0.0:
		_launch()
		return

	# blowing too hard makes it pop sooner
	var pop_at := b.pop_r * (1.0 - 0.3 * maxf(0.0, blow - hard_blow) / (1.0 - hard_blow))
	var stress := b.r / pop_at
	if stress >= 1.0:
		_splat_on_wand()
		return
	b.wob += delta * (6.0 + stress * 12.0)
	b.amp = 0.03 + 0.25 * pow(stress, 4.0)
	_place_on_wand(b)


func _place_on_wand(b: Bubble) -> void:
	var forward := -camera.global_basis.z
	var origin := screen_wand_spawn_position if screen_wand_spawn_enabled else ring_anchor.global_position
	b.node.global_position = origin + forward * b.r * 0.95
	_shape(b)


## Lets the bubble go, aimed at a random spot in the window.
func _launch() -> void:
	var b := current
	current = null
	var half := window_zone.size / 2.0
	var aim := Vector3(randf_range(-half.x, half.x) * 0.5, randf_range(-half.y, half.y) * 0.4, 0.0)
	b.target = window_zone.to_global(aim)
	var dir := (b.target - b.node.global_position).normalized()
	b.vel = dir * 0.95 / (1.0 + b.r * 5.0)
	bubbles.append(b)
	released.emit(b.r)


func _fly(b: Bubble, delta: float) -> void:
	b.age += delta
	var p := b.node.global_position
	var outward := -window_zone.global_basis.z.normalized()
	if b.outside:
		var side := window_zone.global_basis.x.normalized()
		var target_vel := outward * 0.25 + side * (0.35 + sin(b.age + b.seed * 9.0) * 0.1) + Vector3.UP * 0.15
		b.vel = b.vel.lerp(target_vel, minf(1.0, 0.5 * delta))
	else:
		# drift toward the window; small bubbles get pushed around by the air more than big ones
		var wander := 0.08 / (1.0 + b.r * 8.0)
		var toward := outward if b.in_window else (b.target - p).normalized()
		var target_vel := toward * draft + Vector3(sin(b.age * 1.3 + b.seed * 10.0) * wander, -0.02 + cos(b.age * 0.9 + b.seed * 7.0) * wander * 0.5, 0.0)
		b.vel = b.vel.lerp(target_vel, minf(1.0, 0.7 * delta))
	p += b.vel * delta
	b.node.global_position = p
	b.wob += delta * 5.0
	b.amp = lerpf(b.amp, 0.03, delta * 2.0)
	_shape(b)

	if b.outside:
		b.out_t += delta
		b.node.set_instance_shader_parameter("fade", clampf(b.life - b.out_t, 0.0, 1.0))
		if b.out_t >= b.life:
			_remove(b)
		return

	var r := b.r
	var was_in_window := b.in_window
	# The negative Z margin grows the zone by r toward the room. Without it, big bubbles leave
	# the cubicle zone (which shrinks by r) before reaching this one, and pop in the gap.
	b.in_window = window_zone.contains(p, Vector3(r * 0.6, r * 0.6, -r))
	if b.in_window:
		return
	if b.age < LAUNCH_GRACE:
		return   # the wand is low, so a big bubble starts out overlapping the counter
	if cubicle_zone.contains(p, Vector3.ONE * r * 0.85) and b.age < max_inside_time:
		return
	if was_in_window and not cubicle_zone.contains(p):
		# made it through the window
		b.outside = true
		var points := roundi(5.0 + 2200.0 * r * r)
		scored.emit(points, _size_label(r), p, r)
		sfx.play("ding", -10.0 + r * 30.0, 1.4 - r * 2.0)
	else:
		_pop(b, false)   # hit a wall, the window frame, the desk or the floor


func _shape(b: Bubble) -> void:
	var s := sin(b.wob)
	b.node.scale = Vector3(b.r * (1.0 + b.amp * s), b.r * (1.0 - b.amp * s), b.r * (1.0 + b.amp * 0.5 * cos(b.wob * 1.3)))


func _splat_on_wand() -> void:
	_pop(current, true)
	current = null
	must_release = true
	splatted.emit()


func _pop(b: Bubble, on_wand: bool) -> void:
	_burst(b.node.global_position, b.r)
	sfx.play("pop", 0.0 if on_wand else -4.0, randf_range(0.9, 1.2) - b.r)
	_remove(b)


func _remove(b: Bubble) -> void:
	bubbles.erase(b)
	b.node.queue_free()


func _burst(at: Vector3, r: float) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 16
	p.explosiveness = 1.0
	p.lifetime = 0.45
	p.mesh = drop_mesh
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE_SURFACE
	p.emission_sphere_radius = r
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -2.0, 0)
	add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)


func _size_label(r: float) -> String:
	for entry in SIZE_LABELS:
		if r < entry[0]:
			return entry[1]
	return ""
	


func update_bubbles_from_rotations(
	delta: float,
	active: bool,
	rotation_total: int,
	rps: float
) -> void:

	_update_wand(delta, active)

	# If the player turns away from the window, pop the bubble.
	if not active:
		if current != null:
			_pop(current, false)
			current = null

	# First packet: remember the current count without growing a bubble.
	if not rotation_input_initialized:
		last_rotation_total = rotation_total
		rotation_input_initialized = true

	# Count how many NEW rotations happened.
	var new_rotations := rotation_total - last_rotation_total
	last_rotation_total = rotation_total

	# If the blower stops, release the bubble.
	if rps <= 0.01:
		if current != null:
			_launch()

		must_release = false
		previous_rotation_rps = 0.0

	# Only grow bubbles when facing the window.
	elif active and new_rotations > 0 and not must_release:

		if current == null and juice >= start_cost:
			_start_bubble()

		if current != null:
			for i in range(new_rotations):
				if current == null:
					break

				_grow_by_rotation(rps)

	# Update sound.
	sfx.set_blow(
		0.5 if current != null and juice > 0.0 else 0.0
	)

	# Keep floating bubbles moving.
	for i in range(bubbles.size() - 1, -1, -1):
		_fly(bubbles[i], delta)


func _grow_by_rotation(rps: float) -> void:
	var b := current

	if b == null:
		return

	if juice <= 0.0:
		_launch()
		return

	if rps > max_blow_rps:
		_splat_on_wand()
		return

	# Within the speed limit, faster spinning gives a small growth bonus.
	var growth := ROTATION_NORMAL_GROWTH

	if rps >= TARGET_MIN_RPS:
		growth = ROTATION_STEADY_GROWTH

	b.r = minf(max_radius, b.r + growth)

	juice = maxf(0.0, juice - 0.45)
	previous_rotation_rps = rps

	var stress := b.r / max_radius
	b.wob += 0.3
	b.amp = 0.03 + 0.25 * pow(stress, 4.0)

	_place_on_wand(b)

	if b.r >= max_radius:
		_splat_on_wand()
