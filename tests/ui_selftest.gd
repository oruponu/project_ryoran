extends SceneTree


const ROW_CHOICE_COUNTS = [2, 2, 3]


var _failures := 0


func _initialize() -> void:
	_check_theme_images()
	_check_theme()
	await _check_choice_button()
	await _check_dialog()
	await _check_win_rate_bar()
	await _check_turn_card()

	print("== ui_selftest: %s ==" % ("FAIL (%d)" % _failures if _failures > 0 else "ALL PASS"))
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


func _check_theme_images() -> void:
	var frame := WaTheme.frame_image(WaTheme.SUMI)
	_expect("墨の面: 中央は墨", _near(frame.get_pixel(12, 12), WaTheme.SUMI))
	_expect("墨の面: 外周から 7px 内側に和紙色の罫を描く", _near(frame.get_pixel(12, 7), WaTheme.SUMI.blend(Color(WaTheme.WASHI, 0.25))))
	_expect("墨の面: 角は透明", frame.get_pixel(0, 0).a == 0.0)

	var top := Color("403832")
	var bottom := Color("2b2622")
	var highlight := Color("fbf8f033")
	var button := WaTheme.button_image(top, bottom, WaTheme.SUMI_EDGE, highlight, false)
	_expect("木札: 面を上から下へのグラデーションで描く", _near(button.get_pixel(12, 20), top.lerp(bottom, 20.0 / 35.0)))
	_expect("木札: 上端に光を描く", _near(button.get_pixel(12, 0), top.blend(highlight)))
	_expect("木札: 下に 6px の厚みを描く", _near(button.get_pixel(12, 36), WaTheme.SUMI_EDGE) and _near(button.get_pixel(12, 41), WaTheme.SUMI_EDGE))
	_expect("木札: 厚みの下に薄い影を描く", button.get_pixel(12, 43).a > 0.0 and button.get_pixel(12, 43).a < 0.41)
	_expect("木札: 角は透明", button.get_pixel(0, 0).a == 0.0)
	var pressed := WaTheme.button_image(top, bottom, WaTheme.SUMI_EDGE, highlight, true)
	_expect("木札: 押下では上 6px を空ける", pressed.get_pixel(12, 2).a == 0.0)
	_expect("木札: 押下では厚みと影を描かない", not _near(pressed.get_pixel(12, 38), WaTheme.SUMI_EDGE) and pressed.get_pixel(12, 44).a == 0.0)


func _check_theme() -> void:
	var theme := WaTheme.create()
	_expect("テーマ: 朱の木札は Button の変種", theme.get_type_variation_base(&"DangerButton") == &"Button")
	_expect("テーマ: 明るい墨の木札は Button の変種", theme.get_type_variation_base(&"DialogButton") == &"Button")
	var dialog_normal = theme.get_stylebox(&"normal", &"DialogButton")
	var dialog_hover = theme.get_stylebox(&"hover", &"DialogButton")
	_expect("木札: ダイアログの中は面を一段明るい墨で描く", dialog_normal is StyleBoxTexture and _near(dialog_normal.texture.get_image().get_pixel(12, 20), Color("5e544b").lerp(Color("463e37"), 20.0 / 35.0)))
	_expect("木札: ダイアログの中はホバーで面を明るくする", dialog_hover is StyleBoxTexture and _near(dialog_hover.texture.get_image().get_pixel(12, 20), Color("6a5f55").lerp(Color("524840"), 20.0 / 35.0)))
	_expect("木札: ダイアログの中も厚みは濃い墨", dialog_normal is StyleBoxTexture and _near(dialog_normal.texture.get_image().get_pixel(12, 38), WaTheme.SUMI_EDGE))
	_expect("テーマ: 手番の札は PanelContainer の変種", theme.get_type_variation_base(&"TurnCard") == &"PanelContainer")
	_expect("テーマ: 書体は設定しない", not theme.has_default_font())
	var normal: StyleBoxTexture = theme.get_stylebox(&"normal", &"Button")
	var disabled: StyleBoxTexture = theme.get_stylebox(&"disabled", &"Button")
	var pressed_box: StyleBoxTexture = theme.get_stylebox(&"pressed", &"Button")
	_expect("木札: 無効でも余白と画像の大きさは変えない", disabled.get_minimum_size() == normal.get_minimum_size() and disabled.texture.get_size() == normal.texture.get_size())
	_expect("木札: 押下で文字を 6px 下げる", pressed_box.content_margin_top == normal.content_margin_top + 6.0 and pressed_box.content_margin_bottom == normal.content_margin_bottom - 6.0)
	_expect("木札: 無効の文字は暗い和紙色", theme.get_color(&"font_disabled_color", &"Button").is_equal_approx(WaTheme.DISABLED_TEXT))
	_expect("テーマ: 文字は和紙色", theme.get_color(&"font_color", &"Label").is_equal_approx(WaTheme.WASHI))
	var focus: StyleBoxFlat = theme.get_stylebox(&"focus", &"Button")
	_expect("木札: フォーカスは和紙色の枠で示して余白を変えない", not focus.draw_center and focus.border_width_top == 2 and focus.get_minimum_size() == Vector2.ZERO)


func _check_dialog() -> void:
	var dialog: CommonDialog = load("res://scenes/ui/common_dialog.tscn").instantiate()
	root.add_child(dialog)
	await process_frame
	var dialogs := GameDialogs.new(dialog)

	dialogs.request_resign()
	_expect("ダイアログ: 投了するかを聞くときは「投了する」を朱の木札にする", dialog.yes_button.theme_type_variation == &"DangerButton")
	_expect("ダイアログ: 投了するかを聞くときは「投了しない」を明るい墨の木札にする", dialog.no_button.theme_type_variation == &"DialogButton")
	dialog._on_no_pressed()
	dialogs.request_promotion()
	_expect("ダイアログ: 次に成るかを聞くときは「成る」を明るい墨の木札に戻す", dialog.yes_button.theme_type_variation == &"DialogButton")
	_expect("ダイアログ: 次に成るかを聞くときは「成らない」も明るい墨の木札にする", dialog.no_button.theme_type_variation == &"DialogButton")
	dialog._on_yes_pressed()
	dialogs.request_checkmate(false)
	_expect("ダイアログ: 詰まされたときは「投了する」を朱の木札にする", dialog.yes_button.theme_type_variation == &"DangerButton")
	dialog._on_no_pressed()
	dialog.overlay.theme = WaTheme.create()
	dialog.set_min_button_height(96.0)
	var current := MatchSettings.new()
	current.ai_level = AiLevel.Level.NORMAL
	var chosen := [null]
	var ask_new_game := func() -> void: chosen[0] = await dialogs.request_new_game(current)
	ask_new_game.call()
	_expect("選択肢: ダイアログを開いた直後は選んだ語の下線を伸ばしきって描く", dialog.choice_button(0, 0).underline_ratio == 1.0 and dialog.choice_button(1, 0).underline_ratio == 1.0 and dialog.choice_button(2, 1).underline_ratio == 1.0)
	_expect("選択肢: ダイアログを開いた直後は選んでいない語の下線を描かない", dialog.choice_button(0, 1).underline_ratio == 0.0 and dialog.choice_button(1, 1).underline_ratio == 0.0 and dialog.choice_button(2, 0).underline_ratio == 0.0 and dialog.choice_button(2, 2).underline_ratio == 0.0)
	var names := func(row: int, count: int) -> Array: return range(count).map(func(i: int) -> String: return dialog.choice_button(row, i).text)
	var choice_buttons: Array[Button] = [dialog.choice_button(0, 0), dialog.choice_button(0, 1), dialog.choice_button(1, 0), dialog.choice_button(1, 1), dialog.choice_button(2, 0), dialog.choice_button(2, 1), dialog.choice_button(2, 2)]
	dialog.set_min_button_height(80.0)
	await process_frame
	_expect("選択肢: ダイアログの「はい」「いいえ」の最小の高さを変えても最小の高さを 56px に保つ", dialog.choice_button(1, 0).custom_minimum_size.y == 56.0)
	_expect("選択肢: 各段の先頭の選択肢の左端をそろえる", is_equal_approx(dialog.choice_button(0, 0).global_position.x, dialog.choice_button(1, 0).global_position.x) and is_equal_approx(dialog.choice_button(1, 0).global_position.x, dialog.choice_button(2, 0).global_position.x))
	_expect("ダイアログ: 対局をはじめるかを聞くときは「はじめる」を朱の木札にする", dialog.yes_button.theme_type_variation == &"DangerButton")
	_expect("ダイアログ: 対局をはじめるかを聞くときはボタンを「はじめる」と「はじめない」にする", dialog.message_label.text == "対局をはじめますか？" and dialog.yes_button.text == "はじめる" and dialog.no_button.text == "はじめない")
	_expect("ダイアログ: 対局をはじめるかを聞くときは 1 段目に対局の形のボタンを「AIと対局」「ふたりで対局」の順に出す", names.call(0, 2) == ["AIと対局", "ふたりで対局"] and _row_shown(dialog, 0))
	_expect("ダイアログ: 対局をはじめるかを聞くときは 2 段目に先後のボタンを「先手」「後手」の順に出す", names.call(1, 2) == ["先手", "後手"] and _row_shown(dialog, 1))
	_expect("ダイアログ: 対局をはじめるかを聞くときは 3 段目に強さのボタンを「つよい」「ふつう」「よわい」の順に出す", names.call(2, 3) == ["つよい", "ふつう", "よわい"] and _row_shown(dialog, 2))
	_expect("ダイアログ: 対局をはじめるかを聞くときは引数の対局の形・先後・強さのボタンを押した状態にする", dialog.choice_button(0, 0).button_pressed and dialog.choice_button(1, 0).button_pressed and dialog.choice_button(2, 1).button_pressed)
	var panel: Control = dialog.message_label.get_parent().get_parent()
	_expect("ダイアログ: 3 段のボタンを出しても縦長の画面の幅 720px に収まる", panel.get_combined_minimum_size().x <= 720.0)
	_expect("見出し: 1 段目から「対局」「先後」「強さ」の順に出す", [0, 1, 2].map(func(r: int) -> String: return dialog.choice_row_label(r).text) == ["対局", "先後", "強さ"])
	_expect("見出し: 文字の大きさは 20px", dialog.choice_row_label(0).get_theme_font_size(&"font_size") == 20)
	_expect("見出し: 入力を受けない", dialog.choice_row_label(0).mouse_filter == Control.MOUSE_FILTER_IGNORE)
	await process_frame
	var buttons_y := [dialog.yes_button.global_position.y, dialog.no_button.global_position.y]
	var panel_height := panel.size.y
	dialog.choice_button(0, 1).button_pressed = true
	_expect("ダイアログ: 「ふたりで対局」を押すと先後と強さの段を透明にし、入力を受けない状態にする", _row_hidden(dialog, 1) and _row_hidden(dialog, 2))
	await process_frame
	_expect("ダイアログ: 先後と強さの段を透明にしても「はじめる」「はじめない」の位置を変えない", [dialog.yes_button.global_position.y, dialog.no_button.global_position.y] == buttons_y)
	_expect("ダイアログ: 先後と強さの段を透明にしてもダイアログの高さを変えない", panel.size.y == panel_height)
	dialog.choice_button(0, 0).button_pressed = true
	_expect("ダイアログ: 「AIと対局」を押すと先後と強さの段を不透明に戻し、入力を受ける状態にする", _row_shown(dialog, 1) and _row_shown(dialog, 2))
	await process_frame
	_expect("ダイアログ: 先後と強さの段を不透明に戻してもダイアログの高さを変えない", panel.size.y == panel_height)
	dialog.choice_button(0, 1).button_pressed = true
	_expect("ダイアログ: 「ふたりで対局」を押し直すと先後と強さの段を再び透明にし、入力を受けない状態にする", _row_hidden(dialog, 1) and _row_hidden(dialog, 2))
	dialog.choice_button(0, 0).button_pressed = true
	_expect("ダイアログ: 「AIと対局」を押し直すと先後と強さの段を再び不透明に戻し、入力を受ける状態にする", _row_shown(dialog, 1) and _row_shown(dialog, 2))
	dialog.choice_button(1, 1).button_pressed = true
	dialog.choice_button(2, 2).button_pressed = true
	_expect("ダイアログ: 選択肢のボタンは段ごとに 1 つだけ押せる", not dialog.choice_button(1, 0).button_pressed and not dialog.choice_button(2, 1).button_pressed and dialog.choice_button(0, 0).button_pressed)
	dialog._on_yes_pressed()
	await process_frame
	_expect("ダイアログ: 「はじめる」を押すと選んだ対局の形・先後・強さを返す", chosen[0].opponent == MatchSettings.Opponent.AI and chosen[0].player_is_gote and chosen[0].ai_level == AiLevel.Level.WEAK)
	_expect("ダイアログ: 「はじめる」を押しても引数の設定を書き換えない", not current.player_is_gote and current.ai_level == AiLevel.Level.NORMAL)

	ask_new_game.call()
	dialog.choice_button(1, 1).button_pressed = true
	dialog.choice_button(0, 1).button_pressed = true
	dialog.choice_button(0, 1)._tween.custom_step(0.05)
	dialog.choice_button(0, 0)._tween.custom_step(0.05)
	_expect("選択肢: 「AIと対局」から「ふたりで対局」に切り替える途中は両方の下線の幅を 0 と語の幅のあいだにする", dialog.choice_button(0, 1).underline_ratio > 0.0 and dialog.choice_button(0, 1).underline_ratio < 1.0 and dialog.choice_button(0, 0).underline_ratio > 0.0 and dialog.choice_button(0, 0).underline_ratio < 1.0)
	dialog._on_yes_pressed()
	await process_frame
	_expect("ダイアログ: 「ふたりで対局」で「はじめる」を押すと先後と強さは隠した段の選択でなく引数の値を返す", chosen[0].opponent == MatchSettings.Opponent.HUMAN and not chosen[0].player_is_gote and chosen[0].ai_level == AiLevel.Level.NORMAL)

	current.opponent = MatchSettings.Opponent.HUMAN
	ask_new_game.call()
	_expect("選択肢: 下線が伸び縮みする途中でダイアログを閉じて開き直すと選んだ語の下線を伸ばしきり、ほかの語の下線を消す", dialog.choice_button(0, 1).underline_ratio == 1.0 and dialog.choice_button(0, 0).underline_ratio == 0.0)
	_expect("選択肢: 下線が伸び縮みする途中でダイアログを閉じて開き直すと伸び縮みを止める", dialog.choice_button(0, 1)._tween == null and dialog.choice_button(0, 0)._tween == null)
	await create_timer(0.3).timeout
	_expect("選択肢: 下線が伸び縮みする途中でダイアログを閉じて開き直したあとは時間がたっても下線の幅を変えない", dialog.choice_button(0, 1).underline_ratio == 1.0 and dialog.choice_button(0, 0).underline_ratio == 0.0)
	_expect("ダイアログ: 引数の対局の形が「ふたりで対局」なら「ふたりで対局」を押した状態にする", dialog.choice_button(0, 1).button_pressed)
	_expect("ダイアログ: 引数の対局の形が「ふたりで対局」なら先後と強さの段を透明にし、入力を受けない状態にする", _row_hidden(dialog, 1) and _row_hidden(dialog, 2))
	dialog._on_no_pressed()
	await process_frame
	_expect("ダイアログ: 「はじめない」を押すと null を返す", chosen[0] == null)

	current.opponent = MatchSettings.Opponent.AI
	ask_new_game.call()
	dialog._on_no_pressed()
	await process_frame
	dialogs.request_resign()
	_expect("ダイアログ: ほかのことを聞くときは選択肢のボタンを隠す", choice_buttons.all(func(b: Button) -> bool: return not b.is_visible_in_tree()))
	dialog._on_no_pressed()

	dialog.queue_free()
	await process_frame


func _row_buttons(dialog: CommonDialog, row: int) -> Array:
	return range(ROW_CHOICE_COUNTS[row]).map(func(i: int) -> Button: return dialog.choice_button(row, i))


func _row_shown(dialog: CommonDialog, row: int) -> bool:
	var buttons := _row_buttons(dialog, row)
	return buttons[0].get_parent().get_parent().modulate.a == 1.0 and buttons.all(func(b: Button) -> bool: return b.mouse_filter == Control.MOUSE_FILTER_STOP and b.is_visible_in_tree())


func _row_hidden(dialog: CommonDialog, row: int) -> bool:
	var buttons := _row_buttons(dialog, row)
	return buttons[0].get_parent().get_parent().modulate.a == 0.0 and buttons.all(func(b: Button) -> bool: return b.mouse_filter == Control.MOUSE_FILTER_IGNORE and b.is_visible_in_tree())


func _check_choice_button() -> void:
	var holder := Control.new()
	holder.theme = WaTheme.create()
	root.add_child(holder)
	var longest := ChoiceButton.new()
	longest.text = "ふたりで対局"
	holder.add_child(longest)
	var shortest := ChoiceButton.new()
	shortest.text = "先手"
	holder.add_child(shortest)
	await process_frame
	_expect("選択肢: 枠と地を描かない", shortest.get_theme_stylebox(&"normal") is StyleBoxEmpty and shortest.get_theme_stylebox(&"pressed") is StyleBoxEmpty and shortest.get_theme_stylebox(&"hover") is StyleBoxEmpty)
	_expect("選択肢: 文字の大きさは 24px", shortest.get_theme_font_size(&"font_size") == 24)
	_expect("選択肢: 選んでいない語を薄い和紙色で描く", shortest.get_theme_color(&"font_color") == Color("a59b90"))
	_expect("選択肢: 選んだ語を和紙色で描く", shortest.get_theme_color(&"font_pressed_color") == Color("fbf8f0"))
	_expect("選択肢: キーボードのフォーカスを受け取らない", shortest.focus_mode == Control.FOCUS_NONE)
	_expect("選択肢: 押せる範囲は幅と高さとも 56px 以上", shortest.size.x >= 56.0 and shortest.size.y >= 56.0)
	var font := longest.get_theme_font(&"font")
	var text_width := font.get_string_size(longest.text, HORIZONTAL_ALIGNMENT_LEFT, -1, longest.get_theme_font_size(&"font_size")).x
	var line: Rect2 = longest.underline_rect()
	_expect("選択肢: 下線を語の幅と太さ 3px で描く", is_equal_approx(line.size.x, text_width) and line.size.y == 3.0)
	_expect("選択肢: 下線を文字の下かつ押せる範囲の中に引く", line.position.y > longest.size.y / 2.0 and line.end.y <= longest.size.y and line.position.x >= 0.0 and line.end.x <= longest.size.x)
	_expect("選択肢: 下線は 0.15 秒で伸びて 0.1 秒で縮む", ChoiceButton.GROW_SEC == 0.15 and ChoiceButton.SHRINK_SEC == 0.1)
	_expect("motion_sec: 伸びきるまでと消えるまでの時間は残りの幅に比例する", ChoiceButton.motion_sec(0.0, true) == 0.15 and ChoiceButton.motion_sec(1.0, false) == 0.1 and is_equal_approx(ChoiceButton.motion_sec(0.5, true), 0.075) and is_equal_approx(ChoiceButton.motion_sec(0.5, false), 0.05))
	var group := ButtonGroup.new()
	var a := ChoiceButton.new()
	a.text = "先手"
	a.button_group = group
	holder.add_child(a)
	var b := ChoiceButton.new()
	b.text = "後手"
	b.button_group = group
	holder.add_child(b)
	await process_frame
	a.button_pressed = true
	a.snap_underline()
	b.snap_underline()
	_expect("snap_underline: 選んだ語の下線を伸ばしきり、ほかの語の下線を消す", a.underline_ratio == 1.0 and b.underline_ratio == 0.0)
	b.button_pressed = true
	_expect("選択肢: 押した直後は下線を伸ばしきらない", b.underline_ratio < 1.0)
	a._tween.custom_step(0.05)
	var shrinking := a.underline_ratio
	a.button_pressed = true
	var restarted := a.underline_ratio
	a._tween.custom_step(0.01)
	_expect("選択肢: 下線が縮む途中で押し直すと途中の幅から伸び直す", shrinking > 0.0 and shrinking < 1.0 and restarted == shrinking and a.underline_ratio > restarted)
	await create_timer(0.3).timeout
	_expect("選択肢: 押すと下線を語の幅まで伸ばす", a.underline_ratio == 1.0)
	_expect("選択肢: ほかの語を押すと下線を消す", b.underline_ratio == 0.0)
	a.underline_ratio = 0.5
	var full: Rect2 = a.underline_rect()
	var half: Rect2 = a.drawn_underline_rect()
	_expect("選択肢: 伸びる途中の下線は語の中央から左右に同じ幅で描く", is_equal_approx(half.get_center().x, full.get_center().x) and is_equal_approx(half.size.x, full.size.x * 0.5) and half.position.y == full.position.y)
	holder.queue_free()
	var bare := ChoiceButton.new()
	bare.text = "先手"
	_expect("選択肢: テーマを設定する前でも下線の位置を計算できる", bare.underline_rect().size.y == 3.0)
	bare.free()
	await process_frame


func _check_win_rate_bar() -> void:
	root.get_node("GameConfig").save_path = ""
	var main: Node2D = load("res://scenes/main/main.tscn").instantiate()
	root.add_child(main)
	await process_frame

	var bar: WinRateBar = main.win_rate_bar
	var bar_area := bar.get_node("LayoutContainer/MarginContainer/BarArea")
	_expect("勝率バー: 帯の先手側は和紙色", bar_area.get_node("SenteBar").color.is_equal_approx(WaTheme.WASHI))
	_expect("勝率バー: 帯の後手側は灰色がかった墨", bar_area.get_node("GoteBackground").color.is_equal_approx(WaTheme.GOTE_RATE))
	_expect("勝率バー: 入力を受けない墨の面を下に敷く", bar.get_node_or_null("Frame") is Panel and bar.get_node("Frame").mouse_filter == Control.MOUSE_FILTER_IGNORE)
	var outline := bar_area.get_node_or_null("BarOutline") as ReferenceRect
	_expect("勝率バー: 帯を和紙色の細い枠で囲む", outline != null and not outline.editor_only and outline.border_color.is_equal_approx(WaTheme.RULE) and outline.border_width == 1.0)
	_expect("勝率バー: 大きさは 675×48", bar.size == Vector2(675, 48))
	_expect("勝率バー: 数値の文字は和紙色", bar.sente_value_label.label_settings.font_color.is_equal_approx(WaTheme.WASHI) and bar.gote_value_label.label_settings.font_color.is_equal_approx(WaTheme.WASHI))
	_expect("勝率バー: テーマを割り当てる", bar.theme != null)

	main.queue_free()
	await process_frame


func _check_turn_card() -> void:
	var card_script: GDScript = load("res://scripts/ui/turn_card.gd")
	var theme := WaTheme.create()

	var sente = card_script.new()
	sente.is_gote = false
	sente.theme = theme
	root.add_child(sente)
	await process_frame
	_expect("手番の札: 先手の印は「先」で名前は「あなた」", sente.seal_label.text == "先" and sente.name_label.text == "あなた")
	sente.set_active(true)
	_expect("手番の札: 先手の手番では「あなたの番」を表示する", sente.status_label.visible and sente.status_label.text == "あなたの番")
	var inset := Vector2(10, 10)
	_expect("手番の札: 手番になると罫の 1px 内側に棋譜の今の手と同じハイライトを描く", sente.is_active and sente.highlight_rect() == Rect2(inset, sente.size - inset * 2.0))
	_expect("手番の札: 2 行目を出しても高さ 80px に収まる", sente.get_combined_minimum_size().y <= 80.0)
	_expect("手番の札: 2 行目を出しても縦長の画面の幅 190px に収まる", sente.get_combined_minimum_size().x <= 190.0)
	var seal: Control = sente.seal_label.get_parent()
	var line_right: float = sente.highlight_rect().position.x + 4.0
	_expect("手番の札: 朱の線と印の間を 12px 空ける", is_equal_approx(seal.get_global_rect().position.x - sente.get_global_rect().position.x - line_right, 12.0))
	sente.set_active(false)
	_expect("手番の札: 手番でなくなると 2 行目を隠してハイライトを消す", not sente.is_active and not sente.status_label.visible)

	var gote = card_script.new()
	gote.is_gote = true
	gote.theme = theme
	root.add_child(gote)
	await process_frame
	_expect("手番の札: 後手の印は「後」で名前は「AI」", gote.seal_label.text == "後" and gote.name_label.text == "AI")
	gote.set_active(true)
	_expect("手番の札: AI の手番では「考え中…」を表示する", gote.status_label.visible and gote.status_label.text == "考え中…")
	gote.set_level_name("ふつう")
	await process_frame
	_expect("手番の札: 後手は名前の右に強さの「ふつう」を表示する", gote.level_label.visible and gote.level_label.text == "ふつう")
	_expect("手番の札: 強さと 2 行目を出しても高さ 80px に収まる", gote.get_combined_minimum_size().y <= 80.0)
	_expect("手番の札: 強さと 2 行目を出しても縦長の画面の幅 190px に収まる", gote.get_combined_minimum_size().x <= 190.0)
	gote.set_active(false)
	_expect("手番の札: 手番でなくなっても強さは表示したままにする", gote.level_label.visible)
	sente.set_level_name("ふつう")
	_expect("手番の札: 先手には強さを表示しない", not sente.level_label.visible)
	gote.set_player("あなた", false)
	_expect("手番の札: 後手を AI から人間に切り替えると名前を「あなた」にする", gote.name_label.text == "あなた")
	_expect("手番の札: 後手を AI から人間に切り替えると 2 行目を「あなたの番」にする", gote.status_label.text == "あなたの番")
	_expect("手番の札: 後手を AI から人間に切り替えると強さを隠す", not gote.level_label.visible)
	sente.set_player("AI", true)
	sente.set_level_name("よわい")
	_expect("手番の札: 先手を人間から AI に切り替えると 2 行目を「考え中…」にする", sente.status_label.text == "考え中…")
	_expect("手番の札: 先手を人間から AI に切り替えると強さの「よわい」を表示する", sente.level_label.visible and sente.level_label.text == "よわい")
	sente.set_player("先手", false)
	_expect("手番の札: 先手を AI から人間に切り替えると名前を「先手」にする", sente.name_label.text == "先手")
	_expect("手番の札: 先手を AI から人間に切り替えると強さを隠す", not sente.level_label.visible)

	sente.queue_free()
	gote.queue_free()
	await process_frame
