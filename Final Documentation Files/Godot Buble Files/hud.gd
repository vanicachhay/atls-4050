class_name Hud
extends CanvasLayer

## Score, clock, bubble juice bar, status, score popups and the title / intro / game-over screens.

const NOTES_FONT := preload("res://art/fonts/Sticky Notes.ttf")
const STICKY_NOTE := preload("res://art/ui/sticky_note.png")
const NOTE_INK := Color("001855ff")

const PINK := Color("ffffffff")
const INK := Color("000000ff")

@export var show_score := true      ## bubble score panel, top left
@export var show_play_hud := false  ## extra gameplay HUD: clock, bars and controls

var root: Control
var score_box: PanelContainer
var score_label: Label
var sub_label: Label
var clock_label: Label
var juice_bar: ProgressBar
var status_label: Label
var hint_label: Label
var bubble_pop_label: Label
var bubble_pop_tween: Tween
var controller_label: Label
var splat: ColorRect
var screen: Control
var screen_card: PanelContainer
var screen_card_style: StyleBoxFlat
var title_note_style: StyleBoxTexture
var screen_title: Label
var screen_body: Label
var key_prompt: Label
var tutorial_caption: Label
var play_ui: Array[Control] = []
var playing := false


func _ready() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Fredoka", "Arial Rounded MT Bold", "Avenir Next", "Helvetica Neue", "Arial"])
	font.font_weight = 600
	theme.default_font = font
	root.theme = theme
	add_child(root)

	# score (top left)
	score_box = _panel_box()
	_place(score_box, Control.PRESET_TOP_LEFT)
	score_box.offset_left += 6.0
	score_box.offset_top += 7.0
	score_box.rotation = -0.054
	score_box.add_theme_stylebox_override("panel", _sticky_style(26.0, 25.0))
	var score_lines := score_box.get_child(0)
	score_lines.add_child(_handwritten("Dilly Dally Score:", 28))
	score_label = _handwritten("0", 44)
	score_lines.add_child(score_label)
	sub_label = _handwritten("0 bubbles · biggest —", 20)
	score_lines.add_child(sub_label)

	# clock (top right)
	var clock_box := _panel_box()
	_place(clock_box, Control.PRESET_TOP_RIGHT)
	clock_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var col: VBoxContainer = clock_box.get_child(0)
	col.add_child(_label("Hell", 13, INK.lightened(0.4), HORIZONTAL_ALIGNMENT_RIGHT))
	clock_label = _label("9:00 AM", 34, INK, HORIZONTAL_ALIGNMENT_RIGHT)
	col.add_child(clock_label)
	col.add_child(_label("survive until 5:00 PM", 14, INK.lightened(0.25), HORIZONTAL_ALIGNMENT_RIGHT))

	# bubble juice (bottom left)
	var juice_box := _panel_box()
	_place(juice_box, Control.PRESET_BOTTOM_LEFT)
	juice_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	juice_box.get_child(0).add_child(_label("BUBBLE JUICE", 13, INK.lightened(0.4)))
	juice_bar = ProgressBar.new()
	juice_bar.custom_minimum_size = Vector2(260, 18)
	juice_bar.show_percentage = false
	juice_bar.add_theme_stylebox_override("background", _style(Color(0, 0, 0, 0.12), 9))
	juice_bar.add_theme_stylebox_override("fill", _style(Color("8fd8ff"), 9))
	juice_box.get_child(0).add_child(juice_bar)

	# status (bottom right)
	status_label = _label("", 20, Color.WHITE)
	var status_style := _style(Color(0, 0, 0, 0.55), 12)
	status_style.content_margin_left = 14
	status_style.content_margin_right = 14
	status_style.content_margin_top = 6
	status_style.content_margin_bottom = 6
	status_label.add_theme_stylebox_override("normal", status_style)
	root.add_child(status_label)
	# Bottom right sits behind the work hand; top right is free while the clock is off.
	_place(status_label, Control.PRESET_BOTTOM_RIGHT if show_play_hud else Control.PRESET_TOP_RIGHT)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	status_label.grow_vertical = Control.GROW_DIRECTION_BEGIN if show_play_hud else Control.GROW_DIRECTION_END

	controller_label = _label("", 12, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	root.add_child(controller_label)
	controller_label.visible = show_play_hud
	controller_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	controller_label.offset_bottom -= 52
	controller_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	controller_label.grow_vertical = Control.GROW_DIRECTION_BEGIN

	hint_label = _label("", 15, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	hint_label.add_theme_stylebox_override("normal", status_style.duplicate())
	root.add_child(hint_label)
	hint_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 16)
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH

	bubble_pop_label = _label("woah slow down bud.", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	bubble_pop_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	bubble_pop_label.add_theme_constant_override("outline_size", 8)
	root.add_child(bubble_pop_label)
	bubble_pop_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 120)
	bubble_pop_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bubble_pop_label.modulate.a = 0.0

	play_ui = [score_box, clock_box, juice_box, status_label, hint_label]

	splat = ColorRect.new()
	splat.color = Color(0.0, 0.635, 0.898, 0.392)
	splat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(splat)
	splat.set_anchors_preset(Control.PRESET_FULL_RECT)

	_build_screen()
	_build_key_prompt()
	_build_tutorial_caption()
	show_play_ui(false)


func _build_screen() -> void:
	screen = ColorRect.new()
	(screen as ColorRect).color = Color(0.08, 0.1, 0.18, 0.6)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)   # also sizes it, or it stays 0x0 in the corner

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	screen_card = PanelContainer.new()
	var style := _style(Color("fffdf6"), 22)
	style.content_margin_left = 34
	style.content_margin_right = 34
	style.content_margin_top = 26
	style.content_margin_bottom = 26
	style.shadow_color = Color(0, 0, 0, 0.3)
	style.shadow_offset = Vector2(0, 8)
	style.shadow_size = 2
	screen_card_style = style
	title_note_style = _sticky_style(42.0, 32.0)
	screen_card.add_theme_stylebox_override("panel", screen_card_style)
	screen_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(screen_card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	screen_card.add_child(col)
	screen_title = _label("", 52, PINK, HORIZONTAL_ALIGNMENT_CENTER)
	screen_title.add_theme_color_override("font_outline_color", Color("7ce7ff"))
	screen_title.add_theme_constant_override("outline_size", 6)
	col.add_child(screen_title)
	screen_body = _label("", 18, INK, HORIZONTAL_ALIGNMENT_CENTER)
	screen_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen_body.custom_minimum_size = Vector2(480, 0)
	col.add_child(screen_body)


func _build_tutorial_caption() -> void:
	# Keep the caption in front of the first-person hand art.
	layer = 3
	var row := CenterContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_bottom = -53
	row.offset_top = -143
	tutorial_caption = _label("", 26, Color("fffdf6"), HORIZONTAL_ALIGNMENT_CENTER)
	tutorial_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var background := _style(Color(0.039, 0.051, 0.078, 0.0), 11)
	background.set_content_margin_all(10.0)
	background.content_margin_left = 24.0
	background.content_margin_right = 24.0
	tutorial_caption.add_theme_stylebox_override("normal", background)
	row.add_child(tutorial_caption)
	set_tutorial_caption("")


func set_tutorial_caption(text: String, skippable := false) -> void:
	tutorial_caption.visible = not text.is_empty()
	tutorial_caption.text = text
	set_key_prompt("press space to skip tutorial" if skippable else "")


func _build_key_prompt() -> void:
	var inset := MarginContainer.new()
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(inset)
	inset.z_index = 1
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inset.add_theme_constant_override("margin_right", 6)
	inset.add_theme_constant_override("margin_bottom", 10)

	key_prompt = _label("", 12, Color("ffffffff"), HORIZONTAL_ALIGNMENT_RIGHT)
	key_prompt.size_flags_horizontal = Control.SIZE_SHRINK_END
	key_prompt.size_flags_vertical = Control.SIZE_SHRINK_END
	var background := _style(Color(0.039, 0.051, 0.078, 0.0), 9)
	background.set_content_margin_all(9.0)
	background.content_margin_left = 14.0
	background.content_margin_right = 14.0
	key_prompt.add_theme_stylebox_override("normal", background)
	inset.add_child(key_prompt)
	set_key_prompt("")


func set_key_prompt(text: String) -> void:
	key_prompt.text = text
	key_prompt.visible = not text.is_empty()


# ---------- helpers ----------

func _label(text: String, size: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _sticky_style(horizontal: float, vertical: float) -> StyleBoxTexture:
	var paper := StyleBoxTexture.new()
	paper.texture = STICKY_NOTE
	for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		paper.set_texture_margin(edge, 39.0)
	paper.content_margin_left = horizontal
	paper.content_margin_right = horizontal
	paper.content_margin_top = vertical
	paper.content_margin_bottom = vertical
	return paper


func _handwritten(text: String, size: int) -> Label:
	var note := _label(text, size, NOTE_INK)
	note.add_theme_font_override("font", NOTES_FONT)
	return note


func _style(color: Color, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	return s


## A rounded white panel with a column inside it (get_child(0)).
func _panel_box() -> PanelContainer:
	var box := PanelContainer.new()
	var style := _style(Color(1.0, 0.99, 0.96, 0.9), 14)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	box.add_theme_stylebox_override("panel", style)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	box.add_child(col)
	root.add_child(box)
	return box


func _place(c: Control, preset: Control.LayoutPreset) -> void:
	if c.get_parent() == null:
		root.add_child(c)
	c.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 16)


# ---------- what the game calls ----------

func show_play_ui(on: bool) -> void:
	playing = on
	for c in play_ui:
		c.visible = on and show_play_hud
	score_box.visible = on and show_score
	clock_label.visible = on and show_play_hud
	bubble_pop_label.visible = on
	if not on:
		bubble_pop_label.modulate.a = 0.0


func set_score(score: int, count: int, biggest: float) -> void:
	score_label.text = str(score)
	var big := "—" if biggest <= 0.0 else "%d cm" % roundi(biggest * 200.0)
	sub_label.text = "%d bubbles · biggest %s" % [count, big]


func set_clock(text: String) -> void:
	clock_label.text = text


func set_juice(amount: float) -> void:
	juice_bar.value = amount
	var fill: StyleBoxFlat = juice_bar.get_theme_stylebox("fill")
	fill.bg_color = Color("ff8a8a") if amount < 10.0 else Color("8fd8ff")


## kind: "busy", "idle" or "" (neutral)
func set_status(text: String, kind := "") -> void:
	status_label.text = text
	status_label.visible = playing and show_play_hud and not text.is_empty()
	var style: StyleBoxFlat = status_label.get_theme_stylebox("normal")
	match kind:
		"busy": style.bg_color = Color(0.16, 0.63, 0.35, 0.9)
		"idle": style.bg_color = Color(0.86, 0.55, 0.08, 0.92)
		_: style.bg_color = Color(0, 0, 0, 0.55)


func set_hint(text: String) -> void:
	hint_label.text = text
	hint_label.visible = playing and show_play_hud and not text.is_empty()


func set_controller(text: String) -> void:
	controller_label.text = text


func show_bubble_pop() -> void:
	if not playing:
		return
	if bubble_pop_tween:
		bubble_pop_tween.kill()
	bubble_pop_label.modulate.a = 1.0
	bubble_pop_tween = create_tween()
	bubble_pop_tween.tween_interval(1.4)
	bubble_pop_tween.tween_property(bubble_pop_label, "modulate:a", 0.0, 0.4)


func popup(text: String, at: Vector2, big: bool) -> void:
	if not playing:
		return
	var l := _label(text, 30 if big else 30, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_outline_color", PINK)
	l.add_theme_constant_override("outline_size", 1)
	root.add_child(l)
	l.reset_size()
	l.position = at - l.size / 2.0
	var tween := create_tween().set_parallel()
	tween.tween_property(l, "position:y", l.position.y - 80.0, 1.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(l, "modulate:a", 0.0, 1.2).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(l.queue_free)


## Soap in your face.
func flash_splat() -> void:
	splat.color.a = 0.6
	create_tween().tween_property(splat, "color:a", 0.0, 0.7)


func show_screen(title: String, body: String, prompt: String) -> void:
	screen.visible = true
	var is_title := body.is_empty()
	screen_card.add_theme_stylebox_override("panel", title_note_style)
	screen_card.custom_minimum_size = Vector2(370, 290) if is_title else Vector2.ZERO
	screen_title.text = title
	screen_title.visible = not title.is_empty()
	if is_title:
		screen_card.add_theme_stylebox_override("panel", title_note_style)
		screen_title.add_theme_font_override("font", NOTES_FONT)
		screen_title.add_theme_color_override("font_color", NOTE_INK)
		screen_title.add_theme_constant_override("outline_size", 0)
		screen_title.add_theme_font_size_override("font_size", 75)
	else:
		screen_card.add_theme_stylebox_override("panel", title_note_style)
		screen_title.remove_theme_font_override("font")
		screen_title.add_theme_color_override("font_color", PINK)
		screen_title.add_theme_constant_override("outline_size", 6)
		screen_title.add_theme_font_size_override("font_size", 60)
	if title == "You're Fired.":
		screen_title.add_theme_font_override("font", NOTES_FONT)
		screen_title.add_theme_color_override("font_color", Color("ac0006ff"))
		screen_title.add_theme_constant_override("outline_size", 0)
		screen_title.add_theme_font_size_override("font_size", 75)
	screen_body.text = body
	screen_body.add_theme_font_override("font", NOTES_FONT)
	screen_body.add_theme_color_override("font_color", NOTE_INK)
	screen_body.visible = not body.is_empty()
	set_key_prompt(prompt)


func hide_screen() -> void:
	screen.visible = false
	set_key_prompt("")
