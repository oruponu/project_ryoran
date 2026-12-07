class_name BoardView

extends RefCounted


const MOVING_Z_INDEX = 10


var _game_state: GameState
var _board: Board
var _sente_piece_stand: PieceStand
var _gote_piece_stand: PieceStand
var _piece_scene: PackedScene

var _nodes: Dictionary[PieceState, Piece] = {}


func _init(
	game_state: GameState,
	board: Board,
	sente_piece_stand: PieceStand,
	gote_piece_stand: PieceStand,
	piece_scene: PackedScene
) -> void:
	_game_state = game_state
	_board = board
	_sente_piece_stand = sente_piece_stand
	_gote_piece_stand = gote_piece_stand
	_piece_scene = piece_scene


func _register(state: PieceState, piece: Piece) -> void:
	if _nodes.has(state):
		push_error("BoardView._register: 二重登録です")
	_nodes[state] = piece


func _node_for(state: PieceState) -> Piece:
	var piece: Piece = _nodes.get(state)
	if piece == null:
		push_error("BoardView._node_for: 未登録のPieceStateです")
	return piece


func _stand_for(state: PieceState) -> PieceStand:
	return _gote_piece_stand if state.is_gote else _sente_piece_stand


func _spawn_piece_for(state: PieceState) -> void:
	if _piece_scene == null:
		push_error("Piece Scene が設定されていません")
		return

	var piece: Piece = _piece_scene.instantiate()
	_board.add_child(piece)
	piece.state = state
	piece.is_board_flipped = _board.is_flipped
	piece.refresh_display()
	piece.position = _board.cell_to_position(state.current_col, state.current_row)
	_register(state, piece)


func set_flipped(flipped: bool) -> void:
	_board.set_flipped(flipped)
	_sente_piece_stand.is_board_flipped = flipped
	_gote_piece_stand.is_board_flipped = flipped


func rebuild() -> void:
	for piece in _nodes.values():
		piece.queue_free()
	_nodes.clear()

	_board.clear_overlays()
	_sente_piece_stand.hide_count_labels()
	_gote_piece_stand.hide_count_labels()

	for row in range(GameConfig.BOARD_ROWS):
		for col in range(GameConfig.BOARD_COLS):
			var state := _game_state.get_piece(col, row)
			if state != null:
				_spawn_piece_for(state)

	for state in _game_state.sente_hand + _game_state.gote_hand:
		_spawn_piece_for(state)
		_stand_for(state).add_piece(_node_for(state), true)


func hold(state: PieceState, follows: bool = true) -> void:
	_node_for(state).set_held(true, follows)
	if follows and state.is_in_hand():
		_stand_for(state).update_layout()


func release(state: PieceState, immediate: bool = false) -> void:
	var piece := _node_for(state)
	piece.set_held(false, false)
	if state.is_in_hand():
		_stand_for(state).update_layout(immediate)
	else:
		piece.position = _board.cell_to_position(state.current_col, state.current_row)


func position_of(state: PieceState) -> Vector2:
	return _board.to_local(_node_for(state).global_position)


func place_piece(state: PieceState) -> void:
	var piece := _node_for(state)
	piece.set_held(false, false)
	piece.position = _board.cell_to_position(state.current_col, state.current_row)


func move_piece(state: PieceState, flips: bool = false) -> Tween:
	var piece := _node_for(state)
	piece.set_held(false, false)
	var flip_tween: Tween = piece.start_flip() if flips else null
	await _slide_to_cell(piece, state)
	return flip_tween


func capture_piece(state: PieceState) -> void:
	_stand_for(state).add_piece(_node_for(state))


func drop_piece(state: PieceState) -> void:
	var piece := _node_for(state)
	var source_stand := piece.get_parent()

	piece.set_held(false, false)
	piece.reparent(_board)
	piece.visible = true

	if source_stand is PieceStand:
		source_stand.update_layout()

	await _slide_to_cell(piece, state)


func _slide_to_cell(piece: Piece, state: PieceState) -> void:
	var target := _board.cell_to_position(state.current_col, state.current_row)
	var offset := (piece.position - target).abs()
	var half := GameConfig.GRID_SIZE / 2.0
	if offset.x <= half and offset.y <= half:
		piece.position = target
		return

	piece.z_index = MOVING_Z_INDEX
	var tween := piece.create_tween()
	tween.tween_property(piece, "position", target, GameConfig.PIECE_MOVE_TIME_SEC).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tween.finished
	piece.z_index = 0


func return_to_stand(state: PieceState) -> void:
	_stand_for(state).add_piece(_node_for(state), true)


func revive_piece(state: PieceState) -> void:
	var piece := _node_for(state)
	var source_stand := piece.get_parent()

	piece.reparent(_board)
	piece.visible = true
	piece.refresh_display()

	piece.position = _board.cell_to_position(state.current_col, state.current_row)

	if source_stand is PieceStand:
		source_stand.update_layout(true)


func flip_piece(state: PieceState) -> void:
	await _node_for(state).play_flip()


func refresh_display(state: PieceState) -> void:
	var piece := _node_for(state)
	piece.refresh_display()
