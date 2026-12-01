#include "eval_cache.hpp"
#include "test_support.hpp"
#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <vector>

namespace {

struct DistinctPair {
	BoardState a;
	BoardState b;
};

std::optional<DistinctPair> find_distinct_nonzero_pair(const std::vector<BoardState> &positions) {
	auto first = std::ranges::find_if(positions, [](const BoardState &board) { return board.get_score() != 0; });
	if (first == positions.end()) {
		return std::nullopt;
	}
	const int first_score = first->get_score();
	auto second = std::find_if(first + 1, positions.end(), [first_score](const BoardState &board) {
		return board.get_score() != 0 && board.get_score() != first_score;
	});
	if (second == positions.end()) {
		return std::nullopt;
	}
	return DistinctPair{ *first, *second };
}

} // namespace

void run_eval_cache_tests() {
	const std::vector<BoardState> positions = collect_playout_positions();

	{
		EvalCache cache;
		bool all_match = true;
		for (int round = 0; round < 2; ++round) {
			for (const BoardState &board : positions) {
				all_match = all_match && cache.score(board, board.get_zobrist_hash()) == board.get_score();
			}
		}
		check(all_match, "eval cache: playout positions match get_score");
	}

	const std::optional<DistinctPair> pair = find_distinct_nonzero_pair(positions);
	check(pair.has_value(), "eval cache: found two positions with distinct nonzero scores");
	if (!pair.has_value()) {
		return;
	}
	const BoardState &a = pair->a;
	const BoardState &b = pair->b;

	{
		EvalCache cache;
		const uint64_t hash = a.get_zobrist_hash();
		const int first = cache.score(a, hash);
		const int second = cache.score(a, hash);
		check(first == a.get_score() && second == a.get_score(), "eval cache: same position twice");
	}

	{
		EvalCache cache;
		const uint64_t h1 = 5;
		const uint64_t h2 = 5 | (uint64_t{ 1 } << 40);
		const bool ok = cache.score(a, h1) == a.get_score() && cache.score(b, h2) == b.get_score() &&
				cache.score(a, h1) == a.get_score() && cache.score(b, h2) == b.get_score();
		check(ok, "eval cache: colliding hashes keep their own scores");
	}

	{
		EvalCache cache;
		static_cast<void>(cache.score(a, 7));
		check(cache.score(b, 7) == a.get_score(), "eval cache: hit returns the stored score");
	}

	{
		EvalCache cache;
		int calls = 0;
		auto compute = [&calls] {
			++calls;
			return 1234;
		};
		const int first = cache.score(11, compute);
		const int second = cache.score(11, compute);
		check(calls == 1 && first == 1234 && second == 1234, "eval cache: compute runs only on a miss");
		const int other = cache.score(12, compute);
		check(calls == 2 && other == 1234, "eval cache: compute runs for another hash");
	}

	{
		EvalCache cache;
		check(cache.score(a, 0) == a.get_score(), "eval cache: empty table does not match hash 0");
	}

	{
		bool all_match = true;
		for (size_t index : { size_t{ 0 }, size_t{ 1 }, EvalCache::ENTRY_COUNT - 1 }) {
			EvalCache cache;
			all_match = all_match && cache.score(a, EvalCache::empty_key(index)) == a.get_score();
		}
		check(all_match, "eval cache: empty table does not match empty keys");
	}

	{
		bool never_own_slot = true;
		for (size_t index = 0; index < EvalCache::ENTRY_COUNT; ++index) {
			never_own_slot = never_own_slot && (EvalCache::empty_key(index) & (EvalCache::ENTRY_COUNT - 1)) != index;
		}
		check(never_own_slot, "eval cache: empty keys never map to their own slot");
	}
}
