class_name Board

extends Node2D


@export var piece_scene: PackedScene


const SURFACE_TEXTURE: Texture2D = preload("res://assets/images/wood_board.png")
const STAR_POINTS: Array[Vector2] = [Vector2(210, 210), Vector2(420, 210), Vector2(210, 420), Vector2(420, 420)]
const TEXT_COLOR = WaTheme.SUMI
const LINE_COLOR = Color("3a2410b8")
const LINE_WIDTH = 2.0
const STAR_COLOR = Color("2a1808")
const STAR_RADIUS = 4.0
const EDGE_COLOR = Color("ac7b3e")
const EDGE_BOTTOM_COLOR = Color("855a26")
const EDGE_HEIGHT = 12.0
const EDGE_BOTTOM_HEIGHT = 4.0
const GROUND_SHADOW_COLOR = Color("3e301645")
const GROUND_SHADOW_SIZE = 20
const GROUND_SHADOW_OFFSET = Vector2(0, 14)
const GUIDE_DOT_COLOR = Color("2b262259")
const GUIDE_DOT_RADIUS = 8.0
const GUIDE_DOT_RIM_COLOR = Color(WaTheme.WASHI, 0.7)
const GUIDE_DOT_RIM_WIDTH = 1.5
const CAPTURE_CORNER_COLOR = Color("2b2622bf")
const CAPTURE_CORNER_LENGTH = 13.0
const CAPTURE_CORNER_WIDTH = 3.0
const CAPTURE_CORNER_INSET = 2.0
const LAST_MOVE_COLOR = Color("b8322a4d")
const LAST_MOVE_FADE_SEC = 0.2
const SELECTION_WIDTH = 4.0
const SELECTION_RIM_WIDTH = 2.0
const CHECK_FILL_COLOR = Color("b8322a40")
const CHECK_LINE_LENGTH = 44.0
const CHECK_LINE_WIDTH = 4.0
const CHECK_LINE_INSET = 8.0
const MARGIN = 22.5


var _active_guides: Array[Vector2i] = []
var _capture_guides: Array[Vector2i] = []
var _guide_layer: Node2D = null
var _last_move_rect: ColorRect = null
var _last_move_tween: Tween = null
var _hint_arrows: Array[HintArrow] = []
var _selection_rect: Node2D = null
var _check_fill: ColorRect = null
var _check_lines: Node2D = null
var _check_seal: CheckSeal = null


func _ready() -> void:
	queue_redraw()


func _draw() -> void:
	var board_width := GameConfig.GRID_SIZE * GameConfig.BOARD_COLS
	var board_height := GameConfig.GRID_SIZE * GameConfig.BOARD_ROWS
	var surface := Rect2(
		Vector2(-MARGIN, -MARGIN),
		Vector2(board_width + MARGIN * 2, board_height + MARGIN * 2)
	)
	draw_style_box(
		edge_style(EDGE_BOTTOM_COLOR, GROUND_SHADOW_COLOR, GROUND_SHADOW_SIZE, GROUND_SHADOW_OFFSET),
		surface.grow_side(SIDE_TOP, -(EDGE_HEIGHT + EDGE_BOTTOM_HEIGHT)).grow_side(SIDE_BOTTOM, EDGE_HEIGHT + EDGE_BOTTOM_HEIGHT)
	)
	draw_rect(surface.grow_side(SIDE_TOP, -EDGE_HEIGHT).grow_side(SIDE_BOTTOM, EDGE_HEIGHT), EDGE_COLOR)
	draw_texture_rect(SURFACE_TEXTURE, surface, false)

	for col in range(GameConfig.BOARD_COLS + 1):
		var start_pos := Vector2(col * GameConfig.GRID_SIZE, 0)
		var end_pos := Vector2(col * GameConfig.GRID_SIZE, board_height)
		draw_line(start_pos, end_pos, LINE_COLOR, LINE_WIDTH)

	for row in range(GameConfig.BOARD_ROWS + 1):
		var start_pos := Vector2(0, row * GameConfig.GRID_SIZE)
		var end_pos := Vector2(board_width, row * GameConfig.GRID_SIZE)
		draw_line(start_pos, end_pos, LINE_COLOR, LINE_WIDTH)

	for point in STAR_POINTS:
		draw_circle(point, STAR_RADIUS, STAR_COLOR)

	_draw_coordinates()


static func edge_style(color: Color, shadow_color: Color, shadow_size: int, shadow_offset: Vector2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.shadow_color = shadow_color
	style.shadow_size = shadow_size
	style.shadow_offset = shadow_offset
	return style


func _draw_coordinates() -> void:
	var font := ThemeDB.get_fallback_font()
	var font_size := 16
	var offset_y := -5
	var offset_x := 3

	for col in range(GameConfig.BOARD_COLS):
		var text := GameConfig.COL_LABELS[col]
		var pos_x := col * GameConfig.GRID_SIZE
		var pos := Vector2(pos_x, offset_y)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_CENTER, GameConfig.GRID_SIZE, font_size, TEXT_COLOR)

	for row in range(GameConfig.BOARD_ROWS):
		var text := GameConfig.ROW_LABELS[row]
		var pos_x := GameConfig.BOARD_COLS * GameConfig.GRID_SIZE + offset_x
		var cell_center_y := row * GameConfig.GRID_SIZE + (GameConfig.GRID_SIZE / 2.0) + (font_size / 3.0)
		var pos := Vector2(pos_x, cell_center_y)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, TEXT_COLOR)


func clear_overlays() -> void:
	clear_guides()
	clear_selection()
	clear_last_move_highlight()
	clear_hint_arrows()
	clear_check_highlight()


func show_guides(destinations: Array[Vector2i], captures: Array[Vector2i]) -> void:
	if _guide_layer == null:
		_guide_layer = Node2D.new()
		_guide_layer.z_index = 7
		_guide_layer.draw.connect(_draw_guides)
		add_child(_guide_layer)

	_active_guides = destinations.duplicate()
	_capture_guides = captures.duplicate()
	_guide_layer.queue_redraw()


func clear_guides() -> void:
	_active_guides.clear()
	_capture_guides.clear()
	if _guide_layer != null:
		_guide_layer.queue_redraw()


func _draw_guides() -> void:
	var half := Vector2(GameConfig.GRID_SIZE, GameConfig.GRID_SIZE) / 2.0
	for coord in _active_guides:
		var center := Vector2(coord * GameConfig.GRID_SIZE) + half
		if coord in _capture_guides:
			_draw_capture_corners(center, half)
		else:
			_guide_layer.draw_circle(center, GUIDE_DOT_RADIUS, GUIDE_DOT_COLOR)
			_guide_layer.draw_arc(center, GUIDE_DOT_RADIUS + GUIDE_DOT_RIM_WIDTH / 2.0, 0.0, TAU, 32, GUIDE_DOT_RIM_COLOR, GUIDE_DOT_RIM_WIDTH, true)


func _draw_capture_corners(center: Vector2, half: Vector2) -> void:
	var near := CAPTURE_CORNER_INSET
	var far := CAPTURE_CORNER_INSET + CAPTURE_CORNER_LENGTH
	var inner := CAPTURE_CORNER_INSET + CAPTURE_CORNER_WIDTH
	var corner := PackedVector2Array([
		Vector2(near, near), Vector2(far, near), Vector2(far, inner),
		Vector2(inner, inner), Vector2(inner, far), Vector2(near, far),
	])
	for flip: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var points := PackedVector2Array()
		for point in corner:
			points.append(center + (point - half) * flip)
		_guide_layer.draw_colored_polygon(points, CAPTURE_CORNER_COLOR)


func show_selection(coord: Vector2i) -> void:
	if _selection_rect == null:
		_selection_rect = Node2D.new()
		_selection_rect.z_index = 12
		_selection_rect.draw.connect(_draw_selection)
		add_child(_selection_rect)

	_selection_rect.position = Vector2(coord * GameConfig.GRID_SIZE)
	_selection_rect.visible = true


func _draw_selection() -> void:
	var cell := Rect2(0, 0, GameConfig.GRID_SIZE, GameConfig.GRID_SIZE)
	for rect in frame_rects(cell, SELECTION_WIDTH):
		_selection_rect.draw_rect(rect, WaTheme.SHU)
	for rect in frame_rects(cell.grow(-SELECTION_WIDTH), SELECTION_RIM_WIDTH):
		_selection_rect.draw_rect(rect, WaTheme.WASHI)


static func frame_rects(rect: Rect2, width: float) -> Array[Rect2]:
	var side_height := rect.size.y - width * 2
	var rects: Array[Rect2] = [
		Rect2(rect.position.x, rect.position.y, rect.size.x, width),
		Rect2(rect.position.x, rect.end.y - width, rect.size.x, width),
		Rect2(rect.position.x, rect.position.y + width, width, side_height),
		Rect2(rect.end.x - width, rect.position.y + width, width, side_height),
	]
	return rects


func clear_selection() -> void:
	if _selection_rect != null:
		_selection_rect.visible = false


func update_last_move_highlight(col: int, row: int) -> void:
	if _last_move_rect == null:
		_last_move_rect = ColorRect.new()
		_last_move_rect.size = Vector2(GameConfig.GRID_SIZE, GameConfig.GRID_SIZE)
		_last_move_rect.color = LAST_MOVE_COLOR
		_last_move_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_last_move_rect)
		move_child(_last_move_rect, 0)

	_last_move_rect.position = Vector2(col * GameConfig.GRID_SIZE, row * GameConfig.GRID_SIZE)

	if _last_move_tween:
		_last_move_tween.kill()

	_last_move_rect.modulate.a = 0.0

	_last_move_tween = create_tween()
	_last_move_tween.tween_property(_last_move_rect, "modulate:a", 1.0, LAST_MOVE_FADE_SEC)


func clear_last_move_highlight() -> void:
	if _last_move_tween != null:
		_last_move_tween.kill()
		_last_move_tween = null

	if _last_move_rect != null:
		_last_move_rect.queue_free()
		_last_move_rect = null


func show_check_highlight(col: int, row: int) -> void:
	if _check_fill == null:
		_check_fill = ColorRect.new()
		_check_fill.size = Vector2(GameConfig.GRID_SIZE, GameConfig.GRID_SIZE)
		_check_fill.color = CHECK_FILL_COLOR
		_check_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_check_fill)
		move_child(_check_fill, 0)
		if _last_move_rect != null:
			move_child(_last_move_rect, 0)

		_check_lines = Node2D.new()
		_check_lines.z_index = 11
		_check_lines.draw.connect(_draw_check_lines.bind(_check_lines))
		add_child(_check_lines)

	var cell_position := Vector2(col * GameConfig.GRID_SIZE, row * GameConfig.GRID_SIZE)
	_check_fill.position = cell_position
	_check_lines.position = cell_position


func _draw_check_lines(layer: Node2D) -> void:
	for rect in check_line_rects(Rect2(0, 0, GameConfig.GRID_SIZE, GameConfig.GRID_SIZE)):
		layer.draw_rect(rect, WaTheme.SHU)


static func check_line_rects(cell: Rect2) -> Array[Rect2]:
	var left := cell.position.x + (cell.size.x - CHECK_LINE_LENGTH) / 2.0
	var rects: Array[Rect2] = [
		Rect2(left, cell.position.y + CHECK_LINE_INSET, CHECK_LINE_LENGTH, CHECK_LINE_WIDTH),
		Rect2(left, cell.end.y - CHECK_LINE_INSET - CHECK_LINE_WIDTH, CHECK_LINE_LENGTH, CHECK_LINE_WIDTH),
	]
	return rects


func clear_check_highlight() -> void:
	if _check_fill != null:
		_check_fill.queue_free()
		_check_fill = null
	if _check_lines != null:
		_check_lines.queue_free()
		_check_lines = null


func play_check_seal() -> void:
	if _check_seal == null:
		_check_seal = CheckSeal.new()
		_check_seal.position = Vector2(GameConfig.BOARD_COLS, GameConfig.BOARD_ROWS) * GameConfig.GRID_SIZE / 2.0
		_check_seal.z_index = 20
		add_child(_check_seal)
	_check_seal.play()


func cancel_check_seal() -> void:
	if _check_seal != null:
		_check_seal.cancel()


func is_check_seal_playing() -> bool:
	return _check_seal != null and _check_seal.is_playing()


func show_hint_arrows(entries: Array[Dictionary]) -> void:
	clear_hint_arrows()

	var ordered := entries.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank > b.rank)
	for entry in ordered:
		var arrow := HintArrow.new()
		arrow.z_index = 6
		add_child(arrow)
		arrow.setup(entry.from, entry.to, entry.rank, entry.get("source", Callable()))
		_hint_arrows.append(arrow)


func clear_hint_arrows() -> void:
	for arrow in _hint_arrows:
		arrow.set_process(false)
		arrow.queue_free()
	_hint_arrows.clear()
