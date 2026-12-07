"""Check that a USI engine avoids known bad moves in regression positions."""

import argparse
import sys
from dataclasses import dataclass
from pathlib import Path

import cshogi

from usi_engine import EngineClosed, EngineTimeout, UsiEngine

DEFAULT_POSITIONS = Path(__file__).with_name("regression_positions.txt")
REQUIRED = "必須"
REFERENCE = "参考"
TIMEOUT_MARGIN_SEC = 5.0


@dataclass(frozen=True)
class Entry:
    name: str
    position: str
    forbidden: list
    required: bool


def load_positions(path):
    entries = []
    with open(path, encoding="utf-8") as f:
        for number, line in enumerate(f, 1):
            line = line.rstrip("\r\n")
            if not line.strip():
                continue
            fields = line.split("\t")
            if len(fields) != 4:
                raise ValueError(f"{path}:{number}: expected 4 tab-separated fields")
            name, position, forbidden, kind = fields
            if kind not in (REQUIRED, REFERENCE):
                raise ValueError(f"{path}:{number}: last field must be {REQUIRED} or {REFERENCE}")
            entries.append(Entry(name, position, forbidden.split(), kind == REQUIRED))
    return entries


def board_from_position(position):
    tokens = position.split()
    board = cshogi.Board()
    if tokens[0] == "sfen":
        board.set_sfen(" ".join(tokens[1:5]))
        rest = tokens[5:]
    elif tokens[0] == "startpos":
        rest = tokens[1:]
    else:
        raise ValueError(f"unknown position: {position}")
    if rest:
        if rest[0] != "moves":
            raise ValueError(f"unexpected token {rest[0]!r} in position")
        for usi in rest[1:]:
            move = board.move_from_usi(usi)
            if not board.is_legal(move):
                raise ValueError(f"illegal move {usi} in position")
            board.push(move)
    return board


def is_legal_usi(board, usi):
    try:
        move = board.move_from_usi(usi)
    except (ValueError, IndexError):
        return False
    return move != 0 and board.is_legal(move)


class Runner:
    def __init__(self, path, byoyomi, timeout_sec):
        self.path = str(Path(path).resolve())
        self.go_command = f"go byoyomi {byoyomi}"
        self.timeout_sec = timeout_sec
        self.engine = None

    def search(self, position):
        try:
            if self.engine is None:
                self.engine = UsiEngine(self.path, {}, self.timeout_sec)
            self.engine.new_game()
            return self.engine.go(position, self.go_command).bestmove, None
        except EngineTimeout:
            anomaly = "timeout"
        except EngineClosed:
            anomaly = "engine closed"
        except (OSError, ValueError) as e:
            anomaly = f"engine failed: {e}"
        self.close()
        return None, anomaly

    def close(self):
        engine, self.engine = self.engine, None
        if engine is not None:
            engine.close()


def judge(board, entry, bestmove):
    """Return (is_bad, anomaly) for one answer."""
    if bestmove == "resign":
        return False, "resign"
    if not is_legal_usi(board, bestmove):
        return False, f"illegal move {bestmove}"
    return bestmove in entry.forbidden, None


def main(argv=None):
    parser = argparse.ArgumentParser(description="Check an engine against regression positions.")
    parser.add_argument("--engine", required=True)
    parser.add_argument("--positions", type=Path, default=DEFAULT_POSITIONS)
    parser.add_argument("--byoyomi", type=int, default=1000)
    parser.add_argument("--repeat", type=int, default=5)
    parser.add_argument("--timeout-sec", type=float)
    args = parser.parse_args(argv)

    timeout_sec = args.timeout_sec or args.byoyomi / 1000 + TIMEOUT_MARGIN_SEC
    if args.repeat < 1:
        print("--repeat must be at least 1", file=sys.stderr)
        return 2
    entries = load_positions(args.positions)
    if not any(e.required for e in entries):
        print(f"no {REQUIRED} case in {args.positions}", file=sys.stderr)
        return 2
    failed = False
    runner = Runner(args.engine, args.byoyomi, timeout_sec)
    try:
        for entry in entries:
            board = board_from_position(entry.position)
            bad = 0
            anomalies = []
            for _ in range(args.repeat):
                bestmove, anomaly = runner.search(entry.position)
                if anomaly is None:
                    is_bad, anomaly = judge(board, entry, bestmove)
                    bad += is_bad
                if anomaly is not None:
                    anomalies.append(anomaly)
            kind = REQUIRED if entry.required else REFERENCE
            line = f"{entry.name} [{kind}]: bad {bad}/{args.repeat}, anomalies {len(anomalies)}"
            if anomalies:
                line += f" ({', '.join(sorted(set(anomalies)))})"
            print(line)
            if anomalies or (entry.required and bad):
                failed = True
    finally:
        runner.close()
    print("FAIL" if failed else "OK")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
