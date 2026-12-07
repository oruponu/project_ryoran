class_name AiLevel

extends RefCounted


enum Level { STRONG, NORMAL, WEAK }


static func from_saved(value: Variant) -> Level:
	if not (value is int or value is float):
		return Level.STRONG
	if value != floorf(value) or value < Level.STRONG or value > Level.WEAK:
		return Level.STRONG
	return int(value) as Level


static func choose_move(moves: Array, margin: float, rng: RandomNumberGenerator) -> Dictionary:
	if moves.is_empty():
		return {}
	var best_win_rate: float = moves[0].win_rate
	var candidates := moves.filter(func(move: Dictionary) -> bool: return best_win_rate - move.win_rate <= margin)
	return candidates[rng.randi_range(0, candidates.size() - 1)]
