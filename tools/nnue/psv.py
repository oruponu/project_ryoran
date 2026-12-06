import os
import shutil
from pathlib import Path

import cshogi
import numpy as np

PSV_DTYPE = cshogi.PackedSfenValue
RECORD_SIZE = PSV_DTYPE.itemsize
CHECK_INTERVAL = 10000


def make_record(board, game_ply, game_result):
    record = np.zeros(1, dtype=PSV_DTYPE)[0:1]
    board.to_psfen(record[0]["sfen"])
    record[0]["gamePly"] = game_ply
    record[0]["game_result"] = game_result
    return record[0]


def read_records(path):
    count = os.path.getsize(path) // RECORD_SIZE
    if count == 0:
        return np.zeros(0, dtype=PSV_DTYPE)
    return np.memmap(path, dtype=PSV_DTYPE, mode="r", shape=(count,))


def truncate_partial(path):
    path = Path(path)
    if path.exists():
        size = path.stat().st_size
        usable = size - size % RECORD_SIZE
        if usable != size:
            with open(path, "r+b") as f:
                f.truncate(usable)


def open_for_append(path):
    truncate_partial(path)
    return open(path, "ab")


def append_records(file, records):
    file.write(np.asarray(records, dtype=PSV_DTYPE).tobytes())
    file.flush()


def free_space_gb(path):
    return shutil.disk_usage(path).free / 1024**3


def check_free_space(path, min_free_gb):
    path = Path(path)
    while not path.exists() and path.parent != path:
        path = path.parent
    free = free_space_gb(path)
    if free < min_free_gb:
        raise SystemExit(f"free space {free:.1f} GB is below {min_free_gb:.1f} GB at {path}")


def record_hash(record):
    board = cshogi.Board()
    board.set_psfen(record["sfen"])
    return board.zobrist_hash()


class SeenHashes:
    def __init__(self):
        self._hashes = set()

    def add(self, hash_value):
        if hash_value in self._hashes:
            return False
        self._hashes.add(hash_value)
        return True

    def __len__(self):
        return len(self._hashes)

    def load(self, paths):
        board = cshogi.Board()
        for path in paths:
            if not Path(path).exists():
                continue
            for record in read_records(path):
                board.set_psfen(record["sfen"])
                self._hashes.add(board.zobrist_hash())
