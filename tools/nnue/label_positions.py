import argparse
import multiprocessing
import multiprocessing.util
import sys
from pathlib import Path

import cshogi
import numpy as np

import psv
from usi_engine import MATE_CP, EngineClosed, EngineTimeout, UsiEngine

MIN_FREE_GB = 3.0
FLUSH_INTERVAL = psv.CHECK_INTERVAL
CHUNK_SIZE = 32

_config = None
_engine = None
_board = None


def _init_worker(config):
    global _config, _board
    _config = config
    _board = cshogi.Board()


def _label_one(raw):
    global _engine
    record = np.frombuffer(raw, dtype=psv.PSV_DTYPE).copy()
    _board.set_psfen(record[0]["sfen"])
    if _engine is None:
        _engine = UsiEngine(_config["engine"], _config["options"], _config["timeout_sec"])
        multiprocessing.util.Finalize(None, _engine.close, exitpriority=10)
    try:
        _engine._send("usinewgame")
        result = _engine.go(_board.sfen(), _config["go"])
    except (EngineTimeout, EngineClosed):
        _engine.restart()
        return None
    if result.is_mate or result.score_cp is None or abs(result.score_cp) >= MATE_CP:
        return None
    try:
        move = _board.move_from_usi(result.bestmove)
    except ValueError:
        return None
    if not _board.is_legal(move):
        return None
    record[0]["score"] = result.score_cp
    record[0]["move"] = cshogi.move16(move)
    return record.tobytes()


def _label_chunk(raws):
    labeled = (_label_one(raw) for raw in raws)
    return [r for r in labeled if r is not None]


def pending_chunks(records, seen, limit):
    board = cshogi.Board()
    chunk = []
    for record in records[:limit]:
        board.set_psfen(record["sfen"])
        if not seen.add(board.zobrist_hash()):
            continue
        chunk.append(record.tobytes())
        if len(chunk) >= CHUNK_SIZE:
            yield chunk
            chunk = []
    if chunk:
        yield chunk


def parse_options(items):
    options = {}
    for item in items:
        name, sep, value = item.partition("=")
        if not sep:
            raise SystemExit(f"--option expects NAME=VALUE, got {item!r}")
        options[name] = value
    return options


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--engine", required=True, type=Path)
    parser.add_argument("--option", action="append", default=[])
    parser.add_argument("--go", required=True)
    parser.add_argument("--workers", type=int, default=1)
    parser.add_argument("--in", dest="inp", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--limit", type=int)
    parser.add_argument("--min-free-gb", type=float, default=MIN_FREE_GB)
    parser.add_argument("--timeout-sec", type=float, default=60.0)
    args = parser.parse_args(argv)

    psv.check_free_space(args.out.parent, args.min_free_gb)
    psv.truncate_partial(args.out)
    seen = psv.SeenHashes()
    seen.load([args.out])
    records = psv.read_records(args.inp)
    config = {
        "engine": str(args.engine.resolve()),
        "options": parse_options(args.option),
        "go": args.go,
        "timeout_sec": args.timeout_sec,
    }

    written = 0
    buffer = []
    context = multiprocessing.get_context("spawn")
    pool = context.Pool(args.workers, _init_worker, (config,))
    try:
        with psv.open_for_append(args.out) as f:
            chunks = pending_chunks(records, seen, args.limit)
            for labeled in pool.imap_unordered(_label_chunk, chunks):
                buffer.extend(labeled)
                if len(buffer) >= FLUSH_INTERVAL:
                    written += flush(f, buffer, args)
                    buffer = []
            written += flush(f, buffer, args)
        pool.close()
        pool.join()
    finally:
        pool.terminate()
    print(f"{written} positions written to {args.out}")


def flush(f, buffer, args):
    if not buffer:
        return 0
    psv.check_free_space(args.out.parent, args.min_free_gb)
    psv.append_records(f, np.frombuffer(b"".join(buffer), dtype=psv.PSV_DTYPE))
    return len(buffer)


if __name__ == "__main__":
    sys.exit(main())
