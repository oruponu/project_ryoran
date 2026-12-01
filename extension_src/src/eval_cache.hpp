#pragma once

#include "board_state.hpp"
#include <cstddef>
#include <cstdint>
#include <vector>

class EvalCache {
	struct Entry {
		uint64_t key;
		int32_t score;
	};

	static_assert(sizeof(Entry) == 16);

	std::vector<Entry> entries_;

public:
	static constexpr int SIZE_BITS = 14;
	static constexpr size_t ENTRY_COUNT = size_t{ 1 } << SIZE_BITS;

	EvalCache();
	[[nodiscard]] int score(const BoardState &board, uint64_t hash);
	[[nodiscard]] static uint64_t empty_key(size_t index) { return index ^ 1; }

	template <typename Compute>
	[[nodiscard]] int score(uint64_t hash, Compute &&compute) {
		Entry &entry = entries_[hash & (ENTRY_COUNT - 1)];
		if (entry.key != hash) {
			entry.key = hash;
			entry.score = compute();
		}
		return entry.score;
	}
};
