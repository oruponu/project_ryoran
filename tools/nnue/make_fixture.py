"""Write the C++ test fixtures: positions, a random net and the reference evaluations."""

import argparse
import random
from pathlib import Path

import cshogi

from netfile import random_net, write_net
from features import active_features
from reference import evaluate

PAWNS_19_SFEN = "4k4/9/9/9/9/9/9/9/4K4 b 19P 1"


def random_positions(seed: int, count: int) -> list[str]:
    rng = random.Random(seed)
    sfens = []
    while len(sfens) < count:
        board = cshogi.Board()
        for _ in range(rng.randrange(10, 150)):
            moves = list(board.legal_moves)
            if not moves or board.is_game_over():
                break
            board.push(rng.choice(moves))
        if board.is_game_over():
            continue
        # keep gote to move in the majority
        gote = sum(x.split()[1] == "w" for x in sfens)
        if board.turn == cshogi.WHITE and gote < count * 11 // 20 or board.turn == cshogi.BLACK and len(sfens) - gote < count * 9 // 20:
            sfens.append(board.sfen())
    return sfens


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    default_out = Path(__file__).resolve().parents[2] / "extension_src" / "test" / "data"
    parser.add_argument("--out", type=Path, default=default_out)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--count", type=int, default=200)
    args = parser.parse_args()

    sfens = random_positions(args.seed, args.count)
    try:
        board = cshogi.Board(PAWNS_19_SFEN)
        if board.sfen().split()[2] == "19P":
            sfens.append(PAWNS_19_SFEN)
        else:
            print("skipped 19-pawn position: cshogi normalizes the hand")
    except Exception as e:
        print(f"skipped 19-pawn position: {e}")

    args.out.mkdir(parents=True, exist_ok=True)
    net = random_net(1)
    (args.out / "nnue_positions.sfen").write_text("\n".join(sfens) + "\n", encoding="utf-8", newline="\n")
    write_net(args.out / "nnue_random.bin", net)
    board = cshogi.Board()
    lines = []
    feature_lines = []
    for sfen in sfens:
        board.set_sfen(sfen)
        lines.append(f"{evaluate(net, board)}")
        columns = [" ".join(map(str, sorted(active_features(board, p)))) for p in (cshogi.BLACK, cshogi.WHITE)]
        feature_lines.append("\t".join([sfen, *columns]))
    (args.out / "nnue_expected.txt").write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")

    (args.out / "nnue_features.txt").write_text("\n".join(feature_lines) + "\n", encoding="utf-8", newline="\n")

    gote = sum(s.split()[1] == "w" for s in sfens)
    hands = sum(s.split()[2] != "-" for s in sfens)
    print(f"{len(sfens)} positions, {gote} gote to move, {hands} with hands")


if __name__ == "__main__":
    main()
