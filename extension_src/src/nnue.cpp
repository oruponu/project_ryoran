#include "nnue.hpp"
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <utility>
#include <vector>

using Shogi::PieceType;
using Shogi::Turn;

namespace {

// Kind order: P, L, N, S, G, B, R, K, +P, +L, +N, +S, +B, +R
constexpr int KIND_OF_PIECE_TYPE[Shogi::PIECE_TYPE_COUNT] = { 7, 6, 5, 4, 3, 2, 1, 0 };

constexpr int PROMOTED_KIND_OF_PIECE_TYPE[Shogi::PIECE_TYPE_COUNT] = { -1, 13, 12, -1, 11, 10, 9, 8 };

// Hand type order: P, L, N, S, G, B, R
constexpr int HAND_TYPE_OF_PIECE_TYPE[Shogi::PIECE_TYPE_COUNT] = { -1, 6, 5, 4, 3, 2, 1, 0 };

} // namespace

int Nnue::board_feature(Turn perspective, const Cell &cell, int index) {
	if (cell.is_empty()) {
		return -1;
	}

	int piece_type_index = std::to_underlying(cell.piece_type);
	int kind = cell.is_promoted ? PROMOTED_KIND_OF_PIECE_TYPE[piece_type_index] : KIND_OF_PIECE_TYPE[piece_type_index];
	if (kind < 0) {
		return -1;
	}

	int rel = cell.turn == perspective ? 0 : 1;
	int col = index / Shogi::BOARD_ROWS;
	int row = index % Shogi::BOARD_ROWS;
	int perspective_index = (Shogi::BOARD_COLS - 1 - col) * Shogi::BOARD_ROWS + row;
	if (perspective == Turn::GOTE) {
		perspective_index = Shogi::BOARD_SIZE - 1 - perspective_index;
	}
	return (rel * 14 + kind) * Shogi::BOARD_SIZE + perspective_index;
}

int Nnue::hand_feature(Turn perspective, Turn owner, PieceType piece_type, int kth) {
	int hand_type = piece_type == PieceType::EMPTY ? -1 : HAND_TYPE_OF_PIECE_TYPE[std::to_underlying(piece_type)];
	if (hand_type < 0 || kth < 1 || kth > HAND_MAX[hand_type]) {
		return -1;
	}

	int rel = owner == perspective ? 0 : 1;
	return BOARD_FEATURE_COUNT + rel * HAND_PER_SIDE + HAND_OFFSET[hand_type] + (kth - 1);
}

int Nnue::active_features(const BoardState &board, Turn perspective, std::array<int, MAX_ACTIVE> &out) {
	int count = 0;
	for (int index = 0; index < Shogi::BOARD_SIZE; ++index) {
		int feature = board_feature(perspective, board.get_cell(index), index);
		if (feature >= 0) {
			out[count++] = feature;
		}
	}

	for (Turn owner : { Turn::SENTE, Turn::GOTE }) {
		for (PieceType piece_type : { PieceType::PAWN, PieceType::LANCE, PieceType::KNIGHT, PieceType::SILVER,
					 PieceType::GOLD, PieceType::BISHOP, PieceType::ROOK }) {
			int held = board.get_hand_count(owner, piece_type);
			for (int kth = 1; kth <= held; ++kth) {
				int feature = hand_feature(perspective, owner, piece_type, kth);
				if (feature < 0) {
					break;
				}
				out[count++] = feature;
			}
		}
	}
	return count;
}

namespace {

constexpr int X_SIZE = 2 * Nnue::FT_SIZE;
constexpr size_t HEADER_SIZE = 32;
constexpr size_t FILE_SIZE = HEADER_SIZE + (Nnue::FT_SIZE * 2) +
		(static_cast<size_t>(Nnue::FEATURE_COUNT) * Nnue::FT_SIZE * 2) + (Nnue::L1_SIZE * 4) +
		(Nnue::L1_SIZE * X_SIZE) + (Nnue::L2_SIZE * 4) + (Nnue::L2_SIZE * Nnue::L1_SIZE) + 4 + Nnue::L2_SIZE;
constexpr int32_t ACC_LIMIT = 32767;
constexpr int32_t BIAS_LIMIT = 1 << 30;

struct NetData {
	int16_t ft_bias[Nnue::FT_SIZE];
	int16_t ft_weight[Nnue::FEATURE_COUNT][Nnue::FT_SIZE];
	int32_t b1[Nnue::L1_SIZE];
	int8_t w1[Nnue::L1_SIZE][X_SIZE];
	int32_t b2[Nnue::L2_SIZE];
	int8_t w2[Nnue::L2_SIZE][Nnue::L1_SIZE];
	int32_t b3;
	int8_t w3[Nnue::L2_SIZE];
};

// Kept apart from NetData so that the large weights stay zero-initialized.
struct OutputScale {
	int32_t num = 0;
	int32_t den = 1;
};

NetData net;
OutputScale output_scale;
bool net_loaded = false;

template <typename T>
const uint8_t *read_array(const uint8_t *source, T *destination, size_t count) {
	std::memcpy(destination, source, count * sizeof(T));
	return source + count * sizeof(T);
}

bool within_bias_limit(const int32_t *values, int count) {
	return std::ranges::all_of(std::span(values, count),
			[](int32_t value) { return std::abs(static_cast<int64_t>(value)) <= BIAS_LIMIT; });
}

bool within_accumulator_bound(const NetData &candidate) {
	std::vector<int32_t> magnitudes(Nnue::FEATURE_COUNT);
	for (int element = 0; element < Nnue::FT_SIZE; ++element) {
		for (int feature = 0; feature < Nnue::FEATURE_COUNT; ++feature) {
			magnitudes[feature] = std::abs(static_cast<int32_t>(candidate.ft_weight[feature][element]));
		}
		std::ranges::nth_element(magnitudes, magnitudes.begin() + Nnue::MAX_ACTIVE, std::greater<>());
		int64_t worst = std::abs(static_cast<int32_t>(candidate.ft_bias[element]));
		for (int i = 0; i < Nnue::MAX_ACTIVE; ++i) {
			worst += magnitudes[i];
		}
		if (worst > ACC_LIMIT) {
			return false;
		}
	}
	return true;
}

} // namespace

bool Nnue::load(std::span<const uint8_t> data) {
	if (data.size() != FILE_SIZE || std::memcmp(data.data(), "RYNN", 4) != 0) {
		return false;
	}

	uint32_t header[5];
	std::memcpy(header, data.data() + 4, sizeof(header));
	if (header[0] != 1 || header[1] != FEATURE_COUNT || header[2] != FT_SIZE || header[3] != L1_SIZE ||
			header[4] != L2_SIZE) {
		return false;
	}

	OutputScale scale;
	std::memcpy(&scale.num, data.data() + 24, 4);
	std::memcpy(&scale.den, data.data() + 28, 4);
	if (scale.den <= 0) {
		return false;
	}

	std::vector<NetData> holder(1);
	NetData &candidate = holder[0];

	const uint8_t *cursor = data.data() + HEADER_SIZE;
	cursor = read_array(cursor, candidate.ft_bias, FT_SIZE);
	cursor = read_array(cursor, &candidate.ft_weight[0][0], static_cast<size_t>(FEATURE_COUNT) * FT_SIZE);
	cursor = read_array(cursor, candidate.b1, L1_SIZE);
	cursor = read_array(cursor, &candidate.w1[0][0], L1_SIZE * X_SIZE);
	cursor = read_array(cursor, candidate.b2, L2_SIZE);
	cursor = read_array(cursor, &candidate.w2[0][0], L2_SIZE * L1_SIZE);
	cursor = read_array(cursor, &candidate.b3, 1);
	read_array(cursor, candidate.w3, L2_SIZE);

	if (!within_bias_limit(candidate.b1, L1_SIZE) || !within_bias_limit(candidate.b2, L2_SIZE) ||
			!within_bias_limit(&candidate.b3, 1) || !within_accumulator_bound(candidate)) {
		return false;
	}

	net = candidate;
	output_scale = scale;
	net_loaded = true;
	return true;
}

bool Nnue::is_loaded() {
	return net_loaded;
}

void Nnue::refresh(const BoardState &board, Accumulator &acc) {
	std::array<int, MAX_ACTIVE> features;
	for (Turn perspective : { Turn::SENTE, Turn::GOTE }) {
		int16_t *values = acc.values[std::to_underlying(perspective)];
		std::memcpy(values, net.ft_bias, sizeof(net.ft_bias));
		int count = active_features(board, perspective, features);
		for (int i = 0; i < count; ++i) {
			const int16_t *weights = net.ft_weight[features[i]];
			for (int element = 0; element < FT_SIZE; ++element) {
				values[element] = static_cast<int16_t>(values[element] + weights[element]);
			}
		}
	}
}

void Nnue::update(const BoardState &board, const Shogi::UndoInfo &undo, const Accumulator &parent, Accumulator &acc) {
	const Shogi::Move &move = undo.move;
	Turn mover = Shogi::opponent(board.get_turn_to_move());
	Turn opponent_turn = board.get_turn_to_move();
	int to_index = Shogi::to_index(move.to_col, move.to_row);
	const Cell &moved = board.get_cell(to_index);

	std::array<int, 6> removed;
	std::array<int, 6> added;
	int removed_count = 0;
	int added_count = 0;
	std::memcpy(&acc, &parent, sizeof(acc));

	for (Turn perspective : { Turn::SENTE, Turn::GOTE }) {
		removed_count = 0;
		added_count = 0;
		auto remove = [&](int feature) {
			if (feature >= 0) {
				removed[removed_count++] = feature;
			}
		};
		auto add = [&](int feature) {
			if (feature >= 0) {
				added[added_count++] = feature;
			}
		};

		add(board_feature(perspective, moved, to_index));
		if (move.is_drop) {
			int count_before = board.get_hand_count(mover, move.piece_type) + 1;
			remove(hand_feature(perspective, mover, move.piece_type, count_before));
		} else {
			bool was_promoted = moved.is_promoted && !move.is_promotion;
			int from_index = Shogi::to_index(move.from_col, move.from_row);
			remove(board_feature(perspective, Cell(moved.piece_type, mover, was_promoted), from_index));
			if (undo.captured_type != PieceType::EMPTY) {
				Cell captured(undo.captured_type, opponent_turn, undo.captured_promoted);
				remove(board_feature(perspective, captured, to_index));
				int count_after = board.get_hand_count(mover, undo.captured_type);
				add(hand_feature(perspective, mover, undo.captured_type, count_after));
			}
		}

		int16_t *values = acc.values[std::to_underlying(perspective)];
		for (int i = 0; i < removed_count; ++i) {
			const int16_t *weights = net.ft_weight[removed[i]];
			for (int element = 0; element < FT_SIZE; ++element) {
				values[element] = static_cast<int16_t>(values[element] - weights[element]);
			}
		}
		for (int i = 0; i < added_count; ++i) {
			const int16_t *weights = net.ft_weight[added[i]];
			for (int element = 0; element < FT_SIZE; ++element) {
				values[element] = static_cast<int16_t>(values[element] + weights[element]);
			}
		}
	}
}

int Nnue::evaluate(const BoardState &board, const Accumulator &acc) {
	if (!net_loaded) {
		return 0;
	}

	Turn turn = board.get_turn_to_move();
	const int16_t *own = acc.values[std::to_underlying(turn)];
	const int16_t *opponent = acc.values[1 - std::to_underlying(turn)];

	int32_t x[X_SIZE];
	for (int i = 0; i < FT_SIZE; ++i) {
		x[i] = std::clamp<int32_t>(own[i], 0, 127);
		x[FT_SIZE + i] = std::clamp<int32_t>(opponent[i], 0, 127);
	}

	int32_t y1[L1_SIZE];
	for (int i = 0; i < L1_SIZE; ++i) {
		int32_t sum = net.b1[i];
		for (int j = 0; j < X_SIZE; ++j) {
			sum += net.w1[i][j] * x[j];
		}
		y1[i] = std::clamp(sum >> 6, 0, 127);
	}

	int32_t y2[L2_SIZE];
	for (int i = 0; i < L2_SIZE; ++i) {
		int32_t sum = net.b2[i];
		for (int j = 0; j < L1_SIZE; ++j) {
			sum += net.w2[i][j] * y1[j];
		}
		y2[i] = std::clamp(sum >> 6, 0, 127);
	}

	int32_t out = net.b3;
	for (int i = 0; i < L2_SIZE; ++i) {
		out += net.w3[i] * y2[i];
	}

	int64_t centipawns = static_cast<int64_t>(out) * output_scale.num / output_scale.den;
	return static_cast<int>(std::clamp<int64_t>(centipawns, -MAX_EVAL, MAX_EVAL));
}

int Nnue::evaluate(const BoardState &board) {
	Accumulator acc;
	refresh(board, acc);
	return evaluate(board, acc);
}
