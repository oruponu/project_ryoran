import random
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import cshogi
import numpy as np

from netfile import random_net, read_net, write_net
from psv import append_records, make_record, read_records
from reference import evaluate

try:
    import torch

    HAS_TORCH = True
except ImportError:
    HAS_TORCH = False

if HAS_TORCH:
    import export
    import train
    from dataset import PsvDataset
    from features import FEATURE_COUNT, active_features
    from model import OUTPUT_SCALE, NnueModel, encode_boards, load_checkpoint

HERE = Path(__file__).parent
OVERFIT_SEEDS = (0, 1, 2)
PIECE_VALUE = {1: 100, 2: 300, 3: 400, 4: 500, 7: 600, 5: 800, 6: 1000, 9: 700, 10: 600, 11: 600, 12: 600, 13: 1100, 14: 1300}


def material_score(board):
    total = 0
    for piece in board.pieces:
        if piece == 0 or piece & 15 == 8:
            continue
        value = PIECE_VALUE[piece & 15]
        mine = (piece >= 17) == (board.turn == cshogi.WHITE)
        total += value if mine else -value
    return max(-2000, min(2000, total))


def make_psv(path, count, seed, results=False):
    rng = random.Random(seed)
    boards = []
    with open(path, "wb") as f:
        while len(boards) < count:
            board = cshogi.Board()
            for _ in range(rng.randrange(10, 100)):
                moves = list(board.legal_moves)
                if not moves or board.is_game_over():
                    break
                board.push(rng.choice(moves))
            record = make_record(board, len(boards), (-1, 0, 1)[len(boards) % 3] if results else 0)
            record["score"] = material_score(board)
            append_records(f, np.array([record]))
            boards.append(board.copy())
    return boards


def set_zero(model):
    with torch.no_grad():
        for p in model.parameters():
            p.zero_()


@unittest.skipUnless(HAS_TORCH, "torch is not installed")
class TrainTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory()
        cls.psv = Path(cls._tmp.name) / "tiny.psv"
        cls.boards = make_psv(cls.psv, 256, 1)
        dataset = PsvDataset([cls.psv], shuffle=False)
        loader = train.make_loader(dataset, 256, 0)
        batch = next(iter(loader))
        # The overfit result depends on the platform and the thread count, so train several seeds on one thread.
        threads = torch.get_num_threads()
        torch.set_num_threads(1)
        cls.models, cls.losses = [], []
        try:
            for seed in OVERFIT_SEEDS:
                torch.manual_seed(seed)
                model = NnueModel()
                optimizer = torch.optim.Adam(model.parameters(), lr=1e-2)
                losses = []
                for _ in range(200):
                    loss = train.compute_loss(model, batch)
                    optimizer.zero_grad()
                    loss.backward()
                    optimizer.step()
                    losses.append(loss.item())
                cls.models.append(model)
                cls.losses.append(losses)
        finally:
            torch.set_num_threads(threads)

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def test_overfits_tiny_data(self):
        for losses in self.losses:
            self.assertLess(losses[-1], 0.1 * losses[0])

    def quantization_errors(self, model, calibration_boards=None):
        stats = {}
        net = export.quantize(model, stats, calibration_boards)
        path = Path(self._tmp.name) / "net.bin"
        write_net(path, net)
        net = read_net(path)
        with torch.no_grad():
            expected = model(*encode_boards(self.boards)).numpy() * OUTPUT_SCALE
        return np.array([evaluate(net, b) - e for b, e in zip(self.boards, expected)]), stats

    def test_quantized_net_tracks_float_model(self):
        medians = []
        for seed, model in zip(OVERFIT_SEEDS, self.models):
            raw, _ = self.quantization_errors(model)
            errors, stats = self.quantization_errors(model, self.boards)
            print(
                f"\nseed {seed}: quantization error median {np.median(np.abs(raw)):.2f} cp (mean {raw.mean():+.2f}), "
                f"calibrated median {np.median(np.abs(errors)):.2f} cp (mean {errors.mean():+.2f}), stats {stats}"
            )
            self.assertLess(abs(stats["calibration_offset_after_cp"]), 1.0)
            self.assertLess(abs(errors.mean()), 1.0)
            medians.append(np.median(np.abs(errors)))
        self.assertLess(max(medians), 20)

    def test_quantize_known_model(self):
        model = NnueModel()
        set_zero(model)
        with torch.no_grad():
            model.out.bias[0] = 0.5
        net = export.quantize(model)
        self.assertEqual(int(net.b3[0]), 4064)
        self.assertEqual((net.out_num, net.out_den), (600, 8128))
        board = cshogi.Board()
        self.assertEqual(evaluate(net, board), 300)

    def test_quantize_rounding_and_ranges(self):
        model = NnueModel()
        set_zero(model)
        # +-1/128 * 64 is exactly +-0.5
        for value, expected in ((1 / 128, 1), (-1 / 128, -1)):
            with torch.no_grad():
                model.out.weight[0, 0] = value
            self.assertEqual(int(export.quantize(model).w3[0]), expected)
        with torch.no_grad():
            model.out.weight[0, 0] = 0.0
        with torch.no_grad():
            model.out.bias[0] = 0.0
            model.ft_bias[0] = 300.0
            model.l1.bias[0] = 1e9
        net = export.quantize(model)
        self.assertEqual(int(net.ft_bias[0]), 16383)
        self.assertEqual(int(net.b1[0]), 2**30)

        set_zero(model)
        with torch.no_grad():
            model.ft.weight[:2344, 5] = 100.0
            model.ft.weight[:2344, 6] = 0.01
        stats = {}
        net = export.quantize(model, stats)
        self.assertTrue((net.ft_weight[:, 6] == 1).all())
        self.assertTrue((net.ft_weight[:, 7] == 0).all())
        path = Path(self._tmp.name) / "big.bin"
        write_net(path, net)
        read_net(path)
        column = np.abs(net.ft_weight[:, 5].astype(np.int64))
        self.assertLessEqual(abs(int(net.ft_bias[5])) + np.sort(column)[-157:].sum(), 32767)
        self.assertGreater(stats["ft_columns_shrunk"], 0)

    def test_non_finite_weight_is_an_error(self):
        for bad in (float("nan"), float("inf")):
            model = NnueModel()
            with torch.no_grad():
                model.l2.weight[0, 0] = bad
            with self.assertRaisesRegex(ValueError, "non-finite"):
                export.quantize(model)

    def test_dataset_batch_matches_encode_boards(self):
        path = Path(self._tmp.name) / "labeled.psv"
        boards = make_psv(path, 40, 7, results=True)
        records = read_records(path)
        scores = [int(r["score"]) for r in records]
        results = [int(r["game_result"]) for r in records]
        gote = [b.turn == cshogi.WHITE for b in boards]
        self.assertTrue(any(gote) and any(s != 0 for s, g in zip(scores, gote) if g))
        loader = train.make_loader(PsvDataset([path], shuffle=False), 40, 0)
        *features, score, result = next(iter(loader))
        expected = encode_boards(boards)
        self.assertEqual(len(features), len(expected))
        for actual, wanted in zip(features, expected):
            self.assertTrue(torch.equal(actual, wanted))
        self.assertEqual(score.tolist(), [float(s) for s in scores])
        self.assertEqual(result.tolist(), [float(r) for r in results])

    def test_feature_transformer_has_no_padding_row(self):
        model = NnueModel()
        self.assertEqual(tuple(model.ft.weight.shape), (FEATURE_COUNT, 256))
        self.assertIsNone(model.ft.padding_idx)

    def test_forward_sums_active_feature_rows(self):
        torch.manual_seed(5)
        model = NnueModel()
        with torch.no_grad():
            model.ft_bias.normal_(0.3, 0.1)
        boards = self.boards[:8]
        with torch.no_grad():
            actual = model(*encode_boards(boards))
            for board, value in zip(boards, actual):
                halves = []
                for perspective in (board.turn, 1 - board.turn):
                    rows = model.ft.weight[active_features(board, perspective)]
                    halves.append(torch.clamp(rows.sum(0) + model.ft_bias, 0.0, 1.0))
                y1 = torch.clamp(model.l1(torch.cat(halves)), 0.0, 1.0)
                y2 = torch.clamp(model.l2(y1), 0.0, 1.0)
                self.assertAlmostEqual(value.item(), model.out(y2).item(), places=5)

    def test_checkpoint_with_padding_row_loads(self):
        torch.manual_seed(6)
        model = NnueModel()
        state = model.state_dict()
        state["ft.weight"] = torch.cat([state["ft.weight"], torch.zeros(1, 256)])
        path = Path(self._tmp.name) / "padded.pt"
        torch.save(state, path)
        loaded = load_checkpoint(path)
        features = encode_boards(self.boards[:8])
        with torch.no_grad():
            self.assertTrue(torch.equal(loaded(*features), model(*features)))

    def test_empty_data_is_an_error(self):
        empty = Path(self._tmp.name) / "empty.psv"
        empty.write_bytes(b"")
        with self.assertRaisesRegex(ValueError, "empty"):
            PsvDataset([empty])

    def test_dataset_reshuffles_each_epoch(self):
        dataset = PsvDataset([self.psv], seed=3)
        dataset.set_epoch(1)
        first = [item[2] for item in dataset]
        dataset.set_epoch(2)
        second = [item[2] for item in dataset]
        self.assertEqual(sorted(first), sorted(second))
        self.assertNotEqual(first, second)


@unittest.skipUnless(HAS_TORCH, "torch is not installed")
class TrainCliTest(unittest.TestCase):
    def test_writes_checkpoints_and_decays_lr(self):
        with tempfile.TemporaryDirectory() as tmp:
            data = Path(tmp) / "train.psv"
            val = Path(tmp) / "val.psv"
            make_psv(data, 64, 2)
            make_psv(val, 16, 3)
            out = Path(tmp) / "out"
            result = subprocess.run(
                [
                    sys.executable, str(HERE / "train.py"), "--data", str(data), "--val", str(val),
                    "--out", str(out), "--epochs", "2", "--batch-size", "32", "--lr", "1e-3",
                    "--lr-decay", "0.5", "--device", "cpu", "--workers", "0",
                ],  # fmt: skip
                check=True,
                cwd=HERE,
                capture_output=True,
                text=True,
            )
            lines = result.stdout.splitlines()
            self.assertEqual(len(lines), 2)
            self.assertIn("lr 1.00e-03", lines[0])
            self.assertIn("lr 5.00e-04", lines[1])
            self.assertTrue((out / "epoch-001.pt").exists())
            self.assertTrue((out / "epoch-002.pt").exists())

            net = Path(tmp) / "net.bin"
            result = subprocess.run(
                [
                    sys.executable, str(HERE / "export.py"), str(out / "epoch-002.pt"), str(net),
                    "--calibrate", str(data), "--calibrate-count", "16",
                ],  # fmt: skip
                check=True,
                cwd=HERE,
                capture_output=True,
                text=True,
            )
            after = [line for line in result.stdout.splitlines() if line.startswith("calibration_offset_after_cp")]
            self.assertEqual(len(after), 1)
            self.assertLess(abs(float(after[0].split(":")[1])), 1.0)
            read_net(net)


class ExportCliTest(unittest.TestCase):
    def test_random_export_matches_random_net(self):
        with tempfile.TemporaryDirectory() as tmp:
            cli = Path(tmp) / "cli.bin"
            ref = Path(tmp) / "ref.bin"
            subprocess.run(
                [sys.executable, str(HERE / "export.py"), "--random", "--seed", "1", str(cli)],
                check=True,
                cwd=HERE,
            )
            write_net(ref, random_net(1))
            self.assertEqual(cli.read_bytes(), ref.read_bytes())


if __name__ == "__main__":
    unittest.main()
