#include "move_generator.hpp"
#include "nnue.hpp"
#include "test_support.hpp"
#include <algorithm>
#include <array>
#include <cstring>
#include <filesystem>
#include <format>
#include <fstream>
#include <print>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace {

const char *START_SFEN = "lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1";

std::vector<int> sorted_features(const BoardState &board, Turn perspective) {
	std::array<int, Nnue::MAX_ACTIVE> out;
	int count = Nnue::active_features(board, perspective, out);
	std::vector<int> features(out.begin(), out.begin() + count);
	std::ranges::sort(features);
	return features;
}

std::string join(const std::vector<int> &values) {
	std::string text;
	for (int value : values) {
		if (!text.empty()) {
			text += ' ';
		}
		text += std::to_string(value);
	}
	return text;
}

void test_start_position() {
	std::optional<BoardState> board = BoardState::from_sfen(START_SFEN);
	check(board.has_value(), "nnue: start sfen parses");
	if (!board) {
		return;
	}
	for (Turn perspective : { Turn::SENTE, Turn::GOTE }) {
		std::vector<int> features = sorted_features(*board, perspective);
		std::set<int> distinct(features.begin(), features.end());
		check(features.size() == 40 && distinct.size() == 40 && features.back() < 2268,
				"nnue: startpos 40 features per perspective");
	}
}

void test_known_indices() {
	// sente pawn on 7g: file 7 -> col 2, rank g -> row 6
	Cell pawn(PieceType::PAWN, Turn::SENTE, false);
	int index = 2 * 9 + 6;
	check(Nnue::board_feature(Turn::SENTE, pawn, index) == 60, "nnue: known index sente view");
	check(Nnue::board_feature(Turn::GOTE, pawn, index) == 14 * 81 + 20, "nnue: known index gote view");
	check(Nnue::board_feature(Turn::SENTE, Cell(), index) == -1, "nnue: empty cell has no feature");
}

void test_hand_cap() {
	check(Nnue::hand_feature(Turn::SENTE, Turn::SENTE, PieceType::PAWN, 18) == 2268 + 17, "nnue: hand pawn 18th");
	check(Nnue::hand_feature(Turn::SENTE, Turn::SENTE, PieceType::PAWN, 19) == -1, "nnue: hand pawn 19th capped");
	check(Nnue::hand_feature(Turn::GOTE, Turn::SENTE, PieceType::ROOK, 2) == 2268 + 38 + 36 + 1,
			"nnue: hand rook opponent");
	check(Nnue::hand_feature(Turn::SENTE, Turn::SENTE, PieceType::ROOK, 3) == -1, "nnue: hand rook capped");
}

void test_matches_python(const std::filesystem::path &data_dir) {
	std::ifstream in(data_dir / "nnue_features.txt");
	check(in.good(), "nnue: features fixture opens");
	std::string line;
	int compared = 0;
	int mismatches = 0;
	int skipped = 0;
	while (std::getline(in, line)) {
		std::vector<std::string> fields;
		std::stringstream stream(line);
		std::string field;
		while (std::getline(stream, field, '\t')) {
			fields.push_back(field);
		}
		if (fields.size() == 2) {
			fields.emplace_back();
		}
		if (fields.size() != 3) {
			++mismatches;
			continue;
		}
		std::optional<BoardState> board = BoardState::from_sfen(fields[0]);
		if (!board) {
			++skipped;
			std::println("note: skipped unparsable sfen {}", fields[0]);
			continue;
		}
		if (join(sorted_features(*board, Turn::SENTE)) != fields[1] ||
				join(sorted_features(*board, Turn::GOTE)) != fields[2]) {
			++mismatches;
		}
		++compared;
	}
	check(compared > 0 && mismatches == 0 && skipped <= 1, "nnue: features match python");
	std::println("nnue: compared {} positions, skipped {}", compared, skipped);
}

constexpr size_t FT_WEIGHT_OFFSET = 32 + 512;
constexpr size_t B1_OFFSET = FT_WEIGHT_OFFSET + 1200128;
constexpr size_t B3_OFFSET = B1_OFFSET + 128 + 16384 + 128 + 1024;

void put_i32(std::vector<uint8_t> &data, size_t offset, int32_t value) {
	uint32_t bits = static_cast<uint32_t>(value);
	for (int i = 0; i < 4; ++i) {
		data[offset + i] = static_cast<uint8_t>(bits >> (8 * i));
	}
}

std::vector<uint8_t> load_fixture_bytes(const std::filesystem::path &data_dir) {
	return read_file((data_dir / "nnue_random.bin").string().c_str());
}

int eval_start() {
	std::optional<BoardState> board = BoardState::from_sfen(START_SFEN);
	return board ? Nnue::evaluate(*board) : 0;
}

void test_evaluate_before_load() {
	check(!Nnue::is_loaded(), "nnue: no net before load");
	std::optional<BoardState> board = BoardState::from_sfen(START_SFEN);
	check(board.has_value(), "nnue: start sfen parses before load");
	if (!board) {
		return;
	}
	Nnue::Accumulator parent;
	Nnue::refresh(*board, parent);
	Shogi::MoveList move_list;
	MoveGenerator::get_legal_moves(*board, move_list);
	const Shogi::UndoInfo undo = board->apply_move(move_list[0]);
	Nnue::Accumulator child;
	Nnue::update(*board, undo, parent, child);
	check(Nnue::evaluate(*board) == 0 && Nnue::evaluate(*board, child) == 0, "nnue: evaluate before load returns 0");
	board->undo_move(undo);
}

void test_load_fixture(const std::filesystem::path &data_dir) {
	std::vector<uint8_t> data = load_fixture_bytes(data_dir);
	check(data.size() == 1218372, "nnue: fixture size");
	check(Nnue::load(data) && Nnue::is_loaded(), "nnue: load fixture");
}

void test_reject_bad_files(const std::filesystem::path &data_dir) {
	std::vector<uint8_t> good = load_fixture_bytes(data_dir);
	int before = eval_start();

	std::vector<uint8_t> truncated(good.begin(), good.end() - 1);
	std::vector<uint8_t> extended = good;
	extended.push_back(0);
	std::vector<uint8_t> bad_magic = good;
	bad_magic[0] = 'X';
	std::vector<uint8_t> bad_ft_size = good;
	put_i32(bad_ft_size, 12, 128);
	std::vector<uint8_t> bad_version = good;
	bad_version[4] = 2;
	std::vector<uint8_t> zero_den = good;
	put_i32(zero_den, 28, 0);
	std::vector<uint8_t> negative_den = good;
	put_i32(negative_den, 28, -1);
	std::vector<uint8_t> acc_bound = good;
	acc_bound[FT_WEIGHT_OFFSET] = 0xFF;
	acc_bound[FT_WEIGHT_OFFSET + 1] = 0x7F;
	std::vector<uint8_t> b1_big = good;
	put_i32(b1_big, B1_OFFSET, (1 << 30) + 1);
	std::vector<uint8_t> b3_big = good;
	put_i32(b3_big, B3_OFFSET, -(1 << 30) - 1);

	check(!Nnue::load({}), "nnue: reject empty");
	check(!Nnue::load(truncated), "nnue: reject truncated");
	check(!Nnue::load(extended), "nnue: reject extended");
	check(!Nnue::load(bad_magic), "nnue: reject bad magic");
	check(!Nnue::load(bad_ft_size), "nnue: reject ft_size 128");
	check(!Nnue::load(bad_version), "nnue: reject bad version");
	check(!Nnue::load(zero_den), "nnue: reject out_den 0");
	check(!Nnue::load(negative_den), "nnue: reject negative out_den");
	check(!Nnue::load(acc_bound), "nnue: reject accumulator bound exceeded");
	check(!Nnue::load(b1_big), "nnue: reject |b1| > 2^30");
	check(!Nnue::load(b3_big), "nnue: reject |b3| > 2^30");
	check(Nnue::is_loaded() && eval_start() == before, "nnue: failed loads keep the loaded net");
}

void test_nnue_matches_python(const std::filesystem::path &data_dir) {
	check(Nnue::load(load_fixture_bytes(data_dir)), "nnue: reload fixture");
	std::ifstream sfens(data_dir / "nnue_positions.sfen");
	std::ifstream expected(data_dir / "nnue_expected.txt");
	check(sfens.good() && expected.good(), "nnue: evaluation fixtures open");
	std::string sfen;
	std::string cp_text;
	int compared = 0;
	int mismatches = 0;
	int skipped = 0;
	int negative = 0;
	int gote_turn = 0;
	while (std::getline(sfens, sfen) && std::getline(expected, cp_text)) {
		std::optional<BoardState> board = BoardState::from_sfen(sfen);
		if (!board) {
			++skipped;
			continue;
		}
		int cp = std::stoi(cp_text);
		Nnue::Accumulator acc;
		Nnue::refresh(*board, acc);
		if (Nnue::evaluate(*board) != cp || Nnue::evaluate(*board, acc) != cp) {
			++mismatches;
		}
		negative += cp < 0;
		gote_turn += board->get_turn_to_move() == Turn::GOTE;
		++compared;
	}
	check(compared > 0 && mismatches == 0 && skipped <= 1, "nnue: evaluation matches python");
	check(negative > 0 && gote_turn > 0, "nnue: evaluation fixtures cover both signs and gote turn");
	std::println("nnue: evaluated {} positions, skipped {}", compared, skipped);
}

void test_nnue_clamp(const std::filesystem::path &data_dir) {
	std::vector<uint8_t> high = load_fixture_bytes(data_dir);
	put_i32(high, B3_OFFSET, 1 << 30);
	std::vector<uint8_t> low = load_fixture_bytes(data_dir);
	put_i32(low, B3_OFFSET, -(1 << 30));
	check(Nnue::load(high) && eval_start() == Nnue::MAX_EVAL, "nnue: clamp high");
	check(Nnue::load(low) && eval_start() == -Nnue::MAX_EVAL, "nnue: clamp low");
	check(Nnue::load(load_fixture_bytes(data_dir)), "nnue: restore fixture");
}

struct MoveKinds {
	int checked = 0;
	int captures = 0;
	int promoted_captures = 0;
	int promotions = 0;
	int promoted_moves = 0;
	int drops = 0;
	int king_moves = 0;
	int gote_moves = 0;
	int hand_to_cap = 0;
};

bool update_matches(BoardState &board, const Nnue::Accumulator &parent, const Move &move, MoveKinds &kinds,
		Nnue::Accumulator &child) {
	const Shogi::UndoInfo undo = board.apply_move(move);
	Nnue::update(board, undo, parent, child);
	Nnue::Accumulator expected;
	Nnue::refresh(board, expected);

	++kinds.checked;
	if (undo.captured_type != PieceType::EMPTY) {
		++kinds.captures;
		kinds.promoted_captures += undo.captured_promoted;
		Turn mover = Shogi::opponent(board.get_turn_to_move());
		kinds.hand_to_cap +=
				undo.captured_type == PieceType::PAWN && board.get_hand_count(mover, PieceType::PAWN) == 18;
	}
	kinds.promotions += move.is_promotion;
	kinds.promoted_moves +=
			!move.is_drop && !move.is_promotion && board.get_cell({ move.to_col, move.to_row }).is_promoted;
	kinds.drops += move.is_drop;
	kinds.king_moves += move.piece_type == PieceType::KING;
	kinds.gote_moves += board.get_turn_to_move() == Turn::SENTE;

	board.undo_move(undo);
	return std::memcmp(&child, &expected, sizeof(expected)) == 0;
}

bool update_matches_from(BoardState &board, MoveKinds &kinds) {
	constexpr int GRANDCHILD_SAMPLE_COUNT = 4;

	Nnue::Accumulator parent;
	Nnue::refresh(board, parent);
	Shogi::MoveList move_list;
	MoveGenerator::get_legal_moves(board, move_list);
	bool all_match = true;
	for (const Move &move : move_list) {
		Nnue::Accumulator child;
		all_match = update_matches(board, parent, move, kinds, child) && all_match;

		const Shogi::UndoInfo undo = board.apply_move(move);
		Shogi::MoveList child_moves;
		MoveGenerator::get_legal_moves(board, child_moves);
		int child_move_count = child_moves.size();
		int sample_count = std::min(child_move_count, GRANDCHILD_SAMPLE_COUNT);
		for (int sample = 0; sample < sample_count; ++sample) {
			Nnue::Accumulator grandchild;
			int index = sample * child_move_count / sample_count;
			all_match = update_matches(board, child, child_moves[index], kinds, grandchild) && all_match;
		}
		board.undo_move(undo);
	}
	return all_match;
}

bool find_move(BoardState &board, bool is_drop, PieceType piece_type, Move &found) {
	Shogi::MoveList move_list;
	MoveGenerator::get_legal_moves(board, move_list);
	for (const Move &move : move_list) {
		if (move.is_drop == is_drop && move.piece_type == piece_type && (is_drop || move.is_capture)) {
			found = move;
			return true;
		}
	}
	return false;
}

void test_incremental(const std::filesystem::path &data_dir) {
	check(Nnue::load(load_fixture_bytes(data_dir)), "nnue: reload fixture for incremental");
	MoveKinds kinds;
	bool all_match = true;
	std::vector<BoardState> positions = collect_playout_positions();
	for (BoardState &board : positions) {
		all_match = update_matches_from(board, kinds) && all_match;
	}

	std::ifstream sfens(data_dir / "nnue_positions.sfen");
	std::string sfen;
	while (std::getline(sfens, sfen)) {
		std::optional<BoardState> board = BoardState::from_sfen(sfen);
		if (board) {
			all_match = update_matches_from(*board, kinds) && all_match;
		}
	}

	const char *extra_sfens[] = {
		"4k4/9/9/9/4p4/4R4/9/9/4K4 b 17P 1",
		"4k4/9/9/9/4P4/4r4/9/9/4K4 w 17p 1",
		"4k4/9/+P1+r3+b2/2S6/4P4/9/9/4L4/4K4 b GN 1",
		"4k4/4l4/9/9/4p4/6s2/2+B3+R1+p/9/4K4 w gn 1",
		"9/9/9/9/9/9/9/9/4K4 b G 1",
		"4k4/9/9/9/9/9/9/9/9 w g 1",
	};
	for (const char *extra : extra_sfens) {
		std::optional<BoardState> board = BoardState::from_sfen(extra);
		check(board.has_value(), "nnue: incremental extra sfen parses");
		if (board) {
			all_match = update_matches_from(*board, kinds) && all_match;
		}
	}

	check(all_match, "nnue: incremental matches refresh");
	check(kinds.checked > 0, "nnue: incremental move kinds covers moves");
	check(kinds.captures > 0, "nnue: incremental move kinds covers captures");
	check(kinds.promoted_captures > 0, "nnue: incremental move kinds covers promoted captures");
	check(kinds.promotions > 0, "nnue: incremental move kinds covers promotions");
	check(kinds.promoted_moves > 0, "nnue: incremental move kinds covers promoted piece moves");
	check(kinds.drops > 0, "nnue: incremental move kinds covers drops");
	check(kinds.king_moves > 0, "nnue: incremental move kinds covers king moves");
	check(kinds.gote_moves > 0, "nnue: incremental move kinds covers gote moves");
	check(kinds.hand_to_cap > 0, "nnue: incremental move kinds covers capture to 18 pawns in hand");
	std::println("nnue: incremental checked {} moves: {} captures, {} promoted captures, {} promotions, "
				 "{} promoted piece moves, {} drops, {} king moves, {} gote moves, {} captures to 18 pawns",
			kinds.checked, kinds.captures, kinds.promoted_captures, kinds.promotions, kinds.promoted_moves, kinds.drops,
			kinds.king_moves, kinds.gote_moves, kinds.hand_to_cap);
}

void test_incremental_beyond_hand_cap() {
	MoveKinds kinds;

	std::optional<BoardState> capture_board = BoardState::from_sfen("4k4/9/9/9/4p4/4R4/9/9/4K4 b - 1");
	check(capture_board.has_value(), "nnue: beyond cap capture sfen parses");
	if (capture_board) {
		capture_board->set_hand_count(Turn::SENTE, PieceType::PAWN, 18);
		Nnue::Accumulator parent;
		Nnue::refresh(*capture_board, parent);
		Move move;
		bool found = find_move(*capture_board, false, PieceType::ROOK, move);
		check(found, "nnue: beyond cap capture move exists");
		Nnue::Accumulator child;
		check(found && update_matches(*capture_board, parent, move, kinds, child),
				"nnue: incremental beyond hand cap capture 18 to 19");
	}

	std::optional<BoardState> drop_board = BoardState::from_sfen("4k4/9/9/9/9/9/9/9/4K4 b - 1");
	check(drop_board.has_value(), "nnue: beyond cap drop sfen parses");
	if (drop_board) {
		drop_board->set_hand_count(Turn::SENTE, PieceType::PAWN, 19);
		Nnue::Accumulator parent;
		Nnue::refresh(*drop_board, parent);
		Move move;
		bool found = find_move(*drop_board, true, PieceType::PAWN, move);
		check(found, "nnue: beyond cap drop move exists");
		Nnue::Accumulator child;
		check(found && update_matches(*drop_board, parent, move, kinds, child),
				"nnue: incremental beyond hand cap drop 19 to 18");
	}

	std::optional<BoardState> gote_board = BoardState::from_sfen("4k4/9/9/9/4P4/4r4/9/9/4K4 w - 1");
	check(gote_board.has_value(), "nnue: beyond cap gote sfen parses");
	if (gote_board) {
		gote_board->set_hand_count(Turn::GOTE, PieceType::PAWN, 18);
		Nnue::Accumulator parent;
		Nnue::refresh(*gote_board, parent);
		Move move;
		bool found = find_move(*gote_board, false, PieceType::ROOK, move);
		Nnue::Accumulator child;
		check(found && update_matches(*gote_board, parent, move, kinds, child),
				"nnue: incremental beyond hand cap gote capture 18 to 19");
	}
}

} // namespace

void run_nnue_tests(const std::filesystem::path &data_dir) {
	test_start_position();
	test_known_indices();
	test_hand_cap();
	test_matches_python(data_dir);
	test_evaluate_before_load();
	test_load_fixture(data_dir);
	test_reject_bad_files(data_dir);
	test_nnue_matches_python(data_dir);
	test_nnue_clamp(data_dir);
	test_incremental(data_dir);
	test_incremental_beyond_hand_cap();
}
