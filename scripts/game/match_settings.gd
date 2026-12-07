class_name MatchSettings

extends RefCounted


enum Opponent { AI, HUMAN }


var opponent: Opponent = Opponent.AI
var player_is_gote: bool = false
var ai_level: AiLevel.Level = AiLevel.Level.STRONG


static func from_saved(saved: Dictionary) -> MatchSettings:
	var settings := MatchSettings.new()
	settings.opponent = _opponent_from_saved(saved.get("opponent"))
	var side: Variant = saved.get("player_is_gote")
	settings.player_is_gote = side is bool and side
	settings.ai_level = AiLevel.from_saved(saved.get("level"))
	return settings


static func _opponent_from_saved(value: Variant) -> Opponent:
	if not (value is int or value is float):
		return Opponent.AI
	if value != floorf(value) or value < Opponent.AI or value > Opponent.HUMAN:
		return Opponent.AI
	return int(value) as Opponent


func to_saved() -> Dictionary:
	return {"opponent": opponent, "player_is_gote": player_is_gote, "level": ai_level}


func is_ai_side(is_gote: bool) -> bool:
	return opponent == Opponent.AI and is_gote != player_is_gote


func is_board_flipped() -> bool:
	return opponent == Opponent.AI and player_is_gote
