#include "nnue.hpp"
#include "test_support.hpp"
#include <filesystem>
#include <print>

int main(int argc, char **argv) {
	if (argc < 3) {
		std::println("usage: shogi_tests <zobrist_params.bin> <test_data_dir>");
		return 2;
	}

	std::vector<uint8_t> zobrist = read_file(argv[1]);
	run_zobrist_tests(zobrist);
	if (!BoardState::zobrist_initialized()) {
		std::println("FAIL: zobrist params could not be loaded from {}", argv[1]);
		return 1;
	}

	run_nnue_tests(argv[2]);
	const std::filesystem::path nnue_path = std::filesystem::path(argv[2]) / "nnue_random.bin";
	if (!Nnue::load(read_file(nnue_path.string().c_str()))) {
		std::println("FAIL: nnue net could not be loaded from {}", nnue_path.string());
		return 1;
	}

	run_transposition_table_tests();
	run_search_tests();
	run_rules_tests();
	run_evaluator_tests();
	run_eval_cache_tests();
	run_usi_protocol_tests();

	std::println("{} ({} failures)", failure_count() == 0 ? "ALL PASS" : "SOME FAILED", failure_count());
	return failure_count() == 0 ? 0 : 1;
}
