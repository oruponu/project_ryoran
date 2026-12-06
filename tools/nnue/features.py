"""NNUE input features. Must match the C++ engine exactly."""

import cshogi

BOARD_FEATURE_COUNT = 2 * 14 * 81
HAND_MAX = (18, 4, 4, 4, 4, 2, 2)  # pawn, lance, knight, silver, gold, bishop, rook
HAND_OFFSET = (0, 18, 22, 26, 30, 34, 36)
HAND_PER_SIDE = 38
FEATURE_COUNT = BOARD_FEATURE_COUNT + 2 * HAND_PER_SIDE

# cshogi piece type (piece & 15) -> kind: P, L, N, S, G, B, R, K, +P, +L, +N, +S, +B, +R
_KIND_OF_CSHOGI_TYPE = {
    1: 0, 2: 1, 3: 2, 4: 3, 7: 4, 5: 5, 6: 6, 8: 7,
    9: 8, 10: 9, 11: 10, 12: 11, 13: 12, 14: 13,
}  # fmt: skip


def board_feature(perspective: int, owner: int, kind: int, sq: int) -> int:
    rel = 0 if owner == perspective else 1
    if perspective == cshogi.WHITE:
        sq = 80 - sq
    return (rel * 14 + kind) * 81 + sq


def hand_features(perspective: int, owner: int, hand_type: int, count: int) -> list[int]:
    rel = 0 if owner == perspective else 1
    base = BOARD_FEATURE_COUNT + rel * HAND_PER_SIDE + HAND_OFFSET[hand_type]
    return [base + i for i in range(min(count, HAND_MAX[hand_type]))]


def active_features(board: cshogi.Board, perspective: int) -> list[int]:
    features = []
    for sq, piece in enumerate(board.pieces):
        if piece == 0:
            continue
        owner = cshogi.WHITE if piece >= 17 else cshogi.BLACK
        features.append(board_feature(perspective, owner, _KIND_OF_CSHOGI_TYPE[piece & 15], sq))
    # pieces_in_hand order matches the hand types
    for owner, hand in enumerate(board.pieces_in_hand):
        for hand_type, count in enumerate(hand):
            features.extend(hand_features(perspective, owner, hand_type, count))
    return features


def flip_sfen(sfen: str) -> str:
    """Rotate the board 180 degrees, swap colors and hands, flip the side to move."""
    board, turn, hand, move_number = sfen.split()
    rows = []
    for row in board.split("/"):
        cells = []
        i = 0
        while i < len(row):
            if row[i].isdigit():
                cells.extend(["."] * int(row[i]))
                i += 1
            else:
                promoted = row[i] == "+"
                cells.append(row[i : i + 1 + promoted])
                i += 1 + promoted
        rows.append(cells)
    cells = [c for row in rows for c in row][::-1]
    cells = [c if c == "." else c.swapcase() for c in cells]
    out_rows = []
    for r in range(9):
        out = ""
        empty = 0
        for c in cells[r * 9 : r * 9 + 9]:
            if c == ".":
                empty += 1
                continue
            if empty:
                out += str(empty)
                empty = 0
            out += c
        if empty:
            out += str(empty)
        out_rows.append(out)
    new_hand = "-"
    if hand != "-":
        counts = {}
        i = 0
        while i < len(hand):
            n = 1
            if hand[i].isdigit():
                j = i
                while hand[j].isdigit():
                    j += 1
                n = int(hand[i:j])
                i = j
            counts[hand[i].swapcase()] = n
            i += 1
        order = "RBGSNLPrbgsnlp"
        new_hand = "".join((str(counts[p]) if counts[p] > 1 else "") + p for p in order if p in counts)
    return f"{'/'.join(out_rows)} {'w' if turn == 'b' else 'b'} {new_hand} {move_number}"
