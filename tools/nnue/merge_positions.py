import argparse
import sys
from pathlib import Path

import numpy as np

import psv

MIN_FREE_GB = 3.0


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument("--in", dest="inputs", nargs="+", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--shuffle", action="store_true")
    parser.add_argument("--seed", type=int, default=0)
    args = parser.parse_args(argv)

    psv.check_free_space(args.out.parent, MIN_FREE_GB)
    seen = psv.SeenHashes()
    kept = []
    for path in args.inputs:
        records = psv.read_records(path)
        keep = np.fromiter((seen.add(psv.record_hash(r)) for r in records), dtype=bool, count=len(records))
        kept.append(np.array(records[keep]))
    merged = np.concatenate(kept) if kept else np.zeros(0, dtype=psv.PSV_DTYPE)
    if args.shuffle:
        np.random.default_rng(args.seed).shuffle(merged)
    psv.check_free_space(args.out.parent, MIN_FREE_GB)
    with open(args.out, "wb") as f:
        psv.append_records(f, merged)
    print(f"{len(merged)} positions written to {args.out}")


if __name__ == "__main__":
    sys.exit(main())
