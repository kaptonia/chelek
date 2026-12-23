#!/usr/bin/env python3
"""chp: the chelek.proposal/1 criterion in pure Python 3, self-contained.  Command-line contract: HARNESS-PROPOSAL.md."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from chpcanon import Obj, canon                 # noqa: E402
import chplaw as L                              # noqa: E402
from chplaw import DocFault, hx                 # noqa: E402

MAX_FILE = 16 * 1024 * 1024


def emit(v):
    sys.stdout.buffer.write(canon(v))
    sys.stdout.buffer.flush()


def die(msg):
    sys.stderr.write(msg + "\n")
    sys.exit(2)


def read_file(path):
    try:
        with open(path, "rb") as fh:
            b = fh.read(MAX_FILE + 1)
    except OSError as exc:
        die("chp: cannot read %s: %s" % (path, exc))
    if len(b) > MAX_FILE:
        die("chp: %s exceeds sixteen mebibytes" % path)
    return b


def cmd_check(argv):
    if len(argv) != 1:
        die("usage: chp check <proposal.json>")
    b = read_file(argv[0])
    try:
        p = L.check_proposal(b)
    except DocFault as f:
        emit(f.obj())
        return
    emit(Obj([("contribution", L.contribution(p)), ("digest", hx(L.proposal_digest(p))), ("gated", L.gated(p)),
              ("ok", True), ("priced", L.priced(p)), ("proposalHash", hx(p.hash)),
              ("structural", L.structural(p))]))


COMMANDS = {"check": cmd_check}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        die("usage: chp {%s} ..." % "|".join(COMMANDS))
    COMMANDS[argv[1]](argv[2:])
    return 0


if __name__ == "__main__":
    sys.setrecursionlimit(10000)
    sys.exit(main(sys.argv))
