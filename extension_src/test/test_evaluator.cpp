#include "evaluator.hpp"
#include "move_generator.hpp"
#include "test_support.hpp"
#include <format>
#include <optional>
#include <vector>

namespace {

const char *START_SFEN = "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1";
const char *EDGE_KINGS_SFEN = "kg6+R/p8/9/9/4+B4/9/9/7P1/+r6GK w S2Pn 1";

struct ScoreCase {
	const char *name;
	const char *sfen;
	int move_count;
	int spatial_score;
	int score;
};

const ScoreCase SCORE_CASES[] = {
	{ "start", START_SFEN, 0, 0, 0 },
	{ "kif2-30", nullptr, 30, -525, -66 },
	{ "kif2-59", nullptr, 59, 491, 3075 },
	{ "kif2-60", nullptr, 60, 567, 3151 },
	{ "kif2-69", nullptr, 69, 916, 6866 },
	{ "edge-kings", EDGE_KINGS_SFEN, 0, 858, 1978 },
	{ "pawn-boundary-sente", "4k4/7P1/9/9/9/9/9/9/4K4 b - 1", 0, 21, 102 },
	{ "pawn-boundary-gote", "4k2p1/9/9/9/9/9/9/9/4K4 b - 1", 0, -34, -115 },
	{ "pawn-last-rank-sente", "k3P4/9/9/9/9/9/9/9/4K4 b - 1", 0, -7, 74 },
	{ "pawn-last-rank-gote", "4k4/9/9/9/9/9/9/9/K3p4 b - 1", 0, -48, -129 },
	{ "tokin-sente", "4k4/9/2+P6/9/9/9/9/9/4K4 b - 1", 0, 375, 861 },
	{ "tokin-gote", "4k4/9/9/9/9/9/6+p2/9/4K4 b - 1", 0, -375, -861 },
};

std::optional<BoardState> make_board(const ScoreCase &score_case) {
	if (score_case.sfen != nullptr) {
		return BoardState::from_sfen(score_case.sfen);
	}
	BoardState board(Turn::SENTE);
	setup_initial_position(board);
	if (!replay(board, score_case.move_count, KIFU2)) {
		return std::nullopt;
	}
	return board;
}

struct MoveKinds {
	int captures = 0;
	int promoted_captures = 0;
	int promotions = 0;
	int promoted_moves = 0;
	int drops = 0;
	int king_moves = 0;
	int gote_moves = 0;
	int boundary_changes = 0;
	int checked = 0;
};

void count_kinds(const BoardState &child, const Shogi::UndoInfo &undo, const Evaluator::SpatialState &parent,
		const Evaluator::SpatialState &state, MoveKinds &kinds) {
	const Move &move = undo.move;
	++kinds.checked;
	if (undo.captured_type != PieceType::EMPTY) {
		++kinds.captures;
		if (undo.captured_promoted) {
			++kinds.promoted_captures;
		}
	}
	if (move.is_promotion) {
		++kinds.promotions;
	}
	if (!move.is_drop && !move.is_promotion && child.get_cell({ move.to_col, move.to_row }).is_promoted) {
		++kinds.promoted_moves;
	}
	if (move.is_drop) {
		++kinds.drops;
	}
	if (move.piece_type == PieceType::KING) {
		++kinds.king_moves;
	}
	if (child.get_turn_to_move() == Turn::SENTE) {
		++kinds.gote_moves;
	}
	Bitboard changed;
	for (int turn_index = 0; turn_index < 2; ++turn_index) {
		changed |= parent.attacks_any[turn_index] ^ state.attacks_any[turn_index];
		changed |= parent.attacks_multi[turn_index] ^ state.attacks_multi[turn_index];
	}
	if (changed.lower() != 0 && changed.upper() != 0) {
		++kinds.boundary_changes;
	}
}

bool incremental_matches(BoardState &board, const Evaluator::SpatialState &parent, const Move &move, MoveKinds &kinds,
		Evaluator::SpatialState &child) {
	const Shogi::UndoInfo undo = board.apply_move(move);
	const int incremental = Evaluator::update_spatial_score(board, undo, parent, child);
	Evaluator::SpatialState full;
	const int expected = Evaluator::calculate_spatial_score(board, full);
	count_kinds(board, undo, parent, child, kinds);
	board.undo_move(undo);
	return incremental == expected && child == full;
}

bool incremental_matches_from(BoardState &board, MoveKinds &kinds) {
	constexpr int GRANDCHILD_MOVE_LIMIT = 4;

	Evaluator::SpatialState parent;
	static_cast<void>(Evaluator::calculate_spatial_score(board, parent));
	Shogi::MoveList move_list;
	MoveGenerator::get_legal_moves(board, move_list);
	bool all_match = true;
	for (const Move &move : move_list) {
		Evaluator::SpatialState child;
		all_match = incremental_matches(board, parent, move, kinds, child) && all_match;

		const Shogi::UndoInfo undo = board.apply_move(move);
		Shogi::MoveList child_moves;
		MoveGenerator::get_legal_moves(board, child_moves);
		for (int index = 0; index < child_moves.size() && index < GRANDCHILD_MOVE_LIMIT; ++index) {
			Evaluator::SpatialState grandchild;
			all_match = incremental_matches(board, child, child_moves[index], kinds, grandchild) && all_match;
		}
		board.undo_move(undo);
	}
	return all_match;
}

struct IncrementalCase {
	const char *name;
	const char *sfen;
};

const IncrementalCase INCREMENTAL_CASES[] = {
	{ "promoted-sente", "4k4/9/+P1+r3+b2/2S6/4P4/9/9/4L4/4K4 b GN 1" },
	{ "promoted-gote", "4k4/4l4/9/9/4p4/6s2/2+B3+R1+p/9/4K4 w gn 1" },
	{ "no-gote-king", "9/9/9/9/9/9/9/9/4K4 b G 1" },
	{ "no-sente-king", "4k4/9/9/9/9/9/9/9/9 w g 1" },
};

void run_incremental_tests() {
	MoveKinds kinds;

	std::vector<BoardState> positions = collect_playout_positions();
	bool all_match = true;
	for (BoardState &board : positions) {
		all_match = incremental_matches_from(board, kinds) && all_match;
	}
	check(all_match, "evaluator: incremental matches full (kifu2 and random playouts)");

	for (const IncrementalCase &incremental_case : INCREMENTAL_CASES) {
		std::optional<BoardState> board = BoardState::from_sfen(incremental_case.sfen);
		check(board.has_value(), std::format("evaluator: {} position is set up", incremental_case.name).c_str());
		if (!board.has_value()) {
			continue;
		}
		check(incremental_matches_from(*board, kinds),
				std::format("evaluator: incremental matches full ({})", incremental_case.name).c_str());
	}

	check(kinds.checked > 0, "evaluator: incremental covers moves");
	check(kinds.captures > 0, "evaluator: incremental covers captures");
	check(kinds.promoted_captures > 0, "evaluator: incremental covers promoted captures");
	check(kinds.promotions > 0, "evaluator: incremental covers promotions");
	check(kinds.promoted_moves > 0, "evaluator: incremental covers promoted piece moves");
	check(kinds.drops > 0, "evaluator: incremental covers drops");
	check(kinds.king_moves > 0, "evaluator: incremental covers king moves");
	check(kinds.gote_moves > 0, "evaluator: incremental covers gote moves");
	check(kinds.boundary_changes > 0, "evaluator: incremental covers changes on both sides of the boundary");
}

} // namespace

void run_evaluator_tests() {
	for (const ScoreCase &score_case : SCORE_CASES) {
		std::optional<BoardState> board = make_board(score_case);
		check(board.has_value(), std::format("evaluator: {} position is set up", score_case.name).c_str());
		if (!board.has_value()) {
			continue;
		}
		check(Evaluator::calculate_spatial_score(*board) == score_case.spatial_score,
				std::format("evaluator: {} spatial score is unchanged", score_case.name).c_str());
		check(board->get_material_score() + Evaluator::calculate_spatial_score(*board) == score_case.score,
				std::format("evaluator: {} score is unchanged", score_case.name).c_str());
	}
	run_incremental_tests();
}
