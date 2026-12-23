#!/usr/bin/env python3
"""Run one of the two CHELEK criteria over many argument vectors in one process.

Usage: batch.py charter|proposal [--core DIR] < argvs.jsonl > answers.jsonl

Each input line is a JSON array of strings, the argument vector after the
executable name; each output line is {"exit": 0 or 2, "stdout": "<text>"},
exactly what `chc` or `chp` would have written for those arguments, the
working directory being this process's.  A core that raises anything but
its exit on one line is recorded on that line as exit 1, as its process
would have ended, and the run goes on to the next line.  --core names another directory
holding the four source files (a variant under readings.py); the default is
the criterion's own.  Tooling for fuzzing and for the readings measure: it
calls the criterion's `main` and reads nothing else of it, and a run through
it is a run of the criterion as a black box."""
import contextlib
import io
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORES = {"charter": ("charter-py", "chc"), "proposal": ("proposal-py", "chp")}


def main():
    if len(sys.argv) not in (2, 4) or sys.argv[1] not in CORES or (len(sys.argv) == 4 and sys.argv[2] != "--core"):
        sys.stderr.write(__doc__)
        return 2
    d, name = CORES[sys.argv[1]]
    core = os.path.abspath(sys.argv[3]) if len(sys.argv) == 4 else os.path.join(HERE, d)
    sys.path.insert(0, core)
    sys.dont_write_bytecode = True
    mod = __import__(name)
    sys.setrecursionlimit(10000)
    out = sys.stdout
    for line in sys.stdin:
        argv = json.loads(line)
        raw = io.BytesIO()
        buf = io.TextIOWrapper(raw, encoding="utf-8")
        code = 0
        with contextlib.redirect_stdout(buf), contextlib.redirect_stderr(io.StringIO()):
            try:
                mod.main([name] + argv)
            except SystemExit as exc:
                code = exc.code if isinstance(exc.code, int) else (0 if exc.code is None else 1)
            except Exception:
                code = 1
            buf.flush()
        out.write(json.dumps({"exit": code, "stdout": raw.getvalue().decode("utf-8", "surrogateescape")}) + "\n")
        out.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
