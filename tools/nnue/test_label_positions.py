import os
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from unittest import mock

import cshogi
import numpy as np

import label_positions
import psv
from extract_positions import extract_game
from test_extract_positions import CHECK_GAME, csa_text
from usi_engine import UsiEngine

REPO = Path(__file__).resolve().parents[2]
DEFAULT_ENGINE = REPO / "extension_src" / "build" / "test" / "shogi_usi.exe"
ENGINE = Path(os.environ.get("SHOGI_USI", DEFAULT_ENGINE)).resolve()
GO = "go byoyomi 50"
MATE_IN_1 = "8k/9/8P/9/9/9/9/9/4K4 b G 1"
needs_engine = unittest.skipUnless(ENGINE.exists(), f"{ENGINE} is not built")

# MODE is "ok", "hang" or "crash"; TARGET is the one sfen that triggers it.
FAKE_ENGINE = textwrap.dedent(
    """
    import sys
    import time
    import cshogi

    TARGET = {target!r}
    MODE = {mode!r}
    sfen = None
    for line in sys.stdin:
        line = line.strip()
        if line == "usi":
            print("usiok", flush=True)
        elif line == "isready":
            print("readyok", flush=True)
        elif line.startswith("position sfen "):
            sfen = line[len("position sfen "):]
        elif line.startswith("go"):
            if sfen == TARGET and MODE == "hang":
                time.sleep(5)
            if sfen == TARGET and MODE == "crash":
                sys.exit(1)
            board = cshogi.Board(sfen)
            move = cshogi.move_to_usi(next(iter(board.legal_moves)))
            print("info depth 1 score cp 25 lowerbound pv " + move)
            print("info depth 2 score cp 17 pv " + move)
            print("bestmove " + move, flush=True)
        elif line == "quit":
            break
    """
)


def board_of(record):
    board = cshogi.Board()
    board.set_psfen(record["sfen"])
    return board


def first_legal_usi(board):
    return cshogi.move_to_usi(next(iter(board.legal_moves)))


def game_records():
    with tempfile.TemporaryDirectory() as d:
        path = Path(d) / "g.csa"
        path.write_text(csa_text(CHECK_GAME, "%TORYO"))
        return extract_game(path, psv.SeenHashes(), 0)


class LabelTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)
        self.inp = self.tmp / "in.psv"
        self.out = self.tmp / "out.labeled.psv"
        records = game_records()
        self.assertGreaterEqual(len(records), 20)
        self.inputs = np.array(records[:20], dtype=psv.PSV_DTYPE)
        self.inp.write_bytes(self.inputs.tobytes())

    def run_main(self, engine=ENGINE, extra=(), workers="2"):
        args = [
            "--engine", str(engine), "--go", GO, "--workers", workers,
            "--in", str(self.inp), "--out", str(self.out),
        ] + list(extra)
        return label_positions.main(args)

    def fake(self, mode, target=""):
        script = self.tmp / f"fake_{mode}.py"
        script.write_text(FAKE_ENGINE.format(target=target, mode=mode))
        if os.name == "nt":
            wrapper = self.tmp / f"fake_{mode}.cmd"
            wrapper.write_text(f'@"{sys.executable}" "{script}" %*\n')
            return wrapper
        script.write_text(f"#!{sys.executable}\n" + script.read_text())
        script.chmod(0o755)
        return script

    @staticmethod
    def hashes(records):
        return [psv.record_hash(r) for r in records]


class TestLabel(LabelTestCase):
    @needs_engine
    def test_labels_scores_and_moves(self):
        self.run_main()
        out = psv.read_records(self.out)
        self.assertGreater(len(out), 0)
        self.assertEqual(len(set(self.hashes(out))), len(out))
        by_hash = {psv.record_hash(r): r for r in self.inputs}
        with UsiEngine(ENGINE, {}, 30) as engine:
            for record in out:
                board = board_of(record)
                move = board.move_from_move16(int(record["move"]))
                self.assertTrue(board.is_legal(move))
                src = by_hash[board.zobrist_hash()]
                self.assertEqual(record["gamePly"], src["gamePly"])
                self.assertEqual(record["game_result"], src["game_result"])
                result = engine.go(board.sfen(), GO)
                self.assertFalse(result.is_mate)
                # a 50 ms search is not deterministic, so only the score range is compared
                self.assertLess(abs(int(record["score"]) - result.score_cp), 600)

    def test_score_and_move_from_engine_output(self):
        self.run_main(engine=self.fake("ok"))
        out = psv.read_records(self.out)
        self.assertEqual(len(out), 20)
        for record in out:
            board = board_of(record)
            move = board.move_from_move16(int(record["move"]))
            self.assertTrue(board.is_legal(move))
            self.assertEqual(cshogi.move_to_usi(move), first_legal_usi(board))
            self.assertEqual(int(record["score"]), 17)

    @needs_engine
    def test_drops_mate_positions(self):
        mate = psv.make_record(cshogi.Board(MATE_IN_1), 0, 0)
        arr = np.array(list(self.inputs[:5]) + [mate], dtype=psv.PSV_DTYPE)
        self.inp.write_bytes(arr.tobytes())
        self.run_main()
        out = psv.read_records(self.out)
        self.assertNotIn(psv.record_hash(mate), self.hashes(out))
        self.assertGreater(len(out), 0)

    @needs_engine
    def test_resume_skips_done(self):
        self.run_main(extra=["--limit", "10"], workers="1")
        first = psv.read_records(self.out)
        self.assertGreater(len(first), 0)
        self.assertLessEqual(len(first), 10)
        self.run_main(extra=["--limit", "10"], workers="1")
        self.assertEqual(len(psv.read_records(self.out)), len(first))
        self.run_main(engine=self.fake("ok"))
        out = psv.read_records(self.out)
        self.assertEqual(len(out), 20)
        self.assertEqual(len(set(self.hashes(out))), 20)

    def test_limit_counts_input_from_start(self):
        self.run_main(engine=self.fake("ok"), extra=["--limit", "7"])
        self.assertEqual(len(psv.read_records(self.out)), 7)
        self.run_main(engine=self.fake("ok"), extra=["--limit", "12"])
        self.assertEqual(len(psv.read_records(self.out)), 12)

    def test_timeout_restarts_engine(self):
        target = board_of(self.inputs[3]).sfen()
        self.run_main(engine=self.fake("hang", target), extra=["--timeout-sec", "1"], workers="1")
        out = psv.read_records(self.out)
        self.assertEqual(len(out), 19)
        self.assertNotIn(self.hashes(self.inputs)[3], self.hashes(out))

    def test_engine_crash_restarts_engine(self):
        target = board_of(self.inputs[3]).sfen()
        self.run_main(engine=self.fake("crash", target), workers="1")
        out = psv.read_records(self.out)
        self.assertEqual(len(out), 19)
        self.assertNotIn(self.hashes(self.inputs)[3], self.hashes(out))

    def test_resume_after_partial_write(self):
        self.run_main(engine=self.fake("ok"), extra=["--limit", "10"])
        self.assertEqual(len(psv.read_records(self.out)), 10)
        with open(self.out, "ab") as f:
            f.write(b"x" * 13)
        self.run_main(engine=self.fake("ok"))
        out = psv.read_records(self.out)
        self.assertEqual(self.out.stat().st_size, 20 * psv.RECORD_SIZE)
        self.assertEqual(len(set(self.hashes(out))), 20)

    def test_stops_when_disk_is_low(self):
        with mock.patch.object(psv, "free_space_gb", return_value=2.0):
            with self.assertRaises(SystemExit) as ctx:
                self.run_main(engine=self.fake("ok"))
        self.assertIn("free space", str(ctx.exception.code))
        self.assertFalse(self.out.exists())

    def test_stops_when_disk_gets_low_at_flush(self):
        calls = []

        def free(path):
            calls.append(path)
            return 10.0 if len(calls) == 1 else 2.0

        with mock.patch.object(psv, "free_space_gb", side_effect=free):
            with mock.patch.object(label_positions, "FLUSH_INTERVAL", 5):
                with self.assertRaises(SystemExit) as ctx:
                    self.run_main(engine=self.fake("ok"), workers="1")
        self.assertIn("free space", str(ctx.exception.code))
        self.assertEqual(self.out.stat().st_size, 0)


if __name__ == "__main__":
    unittest.main()
