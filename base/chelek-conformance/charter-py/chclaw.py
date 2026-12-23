"""chelek.charter/1 sections 3 through 6: the charter, the schedule, the
walk, the founding digest and the company address.

Built on chccanon (section 2, canonical form) and chchash (keccak256,
sha256); every predicate below is the law's own.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from chccanon import Fault, Obj, accept        # noqa: E402
from chchash import sha256, keccak256         # noqa: E402

VERSION = "chelek.charter/1"
WEEK = 10080
SHIFT = 4320
WORDS = 40
TAIL_BITS = 96
ZERO20 = "0x" + "00" * 20
DEPLOYER = bytes.fromhex("4e59b44847b379578588920ca78fbf26c0b4956c")
INIT_PREFIX = bytes.fromhex("3d602d80600a3d3981f3363d3d373d3d3d363d73")
RUNTIME_PREFIX = bytes.fromhex("363d3d373d3d3d363d73")
RUNTIME_SUFFIX = bytes.fromhex("5af43d82803e903d91602b57fd5bf3")
TYPE_HOLDER = b"Holder(address holder,uint256 seats)"
TYPE_FOUNDING = (b"Founding(uint256 chain,bytes32 charterHash,uint256 seats,uint256 window,uint256 offset,"
                 b"uint256[40] mask,Holder[] holders)Holder(address holder,uint256 seats)")

REQUIRED = ("v", "chain", "seats", "window", "offset", "mask", "holders", "statement_md")
ALL = REQUIRED + ("predecessor",)


_HEXL = frozenset("0123456789abcdef")


def is_hex(v, nbytes):
    if not isinstance(v, str) or len(v) != 2 + 2 * nbytes or v[0] != "0" or v[1] != "x":
        return False
    for c in v[2:]:
        if c not in _HEXL:
            return False
    return True


def is_int(v):
    return type(v) is int


class DocFault(Exception):
    """One token of s7, with the index the harness carries beside it."""

    def __init__(self, token, index=None):
        Exception.__init__(self, token)
        self.token = token
        self.index = index

    def obj(self):
        pairs = [("ok", False), ("token", self.token)]
        if self.index is not None:
            pairs.append(("index", self.index))
        return Obj(pairs)


def hexb(v):
    return bytes.fromhex(v[2:])


def hx(b):
    return "0x" + b.hex()


def word(x):
    if isinstance(x, bytes):
        return bytes(32 - len(x)) + x
    return x.to_bytes(32, "big")


def _members(d, required, allowed, missing_tok, closed_tok, index=None):
    for k in required:
        if k not in d:
            raise DocFault(missing_tok, index)
    for k in d:
        if k not in allowed:
            raise DocFault(closed_tok, index)


# --------------------------------------------------------------------------
# s3 the charter
# --------------------------------------------------------------------------

class Charter:
    __slots__ = ("raw", "hash", "d", "words", "holders")


def _check_holder(el, i):
    if not isinstance(el, Obj):
        raise DocFault("E_HOLDER", i)
    d = el.dict()
    _members(d, ("holder", "seats"), ("holder", "seats"), "E_HOLDER_MISSING", "E_HOLDER_CLOSED", i)
    if not is_hex(d["holder"], 20) or d["holder"] == ZERO20:
        raise DocFault("E_HOLDER_ADDRESS", i)
    if not is_int(d["seats"]) or d["seats"] < 1:
        raise DocFault("E_HOLDER_SEATS", i)
    return d


def check_charter(b):
    """s3.3.  Returns a Charter; raises DocFault."""
    try:
        v = accept(b)
    except Fault as f:
        raise DocFault(f.token)
    if not isinstance(v, Obj):
        raise DocFault("E_CHARTER")
    d = v.dict()
    _members(d, REQUIRED, ALL, "E_CHARTER_MISSING", "E_CHARTER_CLOSED")
    if not (isinstance(d["v"], str) and d["v"] == VERSION):
        raise DocFault("E_CHARTER_V")
    if not is_int(d["chain"]):
        raise DocFault("E_CHARTER_CHAIN")
    if not is_int(d["seats"]) or d["seats"] < 1:
        raise DocFault("E_CHARTER_SEATS")
    if not is_int(d["window"]) or d["window"] < 1:
        raise DocFault("E_CHARTER_WINDOW")
    if not is_int(d["offset"]) or d["offset"] > WEEK - 1:
        raise DocFault("E_CHARTER_OFFSET")
    m = d["mask"]
    if not isinstance(m, list) or len(m) != WORDS:
        raise DocFault("E_CHARTER_MASK")
    for i, w in enumerate(m):
        if not is_hex(w, 32):
            raise DocFault("E_MASK_WORD", i)
    words = [int(w[2:], 16) for w in m]
    if words[WORDS - 1] >> TAIL_BITS != 0:
        raise DocFault("E_CHARTER_MASK_TAIL")
    if all(w == 0 for w in words):
        raise DocFault("E_CHARTER_MASK_EMPTY")
    hs = d["holders"]
    if not isinstance(hs, list) or len(hs) == 0:
        raise DocFault("E_CHARTER_HOLDERS")
    holders = [_check_holder(el, i) for i, el in enumerate(hs)]
    seen = set()
    for i, h in enumerate(holders):
        if h["holder"] in seen:
            raise DocFault("E_CHARTER_DUP_HOLDER", i)
        seen.add(h["holder"])
    if sum(h["seats"] for h in holders) != d["seats"]:
        raise DocFault("E_CHARTER_SUM")
    if "predecessor" in d and (not is_hex(d["predecessor"], 20) or d["predecessor"] == ZERO20):
        raise DocFault("E_CHARTER_PREDECESSOR")
    if not isinstance(d["statement_md"], str):
        raise DocFault("E_CHARTER_STATEMENT")
    c = Charter()
    c.raw = b
    c.hash = sha256(b)
    c.d = d
    c.words = words
    c.holders = holders
    return c


# --------------------------------------------------------------------------
# s4 the schedule
# --------------------------------------------------------------------------

def minute(offset, t):
    """s4.1."""
    return (t // 60 + offset + SHIFT) % WEEK


def watched(words, i):
    """s4.2."""
    return (words[i // 256] >> (i % 256)) & 1 == 1


def watched_count(words):
    """s4.3."""
    return sum(bin(w).count("1") for w in words)


def _popcount_from(w, b):
    """Set bits of word w at positions b and above."""
    return bin(w >> b).count("1")


# --------------------------------------------------------------------------
# s5 the walk
# --------------------------------------------------------------------------

def deadline(c, t, w):
    """s5.2: the least T with A(t, T) = w, walked in steps of a minute, a
    word, and a week where the mask allows."""
    words = c.words
    offset = c.d["offset"]
    per_week = watched_count(words) * 60
    rem = w
    cur = t
    # the seconds left in the posting minute
    i = minute(offset, cur)
    if watched(words, i):
        s = 60 - cur % 60
        if rem <= s:
            return cur + rem
        rem -= s
        cur += s
    else:
        cur += 60 - cur % 60
    # whole weeks
    if rem > per_week:
        weeks = (rem - 1) // per_week
        rem -= weeks * per_week
        cur += weeks * WEEK * 60
    # words, then minutes
    while True:
        i = minute(offset, cur)
        k = i // 256
        b = i % 256
        span = (WEEK - 256 * k) if k == WORDS - 1 else 256
        cnt = _popcount_from(words[k], b) * 60
        if rem > cnt:
            rem -= cnt
            cur += (span - b) * 60
            continue
        # inside this word: minute by minute
        while True:
            if watched(words, i):
                if rem <= 60:
                    return cur + rem
                rem -= 60
            cur += 60
            i = minute(offset, cur)


def walk(c, t, w):
    """s5.4: (deadline, expiry) or E_WALK_WINDOW."""
    if w < c.d["window"]:
        raise DocFault("E_WALK_WINDOW")
    d = deadline(c, t, w)
    return d, deadline(c, d, w)


def bound(c, w):
    """s5.5: the greatest span over the starts of unwatched minutes whose
    predecessor is watched; w where every minute is watched."""
    words = c.words
    offset = c.d["offset"]
    if watched_count(words) == WEEK:
        return w
    best = 0
    for i in range(WEEK):
        if watched(words, i) or not watched(words, (i - 1) % WEEK):
            continue
        # a second at which minute i begins
        t = ((i - offset - SHIFT) % WEEK + WEEK) * 60
        span = deadline(c, t, w) - t
        if span > best:
            best = span
    return best


# --------------------------------------------------------------------------
# s6 the founding digest and the address
# --------------------------------------------------------------------------

def founding_digest(c):
    """s6.1."""
    d = c.d
    hs = b"".join(keccak256(keccak256(TYPE_HOLDER) + word(hexb(h["holder"])) + word(h["seats"])) for h in c.holders)
    mask = b"".join(word(w) for w in c.words)
    return keccak256(keccak256(TYPE_FOUNDING) + word(d["chain"]) + c.hash + word(d["seats"]) + word(d["window"])
                     + word(d["offset"]) + keccak256(mask) + keccak256(hs))


def initcode(logic20):
    return INIT_PREFIX + logic20 + RUNTIME_SUFFIX


def runtime(logic20):
    return RUNTIME_PREFIX + logic20 + RUNTIME_SUFFIX


def create2(deployer20, salt32, inithash32):
    return keccak256(b"\xff" + deployer20 + salt32 + inithash32)[12:]


def company(c, logic20):
    """s6.2."""
    return create2(DEPLOYER, founding_digest(c), keccak256(initcode(logic20)))


def wallet_of(company20, wlogic20):
    """s6.2: the wallet, under the salt word(0)."""
    return create2(company20, word(0), keccak256(initcode(wlogic20)))


def ledger_of(company20, glogic20):
    """s6.2: the ledger, under the salt word(1)."""
    return create2(company20, word(1), keccak256(initcode(glogic20)))
