class_name HintArrow

extends Node2D


const COLOR = Color("1f4e79")
const WIDTHS: Array[float] = [12.0, 9.0, 7.0]
const ALPHAS: Array[float] = [0.9, 0.65, 0.45]
const RIM_ALPHA = 0.7
const RIM_WIDTH = 2.0
const START_GAP = 20.0
const TIP_GAP = 12.0
const HEAD_LENGTH_RATIO = 2.4
const HEAD_HALF_WIDTH_RATIO = 1.6


var rank: int = 1
var _from := Vector2.ZERO
var _to := Vector2.ZERO


func setup(from: Vector2, to: Vector2, arrow_rank: int) -> void:
	_from = from
	_to = to
	rank = arrow_rank
	queue_redraw()


static func body_points(from: Vector2, to: Vector2, width: float) -> PackedVector2Array:
	var direction := (to - from).normalized()
	var side := direction.orthogonal()
	var start := from + direction * START_GAP
	var tip := to - direction * TIP_GAP
	var neck := tip - direction * width * HEAD_LENGTH_RATIO
	var shaft_half := side * width / 2.0
	var head_half := side * width * HEAD_HALF_WIDTH_RATIO
	return PackedVector2Array([
		start + shaft_half, neck + shaft_half, neck + head_half, tip,
		neck - head_half, neck - shaft_half, start - shaft_half,
	])


func _draw() -> void:
	if _from == _to:
		return

	var alpha := ALPHAS[rank - 1]
	var body := body_points(_from, _to, WIDTHS[rank - 1])
	var rim := Geometry2D.offset_polygon(body, RIM_WIDTH / 2.0, Geometry2D.JOIN_ROUND)[0]
	rim.append(rim[0])
	draw_polyline(rim, Color(WaTheme.WASHI, RIM_ALPHA * alpha), RIM_WIDTH)
	draw_colored_polygon(body, Color(COLOR, alpha))
