class_name CommonDialog

extends CanvasLayer


signal decided(result: bool)
signal choice_selected(row: int, index: int)


const CHOICE_SEPARATION = 16
const CHOICE_GAP = 12
const ROW_LABEL_WIDTH = 64
const ROW_LABEL_GAP = 16


@onready var overlay: ColorRect = $Overlay
@onready var message_label: Label = $Overlay/PanelContainer/VBoxContainer/MessageLabel
@onready var yes_button: Button = $Overlay/PanelContainer/VBoxContainer/HBoxContainer/YesButton
@onready var no_button: Button = $Overlay/PanelContainer/VBoxContainer/HBoxContainer/NoButton

var _choice_box: VBoxContainer
var _choice_rows: Array[HBoxContainer] = []
var _choice_labels: Array[Label] = []
var _choice_lists: Array[HBoxContainer] = []
var _choice_buttons: Array[Array] = []
var _choice_groups: Array[ButtonGroup] = []
var _is_setting_choices: bool = false


func _ready() -> void:
	yes_button.pressed.connect(_on_yes_pressed)
	no_button.pressed.connect(_on_no_pressed)

	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", CHOICE_SEPARATION)
	_choice_box.hide()
	var box := message_label.get_parent()
	box.add_child(_choice_box)
	box.move_child(_choice_box, message_label.get_index() + 1)
	hide()


func ask_user(message: String, yes_text: String = "はい", no_text: String = "いいえ", is_destructive: bool = false) -> bool:
	_choice_box.hide()
	return await _ask(message, yes_text, no_text, is_destructive)


func ask_user_with_choices(message: String, row_labels: Array[String], rows: Array, selected: Array[int], yes_text: String, no_text: String, is_destructive: bool = false) -> Array[int]:
	_choice_box.show()
	_set_choices(row_labels, rows, selected)
	var result: bool = await _ask(message, yes_text, no_text, is_destructive)
	_choice_box.hide()
	var chosen: Array[int] = []
	if not result:
		return chosen
	for row in rows.size():
		chosen.append(_choice_buttons[row].find(_choice_groups[row].get_pressed_button()))
	return chosen


func choice_button(row: int, index: int) -> Button:
	return _choice_buttons[row][index]


func choice_row_label(row: int) -> Label:
	return _choice_labels[row]


func set_choice_row_visible(row: int, visible: bool) -> void:
	_choice_rows[row].modulate.a = 1.0 if visible else 0.0
	for button: Button in _choice_buttons[row]:
		button.mouse_filter = Control.MOUSE_FILTER_STOP if visible else Control.MOUSE_FILTER_IGNORE


func set_min_button_height(height: float) -> void:
	yes_button.custom_minimum_size.y = height
	no_button.custom_minimum_size.y = height


func _ask(message: String, yes_text: String, no_text: String, is_destructive: bool) -> bool:
	message_label.text = message
	yes_button.text = yes_text
	yes_button.theme_type_variation = &"DangerButton" if is_destructive else &"DialogButton"
	no_button.text = no_text
	no_button.theme_type_variation = &"DialogButton"

	if no_text == "":
		no_button.hide()
	else:
		no_button.show()

	show()
	var result: bool = await decided
	return result


func _set_choices(row_labels: Array[String], rows: Array, selected: Array[int]) -> void:
	_is_setting_choices = true
	for row in rows.size():
		var choices: Array = rows[row]
		_ensure_choice_row(row, choices.size())
		_choice_rows[row].show()
		_choice_labels[row].text = row_labels[row]
		set_choice_row_visible(row, true)
		var buttons: Array = _choice_buttons[row]
		for i in buttons.size():
			buttons[i].visible = i < choices.size()
			if i < choices.size():
				buttons[i].text = choices[i]
		buttons[clampi(selected[row], 0, choices.size() - 1)].button_pressed = true
		for button: ChoiceButton in buttons:
			button.snap_underline()
	for row in range(rows.size(), _choice_rows.size()):
		_choice_rows[row].hide()
	_is_setting_choices = false
	for row in rows.size():
		choice_selected.emit(row, _choice_buttons[row].find(_choice_groups[row].get_pressed_button()))


func _ensure_choice_row(row: int, count: int) -> void:
	while _choice_rows.size() <= row:
		var row_box := HBoxContainer.new()
		row_box.add_theme_constant_override("separation", ROW_LABEL_GAP)
		_choice_box.add_child(row_box)
		_choice_rows.append(row_box)
		var label := Label.new()
		label.theme_type_variation = &"ChoiceRowLabel"
		label.custom_minimum_size.x = ROW_LABEL_WIDTH
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row_box.add_child(label)
		_choice_labels.append(label)
		var list := HBoxContainer.new()
		list.add_theme_constant_override("separation", CHOICE_GAP)
		row_box.add_child(list)
		_choice_lists.append(list)
		_choice_buttons.append([])
		_choice_groups.append(ButtonGroup.new())
	var buttons: Array = _choice_buttons[row]
	while buttons.size() < count:
		var button := ChoiceButton.new()
		button.button_group = _choice_groups[row]
		button.toggled.connect(_on_choice_toggled.bind(row, buttons.size()))
		_choice_lists[row].add_child(button)
		buttons.append(button)


func _on_choice_toggled(pressed: bool, row: int, index: int) -> void:
	if pressed and not _is_setting_choices:
		choice_selected.emit(row, index)


func _on_yes_pressed() -> void:
	hide()
	decided.emit(true)


func _on_no_pressed() -> void:
	hide()
	decided.emit(false)
