extends SceneTree


var _failures := 0


func _initialize() -> void:
	_check_wood_texture()
	_check_shadow_texture()
	_check_tatami_texture()
	_check_texture_files()
	_check_surfaces()
	_check_frame_rects()

	root.get_node("GameConfig").save_path = ""
	var scene: PackedScene = load("res://scenes/main/main.tscn")
	var main: Node2D = scene.instantiate()
	root.add_child(main)
	await process_frame

	await _check_piece_shadow(main)
	await _check_promoted_text(main)
	await _check_last_move(main)
	_check_guides(main)
	_check_check_highlight(main)
	_check_flipped_coordinates(main)
	await _check_check_highlight_in_one_frame()
	await _check_check_seal()

	main.queue_free()
	for i in 10:
		await process_frame

	print("== board_selftest: %s ==" % ("FAIL (%d)" % _failures if _failures > 0 else "ALL PASS"))
	quit(1 if _failures > 0 else 0)


func _expect(label: String, condition: bool) -> void:
	if condition:
		print("PASS: ", label)
	else:
		_failures += 1
		print("FAIL: ", label)


func _near(a: Color, b: Color) -> bool:
	var tolerance := 1.5 / 255.0
	return absf(a.r - b.r) <= tolerance and absf(a.g - b.g) <= tolerance and absf(a.b - b.b) <= tolerance and absf(a.a - b.a) <= tolerance


func _grain_spread(image: Image, vertical_grain: bool) -> float:
	var worst := 0.0
	var lines := image.get_height() if vertical_grain else image.get_width()
	var length := image.get_width() if vertical_grain else image.get_height()
	for b in range(0, lines, 5):
		var lo := 1.0
		var hi := 0.0
		for a in length:
			var c := image.get_pixel(a, b) if vertical_grain else image.get_pixel(b, a)
			lo = minf(lo, c.get_luminance())
			hi = maxf(hi, c.get_luminance())
		worst = maxf(worst, (hi - lo) / hi)
	return worst


func _check_wood_texture() -> void:
	var board := WoodTexture.create_image(Vector2i(675, 675), true)
	_expect("木目: 盤の画像の大きさは 675×675", board.get_size() == Vector2i(675, 675))
	_expect("木目: 盤の画像は上から下へのグラデーションで描く", _near(board.get_pixel(0, 0), Color("#ECD9B5")) and _near(board.get_pixel(0, 674), Color("#E5CFA8")))
	_expect("木目: 盤の画像は木目を横切る向きの明るさの差が 5% 以内", _grain_spread(board, true) <= 0.05)
	var stand := WoodTexture.create_image(Vector2i(90, 490), false)
	_expect("木目: 縦の駒台の画像は左から右へのグラデーションで描く", _near(stand.get_pixel(0, 0), Color("#ECD9B5")) and _near(stand.get_pixel(89, 10), Color("#E5CFA8")))
	_expect("木目: 縦の駒台の画像も木目を横切る向きの明るさの差が 5% 以内", _grain_spread(stand, false) <= 0.05)


func _check_shadow_texture() -> void:
	var source := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	source.fill(Color.WHITE)
	var shadow := ShadowTexture.create_image(source, 8, 1, 1)
	var total := 0.0
	for y in shadow.get_height():
		for x in shadow.get_width():
			total += shadow.get_pixel(x, y).a
	_expect("駒の影: 画像の大きさは元の画像の各辺に余白を足したもの", shadow.get_size() == Vector2i(20, 20))
	_expect("駒の影: ぼかしてもアルファの合計は元のまま", absf(total - 16.0) < 0.5)
	_expect("駒の影: 元の形の外までぼかす", shadow.get_pixel(7, 10).a > 0.0 and shadow.get_pixel(0, 0).a == 0.0)
	_expect("駒の影: 色は白", _near(Color(shadow.get_pixel(10, 10), 1.0), Color.WHITE))


func _check_tatami_texture() -> void:
	var image := TatamiTexture.create_image(Vector2i(256, 256))
	var base := Color("b3b58a")
	var dark := Color("2b262214")
	_expect("畳: 画像の大きさは 256×256", image.get_size() == Vector2i(256, 256))
	_expect("畳: 目のない行は地色", _near(image.get_pixel(0, 0), base) and _near(image.get_pixel(0, 5), base))
	_expect("畳: 暗い目は 3 行で中央の行が濃い", _near(image.get_pixel(0, 3), base.blend(dark)) and _near(image.get_pixel(0, 2), base.blend(Color(dark, dark.a / 2.0))) and _near(image.get_pixel(0, 4), image.get_pixel(0, 2)))
	_expect("畳: 明るい目は 1 行", _near(image.get_pixel(0, 6), base.blend(Color("ffffff0f"))) and _near(image.get_pixel(0, 7), base))
	var uniform := true
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y) != image.get_pixel(0, y % 8):
				uniform = false
	_expect("畳: 横の目は 8px ごとにくり返し横にむらがない", uniform)
	_expect("畳: 上下に並べても目の間隔が 8px のまま", _near(image.get_pixel(0, 255), image.get_pixel(0, 7)))


func _check_texture_files() -> void:
	_expect_texture_size("画像のファイル: 盤の木目の大きさは 675×675", "res://assets/images/wood_board.png", Vector2(675, 675))
	_expect_texture_size("画像のファイル: 縦の駒台の木目の大きさは 90×490", "res://assets/images/wood_stand.png", Vector2(90, 490))
	_expect_texture_size("画像のファイル: 横の駒台の木目の大きさは 630×70", "res://assets/images/wood_stand_wide.png", Vector2(630, 70))
	_expect_texture_size("画像のファイル: 駒の影の大きさは 304×304", "res://assets/images/piece_shadow.png", Vector2(304, 304))
	_expect_texture_size("画像のファイル: 畳の大きさは 256×256", "res://assets/images/tatami.png", Vector2(256, 256))
	var tatami_import := ConfigFile.new()
	_expect("画像のファイル: 畳は mipmap を作る", tatami_import.load("res://assets/images/tatami.png.import") == OK and tatami_import.get_value("params", "mipmaps/generate", false) == true)


func _expect_texture_size(label: String, path: String, size: Vector2) -> void:
	if not ResourceLoader.exists(path):
		_expect(label, false)
		return
	var texture: Texture2D = load(path)
	_expect(label, texture.get_size() == size)


func _check_surfaces() -> void:
	var stand: PieceStand = load("res://scenes/piece_stand/piece_stand.tscn").instantiate()
	root.add_child(stand)
	_expect("盤: 天面に盤の木目の画像を貼る", Board.SURFACE_TEXTURE.get_size() == Vector2(675, 675))
	_expect("盤: 星は 3 本目と 6 本目の線の交点の 4 か所", Board.STAR_POINTS == [Vector2(210, 210), Vector2(420, 210), Vector2(210, 420), Vector2(420, 420)])
	_expect("駒台: 縦並びでは天面に縦の駒台の木目を貼る", stand.surface_texture() == PieceStand.SURFACE_TEXTURE)
	stand.set_horizontal(true)
	_expect("駒台: 横並びにすると天面を横の駒台の木目に替える", stand.surface_texture() == PieceStand.WIDE_SURFACE_TEXTURE)
	stand.set_horizontal(false)
	_expect("駒台: 縦並びに戻すと天面を縦の駒台の木目に戻す", stand.surface_texture() == PieceStand.SURFACE_TEXTURE)
	stand.queue_free()


func _shadow_offset(piece: Piece) -> Vector2:
	return piece.to_global(piece._shadow.position) - piece.global_position


func _check_piece_shadow(main: Node2D) -> void:
	var sente: Piece = main.board_view._node_for(main.game_state.get_piece(2, 6))
	var gote: Piece = main.board_view._node_for(main.game_state.get_piece(4, 2))
	_expect("駒の影: 駒の画像より下に描く", sente._shadow.get_index() == 0)
	_expect("駒の影: 先手の駒の影は画面の右下 (2, 4) にずらす", _shadow_offset(sente).is_equal_approx(Vector2(2, 4)))
	_expect("駒の影: 後手の駒の影も画面の右下 (2, 4) にずらす", _shadow_offset(gote).is_equal_approx(Vector2(2, 4)))
	_expect("駒の影: 白の画像に半透明の焦げ茶を掛ける", sente._shadow.modulate == Color("2a180866"))
	sente.set_held(true, false)
	_expect("駒の影: その場で持った駒の影は (3, 7) にずらして濃くする", _shadow_offset(sente).is_equal_approx(Vector2(3, 7)) and sente._shadow.modulate == Color("2a180880"))
	sente.set_held(false, false)
	_expect("駒の影: 離すと元のずらしと濃さに戻る", _shadow_offset(sente).is_equal_approx(Vector2(2, 4)) and sente._shadow.modulate == Color("2a180866"))
	main.game_state.set_promoted(gote.state, true)
	await gote.play_flip()
	_expect("駒の影: 成って裏返ったあとも画面の右下 (2, 4) にずらす", _shadow_offset(gote).is_equal_approx(Vector2(2, 4)))


func _check_promoted_text(main: Node2D) -> void:
	var gote: Piece = main.board_view._node_for(main.game_state.get_piece(2, 2))
	_expect("駒の文字: 成っていない駒の文字は黒", gote.label.modulate == Color.BLACK)
	main.game_state.set_promoted(gote.state, true)
	await gote.play_flip()
	_expect("駒の文字: 成った駒の文字は臙脂", gote.label.modulate == Color("8f1d21"))


func _check_frame_rects() -> void:
	var cell := Rect2(0, 0, 70, 70)
	var rects := Board.frame_rects(cell, 4.0)
	var area := 0.0
	for r in rects:
		area += r.get_area()
	_expect("選択枠: 帯は 4 つの矩形でマスに収まる", rects.size() == 4 and rects.all(func(r: Rect2) -> bool: return cell.encloses(r)))
	_expect("選択枠: 4 つの矩形は重ならず幅 4px の帯を埋める", is_equal_approx(area, 70.0 * 70.0 - 62.0 * 62.0))


func _check_last_move(main: Node2D) -> void:
	var board: Board = main.board
	board.update_last_move_highlight(2, 5)
	_expect("最終手のハイライト: 色は朱の半透明", board._last_move_rect.color == Color("b8322a4d"))
	_expect("最終手のハイライト: 駒より下に描く", board._last_move_rect.get_index() == 0)
	_expect("最終手のハイライト: 透明から現れる", board._last_move_rect.modulate.a == 0.0)
	await create_timer(0.3).timeout
	_expect("最終手のハイライト: 0.2 秒で現れる", board._last_move_rect.modulate.a == 1.0)
	await create_timer(0.6).timeout
	_expect("最終手のハイライト: 現れたあとは明滅しない", board._last_move_rect.modulate.a == 1.0)
	board.update_last_move_highlight(3, 5)
	await create_timer(0.1).timeout
	board.update_last_move_highlight(4, 5)
	_expect("最終手のハイライト: 現れる途中で次の手を指すと次のマスで透明から現れ直す", board._last_move_rect.position == Vector2(4 * 70, 5 * 70) and board._last_move_rect.modulate.a == 0.0)
	await create_timer(0.3).timeout
	_expect("最終手のハイライト: 現れ直したあとも不透明で止まる", board._last_move_rect.modulate.a == 1.0)
	main.board_view.rebuild()
	board.update_last_move_highlight(2, 5)
	_expect("最終手のハイライト: 盤を作り直したあとも駒より下に描く", board._last_move_rect.get_index() == 0)
	board.show_selection(Vector2i(2, 6))
	_expect("選択枠: ガイドより手前に描く", board._selection_rect.z_index == 12)
	board.clear_overlays()


func _check_check_highlight(main: Node2D) -> void:
	var board: Board = main.board
	_expect("王手のマス: 塗りの色は朱の半透明", Board.CHECK_FILL_COLOR == Color("b8322a40"))

	board.update_last_move_highlight(4, 7)
	board.show_check_highlight(4, 8)
	_expect("王手のマス: 塗りを玉のマスに置く", board._check_fill.position == Vector2(280, 560))
	_expect("王手のマス: 塗りは最終手のハイライトより上で駒より下に描く", _is_check_fill_between(board))

	board.clear_check_highlight()
	_expect("王手のマス: 消すと塗りがなくなる", board._check_fill == null)

	board.clear_last_move_highlight()
	board.show_check_highlight(4, 8)
	board.update_last_move_highlight(4, 7)
	_expect("王手のマス: あとから最終手のハイライトを出しても塗りはその上で駒より下に描く", _is_check_fill_between(board))

	main.board_view.rebuild()
	_expect("王手のマス: 盤を作り直すと消える", board._check_fill == null)
	board.clear_overlays()


func _check_flipped_coordinates(main: Node2D) -> void:
	var board: Board = main.board
	_expect("盤の数字: 反転前は筋を左から９…１、段を上から一…九の順に描く", board.col_label(0) == "９" and board.row_label(0) == "一")
	_expect("マスの位置: 反転前はマス (0, 0) の中心を左上に置く", board.cell_to_position(0, 0) == Vector2(35, 35))
	board.set_flipped(true)
	_expect("盤の数字: 反転時は筋を左から１…９の順に描く", board.col_label(0) == "１" and board.col_label(8) == "９")
	_expect("盤の数字: 反転時は段を上から九…一の順に描く", board.row_label(0) == "九" and board.row_label(8) == "一")
	_expect("マスの位置: 反転時はマスの中心を盤の中央について点対称の位置に置く", board.cell_to_position(2, 6) == Vector2(455, 175))
	_expect("マスの位置: 反転時は位置からマスへの変換も点対称にする", board.position_to_cell(Vector2(455, 175)) == Vector2i(2, 6))
	var outside := board.position_to_cell(Vector2(-10, -10))
	_expect("マスの位置: 反転時も盤外の位置は盤外のマスとして返す", outside.x < 0 or outside.x >= 9 or outside.y < 0 or outside.y >= 9)
	board.update_last_move_highlight(2, 5)
	_expect("最終手のハイライト: 反転時は点対称のマスに置く", board._last_move_rect.position == Vector2(420, 210))
	board.show_check_highlight(4, 8)
	_expect("王手のマス: 反転時は塗りを点対称のマスに置く", board._check_fill.position == Vector2(280, 0))
	board.show_selection(Vector2i(2, 6))
	_expect("選択枠: 反転時は点対称のマスに置く", board._selection_rect.position == Vector2(420, 140))
	board.clear_overlays()
	board.set_flipped(false)
	_expect("マスの位置: 反転を解除するとマスの中心を元の位置に戻す", board.cell_to_position(2, 6) == Vector2(175, 455))


func _is_check_fill_between(board: Board) -> bool:
	var piece_indices := board.get_children().filter(func(child: Node) -> bool: return child is Piece and not child.is_queued_for_deletion()).map(func(child: Node) -> int: return child.get_index())
	return board._last_move_rect.get_index() < board._check_fill.get_index() and board._check_fill.get_index() < piece_indices.min()


func _check_check_highlight_in_one_frame() -> void:
	var board := Board.new()
	root.add_child(board)
	await process_frame
	board.show_check_highlight(4, 0)
	board.clear_check_highlight()
	await process_frame
	await process_frame
	_expect("王手のマス: 出したフレームのうちに消すと塗りがなくなる", board._check_fill == null and board.get_child_count() == 0)

	board.show_check_highlight(4, 0)
	board.clear_check_highlight()
	board.show_check_highlight(4, 8)
	await process_frame
	await process_frame
	_expect("王手のマス: 出したフレームのうちに消して出し直すと新しいマスに塗りを置く", board._check_fill != null and board._check_fill.position == Vector2(280, 560))
	board.queue_free()


func _check_check_seal() -> void:
	var board := Board.new()
	root.add_child(board)
	_expect("王手の印: 色は朱の半透明", CheckSeal.COLOR == Color("b8322aeb"))
	board.play_check_seal()
	var seal: CheckSeal = board._check_seal
	_expect("王手の印: 大きさは 170px で -6° 傾ける", CheckSeal.SIZE == 170.0 and is_equal_approx(seal.rotation, deg_to_rad(-6.0)))
	_expect("王手の印: 盤の中央に置く", seal.position == Vector2(315, 315))
	_expect("王手の印: 選択枠より手前に描く", seal.z_index == 20)
	_expect("王手の印: 1.25 倍の大きさから現れる", seal.visible and seal.scale == Vector2.ONE * CheckSeal.START_SCALE)
	_expect("王手の印: 0.15 秒で現れて 0.5 秒見せて 0.2 秒で消える", CheckSeal.PRESS_SEC == 0.15 and CheckSeal.HOLD_SEC == 0.5 and CheckSeal.FADE_SEC == 0.2)
	await create_timer(0.4).timeout
	board.play_check_seal()
	_expect("王手の印: 出ている間にもう一度出すと 1.25 倍の大きさに戻る", seal.visible and seal.scale == Vector2.ONE * 1.25)
	await create_timer(0.6).timeout
	_expect("王手の印: 出ている間にもう一度出すと最初から現れ直す", board.is_check_seal_playing() and seal.visible)
	await create_timer(0.5).timeout
	_expect("王手の印: 約 0.85 秒で消える", not board.is_check_seal_playing() and not seal.visible)
	board.play_check_seal()
	board.cancel_check_seal()
	_expect("王手の印: 止めるとすぐに消える", not board.is_check_seal_playing() and not seal.visible)
	board.queue_free()


func _check_guides(main: Node2D) -> void:
	var input_controller_script: GDScript = load("res://scripts/game/input_controller.gd")
	var destinations: Array[Vector2i] = [Vector2i(2, 2), Vector2i(2, 4)]
	_expect("ガイド: 移動先のうち駒のあるマスだけを取れるマスとして返す", input_controller_script.captures_among(destinations, main.game_state) == [Vector2i(2, 2)])

	var board: Board = main.board
	var captures: Array[Vector2i] = [Vector2i(2, 2)]
	board.show_guides(destinations, captures)
	_expect("ガイド: 移動先と取れるマスを出す", board._active_guides == destinations and board._capture_guides == captures)
	_expect("ガイド: ヒントの矢印と選択枠の間に描く", board._guide_layer.z_index == 7)
	_expect("ガイド: 丸を和紙色の細い縁で囲む", Board.GUIDE_DOT_RIM_COLOR == Color(WaTheme.WASHI, 0.7) and Board.GUIDE_DOT_RIM_WIDTH == 1.5)
	board.clear_guides()
	_expect("ガイド: 消すと移動先も取れるマスも空にする", board._active_guides.is_empty() and board._capture_guides.is_empty())

	var gote_pawn: PieceState = main.game_state.get_piece(2, 2)
	main.game_state.move_piece(gote_pawn, 2, 5)
	main.board_view.place_piece(gote_pawn)
	main.input_controller.handle_tap(Vector2i(2, 6), main.game_state.get_piece(2, 6), true)
	_expect("ガイド: 駒を選ぶと相手の駒がある移動先を取れるマスとして出す", board._capture_guides == [Vector2i(2, 5)])
	main.input_controller.cancel_holding()
