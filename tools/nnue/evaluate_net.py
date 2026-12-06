"""Compare a quantized net (and optionally its float checkpoint) with the teacher scores of a PSV file."""

import argparse

import cshogi
import numpy as np

from netfile import read_net
from psv import read_records
from reference import evaluate

SMALL_CP = 50
CHUNK = 4096


def load_positions(path, limit=None):
    """Boards and teacher scores; with limit, that many positions spread evenly over the file."""
    records = read_records(path)
    if len(records) == 0:
        raise ValueError(f"no positions in {path}")
    indices = np.arange(len(records))
    if limit is not None and limit < len(records):
        indices = np.unique(np.linspace(0, len(records) - 1, limit).astype(np.int64))
    board = cshogi.Board()
    boards = []
    for index in indices:
        board.set_psfen(records[index]["sfen"])
        boards.append(board.copy())
    return boards, records["score"][indices].astype(np.int64)


def load_checkpoint(path):
    from model import load_checkpoint

    model = load_checkpoint(path)
    model.eval()
    return model


def float_scores(model, boards):
    import torch

    from model import OUTPUT_SCALE, encode_boards

    out = []
    with torch.no_grad():
        for start in range(0, len(boards), CHUNK):
            out.append(model(*encode_boards(boards[start : start + CHUNK])).numpy().astype(np.float64) * OUTPUT_SCALE)
    return np.concatenate(out)


def score_metrics(pred, teacher):
    rounded = np.round(pred)
    agree = np.where(teacher == 0, rounded == 0, np.sign(rounded) == np.sign(teacher))
    big = np.abs(teacher) >= SMALL_CP
    return {
        "sign_agreement": float(agree.mean()),
        "sign_agreement_big": float(agree[big].mean()) if big.any() else float("nan"),
        "median_abs_error": float(np.median(np.abs(pred - teacher))),
    }


def evaluate_positions(net, boards, teacher, float_cp=None):
    quantized = np.array([evaluate(net, board) for board in boards], dtype=np.int64)
    metrics = {
        "positions": len(boards),
        "big_positions": int((np.abs(teacher) >= SMALL_CP).sum()),
        "quantized": score_metrics(quantized, teacher),
    }
    if float_cp is not None:
        diff = quantized - float_cp
        metrics["float"] = score_metrics(float_cp, teacher)
        metrics["quantized_vs_float_median"] = float(np.median(np.abs(diff)))
        metrics["quantized_vs_float_mean"] = float(diff.mean())
    return metrics


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("net")
    parser.add_argument("data", metavar="DATA.psv")
    parser.add_argument("--checkpoint", help="float checkpoint .pt the net was exported from")
    parser.add_argument("--limit", type=int, help="evaluate this many positions spread over the file")
    args = parser.parse_args(argv)

    boards, teacher = load_positions(args.data, args.limit)
    float_cp = float_scores(load_checkpoint(args.checkpoint), boards) if args.checkpoint else None
    metrics = evaluate_positions(read_net(args.net), boards, teacher, float_cp)
    print(f"positions {metrics['positions']}, |teacher| >= {SMALL_CP}: {metrics['big_positions']}")
    for name in ("quantized", "float"):
        if name in metrics:
            m = metrics[name]
            print(
                f"{name}: sign agreement all {m['sign_agreement']:.4f}, "
                f"|teacher|>={SMALL_CP} {m['sign_agreement_big']:.4f}; "
                f"median |pred - teacher| {m['median_abs_error']:.1f} cp"
            )
    if float_cp is not None:
        print(
            f"quantized - float: median |d| {metrics['quantized_vs_float_median']:.2f} cp, "
            f"mean d {metrics['quantized_vs_float_mean']:+.2f}"
        )


if __name__ == "__main__":
    main()
