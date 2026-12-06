import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import cshogi
import numpy as np

import evaluate_net
from features import FEATURE_COUNT
from netfile import FT_SIZE, L1_SIZE, L2_SIZE, Net, write_net
from psv import append_records, make_record

try:
    import torch

    HAS_TORCH = True
except ImportError:
    HAS_TORCH = False

if HAS_TORCH:
    import export
    from model import NnueModel

HERE = Path(__file__).parent
SCORES = [-200, -30, 0, 10, 40, 120, 600, 900]


def constant_net(b3):
    return Net(
        np.zeros(FT_SIZE, np.int16), np.zeros((FEATURE_COUNT, FT_SIZE), np.int16),
        np.zeros(L1_SIZE, np.int32), np.zeros((L1_SIZE, 2 * FT_SIZE), np.int8),
        np.zeros(L2_SIZE, np.int32), np.zeros((L2_SIZE, L1_SIZE), np.int8),
        np.array([b3], np.int32), np.zeros(L2_SIZE, np.int8), 600, 8128,
    )  # fmt: skip


def write_fixture(path):
    board = cshogi.Board()
    moves = ["7g7f", "3c3d", "2g2f", "8c8d", "2f2e", "8d8e", "6i7h", "4a3b"]
    with open(path, "wb") as f:
        for ply, (move, score) in enumerate(zip(moves, SCORES)):
            record = make_record(board, ply, 0)
            record["score"] = score
            append_records(f, np.array([record]))
            board.push_usi(move)


class EvaluateNetTest(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)
        self.psv = self.tmp / "val.psv"
        write_fixture(self.psv)
        self.net = self.tmp / "net.bin"
        # 4064 * 600 / 8128 = 300 cp for every position
        write_net(self.net, constant_net(4064))

    def test_teacher_metrics(self):
        boards, teacher = evaluate_net.load_positions(self.psv)
        self.assertEqual(teacher.tolist(), SCORES)
        metrics = evaluate_net.evaluate_positions(evaluate_net.read_net(self.net), boards, teacher)
        self.assertEqual(metrics["positions"], 8)
        self.assertEqual(metrics["big_positions"], 4)
        quantized = metrics["quantized"]
        self.assertAlmostEqual(quantized["sign_agreement"], 5 / 8)
        self.assertAlmostEqual(quantized["sign_agreement_big"], 3 / 4)
        self.assertAlmostEqual(quantized["median_abs_error"], 300.0)
        self.assertNotIn("float", metrics)

    def test_teacher_zero_needs_prediction_zero(self):
        teacher = np.array([0, 0, 50])
        pred = np.array([0, 3, 70])
        self.assertAlmostEqual(evaluate_net.score_metrics(pred, teacher)["sign_agreement"], 2 / 3)

    def test_limit_spreads_positions(self):
        _, teacher = evaluate_net.load_positions(self.psv, limit=3)
        self.assertEqual(teacher.tolist(), [SCORES[0], SCORES[3], SCORES[7]])

    def test_cli_without_checkpoint(self):
        result = subprocess.run(
            [sys.executable, str(HERE / "evaluate_net.py"), str(self.net), str(self.psv)],
            check=True,
            cwd=HERE,
            capture_output=True,
            text=True,
        )
        self.assertIn("quantized: sign agreement all 0.6250, |teacher|>=50 0.7500", result.stdout)
        self.assertNotIn("float", result.stdout)

    @unittest.skipUnless(HAS_TORCH, "torch is not installed")
    def test_float_and_quantized(self):
        model = NnueModel()
        with torch.no_grad():
            for p in model.parameters():
                p.zero_()
            model.out.bias[0] = 300.5 / 600
        checkpoint = self.tmp / "model.pt"
        torch.save(model.state_dict(), checkpoint)
        # b3 = round(300.5 / 600 * 8128) = 4071 -> trunc(4071 * 600 / 8128) = 300
        net = export.quantize(model)
        self.assertEqual(int(net.b3[0]), 4071)
        write_net(self.net, net)

        boards, teacher = evaluate_net.load_positions(self.psv)
        float_cp = evaluate_net.float_scores(evaluate_net.load_checkpoint(checkpoint), boards)
        metrics = evaluate_net.evaluate_positions(evaluate_net.read_net(self.net), boards, teacher, float_cp)
        self.assertAlmostEqual(metrics["float"]["sign_agreement"], 5 / 8)
        self.assertAlmostEqual(metrics["float"]["median_abs_error"], 300.0, places=3)
        self.assertAlmostEqual(metrics["quantized_vs_float_median"], 0.5, places=3)
        self.assertAlmostEqual(metrics["quantized_vs_float_mean"], -0.5, places=3)

        result = subprocess.run(
            [
                sys.executable, str(HERE / "evaluate_net.py"), str(self.net), str(self.psv),
                "--checkpoint", str(checkpoint),
            ],  # fmt: skip
            check=True,
            cwd=HERE,
            capture_output=True,
            text=True,
        )
        self.assertIn("float: sign agreement all 0.6250", result.stdout)
        self.assertIn("quantized - float: median |d| 0.50 cp, mean d -0.50", result.stdout)


if __name__ == "__main__":
    unittest.main()
