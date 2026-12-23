#!/usr/bin/env python3
"""chc: the chelek.charter/1 criterion in pure Python 3, self-contained.  Command-line contract: HARNESS-CHARTER.md."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from chccanon import Obj, canon                 # noqa: E402
from chchash import keccak256                   # noqa: E402
import chclaw as L                              # noqa: E402
from chclaw import DocFault, hx, hexb, is_hex   # noqa: E402

MAX_INT = (1 << 53) - 1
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
        die("chc: cannot read %s: %s" % (path, exc))
    if len(b) > MAX_FILE:
        die("chc: %s exceeds sixteen mebibytes" % path)
    return b


def is_int_spelling(s):
    if not isinstance(s, str) or len(s) == 0:
        return False
    for ch in s:
        if ch < "0" or ch > "9":
            return False
    if len(s) > 1 and s[0] == "0":
        return False
    if len(s) > 16:              # 2^53 - 1 has 16 decimal digits
        return False
    return int(s) <= MAX_INT


def parse_int_arg(s):
    if not is_int_spelling(s):
        die("chc: an int as HARNESS-CHARTER spells one")
    return int(s)


def parse_hex20_arg(s):
    if not is_hex(s, 20):
        die("chc: a hex20")
    return hexb(s)


def _charter(path):
    b = read_file(path)
    try:
        return L.check_charter(b)
    except DocFault as f:
        emit(f.obj())
        return None


def cmd_check(argv):
    if len(argv) != 1:
        die("usage: chc check <charter.json>")
    c = _charter(argv[0])
    if c is None:
        return
    emit(Obj([("bound", str(L.bound(c, c.d["window"]))), ("charterHash", hx(c.hash)), ("ok", True),
              ("salt", hx(L.founding_digest(c))), ("watched", L.watched_count(c.words))]))


def cmd_walk(argv):
    if len(argv) not in (2, 3):
        die("usage: chc walk <charter.json> <t> [<w>]")
    t = parse_int_arg(argv[1])
    w = parse_int_arg(argv[2]) if len(argv) == 3 else None
    c = _charter(argv[0])
    if c is None:
        return
    try:
        d, e = L.walk(c, t, c.d["window"] if w is None else w)
    except DocFault as f:
        emit(f.obj())
        return
    emit(Obj([("deadline", str(d)), ("expiry", str(e)), ("ok", True)]))


def cmd_bound(argv):
    if len(argv) not in (1, 2):
        die("usage: chc bound <charter.json> [<w>]")
    w = None
    if len(argv) == 2:
        w = parse_int_arg(argv[1])
        if w < 1:
            die("chc: <w> is at least 1")
    c = _charter(argv[0])
    if c is None:
        return
    emit(Obj([("bound", str(L.bound(c, c.d["window"] if w is None else w))), ("ok", True)]))


def cmd_address(argv):
    if len(argv) != 4:
        die("usage: chc address <charter.json> <logic> <walletLogic> <ledgerLogic>")
    logic = parse_hex20_arg(argv[1])
    wlogic = parse_hex20_arg(argv[2])
    glogic = parse_hex20_arg(argv[3])
    c = _charter(argv[0])
    if c is None:
        return
    a = L.company(c, logic)
    emit(Obj([("company", hx(a)), ("ledger", hx(L.ledger_of(a, glogic))),
              ("ledgerCodeHash", hx(keccak256(L.runtime(glogic)))), ("ok", True),
              ("proxyCodeHash", hx(keccak256(L.runtime(logic)))), ("salt", hx(L.founding_digest(c))),
              ("wallet", hx(L.wallet_of(a, wlogic))), ("walletCodeHash", hx(keccak256(L.runtime(wlogic))))]))


COMMANDS = {"check": cmd_check, "walk": cmd_walk, "bound": cmd_bound, "address": cmd_address}


def main(argv):
    if len(argv) < 2 or argv[1] not in COMMANDS:
        die("usage: chc {%s} ..." % "|".join(COMMANDS))
    COMMANDS[argv[1]](argv[2:])
    return 0


if __name__ == "__main__":
    sys.setrecursionlimit(10000)
    sys.exit(main(sys.argv))
