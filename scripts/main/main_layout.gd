class_name MainLayout

extends RefCounted


signal layout_changed(is_portrait: bool)


const LANDSCAPE_SIZE = Vector2(1600, 900)
const PORTRAIT_SIZE = Vector2(720, 1280)
const PORTRAIT_BUTTON_HEIGHT = 80.0
const PORTRAIT_HEADER_BOTTOM = 140.0
const PORTRAIT_BOTTOM_MARGIN = 40.0
const PORTRAIT_STAND_GAP = 20.0
const PORTRAIT_WIN_RATE_GAP = 24.0
const PORTRAIT_TOP_ROW_Y = 40.0
const PORTRAIT_CARD_SIZE = Vector2(190, 80)
const PORTRAIT_LAST_MOVE_PANEL_SIZE = Vector2(275, 80)
const PORTRAIT_TOP_ROW_GAP = 10.0
const PORTRAIT_HISTORY_SIZE = Vector2(400, 900)
const OVERLAY_Z_INDEX = 20


var is_portrait_layout: bool = false
var is_flipped: bool = false

var _root: Node2D
var _board: Board
var _sente_stand: PieceStand
var _gote_stand: PieceStand
var _move_history_panel: MoveHistoryPanel
var _button_container: BoxContainer
var _win_rate_bar: WinRateBar
var _sente_turn_card: TurnCard
var _gote_turn_card: TurnCard
var _last_move_panel: PanelContainer
var _history_button: Button
var _history_backdrop: ColorRect
var _common_dialog: CommonDialog
var _background: Background

var _landscape: Dictionary = {}
var _last_window_size := Vector2i.ZERO
var _last_visible_size := Vector2.ZERO


func _init(
	root: Node2D,
	board: Board,
	sente_stand: PieceStand,
	gote_stand: PieceStand,
	move_history_panel: MoveHistoryPanel,
	button_container: BoxContainer,
	win_rate_bar: WinRateBar,
	sente_turn_card: TurnCard,
	gote_turn_card: TurnCard,
	last_move_panel: PanelContainer,
	history_button: Button,
	history_backdrop: ColorRect,
	common_dialog: CommonDialog,
	background: Background
) -> void:
	_root = root
	_board = board
	_sente_stand = sente_stand
	_gote_stand = gote_stand
	_move_history_panel = move_history_panel
	_button_container = button_container
	_win_rate_bar = win_rate_bar
	_sente_turn_card = sente_turn_card
	_gote_turn_card = gote_turn_card
	_last_move_panel = last_move_panel
	_history_button = history_button
	_history_backdrop = history_backdrop
	_common_dialog = common_dialog
	_background = background

	_landscape = {
		"board": board.position,
		"sente_stand": sente_stand.position,
		"gote_stand": gote_stand.position,
		"history_position": move_history_panel.position,
		"history_size": move_history_panel.size,
		"buttons_position": button_container.position,
		"buttons_size": button_container.size,
		"win_rate_bar": win_rate_bar.position,
		"sente_card_position": sente_turn_card.position,
		"gote_card_position": gote_turn_card.position,
		"card_size": sente_turn_card.size,
	}


static func is_portrait(window_size: Vector2) -> bool:
	return window_size.y > window_size.x


static func visible_size_for(window_size: Vector2) -> Vector2:
	var base := PORTRAIT_SIZE if is_portrait(window_size) else LANDSCAPE_SIZE
	if window_size.x * base.y < window_size.y * base.x:
		return Vector2(base.x, window_size.y * base.x / window_size.x)
	return Vector2(window_size.x * base.y / window_size.y, base.y)


func update() -> void:
	var window := _root.get_tree().root
	var window_size := window.size
	if window_size.x <= 0 or window_size.y <= 0 or window_size == _last_window_size:
		return
	_last_window_size = window_size

	var portrait := is_portrait(Vector2(window_size))
	window.content_scale_size = Vector2i(PORTRAIT_SIZE if portrait else LANDSCAPE_SIZE)
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	apply(portrait, visible_size_for(Vector2(window_size)))


func apply(portrait: bool, visible_size: Vector2) -> void:
	var changed := portrait != is_portrait_layout
	is_portrait_layout = portrait
	_last_visible_size = visible_size

	_set_button_height(PORTRAIT_BUTTON_HEIGHT if portrait else 0.0)
	_history_button.visible = portrait
	_button_container.vertical = not portrait
	_last_move_panel.visible = portrait
	if changed:
		_history_backdrop.visible = false
		_move_history_panel.visible = not portrait
	_sente_stand.set_horizontal(portrait)
	_gote_stand.set_horizontal(portrait)

	if portrait:
		_apply_portrait(visible_size)
	else:
		_apply_landscape(visible_size)
	_background.fit(visible_size, _board.position + Vector2.ONE * GameConfig.GRID_SIZE * GameConfig.BOARD_COLS / 2.0)

	if changed:
		layout_changed.emit(portrait)


func set_flipped(flipped: bool) -> void:
	is_flipped = flipped
	if _last_visible_size != Vector2.ZERO:
		apply(is_portrait_layout, _last_visible_size)


func set_history_open(open: bool) -> void:
	if not is_portrait_layout:
		return

	_history_backdrop.visible = open
	_move_history_panel.visible = open
	if open:
		_root.move_child(_history_backdrop, -1)
		_root.move_child(_move_history_panel, -1)
		_move_history_panel.scroll_to_latest()


func is_history_open() -> bool:
	return is_portrait_layout and _move_history_panel.visible


func _set_button_height(height: float) -> void:
	for child in _button_container.get_children():
		if child is Button:
			child.custom_minimum_size.y = height
	_common_dialog.set_min_button_height(height)


func _apply_portrait(visible_size: Vector2) -> void:
	var board_size: float = GameConfig.GRID_SIZE * GameConfig.BOARD_COLS + Board.MARGIN * 2
	var stand_size := _sente_stand.get_stand_size()

	_button_container.reset_size()
	var buttons_size := _button_container.size
	var footer_top := visible_size.y - PORTRAIT_BOTTOM_MARGIN - buttons_size.y

	var block_height := stand_size.y * 2 + PORTRAIT_STAND_GAP * 2 + board_size + PORTRAIT_WIN_RATE_GAP + _win_rate_bar.size.y
	var block_top := PORTRAIT_HEADER_BOTTOM + (footer_top - PORTRAIT_HEADER_BOTTOM - block_height) / 2.0
	var board_left := (visible_size.x - board_size) / 2.0
	var board_top := block_top + stand_size.y + PORTRAIT_STAND_GAP
	var near_top := board_top + board_size + PORTRAIT_STAND_GAP

	_far_stand().position = Vector2(board_left, block_top)
	_board.position = Vector2(board_left + Board.MARGIN, board_top + Board.MARGIN)
	_near_stand().position = Vector2(board_left + board_size - stand_size.x, near_top)
	_win_rate_bar.position = Vector2(board_left, near_top + stand_size.y + PORTRAIT_WIN_RATE_GAP)
	_button_container.position = Vector2((visible_size.x - buttons_size.x) / 2.0, footer_top)

	_far_card().size = PORTRAIT_CARD_SIZE
	_far_card().position = Vector2(board_left, PORTRAIT_TOP_ROW_Y)
	_near_card().size = PORTRAIT_CARD_SIZE
	_near_card().position = Vector2(board_left + PORTRAIT_CARD_SIZE.x + PORTRAIT_TOP_ROW_GAP, PORTRAIT_TOP_ROW_Y)
	_last_move_panel.size = PORTRAIT_LAST_MOVE_PANEL_SIZE
	_last_move_panel.position = Vector2(board_left + (PORTRAIT_CARD_SIZE.x + PORTRAIT_TOP_ROW_GAP) * 2.0, PORTRAIT_TOP_ROW_Y)

	_history_backdrop.position = Vector2.ZERO
	_history_backdrop.size = visible_size
	_history_backdrop.z_index = OVERLAY_Z_INDEX
	_move_history_panel.size = PORTRAIT_HISTORY_SIZE
	_move_history_panel.position = (visible_size - PORTRAIT_HISTORY_SIZE) / 2.0
	_move_history_panel.z_index = OVERLAY_Z_INDEX + 1


func _apply_landscape(visible_size: Vector2) -> void:
	var offset := ((visible_size - LANDSCAPE_SIZE) / 2.0).round()
	_board.position = _landscape.board + offset
	_near_stand().position = _landscape.sente_stand + offset
	_far_stand().position = _landscape.gote_stand + offset
	_win_rate_bar.position = _landscape.win_rate_bar + offset
	_button_container.position = _landscape.buttons_position + offset
	_button_container.size = _landscape.buttons_size
	_near_card().position = _landscape.sente_card_position + offset
	_near_card().size = _landscape.card_size
	_far_card().position = _landscape.gote_card_position + offset
	_far_card().size = _landscape.card_size
	_move_history_panel.position = _landscape.history_position + offset
	_move_history_panel.size = _landscape.history_size
	_move_history_panel.z_index = 0


func _near_stand() -> PieceStand:
	return _gote_stand if is_flipped else _sente_stand


func _far_stand() -> PieceStand:
	return _sente_stand if is_flipped else _gote_stand


func _near_card() -> TurnCard:
	return _gote_turn_card if is_flipped else _sente_turn_card


func _far_card() -> TurnCard:
	return _sente_turn_card if is_flipped else _gote_turn_card
