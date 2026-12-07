#pragma once

#include "board_state.hpp"
#include "shogi_utils.hpp"
#include <array>
#include <cstdint>
#include <span>

class Nnue {
public:
	static constexpr int FEATURE_COUNT = 2344;
	static constexpr int FT_SIZE = 256;
	static constexpr int L1_SIZE = 32;
	static constexpr int L2_SIZE = 32;
	static constexpr int MAX_ACTIVE = 157;
	static constexpr int MAX_EVAL = 50000;

	struct Accumulator {
		alignas(32) int16_t values[2][FT_SIZE];
	};

	static constexpr int BOARD_FEATURE_COUNT = 2 * 14 * Shogi::BOARD_SIZE;
	static constexpr int HAND_PER_SIDE = 38;
	static constexpr int HAND_TYPE_COUNT = 7;
	static constexpr std::array<int, HAND_TYPE_COUNT> HAND_MAX = { 18, 4, 4, 4, 4, 2, 2 };
	static constexpr std::array<int, HAND_TYPE_COUNT> HAND_OFFSET = { 0, 18, 22, 26, 30, 34, 36 };

	// Returns -1 for an empty cell or a promoted piece that cannot promote.
	[[nodiscard]] static int board_feature(Shogi::Turn perspective, const Cell &cell, int index);
	// kth starts at 1. Returns -1 when kth exceeds the cap or the piece cannot be held.
	[[nodiscard]] static int hand_feature(Shogi::Turn perspective, Shogi::Turn owner, Shogi::PieceType piece_type,
			int kth);
	static int active_features(const BoardState &board, Shogi::Turn perspective, std::array<int, MAX_ACTIVE> &out);

	// Call once at startup, before any search; not safe to call while another thread evaluates.
	// Returns false and keeps the loaded net when the data is not a loadable net.
	[[nodiscard]] static bool load(std::span<const uint8_t> data);
	[[nodiscard]] static bool is_loaded();
	static void refresh(const BoardState &board, Accumulator &acc);
	// board is the position after undo.move; parent is the accumulator of the position before it.
	static void update(const BoardState &board, const Shogi::UndoInfo &undo, const Accumulator &parent,
			Accumulator &acc);
	// Centipawns from the side to move, clamped to +-MAX_EVAL. Returns 0 before a net is loaded.
	[[nodiscard]] static int evaluate(const BoardState &board, const Accumulator &acc);
	[[nodiscard]] static int evaluate(const BoardState &board);
};
