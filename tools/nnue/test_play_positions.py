import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import cshogi

import play_positions
import psv
from usi_engine import EngineClosed, EngineTimeout, UsiEngine, parse_search_output

REPO = Path(__file__).resolve().parents[2]
DEFAULT_ENGINE = REPO / "extension_src" / "build" / "test" / "shogi_usi.exe"
ENGINE = Path(os.environ.get("SHOGI_USI", DEFAULT_ENGINE)).resolve()
GO = "go byoyomi 50"


class ParseSearchOutputTest(unittest.TestCase):
    def test_parse_info_lines(self):
        lines = [
            "info depth 5 score cp 120 lowerbound pv 7g7f",
            "info depth 6 score cp -45 pv 7g7f 3c3d",
            "bestmove 7g7f",
        ]
        result = parse_search_output(lines)
        self.assertEqual((result.bestmove, result.score_cp, result.is_mate), ("7g7f", -45, False))

    def test_bounded_score_after_exact_is_ignored(self):
        result = parse_search_output(
            ["info score cp 10 pv a", "info score cp 99 upperbound pv b", "bestmove a"]
        )
        self.assertEqual(result.score_cp, 10)

    def test_mate_scores(self):
        for score in ("mate +7", "mate -3"):
            result = parse_search_output([f"info score {score} pv 7g7f", "bestmove 7g7f"])
            self.assertTrue(result.is_mate, score)
        result = parse_search_output(["info score cp 31000 pv 7g7f", "bestmove 7g7f"])
        self.assertTrue(result.is_mate)

    def test_no_score(self):
        result = parse_search_output(["bestmove resign"])
        self.assertEqual((result.bestmove, result.score_cp, result.is_mate), ("resign", None, False))


class RandomPrefixTest(unittest.TestCase):
    def test_same_seed_same_random_prefix(self):
        a = play_positions.random_prefix(1, (2, 4))
        self.assertEqual(a, play_positions.random_prefix(1, (2, 4)))
        self.assertTrue(2 <= len(a) <= 4)
        self.assertNotEqual(
            [play_positions.random_prefix(s, (4, 4)) for s in range(1, 6)],
            [play_positions.random_prefix(1, (4, 4))] * 5,
        )

    def test_prefix_is_legal(self):
        board = cshogi.Board()
        for usi in play_positions.random_prefix(7, (6, 6)):
            self.assertTrue(board.is_legal(board.move_from_usi(usi)))
            board.push_usi(usi)


class ResultTest(unittest.TestCase):
    def test_repetition_by_perpetual_check_loses_for_checker(self):
        board = cshogi.Board()
        board.set_sfen("4k4/8R/9/9/9/9/9/9/4K4 b - 1")
        for usi in ["1b1a", "5a5b", "1a1b", "5b5a"]:
            board.push_usi(usi)
        # black checked every time, so black (to move) loses
        self.assertEqual(play_positions.terminal_result_for_black(board), -1)

    def test_mate_loses_for_side_to_move(self):
        board = cshogi.Board()
        board.set_sfen("8k/9/8P/9/9/9/9/9/K8 b G 1")
        board.push_usi("G*1b")
        self.assertEqual(play_positions.terminal_result_for_black(board), 1)


class StartupFailureTest(unittest.TestCase):
    def check_no_leak(self, script):
        spawned = []
        real_popen = subprocess.Popen

        def fake_popen(args, **kwargs):
            proc = real_popen([sys.executable, "-c", script], **{**kwargs, "cwd": None})
            spawned.append(proc)
            return proc

        with mock.patch.object(subprocess, "Popen", fake_popen):
            with self.assertRaises((EngineTimeout, EngineClosed)):
                UsiEngine("fake", {}, 0.3)
        self.assertEqual(len(spawned), 1)
        self.assertIsNotNone(spawned[0].poll())

    def test_silent_engine_is_not_leaked(self):
        self.check_no_leak("import time; time.sleep(60)")

    def test_engine_exiting_before_readyok_is_not_leaked(self):
        self.check_no_leak("print('usiok', flush=True); input(); print('x', flush=True)")


COUNTING_ENGINE = """
import sys
count = 0
for line in sys.stdin:
    line = line.strip()
    if line == "usi":
        print("usiok", flush=True)
    elif line == "isready":
        print("readyok", flush=True)
    elif line == "usinewgame":
        count += 1
    elif line.startswith("go"):
        print(f"info score cp {count} pv 7g7f", flush=True)
        print("bestmove 7g7f", flush=True)
    elif line == "quit":
        break
"""


class NewGameTest(unittest.TestCase):
    def test_new_game_sends_usinewgame(self):
        real_popen = subprocess.Popen

        def fake_popen(args, **kwargs):
            return real_popen([sys.executable, "-c", COUNTING_ENGINE], **{**kwargs, "cwd": None})

        with mock.patch.object(subprocess, "Popen", fake_popen):
            with UsiEngine("fake", {}, 10) as engine:
                sfen = cshogi.Board().sfen()
                self.assertEqual(engine.go(sfen, GO).score_cp, 1)
                engine.new_game()
                engine.new_game()
                self.assertEqual(engine.go(sfen, GO).score_cp, 3)


@unittest.skipUnless(ENGINE.exists(), f"{ENGINE} is not built")
class EngineTest(unittest.TestCase):
    def test_go_returns_legal_move(self):
        with UsiEngine(ENGINE, {}, 10) as engine:
            board = cshogi.Board()
            result = engine.go(board.sfen(), GO)
            self.assertTrue(board.is_legal(board.move_from_usi(result.bestmove)))

    def test_timeout_then_restart(self):
        with UsiEngine(ENGINE, {}, 0.05) as engine:
            with self.assertRaises(EngineTimeout):
                engine.go(cshogi.Board().sfen(), "go byoyomi 2000")
            engine.timeout_sec = 10
            engine.restart()
            self.assertTrue(engine.go(cshogi.Board().sfen(), GO).bestmove)

    def test_closed_output_raises(self):
        with UsiEngine(ENGINE, {}, 10) as engine:
            engine._proc.kill()
            with self.assertRaises(EngineClosed):
                engine.go(cshogi.Board().sfen(), GO)


@unittest.skipUnless(ENGINE.exists(), f"{ENGINE} is not built")
class PlayTest(unittest.TestCase):
    def run_main(self, out, *extra, seed="1"):
        play_positions.main(
            ["--engine", str(ENGINE), "--games", "2", "--random-plies", "2", "4",
             "--go", GO, "--seed", seed, "--out", str(out), *extra]
        )

    def test_play_two_games(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "a.psv"
            self.run_main(out)
            records = psv.read_records(out)
            self.assertGreater(len(records), 0)
            board = cshogi.Board()
            hashes = set()
            for record in records:
                board.set_psfen(record["sfen"])
                self.assertFalse(board.is_check())
                self.assertGreaterEqual(int(record["gamePly"]), 2)
                self.assertIn(int(record["game_result"]), (-1, 0, 1))
                hashes.add(board.zobrist_hash())
            self.assertEqual(len(hashes), len(records))
            del record, records

    def test_existing_and_resume_are_deduplicated(self):
        with tempfile.TemporaryDirectory() as tmp:
            a, b = Path(tmp) / "a.psv", Path(tmp) / "b.psv"
            self.run_main(a)
            size = a.stat().st_size
            self.run_main(b, "--existing", str(a))
            self.assertTrue(self.hashes(a).isdisjoint(self.hashes(b)))
            with open(a, "ab") as f:
                f.write(b"x" * 7)
            play_positions.main(["--engine", str(ENGINE), "--games", "0", "--go", GO, "--out", str(a)])
            self.assertEqual(a.stat().st_size, size)

    @staticmethod
    def hashes(path):
        seen = psv.SeenHashes()
        seen.load([path])
        return seen._hashes


if __name__ == "__main__":
    unittest.main()
