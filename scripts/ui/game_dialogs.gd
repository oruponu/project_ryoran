class_name GameDialogs

extends RefCounted


const OPPONENT_NAMES: Array[String] = ["AIと対局", "ふたりで対局"]
const SIDE_NAMES: Array[String] = ["先手", "後手"]
const ROW_LABELS: Array[String] = ["対局", "先後", "強さ"]


var _common_dialog: CommonDialog


func _init(common_dialog: CommonDialog) -> void:
	_common_dialog = common_dialog


func request_new_game(current: MatchSettings) -> MatchSettings:
	var rows := [OPPONENT_NAMES, SIDE_NAMES, GameConfig.AI_LEVEL_NAMES]
	var selected: Array[int] = [current.opponent, 1 if current.player_is_gote else 0, current.ai_level]
	_common_dialog.choice_selected.connect(_on_new_game_choice_selected)
	var chosen: Array[int] = await _common_dialog.ask_user_with_choices("対局をはじめますか？", ROW_LABELS, rows, selected, "はじめる", "はじめない", true)
	_common_dialog.choice_selected.disconnect(_on_new_game_choice_selected)
	if chosen.is_empty():
		return null

	var settings := MatchSettings.new()
	settings.opponent = chosen[0] as MatchSettings.Opponent
	if settings.opponent == MatchSettings.Opponent.HUMAN:
		settings.player_is_gote = current.player_is_gote
		settings.ai_level = current.ai_level
	else:
		settings.player_is_gote = chosen[1] == 1
		settings.ai_level = chosen[2] as AiLevel.Level
	return settings


func _on_new_game_choice_selected(row: int, index: int) -> void:
	if row != 0:
		return
	var is_ai := index == MatchSettings.Opponent.AI
	_common_dialog.set_choice_row_visible(1, is_ai)
	_common_dialog.set_choice_row_visible(2, is_ai)


func request_resign() -> bool:
	return await _common_dialog.ask_user("投了しますか？", "投了する", "投了しない", true)


func request_checkmate(is_gote_mated: bool) -> bool:
	var mated_text := "後手" if is_gote_mated else "先手"
	var message := "%sの玉が詰まされました。\n投了しますか？" % mated_text
	return await _common_dialog.ask_user(message, "投了する", "待った", true)


func request_promotion() -> bool:
	return await _common_dialog.ask_user("成りますか？", "成る", "成らない")


func show_result(move_count: int, ending: GameEnding.Type, is_sente_win: bool) -> void:
	var winner_text := "先手" if is_sente_win else "後手"
	var message: String
	match ending:
		GameEnding.Type.RESIGNATION:
			message = "まで、%d手で%sの勝ち。" % [move_count, winner_text]
		GameEnding.Type.SENNICHITE:
			message = "まで、%d手で千日手。引き分け。" % move_count
		GameEnding.Type.PERPETUAL_CHECK:
			message = "まで、%d手で連続王手の千日手。%sの反則勝ち。" % [move_count, winner_text]
	await _common_dialog.ask_user(message, "OK", "")
