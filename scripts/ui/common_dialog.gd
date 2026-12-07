class_name CommonDialog

extends CanvasLayer


signal decided(result: bool)


const CHOICE_BUTTON_WIDTH = 150
const CHOICE_SEPARATION = 16
const BUTTON_FONT_SIZE = 32


@onready var overlay: ColorRect = $Overlay
@onready var message_label: Label = $Overlay/PanelContainer/VBoxContainer/MessageLabel
@onready var yes_button: Button = $Overlay/PanelContainer/VBoxContainer/HBoxContainer/YesButton
@onready var no_button: Button = $Overlay/PanelContainer/VBoxContainer/HBoxContainer/NoButton

var choice_buttons: Array[Button] = []

var _choice_row: HBoxContainer
var _choice_group := ButtonGroup.new()
var _min_button_height: float = 0.0


func _ready() -> void:
	yes_button.pressed.connect(_on_yes_pressed)
	no_button.pressed.connect(_on_no_pressed)

	_choice_row = HBoxContainer.new()
	_choice_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_row.add_theme_constant_override("separation", CHOICE_SEPARATION)
	_choice_row.hide()
	var box := message_label.get_parent()
	box.add_child(_choice_row)
	box.move_child(_choice_row, message_label.get_index() + 1)
	hide()


func ask_user(message: String, yes_text: String = "はい", no_text: String = "いいえ", is_destructive: bool = false) -> bool:
	_choice_row.hide()
	return await _ask(message, yes_text, no_text, is_destructive)


func ask_user_with_choices(message: String, choices: Array[String], selected: int, yes_text: String, no_text: String, is_destructive: bool = false) -> int:
	_set_choices(choices, selected)
	_choice_row.show()
	var result: bool = await _ask(message, yes_text, no_text, is_destructive)
	_choice_row.hide()
	if not result:
		return -1
	return choice_buttons.find(_choice_group.get_pressed_button())


func set_min_button_height(height: float) -> void:
	_min_button_height = height
	yes_button.custom_minimum_size.y = height
	no_button.custom_minimum_size.y = height
	for button in choice_buttons:
		button.custom_minimum_size.y = height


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


func _set_choices(choices: Array[String], selected: int) -> void:
	while choice_buttons.size() < choices.size():
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _choice_group
		button.theme_type_variation = &"DialogButton"
		button.add_theme_font_size_override("font_size", BUTTON_FONT_SIZE)
		button.custom_minimum_size = Vector2(CHOICE_BUTTON_WIDTH, _min_button_height)
		_choice_row.add_child(button)
		choice_buttons.append(button)
	for i in choices.size():
		choice_buttons[i].text = choices[i]
	choice_buttons[clampi(selected, 0, choices.size() - 1)].button_pressed = true


func _on_yes_pressed() -> void:
	hide()
	decided.emit(true)


func _on_no_pressed() -> void:
	hide()
	decided.emit(false)
