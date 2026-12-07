class_name Piece

extends Node2D


const SELECTED_SCALE = 1.15
const FLIP_TIME_SEC = 0.3
const FLIP_SHADE = Color(0.6, 0.6, 0.6)
const SHADOW_TEXTURE: Texture2D = preload("res://assets/images/piece_shadow.png")
const SHADOW_SCALE = Vector2(0.5, 0.5)
const SHADOW_OFFSET = Vector2(2, 4)
const HELD_SHADOW_OFFSET = Vector2(3, 7)
const SHADOW_COLOR = Color("2a180866")
const HELD_SHADOW_COLOR = Color("2a180880")
const PROMOTED_TEXT_COLOR = Color("8f1d21")
const PIECE_DATA = {
	PieceState.Type.KING: {
		"default": "玉",
		"gote": "王"
	},
	PieceState.Type.ROOK: {
		"default": "飛",
		"promoted": "龍"
	},
	PieceState.Type.BISHOP: {
		"default": "角",
		"promoted": "馬"
	},
	PieceState.Type.GOLD: {
		"default": "金"
	},
	PieceState.Type.SILVER: {
		"default": "銀",
		"promoted": "全"
	},
	PieceState.Type.KNIGHT: {
		"default": "桂",
		"promoted": "圭"
	},
	PieceState.Type.LANCE: {
		"default": "香",
		"promoted": "杏"
	},
	PieceState.Type.PAWN: {
		"default": "歩",
		"promoted": "と"
	}
}


@onready var label: Label = $Label


var state: PieceState = null
var is_held: bool = false
var follows_mouse: bool = false
var is_board_flipped: bool = false
var _base_scale := Vector2.ONE
var _shadow: Sprite2D = null


func _ready() -> void:
	_base_scale = scale
	_shadow = Sprite2D.new()
	_shadow.texture = SHADOW_TEXTURE
	_shadow.scale = SHADOW_SCALE
	add_child(_shadow)
	move_child(_shadow, 0)
	_update_shadow()


func _process(_delta: float) -> void:
	if follows_mouse:
		global_position = get_global_mouse_position()


func set_held(held: bool, follows: bool) -> void:
	is_held = held
	follows_mouse = held and follows
	z_index = 10 if held else 0
	scale = _base_scale * SELECTED_SCALE if held and not follows else _base_scale
	_update_shadow()


func play_flip() -> void:
	await start_flip().finished


func start_flip() -> Tween:
	var half_time := FLIP_TIME_SEC / 2.0
	var tween := create_tween()
	tween.tween_property(self, "scale:x", 0.0, half_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(self, "modulate", FLIP_SHADE, half_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(refresh_display)
	tween.tween_property(self, "scale:x", _base_scale.x, half_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(self, "modulate", Color.WHITE, half_time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	return tween


func refresh_display() -> void:
	if state == null or not PIECE_DATA.has(state.piece_type):
		label.text = "？"
		return

	var data: Dictionary = PIECE_DATA[state.piece_type]
	var display_text: String = data.get("default", "？")
	if state.is_promoted and data.has("promoted"):
		display_text = data["promoted"]
	elif state.is_gote and data.has("gote"):
		display_text = data["gote"]
	label.text = display_text

	if state.is_promoted:
		label.modulate = PROMOTED_TEXT_COLOR
	else:
		label.modulate = Color.BLACK

	rotation_degrees = 180 if state.is_gote != is_board_flipped else 0
	_update_shadow()


func _update_shadow() -> void:
	if _shadow == null:
		return

	var lifted := is_held and not follows_mouse
	var offset := HELD_SHADOW_OFFSET if lifted else SHADOW_OFFSET
	var current_scale := _base_scale * (SELECTED_SCALE if lifted else 1.0)
	_shadow.position = offset.rotated(-rotation) / current_scale
	_shadow.modulate = HELD_SHADOW_COLOR if lifted else SHADOW_COLOR
