import random
import struct
import tempfile
import unittest
from pathlib import Path

import cshogi
import numpy as np

from features import flip_sfen
from netfile import Net, random_net, read_net, write_net
from reference import evaluate, trace

FIELDS = ("ft_bias", "ft_weight", "b1", "w1", "b2", "w2", "b3", "w3")


def zero_net(b3=0, out_num=1, out_den=1):
    net = random_net(1)
    for name in FIELDS:
        getattr(net, name)[...] = 0
    net.b3[0] = b3
    net.out_num = out_num
    net.out_den = out_den
    return net


def random_sfens(seed, count):
    rng = random.Random(seed)
    sfens = []
    while len(sfens) < count:
        board = cshogi.Board()
        for _ in range(rng.randrange(10, 120)):
            moves = list(board.legal_moves)
            if not moves or board.is_game_over():
                break
            board.push(rng.choice(moves))
        sfens.append(board.sfen())
    return sfens


class ReferenceTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.path = Path(self._tmp.name) / "net.bin"

    def test_roundtrip(self):
        net = random_net(1)
        write_net(self.path, net)
        self.assertEqual(self.path.stat().st_size, 1218372)
        loaded = read_net(self.path)
        for name in FIELDS:
            a, b = getattr(net, name), getattr(loaded, name)
            self.assertEqual(a.dtype, b.dtype, name)
            self.assertEqual(a.shape, b.shape, name)
            self.assertTrue(np.array_equal(a, b), name)
        self.assertEqual((loaded.out_num, loaded.out_den), (1, 16))

    def test_shapes_and_dtypes(self):
        net = random_net(2)
        self.assertEqual(net.ft_bias.shape, (256,))
        self.assertEqual(net.ft_weight.shape, (2344, 256))
        self.assertEqual(net.w1.shape, (32, 512))
        self.assertEqual(net.w2.shape, (32, 32))
        self.assertEqual(net.w3.shape, (32,))
        self.assertEqual(net.b3.shape, (1,))
        self.assertEqual(net.ft_weight.dtype, np.int16)
        self.assertEqual(net.w1.dtype, np.int8)
        self.assertEqual(net.b1.dtype, np.int32)

    def test_rejects_bad_files(self):
        write_net(self.path, random_net(1))
        good = self.path.read_bytes()

        def expect_rejected(data, label):
            self.path.write_bytes(data)
            with self.assertRaises(ValueError, msg=label):
                read_net(self.path)

        expect_rejected(b"XXXX" + good[4:], "magic")
        expect_rejected(good[:4] + struct.pack("<I", 2) + good[8:], "version")
        expect_rejected(good[:8] + struct.pack("<I", 2344 + 1) + good[12:], "feature_count")
        expect_rejected(good[:12] + struct.pack("<I", 128) + good[16:], "ft_size")
        expect_rejected(good[:20] + struct.pack("<I", 16) + good[24:], "l2_size")
        expect_rejected(good[:24] + struct.pack("<ii", 1, 0) + good[32:], "out_den 0")
        expect_rejected(good[:-1], "short")
        expect_rejected(good + b"\0", "long")
        expect_rejected(b"", "empty")

        net = random_net(1)
        net.ft_weight[:, 0] = 32767
        net.ft_bias[0] = 0
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)

        net = random_net(1)
        net.b1[0] = 2**30 + 1
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)

    def test_accepts_boundary_bounds(self):
        net = zero_net()
        net.ft_weight[:157, 0] = 200
        net.ft_bias[0] = 32767 - 157 * 200
        net.b1[0] = 2**30
        net.b2[0] = -(2**30)
        write_net(self.path, net)
        read_net(self.path)
        net.ft_bias[0] += 1
        write_net(self.path, net)
        with self.assertRaises(ValueError):
            read_net(self.path)

    def test_bias_only_net(self):
        net = zero_net(b3=1000, out_num=3, out_den=2)
        for sfen in random_sfens(3, 5):
            self.assertEqual(evaluate(net, cshogi.Board(sfen)), 1500)

    def test_output_is_clamped(self):
        board = cshogi.Board()
        self.assertEqual(evaluate(zero_net(b3=2**30), board), 50000)
        self.assertEqual(evaluate(zero_net(b3=-(2**30)), board), -50000)

    def test_truncation_toward_zero(self):
        self.assertEqual(evaluate(zero_net(b3=-7, out_den=2), cshogi.Board()), -3)
        self.assertEqual(evaluate(zero_net(b3=7, out_den=2), cshogi.Board()), 3)

    def test_arithmetic_shift_and_clamp(self):
        # acc = 100 on both sides, so x[0] = 100
        net = zero_net(b3=0)
        net.ft_bias[:] = 100
        net.w1[0, 0] = 1
        net.b1[0] = -1000  # (-1000 + 100) >> 6 = -15 -> clamp 0
        net.w2[0, 0] = 64
        net.w3[0] = 1
        self.assertEqual(evaluate(net, cshogi.Board()), 0)
        net.b1[0] = 6400 - 100 + 63  # (6363+100) >> 6 = 100
        self.assertEqual(evaluate(net, cshogi.Board()), 100)

    def test_side_to_move_symmetry(self):
        net = random_net(1)
        for sfen in random_sfens(12345, 20):
            self.assertEqual(
                evaluate(net, cshogi.Board(sfen)),
                evaluate(net, cshogi.Board(flip_sfen(sfen))),
                sfen,
            )

    def test_fixture_net_exercises_interior(self):
        net = random_net(1)
        sfens = Path(__file__).resolve().parents[2].joinpath(
            "extension_src", "test", "data", "nnue_positions.sfen"
        ).read_text(encoding="utf-8").splitlines()
        board = cshogi.Board()
        traces = []
        for sfen in filter(None, sfens):
            board.set_sfen(sfen)
            traces.append(trace(net, board))

        def interior(key):
            values = np.concatenate([t[key] for t in traces])
            return float(((values > 0) & (values < 127)).mean())

        for key in ("acc", "y1", "y2"):
            self.assertGreaterEqual(interior(key), 0.3, key)
        cps = np.array([t["cp"] for t in traces])
        self.assertGreaterEqual(float((cps > 0).mean()), 0.3)
        self.assertGreaterEqual(float((cps < 0).mean()), 0.3)
        self.assertGreaterEqual(int(cps.max() - cps.min()), 500)


if __name__ == "__main__":
    unittest.main()
