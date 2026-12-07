extends SceneTree


const BOARD_SIZE = 675.0
const BOARD_MARGIN = 22.5


var _failures := 0


func _initialize() -> void:
	root.get_node("GameConfig").save_path = ""
	var scene: PackedScene = load("res://scenes/main/main.tscn")
	var main: Node2D = scene.instantiate()
	root.add_child(main)
	await process_frame

	main.layout.apply(false, Vector2(1600, 900))
	var layout_script: GDScript = load("res://scripts/main/main_layout.gd")
	_check_static(layout_script)
	_check_landscape(main)
	_check_background(main)
	_check_deferred_update(main)
	var snapshot := _snapshot(main)
	_check_cancel_on_change(main)
	for size in [Vector2(720, 1280), Vector2(720, 1558), Vector2(756, 1280)]:
		_check_fit(main, size)
	_check_button_heights(main, 80.0)
	_check_portrait_visibility(main)
	_check_history(main)
	_check_wide(main, snapshot)
	_check_flipped_layout(main, snapshot)
	_check_restore(main, snapshot)

	main.queue_free()
	await process_frame

	print("== layout_selftest: %s ==" % ("FAIL (%d)" % _failures if _failures > 0 else "ALL PASS"))
	quit(1 if _failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _check_static(layout_script: GDScript) -> void:
	_expect("判定: 縦長の画面は縦", layout_script.is_portrait(Vector2(390, 844)))
	_expect("判定: 横長の画面は横", not layout_script.is_portrait(Vector2(1600, 900)))
	_expect("判定: 正方形の画面は横", not layout_script.is_portrait(Vector2(800, 800)))
	_expect("見える範囲: 縦長の機種では高さが伸びる", layout_script.visible_size_for(Vector2(390, 844)).is_equal_approx(Vector2(720, 844 * 720 / 390.0)))
	_expect("見える範囲: 高さが削られると幅が伸びる", layout_script.visible_size_for(Vector2(390, 660)).is_equal_approx(Vector2(390 * 1280 / 660.0, 1280)))
	_expect("見える範囲: 横は 1600×900", layout_script.visible_size_for(Vector2(1920, 1080)) == Vector2(1600, 900))
	_expect("見える範囲: 21:9 の画面では幅が伸びる", layout_script.visible_size_for(Vector2(2560, 1080)).is_equal_approx(Vector2(2560 * 900 / 1080.0, 900)))
	_expect("見える範囲: 4:3 の画面では高さが伸びる", layout_script.visible_size_for(Vector2(1024, 768)).is_equal_approx(Vector2(1600, 1200)))


func _snapshot(main: Node2D) -> Dictionary:
	return {
		"board": main.board.position,
		"sente_stand": main.sente_piece_stand.position,
		"gote_stand": main.gote_piece_stand.position,
		"history_position": main.move_history_panel.position,
		"history_size": main.move_history_panel.size,
		"buttons_position": main.button_container.position,
		"buttons_size": main.button_container.size,
		"win_rate_bar": main.win_rate_bar.position,
		"button_height": main.new_game_button.custom_minimum_size.y,
		"dialog_button_height": main.common_dialog.yes_button.custom_minimum_size.y,
		"sente_card": main.sente_turn_card.position,
		"gote_card": main.gote_turn_card.position,
		"card_size": main.sente_turn_card.size,
		"buttons_vertical": main.button_container.vertical,
	}


func _check_cancel_on_change(main: Node2D) -> void:
	var state: PieceState = main.game_state.get_piece(2, 6)
	var piece: Piece = main.board_view._node_for(state)
	var base_scale := piece.scale
	main.input_controller.handle_tap(Vector2i(2, 6), state, true)
	var arrows: Array[Dictionary] = [{"from": Vector2(35, 35), "to": Vector2(105, 105), "rank": 1}]
	main.board.show_hint_arrows(arrows)

	main.layout.apply(true, Vector2(720, 1280))
	_expect("切り替え: 縦になる", main.layout.is_portrait_layout)
	_expect("切り替え: 選択を解除する", not piece.is_held and piece.scale.is_equal_approx(base_scale))
	_expect("切り替え: 選択枠を消す", not main.board._selection_rect.visible)
	_expect("切り替え: ヒントの矢印を消す", main.board._hint_arrows.is_empty())


func _rects(main: Node2D) -> Dictionary:
	return {
		"後手の駒台": Rect2(main.gote_piece_stand.position, main.gote_piece_stand.get_stand_size()),
		"盤": Rect2(main.board.position - Vector2(BOARD_MARGIN, BOARD_MARGIN), Vector2(BOARD_SIZE, BOARD_SIZE)),
		"先手の駒台": Rect2(main.sente_piece_stand.position, main.sente_piece_stand.get_stand_size()),
		"勝率バー": Rect2(main.win_rate_bar.position, main.win_rate_bar.size),
		"ボタン": Rect2(main.button_container.position, main.button_container.size),
		"直前の指し手": Rect2(main.last_move_panel.position, main.last_move_panel.size),
		"後手の札": Rect2(main.gote_turn_card.position, main.gote_turn_card.size),
		"先手の札": Rect2(main.sente_turn_card.position, main.sente_turn_card.size),
	}


func _check_fit(main: Node2D, size: Vector2) -> void:
	main.layout.apply(true, size)
	var screen := Rect2(Vector2.ZERO, size)
	var rects := _rects(main)
	var names: Array = rects.keys()
	for name in names:
		_expect("%s: %s が画面に収まる" % [size, name], screen.encloses(rects[name]))
	for i in range(names.size()):
		for j in range(i + 1, names.size()):
			_expect("%s: %s と %s が重ならない" % [size, names[i], names[j]], not rects[names[i]].intersects(rects[names[j]]))
	_expect("%s: 盤が左右中央にある" % size, is_equal_approx(rects["盤"].get_center().x, size.x / 2.0))
	_expect("%s: 後手の駒台の左端を盤にそろえる" % size, is_equal_approx(rects["後手の駒台"].position.x, rects["盤"].position.x))
	_expect("%s: 先手の駒台の右端を盤にそろえる" % size, is_equal_approx(rects["先手の駒台"].end.x, rects["盤"].end.x))
	_expect("%s: 後手の駒台は盤の上にある" % size, rects["後手の駒台"].end.y <= rects["盤"].position.y)
	_expect("%s: 先手の駒台は盤の下にある" % size, rects["先手の駒台"].position.y >= rects["盤"].end.y)
	_expect("%s: ボタンは最下部にある" % size, is_equal_approx(rects["ボタン"].end.y, size.y - 40.0))
	_expect("%s: 後手の札の左端を盤にそろえる" % size, is_equal_approx(rects["後手の札"].position.x, rects["盤"].position.x))
	_expect("%s: 直前の指し手の右端を盤にそろえる" % size, is_equal_approx(rects["直前の指し手"].end.x, rects["盤"].end.x))
	_expect("%s: 札と直前の指し手を上から 40px の 1 段に並べる" % size, rects["後手の札"].position.y == 40.0 and rects["先手の札"].position.y == 40.0 and rects["直前の指し手"].position.y == 40.0)
	_expect("%s: 札の大きさは 190×80" % size, rects["後手の札"].size == Vector2(190, 80) and rects["先手の札"].size == Vector2(190, 80))
	_expect("%s: 直前の指し手の大きさは 275×80" % size, rects["直前の指し手"].size == Vector2(275, 80))
	_expect("%s: 背景が画面を覆う" % size, main.background._tatami.size == size and main.background._light.size == size)
	_expect("%s: 光の中心は盤の中心" % size, _light_center(main).is_equal_approx(_board_center(main)))


func _check_button_heights(main: Node2D, height: float) -> void:
	for child in main.button_container.get_children():
		if child is Button:
			_expect("ボタンの最小の高さ: %s が %s" % [child.name, height], child.custom_minimum_size.y == height)
	_expect("ボタンの最小の高さ: ダイアログの「はい」が %s" % height, main.common_dialog.yes_button.custom_minimum_size.y == height)
	_expect("ボタンの最小の高さ: ダイアログの「いいえ」が %s" % height, main.common_dialog.no_button.custom_minimum_size.y == height)


func _check_portrait_visibility(main: Node2D) -> void:
	_expect("縦: 駒台を横並びにする", main.sente_piece_stand.is_horizontal and main.gote_piece_stand.is_horizontal)
	_expect("縦: 棋譜ボタンを表示する", main.history_button.visible)
	_expect("縦: 直前の指し手を表示する", main.last_move_panel.visible)
	_expect("縦: ボタンを横に並べる", not main.button_container.vertical)
	var text: String = main.last_move_label.text
	main.last_move_label.text = "123 ▲同　成銀"
	_expect("縦: 直前の指し手が最も長くても幅 275px に収まる", main.last_move_panel.get_combined_minimum_size().x <= 275.0)
	main.last_move_label.text = text
	_expect("縦: 棋譜は閉じている", not main.move_history_panel.visible and not main.history_backdrop.visible)


func _check_history(main: Node2D) -> void:
	main.layout.set_history_open(true)
	_expect("棋譜: 開くとパネルと背景を表示する", main.layout.is_history_open() and main.move_history_panel.visible and main.history_backdrop.visible)
	_expect("棋譜: パネルを背景より前面に出す", main.move_history_panel.z_index > main.history_backdrop.z_index and main.history_backdrop.z_index >= 20)
	_expect("棋譜: パネルを最後の子に移して入力を最前面で受ける", main.get_child(main.get_child_count() - 1) == main.move_history_panel)

	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	main._on_history_backdrop_gui_input(click)
	_expect("棋譜: 背景をクリックすると閉じる", not main.layout.is_history_open() and not main.history_backdrop.visible)

	main._on_history_button_pressed()
	_expect("棋譜: ボタンで開く", main.layout.is_history_open())
	main.layout.apply(true, Vector2(720, 1558))
	_expect("棋譜: 縦のまま画面の大きさが変わっても閉じない", main.layout.is_history_open() and main.history_backdrop.visible)
	main.layout.apply(false, Vector2(1600, 900))
	main.layout.apply(true, Vector2(720, 1280))
	_expect("棋譜: 向きが変わると閉じる", not main.layout.is_history_open() and not main.history_backdrop.visible)


func _check_flipped_layout(main: Node2D, snapshot: Dictionary) -> void:
	main.layout.apply(false, Vector2(1600, 900))
	main.layout.set_flipped(true)
	_expect("横: 反転時は先手と後手の駒台の位置を入れ替える", main.sente_piece_stand.position == snapshot.gote_stand and main.gote_piece_stand.position == snapshot.sente_stand)
	_expect("横: 反転時は先手と後手の札の位置を入れ替える", main.sente_turn_card.position == snapshot.gote_card and main.gote_turn_card.position == snapshot.sente_card)
	main.layout.apply(true, Vector2(720, 1280))
	_expect("縦: 反転時は先手の駒台を盤の上に置く", main.sente_piece_stand.position.y < main.board.position.y)
	_expect("縦: 反転時は後手の駒台を盤の下に置く", main.gote_piece_stand.position.y > main.board.position.y)
	_expect("縦: 反転時は先手の札を後手の札より左に置く", main.sente_turn_card.position.x < main.gote_turn_card.position.x)
	_expect("縦: 反転時も盤・駒台・札・勝率バー・ボタン・直前の指し手が互いに重ならない", _no_overlap(main))
	main.layout.apply(false, Vector2(1600, 900))
	_expect("横に戻す: 反転時も先手の駒台を後手の駒台の位置に置く", main.sente_piece_stand.position == snapshot.gote_stand)
	main.layout.set_flipped(false)
	_expect("横: 反転を解除すると先手の駒台を元の位置に戻す", main.sente_piece_stand.position == snapshot.sente_stand)
	_expect("横: 反転を解除すると後手の札を元の位置に戻す", main.gote_turn_card.position == snapshot.gote_card)


func _no_overlap(main: Node2D) -> bool:
	var rects := _rects(main)
	var names: Array = rects.keys()
	for i in range(names.size()):
		for j in range(i + 1, names.size()):
			if rects[names[i]].intersects(rects[names[j]]):
				return false
	return true


func _check_restore(main: Node2D, snapshot: Dictionary) -> void:
	main.layout.apply(false, Vector2(1600, 900))
	var now := _snapshot(main)
	for key in snapshot:
		_expect("横に戻す: %s が元に戻る" % key, now[key] == snapshot[key])
	_expect("横に戻す: 駒台を縦並びにする", not main.sente_piece_stand.is_horizontal and not main.gote_piece_stand.is_horizontal)
	_expect("横に戻す: 棋譜パネルを表示する", main.move_history_panel.visible)
	_expect("横に戻す: 棋譜ボタンを隠す", not main.history_button.visible)
	_expect("横に戻す: 直前の指し手を隠す", not main.last_move_panel.visible)
	main.layout.set_history_open(false)
	_expect("横に戻す: 横では棋譜を閉じる操作を無視する", main.move_history_panel.visible)


func _check_wide(main: Node2D, snapshot: Dictionary) -> void:
	for size: Vector2 in [Vector2(2100, 900), Vector2(1600, 1200)]:
		main.layout.apply(false, size)
		var offset := (size - Vector2(1600, 900)) / 2.0
		var now := _snapshot(main)
		for key in ["board", "sente_stand", "gote_stand", "history_position", "buttons_position", "win_rate_bar", "sente_card", "gote_card"]:
			_expect("%s: %s を 1600×900 の配置ごと中央に寄せる" % [size, key], now[key] == snapshot[key] + offset)
		_expect("%s: 背景が画面を覆う" % size, main.background._tatami.size == size and main.background._light.size == size)
		_expect("%s: 光の中心は盤の中心" % size, _light_center(main).is_equal_approx(_board_center(main)))
		var event := InputEventMouseButton.new()
		event.position = main.board.position + Vector2(35 + 70 * 2, 35 + 70 * 6)
		_expect("%s: 盤のマスの中心のクリックをそのマスとして受け取る" % size, main._tap_coord(event) == Vector2i(2, 6))
		_expect("%s: ボタンを押せる範囲も中央に寄る" % size, main.button_container.get_global_rect().position == Vector2(75, 330) + offset)


func _board_center(main: Node2D) -> Vector2:
	return main.board.position + Vector2(315, 315)


func _light_center(main: Node2D) -> Vector2:
	var light: GradientTexture2D = main.background._light.texture
	return light.fill_from * main.background._light.size


func _check_background(main: Node2D) -> void:
	var background: Background = main.background
	var light: GradientTexture2D = background._light.texture
	_expect("背景: 盤より奥に描く", background.layer == -1)
	_expect("背景: 畳も光も入力を受けない", background._tatami.mouse_filter == Control.MOUSE_FILTER_IGNORE and background._light.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	_expect("背景: 畳はタイルを繰り返して mipmap で縮める", background._tatami.stretch_mode == TextureRect.STRETCH_TILE and background._tatami.texture_repeat == CanvasItem.TEXTURE_REPEAT_ENABLED and background._tatami.texture_filter == CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS)
	_expect("背景: 光は中心が明るく 55% で透明になり外周が暗い", light.fill == GradientTexture2D.FILL_RADIAL and light.gradient.offsets == PackedFloat32Array([0.0, 0.55, 0.5501, 1.0]) and light.gradient.colors == PackedColorArray([Color("fff6dc1f"), Color("fff6dc00"), Color("2b262200"), Color("2b262224")]))
	_expect("背景: 光の半径は見える範囲の各辺の √2/2", is_equal_approx((light.fill_to - light.fill_from).x, sqrt(0.5)) and is_zero_approx((light.fill_to - light.fill_from).y))
	_expect("横: 背景が 1600×900 を覆う", background._tatami.position == Vector2.ZERO and background._tatami.size == Vector2(1600, 900) and background._light.size == Vector2(1600, 900))
	_expect("横: 光の中心は盤の中心", _light_center(main).is_equal_approx(_board_center(main)))
	var clear_color: Color = ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color")
	var tatami := Color("b3b58a")
	var tolerance := 1.5 / 255.0
	_expect("背景: ウィンドウの背景色は畳と同じ", absf(clear_color.r - tatami.r) <= tolerance and absf(clear_color.g - tatami.g) <= tolerance and absf(clear_color.b - tatami.b) <= tolerance and clear_color.a == 1.0)


func _check_deferred_update(main: Node2D) -> void:
	var flags := -1
	for connection in root.size_changed.get_connections():
		if connection.callable == Callable(main.layout, "update"):
			flags = connection.flags
	_expect("切り替え: 画面の大きさの変化を遅延呼び出しで受ける", flags != -1 and flags & CONNECT_DEFERRED != 0)


func _check_landscape(main: Node2D) -> void:
	var buttons := Rect2(main.button_container.position, main.button_container.size)
	var gote_card := Rect2(main.gote_turn_card.position, main.gote_turn_card.size)
	var sente_card := Rect2(main.sente_turn_card.position, main.sente_turn_card.size)
	_expect("横: ボタンを縦に並べる", main.button_container.vertical)
	_expect("横: ボタンの列の左上は (75, 330) で幅は 225px", buttons.position == Vector2(75, 330) and buttons.size.x == 225.0)
	_expect("横: ボタンの列は 2 枚の札の間に収まる", buttons.position.y >= gote_card.end.y and buttons.end.y <= sente_card.position.y)
	_expect("横: 札の大きさは 225×80", gote_card.size == Vector2(225, 80) and sente_card.size == Vector2(225, 80))
	_expect("横: 後手の札と後手の駒台が重ならない", not gote_card.intersects(Rect2(main.gote_piece_stand.position, main.gote_piece_stand.get_stand_size())))
	_expect("横: 直前の指し手を隠す", not main.last_move_panel.visible)
	_expect("横: 16:9 でない画面では見える範囲を広げる", root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND)
