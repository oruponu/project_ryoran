import random
import unittest

import cshogi

from features import (
    FEATURE_COUNT,
    HAND_MAX,
    HAND_OFFSET,
    active_features,
    board_feature,
    flip_sfen,
    hand_features,
)

HAND_BASE = 2268


class FeaturesTest(unittest.TestCase):
    def test_constants(self):
        self.assertEqual(FEATURE_COUNT, 2344)
        self.assertEqual(HAND_MAX, (18, 4, 4, 4, 4, 2, 2))
        self.assertEqual(HAND_OFFSET, (0, 18, 22, 26, 30, 34, 36))

    def test_startpos_has_40_board_features_per_perspective(self):
        board = cshogi.Board()
        for perspective in (cshogi.BLACK, cshogi.WHITE):
            features = active_features(board, perspective)
            self.assertEqual(len(features), 40)
            self.assertEqual(len(set(features)), 40)
            self.assertTrue(all(0 <= f < 2268 for f in features))

    def test_startpos_is_symmetric(self):
        board = cshogi.Board()
        self.assertEqual(
            sorted(active_features(board, cshogi.BLACK)),
            sorted(active_features(board, cshogi.WHITE)),
        )

    def test_known_indices(self):
        # sente pawn on 7g (file 7, rank 7): sq = 6 * 9 + 6 = 60, kind 0
        self.assertEqual(board_feature(cshogi.BLACK, cshogi.BLACK, 0, 60), 60)
        # same pawn seen by gote: rel 1, sq' = 20
        self.assertEqual(board_feature(cshogi.WHITE, cshogi.BLACK, 0, 60), 14 * 81 + 20)

    def test_kind_mapping_from_cshogi_pieces(self):
        board = cshogi.Board()
        board.set_sfen("b3k4/9/9/9/9/9/9/9/3KG3+R b - 1")
        # sente: king 6i, gold 5i, dragon 1i; gote: bishop 9a, king 5a
        expected = {
            board_feature(cshogi.BLACK, cshogi.BLACK, 7, 5 * 9 + 8),
            board_feature(cshogi.BLACK, cshogi.BLACK, 4, 4 * 9 + 8),
            board_feature(cshogi.BLACK, cshogi.BLACK, 13, 8),
            board_feature(cshogi.BLACK, cshogi.WHITE, 5, 72),
            board_feature(cshogi.BLACK, cshogi.WHITE, 7, 36),
        }
        self.assertEqual(set(active_features(board, cshogi.BLACK)), expected)

    def test_hand_features_are_cumulative_and_capped(self):
        self.assertEqual(hand_features(cshogi.BLACK, cshogi.BLACK, 0, 3), [2268, 2269, 2270])
        self.assertEqual(len(hand_features(cshogi.BLACK, cshogi.BLACK, 0, 19)), 18)
        self.assertEqual(hand_features(cshogi.BLACK, cshogi.BLACK, 0, 0), [])
        self.assertEqual(
            hand_features(cshogi.BLACK, cshogi.WHITE, 6, 2),
            [2268 + 38 + 36, 2268 + 38 + 37],
        )
        self.assertEqual(
            hand_features(cshogi.WHITE, cshogi.WHITE, 5, 1), [2268 + 34]
        )

    def test_hands_in_active_features(self):
        board = cshogi.Board()
        board.set_sfen("4k4/9/9/9/9/9/9/9/4K4 b 2Pr 1")
        black = set(active_features(board, cshogi.BLACK))
        white = set(active_features(board, cshogi.WHITE))
        self.assertTrue({HAND_BASE, HAND_BASE + 1, HAND_BASE + 38 + 36} <= black)
        self.assertTrue({HAND_BASE + 38, HAND_BASE + 39, HAND_BASE + 36} <= white)

    def test_color_flipped_position_gives_same_features(self):
        rng = random.Random(12345)
        sfens = []
        while len(sfens) < 20:
            board = cshogi.Board()
            for _ in range(rng.randrange(10, 120)):
                moves = list(board.legal_moves)
                if not moves or board.is_game_over():
                    break
                board.push(rng.choice(moves))
            sfens.append(board.sfen())
        for sfen in sfens:
            original = cshogi.Board(sfen)
            flipped = cshogi.Board(flip_sfen(sfen))
            self.assertEqual(flipped.turn, 1 - original.turn)
            for perspective in (cshogi.BLACK, cshogi.WHITE):
                self.assertEqual(
                    sorted(active_features(flipped, 1 - perspective)),
                    sorted(active_features(original, perspective)),
                    sfen,
                )

    def test_flip_sfen(self):
        self.assertEqual(
            flip_sfen("4k4/9/9/9/9/9/9/9/4K3L b 2Pr 5"),
            "l3k4/9/9/9/9/9/9/9/4K4 w R2p 5",
        )
        s = "4k4/9/9/9/9/9/9/9/4K3L w R2p 5"
        self.assertEqual(flip_sfen(flip_sfen(s)), s)


if __name__ == "__main__":
    unittest.main()
