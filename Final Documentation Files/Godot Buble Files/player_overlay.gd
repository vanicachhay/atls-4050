extends Control
## Screen-space first-person art. Inspector values are in 1280x720 reference pixels.
## Attach to Game/PlayerOverlay/ActionArt. Art is always over the 3D world.

@export_group("Animated sprite sheets")
@export var wand_animations: SpriteFrames  ## Names: idle, blowing, dunk, ready, empty
@export var work_animations: SpriteFrames  ## Names: idle, typing

@export_group("Static PNG fallbacks")
@export var window_wand_texture: Texture2D
@export var wet_wand_texture: Texture2D
@export var dunk_texture: Texture2D
@export var work_hands_texture: Texture2D
@export var bubble_texture: Texture2D

@export_group("Wand - bottom center")
@export var wand_offset := Vector2(15, -170) ## relative to bottom center, in reference pixels
@export_range(0.25, 6.0, 0.05) var wand_scale := 2.5
@export var wand_art_size := Vector2(256, 256) ## static PNG drawing size before scale
@export var wand_opening_offset := Vector2(32, 0) ## opening relative to center of WAND art (unscaled)
@export_range(0.1, 10.0, 0.1) var bubble_depth := 1.0 ## world units in front of camera

@export_group("Desk - bottom center")
@export var work_offset := Vector2(0, -115)
@export_range(0.25, 6.0, 0.05) var work_scale := 2.0
@export var work_art_size := Vector2(320, 160)

@export_group("Options")
@export var scale_with_window := true
@export var show_placeholder_labels := false
@export var show_2d_bubble_preview := false ## 3D bubble is visible by default
@export_range(0.1, 3.0, 0.05) var dunk_animation_seconds := 0.7
@export_range(0.05, 1.0, 0.01) var typing_animation_seconds := 0.35
@export_range(0.05, 1.0, 0.05) var rotation_animation_hold_seconds := 0.30 ## Prevent flicker between Hall pulses

var facing_window := true
var facing_desk := false
var working := false
var blowing := false
var bubble_radius := 0.0
var juice := 100.0
var active := false
var dunk_seconds := 0.0
var dunk_target := Vector2.ZERO
var work_pulse := 0.0
var rotation_animation_timer := 0.0
var previous_rotation_total := -1

var wand_visual: Node2D
var work_visual: Node2D
var wand_sprite: AnimatedSprite2D
var work_sprite: AnimatedSprite2D
var bubble_release_point: Marker2D
var state_label: Label

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	wand_visual = Node2D.new()
	wand_visual.name = "WandVisual"
	add_child(wand_visual)
	wand_sprite = AnimatedSprite2D.new()
	wand_sprite.name = "WandSprite"
	wand_sprite.sprite_frames = wand_animations
	wand_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	wand_visual.add_child(wand_sprite)
	bubble_release_point = Marker2D.new()
	bubble_release_point.name = "BubbleReleasePoint"
	wand_visual.add_child(bubble_release_point)
	work_visual = Node2D.new()
	work_visual.name = "WorkVisual"
	add_child(work_visual)
	work_sprite = AnimatedSprite2D.new()
	work_sprite.name = "WorkSprite"
	work_sprite.sprite_frames = work_animations
	work_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	work_visual.add_child(work_sprite)
	state_label = Label.new()
	state_label.name = "PlaceholderLabel"
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	state_label.add_theme_font_size_override("font_size", 18)
	state_label.add_theme_color_override("font_color", Color("fff3cb"))
	state_label.add_theme_color_override("font_outline_color", Color("231b33"))
	state_label.add_theme_constant_override("outline_size", 4)
	add_child(state_label)
	# Force the blowing clip to loop even if its SpriteFrames setting was missed.
	if wand_animations != null and wand_animations.has_animation("blowing"):
		wand_animations.set_animation_loop("blowing", true)
	_update_layout()

func _process(delta: float) -> void:
	dunk_seconds = maxf(0.0, dunk_seconds - delta)
	work_pulse = maxf(0.0, work_pulse - delta)
	rotation_animation_timer = maxf(0.0, rotation_animation_timer - delta)
	_update_layout()
	wand_visual.visible = active and facing_window
	work_visual.visible = active and facing_desk
	wand_sprite.visible = wand_visual.visible and wand_animations != null
	work_sprite.visible = work_visual.visible and work_animations != null
	_play_if_available(wand_sprite, _wand_animation())
	_play_if_available(work_sprite, "typing" if work_pulse > 0.0 else "idle")
	state_label.visible = active and show_placeholder_labels
	if state_label.visible:
		state_label.text = "BUSY WORK: SPAM KEYS" if facing_desk else "DUNKING" if dunk_seconds > 0.0 else "BLOWING" if blowing else "READY TO BLOW"
	queue_redraw()

func _reference_scale() -> float:
	if not scale_with_window:
		return 1.0
	return minf(size.x / 1280.0, size.y / 720.0)

func _update_layout() -> void:
	var s := _reference_scale()
	wand_visual.position = Vector2(size.x * 0.5, size.y) + wand_offset * s
	wand_visual.scale = Vector2.ONE * wand_scale * s
	bubble_release_point.position = wand_opening_offset
	if dunk_seconds > 0.0:
		var progress := 1.0 - dunk_seconds / dunk_animation_seconds
		var amount := smoothstep(0.0, 0.43, progress) * (1.0 - smoothstep(0.57, 1.0, progress))
		var ring_target := get_global_transform().affine_inverse() * dunk_target + Vector2(0.0, 12.0 * s)
		wand_visual.position = wand_visual.position.lerp(ring_target - wand_opening_offset * wand_scale * s, amount)
	work_visual.position = Vector2(size.x * 0.5, size.y) + work_offset * s
	work_visual.scale = Vector2.ONE * work_scale * s
	if state_label != null:
		state_label.position = Vector2(0, size.y - 42 * s)
		state_label.size = Vector2(size.x, 30 * s)

func _wand_animation() -> String:
	# No "dunk" clip yet: without this check the fallback plays "blowing" while reloading.
	if dunk_seconds > 0.0 and wand_animations != null and wand_animations.has_animation("dunk"):
		return "dunk"
	if juice <= 0.0:
		return "empty"
	if blowing:
		return "blowing"
	return "ready" if juice > 0.0 else "idle"

func _play_if_available(sprite: AnimatedSprite2D, name: String) -> void:
	if not sprite.visible or sprite.sprite_frames == null:
		return
	var frames := sprite.sprite_frames
	if not frames.has_animation(name):
		name = "idle" if frames.has_animation("idle") else frames.get_animation_names()[0] if not frames.get_animation_names().is_empty() else ""
	if name == "":
		return
	if sprite.animation != name:
		sprite.play(name)
	elif not sprite.is_playing() and frames.get_animation_loop(name):
		sprite.play(name)

func set_action_state(window_side: bool, desk_side: bool, is_working: bool, is_blowing: bool, radius: float, juice_amount: float) -> void:
	active = true
	facing_window = window_side
	facing_desk = desk_side
	working = is_working
	blowing = is_blowing
	bubble_radius = maxf(0.0, radius)
	juice = clampf(juice_amount, 0.0, 100.0)

## Called every game frame. Uses the same visual state for keyboard B and ESP rotations.
## Keyboard input responds instantly; the physical sensor gets a small anti-flicker delay.
func update_blow_animation_input(window_side: bool, keyboard_blow: float, controller_connected: bool, rotation_total: int, rotation_rps: float) -> void:
	if not window_side:
		blowing = false
		rotation_animation_timer = 0.0
		previous_rotation_total = rotation_total
		return
	if not controller_connected:
		blowing = keyboard_blow > 0.05
		rotation_animation_timer = 0.0
		previous_rotation_total = -1
		return
	if previous_rotation_total < 0 or rotation_total < previous_rotation_total:
		previous_rotation_total = rotation_total
	elif rotation_total > previous_rotation_total:
		rotation_animation_timer = rotation_animation_hold_seconds
		previous_rotation_total = rotation_total
	# The timer holds the visual briefly between pulses, not the bubble gameplay.
	blowing = rotation_animation_timer > 0.0

func on_dunk(at: Vector2) -> void:
	dunk_target = at
	# A new shake during the return stroke keeps the ring at the jug.
	if dunk_seconds <= 0.0:
		dunk_seconds = dunk_animation_seconds
	else:
		dunk_seconds = maxf(dunk_seconds, dunk_animation_seconds * 0.55)
	if wand_sprite != null and wand_animations != null and wand_animations.has_animation("dunk"):
		wand_sprite.stop()
		wand_sprite.play("dunk")

func on_work_key() -> void:
	# Only extends the pulse: _process plays "typing" while it lasts. Restarting here would
	# rewind to frame 0 on every press, so spamming keys would never get past the first frames.
	work_pulse = typing_animation_seconds

## A world point directly in front of the camera, visually aligned with the wand opening.
func get_bubble_spawn_position(camera: Camera3D) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var screen_point := bubble_release_point.global_position
	return camera.project_ray_origin(screen_point) + camera.project_ray_normal(screen_point) * bubble_depth

func _draw() -> void:
	if not active:
		return
	if facing_window:
		if wand_animations == null:
			_draw_static_or_placeholder(wand_visual.position, wand_visual.scale.x, window_wand_texture if dunk_seconds <= 0.0 else dunk_texture, wand_art_size, Color("ff79ae"), true)
		if show_2d_bubble_preview and blowing and bubble_radius > 0.0:
			var center := bubble_release_point.global_position
			var radius := clampf(bubble_radius * 500.0 * _reference_scale(), 12.0, 150.0)
			draw_arc(center, radius, 0.0, TAU, 48, Color("aaf3ff"), 3.0, true)
	elif facing_desk and work_animations == null:
		_draw_static_or_placeholder(work_visual.position, work_visual.scale.x, work_hands_texture, work_art_size, Color("d9aa85"), false)

func _draw_static_or_placeholder(center: Vector2, factor: float, texture: Texture2D, art_dimensions: Vector2, color: Color, wand: bool) -> void:
	var drawn_size := art_dimensions * factor
	var rect := Rect2(center - drawn_size * 0.5, drawn_size)
	if texture != null:
		draw_texture_rect(texture, rect, false)
		return
	if not show_placeholder_labels:
		return
	# Simple transparent stand-ins until PNGs or SpriteFrames are assigned.
	draw_rect(rect, Color(color.r, color.g, color.b, 0.12), true)
	draw_rect(rect, color, false, maxf(1.0, 2.0 * _reference_scale()))
	if wand:
		var opening := bubble_release_point.global_position
		draw_line(center + Vector2(0, drawn_size.y * 0.35), opening, color, 7.0 * _reference_scale())
		draw_arc(opening, 24.0 * factor, 0.0, TAU, 32, color, 5.0 * _reference_scale(), true)
