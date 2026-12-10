class_name DeskMessenger
extends SubViewport

const MAX_VISIBLE_MESSAGES := 3

var thread: VBoxContainer
var display_material: StandardMaterial3D


func _ready() -> void:
	size = Vector2i(840, 504)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS

	var layout := VBoxContainer.new()
	add_child(layout)
	layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout.add_theme_constant_override("separation", 0)

	var header := _panel(Color("223653"), 0, 22, 12)
	layout.add_child(header)
	var heading := VBoxContainer.new()
	heading.add_theme_constant_override("separation", 0)
	header.add_child(heading)
	heading.add_child(_label("Average Corporate Workplace", 18, Color("b2c3dd")))
	heading.add_child(_label("Inner voice", 38, Color.WHITE))

	var paper := _panel(Color("e7edf4"), 0, 22, 10)
	paper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(paper)
	thread = VBoxContainer.new()
	thread.alignment = BoxContainer.ALIGNMENT_END
	thread.add_theme_constant_override("separation", 7)
	paper.add_child(thread)

	display_material = StandardMaterial3D.new()
	display_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	display_material.albedo_texture = get_texture()


func show_messages(messages: Array[String], total: int) -> void:
	for card in thread.get_children():
		thread.remove_child(card)
		card.queue_free()
	for i in range(maxi(0, total - MAX_VISIBLE_MESSAGES), total):
		var last := i == total - 1
		var card := _panel(Color("6bc86bff") if last else Color("4b924cff"), 11, 16, 8)
		card.custom_minimum_size.x = 660.0
		card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		thread.add_child(card)
		var message := _label(messages[i], 28, Color("182a43") if last else Color("101e32ff"))
		message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(message)


func _panel(color: Color, radius: int, horizontal: float, vertical: float) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
