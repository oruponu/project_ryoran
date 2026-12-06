extends SceneTree


var _failed := false


func _initialize() -> void:
	_save(WoodTexture.create_image(Vector2i(675, 675), true), "wood_board")
	_save(WoodTexture.create_image(Vector2i(90, 490), false), "wood_stand")
	_save(WoodTexture.create_image(Vector2i(630, 70), true), "wood_stand_wide")
	var piece: Texture2D = load("res://assets/images/piece.png")
	_save(ShadowTexture.create_image(piece.get_image(), 24, 6, 3), "piece_shadow")
	_save(TatamiTexture.create_image(Vector2i(256, 256)), "tatami")
	quit(1 if _failed else 0)


func _save(image: Image, name: String) -> void:
	var path := "res://assets/images/%s.png" % name
	var error := image.save_png(path)
	print("%s: %s" % [path, error_string(error)])
	if error != OK:
		_failed = true
