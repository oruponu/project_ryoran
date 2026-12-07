#include "nnue.hpp"
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <span>
#include <utility>
#include <vector>
#if defined(__wasm_simd128__)
#include <wasm_simd128.h>
#endif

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

#if defined(__wasm_simd128__)
constexpr int TILE_VECTORS = 8;
constexpr int TILE_SIZE = TILE_VECTORS * 8;
static_assert(Nnue::FT_SIZE % TILE_SIZE == 0 && X_SIZE % 16 == 0 && Nnue::L1_SIZE % 16 == 0 && Nnue::L2_SIZE % 16 == 0);

void accumulate_columns(const int16_t *source, int16_t *destination, std::span<const int> removed,
		std::span<const int> added) {
	for (int base = 0; base < Nnue::FT_SIZE; base += TILE_SIZE) {
		v128_t sums[TILE_VECTORS];
		for (int k = 0; k < TILE_VECTORS; ++k) {
			sums[k] = wasm_v128_load(source + base + k * 8);
		}
		for (int feature : removed) {
			const int16_t *weights = net.ft_weight[feature] + base;
			for (int k = 0; k < TILE_VECTORS; ++k) {
				sums[k] = wasm_i16x8_sub(sums[k], wasm_v128_load(weights + k * 8));
			}
		}
		for (int feature : added) {
			const int16_t *weights = net.ft_weight[feature] + base;
			for (int k = 0; k < TILE_VECTORS; ++k) {
				sums[k] = wasm_i16x8_add(sums[k], wasm_v128_load(weights + k * 8));
			}
		}
		for (int k = 0; k < TILE_VECTORS; ++k) {
			wasm_v128_store(destination + base + k * 8, sums[k]);
		}
	}
}

v128_t reduce_add4(v128_t s0, v128_t s1, v128_t s2, v128_t s3) {
	v128_t t0 = wasm_i32x4_add(wasm_i32x4_shuffle(s0, s1, 0, 4, 1, 5), wasm_i32x4_shuffle(s0, s1, 2, 6, 3, 7));
	v128_t t1 = wasm_i32x4_add(wasm_i32x4_shuffle(s2, s3, 0, 4, 1, 5), wasm_i32x4_shuffle(s2, s3, 2, 6, 3, 7));
	return wasm_i32x4_add(wasm_i32x4_shuffle(t0, t1, 0, 1, 4, 5), wasm_i32x4_shuffle(t0, t1, 2, 3, 6, 7));
}

template <int IN>
v128_t dot_product4(const int16_t *input, const int8_t (*weights)[IN]) {
	v128_t sums[4] = { wasm_i32x4_splat(0), wasm_i32x4_splat(0), wasm_i32x4_splat(0), wasm_i32x4_splat(0) };
	for (int j = 0; j < IN; j += 16) {
		v128_t low = wasm_v128_load(input + j);
		v128_t high = wasm_v128_load(input + j + 8);
		for (int r = 0; r < 4; ++r) {
			v128_t w = wasm_v128_load(weights[r] + j);
			sums[r] = wasm_i32x4_add(sums[r], wasm_i32x4_dot_i16x8(wasm_i16x8_extend_low_i8x16(w), low));
			sums[r] = wasm_i32x4_add(sums[r], wasm_i32x4_dot_i16x8(wasm_i16x8_extend_high_i8x16(w), high));
		}
	}
	return reduce_add4(sums[0], sums[1], sums[2], sums[3]);
}

template <int IN>
int32_t dot_product(const int16_t *input, const int8_t *weights) {
	v128_t sum = wasm_i32x4_splat(0);
	for (int j = 0; j < IN; j += 16) {
		v128_t w = wasm_v128_load(weights + j);
		sum = wasm_i32x4_add(sum, wasm_i32x4_dot_i16x8(wasm_i16x8_extend_low_i8x16(w), wasm_v128_load(input + j)));
		sum = wasm_i32x4_add(sum, wasm_i32x4_dot_i16x8(wasm_i16x8_extend_high_i8x16(w), wasm_v128_load(input + j + 8)));
	}
	sum = wasm_i32x4_add(sum, wasm_i32x4_shuffle(sum, sum, 2, 3, 0, 1));
	sum = wasm_i32x4_add(sum, wasm_i32x4_shuffle(sum, sum, 1, 0, 3, 2));
	return wasm_i32x4_extract_lane(sum, 0);
}

template <int IN, int OUT>
void affine_clipped(const int16_t *input, const int8_t (*weights)[IN], const int32_t *bias, int16_t *output) {
	const v128_t zero = wasm_i32x4_splat(0);
	const v128_t limit = wasm_i32x4_splat(127);
	for (int i = 0; i < OUT; i += 8) {
		v128_t low = wasm_i32x4_add(dot_product4<IN>(input, weights + i), wasm_v128_load(bias + i));
		v128_t high = wasm_i32x4_add(dot_product4<IN>(input, weights + i + 4), wasm_v128_load(bias + i + 4));
		low = wasm_i32x4_min(wasm_i32x4_max(wasm_i32x4_shr(low, 6), zero), limit);
		high = wasm_i32x4_min(wasm_i32x4_max(wasm_i32x4_shr(high, 6), zero), limit);
		wasm_v128_store(output + i, wasm_i16x8_narrow_i32x4(low, high));
	}
}
#endif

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
#if defined(__wasm_simd128__)
		int count = active_features(board, perspective, features);
		accumulate_columns(net.ft_bias, values, {}, std::span<const int>(features.data(), count));
#else
		std::memcpy(values, net.ft_bias, sizeof(net.ft_bias));
		int count = active_features(board, perspective, features);
		for (int i = 0; i < count; ++i) {
			const int16_t *weights = net.ft_weight[features[i]];
			for (int element = 0; element < FT_SIZE; ++element) {
				values[element] = static_cast<int16_t>(values[element] + weights[element]);
			}
		}
#endif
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
#if !defined(__wasm_simd128__)
	std::memcpy(&acc, &parent, sizeof(acc));
#endif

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

#if defined(__wasm_simd128__)
		int side = std::to_underlying(perspective);
		accumulate_columns(parent.values[side], acc.values[side], std::span<const int>(removed.data(), removed_count),
				std::span<const int>(added.data(), added_count));
#else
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
#endif
	}
}

int Nnue::evaluate(const BoardState &board, const Accumulator &acc) {
	if (!net_loaded) {
		return 0;
	}

	Turn turn = board.get_turn_to_move();
	const int16_t *own = acc.values[std::to_underlying(turn)];
	const int16_t *opponent = acc.values[1 - std::to_underlying(turn)];

#if defined(__wasm_simd128__)
	alignas(16) int16_t x[X_SIZE];
	const v128_t zero = wasm_i16x8_splat(0);
	const v128_t limit = wasm_i16x8_splat(127);
	for (int i = 0; i < FT_SIZE; i += 8) {
		wasm_v128_store(x + i, wasm_i16x8_min(wasm_i16x8_max(wasm_v128_load(own + i), zero), limit));
		wasm_v128_store(x + FT_SIZE + i, wasm_i16x8_min(wasm_i16x8_max(wasm_v128_load(opponent + i), zero), limit));
	}

	alignas(16) int16_t y1[L1_SIZE];
	affine_clipped<X_SIZE, L1_SIZE>(x, net.w1, net.b1, y1);
	alignas(16) int16_t y2[L2_SIZE];
	affine_clipped<L1_SIZE, L2_SIZE>(y1, net.w2, net.b2, y2);

	int32_t out = net.b3 + dot_product<L2_SIZE>(y2, net.w3);
#else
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
#endif

	int64_t centipawns = static_cast<int64_t>(out) * output_scale.num / output_scale.den;
	return static_cast<int>(std::clamp<int64_t>(centipawns, -MAX_EVAL, MAX_EVAL));
}

int Nnue::evaluate(const BoardState &board) {
	Accumulator acc;
	refresh(board, acc);
	return evaluate(board, acc);
}
