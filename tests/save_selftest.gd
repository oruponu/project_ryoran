extends SceneTree


const SAVE_PATH = "user://save_selftest.json"
const SENTE_MATED_MOVES = '[{"from_col":4,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":3,"to_row":7},{"from_col":6,"from_row":2,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":6,"to_row":3},{"from_col":3,"from_row":6,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":3,"to_row":5},{"from_col":2,"from_row":0,"is_drop":false,"is_promotion":false,"piece_type":4,"to_col":2,"to_row":1},{"from_col":7,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":1,"to_col":8,"to_row":7},{"from_col":1,"from_row":2,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":1,"to_row":3},{"from_col":1,"from_row":6,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":1,"to_row":5},{"from_col":1,"from_row":3,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":1,"to_row":4},{"from_col":3,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":2,"to_row":7},{"from_col":1,"from_row":4,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":1,"to_row":5},{"from_col":6,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":4,"to_col":7,"to_row":7},{"from_col":1,"from_row":5,"is_drop":false,"is_promotion":true,"piece_type":7,"to_col":1,"to_row":6},{"from_col":2,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":3,"to_row":7},{"from_col":1,"from_row":6,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":1,"to_row":7},{"from_col":3,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":4,"to_row":7},{"from_col":1,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":7,"to_col":0,"to_row":8},{"from_col":4,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":3,"to_row":6},{"from_col":-1,"from_row":-1,"is_drop":true,"is_promotion":false,"piece_type":2,"to_col":0,"to_row":3},{"from_col":3,"from_row":6,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":2,"to_row":7},{"from_col":1,"from_row":1,"is_drop":false,"is_promotion":true,"piece_type":1,"to_col":1,"to_row":8},{"from_col":2,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":3,"to_row":7},{"from_col":-1,"from_row":-1,"is_drop":true,"is_promotion":false,"piece_type":6,"to_col":3,"to_row":6},{"from_col":3,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":4,"to_row":7},{"from_col":3,"from_row":6,"is_drop":false,"is_promotion":true,"piece_type":6,"to_col":3,"to_row":8},{"from_col":4,"from_row":7,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":3,"to_row":8},{"from_col":-1,"from_row":-1,"is_drop":true,"is_promotion":false,"piece_type":3,"to_col":2,"to_row":7},{"from_col":3,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":4,"to_row":8},{"from_col":1,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":1,"to_col":2,"to_row":8},{"from_col":4,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":0,"to_col":5,"to_row":7},{"from_col":2,"from_row":8,"is_drop":false,"is_promotion":false,"piece_type":1,"to_col":5,"to_row":8}]'
const START_SFEN = "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1"


var _failures := 0


func _initialize() -> void:
	root.get_node("GameConfig").save_path = SAVE_PATH

	_check_settings_from_saved()
	await _check_save_settings()
	await _check_save_and_restore()
	await _check_restore_with_hand()
	await _check_restore_ended_game()
	await _check_restore_after_undoing_resignation()
	await _check_restore_while_mated()
	await _check_check_marks()
	await _check_mate_by_move()
	await _check_invalid_save()
	await _check_new_game_clears_save()
	await _check_restore_level()
	await _check_restore_save_without_level()
	await _check_restore_ended_game_keeps_level()
	await _check_new_game_saves_level()
	await _check_cancel_new_game_keeps_level()
	await _check_restore_ai_first()
	await _check_undo_ai_first()
	await _check_human_game()
	await _check_human_mated()
	await _check_resign_winners()
	await _check_sennichite_each_mode()
	await _check_restore_unflips()
	await _check_new_game_unflips()
	await _check_new_game_ai_second()
	await _check_cancel_new_game_keeps_settings()

	DirAccess.remove_absolute(SAVE_PATH)
	print("== save_selftest: %s ==" % ("FAIL (%d)" % _failures if _failures > 0 else "ALL PASS"))
	quit(1 if _failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _start_main() -> Node2D:
	var scene: PackedScene = load("res://scenes/main/main.tscn")
	var main: Node2D = scene.instantiate()
	root.add_child(main)
	await process_frame
	return main


func _finish_main(main: Node2D) -> void:
	main.engine_worker.stop()
	var deadline := Time.get_ticks_msec() + 10000
	while main.engine_worker._thread != null and Time.get_ticks_msec() < deadline:
		await process_frame
	main.queue_free()
	for i in 10:
		await process_frame


func _write_save(data: Variant) -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	file.store_string(data if data is String else JSON.stringify(data))
	file.close()


func _read_save() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	return data if data is Dictionary else {}


func _write_game(moves: Array, settings: Dictionary) -> void:
	var data := {"version": 1, "moves": moves, "ending": {}}
	data.merge(settings)
	_write_save(data)


func _rook_shuffle(first_is_sente: bool, count: int) -> Array:
	var sente_out := _move(7, 7, 6, 7, PieceState.Type.ROOK)
	var gote_out := _move(1, 1, 2, 1, PieceState.Type.ROOK)
	var sente_back := _move(6, 7, 7, 7, PieceState.Type.ROOK)
	var gote_back := _move(2, 1, 1, 1, PieceState.Type.ROOK)
	var cycle := [sente_out, gote_out, sente_back, gote_back] if first_is_sente else [gote_out, sente_out, gote_back, sente_back]
	var moves := []
	for i in count:
		moves.append(cycle[i % 4])
	return moves


func _sente_pawn() -> Dictionary:
	return _move(2, 6, 2, 5, PieceState.Type.PAWN)


func _gote_pawn() -> Dictionary:
	return _move(6, 2, 6, 3, PieceState.Type.PAWN)


func _wait_for_dialog(main: Node2D) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while not main.common_dialog.visible and Time.get_ticks_msec() < deadline:
		await process_frame


func _move(from_col: int, from_row: int, to_col: int, to_row: int, piece_type: PieceState.Type, is_promotion: bool = false) -> Dictionary:
	return {
		"from_col": from_col,
		"from_row": from_row,
		"to_col": to_col,
		"to_row": to_row,
		"is_drop": from_col == -1,
		"piece_type": piece_type,
		"is_promotion": is_promotion,
	}


func _check_save_and_restore() -> void:
	DirAccess.remove_absolute(SAVE_PATH)
	var main := await _start_main()
	_expect("再開: 保存がなければ開始局面から始める", main.sfen_serializer.to_sfen() == START_SFEN)

	var state: PieceState = main.game_state.get_piece(2, 6)
	main._on_move_submitted(state, 2, 5, PromotionMode.Type.FORCE_STAY)
	var deadline := Time.get_ticks_msec() + 10000
	while (main.game_state.move_count < 2 or main.is_ai_thinking) and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect("保存: 前提として AI が指し返している", main.game_state.move_count == 2)

	var saved := _read_save()
	_expect("保存: 指した手を保存する", saved.get("moves", []).size() == 2)
	_expect("保存: 対局中は終局の結果を保存しない", saved.get("ending", {"x": 1}).is_empty())

	var sfen: String = main.sfen_serializer.to_sfen()
	var panel_text: String = main.move_history_panel.last_entry_text()
	await _finish_main(main)

	var restored := await _start_main()
	_expect("再開: 保存した局面から始める", restored.sfen_serializer.to_sfen() == sfen)
	_expect("再開: 指した手の記録を戻す", restored.game_state.move_history.size() == 2)
	_expect("再開: 棋譜を戻す", restored.move_history_panel.last_entry_text() == panel_text)
	_expect("再開: 最終手のハイライトを表示する", restored.board._last_move_rect != null)
	_expect("再開: 自分の手番なら AI は考えない", not restored.is_ai_thinking)
	_expect("再開: 自分の手番なら先手の札だけにハイライトを描く", restored.sente_turn_card.is_active and not restored.gote_turn_card.is_active)
	_expect("再開: 待ったを押せる", not restored.undo_button.disabled)

	restored._undo_to_player_turn()
	_expect("再開: 待ったで開始局面に戻る", restored.sfen_serializer.to_sfen() == START_SFEN)
	_expect("保存: 待ったをしたら戻した手を保存から除く", _read_save().get("moves", [1]).is_empty())
	await _finish_main(restored)


func _check_restore_with_hand() -> void:
	_write_save({
		"version": 1,
		"moves": [
			_move(2, 6, 2, 5, PieceState.Type.PAWN),
			_move(6, 2, 6, 3, PieceState.Type.PAWN),
			_move(1, 7, 7, 1, PieceState.Type.BISHOP, true),
		],
		"ending": {},
	})
	var main := await _start_main()
	var bishop: PieceState = main.game_state.get_piece(7, 1)
	_expect("再開: 成った駒を戻す", bishop != null and bishop.is_promoted and not bishop.is_gote)
	var hand_bishop: PieceState = main.game_state.find_hand_piece(false, PieceState.Type.BISHOP)
	_expect("再開: 取った駒を持ち駒に戻す", hand_bishop != null)
	if hand_bishop != null:
		var hand_piece: Piece = main.board_view._node_for(hand_bishop)
		_expect("再開: 持ち駒を駒台に表示する", hand_piece.get_parent() == main.sente_piece_stand and hand_piece.visible)
	_expect("再開: 成った駒の文字を戻す", main.board_view._node_for(bishop).label.text == "馬")
	_expect("再開: AI の手番なら AI が考え始める", main.is_ai_thinking)
	_expect("再開: AI の手番なら後手の札だけに「考え中…」を表示する", main.gote_turn_card.is_active and main.gote_turn_card.status_label.text == "考え中…" and not main.sente_turn_card.is_active)
	main._end_game(GameEnding.Type.RESIGNATION, true)
	_expect("対局の終了: AI の手番で終わっても結果を出す前に両方の札からハイライトと 2 行目を消す", main.common_dialog.visible and not main.sente_turn_card.is_active and not main.gote_turn_card.is_active and not main.gote_turn_card.status_label.visible)
	await _finish_main(main)


func _check_restore_ended_game() -> void:
	_write_save({
		"version": 1,
		"moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)],
		"ending": {"type": GameEnding.Type.RESIGNATION, "is_sente_win": false},
	})
	var main := await _start_main()
	_expect("再開: 終局の結果が入った保存ファイルは使わず開始局面から始める", main.sfen_serializer.to_sfen() == START_SFEN and main.game_state.move_history.is_empty() and main.is_game_active)
	_expect("保存: 終局の結果が入った保存ファイルを空の対局で上書きする", _read_save().get("moves", [1]).is_empty() and _read_save().get("ending", {"x": 1}).is_empty())
	_expect("再開: 終局の結果が入った保存ファイルでは棋譜にその結果を出さない", not main.move_history_panel.last_entry_text().contains("投了"))
	await _finish_main(main)


func _check_restore_after_undoing_resignation() -> void:
	_write_save({
		"version": 1,
		"moves": [
			_move(2, 6, 2, 5, PieceState.Type.PAWN),
			_move(6, 2, 6, 3, PieceState.Type.PAWN),
			_move(6, 6, 6, 5, PieceState.Type.PAWN),
			_move(2, 2, 2, 3, PieceState.Type.PAWN),
		],
		"ending": {},
	})
	var main := await _start_main()
	main._end_game(GameEnding.Type.RESIGNATION, false)
	main.common_dialog._on_yes_pressed()
	await process_frame
	_expect("保存: 前提として投了した結果を保存している", not _read_save().get("ending", {}).is_empty())
	main._undo_to_player_turn()
	_expect("待った: 投了したあとに待ったをしたら先手の札にハイライトを戻す", main.sente_turn_card.is_active)
	_expect("保存: 投了したあとに待ったをしたら終局の結果を保存から除く", _read_save().get("ending", {"x": 1}).is_empty() and _read_save().get("moves", []).size() == 2)
	await _finish_main(main)

	var restored := await _start_main()
	_expect("再開: 投了したあとに待ったをした対局は続きから始める", restored.game_state.move_count == 2 and restored.is_game_active)
	await _finish_main(restored)


func _check_invalid_save() -> void:
	_write_save({
		"version": 1,
		"moves": [_move(2, 6, 2, 3, PieceState.Type.PAWN)],
		"ending": {},
	})
	var main := await _start_main()
	_expect("再開: 指せない手が入った保存ファイルは使わず開始局面から始める", main.sfen_serializer.to_sfen() == START_SFEN and main.game_state.move_history.is_empty())
	await _finish_main(main)

	_write_save("{broken")
	main = await _start_main()
	_expect("再開: 読めない保存ファイルは使わず開始局面から始める", main.sfen_serializer.to_sfen() == START_SFEN)
	await _finish_main(main)


func _check_new_game_clears_save() -> void:
	_write_save({
		"version": 1,
		"moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN), _move(6, 2, 6, 3, PieceState.Type.PAWN)],
		"ending": {},
	})
	var main := await _start_main()
	main._reset_game(MatchSettings.new())
	await process_frame
	_expect("保存: 新規対局で保存した手を消す", _read_save().get("moves", [1]).is_empty())
	await _finish_main(main)


func _check_restore_while_mated() -> void:
	var moves: Array = JSON.parse_string(SENTE_MATED_MOVES)
	_write_save({"version": 1, "moves": moves, "ending": {}})
	var main := await _start_main()
	_expect("再開: 詰まされた局面なら投了するかを聞き直す", main.common_dialog.visible and main.common_dialog.message_label.text.contains("詰まされました"))
	_expect("再開: 聞き直しでは「投了する」を朱の木札にする", main.common_dialog.yes_button.theme_type_variation == &"DangerButton")
	_expect("再開: ダイアログにテーマを割り当てる", main.common_dialog.overlay.theme != null)
	_expect("再開: 聞き直しの間は先手の札のハイライトを残す", main.sente_turn_card.is_active)
	_expect("再開: 詰まされた局面でも手番の側の玉のマスのハイライトを表示する", main.board._check_fill != null and main.board._check_fill.position == Vector2(350, 490))

	main.common_dialog._on_no_pressed()
	await process_frame
	_expect("再開: 聞き直しで待ったを選ぶと自分の手番まで戻す", main.game_state.move_count == moves.size() - 2 and main.is_game_active)
	await _finish_main(main)

	_write_save({"version": 1, "moves": moves, "ending": {}})
	main = await _start_main()
	main.common_dialog._on_yes_pressed()
	await process_frame
	main.common_dialog._on_yes_pressed()
	await process_frame
	_expect("再開: 聞き直しで投了を選ぶと終局する", not main.is_game_active)
	_expect("再開: 聞き直しで投了を選ぶと両方の札からハイライトと 2 行目を消す", not main.sente_turn_card.is_active and not main.gote_turn_card.is_active and not main.sente_turn_card.status_label.visible and not main.gote_turn_card.status_label.visible)
	_expect("保存: 聞き直しで投了した結果を保存する", _read_save().get("ending", {}).get("is_sente_win", true) == false)
	await _finish_main(main)


func _check_check_marks() -> void:
	var check_moves: Array = [
		_move(2, 6, 2, 5, PieceState.Type.PAWN),
		_move(6, 2, 6, 3, PieceState.Type.PAWN),
		_move(1, 7, 6, 2, PieceState.Type.BISHOP, true),
	]
	_write_save({"version": 1, "moves": check_moves, "ending": {}})
	var main := await _start_main()
	main.engine_worker.stop()
	_expect("再開: 王手の局面なら手番の側の玉のマスのハイライトを表示する", main.board._check_fill != null and main.board._check_fill.position == Vector2(280, 0))
	_expect("再開: 王手の局面でも王手の印は出さない", not main.board.is_check_seal_playing())
	await _finish_main(main)

	_write_save({"version": 1, "moves": check_moves + [_move(7, 0, 6, 2, PieceState.Type.KNIGHT)], "ending": {}})
	main = await _start_main()
	_expect("再開: 王手が外れた局面なら玉のマスのハイライトを表示しない", main.board._check_fill == null)
	main._undo_last_move()
	_expect("待った: 王手の局面に戻ると玉のマスのハイライトを表示する", main.board._check_fill != null and main.board._check_fill.position == Vector2(280, 0))
	await _finish_main(main)

	_write_save({"version": 1, "moves": check_moves.slice(0, 2), "ending": {}})
	main = await _start_main()
	await main._on_move_submitted(main.game_state.get_piece(1, 7), 6, 2, PromotionMode.Type.FORCE_PROMOTE)
	main.engine_worker.stop()
	_expect("着手: 王手をかけると王手の印を出す", main.board.is_check_seal_playing())
	main._undo_last_move()
	_expect("待った: 王手の印を消す", not main.board.is_check_seal_playing())
	await _finish_main(main)


func _check_mate_by_move() -> void:
	var moves: Array = JSON.parse_string(SENTE_MATED_MOVES)
	var last: Dictionary = moves.pop_back()
	_write_save({"version": 1, "moves": moves, "ending": {}})
	var main := await _start_main()
	main.engine_worker.stop()
	var state: PieceState = main.game_state.find_hand_piece(true, int(last.piece_type)) if last.is_drop else main.game_state.get_piece(int(last.from_col), int(last.from_row))
	var mode := PromotionMode.Type.FORCE_PROMOTE if last.is_promotion else PromotionMode.Type.FORCE_STAY
	main._on_move_submitted(state, int(last.to_col), int(last.to_row), mode)
	var deadline := Time.get_ticks_msec() + 10000
	while not main.common_dialog.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect("着手: 詰ませると相手の玉のマスのハイライトを表示する", main.common_dialog.visible and main.board._check_fill != null and main.board._check_fill.position == Vector2(350, 490))
	_expect("着手: 詰ませても王手の印は出さない", not main.board.is_check_seal_playing())
	main.common_dialog._on_yes_pressed()
	await process_frame
	main.common_dialog._on_yes_pressed()
	await process_frame
	await _finish_main(main)


func _check_restore_level() -> void:
	_write_save({"version": 1, "moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)], "ending": {}, "level": 2})
	var main := await _start_main()
	_expect("再開: 保存した強さで始める", main.settings.ai_level == AiLevel.Level.WEAK and main.engine_worker.ai_level == AiLevel.Level.WEAK)
	_expect("再開: 保存した強さの「よわい」を後手の札に表示する", main.gote_turn_card.level_label.text == "よわい")
	await _finish_main(main)


func _check_restore_save_without_level() -> void:
	_write_save({"version": 1, "moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)], "ending": {}})
	var main := await _start_main()
	_expect("再開: 強さが入っていない保存ファイルは「つよい」で始める", main.settings.ai_level == AiLevel.Level.STRONG and main.gote_turn_card.level_label.text == "つよい")
	_expect("再開: 強さが入っていない保存ファイルでも指した手を戻す", main.game_state.move_history.size() == 1)
	await _finish_main(main)


func _check_restore_ended_game_keeps_level() -> void:
	_write_save({
		"version": 1,
		"moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)],
		"ending": {"type": GameEnding.Type.RESIGNATION, "is_sente_win": false},
		"level": 1,
	})
	var main := await _start_main()
	_expect("再開: 終局の結果が入った保存ファイルでも強さは引き継ぐ", main.settings.ai_level == AiLevel.Level.NORMAL)
	_expect("保存: 終局の結果が入った保存ファイルを空の対局で上書きしても強さは残す", _read_save().get("level") == 1)
	await _finish_main(main)


func _check_new_game_saves_level() -> void:
	_write_save({"version": 1, "moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)], "ending": {}, "level": 0})
	var main := await _start_main()
	main._on_new_game_button_pressed()
	main.common_dialog.choice_button(2, 2).button_pressed = true
	main.common_dialog._on_yes_pressed()
	await process_frame
	_expect("保存: 新規対局で選んだ強さを保存する", _read_save().get("level") == 2 and _read_save().get("moves", [1]).is_empty())
	_expect("新規対局: 選んだ強さで AI が探索して後手の札に表示する", main.settings.ai_level == AiLevel.Level.WEAK and main.engine_worker.ai_level == AiLevel.Level.WEAK and main.gote_turn_card.level_label.text == "よわい")
	await _finish_main(main)


func _check_cancel_new_game_keeps_level() -> void:
	_write_save({"version": 1, "moves": [_move(2, 6, 2, 5, PieceState.Type.PAWN)], "ending": {}, "level": 1})
	var main := await _start_main()
	main._on_new_game_button_pressed()
	_expect("新規対局: 今の対局の強さのボタンを押した状態でダイアログを出す", main.common_dialog.choice_button(2, 1).button_pressed)
	main.common_dialog.choice_button(2, 2).button_pressed = true
	main.common_dialog._on_no_pressed()
	await process_frame
	_expect("新規対局: 「はじめない」を選ぶと強さを変えない", main.settings.ai_level == AiLevel.Level.NORMAL and _read_save().get("level") == 1)
	_expect("新規対局: 「はじめない」を選ぶと指した手を残す", main.game_state.move_history.size() == 1)
	await _finish_main(main)


func _check_settings_from_saved() -> void:
	var defaults := MatchSettings.from_saved({})
	_expect("from_saved: 項目のない保存データは「AIと対局」「先手」「つよい」として読む", defaults.opponent == MatchSettings.Opponent.AI and not defaults.player_is_gote and defaults.ai_level == AiLevel.Level.STRONG)
	var saved := MatchSettings.from_saved({"opponent": 1.0, "player_is_gote": true, "level": 2})
	_expect("from_saved: 保存データの対局の形・先後・強さをそのまま読む", saved.opponent == MatchSettings.Opponent.HUMAN and saved.player_is_gote and saved.ai_level == AiLevel.Level.WEAK)
	var broken_opponent := MatchSettings.from_saved({"opponent": "x", "player_is_gote": true, "level": 1})
	_expect("from_saved: 対局の形だけが不正な値なら対局の形を「AIと対局」とし、ほかの項目は保存データの値を使う", broken_opponent.opponent == MatchSettings.Opponent.AI and broken_opponent.player_is_gote and broken_opponent.ai_level == AiLevel.Level.NORMAL)
	var broken_side := MatchSettings.from_saved({"opponent": 1, "player_is_gote": "yes"})
	_expect("from_saved: 先後だけが不正な値なら先後を「先手」とし、ほかの項目は保存データの値を使う", broken_side.opponent == MatchSettings.Opponent.HUMAN and not broken_side.player_is_gote)
	_expect("from_saved: 対局の形の範囲外の値と小数は「AIと対局」", MatchSettings.from_saved({"opponent": 2}).opponent == MatchSettings.Opponent.AI and MatchSettings.from_saved({"opponent": 0.5}).opponent == MatchSettings.Opponent.AI)
	_expect("to_saved: 書き出した値を from_saved で読み戻すと元の設定と一致する", MatchSettings.from_saved(saved.to_saved()).to_saved() == saved.to_saved())
	_expect("is_ai_side: 人間が先手なら後手だけを AI 側と判定する", defaults.is_ai_side(true) and not defaults.is_ai_side(false))
	_expect("is_board_flipped: 人間が先手なら盤を反転しない", not defaults.is_board_flipped())
	var ai_first := MatchSettings.from_saved({"player_is_gote": true})
	_expect("is_ai_side: 人間が後手なら先手だけを AI 側と判定する", ai_first.is_ai_side(false) and not ai_first.is_ai_side(true))
	_expect("is_board_flipped: 人間が後手なら盤を反転する", ai_first.is_board_flipped())
	_expect("is_ai_side: 「ふたりで対局」ではどちらの手番も AI 側と判定しない", not saved.is_ai_side(false) and not saved.is_ai_side(true))
	_expect("is_board_flipped: 「ふたりで対局」では盤を反転しない", not saved.is_board_flipped())


func _check_save_settings() -> void:
	_write_save({"version": 1, "moves": [], "ending": {}, "opponent": 1, "player_is_gote": true, "level": 2})
	var main := await _start_main()
	main._save_game()
	var data := _read_save()
	_expect("保存: 対局の形・先後・強さを保存する", data.get("opponent") == 1 and data.get("player_is_gote") == true and data.get("level") == 2)
	await _finish_main(main)


func _check_restore_ai_first() -> void:
	_write_game([], {"opponent": 0, "player_is_gote": true})
	var main := await _start_main()
	var deadline := Time.get_ticks_msec() + 10000
	while (main.game_state.move_history.size() < 1 or main.is_ai_thinking) and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect("再開: 先後が「後手」の保存ファイルでは AI が先手の初手を指す", main.game_state.move_history.size() == 1)
	_expect("再開: 先後が「後手」の保存ファイルでは盤を反転する", main.board.is_flipped)
	_expect("再開: 先後が「後手」の保存ファイルでは先手の札の名前を「AI」にする", main.sente_turn_card.name_label.text == "AI")
	_expect("再開: 先後が「後手」の保存ファイルでは先手の札に強さを表示する", main.sente_turn_card.level_label.visible)
	_expect("再開: 先後が「後手」の保存ファイルでは後手の札の名前を「あなた」にする", main.gote_turn_card.name_label.text == "あなた")
	_expect("再開: 先後が「後手」の保存ファイルでは後手の札の強さを隠す", not main.gote_turn_card.level_label.visible)
	_expect("再開: 先後が「後手」の保存ファイルでは先手の駒台を奥側に置く", main.sente_piece_stand.is_far_side())
	await _finish_main(main)


func _check_undo_ai_first() -> void:
	_write_game([_sente_pawn()], {"opponent": 0, "player_is_gote": true})
	var main := await _start_main()
	_expect("待った: 先後が「後手」で AI の初手だけの局面では待ったを押せない", main.undo_button.disabled)
	await _finish_main(main)

	_write_game([_sente_pawn(), _gote_pawn(), _move(8, 6, 8, 5, PieceState.Type.PAWN)], {"opponent": 0, "player_is_gote": true})
	main = await _start_main()
	main._on_undo_button_pressed()
	_expect("待った: 先後が「後手」なら AI の手と人間の手の 2 手を戻す", main.game_state.move_history.size() == 1)
	await _finish_main(main)


func _check_human_game() -> void:
	_write_game([_sente_pawn(), _gote_pawn()], {"opponent": 1})
	var main := await _start_main()
	_expect("再開: 対局の形が「ふたりで対局」の保存ファイルでは盤を反転しない", not main.board.is_flipped)
	_expect("再開: 対局の形が「ふたりで対局」の保存ファイルでは両方の札の名前を「先手」「後手」にする", main.sente_turn_card.name_label.text == "先手" and main.gote_turn_card.name_label.text == "後手")
	_expect("再開: 対局の形が「ふたりで対局」の保存ファイルでは両方の札の強さを隠す", not main.sente_turn_card.level_label.visible and not main.gote_turn_card.level_label.visible)
	_expect("再開: 対局の形が「ふたりで対局」の保存ファイルでは AI は考えない", not main.is_ai_thinking)
	main._on_undo_button_pressed()
	_expect("待った: 「ふたりで対局」では 1 手だけ戻す", main.game_state.move_history.size() == 1)
	main._on_undo_button_pressed()
	_expect("待った: 「ふたりで対局」では 1 手目も戻す", main.game_state.move_history.is_empty())
	await _finish_main(main)


func _check_human_mated() -> void:
	var moves: Array = JSON.parse_string(SENTE_MATED_MOVES)
	_write_game(moves, {"opponent": 1})
	var main := await _start_main()
	await _wait_for_dialog(main)
	_expect("再開: 「ふたりで対局」で詰まされた局面なら「先手の玉が詰まされました」と聞き直す", main.common_dialog.visible and main.common_dialog.message_label.text.contains("先手の玉が詰まされました"))
	main.common_dialog._on_no_pressed()
	await process_frame
	_expect("再開: 「ふたりで対局」の聞き直しで待ったを選ぶと 1 手だけ戻す", main.game_state.move_history.size() == moves.size() - 1)
	await _finish_main(main)


func _check_resign_winners() -> void:
	var cases := [
		["対局の終了: 先後が「先手」の対局で AI が投了すると先手の勝ちとして終局する", [_sente_pawn()], {"opponent": 0, "player_is_gote": false}, true],
		["対局の終了: 先後が「先手」の対局で人間が投了すると後手の勝ちとして終局する", [_sente_pawn(), _gote_pawn()], {"opponent": 0, "player_is_gote": false}, false],
		["対局の終了: 先後が「後手」の対局で AI が投了すると後手の勝ちとして終局する", [], {"opponent": 0, "player_is_gote": true}, false],
		["対局の終了: 先後が「後手」の対局で人間が投了すると先手の勝ちとして終局する", [_sente_pawn()], {"opponent": 0, "player_is_gote": true}, true],
		["対局の終了: 「ふたりで対局」で後手が投了すると先手の勝ちとして終局する", [_sente_pawn()], {"opponent": 1}, true],
	]
	for c: Array in cases:
		_write_game(c[1], c[2])
		var main := await _start_main()
		if main._is_ai_turn():
			main.engine_worker.stop()
			main._on_search_completed({})
		else:
			main._on_resign_button_pressed()
			main.common_dialog._on_yes_pressed()
		await process_frame
		await _wait_for_dialog(main)
		_expect(c[0], main._ending.get("is_sente_win") == c[3])
		main.common_dialog._on_yes_pressed()
		await process_frame
		await _finish_main(main)


func _check_sennichite_each_mode() -> void:
	var sente_repeats: Array = [_sente_pawn()] + _rook_shuffle(false, 11)
	var start_repeats := _rook_shuffle(true, 11)
	var cases := [
		["対局の終了: 先後が「先手」の対局で同じ局面が 4 回現れると千日手として終局する", sente_repeats, {"opponent": 0, "player_is_gote": false}, Vector2i(6, 7), Vector2i(7, 7)],
		["対局の終了: 先後が「後手」の対局で同じ局面が 4 回現れると千日手として終局する", start_repeats, {"opponent": 0, "player_is_gote": true}, Vector2i(2, 1), Vector2i(1, 1)],
		["対局の終了: 「ふたりで対局」で同じ局面が 4 回現れると千日手として終局する", start_repeats, {"opponent": 1}, Vector2i(2, 1), Vector2i(1, 1)],
	]
	for c: Array in cases:
		_write_game(c[1], c[2])
		var main := await _start_main()
		var from: Vector2i = c[3]
		var to: Vector2i = c[4]
		main._on_move_submitted(main.game_state.get_piece(from.x, from.y), to.x, to.y, PromotionMode.Type.FORCE_STAY)
		await _wait_for_dialog(main)
		_expect(c[0], main._ending.get("type") == GameEnding.Type.SENNICHITE)
		main.common_dialog._on_yes_pressed()
		await process_frame
		await _finish_main(main)


func _check_restore_unflips() -> void:
	_write_game([], {"opponent": 0, "player_is_gote": true})
	var main := await _start_main()
	main._reset_game(MatchSettings.from_saved({"opponent": 1}))
	var sente_pawn: PieceState = main.game_state.get_piece(2, 6)
	_expect("新規対局: 盤を反転した対局のあとに「ふたりで対局」を始めると盤の反転を解除する", not main.board.is_flipped)
	_expect("新規対局: 盤を反転した対局のあとに「ふたりで対局」を始めると先手の駒の回転を 0° に戻す", main.board_view._node_for(sente_pawn).rotation_degrees == 0.0)
	_expect("新規対局: 盤を反転した対局のあとに「ふたりで対局」を始めると先手の駒台を手前側に戻す", not main.sente_piece_stand.is_far_side())
	_expect("新規対局: 盤を反転した対局のあとに「ふたりで対局」を始めると両方の札の名前を「先手」「後手」にする", main.sente_turn_card.name_label.text == "先手" and main.gote_turn_card.name_label.text == "後手")
	await _finish_main(main)


func _check_new_game_unflips() -> void:
	_write_game([], {"opponent": 0, "player_is_gote": true})
	var main := await _start_main()
	main.layout.apply(false, Vector2(1600, 900))
	main._on_new_game_button_pressed()
	main.common_dialog.choice_button(0, 1).button_pressed = true
	main.common_dialog._on_yes_pressed()
	await process_frame
	_expect("新規対局: 盤を反転した対局のあとにダイアログで「ふたりで対局」を選んで始めると盤の反転を解除する", not main.board.is_flipped)
	_expect("新規対局: 盤を反転した対局のあとにダイアログで「ふたりで対局」を選んで始めると両方の札の名前を「先手」「後手」にする", main.sente_turn_card.name_label.text == "先手" and main.gote_turn_card.name_label.text == "後手")
	_expect("新規対局: 盤を反転した対局のあとにダイアログで「ふたりで対局」を選んで始めると両方の駒台を元の位置に戻す", main.sente_piece_stand.position == Vector2(1162.5, 297.5) and main.gote_piece_stand.position == Vector2(347.5, 112.5))
	_expect("新規対局: 盤を反転した対局のあとにダイアログで「ふたりで対局」を選んで始めると両方の札を元の位置に戻す", main.sente_turn_card.position == Vector2(75, 707.5) and main.gote_turn_card.position == Vector2(75, 112.5))
	_expect("保存: 新規対局で「ふたりで対局」を選ぶと対局の形を「ふたりで対局」として保存する", _read_save().get("opponent") == 1)
	_expect("保存: 新規対局で「ふたりで対局」を選ぶと先後は前の対局の値のまま保存する", _read_save().get("player_is_gote") == true)
	await _finish_main(main)


func _check_new_game_ai_second() -> void:
	_write_game([], {"opponent": 1})
	var main := await _start_main()
	main._on_new_game_button_pressed()
	main.common_dialog.choice_button(0, 0).button_pressed = true
	main.common_dialog.choice_button(1, 1).button_pressed = true
	main.common_dialog.choice_button(2, 2).button_pressed = true
	main.common_dialog._on_yes_pressed()
	await process_frame
	_expect("新規対局: ダイアログで「AIと対局」「後手」を選んで始めると盤を反転する", main.board.is_flipped)
	var deadline := Time.get_ticks_msec() + 10000
	while (main.game_state.move_history.size() < 1 or main.is_ai_thinking) and Time.get_ticks_msec() < deadline:
		await process_frame
	_expect("新規対局: ダイアログで「AIと対局」「後手」を選んで始めると AI が先手の初手を指す", main.game_state.move_history.size() == 1)
	_expect("新規対局: ダイアログで選んだ強さの「よわい」で AI が探索する", main.engine_worker.ai_level == AiLevel.Level.WEAK)
	var data := _read_save()
	_expect("保存: 新規対局で選んだ対局の形・先後・強さを保存する", data.get("opponent") == 0 and data.get("player_is_gote") == true and data.get("level") == 2)
	await _finish_main(main)


func _check_cancel_new_game_keeps_settings() -> void:
	_write_game([_sente_pawn()], {"opponent": 0, "player_is_gote": true})
	var main := await _start_main()
	main._on_new_game_button_pressed()
	main.common_dialog.choice_button(0, 1).button_pressed = true
	main._on_new_game_button_pressed()
	_expect("新規対局: ダイアログを出しているあいだは新規対局のボタンをもう一度押しても選んだボタンを戻さない", main.common_dialog.choice_button(0, 1).button_pressed)
	main.common_dialog._on_no_pressed()
	await process_frame
	_expect("新規対局: 盤を反転した対局で「はじめない」を選ぶと対局の形を変えない", main.settings.opponent == MatchSettings.Opponent.AI)
	_expect("新規対局: 盤を反転した対局で「はじめない」を選ぶと盤の反転を保つ", main.board.is_flipped)
	_expect("新規対局: 盤を反転した対局で「はじめない」を選ぶと指した手を残す", main.game_state.move_history.size() == 1)
	await _finish_main(main)
