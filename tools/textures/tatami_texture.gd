class_name TatamiTexture

extends RefCounted


const BASE_COLOR = Color("b3b58a")
const DARK_LINE_COLOR = Color("2b262214")
const LIGHT_LINE_COLOR = Color("ffffff0f")
const PERIOD = 8


static func create_image(size: Vector2i) -> Image:
	var half_dark := BASE_COLOR.blend(Color(DARK_LINE_COLOR, DARK_LINE_COLOR.a / 2.0))
	var rows: Array[Color] = [
		BASE_COLOR,
		BASE_COLOR,
		half_dark,
		BASE_COLOR.blend(DARK_LINE_COLOR),
		half_dark,
		BASE_COLOR,
		BASE_COLOR.blend(LIGHT_LINE_COLOR),
		BASE_COLOR,
	]
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	for y in size.y:
		image.fill_rect(Rect2i(0, y, size.x, 1), rows[y % PERIOD])
	return image
