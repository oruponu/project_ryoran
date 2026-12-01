#include "eval_cache.hpp"

EvalCache::EvalCache() : entries_(ENTRY_COUNT) {
	for (size_t index = 0; index < ENTRY_COUNT; ++index) {
		entries_[index].key = empty_key(index);
	}
}

int EvalCache::score(const BoardState &board, uint64_t hash) {
	return score(hash, [&board] { return board.get_score(); });
}
