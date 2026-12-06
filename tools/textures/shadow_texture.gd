class_name ShadowTexture

extends RefCounted


static func create_image(source: Image, padding: int, radius: int, passes: int) -> Image:
	var width := source.get_width() + padding * 2
	var height := source.get_height() + padding * 2
	var alpha := PackedFloat32Array()
	alpha.resize(width * height)
	for y in source.get_height():
		for x in source.get_width():
			alpha[(y + padding) * width + x + padding] = source.get_pixel(x, y).a

	for i in passes:
		alpha = _blur(alpha, width, height, radius, true)
		alpha = _blur(alpha, width, height, radius, false)

	var image := Image.create(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			image.set_pixel(x, y, Color(1, 1, 1, alpha[y * width + x]))
	return image


static func _blur(values: PackedFloat32Array, width: int, height: int, radius: int, horizontal: bool) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	result.resize(values.size())
	var span := radius * 2 + 1
	var lines := height if horizontal else width
	var length := width if horizontal else height
	for line in lines:
		for i in length:
			var total := 0.0
			for k in range(i - radius, i + radius + 1):
				if k < 0 or k >= length:
					continue
				total += values[line * width + k] if horizontal else values[k * width + line]
			var index := line * width + i if horizontal else i * width + line
			result[index] = total / span
	return result
