import argparse
import random
import sys
from pathlib import Path

import cshogi

import psv
from usi_engine import EngineClosed, EngineTimeout, UsiEngine

MIN_FREE_GB = 3.0
MAX_PLIES = 256


def random_prefix(seed, plies):
    rng = random.Random(seed)
    count = rng.randint(plies[0], plies[1])
    board = cshogi.Board()
    moves = []
    for _ in range(count):
        legal = list(board.legal_moves)
        if not legal or board.is_draw():
            break
        move = legal[rng.randrange(len(legal))]
        moves.append(cshogi.move_to_usi(move))
        board.push(move)
    return moves


def terminal_result_for_black(board):
    repetition = board.is_draw()
    if repetition == cshogi.REPETITION_WIN:
        return 1 if board.turn == cshogi.BLACK else -1
    if repetition == cshogi.REPETITION_LOSE:
        return -1 if board.turn == cshogi.BLACK else 1
    if repetition != cshogi.NOT_REPETITION:
        return 0
    if board.is_game_over():
        return -1 if board.turn == cshogi.BLACK else 1
    return None


def play_game(engine, seed, plies, go_command, seen):
    board = cshogi.Board()
    for usi in random_prefix(seed, plies):
        board.push_usi(usi)
    if terminal_result_for_black(board) is not None:
        return None
    pending = []
    black_result = 0
    while True:
        result = terminal_result_for_black(board)
        if result is not None:
            black_result = result
            break
        ply = board.move_number - 1
        if ply >= MAX_PLIES:
            break
        if not board.is_check():
            pending.append((board.zobrist_hash(), ply, board.sfen()))
        search = engine.go(board.sfen(), go_command)
        if search.bestmove == "resign":
            black_result = -1 if board.turn == cshogi.BLACK else 1
            break
        if search.bestmove == "win":
            break
        move = board.move_from_usi(search.bestmove)
        if not board.is_legal(move):
            raise ValueError(f"illegal bestmove {search.bestmove} in {board.sfen()}")
        board.push(move)
    records = []
    scratch = cshogi.Board()
    for hash_value, ply, sfen in pending:
        if seen.add(hash_value):
            scratch.set_sfen(sfen)
            result = black_result if scratch.turn == cshogi.BLACK else -black_result
            records.append(psv.make_record(scratch, ply, result))
    return records


def parse_options(items):
    options = {}
    for item in items:
        name, _, value = item.partition("=")
        options[name] = value
    return options


def main(argv=None):
    parser = argparse.ArgumentParser(description="Generate positions from engine games with random openings")
    parser.add_argument("--engine", required=True)
    parser.add_argument("--option", nargs="+", action="extend", default=[], metavar="NAME=VALUE")
    parser.add_argument("--games", type=int, required=True)
    parser.add_argument("--random-plies", type=int, nargs=2, default=[8, 16], metavar=("MIN", "MAX"))
    parser.add_argument("--go", default="go nodes 20000")
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument("--timeout-sec", type=float, default=60.0)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--existing", nargs="*", type=Path, default=[])
    args = parser.parse_args(argv)

    psv.check_free_space(args.out.parent, MIN_FREE_GB)
    psv.truncate_partial(args.out)
    seen = psv.SeenHashes()
    seen.load([args.out, *args.existing])
    played = discarded = written = 0
    next_check = psv.CHECK_INTERVAL
    with UsiEngine(args.engine, parse_options(args.option), args.timeout_sec) as engine, psv.open_for_append(
        args.out
    ) as f:
        for index in range(args.games):
            try:
                records = play_game(
                    engine, args.seed * 1_000_003 + index, tuple(args.random_plies), args.go, seen
                )
            except (EngineTimeout, EngineClosed, ValueError) as e:
                print(f"game {index} discarded: {e}", file=sys.stderr)
                engine.restart()
                records = None
            if records is None:
                discarded += 1
                continue
            played += 1
            psv.append_records(f, records)
            written += len(records)
            if written >= next_check:
                psv.check_free_space(args.out.parent, MIN_FREE_GB)
                next_check = written + psv.CHECK_INTERVAL
    print(f"{played} games, {discarded} discarded, {written} positions written to {args.out}")


if __name__ == "__main__":
    sys.exit(main())
