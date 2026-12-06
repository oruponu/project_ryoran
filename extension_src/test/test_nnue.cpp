#include "nnue.hpp"
#include "test_support.hpp"
#include <algorithm>
#include <array>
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

} // namespace

void run_nnue_tests(const std::filesystem::path &data_dir) {
	test_start_position();
	test_known_indices();
	test_hand_cap();
	test_matches_python(data_dir);
}
