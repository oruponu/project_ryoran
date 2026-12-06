import tempfile
import unittest
from pathlib import Path
from unittest import mock

import cshogi
import numpy as np

import extract_positions
import merge_positions
import psv
from extract_positions import extract_game
from psv import SeenHashes

OPENING = ["7776FU", "3334FU", "2726FU", "8384FU", "2625FU", "8485FU"]
CHECK_GAME = [
    "7776FU", "8292HI", "5968OU", "9394FU", "8855KA", "8384FU", "5756FU", "5152OU",
    "6878OU", "7182GI", "7675FU", "3132GI", "6766FU", "8293GI", "9998KY", "1314FU",
    "5564KA", "2213KA", "4938KI", "8485FU", "2726FU", "3334FU", "7968GI", "1368UM",
    "7868OU",
]


def csa_text(moves, end):
    lines = ["V2.2", "N+a", "N-b", "PI", "+"]
    for i, move in enumerate(moves):
        lines.append(("+" if i % 2 == 0 else "-") + move)
    lines.append(end)
    return "\n".join(lines) + "\n"


class ExtractTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self._tmp.cleanup)
        self.tmp = Path(self._tmp.name)

    def write_csa(self, name, moves, end="%TORYO"):
        path = self.tmp / name
        path.write_text(csa_text(moves, end))
        return path

    def board_of(self, record):
        board = cshogi.Board()
        board.set_psfen(record["sfen"])
        return board


class TestExtractGame(ExtractTestCase):
    def test_result_is_from_side_to_move(self):
        for end, black_result in (("%TORYO", -1), ("%SENNICHITE", 0)):
            path = self.write_csa("a.csa", OPENING, end)
            records = extract_game(path, SeenHashes(), min_ply=0)
            self.assertEqual(len(records), len(OPENING))
            for record in records:
                black_to_move = self.board_of(record).turn == cshogi.BLACK
                self.assertEqual(record["game_result"], black_result if black_to_move else -black_result)

    def test_sente_win_both_sides(self):
        # 7 moves: white to move resigns -> black wins
        path = self.write_csa("b.csa", OPENING + ["2524FU"])
        records = extract_game(path, SeenHashes(), min_ply=0)
        turns = set()
        for record in records:
            black_to_move = self.board_of(record).turn == cshogi.BLACK
            turns.add(black_to_move)
            self.assertEqual(record["game_result"], 1 if black_to_move else -1)
        self.assertEqual(turns, {True, False})

    def test_skips_in_check_and_early_plies(self):
        path = self.write_csa("c.csa", CHECK_GAME)
        all_records = extract_game(path, SeenHashes(), min_ply=0)
        records = extract_game(path, SeenHashes(), min_ply=4)
        self.assertEqual(len(all_records), len(CHECK_GAME) - 1)
        self.assertEqual(len(records), len(CHECK_GAME) - 1 - 4)
        for record in records:
            self.assertFalse(self.board_of(record).is_check())
            self.assertGreaterEqual(record["gamePly"], 4)

    def test_dedup_across_games(self):
        seen = SeenHashes()
        game_a = self.write_csa("a.csa", OPENING[:4] + ["2625FU", "8485FU"])
        game_b = self.write_csa("b.csa", OPENING[:4] + ["9796FU", "8485FU"])
        first = extract_game(game_a, seen, min_ply=0)
        second = extract_game(game_b, seen, min_ply=0)
        self.assertEqual(len(first), 6)
        self.assertEqual(len(second), 1)
        self.assertEqual(second[0]["gamePly"], 5)

    def test_record_roundtrip(self):
        path = self.write_csa("a.csa", OPENING)
        records = extract_game(path, SeenHashes(), min_ply=0)
        board = cshogi.Board()
        for ply, record in enumerate(records):
            self.assertEqual(self.board_of(record).sfen().rsplit(" ", 1)[0], board.sfen().rsplit(" ", 1)[0])
            self.assertEqual(record["gamePly"], ply)
            self.assertEqual(record["score"], 0)
            self.assertEqual(record["move"], 0)
            board.push_csa(OPENING[ply])


class TestPsv(ExtractTestCase):
    def test_open_for_append_drops_partial_record(self):
        board = cshogi.Board()
        path = self.tmp / "x.psv"
        records = np.array([psv.make_record(board, i, 0) for i in range(3)], dtype=psv.PSV_DTYPE)
        path.write_bytes(records.tobytes() + b"\x01" * 17)
        with psv.open_for_append(path) as f:
            self.assertEqual(path.stat().st_size, 120)
            psv.append_records(f, [psv.make_record(board, 9, 1)])
        read = psv.read_records(path)
        self.assertEqual(len(read), 4)
        self.assertEqual(read[3]["gamePly"], 9)

    def test_seen_hashes_load(self):
        board = cshogi.Board()
        path = self.tmp / "x.psv"
        with psv.open_for_append(path) as f:
            psv.append_records(f, [psv.make_record(board, 0, 0)])
        seen = SeenHashes()
        seen.load([path])
        self.assertFalse(seen.add(board.zobrist_hash()))

    def test_merge_dedups_across_inputs(self):
        board = cshogi.Board()
        recs = []
        for move in [m for m in OPENING] + ["2524FU", "2324FU", "7978GI", "3122GI"]:
            recs.append(psv.make_record(board, len(recs), 0))
            board.push_csa(move)
        a, b = recs[:7], recs[2:]
        shared = 5
        files = []
        for name, part in (("a.psv", a), ("b.psv", b)):
            path = self.tmp / name
            with psv.open_for_append(path) as f:
                psv.append_records(f, part)
            files.append(str(path))
        out = self.tmp / "m.psv"
        merge_positions.main(["--in", *files, "--out", str(out), "--shuffle", "--seed", "1"])
        merged = psv.read_records(out)
        self.assertEqual(len(merged), len(a) + len(b) - shared)
        hashes = {psv.record_hash(r) for r in merged}
        self.assertEqual(len(hashes), len(merged))


class TestMain(ExtractTestCase):
    def make_results(self):
        d = self.tmp / "results" / "pair-0000"
        d.mkdir(parents=True)
        (d / "e1+e2+1.csa").write_text(csa_text(OPENING, "%TORYO"))
        return self.tmp / "results"

    def test_main_writes_and_resumes(self):
        results = self.make_results()
        out = self.tmp / "out.psv"
        extract_positions.main(["--results-dir", str(results), "--out", str(out), "--min-ply", "2"])
        self.assertEqual(len(psv.read_records(out)), len(OPENING) - 2)
        extract_positions.main(["--results-dir", str(results), "--out", str(out), "--min-ply", "2"])
        self.assertEqual(len(psv.read_records(out)), len(OPENING) - 2)

    def test_resumes_with_partial_tail(self):
        results = self.make_results()
        out = self.tmp / "out.psv"
        args = ["--results-dir", str(results), "--out", str(out), "--min-ply", "2"]
        extract_positions.main(args)
        with open(out, "ab") as f:
            f.write(b"" * 17)
        extract_positions.main(args)
        self.assertEqual(out.stat().st_size, 4 * psv.RECORD_SIZE)
        self.assertEqual(len(psv.read_records(out)), len(OPENING) - 2)

    def test_stops_when_disk_is_low(self):
        results = self.make_results()
        out = self.tmp / "out.psv"
        with mock.patch.object(psv, "free_space_gb", return_value=2.0):
            with self.assertRaises(SystemExit) as ctx:
                extract_positions.main(["--results-dir", str(results), "--out", str(out)])
        self.assertIn("free space", str(ctx.exception.code))
        self.assertFalse(out.exists())


if __name__ == "__main__":
    unittest.main()
