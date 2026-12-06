#include "nnue.hpp"
#include <utility>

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
