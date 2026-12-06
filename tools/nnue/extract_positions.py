import argparse
import sys
from pathlib import Path

import cshogi
from cshogi import CSA

import psv

MIN_FREE_GB = 3.0


def game_result_for_black(win):
    if win == cshogi.BLACK_WIN:
        return 1
    if win == cshogi.WHITE_WIN:
        return -1
    return 0


def extract_game(csa_path, seen, min_ply):
    parser = CSA.Parser.parse_file(str(csa_path))[0]
    black_result = game_result_for_black(parser.win)
    board = cshogi.Board()
    board.set_sfen(parser.sfen)
    records = []
    for ply, move in enumerate(parser.moves):
        if ply >= min_ply and not board.is_check():
            if seen.add(board.zobrist_hash()):
                result = black_result if board.turn == cshogi.BLACK else -black_result
                records.append(psv.make_record(board, ply, result))
        board.push(move)
    return records


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--results-dir", nargs="+", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--min-ply", type=int, default=16)
    args = parser.parse_args(argv)

    psv.check_free_space(args.out.parent, MIN_FREE_GB)
    psv.truncate_partial(args.out)
    seen = psv.SeenHashes()
    seen.load([args.out])
    paths = sorted(p for d in args.results_dir for p in d.glob("pair-*/*.csa"))
    written = 0
    next_check = psv.CHECK_INTERVAL
    with psv.open_for_append(args.out) as f:
        for path in paths:
            records = extract_game(path, seen, args.min_ply)
            psv.append_records(f, records)
            written += len(records)
            if written >= next_check:
                psv.check_free_space(args.out.parent, MIN_FREE_GB)
                next_check = written + psv.CHECK_INTERVAL
    print(f"{len(paths)} games, {written} positions written to {args.out}")


if __name__ == "__main__":
    sys.exit(main())
