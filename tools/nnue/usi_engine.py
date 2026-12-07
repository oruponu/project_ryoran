import queue
import subprocess
import threading
import time
from dataclasses import dataclass
from pathlib import Path

MATE_CP = 30000


class EngineTimeout(Exception):
    pass


class EngineClosed(Exception):
    pass


@dataclass(frozen=True)
class SearchResult:
    bestmove: str
    score_cp: int | None
    is_mate: bool


def parse_search_output(lines):
    score_cp = None
    is_mate = False
    for line in lines:
        tokens = line.split()
        if not tokens:
            continue
        if tokens[0] == "bestmove":
            return SearchResult(tokens[1], score_cp, is_mate)
        if tokens[0] != "info" or "score" not in tokens:
            continue
        if "lowerbound" in tokens or "upperbound" in tokens:
            continue
        i = tokens.index("score")
        if i + 2 >= len(tokens):
            continue
        kind, value = tokens[i + 1], tokens[i + 2]
        if kind == "mate":
            score_cp, is_mate = None, True
        elif kind == "cp":
            score_cp = int(value)
            is_mate = abs(score_cp) >= MATE_CP
    raise ValueError("no bestmove in engine output")


class UsiEngine:
    def __init__(self, path, options, timeout_sec, args=()):
        self.path = str(path)
        self.args = [str(a) for a in args]
        self.options = dict(options)
        self.timeout_sec = timeout_sec
        self._proc = None
        self._lines = None
        self._start()

    def _start(self):
        try:
            self._launch()
        except BaseException:
            self.close()
            raise

    def _launch(self):
        self._proc = subprocess.Popen(
            [self.path, *self.args],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
            cwd=Path(self.path).resolve().parent,
        )
        self._lines = queue.Queue()
        threading.Thread(target=self._read_loop, args=(self._proc.stdout, self._lines), daemon=True).start()
        self._send("usi")
        self._wait_for("usiok")
        for name, value in self.options.items():
            self._send(f"setoption name {name} value {value}")
        self._send("isready")
        self._wait_for("readyok")
        self.new_game()

    @staticmethod
    def _read_loop(stream, lines):
        try:
            for line in stream:
                lines.put(line.rstrip("\r\n"))
        except (OSError, ValueError):
            pass
        lines.put(None)

    def _send(self, command):
        try:
            self._proc.stdin.write(command + "\n")
            self._proc.stdin.flush()
        except (OSError, ValueError) as e:
            raise EngineClosed("engine closed its input") from e

    def _read_line(self, deadline):
        try:
            line = self._lines.get(timeout=max(0.0, deadline - time.monotonic()))
        except queue.Empty:
            raise EngineTimeout(f"no response within {self.timeout_sec} s") from None
        if line is None:
            self._lines.put(None)
            raise EngineClosed("engine closed its output")
        return line

    def _wait_for(self, keyword):
        deadline = time.monotonic() + self.timeout_sec
        while self._read_line(deadline).strip() != keyword:
            pass

    def new_game(self):
        self._send("usinewgame")

    def go(self, position, go_command):
        """position is a bare SFEN or the arguments of a position command (startpos/sfen ... moves ...)."""
        tokens = position.split()
        if not tokens or tokens[0] not in ("startpos", "sfen"):
            tokens.insert(0, "sfen")
        self._send(f"position {' '.join(tokens)}")
        self._send(go_command)
        deadline = time.monotonic() + self.timeout_sec
        lines = []
        while True:
            line = self._read_line(deadline)
            lines.append(line)
            if line.startswith("bestmove"):
                return parse_search_output(lines)

    def eval_sfen(self, sfen):
        self._send(f"position sfen {sfen}")
        self._send("eval")
        return self._read_line(time.monotonic() + self.timeout_sec)

    def restart(self):
        self.close()
        self._start()

    def close(self):
        proc = self._proc
        if proc is None:
            return
        self._proc = None
        try:
            proc.stdin.write("quit\n")
            proc.stdin.flush()
        except (OSError, ValueError):
            pass
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
        for stream in (proc.stdin, proc.stdout):
            try:
                stream.close()
            except OSError:
                pass

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()
