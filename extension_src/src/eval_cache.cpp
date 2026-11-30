#include "eval_cache.hpp"

EvalCache::EvalCache() : entries_(ENTRY_COUNT) {
	for (size_t index = 0; index < ENTRY_COUNT; ++index) {
		entries_[index].key = empty_key(index);
	}
}

int EvalCache::score(const BoardState &board, uint64_t hash) {
	Entry &entry = entries_[hash & (ENTRY_COUNT - 1)];
	if (entry.key != hash) {
		entry.key = hash;
		entry.score = board.get_score();
	}
	return entry.score;
}
