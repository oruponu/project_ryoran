"""Quantize a trained NnueModel into a net file for the integer evaluator."""

import argparse

import numpy as np

from features import FEATURE_COUNT
from netfile import ACC_LIMIT, BIAS_LIMIT, MAX_ACTIVE_FEATURES, Net, check_bounds, random_net, write_net

OUT_NUM = 600
OUT_DEN = 127 * 64
FT_BIAS_LIMIT = 16383


def round_away(x):
    x = np.asarray(x, dtype=np.float64)
    return np.sign(x) * np.floor(np.abs(x) + 0.5)


def _clamped(x, low, high, stats, name):
    out = np.clip(x, low, high)
    stats[name] = float(np.mean(out != x))
    return out


def _worst(ft_bias, ft_weight):
    top = np.sort(np.abs(ft_weight.astype(np.int64)), axis=0)[-MAX_ACTIVE_FEATURES:].sum(axis=0)
    return np.abs(ft_bias.astype(np.int64)) + top


def _numpy(tensor):
    return tensor.detach().cpu().numpy().astype(np.float64)


def quantize(model, stats=None) -> Net:
    """Clamp/shrink ratios are stored in stats."""
    stats = {} if stats is None else stats
    for name, param in model.named_parameters():
        if not bool(param.isfinite().all()):
            raise ValueError(f"non-finite value in {name}")
    ft_w = _numpy(model.ft.weight)[:FEATURE_COUNT] * 127
    ft_bias = _clamped(round_away(_numpy(model.ft_bias) * 127), -FT_BIAS_LIMIT, FT_BIAS_LIMIT, stats, "ft_bias_clamped")
    ft_bias = ft_bias.astype(np.int16)
    ft_weight = _clamped(round_away(ft_w), -32768, 32767, stats, "ft_weight_clamped").astype(np.int16)

    # Shrink accumulator elements whose worst case could overflow int16.
    shrunk = np.zeros(ft_weight.shape[1], dtype=bool)
    scale = np.ones(ft_weight.shape[1])
    for _ in range(100):
        worst = _worst(ft_bias, ft_weight)
        bad = worst > ACC_LIMIT
        if not bad.any():
            break
        shrunk |= bad
        bias_abs = np.abs(ft_bias.astype(np.int64))
        top = worst - bias_abs
        ratio = np.where(bad, (ACC_LIMIT - bias_abs) / np.maximum(top, 1), 1.0)
        scale *= np.where(bad, np.minimum(ratio, 0.999), 1.0)
        shrunk_weight = np.clip(round_away(ft_w * scale), -32768, 32767)
        ft_weight = np.where(shrunk, shrunk_weight, ft_weight).astype(np.int16)
    if (_worst(ft_bias, ft_weight) > ACC_LIMIT).any():
        raise ValueError("cannot satisfy the accumulator bound")
    stats["ft_columns_shrunk"] = float(shrunk.mean())

    def layer(linear, name):
        w = _clamped(round_away(_numpy(linear.weight) * 64), -128, 127, stats, f"{name}_weight_clamped")
        b = _clamped(
            round_away(_numpy(linear.bias) * 127 * 64), -BIAS_LIMIT, BIAS_LIMIT, stats, f"{name}_bias_clamped"
        )
        return b.astype(np.int32), w.astype(np.int8)

    b1, w1 = layer(model.l1, "l1")
    b2, w2 = layer(model.l2, "l2")
    b3, w3 = layer(model.out, "out")
    net = Net(ft_bias, ft_weight, b1, w1, b2, w2, b3, w3[0], OUT_NUM, OUT_DEN)
    check_bounds(net)
    return net


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", nargs="?", help="checkpoint .pt (omit with --random)")
    parser.add_argument("out")
    parser.add_argument("--random", action="store_true")
    parser.add_argument("--seed", type=int, default=0)
    args = parser.parse_args()
    if args.random:
        if args.source:
            parser.error("--random takes no checkpoint")
        write_net(args.out, random_net(args.seed))
        return
    if not args.source:
        parser.error("checkpoint required")
    import torch

    from model import NnueModel

    model = NnueModel()
    model.load_state_dict(torch.load(args.source, map_location="cpu", weights_only=True))
    stats = {}
    write_net(args.out, quantize(model, stats))
    for name, ratio in stats.items():
        print(f"{name}: {ratio:.4%}")


if __name__ == "__main__":
    main()
