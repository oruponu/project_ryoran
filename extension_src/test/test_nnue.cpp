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
	bad_ft_size[12] = 128;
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

} // namespace

void run_nnue_tests(const std::filesystem::path &data_dir) {
	test_start_position();
	test_known_indices();
	test_hand_cap();
	test_matches_python(data_dir);
	test_load_fixture(data_dir);
	test_reject_bad_files(data_dir);
	test_nnue_matches_python(data_dir);
	test_nnue_clamp(data_dir);
}
