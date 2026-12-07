import contextlib
import io
import os
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

import cshogi

import regression

HERE = Path(__file__).resolve().parent
POSITIONS = HERE / "regression_positions.txt"
START = "startpos moves 7g7f 3c3d"
START_FORBIDDEN = "2g2f"
START_OK = "8h2b+"

# MODE is "fixed" (always answer MOVE), "avoid" (answer a legal move other than MOVE),
# "exit", "hang", "resign" or "illegal".
FAKE_ENGINE = textwrap.dedent(
    """
    import sys
    import time
    import cshogi

    MODE = {mode!r}
    MOVE = {move!r}
    board = cshogi.Board()
    for line in sys.stdin:
        tokens = line.split()
        if not tokens:
            continue
        if tokens[0] == "usi":
            print("usiok", flush=True)
        elif tokens[0] == "isready":
            print("readyok", flush=True)
        elif tokens[0] == "position":
            if tokens[1] == "sfen":
                board.set_sfen(" ".join(tokens[2:6]))
                moves = tokens[7:]
            else:
                board.reset()
                moves = tokens[3:]
            for usi in moves:
                board.push_usi(usi)
        elif tokens[0] == "go":
            if MODE == "exit":
                sys.exit(0)
            if MODE == "hang":
                time.sleep(4)  # outlives the timeout, then exits so the pipe closes
                sys.exit(0)
            if MODE == "resign":
                print("bestmove resign", flush=True)
            elif MODE == "illegal":
                print("bestmove 1a9i", flush=True)
            elif MODE == "fixed":
                print("bestmove " + MOVE, flush=True)
            else:
                legal = [cshogi.move_to_usi(m) for m in board.legal_moves]
                print("bestmove " + next(m for m in legal if m != MOVE), flush=True)
        elif tokens[0] == "quit":
            break
    """
)


class RegressionTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

    def fake(self, mode, move=""):
        script = self.tmp / f"fake_{mode}.py"
        script.write_text(FAKE_ENGINE.format(mode=mode, move=move))
        if os.name == "nt":
            wrapper = self.tmp / f"fake_{mode}.cmd"
            wrapper.write_text(f'@"{sys.executable}" "{script}" %*\n')
            return wrapper
        script.write_text(f"#!{sys.executable}\n" + script.read_text())
        script.chmod(0o755)
        return script

    def positions(self, *lines):
        path = self.tmp / "positions.txt"
        path.write_text("\n".join(lines) + "\n", encoding="utf-8")
        return path

    def run_main(self, engine, positions, *extra):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = regression.main(
                ["--engine", str(engine), "--positions", str(positions), "--repeat", "3", "--byoyomi", "50", *extra]
            )
        return code, out.getvalue()


class RegressionTest(RegressionTestCase):
    def test_reports_bad_move_counts(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t必須")
        code, out = self.run_main(self.fake("fixed", START_FORBIDDEN), positions)
        self.assertEqual(code, 1)
        self.assertIn("case", out)
        self.assertIn("bad 3/3", out)

    def test_passes_when_avoided(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t必須")
        code, out = self.run_main(self.fake("avoid", START_FORBIDDEN), positions)
        self.assertEqual(code, 0)
        self.assertIn("bad 0/3", out)

    def test_position_with_leading_space(self):
        positions = self.positions(f"case\t {START}\t{START_FORBIDDEN}\t必須")
        code, out = self.run_main(self.fake("avoid", START_FORBIDDEN), positions)
        self.assertEqual(code, 0)
        self.assertIn("bad 0/3", out)

    def test_reference_case_does_not_fail_the_run(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t参考", f"extra	{START}	8h2b+	必須")
        code, out = self.run_main(self.fake("fixed", START_FORBIDDEN), positions)
        self.assertEqual(code, 0)
        self.assertIn("bad 3/3", out)

    def test_reference_case_anomaly_still_fails(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t参考", f"extra	{START}	8h2b+	必須")
        code, _ = self.run_main(self.fake("resign"), positions)
        self.assertEqual(code, 1)

    def test_any_forbidden_move_in_list_counts(self):
        positions = self.positions(f"case\t{START}\t{START_OK} {START_FORBIDDEN}\t必須")
        code, out = self.run_main(self.fake("fixed", START_OK), positions)
        self.assertEqual(code, 1)
        self.assertIn("bad 3/3", out)

    def test_engine_anomalies_fail(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t必須")
        cases = [
            ("exit", "closed", ()),
            ("hang", "timeout", ("--timeout-sec", "1")),
            ("resign", "resign", ()),
            ("illegal", "illegal", ()),
        ]
        for mode, word, extra in cases:
            with self.subTest(mode=mode):
                code, out = self.run_main(self.fake(mode), positions, *extra)
                self.assertEqual(code, 1)
                self.assertIn(word, out)
                self.assertIn("anomalies 3", out)

    def test_missing_engine_fails(self):
        positions = self.positions(f"case\t{START}\t{START_FORBIDDEN}\t必須")
        code, out = self.run_main(self.tmp / "nope.exe", positions)
        self.assertEqual(code, 1)
        self.assertIn("anomalies 3", out)

    def test_relative_engine_path(self):
        positions = self.positions(f"case	{START}	{START_FORBIDDEN}	必須")
        engine = self.fake("avoid", START_FORBIDDEN)
        previous = os.getcwd()
        os.chdir(engine.parent)
        self.addCleanup(os.chdir, previous)
        code, _ = self.run_main(engine.name, positions)
        self.assertEqual(code, 0)

    def test_sfen_position_argument(self):
        sfen = cshogi.Board().sfen()
        positions = self.positions(f"case\tsfen {sfen} moves 7g7f\t{START_FORBIDDEN}\t必須")
        code, _ = self.run_main(self.fake("avoid", START_FORBIDDEN), positions)
        self.assertEqual(code, 0)


RECORDING_ENGINE = textwrap.dedent(
    """
    import sys

    for line in sys.stdin:
        tokens = line.split()
        if not tokens:
            continue
        if tokens[0] == "usi":
            print("usiok", flush=True)
        elif tokens[0] == "isready":
            print("readyok", flush=True)
        elif tokens[0] == "position":
            with open({log!r}, "a", encoding="utf-8") as f:
                f.write(line)
        elif tokens[0] == "go":
            print("bestmove 2g2f", flush=True)
        elif tokens[0] == "quit":
            break
    """
)


class PositionCommandTest(RegressionTestCase):
    def test_engine_receives_original_position_arguments(self):
        log = self.tmp / "positions.log"
        script = self.tmp / "recorder.py"
        script.write_text(RECORDING_ENGINE.format(log=str(log)))
        if os.name == "nt":
            engine = self.tmp / "recorder.cmd"
            engine.write_text(f'@"{sys.executable}" "{script}" %*\n')
        else:
            engine = script
            script.write_text(f"#!{sys.executable}\n" + script.read_text())
            script.chmod(0o755)
        positions = self.positions(f"case	{START}	8h2b+	必須")
        code, _ = self.run_main(engine, positions)
        self.assertEqual(code, 0)
        lines = log.read_text(encoding="utf-8").splitlines()
        self.assertEqual(lines, [f"position {START}"] * 3)


class ValidationTest(RegressionTestCase):
    def check_rejected(self, positions, *extra):
        out = io.StringIO()
        err = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = regression.main(["--engine", str(self.tmp / "nope.exe"), "--positions", str(positions), *extra])
        self.assertEqual(code, 2)
        self.assertNotIn("OK", out.getvalue())
        return err.getvalue()

    def test_repeat_must_be_positive(self):
        positions = self.positions(f"case	{START}	{START_FORBIDDEN}	必須")
        for repeat in ("0", "-1"):
            with self.subTest(repeat=repeat):
                self.assertIn("--repeat", self.check_rejected(positions, "--repeat", repeat))

    def test_empty_positions_file_is_rejected(self):
        path = self.tmp / "empty.txt"
        path.write_text("", encoding="utf-8")
        self.assertIn("必須", self.check_rejected(path))

    def test_file_without_required_case_is_rejected(self):
        positions = self.positions(f"case	{START}	{START_FORBIDDEN}	参考")
        self.assertIn("必須", self.check_rejected(positions))


class PositionsFileTest(unittest.TestCase):
    def test_positions_file_is_valid(self):
        entries = regression.load_positions(POSITIONS)
        required = [e.name for e in entries if e.required]
        self.assertEqual(len(required), 2)
        for entry in entries:
            board = regression.board_from_position(entry.position)
            self.assertTrue(entry.forbidden)
            for usi in entry.forbidden:
                self.assertTrue(board.is_legal(board.move_from_usi(usi)), f"{entry.name}: {usi}")

    def test_loss_cases(self):
        entries = {e.name: e for e in regression.load_positions(POSITIONS)}
        for name, forbidden, moves in (("loss-107", "R*8i", 107), ("loss-129", "G*7i", 129)):
            entry = entries[name]
            self.assertTrue(entry.required)
            self.assertEqual(entry.forbidden, [forbidden])
            self.assertEqual(len(entry.position.split()) - 2, moves)
            self.assertEqual(regression.board_from_position(entry.position).turn, cshogi.WHITE)

    def test_bad_line_is_rejected(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "p.txt"
            path.write_text("name\tstartpos\t7g7f\tmaybe\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                regression.load_positions(path)
            path.write_text("name\tstartpos\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                regression.load_positions(path)


if __name__ == "__main__":
    unittest.main()
