"""Compare the reference evaluator with the engine's USI eval command."""

import argparse
import sys
from pathlib import Path

import cshogi

from netfile import read_net
from reference import evaluate
from usi_engine import EngineClosed, EngineTimeout, UsiEngine

EVAL_PREFIX = "info string eval "
HAND_PIECES = "PLNSGBR"
# The engine's from_sfen rejects a hand count above this
MAX_HAND_COUNT = 18
MAX_REPORTED = 20


def has_legal_hands(sfen):
    """The fixture has a 19-pawn hand, which the engine rejects."""
    hands = sfen.split()[2]
    if hands == "-":
        return True
    digits = ""
    legal = True
    for ch in hands:
        if ch.isdigit():
            digits += ch
        elif ch.upper() in HAND_PIECES:
            if int(digits or 1) > MAX_HAND_COUNT:
                legal = False
            digits = ""
        else:
            raise ValueError(f"unexpected hand character {ch!r} in {sfen}")
    if digits:
        raise ValueError(f"hand count without a piece in {sfen}")
    return legal


def engine_evals(engine, zobrist, net_path, sfens, timeout_sec):
    paths = [Path(zobrist).resolve(), Path(net_path).resolve()]
    with UsiEngine(Path(engine).resolve(), {}, timeout_sec, args=paths) as proc:
        for sfen in sfens:
            line = proc.eval_sfen(sfen)
            if not line.startswith(EVAL_PREFIX):
                raise RuntimeError(f"unexpected engine output for {sfen}: {line!r}")
            yield int(line[len(EVAL_PREFIX) :])


def main(argv=None):
    parser = argparse.ArgumentParser(description="Check that the engine matches the reference evaluator.")
    parser.add_argument("net")
    parser.add_argument("positions", help="file with one SFEN per line")
    parser.add_argument("--engine", required=True, help="path to shogi_usi")
    parser.add_argument("--zobrist", help="default: zobrist_params.bin next to the engine")
    parser.add_argument("--engine-net", help="net given to the engine (default: NET)")
    parser.add_argument("--timeout-sec", type=float, default=30, help="deadline for each engine response")
    args = parser.parse_args(argv)

    engine = Path(args.engine)
    zobrist = args.zobrist or engine.parent / "zobrist_params.bin"
    net = read_net(args.net)
    with open(args.positions, encoding="utf-8") as f:
        all_sfens = [line.strip() for line in f if line.strip()]
    sfens = [sfen for sfen in all_sfens if has_legal_hands(sfen)]
    if len(sfens) < len(all_sfens):
        print(f"skipped {len(all_sfens) - len(sfens)} positions the engine cannot load")

    if not sfens:
        print("no positions to compare: every position was skipped or the file is empty")
        return 1

    board = cshogi.Board()
    mismatches = []
    try:
        for sfen, actual in zip(sfens, engine_evals(engine, zobrist, args.engine_net or args.net, sfens, args.timeout_sec)):
            board.set_sfen(sfen)
            expected = evaluate(net, board)
            if expected != actual:
                mismatches.append((sfen, expected, actual))
    except EngineTimeout:
        print(f"engine did not respond within {args.timeout_sec} s", file=sys.stderr)
        return 1
    except EngineClosed:
        print("engine closed unexpectedly", file=sys.stderr)
        return 1

    for sfen, expected, actual in mismatches[:MAX_REPORTED]:
        print(f"MISMATCH reference={expected} engine={actual} {sfen}")
    if mismatches:
        print(f"{len(mismatches)} of {len(sfens)} positions differ")
        return 1
    print(f"OK: {len(sfens)} positions match")
    return 0


if __name__ == "__main__":
    sys.exit(main())
