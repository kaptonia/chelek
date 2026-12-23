#!/usr/bin/env python3
"""Other-reading variants of the two CHELEK criteria over their corpora (a
measure, never a criterion).

bcov.py asks whether both arms of every branch of a criterion are taken.  It
cannot see a point where the criterion does not branch and a careful reader
of the law might: an organ salt, a reading taken from another member, a
selector scan that looks past the head.  This instrument asks the opposite
question.  For every point of the two laws where another reading could be
taken, the table READINGS holds one variant: the criterion with that one
reading swapped in and nothing else.  A corpus that cannot tell a variant
from the criterion lets an implementation that took that reading pass
compare.py, so the gate is:

    every variant is told apart from the criterion by at least one case of
    the corpora `seedtree.py N` builds, for every N in the run.

Usage:  readings.py [--seeds 1-6] [--only ID[,ID...]] [--list]
Exits 0 when every variant is caught at every seed, 1 otherwise; a variant
that does not run is no variant caught.  A variant
no seed catches has shown no difference from the criterion at all: read it
again before growing the corpus, since a variant that cannot differ is no
reading.  Nothing is written into the tree: the corpora are generated, and
the variants are built, in a temporary directory removed at the end.

A row of READINGS is (id, law, clause, the other reading in a sentence,
edits), an edit being (file, text, replacement) applied to a copy of that
law's criterion sources; `text` must occur exactly once in the file, so a
variant whose anchor a change of the criterion has moved fails loudly and is
never silently the criterion itself.  Tooling: rebuild, replace, or delete
freely.
"""
import argparse
import concurrent.futures
import json
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, ROOT)
import seedtree  # noqa: E402

CORE = {"charter": ("charter-py", ("chc.py", "chclaw.py", "chccanon.py", "chchash.py"), "charter-corpus"),
        "proposal": ("proposal-py", ("chp.py", "chplaw.py", "chpcanon.py", "chphash.py"), "proposal-corpus")}
READINGS = []


def reading(rid, law, clause, other, *edits):
    assert all(r[0] != rid for r in READINGS), rid
    assert edits, rid
    READINGS.append((rid, law, clause, other, edits))


def both(rid, clause, other, text, replacement):
    """A reading of the canonical form, which each law states in full and each core carries."""
    reading("c-" + rid, "charter", clause, other, ("chccanon.py", text, replacement))
    reading("p-" + rid, "proposal", clause, other, ("chpcanon.py", text, replacement))


# ==========================================================================
# the table
# ==========================================================================

# ---- s2, the canonical form (both laws)
ARR_TAIL = '''            if c == 0x5D:
                self.i += 1
                return items
            raise Fault("E_JSON")
'''
both("depth-on-refused-bracket", "s2.5 test 2",
     "a bracket where a 129th container would open names E_DEPTH even where the grammar admits no value there",
     ARR_TAIL, ARR_TAIL.replace('            raise Fault("E_JSON")\n',
                                '            if c in (0x5B, 0x7B) and depth + 1 > MAX_DEPTH:\n                raise Fault("E_DEPTH")\n            raise Fault("E_JSON")\n'))
both("sign-ends-the-run", "s2.1 the bytes there",
     "a sign that RFC 8259's number grammar cannot continue with ends the run, so `0-` is the integer 0 and then a grammar fault",
     "        while i < n and b[i] in _NUMRUN:\n            i += 1\n",
     "        while i < n and b[i] in _NUMRUN and not (i > start and b[i] in (0x2B, 0x2D) and b[i - 1] not in (0x65, 0x45)):\n            i += 1\n")
both("number-after-a-value", "s2.1 a value position",
     "a byte of numeric shape after a value and a space names E_NUMBER though the grammar admits no value there",
     ARR_TAIL, ARR_TAIL.replace('            raise Fault("E_JSON")\n',
                                '            if c in _NUMSTART:\n                raise Fault("E_NUMBER")\n            raise Fault("E_JSON")\n'))
both("depth-129-passes", "s2.5 test 2",
     "the bound is 129 containers, the root counted as depth 0",
     "MAX_DEPTH = 128", "MAX_DEPTH = 129")

# ---- chelek.charter/1
reading("c-ledger-salt-0", "charter", "s6.2", "the ledger is created under the zero salt, as the wallet is",
        ("chclaw.py", "return create2(company20, word(1), keccak256(initcode(glogic20)))",
         "return create2(company20, word(0), keccak256(initcode(glogic20)))"))
reading("c-wallet-salt-1", "charter", "s6.2", "the organ salts count from one: the wallet under word(1)",
        ("chclaw.py", "return create2(company20, word(0), keccak256(initcode(wlogic20)))",
         "return create2(company20, word(1), keccak256(initcode(wlogic20)))"))
reading("c-organ-salts-exchanged", "charter", "s6.2", "the wallet under word(1) and the ledger under word(0)",
        ("chclaw.py", "return create2(company20, word(0), keccak256(initcode(wlogic20)))",
         "return create2(company20, word(1), keccak256(initcode(wlogic20)))"),
        ("chclaw.py", "return create2(company20, word(1), keccak256(initcode(glogic20)))",
         "return create2(company20, word(0), keccak256(initcode(glogic20)))"))
reading("c-ledger-from-deployer", "charter", "s6.2", "the ledger is created by the public deployer, as the company is",
        ("chclaw.py", "return create2(company20, word(1), keccak256(initcode(glogic20)))",
         "return create2(DEPLOYER, word(1), keccak256(initcode(glogic20)))"))
reading("c-ledger-code-hash-of-wallet", "charter", "s6.2", "one organ code hash serves both organs",
        ("chc.py", '("ledgerCodeHash", hx(keccak256(L.runtime(glogic))))', '("ledgerCodeHash", hx(keccak256(L.runtime(wlogic))))'))
reading("c-ledger-code-hash-of-initcode", "charter", "s1 proxyCodeHash", "the ledger's code hash is taken over the creation code",
        ("chc.py", '("ledgerCodeHash", hx(keccak256(L.runtime(glogic))))', '("ledgerCodeHash", hx(keccak256(L.initcode(glogic))))'))
reading("c-walk-window-strict", "charter", "s5.4", "a window equal to the charter's is refused",
        ("chclaw.py", '    if w < c.d["window"]:', '    if w <= c.d["window"]:'))
reading("c-shift-5760", "charter", "s4.1", "the shift is the 5760 minutes before the first Monday",
        ("chclaw.py", "SHIFT = 4320", "SHIFT = 5760"))
reading("c-tail-at-95", "charter", "s3.3", "the tail begins at bit 95",
        ("chclaw.py", "TAIL_BITS = 96", "TAIL_BITS = 95"))
reading("c-expiry-from-posting", "charter", "s5.3", "the expiry is one more window walked from the posting second",
        ("chclaw.py", "    return d, deadline(c, d, w)", "    return d, deadline(c, t, w)"))
reading("c-dup-holder-first-index", "charter", "s3.3", "the repeat carries the index of the earlier element",
        ("chclaw.py", '''        if h["holder"] in seen:
            raise DocFault("E_CHARTER_DUP_HOLDER", i)
        seen.add(h["holder"])''', '''        if h["holder"] in seen:
            raise DocFault("E_CHARTER_DUP_HOLDER", [x["holder"] for x in holders].index(h["holder"]))
        seen.add(h["holder"])'''))
reading("c-offset-west-negative", "charter", "s4.1", "the offset is subtracted",
        ("chclaw.py", "    return (t // 60 + offset + SHIFT) % WEEK", "    return (t // 60 - offset + SHIFT) % WEEK"))

# ---- chelek.proposal/1
reading("p-contribution-reads-token", "proposal", "s4.3", "contribution is true iff token is present",
        ("chplaw.py", '    return "share" in p.d and int(p.d["share"]) != 0', '    return "token" in p.d'))
reading("p-contribution-reads-share-present", "proposal", "s4.3", "contribution is true iff share is present, zero included",
        ("chplaw.py", '    return "share" in p.d and int(p.d["share"]) != 0', '    return "share" in p.d'))
reading("p-eight-strings", "proposal", "s4.2", "the structural set is the eight strings without approveSeats",
        ("chplaw.py", ' b"approveSeats(address,uint256)",', ''))
reading("p-ten-strings-transferSeatsFrom", "proposal", "s4.2", "the operator's move is structural too",
        ("chplaw.py", ' b"approveSeats(address,uint256)",', ' b"approveSeats(address,uint256)", b"transferSeatsFrom(address,address,uint256)",'))
reading("p-priced-zero-amount", "proposal", "s4.3", "priced is true iff issue is present, a zero amount included",
        ("chplaw.py", '''        if int(e["amount"]) != 0:
            return True
    return False''', '''        return True
    return False'''))
reading("p-priced-first-element", "proposal", "s4.3", "priced reads the first element's amount alone",
        ("chplaw.py", '''        if int(e["amount"]) != 0:
            return True
    return False''', '''        return int(e["amount"]) != 0
    return False'''))
reading("p-priced-every-element", "proposal", "s4.3", "priced is true iff every element's amount is nonzero",
        ("chplaw.py", '''    for e in p.issue:
        if int(e["amount"]) != 0:
            return True
    return False''', '''    return bool(p.issue) and all(int(e["amount"]) != 0 for e in p.issue)'''))
reading("p-priced-needs-zero-share", "proposal", "s4.3", "priced is read only where the share is zero",
        ("chplaw.py", '''    for e in p.issue:
        if int(e["amount"]) != 0:
            return True
    return False''', '''    return int(p.d.get("share", "0")) == 0 and any(int(e["amount"]) != 0 for e in p.issue)'''))
GATED = '''        if int(e["amount"]) != 0 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False'''
reading("p-nine-strings", "proposal", "s4.2", "the structural set is the nine strings of the standard's own functions",
        ("chplaw.py", ''',
              b"declare(address)", b"accede(address)", b"record(uint256,address)", b"strike(uint256)")''', ")"))
reading("p-twelve-strings-no-declare", "proposal", "s4.2", "the handing-on of the company's record passes on silence",
        ("chplaw.py", 'b"declare(address)", ', ''))
reading("p-twelve-strings-no-accede", "proposal", "s4.2", "the taking-up of another's record passes on silence",
        ("chplaw.py", 'b"accede(address)", ', ''))
reading("p-twelve-strings-no-record", "proposal", "s4.2", "the recording of a copy passes on silence",
        ("chplaw.py", 'b"record(uint256,address)", ', ''))
reading("p-twelve-strings-no-strike", "proposal", "s4.2", "the striking of a copy passes on silence",
        ("chplaw.py", ', b"strike(uint256)")', ')'))
reading("p-record-arguments-exchanged", "proposal", "s4.2", "the copies book's record takes the address first",
        ("chplaw.py", 'b"record(uint256,address)"', 'b"record(address,uint256)"'))
reading("p-declare-of-the-book", "proposal", "s4.2", "the declare that is structural is the book's declaration of an auction",
        ("chplaw.py", 'b"declare(address)"', 'b"declare(address,uint256,uint256,uint256,uint256,uint256)"'))
reading("p-gated-reads-amount-alone", "proposal", "s4.3", "gated is priced: the amount alone gates",
        ("chplaw.py", GATED, '''        if int(e["amount"]) != 0:
            return True
    return False'''))
reading("p-gated-reads-payer-alone", "proposal", "s4.3", "gated reads the payer and the holder alone, whatever the amount",
        ("chplaw.py", GATED, '''        if hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False'''))
reading("p-gated-first-element", "proposal", "s4.3", "gated reads the first element alone",
        ("chplaw.py", GATED, '''        return int(e["amount"]) != 0 or hexb(e["payer"]) != hexb(e["holder"])
    return False'''))
reading("p-gated-every-element", "proposal", "s4.3", "gated is true iff every element is gated",
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return bool(p.issue) and all(int(e["amount"]) != 0 or hexb(e["payer"]) != hexb(e["holder"]) for e in p.issue)'''))
reading("p-gated-payer-among-holders", "proposal", "s4.3", "a payer that is some element's holder does not gate",
        ("chplaw.py", GATED, '''        if int(e["amount"]) != 0 or hexb(e["payer"]) not in [hexb(x["holder"]) for x in p.issue]:
            return True
    return False'''))
reading("p-gated-holder-among-payers", "proposal", "s4.3", "an element whose holder is some element's payer is not gated by its payer",
        ("chplaw.py", GATED, '''        if int(e["amount"]) != 0 or (hexb(e["payer"]) != hexb(e["holder"]) and hexb(e["holder"]) not in [hexb(x["payer"]) for x in p.issue]):
            return True
    return False'''))
reading("p-gated-sets-differ", "proposal", "s4.3", "the payer half compares the set of payers with the set of holders",
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return any(int(e["amount"]) != 0 for e in p.issue) or {hexb(e["payer"]) for e in p.issue} != {hexb(e["holder"]) for e in p.issue}'''))
reading("p-gated-amount-first-element", "proposal", "s4.3", "the amount half of gated reads the first element alone",
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return bool(p.issue) and (int(p.issue[0]["amount"]) != 0 or any(hexb(e["payer"]) != hexb(e["holder"]) for e in p.issue))'''))
reading("p-gated-amount-last-element", "proposal", "s4.3", "the amount half of gated reads the last element alone",
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return bool(p.issue) and (int(p.issue[-1]["amount"]) != 0 or any(hexb(e["payer"]) != hexb(e["holder"]) for e in p.issue))'''))
reading("p-gated-amount-every-element", "proposal", "s4.3", "the amount half of gated asks every amount to be nonzero",
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return bool(p.issue) and (all(int(e["amount"]) != 0 for e in p.issue) or any(hexb(e["payer"]) != hexb(e["holder"]) for e in p.issue))'''))
PRICED = '''        if int(e["amount"]) != 0:
            return True
    return False'''
SHARE = '    return "share" in p.d and int(p.d["share"]) != 0'
for _bits in (64, 128):
    reading("p-zero-by-low-%d-bits" % _bits, "proposal", "s4.3", "a dec256 is tested for zero by its low %d bits" % _bits,
            ("chplaw.py", SHARE, '    return "share" in p.d and int(p.d["share"]) %% (1 << %d) != 0' % _bits),
            ("chplaw.py", PRICED, '''        if int(e["amount"]) %% (1 << %d) != 0:
            return True
    return False''' % _bits),
            ("chplaw.py", GATED, '''        if int(e["amount"]) %% (1 << %d) != 0 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False''' % _bits))
    reading("p-gated-zero-by-low-%d-bits" % _bits, "proposal", "s4.3", "gated tests its amount for zero by its low %d bits" % _bits,
            ("chplaw.py", GATED, '''        if int(e["amount"]) %% (1 << %d) != 0 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False''' % _bits))
def _kept(mask):
    """The three zero tests of s4.3 over the bits `mask` keeps."""
    return (("chplaw.py", SHARE, '    return "share" in p.d and int(p.d["share"]) & %d != 0' % mask),
            ("chplaw.py", PRICED, '''        if int(e["amount"]) & %d != 0:
            return True
    return False''' % mask),
            ("chplaw.py", GATED, '''        if int(e["amount"]) & %d != 0 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False''' % mask))


_ALL = (1 << 256) - 1
for _rid, _what, _mask in (
        ("p-zero-by-low-192-bits", "a dec256 is tested for zero by its low 192 bits, the top limb of four forgotten", (1 << 192) - 1),
        ("p-zero-by-low-224-bits", "a dec256 is tested for zero by its low 224 bits, the top limb of eight forgotten", (1 << 224) - 1),
        ("p-zero-by-low-255-bits", "a dec256 is tested for zero with its top bit masked", (1 << 255) - 1),
        ("p-zero-without-second-limb-of-26-bits", "a dec256 is tested for zero with bits 26 to 51 forgotten, one limb of 26 bits", _ALL ^ (((1 << 26) - 1) << 26)),
        ("p-zero-without-byte-5", "a dec256 is tested for zero with one byte forgotten, bits 40 to 47", _ALL ^ (0xff << 40))):
    reading(_rid, "proposal", "s4.3", _what, *_kept(_mask))
for _bits in (128, 192):
    reading("p-contribution-zero-by-low-%d-bits" % _bits, "proposal", "s4.3", "contribution tests its share for zero by its low %d bits" % _bits,
            ("chplaw.py", SHARE, '    return "share" in p.d and int(p.d["share"]) %% (1 << %d) != 0' % _bits))
reading("p-amounts-summed-in-256-bits", "proposal", "s4.3", "priced and the amount half of gated read the issue's amounts summed in 256 bits",
        ("chplaw.py", '''    for e in p.issue:
''' + PRICED, '''    return sum(int(e["amount"]) for e in p.issue) % (1 << 256) != 0'''),
        ("chplaw.py", '''    for e in p.issue:
''' + GATED, '''    return bool(p.issue) and (sum(int(e["amount"]) for e in p.issue) % (1 << 256) != 0 or any(hexb(e["payer"]) != hexb(e["holder"]) for e in p.issue))'''))
reading("p-gated-amount-one-is-zero", "proposal", "s4.3", "the amount half of gated reads an amount of one as zero (tests amount > 1)",
        ("chplaw.py", GATED, '''        if int(e["amount"]) > 1 or hexb(e["payer"]) != hexb(e["holder"]):
            return True
    return False'''))
SCAN = '''        if len(data) >= 4 and data[:4] in SELECTORS:
            return True'''
reading("p-selector-anywhere", "proposal", "s4.2", "a selector of the thirteen at any offset of the data",
        ("chplaw.py", SCAN, '''        if any(data[k:k + 4] in SELECTORS for k in range(max(0, len(data) - 3))):
            return True'''))
reading("p-selector-three-bytes", "proposal", "s4.2", "the first three bytes of a selector are enough",
        ("chplaw.py", SCAN, '''        if len(data) >= 3 and data[:3] in tuple(s[:3] for s in SELECTORS):
            return True'''))
reading("p-first-call-only", "proposal", "s4.2", "the reading looks at the first call alone",
        ("chplaw.py", SCAN, SCAN + "\n        break"))
reading("p-structural-needs-calls", "proposal", "s4.2", "an issue alone is not structural",
        ("chplaw.py", '''    if p.issue:
        return True
    for c in p.calls:''', '''    for c in p.calls:'''))
reading("p-share-zero-needs-priced", "proposal", "s3.3", "a zero share is admitted only beside a priced issue",
        ("chplaw.py", '''    if "share" in d and int(d["share"]) == 0 and "issue" not in d:''',
         '''    if "share" in d and int(d["share"]) == 0 and not any(int(e["amount"]) != 0 for e in issue):'''))


# ---- the member tables, the repeats, the forms of s1 and the harness's arguments
DUPC = '''        if h["holder"] in seen:
            raise DocFault("E_CHARTER_DUP_HOLDER", i)
        seen.add(h["holder"])'''
reading("c-dup-holder-whole-element", "charter", "s3.3", "no holder repeated read as no element repeated (holder and seats together)",
  ("chclaw.py", DUPC, '''        if (h["holder"], h["seats"]) in seen:
            raise DocFault("E_CHARTER_DUP_HOLDER", i)
        seen.add((h["holder"], h["seats"]))'''))
reading("c-dup-holder-forward-scan", "charter", "s3.3", "the repeat found by a forward scan from each element, reporting the later index of the first element that has one",
  ("chclaw.py", '''    seen = set()
    for i, h in enumerate(holders):
''' + DUPC, '''    for i0, h0 in enumerate(holders):
        for i in range(i0 + 1, len(holders)):
            if holders[i]["holder"] == h0["holder"]:
                raise DocFault("E_CHARTER_DUP_HOLDER", i)'''))
reading("p-dup-document-forward-scan", "proposal", "s3.3", "the document repeat by a forward scan",
  ("chplaw.py", '''    seen = set()
    for i, doc in enumerate(documents):
        if doc["sha256"] in seen:
            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)
        seen.add(doc["sha256"])''', '''    for i0, d0 in enumerate(documents):
        for i in range(i0 + 1, len(documents)):
            if documents[i]["sha256"] == d0["sha256"]:
                raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)'''))
reading("p-dup-issue-forward-scan", "proposal", "s3.3", "the issue repeat by a forward scan",
  ("chplaw.py", '''        seen = set()
        for i, e in enumerate(issue):
            if e["holder"] in seen:
                raise DocFault("E_PROPOSAL_DUP_ISSUE", i)
            seen.add(e["holder"])''', '''        for i0, e0 in enumerate(issue):
            for i in range(i0 + 1, len(issue)):
                if issue[i]["holder"] == e0["holder"]:
                    raise DocFault("E_PROPOSAL_DUP_ISSUE", i)'''))
reading("p-dup-document-whole-element", "proposal", "s3.3", "no sha256 repeated read as no element repeated",
  ("chplaw.py", '''        if doc["sha256"] in seen:
            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)
        seen.add(doc["sha256"])''', '''        if tuple(sorted(doc.items())) in seen:
            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)
        seen.add(tuple(sorted(doc.items())))'''))
reading("c-holder-key-optional", "charter", "s3.4", "holder absent read as failing its own row",
  ("chclaw.py", '_members(d, ("holder", "seats"), ("holder", "seats"), "E_HOLDER_MISSING"', '_members(d, ("seats",), ("holder", "seats"), "E_HOLDER_MISSING"'),
  ("chclaw.py", 'if not is_hex(d["holder"], 20) or d["holder"] == ZERO20:', 'if not is_hex(d.get("holder"), 20) or d["holder"] == ZERO20:'))
reading("c-offset-defaults-to-zero", "charter", "s3.2", "an absent offset is UTC",
  ("chclaw.py", 'REQUIRED = ("v", "chain", "seats", "window", "offset", "mask", "holders", "statement_md")\nALL = REQUIRED + ("predecessor",)',
   'REQUIRED = ("v", "chain", "seats", "window", "mask", "holders", "statement_md")\nALL = REQUIRED + ("predecessor", "offset")'),
  ("chclaw.py", '    _members(d, REQUIRED, ALL, "E_CHARTER_MISSING", "E_CHARTER_CLOSED")\n', '    _members(d, REQUIRED, ALL, "E_CHARTER_MISSING", "E_CHARTER_CLOSED")\n    d.setdefault("offset", 0)\n'))
reading("p-call-data-defaults-to-empty", "proposal", "s3.4", "calldata possibly empty read as calldata possibly absent",
  ("chplaw.py", '    _members(d, ("to", "value", "data"), ("to", "value", "data"), "E_CALL_MISSING", "E_CALL_CLOSED", i)',
   '    if "to" in d and "value" in d:\n        d.setdefault("data", "0x")\n    _members(d, ("to", "value", "data"), ("to", "value", "data"), "E_CALL_MISSING", "E_CALL_CLOSED", i)'))
reading("p-documents-defaults-to-empty", "proposal", "s3.2", "zero or more documents read as documents possibly absent",
  ("chplaw.py", 'REQUIRED = ("v", "chain", "calls", "documents", "tags", "note_md")\nALL = REQUIRED + ("window", "token", "share", "issue")',
   'REQUIRED = ("v", "chain", "calls", "tags", "note_md")\nALL = REQUIRED + ("window", "token", "share", "issue", "documents")'),
  ("chplaw.py", '    ds = d["documents"]', '    ds = d.get("documents", [])'))
reading("p-share-null-is-absent", "proposal", "s1 member tables", "a null share read as an absent share",
  ("chplaw.py", '    _members(d, REQUIRED, ALL, "E_PROPOSAL_MISSING", "E_PROPOSAL_CLOSED")\n',
   '    if "share" in d and d["share"] is None:\n        del d["share"]\n    _members(d, REQUIRED, ALL, "E_PROPOSAL_MISSING", "E_PROPOSAL_CLOSED")\n'))
HEXBODY = '''    for c in v[2:]:
        if c not in _HEXL:
            return False
    return True


def is_int(v):'''
HEXINT = '''    if v != v.lower():
        return False
    try:
        int(v[2:], 16)
    except ValueError:
        return False
    return True


def is_int(v):'''
HEXB = 'def hexb(v):\n    return bytes.fromhex(v[2:])'
HEXBINT = 'def hexb(v):\n    return int(v[2:] or "0", 16).to_bytes((len(v) - 2) // 2, "big")'
reading("c-hex-by-int-parse", "charter", "s1 hex20 hex32", "lowercase and int(x, 16) parses (admits _ between digits)", ("chclaw.py", HEXBODY, HEXINT), ("chclaw.py", HEXB, HEXBINT))
reading("p-hex-by-int-parse", "proposal", "s1 hex20 hex32", "lowercase and int(x, 16) parses (admits _ between digits)", ("chplaw.py", HEXBODY, HEXINT), ("chplaw.py", HEXB, HEXBINT))
reading("p-dec256-by-int-parse", "proposal", "s1 dec256", "no sign, no blank, no leading zero, and int(x) parses (admits _ between digits)",
  ("chplaw.py", '''    for c in v:
        if c not in _DIGITS:
            return False
    if len(v) > 1 and v[0] == "0":
        return False
    if len(v) > 78:              # 2^256 - 1 has 78 decimal digits
        return False
    return int(v) <= MAX_U256''', '''    if v[0] in "+-" or v != v.strip() or (len(v) > 1 and v[0] == "0"):
        return False
    try:
        n = int(v)
    except ValueError:
        return False
    return 0 <= n <= MAX_U256'''))
reading("c-seats-admits-bool", "charter", "s1 member tables, int", "the seats row tests isinstance(int), admitting true",
  ("chclaw.py", '    if not is_int(d["seats"]) or d["seats"] < 1:\n        raise DocFault("E_CHARTER_SEATS")', '    if not isinstance(d["seats"], int) or d["seats"] < 1:\n        raise DocFault("E_CHARTER_SEATS")'))
reading("c-int-admits-bool", "charter", "s1 member tables, int", "every int row tests isinstance(int)", ("chclaw.py", "    return type(v) is int", "    return isinstance(v, int)"))
reading("p-window-admits-bool", "proposal", "s1 member tables, int", "the window row tests isinstance(int)",
  ("chplaw.py", '    if "window" in d and (not is_int(d["window"]) or d["window"] < 1):', '    if "window" in d and (not isinstance(d["window"], int) or d["window"] < 1):'))
reading("c-holders-sorted-in-digest", "charter", "s6.1 against s3.4", "order carries no right, so the holder hashes are concatenated in address order",
  ("chclaw.py", "for h in c.holders)", 'for h in sorted(c.holders, key=lambda h: h["holder"]))'))
reading("c-expiry-under-charter-window", "charter", "s5.3", "one more window read as one more of the charter's window",
  ("chclaw.py", "    return d, deadline(c, d, w)", '    return d, deadline(c, d, c.d["window"])'))
reading("c-wallet-arg-case-folded", "charter", "HARNESS address", "the wallet logic argument is case-folded before the form test",
  ("chc.py", "    wlogic = parse_hex20_arg(argv[2])", "    wlogic = parse_hex20_arg(argv[2].lower())"))
reading("c-t-admits-plus", "charter", "HARNESS <t> <w>", "a leading + is admitted in an int argument",
  ("chc.py", '    for ch in s:\n        if ch < "0" or ch > "9":', '    s = s[1:] if s[:1] == "+" and len(s) > 1 else s\n    for ch in s:\n        if ch < "0" or ch > "9":'))
reading("p-tags-unique", "proposal", "s3.2", "tags read as a set, a repeated tag refused",
  ("chplaw.py", '    for i, t in enumerate(ts):\n        if not is_skeleton_nonempty(t):', '    for i, t in enumerate(ts):\n        if not is_skeleton_nonempty(t) or t in ts[:i]:'))
reading("p-document-name-unique", "proposal", "s3.4", "two documents under one file name refused as a repeat",
  ("chplaw.py", '        if doc["sha256"] in seen:\n            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)\n        seen.add(doc["sha256"])',
   '        if doc["sha256"] in seen or doc["name"] in [x["name"] for x in documents[:i]]:\n            raise DocFault("E_PROPOSAL_DUP_DOCUMENT", i)\n        seen.add(doc["sha256"])'))

# ---- s1 and s2 at the edges of their closed ranges (both laws)
ANCH_LEN = """    if len(run) > 16:            # 2^53 - 1 has 16 decimal digits
        return None
    v = int(run)"""
both("int-before-measure", "s2.2 a digit run of any length",
     "the run is converted before its length is measured, by a conversion that refuses a run past 4300 digits",
     ANCH_LEN, '    if len(run) > 4300:\n        raise ValueError("the conversion refuses a run this long")\n    v = int(run)')
P15 = """    \"\"\"s2.5 tests 1 through 5.  Returns the parsed value or raises Fault.\"\"\"
    try:
        b.decode("utf-8")"""


def lenient(pat, fn):
    return P15.replace("    try:\n", "    import re\n    b = re.sub(%r, %s, b)\n    try:\n" % (pat, fn), 1)


UTF3 = 'lambda m: (lambda cp: chr(cp).encode("utf-8"))(((m.group(0)[1] & 0x3f) << 6) | (m.group(0)[2] & 0x3f))'
UTF4 = ('lambda m: (lambda cp: ("\\ufffd" if 0xD800 <= cp <= 0xDFFF else chr(cp)).encode("utf-8"))'
        '(((m.group(0)[1] & 0x3f) << 12) | ((m.group(0)[2] & 0x3f) << 6) | (m.group(0)[3] & 0x3f))')
both("utf8-overlong-2-c1", "s1 UTF-8 shortest form", "only the lead byte C0 is refused as overlong; C1 xx is admitted and decoded",
     P15, lenient(rb"\xc1[\x80-\xbf]", 'lambda m: bytes([0x40 | (m.group(0)[1] & 0x3f)])'))
both("utf8-overlong-3", "s1 UTF-8 shortest form", "a three-byte sequence E0 80..9F xx (an overlong form) is admitted and decoded",
     P15, lenient(rb"\xe0[\x80-\x9f][\x80-\xbf]", UTF3))
both("utf8-overlong-4", "s1 UTF-8 shortest form", "a four-byte sequence F0 80..8F xx xx (an overlong form) is admitted and decoded",
     P15, lenient(rb"\xf0[\x80-\x8f][\x80-\xbf][\x80-\xbf]", UTF4))
both("utf8-low-surrogate", "s1 UTF-8 no U+D800-U+DFFF", "only the high half ED A0..AF is refused; an encoded low surrogate ED B0..BF xx passes as U+FFFD",
     P15, lenient(rb"\xed[\xb0-\xbf][\x80-\xbf]", 'lambda m: "\\ufffd".encode("utf-8")'))
SUR = """                if 0xD800 <= cp <= 0xDFFF:
                    raise Fault("E_JSON")
                parts.append(chr(cp))"""
both("escape-surrogate-top-open", "s2.3 U+D800-U+DFFF", "the surrogate range of a \\u escape read as half-open, U+DFFF admitted",
     SUR, """                if 0xD800 <= cp < 0xDFFF:
                    raise Fault("E_JSON")
                parts.append(chr(cp) if cp != 0xDFFF else "\\ufffd")""")
RAW1 = "                if c == 0x22 or c == 0x5C or c < 0x20:\n"
RAW2 = """            if c < 0x20:
                raise Fault("E_JSON")
            i += 1                          # consume the backslash"""
for _p, _f in (("c-", "chccanon.py"), ("p-", "chpcanon.py")):
    reading(_p + "raw-control-top-1e", "charter" if _p == "c-" else "proposal", "s2.3 a raw byte 0x00-0x1F",
            "a raw 0x1F inside a string is admitted", (_f, RAW1, RAW1.replace("0x20", "0x1F")), (_f, RAW2, RAW2.replace("0x20", "0x1F")))
ESCE = """    0x0A: b"\\\\n", 0x0C: b"\\\\f", 0x0D: b"\\\\r",
}"""
both("encoder-set-escaped", "s2.4 item 3 raw, never escaped",
     "an encoder that escapes < > & and U+2028 U+2029 writes the canonical form",
     ESCE, ESCE.replace("\n}", ' 0x3C: b"\\\\u003c", 0x3E: b"\\\\u003e", 0x26: b"\\\\u0026", 0x2028: b"\\\\u2028", 0x2029: b"\\\\u2029",\n}'))
TXT = """        v = self.value(0)
        self.ws()
        if self.i != self.n:"""
both("trailing-bom-is-space", "s2.5 EF BB BF outside a string", "a byte order mark after the value is skipped as whitespace",
     TXT, """        v = self.value(0)
        self.ws()
        if self.b[self.i:self.i + 3] == b"\\xef\\xbb\\xbf":
            self.i += 3
        if self.i != self.n:""")
reading("p-name-nonempty-after-trim", "proposal", "s3.4 a non-empty skeleton string", "non-empty is read after spaces are trimmed",
        ("chplaw.py", """def is_skeleton_nonempty(v):
    if not isinstance(v, str) or len(v) == 0:""", """def is_skeleton_nonempty(v):
    if not isinstance(v, str) or len(v.strip(" ")) == 0:"""))


# ==========================================================================
# the run
# ==========================================================================

def batch(law, core_dir, corpus, argvs):
    p = subprocess.run([sys.executable, "-I", "-B", os.path.join(ROOT, "batch.py"), law, "--core", core_dir],
                       input="".join(json.dumps(a) + "\n" for a in argvs).encode("utf-8"), capture_output=True, cwd=corpus)
    if p.returncode != 0:
        return None
    return p.stdout.decode("utf-8").split("\n")[:-1]


def build_variant(tmp, r):
    rid, law, _clause, _other, edits = r
    d, files, _c = CORE[law]
    out = os.path.join(tmp, "variants", rid)
    os.makedirs(out)
    for f in files:
        shutil.copy(os.path.join(ROOT, d, f), os.path.join(out, f))
    for f, text, repl in edits:
        p = os.path.join(out, f)
        s = open(p, encoding="utf-8").read()
        if s.count(text) != 1:
            raise SystemExit("%s: the anchor occurs %d times in %s" % (rid, s.count(text), f))
        open(p, "w", encoding="utf-8").write(s.replace(text, repl))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--seeds", default="1-6")
    ap.add_argument("--only", default="")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    rows = [r for r in READINGS if not a.only or r[0] in a.only.split(",")]
    if a.list:
        for rid, law, clause, other, _ in rows:
            print("%-36s %-8s %-22s %s" % (rid, law, clause, other))
        return 0
    lo, _, hi = a.seeds.partition("-")
    seeds = list(range(int(lo), int(hi or lo) + 1))
    tmp = tempfile.mkdtemp(prefix="chelek-readings-")
    bad = 0
    try:
        variants = {r[0]: build_variant(tmp, r) for r in rows}
        caught = {r[0]: {} for r in rows}
        for n in seeds:
            tree = os.path.join(tmp, "seed%d" % n)
            seedtree.build(n, tree)
            for law, (d, _files, corp) in CORE.items():
                corpus = os.path.join(tree, corp)
                m = json.load(open(os.path.join(corpus, "manifest.json"), encoding="utf-8"))
                argvs = [c["argv"] if "argv" in c else [c["cmd"]] + c["args"] for c in m["cases"]]
                base = batch(law, os.path.join(ROOT, d), corpus, argvs)
                assert base is not None and len(base) == len(argvs)
                mine = [r for r in rows if r[1] == law]
                with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
                    outs = list(ex.map(lambda r: batch(law, variants[r[0]], corpus, argvs), mine))
                for r, got in zip(mine, outs):
                    if got is None or len(got) != len(base):
                        caught[r[0]][n] = ("crashed", [])
                    else:
                        hits = [m["cases"][i]["slug"] for i in range(len(base)) if got[i] != base[i]]
                        caught[r[0]][n] = (len(hits), hits[:3])
        for rid, law, clause, other, _ in rows:
            per = caught[rid]
            missed = [n for n in seeds if per[n][0] == 0]
            crashed = [n for n in seeds if per[n][0] == "crashed"]
            status = "MISSED at seeds %s" % missed if missed else ("crashed at %s" % crashed if crashed else "caught")
            if missed or crashed:
                bad += 1
            print("%-36s %-8s %s  %s  e.g. %s" % (rid, law, status, " ".join(str(per[n][0]) for n in seeds), ", ".join(per[seeds[0]][1])))
        print("=== %d readings, %d seeds, %d not caught at every seed" % (len(rows), len(seeds), bad))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
