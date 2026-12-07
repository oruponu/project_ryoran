class_name ChoiceButton

extends Button


const UNDERLINE_THICKNESS = 3.0
const UNDERLINE_GAP = 2.0
const MIN_SIZE = Vector2(56, 56)
const GROW_SEC = 0.15
const SHRINK_SEC = 0.1


var underline_ratio: float = 0.0:
	set(value):
		underline_ratio = value
		queue_redraw()

var _tween: Tween = null


func _init() -> void:
	toggle_mode = true
	focus_mode = FOCUS_NONE
	theme_type_variation = &"ChoiceButton"
	custom_minimum_size = MIN_SIZE
	toggled.connect(_on_toggled)


func _draw() -> void:
	if underline_ratio > 0.0:
		draw_rect(drawn_underline_rect(), WaTheme.SHU)


static func motion_sec(ratio: float, pressed: bool) -> float:
	return GROW_SEC * (1.0 - ratio) if pressed else SHRINK_SEC * ratio


func underline_rect() -> Rect2:
	var font := get_theme_font(&"font")
	var font_size := get_theme_font_size(&"font_size")
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var text_bottom := size.y / 2.0 + font.get_height(font_size) / 2.0
	var top := minf(text_bottom + UNDERLINE_GAP, size.y - UNDERLINE_THICKNESS)
	return Rect2((size.x - text_width) / 2.0, top, text_width, UNDERLINE_THICKNESS)


func drawn_underline_rect() -> Rect2:
	var full := underline_rect()
	var width := full.size.x * underline_ratio
	return Rect2(full.get_center().x - width / 2.0, full.position.y, width, full.size.y)


func snap_underline() -> void:
	_stop_tween()
	underline_ratio = 1.0 if button_pressed else 0.0


func _stop_tween() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null


func _on_toggled(pressed: bool) -> void:
	_stop_tween()
	var duration := motion_sec(underline_ratio, pressed)
	if duration <= 0.0:
		return
	_tween = create_tween()
	_tween.tween_property(self, "underline_ratio", 1.0 if pressed else 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT if pressed else Tween.EASE_IN)
