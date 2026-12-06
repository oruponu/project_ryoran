#!/usr/bin/env bash
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
readonly ROOT

run_scons() {
	(cd "${ROOT}/extension_src" && PYTHONUTF8=1 py -m SCons "$@")
}

run_godot_test() {
	local name="$1"
	local log
	log="$(mktemp)" || return 1
	timeout 600 "${GODOT}" --headless --path "${ROOT}" \
		--script "res://tests/${name}.gd" 2>&1 \
		| tee "${log}"
	local status="${PIPESTATUS[0]}"
	local errors
	errors="$(grep -c "SCRIPT ERROR" "${log}")"
	rm -f "${log}"
	if (( status != 0 || errors != 0 )); then
		echo "FAILED: ${name} (exit=${status}, SCRIPT ERROR=${errors})" >&2
		return 1
	fi
}

main() {
	if [[ -z "${GODOT:-}" ]]; then
		echo "Set GODOT to the path of the Godot console executable" >&2
		exit 2
	fi

	if ! run_scons; then
		echo "FAILED: DLL build (make sure the Godot editor is not holding the DLL)" >&2
		exit 1
	fi
	if ! run_scons tests; then
		echo "FAILED: C++ unit tests" >&2
		exit 1
	fi
	if ! "${GODOT}" --headless --path "${ROOT}" --import > /dev/null 2>&1; then
		echo "FAILED: import (class cache refresh)" >&2
		exit 1
	fi
	run_godot_test sfen_selftest || exit 1
	run_godot_test hint_selftest || exit 1
	run_godot_test engine_worker_selftest || exit 1
	run_godot_test referee_selftest || exit 1
	run_godot_test board_selftest || exit 1
	run_godot_test board_view_selftest || exit 1
	run_godot_test history_selftest || exit 1
	run_godot_test ui_selftest || exit 1
	run_godot_test layout_selftest || exit 1
	run_godot_test save_selftest || exit 1

	echo "ALL TESTS PASSED"
}

main "$@"
