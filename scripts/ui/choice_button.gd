class_name ChoiceButton

extends Button


const UNDERLINE_THICKNESS = 3.0
const UNDERLINE_GAP = 2.0
const MIN_SIZE = Vector2(56, 56)


func _init() -> void:
	toggle_mode = true
	focus_mode = FOCUS_NONE
	theme_type_variation = &"ChoiceButton"
	custom_minimum_size = MIN_SIZE
	toggled.connect(func(_pressed: bool) -> void: queue_redraw())


func _draw() -> void:
	if button_pressed:
		draw_rect(underline_rect(), WaTheme.SHU)


func underline_rect() -> Rect2:
	var font := get_theme_font(&"font")
	var font_size := get_theme_font_size(&"font_size")
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_bottom := size.y / 2.0 + font.get_height(font_size) / 2.0
	var top := minf(text_bottom + UNDERLINE_GAP, size.y - UNDERLINE_THICKNESS)
	return Rect2((size.x - text_width) / 2.0, top, text_width, UNDERLINE_THICKNESS)
