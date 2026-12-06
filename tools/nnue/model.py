"""Float NNUE model that mirrors the integer pipeline."""

import numpy as np
import torch
from torch import nn

from features import FEATURE_COUNT, active_features
from netfile import FT_SIZE, L1_SIZE, L2_SIZE

OUTPUT_SCALE = 600.0


class NnueModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.ft = nn.EmbeddingBag(FEATURE_COUNT, FT_SIZE, mode="sum")
        self.ft_bias = nn.Parameter(torch.zeros(FT_SIZE))
        self.l1 = nn.Linear(2 * FT_SIZE, L1_SIZE)
        self.l2 = nn.Linear(L1_SIZE, L2_SIZE)
        self.out = nn.Linear(L2_SIZE, 1)
        with torch.no_grad():
            self.ft.weight.normal_(0.0, 0.05)

    def forward(self, stm_indices, stm_offsets, nstm_indices, nstm_offsets):
        """Features are flat long tensors with the start offset of each position. Returns [B] = cp / OUTPUT_SCALE."""
        stm = torch.clamp(self.ft(stm_indices, stm_offsets) + self.ft_bias, 0.0, 1.0)
        nstm = torch.clamp(self.ft(nstm_indices, nstm_offsets) + self.ft_bias, 0.0, 1.0)
        x = torch.cat([stm, nstm], dim=1)
        y1 = torch.clamp(self.l1(x), 0.0, 1.0)
        y2 = torch.clamp(self.l2(y1), 0.0, 1.0)
        return self.out(y2).squeeze(1)


def load_checkpoint(path):
    """Drops the padding row that older checkpoints carry."""
    state = torch.load(path, map_location="cpu", weights_only=True)
    if state["ft.weight"].shape[0] == FEATURE_COUNT + 1:
        state["ft.weight"] = state["ft.weight"][:FEATURE_COUNT]
    model = NnueModel()
    model.load_state_dict(state)
    return model


def flatten_features(rows):
    lengths = np.array([len(r) for r in rows], dtype=np.int64)
    offsets = np.zeros(len(rows), dtype=np.int64)
    offsets[1:] = np.cumsum(lengths)[:-1]
    indices = np.fromiter((f for r in rows for f in r), dtype=np.int64, count=int(lengths.sum()))
    return torch.from_numpy(indices), torch.from_numpy(offsets)


def encode_boards(boards):
    stm, nstm = [], []
    for board in boards:
        stm.append(active_features(board, board.turn))
        nstm.append(active_features(board, 1 - board.turn))
    return (*flatten_features(stm), *flatten_features(nstm))
