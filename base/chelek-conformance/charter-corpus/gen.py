#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen.py - corpus generator for the `chelek.charter/1` convergence run.

Written from docs/chelek-charter-v1.md and HARNESS-CHARTER.md.  Every
prediction is written by hand from the text (or `null` where the case is
harness misuse and the expected outcome is exit 2 with no output); the
digests, addresses, deadlines and bounds an accepted answer carries are
computed by ../gencommon.py's own code, a third opinion beside the
criterion and the candidates, never authoritative.

Usage:  python3 gen.py --seed 1
Populates ./docs and writes manifest.json.
"""
import argparse
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import gencommon as G  # noqa: E402
from gencommon import cbytes, cbytes_unsorted, hx, addr, H32, H20, fault, sha, ZERO20, WEEK, LETTERED  # noqa: E402

C = None
MAX_INT = (1 << 53) - 1
MONDAY = 345600  # 1970-01-05 00:00 UTC, the first Monday


def base(**over):
    c = {"v": "chelek.charter/1", "chain": 1, "seats": 20, "window": 10800, "offset": 480,
         "mask": G.mask_from_minutes(G.office_hours()),
         "holders": [{"holder": addr("a"), "seats": 10}, {"holder": addr("b"), "seats": 6}, {"holder": addr("c"), "seats": 4}],
         "statement_md": "Three founders, one workshop.\n"}
    c.update(over)
    return c


def ok(c, b):
    return {"bound": str(G.bound(c["offset"], c["mask"], c["window"])), "charterHash": sha(b), "ok": True,
            "salt": hx(G.founding_digest(c, b)), "watched": len(G.watched_set(c["mask"]))}


def D(slug, b, note, predicted, cmd="check", extra=None):
    path = C.write("docs", slug, b)
    C.case(cmd, [path] + (extra or []), note, predicted, path=path, slug=slug)
    return path


def OK(slug, c, note):
    b = cbytes(c)
    return D(slug, b, note, ok(c, b)), c


def walk_pred(c, t, w):
    d = G.deadline(c["offset"], c["mask"], t, w)
    e = G.deadline(c["offset"], c["mask"], d, w)
    return {"deadline": str(d), "expiry": str(e), "ok": True}


def local(c, day, hour, minute=0, second=0):
    """The Unix second of `day`/`hour`:`minute`:`second` in the charter's own
    clock, in the week beginning at the first Monday plus 52 weeks."""
    return MONDAY + 52 * WEEK * 60 + ((day * 1440 + hour * 60 + minute) - c["offset"]) * 60 + second


# ==========================================================================
# check
# ==========================================================================

def gen_check():
    global P_OFFICE, C_OFFICE, P_ALL, C_ALL, P_ONE, C_ONE, P_ALT, C_ALT, P_WRAP, C_WRAP, P_BIG, C_BIG, P_TAIL, C_TAIL, P_10078, C_10078
    P_OFFICE, C_OFFICE = OK("ok_office_hours", base(), "office hours Monday to Friday 9 to 17 at UTC+8, three holders, twenty seats")
    P_ALL, C_ALL = OK("ok_all_week", base(mask=G.mask_from_minutes(G.all_week())), "s4.2: every minute watched; s5.5: the bound is the window")
    P_ONE, C_ONE = OK("ok_one_minute", base(mask=G.mask_from_minutes([0]), window=60), "s4.2: one watched minute, the first of the week; s5: a window of one minute takes a week from the worst start")
    P_TAIL, C_TAIL = OK("ok_last_minute", base(mask=G.mask_from_minutes([WEEK - 1]), window=1), "s4.2: bit 95 of word 39 is minute 10079, the last of the week; the tail rule admits it")
    P_10078, C_10078 = OK("ok_minute_10078", base(mask=G.mask_from_minutes([WEEK - 2]), window=1), "s4.2: minute 10078 watched alone; s5.5: the gap start is 10079, the top of the index range")
    P_ALT, C_ALT = OK("ok_alternating", base(mask=G.mask_from_minutes(list(range(0, WEEK, 2))), window=90), "s4.2: every other minute; s5.5: 5040 gap starts")
    P_WRAP, C_WRAP = OK("ok_wrap_gap", base(mask=G.mask_from_minutes(list(range(WEEK - 120, WEEK))), window=3600, offset=0), "s4: the watched block ends at the week's last minute, so the longest gap crosses the wrap from minute 0")
    OK("ok_minimal", base(seats=1, window=1, offset=0, holders=[{"holder": addr("solo"), "seats": 1}], statement_md=""),
       "s3.2: one seat, a window of one second, offset 0, an empty statement")
    OK("ok_offset_max", base(offset=WEEK - 1), "s3.2: offset at 10079")
    OK("ok_offset_west", base(offset=9780), "s3.2: UTC-5 is written 9780")
    OK("ok_predecessor", base(predecessor=addr("old")), "s3.2: the optional predecessor, a nonzero hex20")
    OK("ok_unicode_statement", base(statement_md="章程 ✓\ttab\u0000nul\u007fdel\u001f\n"), "s1: statement_md is prose; any scalar value, controls included, U+001F emitted as the lowercase escape")
    OK("ok_twenty_holders", base(holders=[{"holder": addr("h%d" % i), "seats": 1} for i in range(20)]), "s3.4: twenty holders of one seat each")
    P_BIG, C_BIG = OK("ok_big_window", base(window=MAX_INT, mask=G.mask_from_minutes([0])), "s3.2: window at 2^53 - 1; s5.5: the bound passes 2^53 - 1 and is written as dec")
    OK("ok_max_seats", base(seats=MAX_INT, holders=[{"holder": addr("whale"), "seats": MAX_INT}]), "s3.2: seats at 2^53 - 1 held by one")
    OK("ok_other_chain", base(chain=11155111), "s3.2: chain is any int")
    OK("ok_chain_zero", base(chain=0), "s3.2: chain 0 is an int")
    OK("ok_chain_max", base(chain=MAX_INT), "s3.2: chain at 2^53 - 1, the int's upper edge, enters the digest whole")
    OK("ok_words_full", base(mask=["0x" + "ff" * 32] * 39 + ["0x" + "00" * 20 + "ff" * 12]), "s4.2: thirty-nine full words and word 39 with exactly bits 0 through 95 set is every minute watched")

    # ---- canonical before the root
    b = cbytes(base())
    D("canon_utf8", b.replace(b'"v"', b'"\xffv"'), "canonical: E_UTF8", fault("E_UTF8"))
    D("canon_json", b[:-1], "canonical: E_JSON, a proper prefix", fault("E_JSON"))
    D("canon_number", b.replace(b'"chain":1', b'"chain":01'), "canonical: E_NUMBER, a leading zero", fault("E_NUMBER"))
    D("canon_number_negative", b.replace(b'"chain":1', b'"chain":-1'), "canonical: E_NUMBER, a sign", fault("E_NUMBER"))
    D("canon_number_float", b.replace(b'"seats":20', b'"seats":20.0'), "canonical: E_NUMBER, a fraction", fault("E_NUMBER"))
    D("canon_depth", b"[" * 129 + b"]" * 129, "canonical: E_DEPTH at the 129th container", fault("E_DEPTH"))
    D("canon_dup_key", b.replace(b'"chain":1,', b'"chain":1,"chain":1,'), "canonical: E_DUP_KEY", fault("E_DUP_KEY"))
    D("canon_key_charset", b.replace(b'"chain"', b'"ch\xc3\xa4in"'), "canonical: E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_charset", b.replace(b'"chelek.charter/1"', b'"chelek.charter/1\xc3\xa9"'), "canonical: E_VALUE_CHARSET outside the prose subtree", fault("E_VALUE_CHARSET"))
    D("canon_pretty", json.dumps(base(), indent=1).encode("utf-8"), "canonical: E_NOT_CANONICAL, whitespace", fault("E_NOT_CANONICAL"))
    D("canon_trailing_newline", b + b"\n", "canonical: E_NOT_CANONICAL, a trailing line feed", fault("E_NOT_CANONICAL"))
    c = base()
    D("canon_unsorted", cbytes_unsorted([("v", c["v"]), ("chain", c["chain"]), ("seats", c["seats"]), ("window", c["window"]), ("offset", c["offset"]), ("mask", c["mask"]), ("holders", c["holders"]), ("statement_md", c["statement_md"])]),
      "canonical: E_NOT_CANONICAL, members out of bytewise order", fault("E_NOT_CANONICAL"))
    D("canon_escape", b.replace(b'"v"', b'"\\u0076"'), "canonical: E_NOT_CANONICAL, an escape the canonical form does not emit", fault("E_NOT_CANONICAL"))
    D("canon_root_pretty_array", b"[ ]", "canonical before the root: a non-canonical array is E_NOT_CANONICAL, never E_CHARTER", fault("E_NOT_CANONICAL"))
    D("canon_number_2p53", b.replace(b'"chain":1', b'"chain":9007199254740992'), "s2.2: 2^53 is outside the universe, E_NUMBER", fault("E_NUMBER"))
    D("canon_depth_128", b"[" * 128 + b"]" * 128, "s2.5: 128 nested containers pass test 2; the root is then no object", fault("E_CHARTER"))
    D("canon_plus", b.replace(b'"chain":1', b'"chain":+1'), "s2.5: a value position whose first byte is + names E_NUMBER, never E_JSON", fault("E_NUMBER"))
    D("canon_dot", b.replace(b'"chain":1', b'"chain":.5'), "s2.5: a value position whose first byte is . names E_NUMBER", fault("E_NUMBER"))
    D("canon_0x", b.replace(b'"chain":1', b'"chain":0x10'), "s2.5: 0x10 is the integer 0 then a grammar fault at x, E_JSON", fault("E_JSON"))
    D("canon_neg_infinity", b.replace(b'"chain":1', b'"chain":-Infinity'), "s2.5: -Infinity opens a numeric shape, E_NUMBER", fault("E_NUMBER"))
    D("canon_nan", b.replace(b'"chain":1', b'"chain":NaN'), "s2.5: NaN spells no value, E_JSON", fault("E_JSON"))
    D("canon_exponent", b.replace(b'"chain":1', b'"chain":1e3'), "s2.5: an exponent is outside s2.2's form, E_NUMBER", fault("E_NUMBER"))
    D("canon_surrogate_lone", b.replace(b'one workshop.', b'one \\ud800 workshop.'), "s2.3: a lone surrogate escape inside the prose is E_JSON", fault("E_JSON"))
    D("canon_surrogate_pair", b.replace(b'one workshop.', b'one \\ud83d\\ude00 workshop.'), "s2.3: a surrogate pair by escapes is E_JSON as well", fault("E_JSON"))
    D("canon_bom", b"\xef\xbb\xbf" + b, "s2.3: a byte order mark before the value is E_JSON", fault("E_JSON"))
    D("canon_raw_tab_in_prose", b.replace(b'one workshop.', b'one\tworkshop.'), "s2.3: a raw control byte inside a prose string is a grammar fault, E_JSON", fault("E_JSON"))
    D("canon_depth_refused_bracket", b"[" * 128 + b"1[", "s2.5: a bracket the grammar refuses opens no container; after 128 containers and a value, a [ where a 129th would open is a grammar failure, E_JSON and never E_DEPTH", fault("E_JSON"))
    D("canon_zero_minus", b.replace(b'"chain":1', b'"chain":0-'), "s2.1: the bytes there are the maximal run drawn from the digits, +, -, ., e and E; 0- is one run and no integer, E_NUMBER and never the integer 0 then a grammar fault", fault("E_NUMBER"))
    D("canon_array_space_minus", b"[1 -2]", "s2.1: after a value and a space the grammar admits no value, so the - opens no value position of numeric shape; a grammar failure, E_JSON", fault("E_JSON"))
    D("canon_depth_before_number", b"[" * 129 + b"01", "s2.5: the earliest triggering byte, the 129th bracket before the number", fault("E_DEPTH"))
    D("canon_number_before_depth", b"[01," + b"[" * 129, "s2.5: the earliest triggering byte, the number before the 129th bracket", fault("E_NUMBER"))
    D("canon_order_utf8_before_json", b'{"a":1,}' + b"\xff", "s2.5 order: test 1 over the whole length before test 2's grammar fault", fault("E_UTF8"))
    D("canon_order_json_before_dup", b'{"chain":1,"chain":1', "s2.5 order: a grammar fault before the repeated key", fault("E_JSON"))
    D("canon_order_dup_before_key", b'{"chain":1,"chain":1,"\xc3\xa9":1}', "s2.5 order: the repeat before the key charset", fault("E_DUP_KEY"))
    D("canon_order_key_before_value", b'{"\xc3\xa9":"\xc3\xa9"}', "s2.5 order: the key charset before the value charset", fault("E_KEY_CHARSET"))
    D("canon_order_value_before_canonical", b'{"v":"\xc3\xa9","chain":1}', "s2.5 order: the value charset before canonical order", fault("E_VALUE_CHARSET"))
    D("canon_order_value_after_bad_order", b'{"b":1,"a":1,"c":"\xc3\xa9"}', "s2.5: position never selects between tests 5 and 6; the value later in the bytes is named before the order fault earlier in them", fault("E_VALUE_CHARSET"))
    D("canon_order_dup_after_bad_key", b'{"\xc3\xa9":1,"a":1,"a":1}', "s2.5: position never selects between tests 3 and 4; the repeat later in the bytes is named first", fault("E_DUP_KEY"))
    D("canon_order_key_after_bad_value", b'{"a":"\xc3\xa9","\xc3\xa9":1}', "s2.5: position never selects between tests 4 and 5; the key later in the bytes is named first", fault("E_KEY_CHARSET"))
    D("canon_order_json_before_dup_closed", b'{"chain":{"a":1,"a":2},]', "s2.5 order: a grammar fault after a repeated key's object has closed still comes first, test 2 being decided whole before test 3", fault("E_JSON"))
    D("canon_key_1f", b.replace(b'"chain"', b'"cha\\u001fin"'), "s2.3: U+001F in a key, the edge below the charset, E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_1f", b.replace(b'"chelek.charter/1"', b'"chelek.charter/1\\u001f"'), "s2.3: U+001F ending a skeleton value, E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("charset_pass_v_space", cbytes(base(v="chelek.charter/1 ")), "s2.3: U+0020 in a skeleton value passes s2.5; the value then fails v", fault("E_CHARTER_V"))
    D("charset_pass_v_tilde", cbytes(base(v="chelek.charter/1~")), "s2.3: U+007E in a skeleton value passes s2.5; the value then fails v", fault("E_CHARTER_V"))
    D("charset_pass_key_space_tilde", cbytes(base(**{" ~": " ~"})), "s2.3: U+0020 and U+007E in a key pass s2.5; the member is then beyond the list", fault("E_CHARTER_CLOSED"))
    D("canon_key_empty", b.replace(b'"chain"', b'""'), "s2.3: an empty key is E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_key_del", b.replace(b'"chain"', b'"chai\x7f"'), "s2.3: U+007F in a key is E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_del", b.replace(b'"chelek.charter/1"', b'"chelek.charter/1\x7f"'), "s2.3: U+007F in a skeleton value is E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("canon_value_escaped_lf", b.replace(b'"chelek.charter/1"', b'"chelek.charter/1\\n"'), "s2.3: an escaped control decodes to a scalar value outside the charset, E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("canon_escape_upper_hex", cbytes(base(statement_md="\u001f")).replace(b"\\u001f", b"\\u001F"), "s2.4: the canonical escape carries lowercase hexadecimal digits", fault("E_NOT_CANONICAL"))

    # ---- the root
    global P_ROOT
    P_ROOT = D("root_array", b"[]", "s3.3: E_CHARTER, the root an array", fault("E_CHARTER"))
    D("root_string", b'"chelek.charter/1"', "s3.3: E_CHARTER, the root a string", fault("E_CHARTER"))
    D("root_null", b"null", "s3.3: E_CHARTER, the root null", fault("E_CHARTER"))

    # ---- required, then closed
    c = base(); del c["statement_md"]
    D("missing_statement", cbytes(c), "s3.3: E_CHARTER_MISSING", fault("E_CHARTER_MISSING"))
    c = base(); del c["v"]
    D("missing_v", cbytes(c), "s3.3: E_CHARTER_MISSING, v absent", fault("E_CHARTER_MISSING"))
    c = base(); del c["statement_md"]
    D("order_canonical_before_missing", cbytes(c) + b"\n", "s2.5 before s3.3: canonical form is decided whole before any member is read; a missing member beside a trailing line feed is E_NOT_CANONICAL", fault("E_NOT_CANONICAL"))
    c = base(); del c["mask"]; c["extra"] = 1
    D("missing_and_extra", cbytes(c), "s3.3 order: missing before closed", fault("E_CHARTER_MISSING"))
    D("closed", cbytes(base(extra=1)), "s3.3: E_CHARTER_CLOSED", fault("E_CHARTER_CLOSED"))
    D("closed_md_bare", cbytes(base(_md="\u00e9")), "s2.3: a key that is exactly _md opens a prose subtree (its non-ASCII value passes s2.5) and is then beyond the list", fault("E_CHARTER_CLOSED"))
    D("value_charset_statement_without_suffix", cbytes(base(statement="\u00e9")), "s2.3: without the suffix the value is a skeleton string, E_VALUE_CHARSET before any table", fault("E_VALUE_CHARSET"))
    D("value_charset_md_mid_key", cbytes(base(a_mdb="\u00e9")), "s2.3: _md in the middle of a key opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_suffix_md_only", cbytes(base(xmd="\u00e9")), "s2.3: a key ending in md without the underscore opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_suffix_upper", cbytes(base(x_MD="\u00e9")), "s2.3: the suffix is the three bytes _md; _MD opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_escaped_suffix", cbytes(base(x_md="\u0001")).replace(b'"x_md"', b'"x\\u005fmd"'), "s2.3: the suffix is read after decoding, so an escaped _md opens a prose subtree and its control passes the charset; the escape then fails canonical form", fault("E_NOT_CANONICAL"))
    D("closed_statement_without_suffix", cbytes(base(statement="x")), "s3.3: statement without the suffix is beyond the list", fault("E_CHARTER_CLOSED"))
    D("closed_before_v", cbytes(base(extra=1, v="chelek.charter/2")), "s3.3 order: closed before v", fault("E_CHARTER_CLOSED"))
    D("empty_object", b"{}", "s3.3: an empty object lacks every required member", fault("E_CHARTER_MISSING"))

    # ---- v, chain, seats, window, offset
    D("v_2", cbytes(base(v="chelek.charter/2")), "s3.3: E_CHARTER_V", fault("E_CHARTER_V"))
    D("v_int", cbytes(base(v=1)), "s3.3: E_CHARTER_V, not a string", fault("E_CHARTER_V"))
    D("v_case", cbytes(base(v="Chelek.charter/1")), "s3.3: E_CHARTER_V, byte equality", fault("E_CHARTER_V"))
    D("order_v_before_chain", cbytes(base(v="x", chain="1")), "s3.3 order: v before chain", fault("E_CHARTER_V"))
    D("chain_string", cbytes(base(chain="1")), "s3.3: E_CHARTER_CHAIN", fault("E_CHARTER_CHAIN"))
    D("chain_bool", cbytes(base(chain=True)), "s3.3: E_CHARTER_CHAIN, a bool is no int", fault("E_CHARTER_CHAIN"))
    D("order_chain_before_seats", cbytes(base(chain=None, seats=0)), "s3.3 order: chain before seats", fault("E_CHARTER_CHAIN"))
    D("seats_zero", cbytes(base(seats=0)), "s3.3: E_CHARTER_SEATS at 0", fault("E_CHARTER_SEATS"))
    D("seats_string", cbytes(base(seats="20")), "s3.3: E_CHARTER_SEATS, a string", fault("E_CHARTER_SEATS"))
    D("order_seats_before_window", cbytes(base(seats=0, window=0)), "s3.3 order: seats before window", fault("E_CHARTER_SEATS"))
    D("window_zero", cbytes(base(window=0)), "s3.3: E_CHARTER_WINDOW at 0", fault("E_CHARTER_WINDOW"))
    D("window_null", cbytes(base(window=None)), "s3.3: E_CHARTER_WINDOW, null", fault("E_CHARTER_WINDOW"))
    D("order_window_before_offset", cbytes(base(window=0, offset=WEEK)), "s3.3 order: window before offset", fault("E_CHARTER_WINDOW"))
    D("offset_week", cbytes(base(offset=WEEK)), "s3.3: E_CHARTER_OFFSET at 10080", fault("E_CHARTER_OFFSET"))
    D("offset_string", cbytes(base(offset="480")), "s3.3: E_CHARTER_OFFSET, a string", fault("E_CHARTER_OFFSET"))
    D("order_offset_before_mask", cbytes(base(offset=WEEK, mask=[])), "s3.3 order: offset before mask", fault("E_CHARTER_OFFSET"))
    m = list(base()["mask"]); m[3] = "x"
    D("order_offset_before_word", cbytes(base(offset=WEEK, mask=m)), "s3.3 order: offset before any word's form, forty words present; a word test run early is caught", fault("E_CHARTER_OFFSET"))
    D("order_mask_count_before_holders", cbytes(base(mask=base()["mask"][:39], holders=[])), "s3.3 order: the word count before holders, every word well formed", fault("E_CHARTER_MASK"))
    D("order_holders_before_predecessor", cbytes(base(holders=[], predecessor=ZERO20)), "s3.3 order: the holders form before predecessor, across the exclusive element block and the sum", fault("E_CHARTER_HOLDERS"))

    # ---- mask
    D("mask_39", cbytes(base(mask=base()["mask"][:39])), "s3.3: E_CHARTER_MASK, thirty-nine words", fault("E_CHARTER_MASK"))
    D("mask_41", cbytes(base(mask=base()["mask"] + ["0x" + "00" * 32])), "s3.3: E_CHARTER_MASK, forty-one words", fault("E_CHARTER_MASK"))
    D("mask_object", cbytes(base(mask={})), "s3.3: E_CHARTER_MASK, an object", fault("E_CHARTER_MASK"))
    D("mask_string", cbytes(base(mask="0x" + "00" * 1260)), "s3.3: E_CHARTER_MASK, one string for the whole mask", fault("E_CHARTER_MASK"))
    m = ["zz"] + base()["mask"][:38]
    D("order_mask_count_before_word", cbytes(base(mask=m)), "s3.3 order: the count before any word; thirty-nine words, the first malformed", fault("E_CHARTER_MASK"))
    m = list(base()["mask"]); m[3] = m[3].upper().replace("0X", "0x")
    D("mask_word_upper", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 3, uppercase digits", fault("E_MASK_WORD", 3))
    m = list(base()["mask"]); m[0] = m[0][:-2]
    D("mask_word_short", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 0, sixty-two digits", fault("E_MASK_WORD", 0))
    m = list(base()["mask"]); m[7] = m[7] + "00"
    D("mask_word_long", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 7, sixty-six digits", fault("E_MASK_WORD", 7))
    m = list(base()["mask"]); m[1] = m[1][:-1]
    D("mask_word_odd_short", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 1, sixty-three digits; a reader that drops a trailing nibble is caught", fault("E_MASK_WORD", 1))
    m = list(base()["mask"]); m[6] = m[6] + "0"
    D("mask_word_odd_long", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 6, sixty-five digits", fault("E_MASK_WORD", 6))
    m = list(base()["mask"]); m[8] = m[8][2:] + "00"
    D("mask_word_no_prefix", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 8, no prefix", fault("E_MASK_WORD", 8))
    m = list(base()["mask"]); m[9] = "0X" + m[9][2:]
    D("mask_word_prefix_upper", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 9, an uppercase prefix", fault("E_MASK_WORD", 9))
    m = list(base()["mask"]); m[39] = 0
    D("mask_word_int", cbytes(base(mask=m)), "s3.3: E_MASK_WORD at 39, an int", fault("E_MASK_WORD", 39))
    m = list(base()["mask"]); m[2] = "x"; m[5] = 1
    D("mask_word_first_of_two", cbytes(base(mask=m)), "s3.3: the first faulting word names the fault", fault("E_MASK_WORD", 2))
    m = list(base()["mask"]); m[39] = "0x" + "00" * 19 + "01" + "00" * 12
    D("mask_tail_bit_96", cbytes(base(mask=m)), "s3.3: E_CHARTER_MASK_TAIL, bit 96 of word 39", fault("E_CHARTER_MASK_TAIL"))
    m = list(base()["mask"]); m[39] = "0x80" + "00" * 31
    D("mask_tail_bit_255", cbytes(base(mask=m)), "s3.3: E_CHARTER_MASK_TAIL, bit 255 of word 39", fault("E_CHARTER_MASK_TAIL"))
    m = list(base()["mask"]); m[5] = "x"; m[39] = "0x" + "00" * 19 + "01" + "00" * 12
    D("order_word_before_tail", cbytes(base(mask=m)), "s3.3 order: every word's form before the tail rule; word 5 malformed and word 39's tail set", fault("E_MASK_WORD", 5))
    m = ["0x" + "00" * 32] * 39 + ["0x" + "00" * 19 + "01" + "00" * 12]
    D("tail_only_bit", cbytes(base(mask=m)), "s3.3: a mask whose only bit is in the tail fails the tail rule; the empty rule counts every bit, so no document fails both", fault("E_CHARTER_MASK_TAIL"))
    D("mask_empty", cbytes(base(mask=["0x" + "00" * 32] * 40)), "s3.3: E_CHARTER_MASK_EMPTY", fault("E_CHARTER_MASK_EMPTY"))
    m = ["0x" + "00" * 32] * 40; m[4] = "x"
    D("order_word_before_empty", cbytes(base(mask=m)), "s3.3 order: a word's form before the empty rule, across the exclusive tail pair; every other word zero", fault("E_MASK_WORD", 4))
    m = ["0x" + "00" * 32] * 39 + ["0x" + "00" * 19 + "01" + "00" * 12]
    D("order_tail_before_holder_element", cbytes(base(mask=m, holders=["x"])), "s3.3 order: the tail rule before any holder element, across the exclusive holders pair", fault("E_CHARTER_MASK_TAIL"))
    m = ["0x" + "00" * 32] * 39 + ["0x" + "00" * 19 + "01" + "00" * 12]
    D("order_offset_before_tail", cbytes(base(offset=WEEK, mask=m)), "s3.3 order: offset before the tail rule, every word well formed; a tail test run early on well-formed words is caught", fault("E_CHARTER_OFFSET"))
    D("order_offset_before_empty", cbytes(base(offset=WEEK, mask=["0x" + "00" * 32] * 40)), "s3.3 order: offset before the empty rule, every word well formed", fault("E_CHARTER_OFFSET"))
    D("order_empty_before_dup_holder", cbytes(base(mask=["0x" + "00" * 32] * 40, holders=[{"holder": addr("a"), "seats": 10}, {"holder": addr("a"), "seats": 10}])), "s3.3 order: the empty rule before the repeat, every holder well formed", fault("E_CHARTER_MASK_EMPTY"))
    D("order_holder_element_before_predecessor", cbytes(base(holders=[{"holder": addr("a"), "seats": 20}, "x"], predecessor=ZERO20)), "s3.3 order: a holder element before predecessor; an element block deferred past the later members is caught", fault("E_HOLDER", 1))
    D("order_empty_before_holders", cbytes(base(mask=["0x" + "00" * 32] * 40, holders=[])), "s3.3 order: the empty rule before holders", fault("E_CHARTER_MASK_EMPTY"))
    D("order_empty_before_holder_element", cbytes(base(mask=["0x" + "00" * 32] * 40, holders=["x"])), "s3.3 order: the empty rule, the last test before holders, before any holder element; a non-empty array passes the holders form", fault("E_CHARTER_MASK_EMPTY"))
    m = ["0x" + "00" * 32] * 39 + ["0x" + "00" * 19 + "01" + "00" * 12]
    D("order_tail_before_holders", cbytes(base(mask=m, holders=[])), "s3.3 order: the tail rule before holders", fault("E_CHARTER_MASK_TAIL"))
    m = list(base()["mask"]); m[3] = "x"
    D("order_word_before_holders", cbytes(base(mask=m, holders=[])), "s3.3 order: a word's form before holders", fault("E_MASK_WORD", 3))

    # ---- holders
    D("holders_empty", cbytes(base(holders=[])), "s3.3: E_CHARTER_HOLDERS, empty", fault("E_CHARTER_HOLDERS"))
    D("holders_object", cbytes(base(holders={})), "s3.3: E_CHARTER_HOLDERS, an object", fault("E_CHARTER_HOLDERS"))
    D("order_holders_before_element", cbytes(base(holders={"holder": addr("a"), "seats": 20})), "s3.3 order: the array form before any element", fault("E_CHARTER_HOLDERS"))
    D("holder_string", cbytes(base(holders=[addr("a")])), "s3.4: E_HOLDER at 0", fault("E_HOLDER", 0))
    D("holder_missing", cbytes(base(holders=[{"holder": addr("a")}])), "s3.4: E_HOLDER_MISSING at 0", fault("E_HOLDER_MISSING", 0))
    D("holder_missing_and_closed", cbytes(base(holders=[{"holder": addr("a"), "x": 1}])), "s3.4 order: missing before closed", fault("E_HOLDER_MISSING", 0))
    D("holder_closed", cbytes(base(holders=[{"holder": addr("a"), "seats": 20, "note_md": "\u00e9"}])), "s3.4: E_HOLDER_CLOSED at 0, a prose member (its non-ASCII value admitted by s2.3) beyond the list", fault("E_HOLDER_CLOSED", 0))
    D("holder_order_closed_before_address", cbytes(base(holders=[{"holder": ZERO20, "seats": 20, "x": 1}])), "s3.4 order: closed before address", fault("E_HOLDER_CLOSED", 0))
    D("holder_zero", cbytes(base(holders=[{"holder": ZERO20, "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, zero", fault("E_HOLDER_ADDRESS", 0))
    D("holder_null", cbytes(base(holders=[{"holder": None, "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, null is a member present and fails the form; never E_HOLDER_MISSING", fault("E_HOLDER_ADDRESS", 0))
    D("holder_seats_null", cbytes(base(holders=[{"holder": addr("a"), "seats": None}])), "s3.4: E_HOLDER_SEATS, null is a member present", fault("E_HOLDER_SEATS", 0))
    D("holder_short", cbytes(base(holders=[{"holder": addr("a")[:-2], "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, thirty-eight digits", fault("E_HOLDER_ADDRESS", 0))
    D("holder_upper", cbytes(base(holders=[{"holder": LETTERED.upper().replace("0X", "0x"), "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, uppercase", fault("E_HOLDER_ADDRESS", 0))
    D("holder_long", cbytes(base(holders=[{"holder": addr("a") + "00", "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, forty-two digits", fault("E_HOLDER_ADDRESS", 0))
    D("holder_odd_short", cbytes(base(holders=[{"holder": addr("a")[:-1], "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, thirty-nine digits", fault("E_HOLDER_ADDRESS", 0))
    D("holder_odd_long", cbytes(base(holders=[{"holder": addr("a") + "0", "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, forty-one digits", fault("E_HOLDER_ADDRESS", 0))
    D("holder_prefix_upper", cbytes(base(holders=[{"holder": "0X" + addr("a")[2:], "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, an uppercase prefix", fault("E_HOLDER_ADDRESS", 0))
    D("holder_no_prefix", cbytes(base(holders=[{"holder": addr("a")[2:] + "00", "seats": 20}])), "s3.4: E_HOLDER_ADDRESS, no prefix at the right length", fault("E_HOLDER_ADDRESS", 0))
    D("holder_order_address_before_seats", cbytes(base(holders=[{"holder": ZERO20, "seats": 0}])), "s3.4 order: address before seats", fault("E_HOLDER_ADDRESS", 0))
    D("holder_seats_zero", cbytes(base(holders=[{"holder": addr("a"), "seats": 0}])), "s3.4: E_HOLDER_SEATS at 0", fault("E_HOLDER_SEATS", 0))
    D("holder_seats_string", cbytes(base(holders=[{"holder": addr("a"), "seats": "20"}])), "s3.4: E_HOLDER_SEATS, a string", fault("E_HOLDER_SEATS", 0))
    D("holder_second_faulting", cbytes(base(holders=[{"holder": addr("a"), "seats": 10}, {"holder": addr("b"), "seats": "10"}])), "s3.3: the second element's fault with index 1", fault("E_HOLDER_SEATS", 1))
    D("holder_first_of_two_faulting", cbytes(base(holders=[{"holder": addr("a"), "seats": 0}, "x"])), "s3.3: the first faulting element names the fault", fault("E_HOLDER_SEATS", 0))
    D("holder_dup", cbytes(base(holders=[{"holder": addr("a"), "seats": 10}, {"holder": addr("a"), "seats": 10}])), "s3.3: E_CHARTER_DUP_HOLDER at 1", fault("E_CHARTER_DUP_HOLDER", 1))
    D("holder_dup_first_of_two", cbytes(base(holders=[{"holder": addr("a"), "seats": 5}, {"holder": addr("b"), "seats": 5}, {"holder": addr("a"), "seats": 5}, {"holder": addr("b"), "seats": 5}])), "s3.3: the first repeat's index", fault("E_CHARTER_DUP_HOLDER", 2))
    D("order_element_before_dup", cbytes(base(holders=[{"holder": addr("a"), "seats": 10}, {"holder": addr("a"), "seats": 10}, "x"])), "s3.3 order: every element's table before the repeat test", fault("E_HOLDER", 2))
    D("order_dup_before_sum", cbytes(base(holders=[{"holder": addr("a"), "seats": 1}, {"holder": addr("a"), "seats": 1}])), "s3.3 order: the repeat before the sum", fault("E_CHARTER_DUP_HOLDER", 1))
    D("sum_short", cbytes(base(holders=[{"holder": addr("a"), "seats": 19}])), "s3.3: E_CHARTER_SUM, nineteen of twenty", fault("E_CHARTER_SUM"))
    D("sum_over", cbytes(base(holders=[{"holder": addr("a"), "seats": 21}])), "s3.3: E_CHARTER_SUM, twenty-one of twenty", fault("E_CHARTER_SUM"))
    D("sum_overflow", cbytes(base(seats=MAX_INT, holders=[{"holder": addr("a"), "seats": MAX_INT}, {"holder": addr("b"), "seats": 1}])), "s3.3: E_CHARTER_SUM, a sum past 2^53 - 1 is unequal to any int", fault("E_CHARTER_SUM"))
    D("order_sum_before_predecessor", cbytes(base(holders=[{"holder": addr("a"), "seats": 1}], predecessor=ZERO20)), "s3.3 order: the sum before predecessor", fault("E_CHARTER_SUM"))

    # ---- predecessor, statement
    D("predecessor_zero", cbytes(base(predecessor=ZERO20)), "s3.3: E_CHARTER_PREDECESSOR, zero", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_null", cbytes(base(predecessor=None)), "s3.3: E_CHARTER_PREDECESSOR, null is a member present", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_short", cbytes(base(predecessor="0x12")), "s3.3: E_CHARTER_PREDECESSOR, short", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_upper", cbytes(base(predecessor=LETTERED.upper().replace("0X", "0x"))), "s3.3: E_CHARTER_PREDECESSOR, uppercase", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_long", cbytes(base(predecessor=addr("old") + "00")), "s3.3: E_CHARTER_PREDECESSOR, forty-two digits", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_odd_short", cbytes(base(predecessor=addr("old")[:-1])), "s3.3: E_CHARTER_PREDECESSOR, thirty-nine digits", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_odd_long", cbytes(base(predecessor=addr("old") + "0")), "s3.3: E_CHARTER_PREDECESSOR, forty-one digits", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_prefix_upper", cbytes(base(predecessor="0X" + addr("old")[2:])), "s3.3: E_CHARTER_PREDECESSOR, an uppercase prefix", fault("E_CHARTER_PREDECESSOR"))
    D("predecessor_no_prefix", cbytes(base(predecessor=addr("old")[2:] + "00")), "s3.3: E_CHARTER_PREDECESSOR, no prefix at the right length", fault("E_CHARTER_PREDECESSOR"))
    D("order_predecessor_before_statement", cbytes(base(predecessor=ZERO20, statement_md=1)), "s3.3 order: predecessor before statement", fault("E_CHARTER_PREDECESSOR"))
    D("statement_int", cbytes(base(statement_md=1)), "s3.3: E_CHARTER_STATEMENT", fault("E_CHARTER_STATEMENT"))
    D("statement_null", cbytes(base(statement_md=None)), "s3.3: E_CHARTER_STATEMENT, null", fault("E_CHARTER_STATEMENT"))
    D("statement_object", cbytes(base(statement_md={"a": "\u00e9"})), "s3.3: E_CHARTER_STATEMENT, an object is no string though its subtree is prose and its non-ASCII value passed s2.5", fault("E_CHARTER_STATEMENT"))


# ==========================================================================
# walk and bound
# ==========================================================================

def W(slug, path, c, t, w, note):
    args = [path, str(t)] + ([str(w)] if w is not None else [])
    C.case("walk", args, note, walk_pred(c, t, c["window"] if w is None else w), path=path, slug=slug)


def gen_walk():
    c, p = C_OFFICE, P_OFFICE
    # hand-checked anchors: office hours 9 to 17 at UTC+8, window three hours
    t = local(c, 4, 0, 0)   # Friday 00:00 local
    C.case("walk", [p, str(t)], "posted at midnight Friday under three hours: executable from noon Friday, expiry three o'clock Friday",
           {"deadline": str(local(c, 4, 12)), "expiry": str(local(c, 4, 15)), "ok": True}, path=p, slug="anchor_friday_midnight")
    t = local(c, 4, 16, 0)  # Friday 16:00 local
    C.case("walk", [p, str(t)], "posted at four on Friday: one hour Friday, two on Monday, deadline eleven Monday, expiry two Monday",
           {"deadline": str(local(c, 7, 11)), "expiry": str(local(c, 7, 14)), "ok": True}, path=p, slug="anchor_friday_four")
    t = local(c, 1, 10, 0)
    C.case("walk", [p, str(t)], "posted at ten on Tuesday: executable from one, expiry four", {"deadline": str(local(c, 1, 13)), "expiry": str(local(c, 1, 16)), "ok": True}, path=p, slug="anchor_tuesday_ten")
    t = local(c, 5, 23, 59, 59)
    C.case("walk", [p, str(t)], "posted the last second of Saturday: the clock starts Monday nine", {"deadline": str(local(c, 7, 12)), "expiry": str(local(c, 7, 15)), "ok": True}, path=p, slug="anchor_saturday_last")
    W("mid_minute_watched", p, c, local(c, 0, 9, 0, 17), None, "s5.2: the forty-three seconds left in the posting minute count")
    W("mid_minute_unwatched", p, c, local(c, 0, 8, 59, 17), None, "s5.2: an unwatched posting minute counts nothing; the clock starts at nine")
    W("last_second_before_close", p, c, local(c, 0, 16, 59, 59), None, "s5.2: one second Monday, the rest Tuesday")
    W("w_equal_window", p, c, local(c, 0, 9), 10800, "s5.4: a window equal to the charter's is admitted")
    W("w_longer", p, c, local(c, 0, 9), 10801, "s5.4: a window one second longer")
    W("w_one_day_of_hours", p, c, local(c, 0, 9), 8 * 3600, "s5.2: eight hours end exactly at five, the deadline landing on the minute boundary")
    W("w_eight_hours_plus_one", p, c, local(c, 0, 9), 8 * 3600 + 1, "s5.2: one second past the day's hours lands on Tuesday nine")
    W("w_week_of_hours", p, c, local(c, 0, 9), 40 * 3600, "s5.2: forty hours is a whole week of hours")
    W("w_week_plus", p, c, local(c, 0, 9), 40 * 3600 + 60, "s5.2: one minute past a week of hours")
    W("w_many_weeks", p, c, local(c, 2, 12, 30), 400 * 3600 + 1234, "s5.2: ten weeks of hours and a remainder, from midweek")
    W("w_huge", p, c, local(c, 2, 12, 30), MAX_INT, "s5.2: the largest int; the answer passes 2^53 - 1 and is written as dec")
    W("t_zero", p, c, 0, None, "s5.2: posted at the epoch, a Thursday")
    W("t_max", p, c, MAX_INT, None, "s5.2: posted at the largest int")
    C.case("walk", [p, str(local(c, 0, 9)), "10799"], "s5.4: E_WALK_WINDOW, one second below the charter's window", fault("E_WALK_WINDOW"), path=p, slug="walk_window_short")
    C.case("walk", [p, str(local(c, 0, 9)), "0"], "s5.4: E_WALK_WINDOW at 0", fault("E_WALK_WINDOW"), path=p, slug="walk_window_zero")
    C.case("walk", [P_ROOT, "0"], "s3.3 before s5: the document's fault first", fault("E_CHARTER"), path=P_ROOT, slug="walk_doc_fault_first")
    C.case("walk", [P_ROOT, "0", "0"], "s3.3 before s5.4: the document's fault before the window rule", fault("E_CHARTER"), path=P_ROOT, slug="walk_doc_fault_before_window")
    # every minute watched
    c, p = C_ALL, P_ALL
    W("all_week_plain", p, c, 1_800_000_000, None, "s5.2: every minute watched, the deadline is t plus the window")
    C.case("walk", [p, "1800000007", "1"], "s5.4: E_WALK_WINDOW under the all-week charter, whose window is 10800", fault("E_WALK_WINDOW"), path=p, slug="all_week_window_short")
    # one minute a week
    c, p = C_ONE, P_ONE
    t = MONDAY + 52 * WEEK * 60 - 480 * 60  # local Monday 00:00 for offset 480
    W("one_minute_at_start", p, c, t, None, "s5.2: posted at the start of the one watched minute, sixty seconds end at its end")
    W("one_minute_last_second", p, c, t + 59, 60, "s5.2: posted at the last second of the one watched minute: the one second left counts, the other fifty-nine come a week later")
    C.case("walk", [p, str(t + 59), "1"], "s5.4: E_WALK_WINDOW, the one-minute charter's window is sixty", fault("E_WALK_WINDOW"), path=p, slug="one_minute_window_short")
    W("one_minute_mid", p, c, t + 30, None, "s5.2: thirty seconds now, thirty a week later")
    W("one_minute_after", p, c, t + 60, None, "s5.2: posted the second after the watched minute, a week's wait")
    W("one_minute_w120", p, c, t + 60, 120, "s5.2: two minutes of attention, two weeks")
    W("one_minute_huge", p, c, t + 45, MAX_INT, "s5.2: whole weeks skipped by the count")
    c, p = C_TAIL, P_TAIL
    t = MONDAY + 52 * WEEK * 60 - 480 * 60 + (WEEK - 1) * 60
    W("last_minute_at_start", p, c, t, None, "s4.2: minute 10079 watched; a window of one second")
    W("last_minute_last_second", p, c, t + 59, None, "s5.2: the last second of the watched minute, whose next minute is unwatched: a window of one ends at the minute boundary")
    W("last_minute_wrap", p, c, t + 60, None, "s5.2: posted at the week's first minute, unwatched; the clock waits till the last")
    W("last_minute_w61", p, c, t, 61, "s5.2: sixty seconds this week, one the next")
    c, p = C_ALT, P_ALT
    t = MONDAY + 52 * WEEK * 60 - 480 * 60
    W("alternating_start", p, c, t + 10, None, "s5.2: every other minute; ninety seconds take three minutes of calendar")
    W("alternating_odd", p, c, t + 70, None, "s5.2: posted in an unwatched minute")
    W("alternating_word_edge", p, c, t + 255 * 60 + 5, 60 * 300, "s5.2: a walk crossing a word boundary")
    c, p = C_WRAP, P_WRAP
    t = MONDAY + 52 * WEEK * 60
    W("wrap_from_monday", p, c, t, None, "s5.2: the watched block is the week's last two hours; posted Monday 00:00 UTC, the clock starts Sunday 22:00")
    W("wrap_inside", p, c, t + (WEEK - 60) * 60 + 30, None, "s5.2: posted inside the block, an hour crosses the wrap into the next week's wait")
    c, p = C_BIG, P_BIG
    W("big_window_default", p, c, 1_800_000_000, None, "s5.2: the charter's own window of 2^53 - 1 seconds over one minute a week")


def gen_bound():
    c, p = C_OFFICE, P_OFFICE
    C.case("bound", [p], "s5.5: office hours and three hours: from Friday 17:00 to Monday 12:00, 241200 seconds", {"bound": "241200", "ok": True}, path=p, slug="bound_08")
    C.case("bound", [p, "1"], "s5.5: one second: from Friday 17:00 to Monday 09:00:01, 230401", {"bound": "230401", "ok": True}, path=p, slug="bound_09")
    C.case("bound", [p, "28800"], "s5.5: eight hours: from Friday 17:00 to Monday 17:00", {"bound": str(3 * 86400), "ok": True}, path=p, slug="bound_10")
    C.case("bound", [p, "28801"], "s5.5: eight hours and a second: from Friday 17:00 to Tuesday 09:00:01", {"bound": str(3 * 86400 + 16 * 3600 + 1), "ok": True}, path=p, slug="bound_11")
    C.case("bound", [p, str(MAX_INT)], "s5.5: the largest window; the bound is written as dec", {"bound": str(G.bound(c["offset"], c["mask"], MAX_INT)), "ok": True}, path=p, slug="bound_12")
    C.case("bound", [p, "3600"], "s5.5: an hour, shorter than the charter's window, is admitted here", {"bound": str(G.bound(c["offset"], c["mask"], 3600)), "ok": True}, path=p, slug="bound_13")
    c, p = C_ALL, P_ALL
    C.case("bound", [p], "s5.5: every minute watched, the bound is the window", {"bound": "10800", "ok": True}, path=p, slug="bound_14")
    C.case("bound", [p, "7"], "s5.5: every minute watched, the bound is the window handed in", {"bound": "7", "ok": True}, path=p, slug="bound_15")
    c, p = C_ONE, P_ONE
    C.case("bound", [p], "s5.5: one minute a week and a window of one minute: a whole week", {"bound": "604800", "ok": True}, path=p, slug="bound_16")
    C.case("bound", [p, "1"], "s5.5: one second: a week less fifty-nine seconds", {"bound": str(604800 - 59), "ok": True}, path=p, slug="bound_17")
    c, p = C_TAIL, P_TAIL
    C.case("bound", [p], "s5.5: the last minute watched, the gap begins at minute 0", {"bound": str(604800 - 59), "ok": True}, path=p, slug="bound_18")
    c, p = C_ALT, P_ALT
    C.case("bound", [p], "s5.5: alternating minutes, ninety seconds: from a gap start, sixty then thirty, 210", {"bound": "210", "ok": True}, path=p, slug="bound_19")
    c, p = C_WRAP, P_WRAP
    C.case("bound", [p], "s5.5: the gap crosses the wrap; the worst start is minute 0", {"bound": str(G.bound(c["offset"], c["mask"], c["window"])), "ok": True}, path=p, slug="bound_20")
    c, p = C_BIG, P_BIG
    C.case("bound", [p], "s5.5: a bound past 2^53 - 1", {"bound": str(G.bound(c["offset"], c["mask"], c["window"])), "ok": True}, path=p, slug="bound_21")
    C.case("bound", [P_10078], "s5.5: minute 10078 watched alone, a window of one second: the gap start is minute 10079", {"bound": str(604800 - 59), "ok": True}, path=P_10078, slug="bound_10078")
    C.case("bound", [P_10078, "60"], "s5.5: the same under a minute", {"bound": "604800", "ok": True}, path=P_10078, slug="bound_10078_w60")
    C.case("bound", [P_ROOT], "s3.3 before s5.5", fault("E_CHARTER"), path=P_ROOT, slug="bound_doc_fault_first")
    C.case("bound", [P_ROOT, "5"], "s3.3 before s5.5, a window handed in", fault("E_CHARTER"), path=P_ROOT, slug="bound_doc_fault_before_window")


# ==========================================================================
# address
# ==========================================================================

def addr_pred(c, b, logic, wl, gl):
    comp = G.company_of(c, b, logic)
    return {"company": comp, "ledger": G.ledger_of(comp, gl), "ledgerCodeHash": G.proxy_codehash(gl), "ok": True,
            "proxyCodeHash": G.proxy_codehash(logic), "salt": hx(G.founding_digest(c, b)),
            "wallet": G.wallet_of(comp, wl), "walletCodeHash": G.proxy_codehash(wl)}


def gen_address():
    for slug, (p, c) in (("office", (P_OFFICE, C_OFFICE)), ("one", (P_ONE, C_ONE)), ("big", (P_BIG, C_BIG))):
        b = open(os.path.join(HERE, p), "rb").read()
        logic, wl, gl = H20(), H20(), H20()
        C.case("address", [p, logic, wl, gl], "s6.2: the company, its wallet and its ledger under random logic addresses (%s)" % slug,
               addr_pred(c, b, logic, wl, gl), path=p, slug="address_" + slug)
    p, c = P_OFFICE, C_OFFICE
    b = open(os.path.join(HERE, p), "rb").read()
    C.case("address", [p, ZERO20, ZERO20, ZERO20], "s6.2: the zero address is admitted as arithmetic; the two organs under one logic address still differ, their salts differing",
           addr_pred(c, b, ZERO20, ZERO20, ZERO20), path=p, slug="address_zero_logic")
    logic, wl, gl, gl2 = H20(), H20(), H20(), H20()
    C.case("address", [p, logic, wl, gl], "s6.2: a charter under three logic addresses, the base of the three cases after it",
           addr_pred(c, b, logic, wl, gl), path=p, slug="address_base")
    C.case("address", [p, logic, wl, gl2], "s6.2: another ledger logic under the same charter, company logic and wallet logic moves ledger and ledgerCodeHash and nothing else",
           addr_pred(c, b, logic, wl, gl2), path=p, slug="address_ledger_logic_changed")
    C.case("address", [p, logic, wl, wl], "s6.2: the wallet logic handed in as the ledger logic too: one code hash twice, two addresses, the wallet under word(0) and the ledger under word(1)",
           addr_pred(c, b, logic, wl, wl), path=p, slug="address_same_organ_logic")
    C.case("address", [p, logic, gl, wl], "s6.2: the two organ logics exchanged: the salt belongs to the organ and never to the argument's value, so neither address of the base case returns",
           addr_pred(c, b, logic, gl, wl), path=p, slug="address_organ_logics_exchanged")
    C.case("address", [p, logic, logic, logic], "s6.2: one address in all three places: three code hashes equal, three addresses distinct",
           addr_pred(c, b, logic, logic, logic), path=p, slug="address_one_logic_thrice")
    C.case("address", [P_ROOT, H20(), H20(), H20()], "s3.3 before s6", fault("E_CHARTER"), path=P_ROOT, slug="address_doc_fault_first")


# ==========================================================================
# the member tables, row by row (s1 Member tables, s3.2, s3.4)
# ==========================================================================

ROOT_ROWS = (("v", "E_CHARTER_V", "string"), ("chain", "E_CHARTER_CHAIN", "int"), ("seats", "E_CHARTER_SEATS", "int"),
             ("window", "E_CHARTER_WINDOW", "int"), ("offset", "E_CHARTER_OFFSET", "int"), ("mask", "E_CHARTER_MASK", "array"),
             ("holders", "E_CHARTER_HOLDERS", "array"), ("predecessor", "E_CHARTER_PREDECESSOR", "hex20"),
             ("statement_md", "E_CHARTER_STATEMENT", "prose"))
ROOT_OPTIONAL = ("predecessor",)
HOLDER_ROWS = (("holder", "E_HOLDER_ADDRESS", "hex20"), ("seats", "E_HOLDER_SEATS", "int"))
ROWS = {"absent": [], "null": [], "bool": [], "hex": [], "repeat": []}


def T(family, slug, c, note, token, index=None):
    D(slug, cbytes(c), note, fault(token, index))
    ROWS[family].append((slug, token + ("@%d" % index if index is not None else "")))


def gen_tables():
    """One case a row of every member table for each way a row is failed whatever the member:
    a required member absent alone, a member present as null, a boolean in an int row, and the
    digit alphabet of a hex form; and the two shapes a repeat test must tell apart."""
    one = {"holder": addr("a"), "seats": 20}
    for key, _tok, _form in ROOT_ROWS:
        if key not in ROOT_OPTIONAL:
            c = base()
            del c[key]
            T("absent", "row_absent_" + key, c, "s3.3: `%s` absent alone, every other member well formed: E_CHARTER_MISSING" % key, "E_CHARTER_MISSING")
    for key, _tok, _form in HOLDER_ROWS:
        h = dict(one)
        del h[key]
        T("absent", "row_absent_holder_" + key, base(holders=[h]), "s3.4: a holder element's `%s` absent alone: E_HOLDER_MISSING" % key, "E_HOLDER_MISSING", 0)
    for key, tok, _form in ROOT_ROWS:
        T("null", "row_null_" + key, base(**{key: None}), "s1: `%s` present as null is a member present and fails its own row" % key, tok)
    for key, tok, _form in HOLDER_ROWS:
        T("null", "row_null_holder_" + key, base(holders=[dict(one, **{key: None})]), "s1: a holder element's `%s` present as null fails its own row" % key, tok, 0)
    # a boolean is no int, in every int row; each document is one a reader taking true for 1 would accept
    T("bool", "row_bool_chain_false", base(chain=False), "s1: false is no int in `chain`", "E_CHARTER_CHAIN")
    T("bool", "row_bool_seats", base(seats=True, holders=[{"holder": addr("a"), "seats": 1}]), "s1: true is no int in `seats`, though one holder of one seat would sum to it", "E_CHARTER_SEATS")
    T("bool", "row_bool_window", base(window=True), "s1: true is no int in `window`", "E_CHARTER_WINDOW")
    T("bool", "row_bool_offset", base(offset=False), "s1: false is no int in `offset`", "E_CHARTER_OFFSET")
    T("bool", "row_bool_holder_seats", base(seats=1, holders=[{"holder": addr("a"), "seats": True}]), "s1: true is no int in a holder's `seats`, though the sum would stand", "E_HOLDER_SEATS", 0)
    # the digit alphabet of hex20 and hex32, at the right length under the right prefix
    for tag, bad, what in G.hex_misspellings(addr("a")):
        T("hex", "row_hex_holder_" + tag, base(holders=[{"holder": bad, "seats": 20}]), "s1: hex20, %s, in a holder's address" % what, "E_HOLDER_ADDRESS", 0)
    for tag, bad, what in G.hex_misspellings(addr("old")):
        T("hex", "row_hex_predecessor_" + tag, base(predecessor=bad), "s1: hex20, %s, in `predecessor`" % what, "E_CHARTER_PREDECESSOR")
    for tag, bad, what in G.hex_misspellings(base()["mask"][5]):
        m = list(base()["mask"])
        m[5] = bad
        T("hex", "row_hex_mask_word_" + tag, base(mask=m), "s1: hex32, %s, in word 5 of the mask" % what, "E_MASK_WORD", 5)
    # no `holder` repeated: the holder alone is the key, and the index is the first element an earlier one answers
    T("repeat", "holder_dup_other_seats", base(holders=[{"holder": addr("a"), "seats": 12}, {"holder": addr("a"), "seats": 8}]),
      "s3.3: one holder twice under different seats, the sum standing: the holder alone repeats", "E_CHARTER_DUP_HOLDER", 1)
    T("repeat", "holder_dup_abba", base(holders=[{"holder": addr("a"), "seats": 5}, {"holder": addr("b"), "seats": 5}, {"holder": addr("b"), "seats": 5}, {"holder": addr("a"), "seats": 5}]),
      "s3.3: a, b, b, a: the first element an earlier one already carries is the third, though the first element's repeat is the fourth", "E_CHARTER_DUP_HOLDER", 2)
    # the sum is an integer's, of any size: 2048 holders of 2^53 - 1 and one of 2048 + 5 sum to 2^64 + 5
    hs = [{"holder": "0x%040x" % (0x1000000 + i), "seats": MAX_INT} for i in range(2048)] + [{"holder": "0x%040x" % 0x2000000, "seats": 2048 + 5}]
    D("sum_wraps_2p64", cbytes(base(seats=5, holders=hs)), "s3.3: a sum of 2^64 + 5 against `seats` 5: E_CHARTER_SUM, where a sum kept in 64 bits lands on the seat count", fault("E_CHARTER_SUM"))


# ==========================================================================
# the canonical family (gencommon): s2 where both laws say the same thing
# ==========================================================================

FAMILY = G.canon_family("E_CHARTER", "E_CHARTER_MISSING")


def gen_family():
    for slug, b, note, tok, _group, _side in FAMILY:
        D(slug, b, note, fault(tok))


# ==========================================================================
# seeded: the content a seed draws
# ==========================================================================

SEEDED = 10


def gen_seeded():
    """Charters, walks, bounds and addresses whose masks, offsets, windows, posting seconds,
    registries and logic addresses are all drawn from the seed.  Deadlines and bounds are
    predicted by gencommon's prefix-sum count and checked here against its minute walk."""
    R = G.RNG
    for i in range(SEEDED):
        n = R.choice((1, 2, 3, 7, R.randint(1, 40)))
        hs, total = G.draw_holders(n)
        c = {"v": "chelek.charter/1", "chain": R.choice((1, 11155111, R.randrange(MAX_INT + 1))), "seats": total,
             "window": max(2, G.draw_window()), "offset": R.randrange(WEEK), "mask": G.draw_mask(),
             "holders": hs, "statement_md": "seed draw %d: %s\n" % (i, "".join(chr(R.choice((0x20, 0x41, 0x7e, 0xe9, 0x4e2d, 0x1f600, 0x9))) for _ in range(R.randint(0, 12))))}
        if R.randrange(3) == 0:
            c["predecessor"] = G.H20nz()
        b = cbytes(c)
        bd = G.bound_ps(c["offset"], c["mask"], c["window"])
        ws = G.watched_set(c["mask"])
        gaps = sum(1 for m in range(WEEK) if m not in ws and ((m - 1) % WEEK) in ws)
        if gaps <= 40:
            assert bd == G.bound(c["offset"], c["mask"], c["window"]), "the generator's two bounds differ"
        slug = "seeded_%02d" % i
        p = D(slug + "_check", b, "seeded: a charter drawn whole from the seed (%d holders, %d watched minutes, %d gap starts)" % (n, len(ws), gaps),
              {"bound": str(bd), "charterHash": sha(b), "ok": True, "salt": hx(G.founding_digest(c, b)), "watched": len(ws)})
        for k in range(3):
            t = G.draw_second()
            w = None if k == 0 else c["window"] + R.choice((0, 1, R.randint(0, 100000), R.randrange(1 << 45)))
            ww = c["window"] if w is None else w
            d = G.deadline_ps(c["offset"], c["mask"], t, ww)
            e = G.deadline_ps(c["offset"], c["mask"], d, ww)
            assert d == G.deadline(c["offset"], c["mask"], t, ww) and e == G.deadline(c["offset"], c["mask"], d, ww), "the generator's two walks differ"
            C.case("walk", [p, str(t)] + ([str(w)] if w is not None else []), "seeded: a walk from a drawn second under %s" % ("the charter's window" if w is None else "a drawn window at or above it"),
                   {"deadline": str(d), "expiry": str(e), "ok": True}, path=p, slug="%s_walk_%d" % (slug, k))
        C.case("walk", [p, str(G.draw_second()), str(R.randrange(c["window"]))], "seeded: a drawn window below the charter's, E_WALK_WINDOW", fault("E_WALK_WINDOW"), path=p, slug=slug + "_walk_short")
        w = G.draw_window()
        C.case("bound", [p, str(w)], "seeded: the bound under a drawn window", {"bound": str(G.bound_ps(c["offset"], c["mask"], w)), "ok": True}, path=p, slug=slug + "_bound")
        logic, wl, gl = H20(), H20(), H20()
        C.case("address", [p, logic, wl, gl], "seeded: the three addresses under drawn logic addresses", addr_pred(c, b, logic, wl, gl), path=p, slug=slug + "_address")


# ==========================================================================
# misuse
# ==========================================================================

def gen_misuse():
    p = P_OFFICE
    C.argv_case([], "HARNESS: no command", None, slug="misuse_harness_no_command")
    C.argv_case(["unknown", p], "HARNESS: an unknown command", None, path=p, slug="misuse_harness_an_unknown_command")
    C.argv_case(["check", p, "--x"], "HARNESS: an argument beyond the list, whatever its spelling", None, path=p, slug="misuse_harness_beyond_the_list")
    with open(os.path.join(HERE, "-dash.json"), "wb") as f:
        f.write(open(os.path.join(HERE, p), "rb").read())
    C.argv_case(["check", "-dash.json"], "HARNESS: every token is taken literally; a path beginning with - is a path", C.manifest[0]["predicted"], path="-dash.json", slug="dash_path_is_a_path")
    C.case("check", [], "HARNESS: an argument short", None, path="(none)", slug="check_25")
    C.case("check", [p, p], "HARNESS: an argument beyond the list", None, path=p, slug="check_26")
    C.case("check", ["docs/absent.json"], "HARNESS: an unreadable path", None, path="docs/absent.json", slug="check_27")
    C.case("walk", [p], "HARNESS: walk needs t", None, path=p, slug="walk_28")
    C.case("walk", [p, "1", "2", "3"], "HARNESS: an argument beyond the list", None, path=p, slug="walk_29")
    C.case("walk", [p, "01"], "HARNESS: a leading zero in <t> is misuse", None, path=p, slug="walk_30")
    C.case("walk", [p, "-1"], "HARNESS: a sign in <t> is misuse", None, path=p, slug="walk_31")
    C.case("walk", [p, ""], "HARNESS: an empty <t> is misuse", None, path=p, slug="walk_32")
    C.case("walk", [p, "1.5"], "HARNESS: a fraction in <t> is misuse", None, path=p, slug="walk_33")
    C.case("walk", [p, str(MAX_INT + 1)], "HARNESS: <t> past 2^53 - 1 is misuse", None, path=p, slug="walk_34")
    C.case("walk", [p, "1", "x"], "HARNESS: <w> outside the int spelling is misuse", None, path=p, slug="walk_35")
    C.case("walk", [p, "1", str(MAX_INT + 1)], "HARNESS: <w> past 2^53 - 1 under walk is misuse", None, path=p, slug="walk_w_past_max")
    C.case("bound", [p, str(MAX_INT + 1)], "HARNESS: <w> past 2^53 - 1 under bound is misuse", None, path=p, slug="bound_w_past_max")
    C.case("walk", [P_ROOT, "01"], "HARNESS: misuse before the document's fault", None, path=P_ROOT, slug="walk_36")
    C.case("walk", ["docs/absent.json", "1"], "HARNESS: an unreadable path under walk", None, path="docs/absent.json", slug="walk_37")
    C.case("bound", [p, "0"], "HARNESS: <w> at 0 under bound is misuse", None, path=p, slug="misuse_bound_zero")
    C.case("bound", [], "HARNESS: bound needs a path", None, path="(none)", slug="misuse_bound_no_path")
    C.case("walk", [], "HARNESS: walk needs a path", None, path="(none)", slug="misuse_walk_no_path")
    C.case("address", [], "HARNESS: address needs a path", None, path="(none)", slug="misuse_address_no_path")
    C.case("bound", ["docs/absent.json"], "HARNESS: an unreadable path under bound", None, path="docs/absent.json", slug="misuse_bound_unreadable")
    C.case("address", ["docs/absent.json", H20(), H20(), H20()], "HARNESS: an unreadable path under address", None, path="docs/absent.json", slug="misuse_address_unreadable")
    C.case("bound", [p, "1", "2"], "HARNESS: an argument beyond the list", None, path=p, slug="bound_39")
    C.case("bound", [p, "0x10"], "HARNESS: <w> outside the int spelling", None, path=p, slug="bound_40")
    C.case("bound", [P_ROOT, "0"], "HARNESS: misuse before the document's fault under bound", None, path=P_ROOT, slug="bound_41")
    C.case("address", [p, H20(), H20()], "HARNESS: address needs three addresses; two are an argument short", None, path=p, slug="address_42")
    C.case("address", [p, H20()], "HARNESS: one address is two arguments short", None, path=p, slug="address_one_address")
    C.case("address", [p, LETTERED.upper().replace("0X", "0x"), H20(), H20()], "HARNESS: an uppercase hex20 is misuse", None, path=p, slug="address_43")
    C.case("address", [p, H20(), H20()[:-2], H20()], "HARNESS: a short hex20 is misuse", None, path=p, slug="address_44")
    C.case("address", [p, H20(), H20(), LETTERED.upper().replace("0X", "0x")], "HARNESS: an uppercase hex20 as <ledgerLogic> is misuse", None, path=p, slug="address_ledger_upper")
    C.case("address", [p, H20(), H20(), H20()[:-2]], "HARNESS: a short hex20 as <ledgerLogic> is misuse", None, path=p, slug="address_ledger_short")
    C.case("address", [p, H20(), H20(), H20()[2:] + "00"], "HARNESS: a <ledgerLogic> without the prefix at the right length is misuse", None, path=p, slug="address_ledger_no_prefix")
    C.case("address", [p, H20(), H20(), H20(), "x"], "HARNESS: an argument beyond the list", None, path=p, slug="address_45")
    C.case("address", [P_ROOT, "0x12", H20(), H20()], "HARNESS: misuse before the document's fault under address", None, path=P_ROOT, slug="address_46")
    C.case("address", [P_ROOT, H20(), H20(), "0x12"], "HARNESS: misuse in the last argument before the document's fault under address", None, path=P_ROOT, slug="address_ledger_misuse_before_fault")
    for tag, bad in (("plus", "+1"), ("leading_space", " 1"), ("trailing_space", "1 "), ("underscore", "1_0"), ("fullwidth", "\uff11"), ("arabic_indic", "\u0661")):
        C.case("walk", [p, bad], "HARNESS: <t> spelled %r is no int of s2.2" % bad, None, path=p, slug="misuse_t_" + tag)
        C.case("bound", [p, bad], "HARNESS: <w> spelled %r is no int of s2.2" % bad, None, path=p, slug="misuse_w_" + tag)
    for tag, bad, what in G.LONG_DIGITS:
        bad = bad or "1" + "0" * 16
        C.case("walk", [p, bad], "HARNESS: <t> of %s is misuse" % what, None, path=p, slug="long_t_" + tag)
        C.case("walk", [p, "1", bad], "HARNESS: <w> of %s under walk is misuse" % what, None, path=p, slug="long_walk_w_" + tag)
        C.case("bound", [p, bad], "HARNESS: <w> of %s under bound is misuse" % what, None, path=p, slug="long_bound_w_" + tag)
    good = H20()
    for tag, bad in (("upper_prefix", "0X" + good[2:]), ("g", good[:-1] + "g"), ("underscore", good[:20] + "_" + good[21:]), ("mixed_case", "0x" + good[2:22] + LETTERED[22:].upper())):
        for k, where in enumerate(("logic", "wallet", "ledger")):
            args = [H20(), H20(), H20()]
            args[k] = bad
            C.case("address", [p] + args, "HARNESS: a hex20 argument spelled with %s is misuse, as <%sLogic>" % (tag.replace("_", " "), where if k else ""), None, path=p, slug="misuse_address_%s_%s" % (where, tag))
    C.case("address", [p, H20(), LETTERED.upper().replace("0X", "0x"), H20()], "HARNESS: an uppercase hex20 as <walletLogic> is misuse", None, path=p, slug="address_wallet_upper")
    C.case("check", ["docs"], "HARNESS: a directory is a path the command cannot read", None, path="docs", slug="misuse_check_directory")


# ==========================================================================
# the machine fields of the manifest
# ==========================================================================

TOKENS = ("E_UTF8", "E_JSON", "E_NUMBER", "E_DEPTH", "E_DUP_KEY", "E_KEY_CHARSET", "E_VALUE_CHARSET", "E_NOT_CANONICAL",
          "E_CHARTER", "E_CHARTER_MISSING", "E_CHARTER_CLOSED", "E_CHARTER_V", "E_CHARTER_CHAIN", "E_CHARTER_SEATS",
          "E_CHARTER_WINDOW", "E_CHARTER_OFFSET", "E_CHARTER_MASK", "E_CHARTER_MASK_TAIL", "E_CHARTER_MASK_EMPTY",
          "E_CHARTER_HOLDERS", "E_CHARTER_SUM", "E_CHARTER_PREDECESSOR", "E_CHARTER_STATEMENT", "E_MASK_WORD",
          "E_CHARTER_DUP_HOLDER", "E_HOLDER", "E_HOLDER_MISSING", "E_HOLDER_CLOSED", "E_HOLDER_ADDRESS", "E_HOLDER_SEATS",
          "E_WALK_WINDOW")
# the closed vocabularies of the law's s7 and of the harness's answers: every token, each command's
# accepted answer, and misuse
VOCAB = ["token:" + t for t in TOKENS] + ["check:ok", "walk:ok", "bound:ok", "address:ok", "misuse"]


def labels_of(case):
    """The labels a case witnesses, by its prediction."""
    pred = case["predicted"]
    if pred is None:
        return ["misuse"]
    cmd = case.get("cmd") or case["argv"][0]
    return [cmd + ":ok"] if pred["ok"] else ["token:" + pred["token"]]


# The boundary list (law s10.1): a precondition on the corpus, written here before any case is
# drawn and carried in the manifest.  A row is (name, one side, the other side), a side a list
# of (slug, spec): the case and what the criterion must answer on it, `ok`, a token with its
# index (`E_X`, `E_X@k`), or `exit2`.  compare.py tests every pair at every seed.
BOUNDARIES = [
    ('§2.5 tests 1 through 6, one case per token, and canonical before the root',
     [],
     [('canon_utf8', 'E_UTF8'), ('canon_json', 'E_JSON'), ('canon_number', 'E_NUMBER'), ('canon_number_negative', 'E_NUMBER'), ('canon_number_float', 'E_NUMBER'), ('canon_depth', 'E_DEPTH'), ('canon_dup_key', 'E_DUP_KEY'), ('canon_key_charset', 'E_KEY_CHARSET'), ('canon_value_charset', 'E_VALUE_CHARSET'), ('canon_pretty', 'E_NOT_CANONICAL'), ('canon_trailing_newline', 'E_NOT_CANONICAL'), ('canon_unsorted', 'E_NOT_CANONICAL'), ('canon_escape', 'E_NOT_CANONICAL'), ('canon_root_pretty_array', 'E_NOT_CANONICAL')]),
    ('§2.2 the integer bound, both sides',
     [('ok_max_seats', 'ok'), ('ok_big_window', 'ok')],
     [('canon_number_2p53', 'E_NUMBER')]),
    ('§2.5 depth 128 passing and 129 failing',
     [('canon_depth_128', 'E_CHARTER')],
     [('canon_depth', 'E_DEPTH')]),
    ('§2.1 and §2.5 the rules stated by example: +, ., 0x10, -Infinity, NaN, an exponent, a lone and a paired surrogate escape, a byte order mark, a raw control byte inside a prose string',
     [],
     [('canon_plus', 'E_NUMBER'), ('canon_dot', 'E_NUMBER'), ('canon_0x', 'E_JSON'), ('canon_neg_infinity', 'E_NUMBER'), ('canon_nan', 'E_JSON'), ('canon_exponent', 'E_NUMBER'), ('canon_surrogate_lone', 'E_JSON'), ('canon_surrogate_pair', 'E_JSON'), ('canon_bom', 'E_JSON'), ('canon_raw_tab_in_prose', 'E_JSON')]),
    ('§2.5 the earliest triggering byte between E_DEPTH and E_NUMBER',
     [],
     [('canon_depth_before_number', 'E_DEPTH'), ('canon_number_before_depth', 'E_NUMBER')]),
    ('§2.5 order, every adjacent pair of tests 1 through 6; test 2 decided whole before test 3; position never selecting among tests 3 through 6',
     [],
     [('canon_order_utf8_before_json', 'E_UTF8'), ('canon_order_json_before_dup', 'E_JSON'), ('canon_order_json_before_dup_closed', 'E_JSON'), ('canon_order_dup_before_key', 'E_DUP_KEY'), ('canon_order_dup_after_bad_key', 'E_DUP_KEY'), ('canon_order_key_before_value', 'E_KEY_CHARSET'), ('canon_order_key_after_bad_value', 'E_KEY_CHARSET'), ('canon_order_value_before_canonical', 'E_VALUE_CHARSET'), ('canon_order_value_after_bad_order', 'E_VALUE_CHARSET')]),
    ('§2.3 the charset edges: the empty key, U+001F and U+007F in a key and in a value, an escaped control outside prose',
     [('charset_pass_v_space', 'E_CHARTER_V'), ('charset_pass_v_tilde', 'E_CHARTER_V'), ('charset_pass_key_space_tilde', 'E_CHARTER_CLOSED')],
     [('canon_key_empty', 'E_KEY_CHARSET'), ('canon_key_1f', 'E_KEY_CHARSET'), ('canon_key_del', 'E_KEY_CHARSET'), ('canon_value_1f', 'E_VALUE_CHARSET'), ('canon_value_del', 'E_VALUE_CHARSET'), ('canon_value_escaped_lf', 'E_VALUE_CHARSET')]),
    ('§2.3 the suffix decided after escape decoding',
     [('value_charset_escaped_suffix', 'E_NOT_CANONICAL')],
     []),
    ('§2.4 the lowercase escape',
     [('ok_unicode_statement', 'ok')],
     [('canon_escape_upper_hex', 'E_NOT_CANONICAL')]),
    ('§2.3 the prose subtree, witnessed with a non-ASCII value',
     [('ok_unicode_statement', 'ok')],
     [('value_charset_statement_without_suffix', 'E_VALUE_CHARSET'), ('value_charset_md_mid_key', 'E_VALUE_CHARSET'), ('value_charset_suffix_md_only', 'E_VALUE_CHARSET'), ('value_charset_suffix_upper', 'E_VALUE_CHARSET'), ('closed_md_bare', 'E_CHARTER_CLOSED'), ('holder_closed', 'E_HOLDER_CLOSED@0'), ('statement_object', 'E_CHARTER_STATEMENT')]),
    ('root an object',
     [],
     [('root_array', 'E_CHARTER'), ('root_string', 'E_CHARTER'), ('root_null', 'E_CHARTER')]),
    ('required, then closed; a key that is exactly _md is prose and then beyond the list; statement without the suffix',
     [('ok_minimal', 'ok'), ('ok_predecessor', 'ok')],
     [('missing_statement', 'E_CHARTER_MISSING'), ('missing_v', 'E_CHARTER_MISSING'), ('missing_and_extra', 'E_CHARTER_MISSING'), ('closed', 'E_CHARTER_CLOSED'), ('closed_md_bare', 'E_CHARTER_CLOSED'), ('closed_statement_without_suffix', 'E_CHARTER_CLOSED'), ('closed_before_v', 'E_CHARTER_CLOSED'), ('empty_object', 'E_CHARTER_MISSING')]),
    ('v, chain, seats, window, offset',
     [('ok_other_chain', 'ok'), ('ok_chain_zero', 'ok'), ('ok_chain_max', 'ok'), ('ok_max_seats', 'ok'), ('ok_minimal', 'ok'), ('ok_offset_max', 'ok'), ('ok_offset_west', 'ok'), ('ok_big_window', 'ok')],
     [('v_2', 'E_CHARTER_V'), ('v_int', 'E_CHARTER_V'), ('v_case', 'E_CHARTER_V'), ('chain_string', 'E_CHARTER_CHAIN'), ('chain_bool', 'E_CHARTER_CHAIN'), ('seats_zero', 'E_CHARTER_SEATS'), ('seats_string', 'E_CHARTER_SEATS'), ('window_zero', 'E_CHARTER_WINDOW'), ('window_null', 'E_CHARTER_WINDOW'), ('offset_week', 'E_CHARTER_OFFSET'), ('offset_string', 'E_CHARTER_OFFSET')]),
    ('mask forty words; each word a hex32 with its index (short, long, uppercase, no prefix, a number); the tail; the empty rule',
     [('ok_last_minute', 'ok'), ('ok_words_full', 'ok'), ('ok_one_minute', 'ok'), ('ok_all_week', 'ok')],
     [('mask_39', 'E_CHARTER_MASK'), ('mask_41', 'E_CHARTER_MASK'), ('mask_object', 'E_CHARTER_MASK'), ('mask_string', 'E_CHARTER_MASK'), ('mask_word_upper', 'E_MASK_WORD@3'), ('mask_word_short', 'E_MASK_WORD@0'), ('mask_word_odd_short', 'E_MASK_WORD@1'), ('mask_word_odd_long', 'E_MASK_WORD@6'), ('mask_word_long', 'E_MASK_WORD@7'), ('mask_word_prefix_upper', 'E_MASK_WORD@9'), ('mask_word_no_prefix', 'E_MASK_WORD@8'), ('mask_word_int', 'E_MASK_WORD@39'), ('mask_word_first_of_two', 'E_MASK_WORD@2'), ('mask_tail_bit_96', 'E_CHARTER_MASK_TAIL'), ('mask_tail_bit_255', 'E_CHARTER_MASK_TAIL'), ('tail_only_bit', 'E_CHARTER_MASK_TAIL'), ('mask_empty', 'E_CHARTER_MASK_EMPTY')]),
    ("holders non-empty; each element's table with its index; the hex20 edges (zero, short, long, uppercase digits, uppercase prefix, no prefix); the repeat; the sum",
     [('ok_office_hours', 'ok'), ('ok_twenty_holders', 'ok'), ('ok_max_seats', 'ok')],
     [('holders_empty', 'E_CHARTER_HOLDERS'), ('holders_object', 'E_CHARTER_HOLDERS'), ('holder_string', 'E_HOLDER@0'), ('holder_missing', 'E_HOLDER_MISSING@0'), ('holder_missing_and_closed', 'E_HOLDER_MISSING@0'), ('holder_closed', 'E_HOLDER_CLOSED@0'), ('holder_zero', 'E_HOLDER_ADDRESS@0'), ('holder_null', 'E_HOLDER_ADDRESS@0'), ('holder_seats_null', 'E_HOLDER_SEATS@0'), ('holder_short', 'E_HOLDER_ADDRESS@0'), ('holder_long', 'E_HOLDER_ADDRESS@0'), ('holder_odd_short', 'E_HOLDER_ADDRESS@0'), ('holder_odd_long', 'E_HOLDER_ADDRESS@0'), ('holder_upper', 'E_HOLDER_ADDRESS@0'), ('holder_prefix_upper', 'E_HOLDER_ADDRESS@0'), ('holder_no_prefix', 'E_HOLDER_ADDRESS@0'), ('holder_seats_zero', 'E_HOLDER_SEATS@0'), ('holder_seats_string', 'E_HOLDER_SEATS@0'), ('holder_second_faulting', 'E_HOLDER_SEATS@1'), ('holder_first_of_two_faulting', 'E_HOLDER_SEATS@0'), ('holder_dup', 'E_CHARTER_DUP_HOLDER@1'), ('holder_dup_first_of_two', 'E_CHARTER_DUP_HOLDER@2'), ('sum_short', 'E_CHARTER_SUM'), ('sum_over', 'E_CHARTER_SUM'), ('sum_overflow', 'E_CHARTER_SUM')]),
    ('predecessor (zero, null, short, long, uppercase digits, uppercase prefix, no prefix), statement_md',
     [('ok_predecessor', 'ok'), ('ok_minimal', 'ok')],
     [('predecessor_zero', 'E_CHARTER_PREDECESSOR'), ('predecessor_null', 'E_CHARTER_PREDECESSOR'), ('predecessor_short', 'E_CHARTER_PREDECESSOR'), ('predecessor_long', 'E_CHARTER_PREDECESSOR'), ('predecessor_odd_short', 'E_CHARTER_PREDECESSOR'), ('predecessor_odd_long', 'E_CHARTER_PREDECESSOR'), ('predecessor_upper', 'E_CHARTER_PREDECESSOR'), ('predecessor_prefix_upper', 'E_CHARTER_PREDECESSOR'), ('predecessor_no_prefix', 'E_CHARTER_PREDECESSOR'), ('statement_int', 'E_CHARTER_STATEMENT'), ('statement_null', 'E_CHARTER_STATEMENT'), ('statement_object', 'E_CHARTER_STATEMENT')]),
    ("the order of decision, stated per test over the six tests of §2.5 and every test of §3.3 and §3.4 in one sequence: for every test T the corpus carries a document whose first fault in that sequence is the nearest earlier test T' that a document can fail beside T with every member T and T' read well formed, and another whose first fault is T itself beside the nearest later such test, so that no test moved earlier or later, whether or not it runs only on well-formed members, survives (order_canonical_before_missing: canonical form whole before any member is read; order_offset_before_word, order_mask_count_before_holders, order_holders_before_predecessor; the witnesses across the exclusive element blocks and against guarded moves: order_offset_before_tail, order_offset_before_empty, order_empty_before_dup_holder, order_holder_element_before_predecessor; order_empty_before_holder_element: the empty rule before any holder element; order_word_before_empty: a word's form before the empty rule across the exclusive tail pair; order_tail_before_holder_element: the tail rule before any holder element across the exclusive holders pair)",
     [],
     [('missing_and_extra', 'E_CHARTER_MISSING'), ('closed_before_v', 'E_CHARTER_CLOSED'), ('order_v_before_chain', 'E_CHARTER_V'), ('order_chain_before_seats', 'E_CHARTER_CHAIN'), ('order_seats_before_window', 'E_CHARTER_SEATS'), ('order_window_before_offset', 'E_CHARTER_WINDOW'), ('order_offset_before_mask', 'E_CHARTER_OFFSET'), ('order_mask_count_before_word', 'E_CHARTER_MASK'), ('order_word_before_tail', 'E_MASK_WORD@5'), ('order_word_before_holders', 'E_MASK_WORD@3'), ('order_tail_before_holders', 'E_CHARTER_MASK_TAIL'), ('order_empty_before_holders', 'E_CHARTER_MASK_EMPTY'), ('order_element_before_dup', 'E_HOLDER@2'), ('order_dup_before_sum', 'E_CHARTER_DUP_HOLDER@1'), ('order_sum_before_predecessor', 'E_CHARTER_SUM'), ('order_predecessor_before_statement', 'E_CHARTER_PREDECESSOR'), ('holder_missing_and_closed', 'E_HOLDER_MISSING@0'), ('holder_order_closed_before_address', 'E_HOLDER_CLOSED@0'), ('holder_order_address_before_seats', 'E_HOLDER_ADDRESS@0'), ('mask_word_first_of_two', 'E_MASK_WORD@2'), ('holder_first_of_two_faulting', 'E_HOLDER_SEATS@0'), ('holder_dup_first_of_two', 'E_CHARTER_DUP_HOLDER@2'), ('tail_only_bit', 'E_CHARTER_MASK_TAIL'), ('order_holders_before_element', 'E_CHARTER_HOLDERS')]),
    ("§2.5 the 129th bracket: opening a container, and refused by the grammar",
     [("canon_depth", "E_DEPTH")],
     [("canon_depth_refused_bracket", "E_JSON")]),
    ("§2.1 the bytes there: 0- one run and no integer, 0x10 the run 0 and then a grammar fault",
     [("canon_zero_minus", "E_NUMBER")],
     [("canon_0x", "E_JSON")]),
    ("§2.1 a sign at a value position, and after a value where the grammar admits none",
     [("canon_number_negative", "E_NUMBER")],
     [("canon_array_space_minus", "E_JSON")]),
    ("§5.4 the window rule on both sides of the charter's window",
     [("w_equal_window", "ok"), ("w_longer", "ok")],
     [("walk_window_short", "E_WALK_WINDOW"), ("walk_window_zero", "E_WALK_WINDOW"), ("all_week_window_short", "E_WALK_WINDOW"), ("one_minute_window_short", "E_WALK_WINDOW")]),
    ("§5.2 the posting minute watched, and unwatched",
     [("mid_minute_watched", "ok"), ("last_second_before_close", "ok"), ("one_minute_last_second", "ok")],
     [("mid_minute_unwatched", "ok"), ("one_minute_after", "ok"), ("alternating_odd", "ok")]),
    ("§5.2 a deadline landing on a minute boundary, and one second past it",
     [("w_one_day_of_hours", "ok"), ("last_minute_last_second", "ok")],
     [("w_eight_hours_plus_one", "ok"), ("last_minute_w61", "ok")]),
    ("§5.2 whole weeks of attention, and the largest int as a window",
     [("w_week_of_hours", "ok"), ("w_week_plus", "ok"), ("w_many_weeks", "ok")],
     [("w_huge", "ok"), ("one_minute_huge", "ok"), ("big_window_default", "ok")]),
    ("§5.2 the posting second at the epoch and at 2^53 - 1",
     [("t_zero", "ok")],
     [("t_max", "ok")]),
    ("§5.5 the bound where every minute is watched, and where some minute is not",
     [("bound_14", "ok"), ("bound_15", "ok")],
     [("bound_08", "ok"), ("bound_16", "ok"), ("bound_18", "ok"), ("bound_19", "ok"), ("bound_20", "ok"), ("bound_10078", "ok")]),
    ("§5.5 the bound under a window below the charter's, where §5.4 does not apply",
     [("bound_13", "ok"), ("bound_09", "ok")],
     [("walk_window_short", "E_WALK_WINDOW")]),
    ("§5.5 a bound past 2^53 - 1, written as dec",
     [("bound_21", "ok"), ("bound_12", "ok")],
     []),
    ("§3.3 the document's fault before the walk, the bound and the address",
     [],
     [("walk_doc_fault_first", "E_CHARTER"), ("walk_doc_fault_before_window", "E_CHARTER"), ("bound_doc_fault_first", "E_CHARTER"), ("bound_doc_fault_before_window", "E_CHARTER"), ("address_doc_fault_first", "E_CHARTER")]),
    ("§6.2 the triple and its three code hashes",
     [("address_office", "ok"), ("address_one", "ok"), ("address_big", "ok"), ("address_base", "ok")],
     []),
    ("§6.2 the ledger logic moves the ledger and its code hash and nothing else",
     [("address_base", "ok")],
     [("address_ledger_logic_changed", "ok")]),
    ("§6.2 the organ salts: the wallet under word(0) and the ledger under word(1), whatever logic each is handed",
     [("address_base", "ok")],
     [("address_same_organ_logic", "ok"), ("address_organ_logics_exchanged", "ok"), ("address_one_logic_thrice", "ok"), ("address_zero_logic", "ok")]),
    ("HARNESS address: three addresses, and an argument short or beyond",
     [("address_base", "ok")],
     [("address_42", "exit2"), ("address_one_address", "exit2"), ("address_45", "exit2"), ("misuse_address_no_path", "exit2")]),
    ("HARNESS address: the hex20 form of each of the three, the zero address admitted",
     [("address_zero_logic", "ok")],
     [("address_43", "exit2"), ("address_44", "exit2"), ("address_ledger_upper", "exit2"), ("address_ledger_short", "exit2"), ("address_ledger_no_prefix", "exit2")]),
    ("HARNESS <t> and <w>: the int spelling, 2^53 - 1 on both sides, 0 under walk and under bound",
     [("t_max", "ok"), ("w_huge", "ok"), ("bound_12", "ok"), ("walk_window_zero", "E_WALK_WINDOW")],
     [("walk_30", "exit2"), ("walk_31", "exit2"), ("walk_32", "exit2"), ("walk_33", "exit2"), ("walk_34", "exit2"), ("walk_35", "exit2"), ("walk_w_past_max", "exit2"), ("bound_w_past_max", "exit2"), ("misuse_bound_zero", "exit2"), ("bound_40", "exit2")]),
    ("HARNESS misuse before the document's fault",
     [],
     [("walk_36", "exit2"), ("bound_41", "exit2"), ("address_46", "exit2"), ("address_ledger_misuse_before_fault", "exit2")]),
    ("HARNESS the argument list: no command, an unknown command, short, beyond, an unreadable path, a path beginning with -",
     [("dash_path_is_a_path", "ok")],
     [("misuse_harness_no_command", "exit2"), ("misuse_harness_an_unknown_command", "exit2"), ("misuse_harness_beyond_the_list", "exit2"), ("check_25", "exit2"), ("check_26", "exit2"), ("check_27", "exit2"), ("walk_28", "exit2"), ("walk_29", "exit2"), ("walk_37", "exit2"), ("bound_39", "exit2"), ("misuse_bound_no_path", "exit2"), ("misuse_walk_no_path", "exit2"), ("misuse_bound_unreadable", "exit2"), ("misuse_address_unreadable", "exit2")]),
] + G.canon_family_rows(FAMILY)
# the boundaries whose two sides give one answer on every input the harness can hand in
UNOBSERVABLE = [
    ("§5.4 a window handed in past 2^53 - 1",
     "the harness hands in an int, so a window past 2^53 - 1 is misuse and never an answer of the law's; a second past it is reached from inside, the expiry walking from a deadline that passes it"),
    ("§5.5 the search confined to the starts of unwatched minutes after a watched one, and the search over every minute start",
     "the greatest value is the same however it is reached, so the two searches give one bound on every schedule"),
]


def boundaries():
    """The boundary list whole: the rows above, each with both its sides named, and the rows of
    the member tables, whose cases gen_tables and gen_misuse write."""
    OKC = [("ok_office_hours", "ok")]
    misuse = lambda prefix: [(c["slug"], "exit2") for c in C.manifest if c["slug"].startswith(prefix)]  # noqa: E731
    rows = G.complete_rows(BOUNDARIES, fills=[
        ("§2.5 tests 1 through 6", 0, OKC),
        ("§2.1 and §2.5 the rules stated by example", 0, OKC),
        ("§2.5 order, every adjacent pair", 0, OKC),
        ("root an object", 0, OKC),
        ("the order of decision", 0, OKC),
        ("§2.3 the suffix decided after escape decoding", 1, [("value_charset_md_mid_key", "E_VALUE_CHARSET")]),
        ("§5.5 a bound past 2^53 - 1", 1, [("bound_08", "ok")]),
        ("§3.3 the document's fault before", 0, [("anchor_tuesday_ten", "ok"), ("bound_08", "ok"), ("address_base", "ok")]),
        ("HARNESS misuse before the document's fault", 0, [("walk_doc_fault_first", "E_CHARTER")]),
        ("§6.2 the organ salts", 0, [("address_office", "ok"), ("address_one", "ok"), ("address_big", "ok")]),
    ], swaps=[("§2.5 the earliest triggering byte", ["canon_depth_before_number"])], drops=["§6.2 the triple and its three code hashes"])
    return rows + [
        ("§3.3, §3.4 each required member absent alone, every other member well formed", OKC, ROWS["absent"]),
        ("§1 a member present as null is a member present and fails its own row", [("ok_predecessor", "ok")], ROWS["null"]),
        ("§1 the int form refuses a boolean, in every int row", [("ok_chain_zero", "ok")], ROWS["bool"] + [("chain_bool", "E_CHARTER_CHAIN")]),
        ("§1 the digit alphabet of hex20 and hex32, at the right length under the right prefix", [("ok_predecessor", "ok")], ROWS["hex"]),
        ("§3.3 no holder repeated: the holder alone is the key, and the index is the first element an earlier one answers",
         [("ok_twenty_holders", "ok")], ROWS["repeat"] + [("holder_dup", "E_CHARTER_DUP_HOLDER@1"), ("holder_dup_first_of_two", "E_CHARTER_DUP_HOLDER@2")]),
        ("§3.3 the sum past 2^53 - 1 and past 2^64", [("ok_max_seats", "ok")], [("sum_overflow", "E_CHARTER_SUM"), ("sum_wraps_2p64", "E_CHARTER_SUM")]),
        ("HARNESS <t> and <w>: the digits 0 through 9 and nothing beside them", [("t_max", "ok"), ("bound_13", "ok")], misuse("misuse_t_") + misuse("misuse_w_")),
        ("HARNESS <t> and <w>: a digit string of any length is answered, 16 digits holding 2^53 - 1", [("t_max", "ok"), ("w_huge", "ok")],
         misuse("long_t_") + misuse("long_walk_w_") + misuse("long_bound_w_")),
        ("HARNESS address: the digit alphabet, the prefix and the case of each hex20 argument", [("address_base", "ok")],
         misuse("misuse_address_logic_") + misuse("misuse_address_wallet_") + misuse("misuse_address_ledger_") + [("address_wallet_upper", "exit2")]),
        ("HARNESS a directory is no readable path", [("dash_path_is_a_path", "ok")], [("misuse_check_directory", "exit2")]),
    ]


def main():
    global C
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    G.seed(a.seed)
    C = G.Corpus(HERE, ["docs"])
    gen_check()
    gen_walk()
    gen_bound()
    gen_address()
    gen_tables()
    gen_family()
    gen_seeded()
    gen_misuse()
    n = C.finish(a.seed, "docs/chelek-charter-v1.md", "chelek-conformance/HARNESS-CHARTER.md", VOCAB, labels_of, boundaries(), UNOBSERVABLE)
    print("charter corpus: %d cases, seed %d" % (n, a.seed))


if __name__ == "__main__":
    main()
