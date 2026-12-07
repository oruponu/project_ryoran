extends Node


const GRID_SIZE = 70
const BOARD_COLS = 9
const BOARD_ROWS = 9
const ROW_LABELS: Array[String] = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
const COL_LABELS: Array[String] = ["９", "８", "７", "６", "５", "４", "３", "２", "１"]
const SENNICHITE_COUNT = 4
const AI_IS_GOTE = true
const MIN_AI_RESPONSE_TIME_SEC = 0.5
const PIECE_MOVE_TIME_SEC = 0.25
const HINT_CANDIDATE_COUNT = 3
const HINT_WIN_RATE_MARGIN = 0.01
const AI_SEARCH_TIME_MSEC = 1000
const ANALYSIS_TIME_MSEC = 30000
const AI_LEVEL_NAMES: Array[String] = ["つよい", "ふつう", "よわい"]
const AI_LEVEL_CANDIDATE_COUNTS: Array[int] = [1, 3, 6]
const AI_LEVEL_WIN_RATE_MARGINS: Array[float] = [0.0, 0.10, 0.30]
const AI_LEVEL_USES_BOOK: Array[bool] = [true, true, false]


var save_path := "user://game.json"


func cell_to_position(col: int, row: int) -> Vector2:
	return Vector2(
		(col * GRID_SIZE) + (GRID_SIZE / 2.0),
		(row * GRID_SIZE) + (GRID_SIZE / 2.0)
	)


func position_to_cell(local_pos: Vector2) -> Vector2i:
	return Vector2i(
		floori(local_pos.x / GRID_SIZE),
		floori(local_pos.y / GRID_SIZE)
	)
