"""chelek.proposal/1 sections 3 and 4: the proposal, the digest and the four
readings.

Built on chpcanon (section 2, canonical form) and chphash (keccak256,
sha256); every predicate below is the law's own.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from chpcanon import Fault, Obj, accept        # noqa: E402
from chphash import sha256, keccak256         # noqa: E402

VERSION = "chelek.proposal/1"
MAX_U256 = (1 << 256) - 1
ZERO20 = "0x" + "00" * 20
ZERO32 = "0x" + "00" * 32
_DIGITS = frozenset("0123456789")

TYPE_CALL = b"Call(address to,uint256 value,bytes data)"
TYPE_ISSUE = b"Issue(address holder,address payer,uint256 seats,uint256 amount)"
TYPE_PROPOSAL = (b"Proposal(uint256 chain,uint256 window,Call[] calls,address token,uint256 share,Issue[] issue)"
                 + TYPE_CALL + TYPE_ISSUE)
STRUCTURAL = (b"setSchedule(uint256,uint256,uint256[40])", b"setSuccessor(address)", b"appoint(address,string[])",
              b"setRetention(address,uint16,uint256,uint32)",
              b"affirm(uint256)", b"transferSeats(address,uint256)", b"approveSeats(address,uint256)",
              b"bindWallet(address,address)", b"allow(address,address,uint256)",
              b"declare(address)", b"accede(address)", b"record(uint256,address)", b"strike(uint256)")
SELECTORS = tuple(keccak256(s)[:4] for s in STRUCTURAL)

REQUIRED = ("v", "chain", "calls", "documents", "tags", "note_md")
ALL = REQUIRED + ("window", "token", "share", "issue")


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
    """One token of s5, with the index the harness carries beside it."""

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


def is_hexbytes(v):
    if not isinstance(v, str) or len(v) < 2 or v[0] != "0" or v[1] != "x":
        return False
    if len(v) % 2:
        return False
    for c in v[2:]:
        if c not in _HEXL:
            return False
    return True


def is_dec256(v):
    if not isinstance(v, str) or len(v) == 0:
        return False
    for c in v:
        if c not in _DIGITS:
            return False
    if len(v) > 1 and v[0] == "0":
        return False
    if len(v) > 78:              # 2^256 - 1 has 78 decimal digits
        return False
    return int(v) <= MAX_U256


def is_skeleton_nonempty(v):
    if not isinstance(v, str) or len(v) == 0:
        return False
    for ch in v:
        o = ord(ch)
        if o < 0x20 or o > 0x7e:
            return False
    return True


def is_symbol(v):
    if not isinstance(v, str) or len(v) == 0:
        return False
    for ch in v:
        o = ord(ch)
        if o < 0x21 or o > 0x7e:
            return False
    return True


def _nonzero_hex20(v):
    return is_hex(v, 20) and v != ZERO20


def _members(d, required, allowed, missing_tok, closed_tok, index=None):
    for k in required:
        if k not in d:
            raise DocFault(missing_tok, index)
    for k in d:
        if k not in allowed:
            raise DocFault(closed_tok, index)


# --------------------------------------------------------------------------
# s3 the proposal
# --------------------------------------------------------------------------

class Proposal:
    __slots__ = ("raw", "hash", "d", "calls", "documents", "issue")


def _check_call(el, i):
    if not isinstance(el, Obj):
        raise DocFault("E_CALL", i)
    d = el.dict()
    _members(d, ("to", "value", "data"), ("to", "value", "data"), "E_CALL_MISSING", "E_CALL_CLOSED", i)
    if not _nonzero_hex20(d["to"]):
        raise DocFault("E_CALL_TO", i)
    if not is_dec256(d["value"]):
        raise DocFault("E_CALL_VALUE", i)
    if not is_hexbytes(d["data"]):
        raise DocFault("E_CALL_DATA", i)
    return d


def _check_document(el, i):
    if not isinstance(el, Obj):
        raise DocFault("E_DOCUMENT", i)
    d = el.dict()
    _members(d, ("sha256", "kind", "name"), ("sha256", "kind", "name"), "E_DOCUMENT_MISSING", "E_DOCUMENT_CLOSED", i)
    if not is_hex(d["sha256"], 32) or d["sha256"] == ZERO32:
        raise DocFault("E_DOCUMENT_SHA256", i)
    if not is_symbol(d["kind"]):
        raise DocFault("E_DOCUMENT_KIND", i)
    if not is_skeleton_nonempty(d["name"]):
        raise DocFault("E_DOCUMENT_NAME", i)
    return d


def _check_issue(el, i):
    if not isinstance(el, Obj):
        raise DocFault("E_ISSUE", i)
    d = el.dict()
    _members(d, ("holder", "payer", "seats", "amount"), ("holder", "payer", "seats", "amount"),
             "E_ISSUE_MISSING", "E_ISSUE_CLOSED", i)
    if not _nonzero_hex20(d["holder"]):
        raise DocFault("E_ISSUE_HOLDER", i)
    if not _nonzero_hex20(d["payer"]):
        raise DocFault("E_ISSUE_PAYER", i)
    if not is_int(d["seats"]) or d["seats"] < 1:
        raise DocFault("E_ISSUE_SEATS", i)
    if not is_dec256(d["amount"]):
        raise DocFault("E_ISSUE_AMOUNT", i)
    return d


def check_proposal(b):
    """s3.3.  Returns a Proposal; raises DocFault."""
    try:
        v = accept(b)
    except Fault as f:
        raise DocFault(f.token)
    if not isinstance(v, Obj):
        raise DocFault("E_PROPOSAL")
    d = v.dict()
    _members(d, REQUIRED, ALL, "E_PROPOSAL_MISSING", "E_PROPOSAL_CLOSED")
    if not (isinstance(d["v"], str) and d["v"] == VERSION):
        raise DocFault("E_PROPOSAL_V")
    if not is_int(d["chain"]):
        raise DocFault("E_PROPOSAL_CHAIN")
    if "window" in d and (not is_int(d["window"]) or d["window"] < 1):
        raise DocFault("E_PROPOSAL_WINDOW")
    cs = d["calls"]
    if not isinstance(cs, list):
        raise DocFault("E_PROPOSAL_CALLS")
    calls = [_check_call(el, i) for i, el in enumerate(cs)]
    ds = d["documents"]
    if not isinstance(ds, list):
        raise DocFault("E_PROPOSAL_DOCUMENTS")
    documents = [_check_document(el, i) for i, el in enumerate(ds)]
    seen = set()
    for i, doc in enumerate(documents):
        if doc["sha256"] in seen:
            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)
        seen.add(doc["sha256"])
    if "token" in d and not _nonzero_hex20(d["token"]):
        raise DocFault("E_PROPOSAL_TOKEN")
    if "share" in d and not is_dec256(d["share"]):
        raise DocFault("E_PROPOSAL_SHARE")
    if ("token" in d) != ("share" in d):
        raise DocFault("E_PROPOSAL_CONTRIBUTION")
    issue = []
    if "issue" in d:
        it = d["issue"]
        if not isinstance(it, list) or len(it) == 0:
            raise DocFault("E_PROPOSAL_ISSUE")
        if "token" not in d:
            raise DocFault("E_PROPOSAL_ISSUE_TOKEN")
        issue = [_check_issue(el, i) for i, el in enumerate(it)]
        seen = set()
        for i, e in enumerate(issue):
            if e["holder"] in seen:
                raise DocFault("E_PROPOSAL_DUP_ISSUE", i)
            seen.add(e["holder"])
    if "share" in d and int(d["share"]) == 0 and "issue" not in d:
        raise DocFault("E_PROPOSAL_SHARE_ZERO")
    if len(calls) == 0 and "token" not in d:
        raise DocFault("E_PROPOSAL_EMPTY")
    ts = d["tags"]
    if not isinstance(ts, list):
        raise DocFault("E_PROPOSAL_TAGS")
    for i, t in enumerate(ts):
        if not is_skeleton_nonempty(t):
            raise DocFault("E_TAG", i)
    if not isinstance(d["note_md"], str):
        raise DocFault("E_PROPOSAL_NOTE")
    p = Proposal()
    p.raw = b
    p.hash = sha256(b)
    p.d = d
    p.calls = calls
    p.documents = documents
    p.issue = issue
    return p


# --------------------------------------------------------------------------
# s4 the digest and the readings
# --------------------------------------------------------------------------

def proposal_digest(p):
    """s4.1."""
    d = p.d
    calls = b"".join(keccak256(keccak256(TYPE_CALL) + word(hexb(c["to"])) + word(int(c["value"])) + keccak256(hexb(c["data"])))
                     for c in p.calls)
    issue = b"".join(keccak256(keccak256(TYPE_ISSUE) + word(hexb(e["holder"])) + word(hexb(e["payer"])) + word(e["seats"])
                               + word(int(e["amount"]))) for e in p.issue)
    token = hexb(d["token"]) if "token" in d else bytes(20)
    share = int(d["share"]) if "share" in d else 0
    window = d["window"] if "window" in d else 0
    return keccak256(keccak256(TYPE_PROPOSAL) + word(d["chain"]) + word(window) + keccak256(calls) + word(token)
                     + word(share) + keccak256(issue))


def structural(p):
    """s4.2."""
    if p.issue:
        return True
    for c in p.calls:
        data = hexb(c["data"])
        if len(data) >= 4 and data[:4] in SELECTORS:
            return True
    return False


def contribution(p):
    """s4.3: share present and nonzero."""
    return "share" in p.d and int(p.d["share"]) != 0


def priced(p):
    """s4.3: issue present and some amount nonzero."""
    for e in p.issue:
        if int(e["amount"]) != 0:
            return True
    return False


def gated(p):
    """s4.3: issue present and some element with a nonzero amount or a payer other than its holder."""
    for e in p.issue:
        if int(e["amount"]) != 0 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False
