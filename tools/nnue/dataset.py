"""PackedSfenValue dataset: decodes positions with cshogi in the loader workers."""

import bisect

import cshogi
import numpy as np
import torch
from torch.utils.data import IterableDataset, get_worker_info

from features import active_features
from model import flatten_features
from psv import read_records


class PsvDataset(IterableDataset):
    def __init__(self, paths, seed=0, shuffle=True):
        super().__init__()
        self.paths = [str(p) for p in paths]
        self.seed = seed
        self.shuffle = shuffle
        self.epoch = 0
        self.lengths = [len(read_records(p)) for p in self.paths]
        self.total = sum(self.lengths)
        if self.total == 0:
            raise ValueError(f"training data is empty: {', '.join(self.paths)}")

    def set_epoch(self, epoch):
        self.epoch = epoch

    def __len__(self):
        return self.total

    def __iter__(self):
        records = [read_records(p) for p in self.paths]
        starts = np.cumsum([0] + self.lengths)
        order = np.arange(self.total)
        if self.shuffle:
            np.random.default_rng((self.seed, self.epoch)).shuffle(order)
        info = get_worker_info()
        if info is not None:
            order = order[info.id :: info.num_workers]
        board = cshogi.Board()
        for index in order:
            file = bisect.bisect_right(starts, index) - 1
            record = records[file][index - starts[file]]
            board.set_psfen(record["sfen"])
            turn = board.turn
            yield (
                active_features(board, turn),
                active_features(board, 1 - turn),
                float(record["score"]),
                float(record["game_result"]),
            )


def collate(items):
    stm, nstm, score, result = zip(*items)
    return (
        *flatten_features(stm),
        *flatten_features(nstm),
        torch.tensor(score, dtype=torch.float32),
        torch.tensor(result, dtype=torch.float32),
    )
