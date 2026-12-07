class_name GameSave

extends RefCounted


const VERSION = 1


static func write(path: String, history: Array[MoveRecord], ending: Dictionary, settings: MatchSettings) -> void:
	if path.is_empty():
		return

	var moves: Array[Dictionary] = []
	for record in history:
		moves.append(_encode_move(record))

	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("GameSave.write: 保存できません (%s)" % error_string(FileAccess.get_open_error()))
		return
	var data := {"version": VERSION, "moves": moves, "ending": ending}
	data.merge(settings.to_saved())
	file.store_string(JSON.stringify(data))


static func read(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}

	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	var data: Variant = json.data
	if not data is Dictionary:
		return {}
	if data.get("version") != VERSION or not data.get("moves") is Array or not data.get("ending") is Dictionary:
		return {}
	return data


static func _encode_move(record: MoveRecord) -> Dictionary:
	return {
		"from_col": record.from_col,
		"from_row": record.from_row,
		"to_col": record.to_col,
		"to_row": record.to_row,
		"is_drop": record.is_drop(),
		"piece_type": record.state.piece_type,
		"is_promotion": record.is_promotion,
	}
