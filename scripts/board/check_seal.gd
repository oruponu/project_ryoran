class_name CheckSeal

extends Node2D


const COLOR = Color("b8322aeb")
const SIZE = 170.0
const CORNER_RADIUS = 12.0
const TILT_DEGREES = -6.0
const RULE_INSET = 10.0
const RULE_WIDTH = 2.0
const FONT_SIZE = 64
const START_SCALE = 1.25
const PRESS_SEC = 0.15
const HOLD_SEC = 0.5
const FADE_SEC = 0.2
const FONT: Font = preload("res://assets/fonts/YujiSyuku-Regular.ttf")
const CHARACTERS: Array[String] = ["王", "手"]


var _tween: Tween = null


func _init() -> void:
	rotation = deg_to_rad(TILT_DEGREES)
	visible = false


func _draw() -> void:
	var rect := Rect2(Vector2.ONE * -SIZE / 2.0, Vector2.ONE * SIZE)
	var face := StyleBoxFlat.new()
	face.bg_color = COLOR
	face.set_corner_radius_all(int(CORNER_RADIUS))
	draw_style_box(face, rect)

	var rule := StyleBoxFlat.new()
	rule.draw_center = false
	rule.border_color = WaTheme.WASHI
	rule.set_border_width_all(int(RULE_WIDTH))
	rule.set_corner_radius_all(int(CORNER_RADIUS - RULE_INSET))
	draw_style_box(rule, rect.grow(-RULE_INSET))

	var row_height := (SIZE - RULE_INSET * 2.0) / CHARACTERS.size()
	var baseline_offset := (FONT.get_ascent(FONT_SIZE) - FONT.get_descent(FONT_SIZE)) / 2.0
	for i in CHARACTERS.size():
		var center_y := rect.position.y + RULE_INSET + row_height * (i + 0.5)
		draw_string(FONT, Vector2(rect.position.x, center_y + baseline_offset), CHARACTERS[i], HORIZONTAL_ALIGNMENT_CENTER, SIZE, FONT_SIZE, WaTheme.WASHI)


func play() -> void:
	cancel()
	visible = true
	modulate.a = 1.0
	scale = Vector2.ONE * START_SCALE

	_tween = create_tween()
	_tween.tween_property(self, "scale", Vector2.ONE, PRESS_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(HOLD_SEC)
	_tween.tween_property(self, "modulate:a", 0.0, FADE_SEC)
	_tween.tween_callback(hide)


func cancel() -> void:
	visible = false
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null


func is_playing() -> bool:
	return _tween != null and _tween.is_valid()
