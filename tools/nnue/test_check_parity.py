import contextlib
import io
import os
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

from check_parity import has_legal_hands, main

REPO = Path(__file__).resolve().parents[2]
ENGINE = Path(os.environ.get("SHOGI_USI", REPO / "extension_src" / "build" / "test" / "shogi_usi.exe"))
DATA = REPO / "extension_src" / "test" / "data"
POSITION_COUNT = 200


@unittest.skipUnless(ENGINE.exists(), f"{ENGINE} is not built")
class CheckParityTest(unittest.TestCase):
    def positions_file(self, directory, lines=None):
        if lines is None:
            lines = (DATA / "nnue_positions.sfen").read_text(encoding="utf-8").splitlines()[:POSITION_COUNT]
        path = Path(directory) / "positions.sfen"
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return path

    def test_parity_on_fixture(self):
        with tempfile.TemporaryDirectory() as tmp:
            positions = self.positions_file(tmp)
            code = main([str(DATA / "nnue_random.bin"), str(positions), "--engine", str(ENGINE)])
        self.assertEqual(code, 0)

    def test_mismatch_exits_with_one(self):
        other = REPO / "assets" / "data" / "nnue.bin"
        with tempfile.TemporaryDirectory() as tmp:
            positions = self.positions_file(tmp)
            code = main([str(other), str(positions), "--engine", str(ENGINE), "--engine-net", str(DATA / "nnue_random.bin")])
        self.assertEqual(code, 1)


class HasLegalHandsTest(unittest.TestCase):
    def test_limit_is_eighteen_per_piece(self):
        self.assertTrue(has_legal_hands("9/9/9/9/9/9/9/9/9 b 18P 1"))
        self.assertFalse(has_legal_hands("9/9/9/9/9/9/9/9/9 b 19P 1"))
        self.assertFalse(has_legal_hands("9/9/9/9/9/9/9/9/9 b 2p19l 1"))

    def test_counts_above_real_game_totals_are_kept(self):
        self.assertTrue(has_legal_hands("9/9/9/9/9/9/9/9/9 b 5L3rr 1"))
        self.assertTrue(has_legal_hands("9/9/9/9/9/9/9/9/9 b - 1"))

    def test_unexpected_hand_character_is_an_error(self):
        for hands in ("K", "2x", "3"):
            with self.subTest(hands=hands), self.assertRaises(ValueError):
                has_legal_hands(f"9/9/9/9/9/9/9/9/9 b {hands} 1")


class NoComparisonTest(unittest.TestCase):
    def test_zero_compared_positions_exit_with_one(self):
        with tempfile.TemporaryDirectory() as tmp:
            positions = Path(tmp) / "positions.sfen"
            positions.write_text("9/9/9/9/9/9/9/9/9 b 19P 1\n", encoding="utf-8")
            code = main([str(DATA / "nnue_random.bin"), str(positions), "--engine", str(Path(tmp) / "none.exe")])
        self.assertEqual(code, 1)


HANGING_ENGINE = textwrap.dedent(
    """
    import os
    import sys
    import time

    with open({pid_file!r}, "w") as f:
        f.write(str(os.getpid()))
    for line in sys.stdin:
        tokens = line.split()
        if not tokens:
            continue
        if tokens[0] == "usi":
            print("usiok", flush=True)
        elif tokens[0] == "isready":
            print("readyok", flush=True)
        elif tokens[0] == "eval":
            time.sleep(60)
    """
)


def process_alive(pid):
    if os.name == "nt":
        out = subprocess.run(["tasklist", "/FI", f"PID eq {pid}", "/NH"], capture_output=True, text=True).stdout
        return str(pid) in out
    try:
        os.kill(pid, 0)
    except OSError:
        return False
    return True


class TimeoutTest(unittest.TestCase):
    def test_hung_engine_is_killed_and_reported(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            pid_file = tmp / "pid.txt"
            script = tmp / "hang.py"
            script.write_text(HANGING_ENGINE.format(pid_file=str(pid_file)))
            positions = tmp / "positions.sfen"
            positions.write_text("lnsgkgsnl/1r5b1/ppppppppp/9/9/9/PPPPPPPPP/1B5R1/LNSGKGSNL b - 1\n", encoding="utf-8")
            err = io.StringIO()
            # The interpreter is the engine; the "zobrist" argument becomes its script.
            with contextlib.redirect_stderr(err):
                code = main(
                    [str(DATA / "nnue_random.bin"), str(positions), "--engine", sys.executable,
                     "--zobrist", str(script), "--timeout-sec", "1"]
                )
            self.assertNotEqual(code, 0)
            self.assertIn("did not respond", err.getvalue())
            self.assertFalse(process_alive(int(pid_file.read_text())))


if __name__ == "__main__":
    unittest.main()
