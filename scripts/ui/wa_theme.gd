class_name WaTheme

extends RefCounted


const SUMI = Color("2b2622")
const SUMI_EDGE = Color("14110f")
const WASHI = Color("fbf8f0")
const SUB_TEXT = Color("c9c0b4")
const DISABLED_TEXT = Color("8a8178")
const CHOICE_TEXT = Color("a59b90")
const SHU = Color("b8322a")
const SHU_EDGE = Color("7a1f19")
const RULE = Color("fbf8f055")
const GOTE_RATE = Color("5c534a")

const FRAME_SIZE = 24
const FRAME_RULE_INSET = 7
const FRAME_RULE_WIDTH = 2
const FRAME_RULE_ALPHA = 0.25
const FRAME_CORNER_RADIUS = 3.0
const FRAME_TEXTURE_MARGIN = 10.0
const TURN_CARD_MARGIN_LEFT = 26.0

const BUTTON_WIDTH = 24
const BUTTON_HEIGHT = 48
const BUTTON_FACE_ROWS = 36
const BUTTON_EDGE_ROWS = 6
const BUTTON_SHADOW_ROWS = 6
const BUTTON_PRESS_DEPTH = 6
const BUTTON_CORNER_RADIUS = 6.0
const BUTTON_SHADOW_ALPHA = 0.4
const BUTTON_SHADOW_INSET = 3
const DISABLED_ALPHA = 0.6


static func create() -> Theme:
	var theme := Theme.new()
	_add_buttons(theme)
	_add_choice_button(theme)
	_add_panels(theme)
	_add_labels(theme)
	_add_scroll_bar(theme)
	return theme


static func frame_image(face: Color) -> Image:
	var image := Image.create_empty(FRAME_SIZE, FRAME_SIZE, false, Image.FORMAT_RGBA8)
	var rule := face.blend(Color(WASHI, FRAME_RULE_ALPHA))
	var near := FRAME_RULE_INSET
	var far := FRAME_SIZE - 1 - FRAME_RULE_INSET
	for y in FRAME_SIZE:
		for x in FRAME_SIZE:
			if not _inside_round_rect(x, y, 0, 0, FRAME_SIZE, FRAME_SIZE, FRAME_CORNER_RADIUS):
				image.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var color := face
			var in_box := x >= near and x <= far and y >= near and y <= far
			var on_rule := in_box and (
				x < near + FRAME_RULE_WIDTH or x > far - FRAME_RULE_WIDTH
				or y < near + FRAME_RULE_WIDTH or y > far - FRAME_RULE_WIDTH
			)
			if on_rule:
				color = rule
			image.set_pixel(x, y, color)
	return image


static func button_image(top: Color, bottom: Color, edge: Color, highlight: Color, pressed: bool) -> Image:
	var image := Image.create_empty(BUTTON_WIDTH, BUTTON_HEIGHT, false, Image.FORMAT_RGBA8)
	var shape_top := BUTTON_PRESS_DEPTH if pressed else 0
	var shape_bottom := BUTTON_FACE_ROWS + BUTTON_EDGE_ROWS
	var face_span := float(BUTTON_FACE_ROWS - 1)
	for y in BUTTON_HEIGHT:
		for x in BUTTON_WIDTH:
			var color := Color(0, 0, 0, 0)
			if y >= shape_top and y < shape_bottom:
				if _inside_round_rect(x, y, 0, shape_top, BUTTON_WIDTH, shape_bottom, BUTTON_CORNER_RADIUS):
					var face_row := y - shape_top
					if pressed or face_row < BUTTON_FACE_ROWS:
						color = top.lerp(bottom, face_row / face_span)
						if face_row == 0:
							color = color.blend(highlight)
					else:
						color = edge
			elif not pressed and x >= BUTTON_SHADOW_INSET and x < BUTTON_WIDTH - BUTTON_SHADOW_INSET:
				var shadow_row := y - shape_bottom
				color = Color(SUMI, BUTTON_SHADOW_ALPHA * (1.0 - float(shadow_row) / BUTTON_SHADOW_ROWS))
			image.set_pixel(x, y, color)
	return image


static func _inside_round_rect(x: int, y: int, left: int, top: int, right: int, bottom: int, radius: float) -> bool:
	var px := x + 0.5
	var py := y + 0.5
	var cx := clampf(px, left + radius, right - radius)
	var cy := clampf(py, top + radius, bottom - radius)
	return Vector2(px, py).distance_to(Vector2(cx, cy)) <= radius


static func _button_box(top: Color, bottom: Color, edge: Color, highlight: Color, pressed: bool) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(button_image(top, bottom, edge, highlight, pressed))
	box.texture_margin_left = 8.0
	box.texture_margin_right = 8.0
	box.texture_margin_top = 8.0
	box.texture_margin_bottom = 20.0
	box.expand_margin_bottom = BUTTON_SHADOW_ROWS
	box.content_margin_left = 16.0
	box.content_margin_right = 16.0
	box.content_margin_top = 8.0 + (BUTTON_PRESS_DEPTH if pressed else 0)
	box.content_margin_bottom = 14.0 - (BUTTON_PRESS_DEPTH if pressed else 0)
	return box


static func _set_button_styles(theme: Theme, type: StringName, colors: Dictionary) -> void:
	var top: Color = colors.top
	var bottom: Color = colors.bottom
	var edge: Color = colors.edge
	var highlight: Color = colors.highlight
	theme.set_stylebox(&"normal", type, _button_box(top, bottom, edge, highlight, false))
	theme.set_stylebox(&"hover", type, _button_box(colors.hover_top, colors.hover_bottom, edge, highlight, false))
	theme.set_stylebox(&"pressed", type, _button_box(top, bottom, edge, highlight, true))
	theme.set_stylebox(&"hover_pressed", type, _button_box(top, bottom, edge, highlight, true))
	theme.set_stylebox(&"disabled", type, _button_box(
		Color(top, DISABLED_ALPHA), Color(bottom, DISABLED_ALPHA), Color(edge, DISABLED_ALPHA), highlight, false))


static func _add_buttons(theme: Theme) -> void:
	_set_button_styles(theme, &"Button", {
		"top": Color("403832"),
		"bottom": SUMI,
		"edge": SUMI_EDGE,
		"highlight": Color("fbf8f033"),
		"hover_top": Color("4a413a"),
		"hover_bottom": Color("3a332e"),
	})
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_border_width_all(2)
	focus.border_color = Color("fbf8f0aa")
	focus.set_corner_radius_all(6)
	focus.set_content_margin_all(0.0)
	theme.set_stylebox(&"focus", &"Button", focus)
	for color_name: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_hover_pressed_color", &"font_focus_color"]:
		theme.set_color(color_name, &"Button", WASHI)
	theme.set_color(&"font_disabled_color", &"Button", DISABLED_TEXT)

	theme.set_type_variation(&"DangerButton", &"Button")
	_set_button_styles(theme, &"DangerButton", {
		"top": Color("c8463d"),
		"bottom": SHU,
		"edge": SHU_EDGE,
		"highlight": Color("fbf8f044"),
		"hover_top": Color("d0524a"),
		"hover_bottom": Color("c23c33"),
	})

	theme.set_type_variation(&"DialogButton", &"Button")
	_set_button_styles(theme, &"DialogButton", {
		"top": Color("5e544b"),
		"bottom": Color("463e37"),
		"edge": SUMI_EDGE,
		"highlight": Color("fbf8f033"),
		"hover_top": Color("6a5f55"),
		"hover_bottom": Color("524840"),
	})


static func _add_choice_button(theme: Theme) -> void:
	theme.set_type_variation(&"ChoiceButton", &"Button")
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled", &"focus"]:
		var box := StyleBoxEmpty.new()
		box.content_margin_left = 12.0
		box.content_margin_right = 12.0
		theme.set_stylebox(state, &"ChoiceButton", box)
	theme.set_font_size(&"font_size", &"ChoiceButton", 24)
	theme.set_color(&"font_color", &"ChoiceButton", CHOICE_TEXT)
	theme.set_color(&"font_hover_color", &"ChoiceButton", SUB_TEXT)
	theme.set_color(&"font_pressed_color", &"ChoiceButton", WASHI)
	theme.set_color(&"font_hover_pressed_color", &"ChoiceButton", WASHI)


static func _frame_box(face: Color) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = ImageTexture.create_from_image(frame_image(face))
	box.texture_margin_left = FRAME_TEXTURE_MARGIN
	box.texture_margin_right = FRAME_TEXTURE_MARGIN
	box.texture_margin_top = FRAME_TEXTURE_MARGIN
	box.texture_margin_bottom = FRAME_TEXTURE_MARGIN
	return box


static func _set_card_margins(box: StyleBox) -> void:
	box.content_margin_left = 21.0
	box.content_margin_right = 18.0
	box.content_margin_top = 8.0
	box.content_margin_bottom = 8.0


static func _seal_box(face: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = face
	box.set_corner_radius_all(4)
	if border.a > 0.0:
		box.set_border_width_all(2)
		box.border_color = border
	box.set_content_margin_all(0.0)
	return box


static func _history_row_box(current: bool) -> StyleBox:
	var box: StyleBox = StyleBoxEmpty.new()
	if current:
		var flat := StyleBoxFlat.new()
		flat.bg_color = Color("b8322a33")
		flat.border_width_left = 4
		flat.border_color = SHU
		box = flat
	box.content_margin_left = 12.0
	box.content_margin_right = 8.0
	box.content_margin_top = 4.0
	box.content_margin_bottom = 4.0
	return box


static func _add_panels(theme: Theme) -> void:
	var panel := _frame_box(SUMI)
	_set_card_margins(panel)
	theme.set_stylebox(&"panel", &"PanelContainer", panel)

	theme.set_type_variation(&"TurnCard", &"PanelContainer")
	var turn_card := _frame_box(SUMI)
	_set_card_margins(turn_card)
	turn_card.content_margin_left = TURN_CARD_MARGIN_LEFT
	theme.set_stylebox(&"panel", &"TurnCard", turn_card)

	theme.set_type_variation(&"DialogPanel", &"PanelContainer")
	var dialog := _frame_box(SUMI)
	dialog.set_content_margin_all(64.0)
	theme.set_stylebox(&"panel", &"DialogPanel", dialog)

	theme.set_stylebox(&"panel", &"Panel", _frame_box(SUMI))

	theme.set_type_variation(&"SealSente", &"PanelContainer")
	theme.set_stylebox(&"panel", &"SealSente", _seal_box(WASHI, Color(0, 0, 0, 0)))
	theme.set_type_variation(&"SealGote", &"PanelContainer")
	theme.set_stylebox(&"panel", &"SealGote", _seal_box(SUMI, Color("fbf8f0aa")))

	theme.set_type_variation(&"HistoryRow", &"PanelContainer")
	theme.set_stylebox(&"panel", &"HistoryRow", _history_row_box(false))
	theme.set_type_variation(&"HistoryRowCurrent", &"PanelContainer")
	theme.set_stylebox(&"panel", &"HistoryRowCurrent", _history_row_box(true))


static func _add_label_variation(theme: Theme, type: StringName, font_size: int, color: Color) -> void:
	theme.set_type_variation(type, &"Label")
	if font_size > 0:
		theme.set_font_size(&"font_size", type, font_size)
	theme.set_color(&"font_color", type, color)


static func _add_labels(theme: Theme) -> void:
	theme.set_color(&"font_color", &"Label", WASHI)
	_add_label_variation(theme, &"SubLabel", 0, SUB_TEXT)
	_add_label_variation(theme, &"TurnCardName", 26, WASHI)
	_add_label_variation(theme, &"TurnCardStatus", 18, SUB_TEXT)
	_add_label_variation(theme, &"SealSenteLabel", 21, SUMI)
	_add_label_variation(theme, &"SealGoteLabel", 21, WASHI)
	_add_label_variation(theme, &"LastMoveLabel", 24, WASHI)
	_add_label_variation(theme, &"ChoiceRowLabel", 20, SUB_TEXT)


static func _add_scroll_bar(theme: Theme) -> void:
	var scroll := StyleBoxFlat.new()
	scroll.bg_color = Color("fbf8f014")
	scroll.content_margin_left = 3.0
	scroll.content_margin_right = 3.0
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll)
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = RULE
	grabber.set_corner_radius_all(3)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	for state: StringName in [&"grabber_highlight", &"grabber_pressed"]:
		var active := StyleBoxFlat.new()
		active.bg_color = Color("fbf8f088")
		active.set_corner_radius_all(3)
		theme.set_stylebox(state, &"VScrollBar", active)
