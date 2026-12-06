"""Integer reference evaluator. The C++ engine must match it exactly."""

import argparse

import cshogi
import numpy as np

from features import active_features
from netfile import Net, read_net

INT16 = (-32768, 32767)
INT32 = (-(2**31), 2**31 - 1)
CP_LIMIT = 50000


def _in_range(array, bounds):
    return int(array.min()) >= bounds[0] and int(array.max()) <= bounds[1]


def trace(net: Net, board: cshogi.Board) -> dict:
    def accumulator(perspective):
        acc = net.ft_bias.astype(np.int64) + net.ft_weight[active_features(board, perspective)].astype(
            np.int64
        ).sum(axis=0)
        assert _in_range(acc, INT16)
        return acc

    turn = board.turn
    accs = np.concatenate([accumulator(turn), accumulator(1 - turn)])
    x = np.clip(accs, 0, 127)
    s1 = net.b1.astype(np.int64) + net.w1.astype(np.int64) @ x
    assert _in_range(s1, INT32)
    y1 = np.clip(s1 >> 6, 0, 127)
    s2 = net.b2.astype(np.int64) + net.w2.astype(np.int64) @ y1
    assert _in_range(s2, INT32)
    y2 = np.clip(s2 >> 6, 0, 127)
    out = int(net.b3[0]) + int(net.w3.astype(np.int64) @ y2)
    assert INT32[0] <= out <= INT32[1]
    scaled = out * net.out_num
    # truncate toward zero with integer arithmetic
    cp = abs(scaled) // net.out_den
    if scaled < 0:
        cp = -cp
    return {"acc": accs, "y1": y1, "y2": y2, "cp": max(-CP_LIMIT, min(CP_LIMIT, cp))}


def evaluate(net: Net, board: cshogi.Board) -> int:
    return trace(net, board)["cp"]


def main():
    parser = argparse.ArgumentParser(description="Evaluate SFEN positions with the reference net.")
    parser.add_argument("net")
    parser.add_argument("positions", help="file with one SFEN per line")
    args = parser.parse_args()
    net = read_net(args.net)
    board = cshogi.Board()
    with open(args.positions, encoding="utf-8") as f:
        for line in f:
            sfen = line.strip()
            if not sfen:
                continue
            board.set_sfen(sfen)
            print(f"{sfen}\t{evaluate(net, board)}")


if __name__ == "__main__":
    main()
