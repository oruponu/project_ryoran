class_name Background

extends CanvasLayer


const TATAMI_TEXTURE: Texture2D = preload("res://assets/images/tatami.png")
const LIGHT_OFFSETS: Array[float] = [0.0, 0.55, 0.5501, 1.0]
const LIGHT_COLORS: Array[Color] = [Color("fff6dc1f"), Color("fff6dc00"), Color("2b262200"), Color("2b262224")]
const LIGHT_TEXTURE_SIZE = 512
const LIGHT_RADIUS = sqrt(0.5)


var _tatami: TextureRect
var _light: TextureRect


func _init() -> void:
	layer = -1

	_tatami = TextureRect.new()
	_tatami.texture = TATAMI_TEXTURE
	_tatami.stretch_mode = TextureRect.STRETCH_TILE
	_tatami.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	_tatami.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_tatami.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_tatami)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(LIGHT_OFFSETS)
	gradient.colors = PackedColorArray(LIGHT_COLORS)
	var light_texture := GradientTexture2D.new()
	light_texture.gradient = gradient
	light_texture.fill = GradientTexture2D.FILL_RADIAL
	light_texture.width = LIGHT_TEXTURE_SIZE
	light_texture.height = LIGHT_TEXTURE_SIZE

	_light = TextureRect.new()
	_light.texture = light_texture
	_light.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_light.stretch_mode = TextureRect.STRETCH_SCALE
	_light.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_light)


func fit(visible_size: Vector2, light_center: Vector2) -> void:
	for rect: TextureRect in [_tatami, _light]:
		rect.position = Vector2.ZERO
		rect.size = visible_size

	var light_texture: GradientTexture2D = _light.texture
	light_texture.fill_from = light_center / visible_size
	light_texture.fill_to = light_texture.fill_from + Vector2(LIGHT_RADIUS, 0)
