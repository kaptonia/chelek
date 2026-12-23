#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Shared helpers of the two CHELEK corpus generators.

Tooling: canonical bytes and keccak256 from the two copies beside this file
(toolcanon.py, toolkeccak.py), addresses drawn at random.  Everything that is a prediction of one of the two laws
(the founding digest, the CREATE2 addresses, the walk, the calendar bound,
the proposal digest, the four readings, the tokens) is written here or
in the generators from the texts alone, as a third opinion beside the
criterion and the candidates.  The walk here steps minute by minute with a
whole-week skip and no word arithmetic, so that it shares no algorithm with
the criterion's word stepping.
"""
import hashlib
import json
import os
import random
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
from toolcanon import Obj, canon                                 # noqa: E402
from toolkeccak import keccak256                                 # noqa: E402

RNG = random.Random(1)
KEYS = {}
WEEK = 10080
ZERO20 = "0x" + "00" * 20
ZERO32 = "0x" + "00" * 32
DEPLOYER = "0x4e59b44847b379578588920ca78fbf26c0b4956c"


def seed(n):
    global RNG
    RNG = random.Random(n)
    KEYS.clear()


def J(x):
    if isinstance(x, dict):
        return Obj([(k, J(v)) for k, v in x.items()])
    if isinstance(x, list):
        return [J(e) for e in x]
    return x


def cbytes(x):
    return canon(J(x))


def cbytes_unsorted(pairs):
    """Canonical bytes with the member order as written (a deliberately
    non-canonical spelling)."""
    out = b"{"
    first = True
    for k, v in pairs:
        if not first:
            out += b","
        first = False
        out += canon(k) + b":" + canon(J(v))
    return out + b"}"


def hx(b):
    return "0x" + b.hex()


def sha(b):
    return hx(hashlib.sha256(b).digest())


def addr(tag):
    if tag not in KEYS:
        KEYS[tag] = "0x%040x" % RNG.getrandbits(160)
    return KEYS[tag]


LETTERED = "0x" + "ab" * 20   # an address with letters at every seed, for the uppercase cases


def H32():
    return "0x%064x" % RNG.getrandbits(256)


def H20():
    return "0x%040x" % RNG.getrandbits(160)


def w(x):
    if isinstance(x, bool):
        return (1 if x else 0).to_bytes(32, "big")
    if isinstance(x, int):
        return x.to_bytes(32, "big")
    b = bytes.fromhex(x[2:]) if isinstance(x, str) else x
    return bytes(32 - len(b)) + b


def th(s):
    return keccak256(s.encode("ascii"))


# --------------------------------------------------------------------------
# masks (chelek.charter/1 s4), this generator's own reading
# --------------------------------------------------------------------------

def mask_from_minutes(minutes):
    """Forty hex32 words with the given minute indices set."""
    words = [0] * 40
    for m in minutes:
        words[m // 256] |= 1 << (m % 256)
    return ["0x%064x" % x for x in words]


def office_hours(start_h=9, end_h=17, days=(0, 1, 2, 3, 4)):
    ms = []
    for d in days:
        for m in range(d * 1440 + start_h * 60, d * 1440 + end_h * 60):
            ms.append(m)
    return ms


def all_week():
    return list(range(WEEK))


def words_of(mask):
    return [int(x[2:], 16) for x in mask]


def watched_set(mask):
    words = words_of(mask)
    return {i for i in range(WEEK) if (words[i // 256] >> (i % 256)) & 1}


def minute(offset, t):
    return (t // 60 + offset + 4320) % WEEK


def deadline(offset, mask, t, wnd):
    """s5.2 as written: the least T with A(t, T) = wnd, walked a minute at a
    time with whole weeks skipped by the count."""
    ws = watched_set(mask)
    per_week = len(ws) * 60
    rem = wnd
    cur = t
    # whole weeks first, leaving at least one attention second to find
    if rem > per_week:
        weeks = (rem - 1) // per_week
        rem -= weeks * per_week
        cur += weeks * WEEK * 60
    while True:
        if minute(offset, cur) in ws:
            left = 60 - cur % 60
            if rem <= left:
                return cur + rem
            rem -= left
            cur += left
        else:
            cur += 60 - cur % 60


def bound(offset, mask, wnd):
    """s5.5 as written: the greatest span over every minute start."""
    ws = watched_set(mask)
    if len(ws) == WEEK:
        return wnd
    best = 0
    for i in range(WEEK):
        if i in ws or ((i - 1) % WEEK) not in ws:
            continue
        t = ((i - offset - 4320) % WEEK + 2 * WEEK) * 60
        span = deadline(offset, mask, t, wnd) - t
        if span > best:
            best = span
    return best


def deadline_ps(offset, mask, t, wnd):
    """s5.2 by counting: with F(T) the attention seconds from the start of absolute minute 0 to
    T, the deadline is the least T with F(T) = F(t) + wnd.  Prefix sums over the week and no
    stepping at all, so the seeded cases are predicted by an algorithm that is neither the
    criterion's word stepping nor the minute walk above; the generator checks the two here
    against each other on every seeded walk whose minute walk is short enough to run."""
    ws = sorted(watched_set(mask))
    wset = set(ws)
    pre, n = [0] * (WEEK + 1), 0
    for i in range(WEEK):
        pre[i] = n
        if i in wset:
            n += 1
    pre[WEEK] = n
    per_week = n * 60
    M = t // 60 + offset + 4320
    F = (M // WEEK) * per_week + pre[M % WEEK] * 60 + (t % 60 if (M % WEEK) in wset else 0)
    target = F + wnd
    weeks = (target - 1) // per_week
    r = target - weeks * per_week
    k = (r - 1) // 60
    s = r - k * 60
    return (weeks * WEEK + ws[k] - offset - 4320) * 60 + s


def bound_ps(offset, mask, wnd):
    """s5.5 over every gap start, each walk by deadline_ps."""
    ws = watched_set(mask)
    if len(ws) == WEEK:
        return wnd
    best = 0
    for i in range(WEEK):
        if i in ws or ((i - 1) % WEEK) not in ws:
            continue
        t = ((i - offset - 4320) % WEEK + 2 * WEEK) * 60
        span = deadline_ps(offset, mask, t, wnd) - t
        if span > best:
            best = span
    return best


# --------------------------------------------------------------------------
# the founding digest and the addresses (s6), this generator's own reading
# --------------------------------------------------------------------------

TYPE_HOLDER = "Holder(address holder,uint256 seats)"
TYPE_FOUNDING = ("Founding(uint256 chain,bytes32 charterHash,uint256 seats,uint256 window,uint256 offset,"
                 "uint256[40] mask,Holder[] holders)" + TYPE_HOLDER)


def founding_digest(c, charter_bytes):
    hs = b"".join(keccak256(th(TYPE_HOLDER) + w(h["holder"]) + w(h["seats"])) for h in c["holders"])
    mask = b"".join(w(x) for x in words_of(c["mask"]))
    return keccak256(th(TYPE_FOUNDING) + w(c["chain"]) + hashlib.sha256(charter_bytes).digest() + w(c["seats"])
                     + w(c["window"]) + w(c["offset"]) + keccak256(mask) + keccak256(hs))


def initcode(logic):
    return (bytes.fromhex("3d602d80600a3d3981f3363d3d373d3d3d363d73") + bytes.fromhex(logic[2:])
            + bytes.fromhex("5af43d82803e903d91602b57fd5bf3"))


def proxy_codehash(logic):
    return hx(keccak256(initcode(logic)[10:]))


def create2(deployer, salt, inithash):
    return hx(keccak256(b"\xff" + bytes.fromhex(deployer[2:]) + salt + inithash)[12:])


def company_of(c, charter_bytes, logic):
    return create2(DEPLOYER, founding_digest(c, charter_bytes), keccak256(initcode(logic)))


def wallet_of(company, wlogic):
    return create2(company, (0).to_bytes(32, "big"), keccak256(initcode(wlogic)))


def ledger_of(company, glogic):
    """s6.2: the second organ, under the salt word(1)."""
    return create2(company, (1).to_bytes(32, "big"), keccak256(initcode(glogic)))


# --------------------------------------------------------------------------
# the proposal digest and the readings (chelek.proposal/1 s4)
# --------------------------------------------------------------------------

TYPE_CALL = "Call(address to,uint256 value,bytes data)"
TYPE_ISSUE = "Issue(address holder,address payer,uint256 seats,uint256 amount)"
TYPE_PROPOSAL = ("Proposal(uint256 chain,uint256 window,Call[] calls,address token,uint256 share,Issue[] issue)"
                 + TYPE_CALL + TYPE_ISSUE)
STRUCTURAL = ("setSchedule(uint256,uint256,uint256[40])", "setSuccessor(address)", "appoint(address,string[])",
              "setRetention(address,uint16,uint256,uint32)",
              "affirm(uint256)", "transferSeats(address,uint256)", "approveSeats(address,uint256)",
              "bindWallet(address,address)", "allow(address,address,uint256)",
              "declare(address)", "accede(address)", "record(uint256,address)", "strike(uint256)")


def selector(s):
    return keccak256(s.encode("ascii"))[:4]


def proposal_digest(p):
    calls = b"".join(keccak256(th(TYPE_CALL) + w(c["to"]) + w(int(c["value"])) + keccak256(bytes.fromhex(c["data"][2:])))
                     for c in p["calls"])
    issue = b"".join(keccak256(th(TYPE_ISSUE) + w(e["holder"]) + w(e["payer"]) + w(e["seats"]) + w(int(e["amount"])))
                     for e in p.get("issue", []))
    return keccak256(th(TYPE_PROPOSAL) + w(p["chain"]) + w(p.get("window", 0)) + keccak256(calls)
                     + w(p.get("token", ZERO20)) + w(int(p.get("share", "0"))) + keccak256(issue))


def structural(p):
    if "issue" in p:
        return True
    sels = {selector(s) for s in STRUCTURAL}
    for c in p["calls"]:
        d = bytes.fromhex(c["data"][2:])
        if len(d) >= 4 and d[:4] in sels:
            return True
    return False


def contribution(p):
    """s4.3 as written: share present and the integer it spells nonzero."""
    return "share" in p and int(p["share"]) != 0


def priced(p):
    """s4.3 as written: issue present and some element's amount nonzero."""
    return any(int(e["amount"]) != 0 for e in p.get("issue", []))


def gated(p):
    """s4.3 as written: issue present and some element whose amount is nonzero or whose payer and
    holder spell different addresses."""
    return any(int(e["amount"]) != 0 or bytes.fromhex(e["payer"][2:]) != bytes.fromhex(e["holder"][2:])
               for e in p.get("issue", []))


# --------------------------------------------------------------------------
# seeded draws: the content a seed changes
# --------------------------------------------------------------------------

def draw_mask(kind=None):
    """A mask of forty words by one of several shapes, drawn from RNG."""
    kind = kind or RNG.choice(("blocks", "sparse", "dense", "single", "bits", "daily"))
    if kind == "blocks":
        ms = set()
        for _ in range(RNG.randint(1, 6)):
            a = RNG.randrange(WEEK)
            for m in range(a, a + RNG.randint(1, 900)):
                ms.add(m % WEEK)
    elif kind == "sparse":
        ms = set(RNG.sample(range(WEEK), RNG.randint(1, 12)))
    elif kind == "dense":
        ms = set(range(WEEK)) - set(RNG.sample(range(WEEK), RNG.randint(1, 12)))
    elif kind == "single":
        ms = {RNG.randrange(WEEK)}
    elif kind == "bits":
        k = RNG.randint(2, 9)
        ms = {m for m in range(WEEK) if RNG.randrange(k) == 0} or {0}
    else:
        a, b = sorted(RNG.sample(range(1440), 2))
        days = RNG.sample(range(7), RNG.randint(1, 7))
        ms = {d * 1440 + m for d in days for m in range(a, b)} or {0}
    return mask_from_minutes(sorted(ms))


def draw_window():
    return RNG.choice((1, 59, 60, 61, RNG.randint(1, 3600), RNG.randint(3600, 400000), RNG.randint(1, (1 << 40))))


def draw_second():
    return RNG.choice((RNG.randrange(1 << 31), RNG.randrange(1 << 33), RNG.randrange(1 << 53), RNG.randrange(604800 * 3)))


def draw_holders(n):
    hs, total = [], 0
    for i in range(n):
        s = RNG.choice((1, 1, 2, RNG.randint(1, 1000), RNG.randint(1, 1 << 30)))
        hs.append({"holder": H20nz(), "seats": s})
        total += s
    return hs, total


def H20nz():
    while True:
        a = H20()
        if a != ZERO20:
            return a


def draw_bytes(n):
    return bytes(RNG.getrandbits(8) for _ in range(n))


# --------------------------------------------------------------------------
# the forms of s1, spelling by spelling: one table a form, applied to every member of that form
# --------------------------------------------------------------------------

def hex_misspellings(v):
    """Spellings of the right length and prefix that fail a hex form on its digit alphabet alone:
    (tag, value, what it is).  `v` is a well-formed hex string of at least four bytes."""
    mid = 2 + (len(v) - 2) // 2
    mid -= mid % 2
    return (("g", v[:-1] + "g", "a digit outside 0-9a-f"),
            ("underscore", v[:mid] + "_" + v[mid + 1:], "an underscore among the digits"),
            ("spaces", v[:mid] + "  " + v[mid + 2:], "two spaces where a byte's digits stand"))


DEC_MISSPELLINGS = (("underscore", "1_0", "an underscore between digits"),
                    ("trailing_space", "5 ", "a space after the digits"),
                    ("binary_prefix", "0b1", "a radix prefix"))
# A digit string of any length has an answer.  The first is one digit longer than the bound it
# is measured against; the second is past the 4300 digits at which a common integer conversion
# refuses to convert at all, so that a reader that converts before it measures is caught.
LONG_DIGITS = (("one_digit_over", None, "one digit more than the bound has"),
               ("4301_digits", "9" * 4301, "4301 digits"))


# --------------------------------------------------------------------------
# the canonical family: s2 of both laws, which each law states in full
# --------------------------------------------------------------------------

def canon_family(root_tok, missing_tok):
    """Byte strings that try the canonical form of s2 where the two laws say the same thing,
    each with the token predicted by hand from the text: a byte string that passes s2.5 and whose
    root is no object fails `root_tok`; one that passes and is an object without the required
    members fails `missing_tok`.  Yields (slug, bytes, note, token, group, side): `group` names
    the boundary the case witnesses and `side` is 0 for the side s2.5 passes and 1 for the side
    it refuses, so that each generator assembles its boundary rows from this one list."""
    P, R, M = "passes s2.5; ", root_tok, missing_tok
    md = lambda inner: b'{"x_md":"' + inner + b'"}'  # noqa: E731
    F = []

    def f(slug, b, note, tok, group, side):
        F.append(("cf_" + slug, b, note, tok, group, side))
    g = "§2.4 item 3: the two-character escapes and the lowercase \\u00 escape, each the only canonical spelling"
    f("escape_backslash", b'"a\\\\b"', P + "\\\\ is the canonical spelling of a backslash", R, g, 0)
    f("escape_quote", b'"a\\"b"', P + "\\\" is the canonical spelling of a quotation mark", R, g, 0)
    f("escape_short_five", md(b"\\b\\t\\n\\f\\r"), P + "the five short escapes inside a prose string", M, g, 0)
    f("escape_u0001", md(b"\\u0001"), P + "U+0001 as \\u0001", M, g, 0)
    f("escape_u001f", md(b"\\u001f"), P + "U+001F as \\u001f", M, g, 0)
    f("escape_u0000", md(b"\\u0000"), P + "U+0000 as \\u0000", M, g, 0)
    f("prose_encoder_set_raw", md(b"<>&'\xe2\x80\xa8\xe2\x80\xa9"),
      P + "the characters a common encoder escapes (< > & ' U+2028 U+2029), each raw, the only canonical spelling", M, g, 0)
    f("escape_solidus", b'"\\/"', "s2.4: an escaped solidus decodes to / whose canonical spelling is raw", "E_NOT_CANONICAL", g, 1)
    f("escape_u0008", md(b"\\u0008"), "s2.4: U+0008 is spelled \\b and never \\u0008", "E_NOT_CANONICAL", g, 1)
    f("escape_u000a", md(b"\\u000a"), "s2.4: U+000A is spelled \\n", "E_NOT_CANONICAL", g, 1)
    f("escape_u007f", md(b"\\u007f"), "s2.4: U+007F is emitted raw, never escaped", "E_NOT_CANONICAL", g, 1)
    f("escape_u0080", md(b"\\u0080"), "s2.4: the C1 range is emitted raw", "E_NOT_CANONICAL", g, 1)
    f("escape_u00e9_upper", md(b"\\u00E9"), "s2.4: an escaped scalar value above U+001F is spelled raw", "E_NOT_CANONICAL", g, 1)
    f("escape_u0041", b'"\\u0041"', "s2.4: an escaped letter is spelled raw", "E_NOT_CANONICAL", g, 1)
    f("escape_ud7ff", md(b"\\ud7ff"), "s2.4: U+D7FF, the scalar value below the surrogate range, is an escape the grammar admits and is spelled raw", "E_NOT_CANONICAL", g, 1)
    f("escape_ue000", md(b"\\ue000"), "s2.4: U+E000, the scalar value above the surrogate range, likewise", "E_NOT_CANONICAL", g, 1)
    g = "§2.3 prose strings carry any scalar value raw: U+007F, the C1 range, U+FEFF, U+10FFFF"
    f("prose_del_raw", md(b"\x7f"), P + "a raw U+007F inside a prose string", M, g, 0)
    f("prose_c1_raw", md(b"\xc2\x80"), P + "a raw U+0080 inside a prose string", M, g, 0)
    f("prose_feff_raw", md(b"\xef\xbb\xbfx"), P + "U+FEFF inside a prose string is carried like any scalar value", M, g, 0)
    f("prose_10ffff", md(b"\xf4\x8f\xbf\xbf"), P + "U+10FFFF, the last scalar value", M, g, 0)
    f("prose_nested", b'{"x_md":{"k":["\xc3\xa9",{"y":"\xc3\xa9"}]}}', P + "a prose subtree reaches every string value at any depth within it", M, g, 0)
    f("value_feff_skeleton", b'"\xef\xbb\xbf"', "s2.3: U+FEFF in a skeleton string is refused like any scalar value above U+007E", "E_VALUE_CHARSET", g, 1)
    f("value_e9_skeleton", b'"\xc3\xa9"', "s2.3: a root string is a skeleton string", "E_VALUE_CHARSET", g, 1)
    f("value_escaped_backspace", b'"\\b"', "s2.3: the charset is decided after escape decoding; U+0008 outside prose", "E_VALUE_CHARSET", g, 1)
    f("value_escaped_e9", b'"\\u00E9"', "s2.5 order: test 5 before test 6; the escape decodes to a scalar value the charset refuses", "E_VALUE_CHARSET", g, 1)
    f("prose_key_charset", b'{"x_md":{"\xc3\xa9":1}}', "s2.3: keys inside a prose subtree remain keys", "E_KEY_CHARSET", g, 1)
    g = "§2.5 test 2: the grammar's refusals inside a string"
    f("string_ok_plain", b'"plain ~ text"', P + "a skeleton string at the root", R, g, 0)
    f("string_unterminated", b'"abc', "s2.5: a proper prefix of a JSON text", "E_JSON", g, 1)
    f("string_ends_after_backslash", b'"ab\\', "s2.5: the bytes end after a backslash", "E_JSON", g, 1)
    f("string_u_truncated", b'"\\u00', "s2.5: a \\u escape cut short", "E_JSON", g, 1)
    f("string_u_truncated_closed", b'"\\u00"', "s2.5: a \\u escape of two digits and a quotation mark", "E_JSON", g, 1)
    f("string_u_not_hex", b'"\\u00zz"', "s2.5: a \\u escape with a byte that is no hexadecimal digit", "E_JSON", g, 1)
    f("string_unknown_escape", b'"\\q"', "s2.5: an escape RFC 8259 does not list", "E_JSON", g, 1)
    f("string_raw_nul", b'"a\x00b"', "s2.3: a raw control byte inside a string", "E_JSON", g, 1)
    f("string_surrogate_upper", b'"\\uD800"', "s2.3: a surrogate escape in uppercase digits", "E_JSON", g, 1)
    f("string_surrogate_low_alone", md(b"\\udc00"), "s2.3: a low surrogate escape inside a prose string", "E_JSON", g, 1)
    f("string_surrogate_top", md(b"\\udfff"), "s2.3: U+DFFF, the last code point of the surrogate range", "E_JSON", g, 1)
    f("string_raw_1f", md(b"\x1f"), "s2.3: a raw 0x1F, the last control byte", "E_JSON", g, 1)
    g = "§2.5 test 2: the grammar's refusals outside a string"
    f("lit_true", b"true", P + "the literal true at the root", R, g, 0)
    f("lit_false", b"false", P + "the literal false at the root", R, g, 0)
    f("int_zero", b"0", P + "the integer zero at the root", R, g, 0)
    f("array_canonical", b'[1,"a",null,[],{}]', P + "an array of five values with no byte between the pieces", R, g, 0)
    f("empty", b"", "s2.5: the empty byte string is a proper prefix of a JSON text", "E_JSON", g, 1)
    f("space_only", b" ", "s2.5: whitespace and no value", "E_JSON", g, 1)
    f("lit_prefix", b"tru", "s2.5: a literal cut short", "E_JSON", g, 1)
    f("lit_trailing", b"truex", "s2.5: a byte after the value", "E_JSON", g, 1)
    f("two_values", b"true false", "s2.5: a second value after the first", "E_JSON", g, 1)
    f("lit_upper", b"True", "s2.5: an unknown literal", "E_JSON", g, 1)
    f("object_no_colon", b'{"a" 1}', "s2.5: a member without its colon", "E_JSON", g, 1)
    f("object_key_not_string", b"{1:2}", "s2.5: a member name that is no string; a member-name position is never a value position, so the digit names no E_NUMBER", "E_JSON", g, 1)
    f("object_unterminated", b'{"a":1', "s2.5: an object cut short", "E_JSON", g, 1)
    f("object_trailing_comma", b'{"a":1,}', "s2.5: a comma before the closing brace", "E_JSON", g, 1)
    f("object_extra_brace", b'{"a":1}}', "s2.5: a byte after the value", "E_JSON", g, 1)
    f("array_trailing_comma", b"[1,]", "s2.5: a comma before the closing bracket", "E_JSON", g, 1)
    f("array_leading_comma", b"[,1]", "s2.5: a comma where a value is admitted", "E_JSON", g, 1)
    f("array_unterminated", b"[1,", "s2.5: an array cut short", "E_JSON", g, 1)
    f("array_extra_bracket", b"[]]", "s2.5: a byte after the value", "E_JSON", g, 1)
    f("array_cut_after_item", b"[1", "s2.5: an array cut short after an element", "E_JSON", g, 1)
    f("object_cut_after_comma", b'{"a":1,', "s2.5: an object cut short after a comma", "E_JSON", g, 1)
    f("object_cut_after_brace", b"{", "s2.5: an object cut short after its brace", "E_JSON", g, 1)
    f("form_feed", b"\x0ctrue", "s2.5: a form feed is no whitespace of RFC 8259", "E_JSON", g, 1)
    f("nul_byte", b"\x00", "s2.5: a NUL outside a string", "E_JSON", g, 1)
    f("bom_after_value", b"true\xef\xbb\xbf", "s2.5: EF BB BF after the value, outside a string", "E_JSON", g, 1)
    f("bom_inside_object", b"{\xef\xbb\xbf}", "s2.5: EF BB BF where a member name is admitted, outside a string", "E_JSON", g, 1)
    g = "§2.1, §2.2 a value position of numeric shape: an integer of the universe, and every other run"
    f("int_max", b"9007199254740991", P + "2^53 - 1 at the root", R, g, 0)
    f("int_in_array", b"[0,9007199254740991]", P + "zero and 2^53 - 1 as elements", R, g, 0)
    f("num_2p53", b"9007199254740992", "s2.2: 2^53", "E_NUMBER", g, 1)
    f("num_17_digits", b"10000000000000000", "s2.2: seventeen digits", "E_NUMBER", g, 1)
    f("num_double_zero", b"00", "s2.2: a leading zero", "E_NUMBER", g, 1)
    f("num_minus_zero", b"-0", "s2.1: a sign", "E_NUMBER", g, 1)
    f("num_minus_alone", b"-", "s2.1: the run is the sign alone", "E_NUMBER", g, 1)
    f("num_plus_alone", b"+", "s2.1: a value position whose first byte is +", "E_NUMBER", g, 1)
    f("num_dot_alone", b".", "s2.1: a value position whose first byte is .", "E_NUMBER", g, 1)
    f("num_exponent_upper", b"1E5", "s2.1: an exponent", "E_NUMBER", g, 1)
    f("num_trailing_dot", b"1.", "s2.1: the run 1. is no integer", "E_NUMBER", g, 1)
    f("num_run_then_letter", b"12e", "s2.1: the run 12e is no integer", "E_NUMBER", g, 1)
    f("num_in_array_after_ws", b"[ 01]", "s2.1: a value position is one whether or not whitespace precedes it", "E_NUMBER", g, 1)
    f("num_after_bracket", b"[-]", "s2.1: the position after an array's [ is a value position", "E_NUMBER", g, 1)
    for tag, digits, what in LONG_DIGITS[1:]:
        f("num_%s" % tag, digits.encode("ascii"), "s2.2: a run of %s at the root, measured before it is converted" % what, "E_NUMBER", g, 1)
        f("num_%s_in_array" % tag, b"[" + digits.encode("ascii") + b"]", "s2.2: a run of %s as an element" % what, "E_NUMBER", g, 1)
    g = "§2.5 test 6: insignificant whitespace and member order"
    f("order_upper_before_lower", b'{"A":2,"a":1}', P + "bytewise order puts A before a", M, g, 0)
    f("order_prefix_first", b'{"a":1,"aa":2}', P + "a proper prefix orders first", M, g, 0)
    f("ws_leading_space", b" true", "s2.5: a leading space", "E_NOT_CANONICAL", g, 1)
    f("ws_leading_tab", b"\ttrue", "s2.5: a leading tab", "E_NOT_CANONICAL", g, 1)
    f("ws_trailing_cr", b"true\r", "s2.5: a trailing carriage return", "E_NOT_CANONICAL", g, 1)
    f("ws_in_array", b"[1, 2]", "s2.5: a space after a comma", "E_NOT_CANONICAL", g, 1)
    f("ws_before_colon", b'{"a" :1}', "s2.5: a space before a colon", "E_NOT_CANONICAL", g, 1)
    f("order_lower_before_upper", b'{"a":1,"A":2}', "s2.4: a before A is not bytewise order", "E_NOT_CANONICAL", g, 1)
    f("order_longer_first", b'{"aa":2,"a":1}', "s2.4: the longer key before its prefix", "E_NOT_CANONICAL", g, 1)
    g = "§2.5 test 1: UTF-8 exactly as RFC 3629"
    f("utf8_overlong", b'"\xc0\xaf"', "s1: a scalar value in other than its shortest form", "E_UTF8", g, 1)
    f("utf8_lead_c1", b'"\xc1\xbf"', "s1: C1 BF, the last two-byte overlong form", "E_UTF8", g, 1)
    f("utf8_overlong_three", b'"\xe0\x80\x80"', "s1: E0 80 80, the first three-byte overlong form", "E_UTF8", g, 1)
    f("utf8_overlong_three_top", b'"\xe0\x9f\xbf"', "s1: E0 9F BF, the last three-byte overlong form", "E_UTF8", g, 1)
    f("utf8_overlong_four", b'"\xf0\x8f\xbf\xbf"', "s1: F0 8F BF BF, the last four-byte overlong form", "E_UTF8", g, 1)
    f("utf8_low_surrogate", b'"\xed\xb0\x80"', "s1: a byte sequence encoding U+DC00", "E_UTF8", g, 1)
    f("utf8_surrogate_top", b'"\xed\xbf\xbf"', "s1: a byte sequence encoding U+DFFF", "E_UTF8", g, 1)
    f("utf8_surrogate", b'"\xed\xa0\x80"', "s1: a byte sequence encoding U+D800", "E_UTF8", g, 1)
    f("utf8_above_max", b'"\xf4\x90\x80\x80"', "s1: a byte sequence encoding a value above U+10FFFF", "E_UTF8", g, 1)
    f("utf8_truncated", b'"\xe4\xb8"', "s1: a sequence cut short before the closing quotation mark", "E_UTF8", g, 1)
    f("utf8_lone_continuation", b'"\x80"', "s1: a continuation byte alone", "E_UTF8", g, 1)
    f("utf8_after_json_fault", b"[1,]\xff", "s2.5: test 1 ranges over the whole length, whatever test 2 would have reached", "E_UTF8", g, 1)
    f("utf8_four_bytes_ok", md(b"\xf0\x9f\x98\x80"), P + "a four-byte sequence inside a prose string", M, g, 0)
    f("utf8_first_three", md(b"\xe0\xa0\x80"), P + "E0 A0 80, U+0800, the first scalar value of three bytes", M, g, 0)
    f("utf8_first_four", md(b"\xf0\x90\x80\x80"), P + "F0 90 80 80, U+10000, the first scalar value of four bytes", M, g, 0)
    f("utf8_below_surrogates", md(b"\xed\x9f\xbf"), P + "ED 9F BF, U+D7FF, the scalar value below the surrogate range", M, g, 0)
    f("utf8_above_surrogates", md(b"\xee\x80\x80"), P + "EE 80 80, U+E000, the scalar value above the surrogate range", M, g, 0)
    g = "§2.5 test 3: distinct keys after escape decoding, at every depth"
    f("dup_nested", b'{"a":[{"k":1,"k":2}]}', "s2.5: a repeated key inside an array inside an object", "E_DUP_KEY", g, 1)
    f("dup_by_escape", b'{"a":1,"\\u0061":2}', "s2.5: the keys are distinct after escape decoding or not at all; test 3 before test 6", "E_DUP_KEY", g, 1)
    f("dup_none_same_key_two_objects", b'[{"k":1},{"k":2}]', P + "one key in two objects repeats nothing", R, g, 0)
    g = "§2.5 test 2: depth 128 and 129 where the 129th container is an object"
    f("depth_128_object_innermost", b"[" * 127 + b"{}" + b"]" * 127, P + "127 arrays and an object at depth 128", R, g, 0)
    f("depth_129_object_innermost", b"[" * 128 + b"{}" + b"]" * 128, "s2.5: an object opening at depth 129", "E_DEPTH", g, 1)
    f("depth_129_objects", b'{"a":' * 129 + b"1" + b"}" * 129, "s2.5: 129 nested objects", "E_DEPTH", g, 1)
    f("depth_scalar_at_128", b"[" * 128 + b"1" + b"]" * 128, P + "a scalar inside 128 containers opens none", R, g, 0)
    return F


def complete_rows(rows, fills=(), drops=(), swaps=()):
    """The boundary rows with their other sides named: `fills` adds (slug, spec) pairs to a side
    of the row whose name begins with a prefix, `drops` removes such rows, and `swaps` moves the
    named slugs of a row from its second side to its first.  Every prefix must find one row."""
    rows = [(n, list(a), list(b)) for n, a, b in rows]

    def find(prefix):
        hit = [i for i, r in enumerate(rows) if r[0].startswith(prefix)]
        if len(hit) != 1:
            raise SystemExit("boundary prefix %r finds %d rows" % (prefix, len(hit)))
        return hit[0]
    for prefix, side, pairs in fills:
        rows[find(prefix)][1 + side].extend(pairs)
    for prefix, slugs in swaps:
        i = find(prefix)
        moved = [p for p in rows[i][2] if p[0] in slugs]
        assert len(moved) == len(slugs), prefix
        rows[i] = (rows[i][0], rows[i][1] + moved, [p for p in rows[i][2] if p[0] not in slugs])
    for prefix in drops:
        del rows[find(prefix)]
    return rows


def canon_family_rows(fam):
    """The boundary rows of a canonical family, a side a list of (slug, spec)."""
    rows, order = {}, []
    for slug, _b, _note, tok, group, side in fam:
        if group not in rows:
            rows[group] = ([], [])
            order.append(group)
        rows[group][side].append((slug, tok))
    return [(g, rows[g][0], rows[g][1]) for g in order]


# --------------------------------------------------------------------------
# the corpus
# --------------------------------------------------------------------------

class Corpus:
    def __init__(self, root, dirs):
        self.root = root
        self.dirs = dirs
        self.n = {d: 0 for d in dirs}
        self.manifest = []
        for d in dirs:
            p = os.path.join(root, d)
            if os.path.isdir(p):
                shutil.rmtree(p)
            os.makedirs(p, exist_ok=True)

    def write(self, cat, slug, data, ext=".json"):
        self.n[cat] += 1
        name = "%s%03d_%s%s" % (cat[0], self.n[cat], slug, ext)
        path = os.path.join(cat, name)
        with open(os.path.join(self.root, path), "wb") as f:
            f.write(data)
        return path

    def case(self, cmd, args, note, predicted, path=None, slug=None):
        e = {"cmd": cmd, "args": args, "path": path or (args[0] if args else "(none)"), "note": note, "predicted": predicted}
        if slug is None and path and "/" in path:
            slug = path.split("/")[-1].rsplit(".", 1)[0][5:]
        if not slug:
            raise SystemExit("a case without a slug: %r" % (args,))
        e["slug"] = slug
        self.manifest.append(e)

    def argv_case(self, argv, note, predicted, path="(none)", slug=None):
        e = {"argv": argv, "path": path, "note": note, "predicted": predicted}
        if not slug:
            raise SystemExit("a case without a slug: %r" % (argv,))
        e["slug"] = slug
        self.manifest.append(e)

    def finish(self, seed_n, law, harness, vocab, labels_of, boundaries, unobservable):
        """Writes the manifest with its machine fields: the counts by command, the closed
        vocabularies and how many cases witness each label (by the generator's own prediction),
        the labels nothing witnesses, the boundary list, and the boundaries no input observes."""
        slugs = [c["slug"] for c in self.manifest]
        dup = sorted({s for s in slugs if slugs.count(s) > 1})
        if dup:
            raise SystemExit("slugs repeated: %s" % ", ".join(dup))
        known = set(slugs)
        names = [n for n, _, _ in boundaries]
        if len(set(names)) != len(names):
            raise SystemExit("boundary names repeated")
        for name, one, other in boundaries:
            if not one or not other:
                raise SystemExit("boundary %r has a side with no case" % name)
            for s, _spec in one + other:
                if s not in known:
                    raise SystemExit("boundary %r names no case: %s" % (name, s))
        counts, cov = {}, {}
        for c in self.manifest:
            label = c.get("cmd") or (c["argv"][0] if c["argv"] else "(none)")
            counts[label] = counts.get(label, 0) + 1
            for lab in labels_of(c):
                cov[lab] = cov.get(lab, 0) + 1
        man = {"law": law, "harness": harness, "generator": "gen.py", "seed": seed_n, "counts": counts,
               "vocabularies": list(vocab), "coverage": cov,
               "unwitnessed": sorted(v for v in vocab if v not in cov),
               "boundaries": [[n, [list(x) for x in a], [list(x) for x in b]] for n, a, b in boundaries],
               "unobservable": [list(u) for u in unobservable], "cases": self.manifest}
        with open(os.path.join(self.root, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(man, f, indent=1, sort_keys=True, ensure_ascii=False)
        return len(self.manifest)


def fault(token, index=None):
    d = {"ok": False, "token": token}
    if index is not None:
        d["index"] = index
    return d
