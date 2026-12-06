class_name WoodTexture

extends RefCounted


const TOP_COLOR = Color("#ECD9B5")
const MIDDLE_COLOR = Color("#DFC59A")
const BOTTOM_COLOR = Color("#E5CFA8")
const MIDDLE_STOP = 0.55
const GRAIN_COLOR = Color("#8A5A1A")
const GRAIN_TILT_DEGREES = 2.0
const FINE_PERIOD = 30.0
const WIDE_PERIOD = 50.0


static func create_image(size: Vector2i, vertical_grain: bool) -> Image:
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGB8)
	var across := size.y if vertical_grain else size.x
	var tilt_cos := cos(deg_to_rad(GRAIN_TILT_DEGREES))
	var tilt_sin := sin(deg_to_rad(GRAIN_TILT_DEGREES))
	for y in size.y:
		for x in size.x:
			var a := float(x if vertical_grain else y)
			var b := float(y if vertical_grain else x)
			var color := _base_color(b / (across - 1))
			color = color.lerp(GRAIN_COLOR, _fine_alpha(fposmod(a * tilt_cos + b * tilt_sin, FINE_PERIOD)))
			color = color.lerp(GRAIN_COLOR, _wide_alpha(fposmod(a * tilt_cos - b * tilt_sin, WIDE_PERIOD)))
			image.set_pixel(x, y, color)
	return image


static func _base_color(t: float) -> Color:
	if t < MIDDLE_STOP:
		return TOP_COLOR.lerp(MIDDLE_COLOR, t / MIDDLE_STOP)
	return MIDDLE_COLOR.lerp(BOTTOM_COLOR, (t - MIDDLE_STOP) / (1.0 - MIDDLE_STOP))


static func _fine_alpha(m: float) -> float:
	if m >= 14.0 and m < 16.0:
		return 0x0C / 255.0
	if m >= 26.0 and m < 30.0:
		return 0x08 / 255.0
	return 0.0


static func _wide_alpha(m: float) -> float:
	if m >= 46.0 and m < 50.0:
		return 0x0A / 255.0
	return 0.0
