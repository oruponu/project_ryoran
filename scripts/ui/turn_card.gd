class_name TurnCard

extends PanelContainer


const SEAL_SIZE = Vector2(38, 38)
const SEPARATION = 14
const TEXT_SEPARATION = -4
const NAME_SEPARATION = 8
const HIGHLIGHT_INSET = 10.0


@export var is_gote: bool = false

var is_active: bool = false
var seal_label: Label
var name_label: Label
var level_label: Label
var status_label: Label

var _is_ai: bool = false


func _ready() -> void:
	theme_type_variation = &"TurnCard"

	seal_label = Label.new()
	seal_label.theme_type_variation = &"SealGoteLabel" if is_gote else &"SealSenteLabel"
	seal_label.text = "後" if is_gote else "先"
	seal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var seal := PanelContainer.new()
	seal.theme_type_variation = &"SealGote" if is_gote else &"SealSente"
	seal.custom_minimum_size = SEAL_SIZE
	seal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	seal.add_child(seal_label)

	name_label = Label.new()
	name_label.theme_type_variation = &"TurnCardName"

	level_label = Label.new()
	level_label.theme_type_variation = &"TurnCardStatus"
	level_label.size_flags_vertical = Control.SIZE_SHRINK_END
	level_label.hide()

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", NAME_SEPARATION)
	name_row.add_child(name_label)
	name_row.add_child(level_label)

	status_label = Label.new()
	status_label.theme_type_variation = &"TurnCardStatus"

	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", TEXT_SEPARATION)
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_box.add_child(name_row)
	text_box.add_child(status_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", SEPARATION)
	row.add_child(seal)
	row.add_child(text_box)
	add_child(row)

	set_player("AI" if is_gote else "あなた", is_gote)
	set_active(false)


func _draw() -> void:
	if is_active:
		draw_style_box(get_theme_stylebox(&"panel", &"HistoryRowCurrent"), highlight_rect())


func set_active(active: bool) -> void:
	is_active = active
	status_label.visible = active
	queue_redraw()


func set_player(display_name: String, is_ai: bool) -> void:
	_is_ai = is_ai
	name_label.text = display_name
	status_label.text = "考え中…" if is_ai else "あなたの番"
	if not is_ai:
		level_label.hide()


func set_level_name(text: String) -> void:
	if not _is_ai:
		return
	level_label.text = text
	level_label.show()


func highlight_rect() -> Rect2:
	return Rect2(Vector2.ONE * HIGHLIGHT_INSET, size - Vector2.ONE * HIGHLIGHT_INSET * 2.0)
