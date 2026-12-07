import os
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path

import cshogi

REPO = Path(__file__).resolve().parents[2]
DEFAULT_ENGINE = REPO / "extension_src" / "build" / "test" / "shogi_usi.exe"
ENGINE = Path(os.environ.get("SHOGI_USI", DEFAULT_ENGINE)).resolve()
TIMEOUT_SEC = 30


NET_SIZE = 1218372


def run_engine(commands, engine=ENGINE):
    return subprocess.run(
        [str(engine)],
        input="\n".join(commands) + "\n",
        capture_output=True,
        text=True,
        timeout=TIMEOUT_SEC,
        cwd=engine.parent,
    )


@unittest.skipUnless(ENGINE.exists(), f"{ENGINE} is not built")
class UsiEngineTest(unittest.TestCase):
    def test_handshake(self):
        result = run_engine(["usi", "isready", "quit"])
        lines = result.stdout.splitlines()
        self.assertEqual(result.returncode, 0)
        self.assertTrue(lines[0].startswith("id name ryoran "))
        self.assertIn("usiok", lines)
        self.assertEqual(lines[-1], "readyok")

    def test_bestmove_is_legal(self):
        result = run_engine(
            ["usi", "isready", "usinewgame", "position startpos moves 7g7f", "go byoyomi 100", "quit"]
        )
        self.assertEqual(result.returncode, 0)
        bestmoves = [line for line in result.stdout.splitlines() if line.startswith("bestmove ")]
        self.assertEqual(len(bestmoves), 1)
        board = cshogi.Board()
        board.push_usi("7g7f")
        self.assertTrue(board.is_legal(board.move_from_usi(bestmoves[0].split()[1])))

    def test_multipv_reports_each_candidate(self):
        result = run_engine(
            ["usi", "setoption name MultiPV value 3", "isready", "position startpos", "go byoyomi 100", "quit"]
        )
        infos = [line.split() for line in result.stdout.splitlines() if line.startswith("info multipv ")]
        self.assertEqual([tokens[2] for tokens in infos], ["1", "2", "3"])
        self.assertTrue(all(tokens[3:5] == ["score", "cp"] and tokens[6] == "pv" for tokens in infos))

    def test_resigns_when_checkmated(self):
        result = run_engine(
            ["usi", "isready", "position sfen 4k4/4G4/4P4/9/9/9/9/9/4K4 w - 1", "go byoyomi 100", "quit"]
        )
        self.assertIn("bestmove resign", result.stdout.splitlines())

    def test_exits_on_illegal_position(self):
        result = run_engine(["usi", "isready", "position startpos moves 7g7e", "go byoyomi 100", "quit"])
        self.assertEqual(result.returncode, 1)
        self.assertNotIn("bestmove", result.stdout)

    def test_eval_command_prints_static_eval(self):
        result = run_engine(["usi", "isready", "position startpos", "eval", "quit"])
        self.assertEqual(result.returncode, 0)
        lines = [line.split() for line in result.stdout.splitlines() if line.startswith("info string eval ")]
        self.assertEqual(len(lines), 1)
        self.assertEqual(len(lines[0]), 4)
        int(lines[0][3])

    def _run_with_net(self, net_bytes):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            engine = tmp_dir / ENGINE.name
            shutil.copy(ENGINE, engine)
            shutil.copy(ENGINE.parent / "zobrist_params.bin", tmp_dir)
            if net_bytes is not None:
                (tmp_dir / "nnue.bin").write_bytes(net_bytes)
            return run_engine(["usi", "isready", "quit"], engine)

    def _assert_net_rejected(self, result):
        self.assertEqual(result.returncode, 1)
        self.assertIn("nnue net could not be loaded", result.stderr)
        self.assertNotIn("readyok", result.stdout)

    def test_missing_net_fails(self):
        self._assert_net_rejected(self._run_with_net(None))

    def test_truncated_net_fails(self):
        net = (ENGINE.parent / "nnue.bin").read_bytes()
        self.assertEqual(len(net), NET_SIZE)
        self._assert_net_rejected(self._run_with_net(net[:-1]))

    def test_wrong_version_net_fails(self):
        net = bytearray((ENGINE.parent / "nnue.bin").read_bytes())
        net[4:8] = struct.pack("<I", 2)
        self._assert_net_rejected(self._run_with_net(bytes(net)))


if __name__ == "__main__":
    unittest.main()
