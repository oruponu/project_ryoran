"""Float NNUE model that mirrors the integer pipeline."""

import cshogi
import torch
from torch import nn

from features import FEATURE_COUNT, active_features
from netfile import FT_SIZE, L1_SIZE, L2_SIZE

OUTPUT_SCALE = 600.0
PAD_INDEX = FEATURE_COUNT


class NnueModel(nn.Module):
    def __init__(self):
        super().__init__()
        self.ft = nn.EmbeddingBag(FEATURE_COUNT + 1, FT_SIZE, mode="sum", padding_idx=PAD_INDEX)
        self.ft_bias = nn.Parameter(torch.zeros(FT_SIZE))
        self.l1 = nn.Linear(2 * FT_SIZE, L1_SIZE)
        self.l2 = nn.Linear(L1_SIZE, L2_SIZE)
        self.out = nn.Linear(L2_SIZE, 1)
        with torch.no_grad():
            self.ft.weight.normal_(0.0, 0.05)
            self.ft.weight[PAD_INDEX] = 0.0

    def forward(self, stm_features, nstm_features):
        """Inputs are long tensors [B, L] padded with PAD_INDEX. Returns [B] = cp / OUTPUT_SCALE."""
        stm = torch.clamp(self.ft(stm_features) + self.ft_bias, 0.0, 1.0)
        nstm = torch.clamp(self.ft(nstm_features) + self.ft_bias, 0.0, 1.0)
        x = torch.cat([stm, nstm], dim=1)
        y1 = torch.clamp(self.l1(x), 0.0, 1.0)
        y2 = torch.clamp(self.l2(y1), 0.0, 1.0)
        return self.out(y2).squeeze(1)


def pad_features(rows):
    length = max(1, max(len(r) for r in rows))
    out = torch.full((len(rows), length), PAD_INDEX, dtype=torch.long)
    for i, row in enumerate(rows):
        out[i, : len(row)] = torch.tensor(row, dtype=torch.long)
    return out


def encode_boards(boards):
    stm, nstm = [], []
    for board in boards:
        stm.append(active_features(board, board.turn))
        nstm.append(active_features(board, 1 - board.turn))
    return pad_features(stm), pad_features(nstm)
