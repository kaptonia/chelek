#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
gen.py - corpus generator for the `chelek.proposal/1` convergence run.

Written from docs/chelek-proposal-v1.md and HARNESS-PROPOSAL.md.  Every
prediction is written by hand from the text (or `null` where the case is
harness misuse and the expected outcome is exit 2 with no output); the
digests and readings an accepted answer carries are computed by
../gencommon.py's own code, a third opinion beside the criterion and the
candidates, never authoritative.

Usage:  python3 gen.py --seed 1
Populates ./docs and writes manifest.json.
"""
import argparse
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
import gencommon as G  # noqa: E402
from gencommon import cbytes, cbytes_unsorted, hx, addr, H32, H20, fault, sha, ZERO20, ZERO32, LETTERED  # noqa: E402

C = None
MAX_INT = (1 << 53) - 1
MAX_U256 = (1 << 256) - 1
# one bit set in each byte of a 256-bit word above the lowest, and the top bit: 2^8, 2^16, ..., 2^248, 2^255
ONE_BITS = [8 * j for j in range(1, 32)] + [255]
# an amount whose payer is its holder takes the lowest byte's one bit as well (2^0), so that gated, as priced and contribution, meets an amount of one
AMOUNT_BITS = [0] + ONE_BITS
PAY = hx(G.selector("pay(address,address,uint256)"))
CONSENT = hx(G.selector("consent(bytes32)"))


def sel(s):
    return hx(G.selector(s))


def pay_call(token=None, to=None, amount=1000):
    return {"to": addr("wallet"), "value": "0",
            "data": PAY + (token or addr("token"))[2:].rjust(64, "0") + (to or addr("payee"))[2:].rjust(64, "0") + "%064x" % amount}


def base(**over):
    p = {"v": "chelek.proposal/1", "chain": 1,
         "calls": [pay_call()],
         "documents": [{"sha256": H32(), "kind": "abi", "name": "wallet.abi.json"}],
         "tags": ["procurement", "acme"],
         "note_md": "Pay the invoice for March.\n"}
    p.update(over)
    return p


def ok(p, b):
    pred = {"contribution": G.contribution(p), "digest": hx(G.proposal_digest(p)), "gated": G.gated(p), "ok": True,
            "priced": G.priced(p), "proposalHash": sha(b), "structural": G.structural(p)}
    assert pred["gated"] or not pred["priced"], "a priced proposal is gated (s4.3)"
    assert pred["structural"] or not pred["gated"], "a gated proposal carries an issue and is structural"
    return pred


def D(slug, b, note, predicted):
    path = C.write("docs", slug, b)
    C.case("check", [path], note, predicted, path=path, slug=slug)
    return path


def OK(slug, p, note):
    b = cbytes(p)
    return D(slug, b, note, ok(p, b))


def contribution(**over):
    p = base(calls=[], token=addr("token"), share="500")
    p.update(over)
    return p


def issue_el(tag="inv", seats=1, amount="1000"):
    return {"holder": addr(tag), "payer": addr(tag + "-wallet"), "seats": seats, "amount": amount}


def own_el(tag="own", seats=1, amount="0"):
    """An issue element whose payer is its holder: at no price, a minting anyone may fire."""
    return {"holder": addr(tag), "payer": addr(tag), "seats": seats, "amount": amount}


def gen_ok():
    global P_OK
    P_OK = OK("ok_spend", base(), "a spend: one pay call on the wallet, an abi document, two tags")
    OK("ok_contribution", contribution(), "s3.2: a contribution with no calls, token and share")
    OK("ok_contribution_with_calls", contribution(calls=[pay_call()]), "s3.2: a contribution whose calls spend it")
    OK("ok_issue", contribution(issue=[issue_el()]), "s3.2: a minting: token, share and one issue; structural")
    OK("ok_issue_share_zero", contribution(share="0", issue=[issue_el()]), "s3.3: share zero beside an issue, an investor alone contributing")
    OK("ok_issue_two", contribution(issue=[issue_el("inv1", 3, "0"), issue_el("inv2", 1, str(MAX_U256))]), "s3.4: two investors, an amount of zero and one of 2^256 - 1")
    OK("ok_window", base(window=86400), "s3.2: a window of a day")
    OK("ok_window_one", base(window=1), "s3.2: a window of one second")
    OK("ok_window_max", base(window=MAX_INT), "s3.2: a window at 2^53 - 1, the top of the int universe")
    OK("ok_chain_zero", base(chain=0), "s3.2: chain 0 is an int; the passing edge of s1's int at 0")
    OK("ok_issue_seats_max", contribution(issue=[issue_el("inv", MAX_INT, "1000")]), "s3.4: an issue of 2^53 - 1 seats, the int's upper edge, enters the digest whole")
    OK("ok_no_documents_no_tags", base(documents=[], tags=[]), "s3.2: documents and tags may be empty")
    OK("ok_empty_data", base(calls=[{"to": addr("x"), "value": "0", "data": "0x"}]), "s3.4: an empty calldata")
    OK("ok_value", base(calls=[{"to": addr("x"), "value": str(MAX_U256), "data": "0x00"}]), "s3.4: value at 2^256 - 1, one byte of data")
    OK("ok_many_calls", base(calls=[pay_call(amount=i) for i in range(5)]), "s3.2: five calls in order")
    OK("ok_documents", base(documents=[{"sha256": H32(), "kind": "eravon.link/1", "name": "payload.json"}, {"sha256": H32(), "kind": "eravon.terms/1", "name": "terms.md"}, {"sha256": H32(), "kind": "abi", "name": "Eravon.abi.json"}]),
       "s3.4: three documents of three kinds")
    OK("ok_unicode_note", base(note_md="付款 ✓\ttab\u0000nul\u001f\n"), "s1: note_md is prose, U+001F emitted as the lowercase escape")
    OK("ok_all_members", base(window=3600, token=addr("token"), share="5", issue=[issue_el()]), "s3.2: every one of the ten members present")
    OK("ok_empty_note", base(note_md=""), "s3.2: an empty note is a string")
    OK("ok_tags_spaces", base(tags=["a department", " ", "~"]), "s3.2: a tag is a non-empty skeleton string; a space alone is one")
    OK("ok_kind_one_char_low", base(documents=[{"sha256": H32(), "kind": "!", "name": "a"}]), "s1: a symbol of one character, the charset's low edge; non-empty is the whole of the length rule")
    OK("ok_kind_one_char_high", base(documents=[{"sha256": H32(), "kind": "~", "name": "a"}]), "s1: a symbol of one character, the charset's high edge")
    OK("ok_kind_symbol_edges", base(documents=[{"sha256": H32(), "kind": "!~", "name": "token abi.json"}]), "s3.4: a symbol of the charset's two edges, and a name with a space")
    OK("ok_share_one", contribution(share="1"), "s3.3: a share of one without an issue is admitted")
    OK("ok_chain_big", base(chain=MAX_INT), "s3.2: chain at 2^53 - 1")
    OK("ok_share_max", contribution(share=str(MAX_U256)), "s3.2: share at 2^256 - 1")
    OK("ok_consent_call", base(calls=[{"to": addr("logic"), "value": "0", "data": CONSENT + H32()[2:]}], documents=[{"sha256": H32(), "kind": "eravon.link/1", "name": "payload.json"}, {"sha256": H32(), "kind": "eravon.terms/1", "name": "terms.md"}]),
       "s4.2: a consent call is a call like any other here; the importer's tests are outside this law")
    # the structural reading
    for name in G.STRUCTURAL:
        OK("structural_" + name.split("(")[0], base(calls=[{"to": addr("self"), "value": "0", "data": sel(name) + "00" * 32}]), "s4.2: %s takes the structural voice" % name)
    OK("structural_foreign_target", base(calls=[pay_call(), {"to": addr("upper"), "value": "0", "data": sel("affirm(uint256)") + "%064x" % 7}]), "s4.2: the reading looks at the bytes alone, whatever the target")
    OK("structural_selector_alone", base(calls=[{"to": addr("self"), "value": "0", "data": sel("setSuccessor(address)")}]), "s4.2: exactly four bytes is a data of at least 4")
    OK("not_structural_three_bytes", base(calls=[{"to": addr("self"), "value": "0", "data": sel("setSuccessor(address)")[:8]}]), "s4.2: three bytes match no selector")
    OK("not_structural_prefix_only", base(calls=[{"to": addr("self"), "value": "0", "data": sel("appoint(address,string[])")[:8] + "ff" + "00" * 32}]), "s4.2: the first three bytes of a selector followed by another byte")
    OK("not_structural_offset", base(calls=[{"to": addr("self"), "value": "0", "data": "0x00" + sel("affirm(uint256)")[2:]}]), "s4.2: a selector at offset 1 is no selector")
    OK("structural_full_hash", base(calls=[{"to": addr("self"), "value": "0", "data": hx(G.keccak256(b"affirm(uint256)"))}]), "s4.2: the whole keccak256 of the string begins with its selector, so it is read as structural")
    OK("not_structural_dismiss", base(calls=[{"to": addr("self"), "value": "0", "data": sel("dismiss(address)") + "00" * 32}]), "s4.2: dismiss is no proposal type and takes no majority")
    OK("not_structural_similar_string", base(calls=[{"to": addr("self"), "value": "0", "data": sel("affirm(uint8)") + "00" * 32}]), "s4.2: a string one byte off hashes elsewhere")
    OK("structural_allow_on_own_wallet", base(calls=[{"to": addr("wallet"), "value": "0", "data": sel("allow(address,address,uint256)") + "00" * 96}]), "s4.2: an allowance the wallet grants takes the structural voice, whatever the amount")
    OK("structural_bindWallet_at_upper", base(calls=[{"to": addr("upper"), "value": "0", "data": sel("bindWallet(address,address)") + "00" * 64}]), "s4.2: a binding at an upper table takes the structural voice")
    OK("not_structural_acceptFunding", base(calls=[{"to": addr("upper"), "value": "0", "data": sel("acceptFunding(address)") + "00" * 32}]), "s4.2: acceptFunding is a wallet's word, not among the thirteen")
    OK("not_structural_pay", base(calls=[pay_call()]), "s4.2: the wallet's pay is a spend")
    OK("not_structural_allow_offset", base(calls=[{"to": addr("wallet"), "value": "0", "data": "0x00" + sel("allow(address,address,uint256)")[2:]}]), "s4.2: allow's selector at offset 1 is no selector")
    OK("structural_with_value", base(calls=[{"to": addr("self"), "value": "7", "data": sel("setSuccessor(address)") + "00" * 32}]), "s4.2: the reading looks at data alone; a nonzero value changes nothing")
    # the ways a call misses each of the thirteen: shorter than 4 bytes, a selector in its first 3
    # bytes only, and the selector at another offset
    sels = {G.selector(n) for n in G.STRUCTURAL}
    for name in G.STRUCTURAL:
        short = name.split("(")[0]
        s4 = G.selector(name)
        other = bytes([s4[3] ^ 0xff])
        assert s4[:3] + other not in sels
        OK("miss_short_" + short, base(calls=[{"to": addr("self"), "value": "0", "data": hx(s4[:3])}]), "s4.2: the first three bytes of %s are a data shorter than 4 bytes" % name)
        OK("miss_prefix3_" + short, base(calls=[{"to": addr("self"), "value": "0", "data": hx(s4[:3] + other) + "00" * 32}]), "s4.2: %s matched in its first 3 bytes only" % name)
        OK("miss_offset1_" + short, base(calls=[{"to": addr("self"), "value": "0", "data": "0x00" + s4.hex() + "00" * 32}]), "s4.2: the selector of %s at offset 1" % name)
        OK("miss_offset4_" + short, base(calls=[{"to": addr("self"), "value": "0", "data": PAY + s4.hex() + "00" * 28}]), "s4.2: the selector of %s at offset 4, after another function's" % name)
        OK("miss_hash_tail_" + short, base(calls=[{"to": addr("self"), "value": "0", "data": hx(G.keccak256(name.encode("ascii"))[4:])}]), "s4.2: the last 28 bytes of the hash of %s, the selector cut off" % name)
    OK("structural_second_call", base(calls=[pay_call(), pay_call(amount=2), {"to": addr("upper"), "value": "0", "data": sel("approveSeats(address,uint256)") + "00" * 64}]), "s4.2: some element of calls, the last of three, carries a selector of the thirteen")
    OK("structural_approveSeats_at_upper", base(calls=[{"to": addr("upper"), "value": "0", "data": sel("approveSeats(address,uint256)") + addr("book")[2:].rjust(64, "0") + "%064x" % 3}]), "s4.2: an approval of an operator over seats the company holds at an upper table takes the structural voice")
    OK("not_structural_sale_after_approval", base(calls=[{"to": addr("book"), "value": "0", "data": sel("sell(address,uint256,uint256,address[],uint256[],address)") + "00" * 192}]), "s4.2: an operator's sale within a standing approval carries none of the thirteen and passes on silence")
    # every other entry of the standard, of its book, of its copies book and of the succession book it reads, and the views named here, read non-structural (tooling: the lists mirror the ABIs)
    seen = {"not_structural_setSuccessor"}
    for name in ("found(bytes32,uint256,uint256,uint256,uint256[40],(address,uint256)[])", "propose(uint256,(address,uint256,bytes)[],address,uint256,(address,address,uint256,uint256)[],bytes32)", "object(uint256)", "objectUpstream(address,uint256,address[])", "executeProposal(uint256)", "consentIssue(uint256)", "setSuccessor(address,address)", "rescue(address)", "book(address)", "withdraw(address)", "withdrawFor(address,address)", "withdrawUpTo(address,address,uint256)", "pull(address,address,uint256)", "fund(address)", "sweep(address)", "init()", "init(address)",
                 "transferSeatsFrom(address,address,uint256)", "seatAllowance(address,address)",
                 "open(address)", "bookOf(address)", "bid(address,uint256,uint256,address)", "sell(address,uint256,uint256,address[],uint256[],address)", "requestCancel(uint256)", "withdraw(uint256)", "declare(address,uint256,uint256,uint256,uint256,uint256)", "bidIssue(uint256,uint256,uint256,address)", "close(uint256)", "endorse(uint256,uint256)", "settle(uint256)", "void(uint256)", "refund(uint256,address)",
                 "finalize(uint256)", "standing()", "holdSeats(address,uint256)", "releaseSeats(address,address,uint256)", "heldSeats(address,address)",
                 "current(address)", "root(address)", "pending(address)", "entered(address)", "record(address,uint256)", "strike(uint256,address)", "copyOf(address,uint256)", "chainsOf(address)",
                 "bidAcross(address,uint256,uint256,address,address[],uint256)", "sellAcross(uint256,uint256,address)", "freeze(bytes32,address,uint256,address[],uint256)", "release(uint256,bytes[])", "thaw(uint256)", "subscribe(address,uint256,address,address[],uint256)", "collect(uint256,bytes[])", "unlock(uint256)", "declareAcross(address,uint256,uint256,uint256,uint256,uint256,address[])", "bidIssueAcross(uint256,uint256,uint256,address,address[])", "note(bytes32,address[],uint256)", "mint(uint256,bytes[])"):
        slug = "not_structural_" + name.split("(")[0]
        while slug in seen:
            slug += "_2"
        seen.add(slug)
        assert G.selector(name) not in sels
        OK(slug, base(calls=[{"to": addr("self"), "value": "0", "data": sel(name) + "00" * 32}]), "s4.2: %s is not among the thirteen" % name)
    # the contribution reading and the priced reading (s4.3), and the readings together
    OK("reading_spend", base(), "s4.2, s4.3: a spend reads false on all four")
    OK("reading_contribution", contribution(share="1"), "s4.3: a share of one is nonzero; contribution alone")
    OK("reading_contribution_share_max", contribution(share=str(MAX_U256)), "s4.3: a share of 2^256 - 1 is nonzero")
    OK("reading_contribution_share_2p64", contribution(share=str(1 << 64)), "s4.3: a share of 2^64 is nonzero, its low 64 bits all zero")
    for k in ONE_BITS:
        if k != 64:
            OK("reading_contribution_share_2p%d" % k, contribution(share=str(1 << k)), "s4.3: a share of 2^%d is nonzero, that one bit of its 256 set" % k)
    OK("reading_structural_call", base(calls=[{"to": addr("self"), "value": "0", "data": sel("setSuccessor(address)") + "00" * 32}]), "s4.2, s4.3: a structural call with no token reads true, false, false, false")
    OK("reading_contribution_structural_call", contribution(calls=[{"to": addr("self"), "value": "0", "data": sel("affirm(uint256)") + "00" * 32}]), "s4.2, s4.3: a contribution beside a structural call reads true, true, false, false")
    OK("reading_gift_seats", contribution(share="0", issue=[issue_el("p1", 2, "0")]), "s4.3: a token under a zero share and an issue of zero amounts alone reads false on contribution and on priced; its payer is no holder, so it is gated")
    OK("reading_gift_seats_three", contribution(share="0", issue=[issue_el("p1", 2, "0"), issue_el("p2", 1, "0"), issue_el("p3", 5, "0")]), "s4.3: three issue elements, every amount zero: priced false")
    OK("reading_contribution_gift", contribution(issue=[issue_el("p1", 2, "0")]), "s4.3: a nonzero share beside an issue of zero amounts: contribution true, priced false")
    OK("reading_priced_one", contribution(share="0", issue=[issue_el("i1", 1, "1")]), "s4.3: one issue element with an amount of one: priced true, contribution false under the zero share")
    OK("reading_priced_last_of_three", contribution(share="0", issue=[issue_el("i1", 1, "0"), issue_el("i2", 1, "0"), issue_el("i3", 1, "7")]), "s4.3: some element: only the last of three amounts is nonzero, priced true")
    OK("reading_priced_first_of_three", contribution(share="0", issue=[issue_el("i1", 1, "7"), issue_el("i2", 1, "0"), issue_el("i3", 1, "0")]), "s4.3: only the first of three amounts is nonzero, priced true")
    OK("reading_priced_amount_max", contribution(share="0", issue=[issue_el("i1", 1, str(MAX_U256))]), "s4.3: an amount of 2^256 - 1 is nonzero")
    OK("reading_priced_amount_2p64", contribution(share="0", issue=[own_el("i1", 1, str(1 << 64))]), "s4.3: an amount of 2^64 whose payer is its holder is nonzero, its low 64 bits all zero: priced, and gated by the amount alone")
    for k in AMOUNT_BITS:
        if k != 64:
            OK("reading_priced_amount_2p%d" % k, contribution(share="0", issue=[own_el("i1", 1, str(1 << k))]), "s4.3: an amount of 2^%d whose payer is its holder is nonzero, that one bit of its 256 set: priced, and gated by the amount alone" % k)
    OK("reading_priced_amounts_sum_2p256", contribution(share="0", issue=[own_el("g1", 1, "1"), own_el("g2", 1, str(MAX_U256))]), "s4.3: every element names one address twice and the two amounts, 1 and 2^256 - 1, sum to 2^256: each is nonzero, so the minting is priced and gated; a reader that sums them in 256 bits reads zero")
    OK("reading_all_three", contribution(issue=[issue_el("i1", 1, "1000")]), "s4.2, s4.3: a contribution beside a priced minting reads true on all four")
    book = addr("book")
    OK("reading_auction_issue", contribution(share="0", issue=[{"holder": addr("w%d" % i), "payer": book, "seats": 1 + i, "amount": str(900 * (1 + i))} for i in range(4)]),
       "s4.3: the shape a table mints at one price to several bidders through one payer: a token, a zero share, every amount nonzero, no calls; structural, priced and gated, no contribution")
    OK("reading_zero_share_issue_with_calls", contribution(share="0", calls=[pay_call()], issue=[issue_el("i1", 1, "0")]), "s4.3: a zero share beside an issue and a spend: contribution false, priced false")
    # the gated reading (s4.3): a nonzero amount, or a payer that is not the holder, in some element
    OK("reading_gated_priced_own_payer", contribution(share="0", issue=[own_el("g1", 1, "5")]), "s4.3: an amount of five whose payer is its holder: priced, and gated by the amount alone")
    OK("reading_gated_zero_other_payer", contribution(share="0", issue=[{"holder": addr("g1"), "payer": addr("book"), "seats": 2, "amount": "0"}]), "s4.3: an amount of zero whose payer is another address: gated by the payer alone, priced false")
    OK("reading_gift_own_payer", contribution(share="0", issue=[own_el("g1", 2)]), "s4.3: a token under a zero share and one element that pays nothing and names one address twice reads false on all three; the minting is structural")
    OK("reading_gift_own_payer_three", contribution(share="0", issue=[own_el("g1", 2), own_el("g2", 1), own_el("g3", 5)]), "s4.3: three elements, each paying nothing and naming one address twice: gated false")
    OK("reading_gated_last_of_three", contribution(share="0", issue=[own_el("g1", 1), own_el("g2", 1), {"holder": addr("g3"), "payer": addr("g1"), "seats": 1, "amount": "0"}]), "s4.3: some element: only the last of three names another payer, and that payer is an earlier element's holder")
    OK("reading_gated_first_of_three", contribution(share="0", issue=[{"holder": addr("g1"), "payer": addr("book"), "seats": 1, "amount": "0"}, own_el("g2", 1), own_el("g3", 1)]), "s4.3: only the first of three names another payer")
    OK("reading_gated_swapped_payers", contribution(share="0", issue=[{"holder": addr("g1"), "payer": addr("g2"), "seats": 1, "amount": "0"}, {"holder": addr("g2"), "payer": addr("g1"), "seats": 1, "amount": "0"}]), "s4.3: two elements at no price, each paying for the other: every holder is a payer and every payer a holder, and each element's payer is not its own holder, so it is gated")
    OK("reading_gated_amount_first_of_three_own", contribution(share="0", issue=[own_el("g1", 1, "7"), own_el("g2", 1), own_el("g3", 1)]), "s4.3: every element names one address twice; only the first of three amounts is nonzero: priced and gated by that amount")
    OK("reading_gated_amount_last_of_three_own", contribution(share="0", issue=[own_el("g1", 1), own_el("g2", 1), own_el("g3", 1, "7")]), "s4.3: every element names one address twice; only the last of three amounts is nonzero: priced and gated by that amount")
    OK("reading_gated_amount_2p128_last_of_three", contribution(share="0", issue=[own_el("g1", 1), own_el("g2", 1), own_el("g3", 1, str(1 << 128))]), "s4.3: every element names one address twice; only the last of three amounts is nonzero, and it is 2^128, its low 128 bits all zero: priced and gated by that amount")
    OK("reading_contribution_gift_own_payer", contribution(issue=[own_el("g1", 2)]), "s4.2, s4.3: a nonzero share beside a minting anyone may fire reads true, true, false, false")
    OK("reading_contribution_gated_zero", contribution(issue=[{"holder": addr("g1"), "payer": addr("book"), "seats": 2, "amount": "0"}]), "s4.2, s4.3: a nonzero share beside a minting at no price that one address fires reads true, true, false, true")
    OK("reading_across_issue", contribution(share="0", calls=[{"to": addr("book"), "value": "0", "data": sel("note(bytes32,address[],uint256)") + H32()[2:] + "%064x" % 96 + "%064x" % 1893456000 + "%064x" % 1 + addr("signer")[2:].rjust(64, "0")}],
                                            issue=[{"holder": addr("w%d" % i), "payer": addr("book"), "seats": 1 + i, "amount": "0"} for i in range(3)]),
       "s4.3: the shape a table mints on several chains: a token, a zero share, every element at no price under one payer that is no holder, one call; structural and gated, neither priced nor a contribution")


def gen_faults():
    b = cbytes(base())
    # ---- canonical before the root
    D("canon_utf8", b.replace(b'"v"', b'"\xffv"'), "canonical: E_UTF8", fault("E_UTF8"))
    D("canon_json", b[:-1], "canonical: E_JSON", fault("E_JSON"))
    D("canon_number", b.replace(b'"chain":1', b'"chain":1.0'), "canonical: E_NUMBER", fault("E_NUMBER"))
    D("canon_depth", b"[" * 129 + b"]" * 129, "canonical: E_DEPTH", fault("E_DEPTH"))
    D("canon_dup_key", b.replace(b'"chain":1,', b'"chain":1,"chain":1,'), "canonical: E_DUP_KEY", fault("E_DUP_KEY"))
    D("canon_depth_refused_bracket", b"[" * 128 + b"1[", "s2.5: a bracket the grammar refuses opens no container; after 128 containers and a value, a [ where a 129th would open is a grammar failure, E_JSON and never E_DEPTH", fault("E_JSON"))
    D("canon_zero_minus", b.replace(b'"chain":1', b'"chain":0-'), "s2.1: the bytes there are the maximal run drawn from the digits, +, -, ., e and E; 0- is one run and no integer, E_NUMBER and never the integer 0 then a grammar fault", fault("E_NUMBER"))
    D("canon_array_space_minus", b"[1 -2]", "s2.1: after a value and a space the grammar admits no value, so the - opens no value position of numeric shape; a grammar failure, E_JSON", fault("E_JSON"))
    q = base(); del q["note_md"]
    D("order_canonical_before_missing", cbytes(q) + b"\n", "s2.5 before s3.3: canonical form is decided whole before any member is read; a missing member beside a trailing line feed is E_NOT_CANONICAL", fault("E_NOT_CANONICAL"))
    D("canon_key_charset", b.replace(b'"chain"', b'"cha\xc3\xafn"'), "canonical: E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_charset", cbytes(base(tags=["部门"])), "canonical: E_VALUE_CHARSET, a tag outside the skeleton charset", fault("E_VALUE_CHARSET"))
    D("canon_value_charset_name", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "name": "钱包"}])), "canonical: E_VALUE_CHARSET, a document name outside the charset", fault("E_VALUE_CHARSET"))
    D("canon_pretty", json.dumps(base(), indent=1).encode("utf-8"), "canonical: E_NOT_CANONICAL", fault("E_NOT_CANONICAL"))
    p = base()
    D("canon_unsorted", cbytes_unsorted([("v", p["v"]), ("chain", p["chain"]), ("calls", p["calls"]), ("documents", p["documents"]), ("tags", p["tags"]), ("note_md", p["note_md"])]), "canonical: E_NOT_CANONICAL, member order", fault("E_NOT_CANONICAL"))
    D("canon_root_pretty", b"[ ]", "canonical before the root: a non-canonical array is E_NOT_CANONICAL, never E_PROPOSAL", fault("E_NOT_CANONICAL"))
    D("canon_number_2p53", b.replace(b'"chain":1', b'"chain":9007199254740992'), "s2.2: 2^53 is outside the universe, E_NUMBER", fault("E_NUMBER"))
    D("canon_depth_128", b"[" * 128 + b"]" * 128, "s2.5: 128 nested containers pass test 2; the root is then no object", fault("E_PROPOSAL"))
    D("canon_plus", b.replace(b'"chain":1', b'"chain":+1'), "s2.5: a value position whose first byte is + names E_NUMBER, never E_JSON", fault("E_NUMBER"))
    D("canon_dot", b.replace(b'"chain":1', b'"chain":.5'), "s2.5: a value position whose first byte is . names E_NUMBER", fault("E_NUMBER"))
    D("canon_0x", b.replace(b'"chain":1', b'"chain":0x10'), "s2.5: 0x10 is the integer 0 then a grammar fault at x, E_JSON", fault("E_JSON"))
    D("canon_neg_infinity", b.replace(b'"chain":1', b'"chain":-Infinity'), "s2.5: -Infinity opens a numeric shape, E_NUMBER", fault("E_NUMBER"))
    D("canon_nan", b.replace(b'"chain":1', b'"chain":NaN'), "s2.5: NaN spells no value, E_JSON", fault("E_JSON"))
    D("canon_exponent", b.replace(b'"chain":1', b'"chain":1e3'), "s2.5: an exponent is outside s2.2's form, E_NUMBER", fault("E_NUMBER"))
    D("canon_order_value_after_bad_order", b'{"b":1,"a":1,"c":"\xc3\xa9"}', "s2.5: position never selects between tests 5 and 6; the value later in the bytes is named before the order fault earlier in them", fault("E_VALUE_CHARSET"))
    D("value_charset_suffix_md_only", cbytes(base(xmd="\u00e9")), "s2.3: a key ending in md without the underscore opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_suffix_upper", cbytes(base(x_MD="\u00e9")), "s2.3: the suffix is the three bytes _md; _MD opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_escaped_suffix", cbytes(base(x_md="\u0001")).replace(b'"x_md"', b'"x\\u005fmd"'), "s2.3: the suffix is read after decoding, so an escaped _md opens a prose subtree and its control passes the charset; the escape then fails canonical form", fault("E_NOT_CANONICAL"))
    D("canon_surrogate_lone", b.replace(b'for March.', b'for \\ud800 March.'), "s2.3: a lone surrogate escape inside the prose is E_JSON", fault("E_JSON"))
    D("canon_surrogate_pair", b.replace(b'for March.', b'for \\ud83d\\ude00 March.'), "s2.3: a surrogate pair by escapes is E_JSON as well", fault("E_JSON"))
    D("canon_bom", b"\xef\xbb\xbf" + b, "s2.3: a byte order mark before the value is E_JSON", fault("E_JSON"))
    D("canon_raw_tab_in_prose", b.replace(b'for March.', b'for\tMarch.'), "s2.3: a raw control byte inside a prose string is a grammar fault, E_JSON", fault("E_JSON"))
    D("canon_depth_before_number", b"[" * 129 + b"01", "s2.5: the earliest triggering byte, the 129th bracket before the number", fault("E_DEPTH"))
    D("canon_number_before_depth", b"[01," + b"[" * 129, "s2.5: the earliest triggering byte, the number before the 129th bracket", fault("E_NUMBER"))
    D("canon_order_utf8_before_json", b'{"a":1,}' + b"\xff", "s2.5 order: test 1 over the whole length before test 2's grammar fault", fault("E_UTF8"))
    D("canon_order_json_before_dup", b'{"chain":1,"chain":1', "s2.5 order: a grammar fault before the repeated key", fault("E_JSON"))
    D("canon_order_dup_before_key", b'{"chain":1,"chain":1,"\xc3\xa9":1}', "s2.5 order: the repeat before the key charset", fault("E_DUP_KEY"))
    D("canon_order_key_before_value", b'{"\xc3\xa9":"\xc3\xa9"}', "s2.5 order: the key charset before the value charset", fault("E_KEY_CHARSET"))
    D("canon_order_value_before_canonical", b'{"v":"\xc3\xa9","chain":1}', "s2.5 order: the value charset before canonical order", fault("E_VALUE_CHARSET"))
    D("canon_order_dup_after_bad_key", b'{"\xc3\xa9":1,"a":1,"a":1}', "s2.5: position never selects between tests 3 and 4", fault("E_DUP_KEY"))
    D("canon_order_key_after_bad_value", b'{"a":"\xc3\xa9","\xc3\xa9":1}', "s2.5: position never selects between tests 4 and 5", fault("E_KEY_CHARSET"))
    D("canon_order_json_before_dup_closed", b'{"chain":{"a":1,"a":2},]', "s2.5 order: test 2 whole before test 3, the repeated key's object having closed", fault("E_JSON"))
    D("canon_key_1f", b.replace(b'"chain"', b'"cha\\u001fin"'), "s2.3: U+001F in a key, E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_1f", b.replace(b'"procurement"', b'"procurement\\u001f"'), "s2.3: U+001F ending a skeleton value, E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("charset_pass_key_space_tilde", cbytes(base(**{" ~": " ~"})), "s2.3: U+0020 and U+007E in a key pass s2.5; the member is then beyond the list", fault("E_PROPOSAL_CLOSED"))
    D("canon_key_empty", b.replace(b'"chain"', b'""'), "s2.3: an empty key is E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_key_del", b.replace(b'"chain"', b'"chai\x7f"'), "s2.3: U+007F in a key is E_KEY_CHARSET", fault("E_KEY_CHARSET"))
    D("canon_value_del", b.replace(b'"procurement"', b'"procuremen\x7f"'), "s2.3: U+007F in a skeleton value is E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("canon_value_escaped_lf", b.replace(b'"procurement"', b'"procurement\\n"'), "s2.3: an escaped control decodes to a scalar value outside the charset, E_VALUE_CHARSET", fault("E_VALUE_CHARSET"))
    D("canon_escape_upper_hex", cbytes(base(note_md="\u001f")).replace(b"\\u001f", b"\\u001F"), "s2.4: the canonical escape carries lowercase hexadecimal digits", fault("E_NOT_CANONICAL"))
    D("value_charset_md_mid_key", cbytes(base(a_mdb="\u00e9")), "s2.3: _md in the middle of a key opens no prose subtree", fault("E_VALUE_CHARSET"))
    D("value_charset_note_without_suffix", cbytes(base(note="\u00e9")), "s2.3: without the suffix the value is a skeleton string, E_VALUE_CHARSET before any table", fault("E_VALUE_CHARSET"))
    # ---- root
    global P_ROOT
    P_ROOT = D("root_array", b"[]", "s3.3: E_PROPOSAL", fault("E_PROPOSAL"))
    D("root_int", b"7", "s3.3: E_PROPOSAL, an int", fault("E_PROPOSAL"))
    # ---- required, closed
    p = base(); del p["note_md"]
    D("missing_note", cbytes(p), "s3.3: E_PROPOSAL_MISSING", fault("E_PROPOSAL_MISSING"))
    p = base(); del p["calls"]
    D("missing_calls", cbytes(p), "s3.3: E_PROPOSAL_MISSING, calls absent", fault("E_PROPOSAL_MISSING"))
    p = base(); del p["tags"]; p["x"] = 1
    D("missing_and_extra", cbytes(p), "s3.3 order: missing before closed", fault("E_PROPOSAL_MISSING"))
    D("closed", cbytes(base(x=1)), "s3.3: E_PROPOSAL_CLOSED", fault("E_PROPOSAL_CLOSED"))
    D("closed_md_bare", cbytes(base(_md="\u00e9")), "s2.3: a key that is exactly _md opens a prose subtree (its non-ASCII value passes s2.5) and is then beyond the list", fault("E_PROPOSAL_CLOSED"))
    D("closed_note_without_suffix", cbytes(base(note="x")), "s3.3: note without the suffix is beyond the list", fault("E_PROPOSAL_CLOSED"))
    D("closed_before_v", cbytes(base(x=1, v="x")), "s3.3 order: closed before v", fault("E_PROPOSAL_CLOSED"))
    D("empty_object", b"{}", "s3.3: every required member absent", fault("E_PROPOSAL_MISSING"))
    # ---- v, chain, window
    D("v_2", cbytes(base(v="chelek.proposal/2")), "s3.3: E_PROPOSAL_V", fault("E_PROPOSAL_V"))
    D("v_null", cbytes(base(v=None)), "s3.3: E_PROPOSAL_V, null", fault("E_PROPOSAL_V"))
    D("order_v_before_chain", cbytes(base(v="x", chain="1")), "s3.3 order: v before chain", fault("E_PROPOSAL_V"))
    D("chain_string", cbytes(base(chain="1")), "s3.3: E_PROPOSAL_CHAIN", fault("E_PROPOSAL_CHAIN"))
    D("chain_bool", cbytes(base(chain=False)), "s3.3: E_PROPOSAL_CHAIN, a bool", fault("E_PROPOSAL_CHAIN"))
    D("order_chain_before_window", cbytes(base(chain="1", window=0)), "s3.3 order: chain before window", fault("E_PROPOSAL_CHAIN"))
    D("window_zero", cbytes(base(window=0)), "s3.3: E_PROPOSAL_WINDOW at 0", fault("E_PROPOSAL_WINDOW"))
    D("window_null", cbytes(base(window=None)), "s3.3: E_PROPOSAL_WINDOW, null is present", fault("E_PROPOSAL_WINDOW"))
    D("window_string", cbytes(base(window="3600")), "s3.3: E_PROPOSAL_WINDOW, a string", fault("E_PROPOSAL_WINDOW"))
    D("order_window_before_calls", cbytes(base(window=0, calls={})), "s3.3 order: window before calls", fault("E_PROPOSAL_WINDOW"))
    D("order_window_before_call_element", cbytes(base(window=0, calls=["x"])), "s3.3 order: window, the test before calls, before any call element; a non-empty array passes the calls form", fault("E_PROPOSAL_WINDOW"))
    D("order_call_element_before_document_element", cbytes(base(calls=["x"], documents=["x"])), "s3.3 order: every call element before any document element, the documents form passed by a non-empty array", fault("E_CALL", 0))
    D("order_calls_before_documents", cbytes(base(calls={}, documents={})), "s3.3 order: the calls form before the documents form, across the exclusive call-element block", fault("E_PROPOSAL_CALLS"))
    D("order_documents_before_token", cbytes(base(documents={}, token=ZERO20, share="1")), "s3.3 order: the documents form before token, across the exclusive document-element block", fault("E_PROPOSAL_DOCUMENTS"))
    D("order_document_element_before_token", cbytes(base(documents=["x"], token=ZERO20, share="1")), "s3.3 order: a document element before token; an element block deferred past token is caught", fault("E_DOCUMENT", 0))
    D("order_call_element_before_dup_document", cbytes(base(calls=["x"], documents=[{"sha256": H32(), "kind": "abi", "name": "a"}] * 2)), "s3.3 order: a call element before the document repeat, every document well formed", fault("E_CALL", 0))
    # ---- calls
    D("calls_object", cbytes(base(calls={})), "s3.3: E_PROPOSAL_CALLS", fault("E_PROPOSAL_CALLS"))
    D("calls_string", cbytes(base(calls="0x")), "s3.3: E_PROPOSAL_CALLS, a string", fault("E_PROPOSAL_CALLS"))
    D("order_calls_before_element", cbytes(base(calls={"to": ZERO20})), "s3.3 order: the array form before any element", fault("E_PROPOSAL_CALLS"))
    D("call_string", cbytes(base(calls=["0x"])), "s3.4: E_CALL at 0", fault("E_CALL", 0))
    D("call_missing", cbytes(base(calls=[{"to": addr("x"), "data": "0x"}])), "s3.4: E_CALL_MISSING at 0", fault("E_CALL_MISSING", 0))
    D("call_missing_and_closed", cbytes(base(calls=[{"to": addr("x"), "data": "0x", "gas": 1}])), "s3.4 order: missing before closed", fault("E_CALL_MISSING", 0))
    D("call_closed", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": "0x", "note_md": "\u00e9"}])), "s3.4: E_CALL_CLOSED at 0, a prose member (its non-ASCII value admitted by s2.3) beyond the list", fault("E_CALL_CLOSED", 0))
    D("call_order_closed_before_to", cbytes(base(calls=[{"to": ZERO20, "value": "0", "data": "0x", "gas": 1}])), "s3.4 order: closed before to", fault("E_CALL_CLOSED", 0))
    D("call_to_zero", cbytes(base(calls=[{"to": ZERO20, "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, zero", fault("E_CALL_TO", 0))
    D("call_to_short", cbytes(base(calls=[{"to": "0x12", "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, short", fault("E_CALL_TO", 0))
    D("call_to_upper", cbytes(base(calls=[{"to": LETTERED.upper().replace("0X", "0x"), "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, uppercase", fault("E_CALL_TO", 0))
    D("call_to_long", cbytes(base(calls=[{"to": addr("x") + "00", "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, forty-two digits", fault("E_CALL_TO", 0))
    D("call_to_odd_short", cbytes(base(calls=[{"to": addr("x")[:-1], "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, thirty-nine digits; a reader that drops a trailing nibble is caught", fault("E_CALL_TO", 0))
    D("call_to_odd_long", cbytes(base(calls=[{"to": addr("x") + "0", "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, forty-one digits", fault("E_CALL_TO", 0))
    D("call_to_prefix_upper", cbytes(base(calls=[{"to": "0X" + addr("x")[2:], "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, an uppercase prefix", fault("E_CALL_TO", 0))
    D("call_to_no_prefix", cbytes(base(calls=[{"to": addr("x")[2:] + "00", "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, no prefix at the right length", fault("E_CALL_TO", 0))
    D("call_data_prefix_upper", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": "0Xab"}])), "s3.4: E_CALL_DATA, an uppercase prefix", fault("E_CALL_DATA", 0))
    D("call_order_to_before_value", cbytes(base(calls=[{"to": ZERO20, "value": "00", "data": "0x"}])), "s3.4 order: to before value", fault("E_CALL_TO", 0))
    D("call_value_leading_zero", cbytes(base(calls=[{"to": addr("x"), "value": "00", "data": "0x"}])), "s3.4: E_CALL_VALUE, a leading zero", fault("E_CALL_VALUE", 0))
    D("call_value_int", cbytes(base(calls=[{"to": addr("x"), "value": 0, "data": "0x"}])), "s3.4: E_CALL_VALUE, a number", fault("E_CALL_VALUE", 0))
    D("call_value_over", cbytes(base(calls=[{"to": addr("x"), "value": str(MAX_U256 + 1), "data": "0x"}])), "s3.4: E_CALL_VALUE at 2^256", fault("E_CALL_VALUE", 0))
    D("call_to_null", cbytes(base(calls=[{"to": None, "value": "0", "data": "0x"}])), "s3.4: E_CALL_TO, null is a member present and fails the form; never E_CALL_MISSING", fault("E_CALL_TO", 0))
    D("call_data_null", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": None}])), "s3.4: E_CALL_DATA, null", fault("E_CALL_DATA", 0))
    D("call_value_hex", cbytes(base(calls=[{"to": addr("x"), "value": "0x1", "data": "0x"}])), "s3.4: E_CALL_VALUE, hex", fault("E_CALL_VALUE", 0))
    D("call_order_value_before_data", cbytes(base(calls=[{"to": addr("x"), "value": "-1", "data": "zz"}])), "s3.4 order: value before data", fault("E_CALL_VALUE", 0))
    D("call_data_odd", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": "0x0"}])), "s3.4: E_CALL_DATA, an odd digit count", fault("E_CALL_DATA", 0))
    D("call_data_upper", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": "0xAB"}])), "s3.4: E_CALL_DATA, uppercase", fault("E_CALL_DATA", 0))
    D("call_data_no_prefix", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": "ab"}])), "s3.4: E_CALL_DATA, no prefix", fault("E_CALL_DATA", 0))
    D("call_data_empty_string", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": ""}])), "s3.4: E_CALL_DATA, the empty string is no hexbytes", fault("E_CALL_DATA", 0))
    D("call_data_int", cbytes(base(calls=[{"to": addr("x"), "value": "0", "data": 0}])), "s3.4: E_CALL_DATA, a number", fault("E_CALL_DATA", 0))
    D("call_second_faulting", cbytes(base(calls=[pay_call(), {"to": addr("x"), "value": "0", "data": "0xa"}])), "s3.3: the second element's fault with index 1", fault("E_CALL_DATA", 1))
    D("call_first_of_two", cbytes(base(calls=[{"to": ZERO20, "value": "0", "data": "0x"}, "x"])), "s3.3: the first faulting element", fault("E_CALL_TO", 0))
    D("order_call_element_before_documents", cbytes(base(calls=["x"], documents={})), "s3.3 order: the last call before documents", fault("E_CALL", 0))
    # ---- documents
    D("documents_object", cbytes(base(documents={})), "s3.3: E_PROPOSAL_DOCUMENTS", fault("E_PROPOSAL_DOCUMENTS"))
    D("documents_null", cbytes(base(documents=None)), "s3.3: E_PROPOSAL_DOCUMENTS, null", fault("E_PROPOSAL_DOCUMENTS"))
    D("order_documents_before_element", cbytes(base(documents={"sha256": ZERO32})), "s3.3 order: the array form before any element", fault("E_PROPOSAL_DOCUMENTS"))
    D("document_string", cbytes(base(documents=["x"])), "s3.4: E_DOCUMENT at 0", fault("E_DOCUMENT", 0))
    D("document_missing", cbytes(base(documents=[{"sha256": H32(), "kind": "abi"}])), "s3.4: E_DOCUMENT_MISSING", fault("E_DOCUMENT_MISSING", 0))
    D("document_missing_and_closed", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "uri": "x"}])), "s3.4 order: missing before closed", fault("E_DOCUMENT_MISSING", 0))
    D("document_closed", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "name": "a", "uri": "x"}])), "s3.4: E_DOCUMENT_CLOSED", fault("E_DOCUMENT_CLOSED", 0))
    D("document_order_closed_before_sha", cbytes(base(documents=[{"sha256": ZERO32, "kind": "abi", "name": "a", "uri": "x"}])), "s3.4 order: closed before sha256", fault("E_DOCUMENT_CLOSED", 0))
    D("document_sha_zero", cbytes(base(documents=[{"sha256": ZERO32, "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, zero", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_short", cbytes(base(documents=[{"sha256": H32()[:-2], "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, short", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_upper", cbytes(base(documents=[{"sha256": "0x" + "AB" * 32, "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, uppercase", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_no_prefix", cbytes(base(documents=[{"sha256": H32()[2:] + "00", "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, no prefix", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_prefix_upper", cbytes(base(documents=[{"sha256": "0X" + H32()[2:], "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, an uppercase prefix", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_long", cbytes(base(documents=[{"sha256": H32() + "00", "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, sixty-six digits", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_odd_short", cbytes(base(documents=[{"sha256": H32()[:-1], "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, sixty-three digits", fault("E_DOCUMENT_SHA256", 0))
    D("document_sha_odd_long", cbytes(base(documents=[{"sha256": H32() + "0", "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, sixty-five digits", fault("E_DOCUMENT_SHA256", 0))
    D("document_order_sha_before_kind", cbytes(base(documents=[{"sha256": ZERO32, "kind": "", "name": "a"}])), "s3.4 order: sha256 before kind", fault("E_DOCUMENT_SHA256", 0))
    D("document_kind_empty", cbytes(base(documents=[{"sha256": H32(), "kind": "", "name": "a"}])), "s3.4: E_DOCUMENT_KIND, empty", fault("E_DOCUMENT_KIND", 0))
    D("document_sha_null", cbytes(base(documents=[{"sha256": None, "kind": "abi", "name": "a"}])), "s3.4: E_DOCUMENT_SHA256, null is a member present", fault("E_DOCUMENT_SHA256", 0))
    D("document_kind_space", cbytes(base(documents=[{"sha256": H32(), "kind": "a b", "name": "a"}])), "s3.4: E_DOCUMENT_KIND, a token carries no space", fault("E_DOCUMENT_KIND", 0))
    D("document_kind_int", cbytes(base(documents=[{"sha256": H32(), "kind": 1, "name": "a"}])), "s3.4: E_DOCUMENT_KIND, a number", fault("E_DOCUMENT_KIND", 0))
    D("document_order_kind_before_name", cbytes(base(documents=[{"sha256": H32(), "kind": "", "name": ""}])), "s3.4 order: kind before name", fault("E_DOCUMENT_KIND", 0))
    D("document_name_empty", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "name": ""}])), "s3.4: E_DOCUMENT_NAME, empty", fault("E_DOCUMENT_NAME", 0))
    D("document_name_int", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "name": 1}])), "s3.4: E_DOCUMENT_NAME, a number", fault("E_DOCUMENT_NAME", 0))
    D("document_second_faulting", cbytes(base(documents=[{"sha256": H32(), "kind": "abi", "name": "a"}, {"sha256": H32(), "kind": "abi", "name": ""}])), "s3.3: the second element with index 1", fault("E_DOCUMENT_NAME", 1))
    D("document_first_of_two", cbytes(base(documents=[{"sha256": ZERO32, "kind": "abi", "name": "a"}, 1])), "s3.3: the first faulting element", fault("E_DOCUMENT_SHA256", 0))
    h = H32()
    D("document_dup", cbytes(base(documents=[{"sha256": h, "kind": "abi", "name": "a"}, {"sha256": h, "kind": "eravon.terms/1", "name": "b"}])), "s3.3: E_PROPOSAL_DUP_DOCUMENT at 1, the same digest under another kind", fault("E_PROPOSAL_DUP_DOCUMENT", 1))
    h2 = H32()
    D("document_dup_first_of_two", cbytes(base(documents=[{"sha256": h, "kind": "abi", "name": "a"}, {"sha256": h2, "kind": "abi", "name": "b"}, {"sha256": h, "kind": "abi", "name": "c"}, {"sha256": h2, "kind": "abi", "name": "d"}])), "s3.3: the first repeat's index", fault("E_PROPOSAL_DUP_DOCUMENT", 2))
    D("order_document_element_before_dup", cbytes(base(documents=[{"sha256": h, "kind": "abi", "name": "a"}, {"sha256": h, "kind": "abi", "name": "b"}, "x"])), "s3.3 order: every element's table before the repeat test", fault("E_DOCUMENT", 2))
    D("order_dup_before_token", cbytes(base(documents=[{"sha256": h, "kind": "abi", "name": "a"}, {"sha256": h, "kind": "abi", "name": "b"}], token=ZERO20, share="1")), "s3.3 order: the repeat before token", fault("E_PROPOSAL_DUP_DOCUMENT", 1))
    # ---- token, share, contribution
    D("token_zero", cbytes(contribution(token=ZERO20)), "s3.3: E_PROPOSAL_TOKEN, zero", fault("E_PROPOSAL_TOKEN"))
    D("token_short", cbytes(contribution(token="0x12")), "s3.3: E_PROPOSAL_TOKEN, short", fault("E_PROPOSAL_TOKEN"))
    D("token_long", cbytes(contribution(token=addr("token") + "00")), "s3.3: E_PROPOSAL_TOKEN, forty-two digits", fault("E_PROPOSAL_TOKEN"))
    D("token_odd_short", cbytes(contribution(token=addr("token")[:-1])), "s3.3: E_PROPOSAL_TOKEN, thirty-nine digits", fault("E_PROPOSAL_TOKEN"))
    D("token_odd_long", cbytes(contribution(token=addr("token") + "0")), "s3.3: E_PROPOSAL_TOKEN, forty-one digits", fault("E_PROPOSAL_TOKEN"))
    D("token_upper", cbytes(contribution(token=LETTERED.upper().replace("0X", "0x"))), "s3.3: E_PROPOSAL_TOKEN, uppercase digits", fault("E_PROPOSAL_TOKEN"))
    D("token_prefix_upper", cbytes(contribution(token="0X" + addr("token")[2:])), "s3.3: E_PROPOSAL_TOKEN, an uppercase prefix", fault("E_PROPOSAL_TOKEN"))
    D("token_no_prefix", cbytes(contribution(token=addr("token")[2:] + "00")), "s3.3: E_PROPOSAL_TOKEN, no prefix at the right length", fault("E_PROPOSAL_TOKEN"))
    D("token_null", cbytes(contribution(token=None)), "s3.3: E_PROPOSAL_TOKEN, null is present", fault("E_PROPOSAL_TOKEN"))
    D("order_token_before_share", cbytes(contribution(token=ZERO20, share="01")), "s3.3 order: token before share", fault("E_PROPOSAL_TOKEN"))
    D("share_leading_zero", cbytes(contribution(share="01")), "s3.3: E_PROPOSAL_SHARE", fault("E_PROPOSAL_SHARE"))
    D("share_int", cbytes(contribution(share=5)), "s3.3: E_PROPOSAL_SHARE, a number", fault("E_PROPOSAL_SHARE"))
    D("share_over", cbytes(contribution(share=str(MAX_U256 + 1))), "s3.3: E_PROPOSAL_SHARE at 2^256", fault("E_PROPOSAL_SHARE"))
    p = contribution(share="x"); del p["token"]
    D("order_share_before_contribution", cbytes(p), "s3.3 order: share's form before the pairing", fault("E_PROPOSAL_SHARE"))
    p = contribution(); del p["share"]
    D("contribution_token_alone", cbytes(p), "s3.3: E_PROPOSAL_CONTRIBUTION, token without share", fault("E_PROPOSAL_CONTRIBUTION"))
    p = contribution(); del p["token"]
    D("contribution_share_alone", cbytes(p), "s3.3: E_PROPOSAL_CONTRIBUTION, share without token", fault("E_PROPOSAL_CONTRIBUTION"))
    p = contribution(issue=[]); del p["share"]
    D("order_contribution_before_issue", cbytes(p), "s3.3 order: the pairing before issue", fault("E_PROPOSAL_CONTRIBUTION"))
    # ---- issue
    D("issue_empty", cbytes(contribution(issue=[])), "s3.3: E_PROPOSAL_ISSUE, empty", fault("E_PROPOSAL_ISSUE"))
    D("issue_object", cbytes(contribution(issue={})), "s3.3: E_PROPOSAL_ISSUE, an object", fault("E_PROPOSAL_ISSUE"))
    D("issue_null", cbytes(contribution(issue=None)), "s3.3: E_PROPOSAL_ISSUE, null is present", fault("E_PROPOSAL_ISSUE"))
    D("order_issue_before_issue_token", cbytes(base(issue=[])), "s3.3 order: the array form before the token rule", fault("E_PROPOSAL_ISSUE"))
    D("issue_without_token", cbytes(base(issue=[issue_el()])), "s3.3: E_PROPOSAL_ISSUE_TOKEN", fault("E_PROPOSAL_ISSUE_TOKEN"))
    D("order_issue_token_before_element", cbytes(base(issue=["x"])), "s3.3 order: the token rule before any element", fault("E_PROPOSAL_ISSUE_TOKEN"))
    D("order_issue_token_before_dup_issue", cbytes(base(issue=[issue_el("a"), issue_el("a")])), "s3.3 order: the issue's token rule before the repeat, every issue well formed", fault("E_PROPOSAL_ISSUE_TOKEN"))
    q = contribution(share="0", issue=[issue_el()]); del q["token"]
    D("order_contribution_before_issue_token", cbytes(q), "s3.3 order: the pairing before the issue's token rule, the issue well formed", fault("E_PROPOSAL_CONTRIBUTION"))
    D("issue_element_string", cbytes(contribution(issue=["x"])), "s3.4: E_ISSUE at 0", fault("E_ISSUE", 0))
    D("issue_missing", cbytes(contribution(issue=[{"holder": addr("i"), "payer": addr("p"), "seats": 1}])), "s3.4: E_ISSUE_MISSING", fault("E_ISSUE_MISSING", 0))
    D("issue_missing_and_closed", cbytes(contribution(issue=[{"holder": addr("i"), "payer": addr("p"), "seats": 1, "x": 1}])), "s3.4 order: missing before closed", fault("E_ISSUE_MISSING", 0))
    D("issue_closed", cbytes(contribution(issue=[dict(issue_el(), x=1)])), "s3.4: E_ISSUE_CLOSED", fault("E_ISSUE_CLOSED", 0))
    D("issue_order_closed_before_holder", cbytes(contribution(issue=[dict(issue_el(), holder=ZERO20, x=1)])), "s3.4 order: closed before holder", fault("E_ISSUE_CLOSED", 0))
    D("issue_holder_zero", cbytes(contribution(issue=[dict(issue_el(), holder=ZERO20)])), "s3.4: E_ISSUE_HOLDER", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_int", cbytes(contribution(issue=[dict(issue_el(), holder=1)])), "s3.4: E_ISSUE_HOLDER, a number", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_upper", cbytes(contribution(issue=[dict(issue_el(), holder=LETTERED.upper().replace("0X", "0x"))])), "s3.4: E_ISSUE_HOLDER, uppercase digits", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_short", cbytes(contribution(issue=[dict(issue_el(), holder=addr("inv")[:-2])])), "s3.4: E_ISSUE_HOLDER, thirty-eight digits", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_prefix_upper", cbytes(contribution(issue=[dict(issue_el(), holder="0X" + addr("inv")[2:])])), "s3.4: E_ISSUE_HOLDER, an uppercase prefix", fault("E_ISSUE_HOLDER", 0))
    D("issue_payer_no_prefix", cbytes(contribution(issue=[dict(issue_el(), payer=addr("inv-wallet")[2:] + "00")])), "s3.4: E_ISSUE_PAYER, no prefix at the right length", fault("E_ISSUE_PAYER", 0))
    D("issue_holder_long", cbytes(contribution(issue=[dict(issue_el(), holder=addr("inv") + "00")])), "s3.4: E_ISSUE_HOLDER, forty-two digits", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_odd_short", cbytes(contribution(issue=[dict(issue_el(), holder=addr("inv")[:-1])])), "s3.4: E_ISSUE_HOLDER, thirty-nine digits", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_odd_long", cbytes(contribution(issue=[dict(issue_el(), holder=addr("inv") + "0")])), "s3.4: E_ISSUE_HOLDER, forty-one digits", fault("E_ISSUE_HOLDER", 0))
    D("issue_holder_no_prefix", cbytes(contribution(issue=[dict(issue_el(), holder=addr("inv")[2:] + "00")])), "s3.4: E_ISSUE_HOLDER, no prefix at the right length", fault("E_ISSUE_HOLDER", 0))
    D("issue_order_holder_before_payer", cbytes(contribution(issue=[dict(issue_el(), holder=ZERO20, payer=ZERO20)])), "s3.4 order: holder before payer", fault("E_ISSUE_HOLDER", 0))
    D("issue_payer_zero", cbytes(contribution(issue=[dict(issue_el(), payer=ZERO20)])), "s3.4: E_ISSUE_PAYER", fault("E_ISSUE_PAYER", 0))
    D("issue_holder_null", cbytes(contribution(issue=[dict(issue_el(), holder=None)])), "s3.4: E_ISSUE_HOLDER, null is a member present; never E_ISSUE_MISSING", fault("E_ISSUE_HOLDER", 0))
    D("issue_payer_short", cbytes(contribution(issue=[dict(issue_el(), payer="0x00")])), "s3.4: E_ISSUE_PAYER, short", fault("E_ISSUE_PAYER", 0))
    D("issue_payer_upper", cbytes(contribution(issue=[dict(issue_el(), payer=LETTERED.upper().replace("0X", "0x"))])), "s3.4: E_ISSUE_PAYER, uppercase digits", fault("E_ISSUE_PAYER", 0))
    D("issue_payer_prefix_upper", cbytes(contribution(issue=[dict(issue_el(), payer="0X" + addr("inv-wallet")[2:])])), "s3.4: E_ISSUE_PAYER, an uppercase prefix", fault("E_ISSUE_PAYER", 0))
    D("issue_payer_long", cbytes(contribution(issue=[dict(issue_el(), payer=addr("inv-wallet") + "00")])), "s3.4: E_ISSUE_PAYER, forty-two digits", fault("E_ISSUE_PAYER", 0))
    D("issue_payer_odd_short", cbytes(contribution(issue=[dict(issue_el(), payer=addr("inv-wallet")[:-1])])), "s3.4: E_ISSUE_PAYER, thirty-nine digits", fault("E_ISSUE_PAYER", 0))
    D("issue_payer_odd_long", cbytes(contribution(issue=[dict(issue_el(), payer=addr("inv-wallet") + "0")])), "s3.4: E_ISSUE_PAYER, forty-one digits", fault("E_ISSUE_PAYER", 0))
    D("issue_order_payer_before_seats", cbytes(contribution(issue=[dict(issue_el(), payer=ZERO20, seats=0)])), "s3.4 order: payer before seats", fault("E_ISSUE_PAYER", 0))
    D("issue_seats_zero", cbytes(contribution(issue=[dict(issue_el(), seats=0)])), "s3.4: E_ISSUE_SEATS at 0", fault("E_ISSUE_SEATS", 0))
    D("issue_seats_string", cbytes(contribution(issue=[dict(issue_el(), seats="1")])), "s3.4: E_ISSUE_SEATS, a string", fault("E_ISSUE_SEATS", 0))
    D("issue_order_seats_before_amount", cbytes(contribution(issue=[dict(issue_el(), seats=0, amount="x")])), "s3.4 order: seats before amount", fault("E_ISSUE_SEATS", 0))
    D("issue_amount_leading_zero", cbytes(contribution(issue=[dict(issue_el(), amount="007")])), "s3.4: E_ISSUE_AMOUNT", fault("E_ISSUE_AMOUNT", 0))
    D("issue_amount_int", cbytes(contribution(issue=[dict(issue_el(), amount=7)])), "s3.4: E_ISSUE_AMOUNT, a number", fault("E_ISSUE_AMOUNT", 0))
    D("issue_amount_over", cbytes(contribution(issue=[dict(issue_el(), amount=str(MAX_U256 + 1))])), "s3.4: E_ISSUE_AMOUNT at 2^256", fault("E_ISSUE_AMOUNT", 0))
    D("issue_second_faulting", cbytes(contribution(issue=[issue_el("a"), dict(issue_el("b"), amount="")])), "s3.3: the second element with index 1", fault("E_ISSUE_AMOUNT", 1))
    D("issue_first_of_two", cbytes(contribution(issue=[dict(issue_el("a"), seats=0), 1])), "s3.3: the first faulting element", fault("E_ISSUE_SEATS", 0))
    D("issue_dup", cbytes(contribution(issue=[issue_el("a"), dict(issue_el("a"), payer=addr("other"))])), "s3.3: E_PROPOSAL_DUP_ISSUE at 1, the same holder under another payer", fault("E_PROPOSAL_DUP_ISSUE", 1))
    D("issue_dup_first_of_two", cbytes(contribution(issue=[issue_el("a"), issue_el("b"), issue_el("a"), issue_el("b")])), "s3.3: the first repeat's index", fault("E_PROPOSAL_DUP_ISSUE", 2))
    D("order_issue_element_before_dup", cbytes(contribution(issue=[issue_el("a"), issue_el("a"), "x"])), "s3.3 order: every element's table before the repeat test", fault("E_ISSUE", 2))
    D("dup_issue_share_zero", cbytes(contribution(share="0", issue=[issue_el("a"), issue_el("a")])), "s3.3: a repeated issue beside a zero share; the repeat is named, and a zero share beside an issue fails nothing, so no document fails both", fault("E_PROPOSAL_DUP_ISSUE", 1))
    OK("issue_same_payer_two_holders", contribution(issue=[issue_el("a"), dict(issue_el("b"), payer=addr("a-wallet"))]), "s3.3: the same payer under two holders is no repeat")
    # ---- share zero, empty
    D("share_zero_no_issue", cbytes(contribution(share="0")), "s3.3: E_PROPOSAL_SHARE_ZERO", fault("E_PROPOSAL_SHARE_ZERO"))
    D("share_zero_with_calls", cbytes(contribution(share="0", calls=[pay_call()])), "s3.3: E_PROPOSAL_SHARE_ZERO whatever the calls", fault("E_PROPOSAL_SHARE_ZERO"))
    q = contribution(share="0"); del q["token"]
    D("order_contribution_before_share_zero", cbytes(q), "s3.3 order: the pairing before the zero-share rule; a zero share without a token fails the pairing, whatever an issue would say", fault("E_PROPOSAL_CONTRIBUTION"))
    D("empty", cbytes(base(calls=[])), "s3.3: E_PROPOSAL_EMPTY, no calls and no token", fault("E_PROPOSAL_EMPTY"))
    D("order_issue_token_before_empty", cbytes(base(calls=[], issue=[issue_el()])), "s3.3 order: the issue's token rule before the empty rule, across the exclusive pairs between them", fault("E_PROPOSAL_ISSUE_TOKEN"))
    D("order_issue_before_empty", cbytes(base(calls=[], issue=[])), "s3.3 order: the issue form before the empty rule", fault("E_PROPOSAL_ISSUE"))
    D("order_empty_before_tag_element", cbytes(base(calls=[], tags=[""])), "s3.3 order: the empty rule, the last test before tags, before any tag element; a non-empty array passes the tags form", fault("E_PROPOSAL_EMPTY"))
    D("order_empty_before_tags", cbytes(base(calls=[], tags={})), "s3.3 order: the empty rule before tags", fault("E_PROPOSAL_EMPTY"))
    D("order_dup_issue_before_tags", cbytes(contribution(issue=[issue_el("a"), issue_el("a")], tags={})), "s3.3 order: the issue repeat before tags", fault("E_PROPOSAL_DUP_ISSUE", 1))
    D("order_share_zero_before_tags", cbytes(contribution(share="0", tags={})), "s3.3 order: the share rule before tags", fault("E_PROPOSAL_SHARE_ZERO"))
    D("order_issue_token_before_tags", cbytes(base(issue=[issue_el()], tags={})), "s3.3 order: the issue's token rule before tags", fault("E_PROPOSAL_ISSUE_TOKEN"))
    D("order_issue_before_tags", cbytes(base(issue=[], tags={})), "s3.3 order: the issue form before tags", fault("E_PROPOSAL_ISSUE"))
    # ---- tags, note
    D("tags_object", cbytes(base(tags={})), "s3.3: E_PROPOSAL_TAGS", fault("E_PROPOSAL_TAGS"))
    D("tags_string", cbytes(base(tags="a")), "s3.3: E_PROPOSAL_TAGS, a string", fault("E_PROPOSAL_TAGS"))
    D("order_tags_before_tag", cbytes(base(tags={"0": ""})), "s3.3 order: the array form before any element", fault("E_PROPOSAL_TAGS"))
    D("order_tags_before_note", cbytes(base(tags={}, note_md=1)), "s3.3 order: the tags form before note_md, across the exclusive tag-element block", fault("E_PROPOSAL_TAGS"))
    D("order_issue_element_before_tags", cbytes(contribution(issue=[dict(issue_el(), holder=ZERO20)], tags={})), "s3.3 order: an issue element before tags; an element block deferred past tags on the strength of a guarded repeat test is caught", fault("E_ISSUE_HOLDER", 0))
    # dec256 edges per member (tooling: one table, applied to every dec256 member)
    for spelling, name in (("+5", "plus"), ("-0", "minus_zero"), (" 5", "space"), ("", "empty")):
        D("call_value_" + name, cbytes(base(calls=[{"to": addr("x"), "value": spelling, "data": "0x"}])), "s1 dec256: %r is no spelling; a numeric parser that admits it is caught" % spelling, fault("E_CALL_VALUE", 0))
        D("share_" + name, cbytes(contribution(share=spelling)), "s1 dec256: %r is no spelling" % spelling, fault("E_PROPOSAL_SHARE"))
        D("issue_amount_" + name, cbytes(contribution(issue=[dict(issue_el(), amount=spelling)])), "s1 dec256: %r is no spelling" % spelling, fault("E_ISSUE_AMOUNT", 0))
    D("tag_empty", cbytes(base(tags=["a", ""])), "s3.3: E_TAG at 1, empty", fault("E_TAG", 1))
    D("tag_int", cbytes(base(tags=[1])), "s3.3: E_TAG at 0, a number", fault("E_TAG", 0))
    D("tag_null", cbytes(base(tags=[None])), "s3.3: E_TAG at 0, null", fault("E_TAG", 0))
    D("tag_first_of_two", cbytes(base(tags=["", 1])), "s3.3: the first faulting tag", fault("E_TAG", 0))
    D("order_tag_before_note", cbytes(base(tags=[""], note_md=1)), "s3.3 order: tags before note", fault("E_TAG", 0))
    D("note_int", cbytes(base(note_md=1)), "s3.3: E_PROPOSAL_NOTE", fault("E_PROPOSAL_NOTE"))
    D("note_null", cbytes(base(note_md=None)), "s3.3: E_PROPOSAL_NOTE, null", fault("E_PROPOSAL_NOTE"))
    D("note_array", cbytes(base(note_md=["\u00e9"])), "s3.3: E_PROPOSAL_NOTE, an array is no string though its subtree is prose and its non-ASCII value passed s2.5", fault("E_PROPOSAL_NOTE"))


# ==========================================================================
# the member tables, row by row (s1 Member tables, s3.2, s3.4)
# ==========================================================================

ROWS = {"absent": [], "null": [], "bool": [], "hex": [], "dec": [], "declen": [], "repeat": []}


def T(family, slug, p, note, token, index=None):
    D(slug, cbytes(p), note, fault(token, index))
    ROWS[family].append((slug, token + ("@%d" % index if index is not None else "")))


def gen_tables():
    """One case a row of every member table for each way a row is failed whatever the member:
    a required member absent alone, a member present as null, a boolean in an int row, the
    digit alphabet of a hex form and of dec256; and the shape a repeat test must tell apart."""
    call = {"to": addr("x"), "value": "0", "data": "0x00"}
    doc = {"sha256": H32(), "kind": "abi", "name": "a.json"}
    iss = issue_el("inv")
    # ---- a required member absent alone
    for key in ("v", "chain", "calls", "documents", "tags", "note_md"):
        p = base()
        del p[key]
        T("absent", "row_absent_" + key, p, "s3.3: `%s` absent alone, every other member well formed: E_PROPOSAL_MISSING" % key, "E_PROPOSAL_MISSING")
    for key in ("to", "value", "data"):
        el = dict(call)
        del el[key]
        T("absent", "row_absent_call_" + key, base(calls=[el]), "s3.4: a call's `%s` absent alone: E_CALL_MISSING; an absent `data` is no empty calldata" % key, "E_CALL_MISSING", 0)
    for key in ("sha256", "kind", "name"):
        el = dict(doc)
        del el[key]
        T("absent", "row_absent_document_" + key, base(documents=[el]), "s3.4: a document's `%s` absent alone: E_DOCUMENT_MISSING" % key, "E_DOCUMENT_MISSING", 0)
    for key in ("holder", "payer", "seats", "amount"):
        el = dict(iss)
        del el[key]
        T("absent", "row_absent_issue_" + key, contribution(issue=[el]), "s3.4: an issue's `%s` absent alone: E_ISSUE_MISSING" % key, "E_ISSUE_MISSING", 0)
    # ---- a member present as null fails its own row
    for key, tok in (("v", "E_PROPOSAL_V"), ("chain", "E_PROPOSAL_CHAIN"), ("window", "E_PROPOSAL_WINDOW"), ("calls", "E_PROPOSAL_CALLS"),
                     ("documents", "E_PROPOSAL_DOCUMENTS"), ("tags", "E_PROPOSAL_TAGS"), ("note_md", "E_PROPOSAL_NOTE")):
        T("null", "row_null_" + key, base(**{key: None}), "s1: `%s` present as null is a member present and fails its own row" % key, tok)
    for key, tok in (("token", "E_PROPOSAL_TOKEN"), ("share", "E_PROPOSAL_SHARE"), ("issue", "E_PROPOSAL_ISSUE")):
        T("null", "row_null_" + key, contribution(**{key: None}), "s1: `%s` present as null beside the other members of a contribution: a member present, failing its own row and never read as absent" % key, tok)
    for key, tok in (("to", "E_CALL_TO"), ("value", "E_CALL_VALUE"), ("data", "E_CALL_DATA")):
        T("null", "row_null_call_" + key, base(calls=[dict(call, **{key: None})]), "s1: a call's `%s` present as null fails its own row" % key, tok, 0)
    for key, tok in (("sha256", "E_DOCUMENT_SHA256"), ("kind", "E_DOCUMENT_KIND"), ("name", "E_DOCUMENT_NAME")):
        T("null", "row_null_document_" + key, base(documents=[dict(doc, **{key: None})]), "s1: a document's `%s` present as null fails its own row" % key, tok, 0)
    for key, tok in (("holder", "E_ISSUE_HOLDER"), ("payer", "E_ISSUE_PAYER"), ("seats", "E_ISSUE_SEATS"), ("amount", "E_ISSUE_AMOUNT")):
        T("null", "row_null_issue_" + key, contribution(issue=[dict(iss, **{key: None})]), "s1: an issue's `%s` present as null fails its own row" % key, tok, 0)
    # ---- a boolean is no int, in every int row
    T("bool", "row_bool_chain", base(chain=True), "s1: true is no int in `chain`", "E_PROPOSAL_CHAIN")
    T("bool", "row_bool_window", base(window=True), "s1: true is no int in `window`", "E_PROPOSAL_WINDOW")
    T("bool", "row_bool_issue_seats", contribution(issue=[dict(iss, seats=True)]), "s1: true is no int in an issue's `seats`", "E_ISSUE_SEATS", 0)
    # ---- the digit alphabet of hex20, hex32 and hexbytes, at the right length under the right prefix
    for tag, bad, what in G.hex_misspellings(addr("x")):
        T("hex", "row_hex_call_to_" + tag, base(calls=[dict(call, to=bad)]), "s1: hex20, %s, in a call's `to`" % what, "E_CALL_TO", 0)
        T("hex", "row_hex_token_" + tag, contribution(token=bad), "s1: hex20, %s, in `token`" % what, "E_PROPOSAL_TOKEN")
        T("hex", "row_hex_issue_holder_" + tag, contribution(issue=[dict(iss, holder=bad)]), "s1: hex20, %s, in an issue's `holder`" % what, "E_ISSUE_HOLDER", 0)
        T("hex", "row_hex_issue_payer_" + tag, contribution(issue=[dict(iss, payer=bad)]), "s1: hex20, %s, in an issue's `payer`" % what, "E_ISSUE_PAYER", 0)
    for tag, bad, what in G.hex_misspellings(H32()):
        T("hex", "row_hex_document_sha256_" + tag, base(documents=[dict(doc, sha256=bad)]), "s1: hex32, %s, in a document's `sha256`" % what, "E_DOCUMENT_SHA256", 0)
    for tag, bad, what in G.hex_misspellings("0x" + "ab" * 8):
        T("hex", "row_hex_call_data_" + tag, base(calls=[dict(call, data=bad)]), "s1: hexbytes, %s, in a call's `data`" % what, "E_CALL_DATA", 0)
    # ---- dec256 beside its digits
    for tag, bad, what in G.DEC_MISSPELLINGS:
        T("dec", "row_dec_call_value_" + tag, base(calls=[dict(call, value=bad)]), "s1: dec256, %s, in a call's `value`" % what, "E_CALL_VALUE", 0)
        T("dec", "row_dec_share_" + tag, contribution(share=bad), "s1: dec256, %s, in `share`" % what, "E_PROPOSAL_SHARE")
        T("dec", "row_dec_issue_amount_" + tag, contribution(issue=[dict(iss, amount=bad)]), "s1: dec256, %s, in an issue's `amount`" % what, "E_ISSUE_AMOUNT", 0)
    # ---- dec256 beside its length: 78 digits hold 2^256 - 1, and a digit string of any length is answered
    for tag, bad, what in G.LONG_DIGITS:
        bad = bad or "1" + "0" * 78
        T("declen", "row_dec_call_value_" + tag, base(calls=[dict(call, value=bad)]), "s1: dec256, %s, in a call's `value`" % what, "E_CALL_VALUE", 0)
        T("declen", "row_dec_share_" + tag, contribution(share=bad), "s1: dec256, %s, in `share`" % what, "E_PROPOSAL_SHARE")
        T("declen", "row_dec_issue_amount_" + tag, contribution(issue=[dict(iss, amount=bad)]), "s1: dec256, %s, in an issue's `amount`" % what, "E_ISSUE_AMOUNT", 0)
    # ---- the first element an earlier one answers: a, b, b, a
    h, h2 = H32(), H32()
    T("repeat", "document_dup_abba", base(documents=[{"sha256": h, "kind": "abi", "name": "a"}, {"sha256": h2, "kind": "x", "name": "b"}, {"sha256": h2, "kind": "y", "name": "c"}, {"sha256": h, "kind": "z", "name": "d"}]),
      "s3.3: a, b, b, a: the first element whose `sha256` an earlier one carries is the third", "E_PROPOSAL_DUP_DOCUMENT", 2)
    T("repeat", "issue_dup_abba", contribution(issue=[issue_el("a"), issue_el("b"), dict(issue_el("b"), payer=addr("p3"), seats=2), dict(issue_el("a"), payer=addr("p4"), amount="7")]),
      "s3.3: a, b, b, a: the first element whose `holder` an earlier one carries is the third", "E_PROPOSAL_DUP_ISSUE", 2)
    # ---- what the law does not make unique is not unique
    OK("ok_tag_twice", base(tags=["acme", "acme"]), "s3.2: a tag written twice is two tags; no rule makes tags distinct")
    OK("ok_documents_one_name", base(documents=[{"sha256": H32(), "kind": "abi", "name": "a.json"}, {"sha256": H32(), "kind": "abi", "name": "a.json"}]), "s3.4: two documents under one name and one kind; the digest alone is the key")
    OK("ok_call_twice", base(calls=[pay_call(), pay_call()]), "s3.2: one call written twice is two calls, performed in order")
    OK("ok_issue_holder_is_payer", contribution(issue=[{"holder": addr("self-payer"), "payer": addr("self-payer"), "seats": 1, "amount": "5"}]), "s3.4: a holder that is its own payer")


# ==========================================================================
# the canonical family (gencommon): s2 where both laws say the same thing
# ==========================================================================

FAMILY = G.canon_family("E_PROPOSAL", "E_PROPOSAL_MISSING")


def gen_family():
    for slug, b, note, tok, _group, _side in FAMILY:
        D(slug, b, note, fault(tok))


# ==========================================================================
# seeded: the content a seed draws
# ==========================================================================

SEEDED = 28


def draw_data(R):
    k = R.randrange(7)
    if k == 0:
        return "0x"
    if k == 1:
        return hx(G.draw_bytes(R.randint(1, 3)))
    if k == 2:
        return hx(G.selector(R.choice(G.STRUCTURAL)) + G.draw_bytes(R.choice((0, 32, 64, R.randint(0, 200)))))
    if k == 3:
        s4 = G.selector(R.choice(G.STRUCTURAL))
        return hx(G.draw_bytes(R.randint(1, 5)) + s4 + G.draw_bytes(R.randint(0, 40)))
    if k == 4:
        return hx(G.selector(R.choice(("pay(address,address,uint256)", "transferSeatsFrom(address,address,uint256)", "consent(address,bytes32)", "bid(address,uint256,uint256,address)", "settle(uint256)"))) + G.draw_bytes(R.choice((32, 64, 96))))
    return hx(G.draw_bytes(R.randint(4, 300)))


def draw_dec(R):
    return str(R.choice((0, 1, R.randrange(1 << 16), R.randrange(1 << 64), R.randrange(1 << 128), R.randrange(1 << 256), MAX_U256)))


def gen_seeded():
    """Proposals whose calls, calldata, documents, token, share, issue, window, tags and note
    are all drawn from the seed; the digest and the four readings are gencommon's."""
    R = G.RNG
    for i in range(SEEDED):
        p = {"v": "chelek.proposal/1", "chain": R.choice((1, 11155111, R.randrange(MAX_INT + 1))),
             "calls": [{"to": G.H20nz(), "value": R.choice(("0", "0", draw_dec(R))), "data": draw_data(R)} for _ in range(R.choice((0, 1, 1, 2, 3, R.randint(0, 8))))],
             "documents": [{"sha256": H32(), "kind": R.choice(("abi", "eravon.terms/1", "x", "!~")), "name": "doc %d.json" % j} for j in range(R.choice((0, 0, 1, 2, 4)))],
             "tags": ["".join(chr(R.randint(0x20, 0x7e)) for _ in range(R.randint(1, 12))) for _ in range(R.choice((0, 1, 3)))],
             "note_md": "seed draw %d: %s\n" % (i, "".join(chr(R.choice((0x20, 0x41, 0x7e, 0xe9, 0x4e2d, 0x1f600, 0x9))) for _ in range(R.randint(0, 12))))}
        if R.randrange(3) == 0:
            p["window"] = R.choice((1, R.randint(1, 1 << 20), R.randint(1, MAX_INT)))
        kind = i % 4 if i < 12 else R.randrange(4)   # every shape at every seed, then drawn
        if kind == 1:
            p["token"], p["share"] = G.H20nz(), str(R.choice((1, R.randrange(1, 1 << 80), MAX_U256)))
        elif kind >= 2:
            p["token"] = G.H20nz()
            p["share"] = "0" if kind == 3 else str(R.choice((1, R.randrange(1, 1 << 80))))
            zero = R.choice(("all", "none", "some"))
            n = R.choice((1, 2, 3, R.randint(1, 12)))
            own = R.choice(("all", "none", "some"))   # which elements name their holder as payer
            p["issue"] = [{"holder": G.H20nz(), "payer": G.H20nz(), "seats": R.choice((1, R.randint(1, 1000), R.randint(1, MAX_INT))),
                           "amount": "0" if zero == "all" or (zero == "some" and R.randrange(2)) else str(R.choice((1, R.randrange(1, 1 << 100), MAX_U256)))} for _ in range(n)]
            for e in p["issue"]:
                if own == "all" or (own == "some" and R.randrange(2)):
                    e["payer"] = e["holder"]
        if not p["calls"] and "token" not in p:
            p["calls"] = [{"to": G.H20nz(), "value": "0", "data": draw_data(R)}]
        OK("seeded_%02d" % i, p, "seeded: a proposal drawn whole from the seed (%d calls, %d issue elements%s)" % (len(p["calls"]), len(p.get("issue", [])), ", a share of " + p["share"][:12] if "share" in p else ""))


def gen_misuse():
    p = P_OK
    C.argv_case([], "HARNESS: no command", None, slug="misuse_harness_no_command")
    C.argv_case(["unknown", p], "HARNESS: an unknown command", None, path=p, slug="misuse_harness_an_unknown_command")
    C.argv_case(["check", p, "--x"], "HARNESS: an argument beyond the list, whatever its spelling", None, path=p, slug="misuse_harness_beyond_the_list")
    with open(os.path.join(HERE, "-dash.json"), "wb") as f:
        f.write(open(os.path.join(HERE, p), "rb").read())
    C.argv_case(["check", "-dash.json"], "HARNESS: every token is taken literally; a path beginning with - is a path", C.manifest[0]["predicted"], path="-dash.json", slug="dash_path_is_a_path")
    C.case("check", [], "HARNESS: an argument short", None, path="(none)", slug="check_02")
    C.case("check", [p, p], "HARNESS: an argument beyond the list", None, path=p, slug="check_03")
    C.case("check", ["docs/absent.json"], "HARNESS: an unreadable path", None, path="docs/absent.json", slug="check_04")
    C.case("check", ["docs"], "HARNESS: a directory is a path the command cannot read", None, path="docs", slug="misuse_check_directory")


# ==========================================================================
# the machine fields of the manifest
# ==========================================================================

TOKENS = ("E_UTF8", "E_JSON", "E_NUMBER", "E_DEPTH", "E_DUP_KEY", "E_KEY_CHARSET", "E_VALUE_CHARSET", "E_NOT_CANONICAL",
          "E_PROPOSAL", "E_PROPOSAL_MISSING", "E_PROPOSAL_CLOSED", "E_PROPOSAL_V", "E_PROPOSAL_CHAIN", "E_PROPOSAL_WINDOW",
          "E_PROPOSAL_CALLS", "E_PROPOSAL_DOCUMENTS", "E_PROPOSAL_TOKEN", "E_PROPOSAL_SHARE", "E_PROPOSAL_CONTRIBUTION",
          "E_PROPOSAL_ISSUE", "E_PROPOSAL_ISSUE_TOKEN", "E_PROPOSAL_SHARE_ZERO", "E_PROPOSAL_EMPTY", "E_PROPOSAL_TAGS",
          "E_PROPOSAL_NOTE", "E_PROPOSAL_DUP_DOCUMENT", "E_PROPOSAL_DUP_ISSUE", "E_TAG", "E_CALL", "E_CALL_MISSING",
          "E_CALL_CLOSED", "E_CALL_TO", "E_CALL_VALUE", "E_CALL_DATA", "E_DOCUMENT", "E_DOCUMENT_MISSING",
          "E_DOCUMENT_CLOSED", "E_DOCUMENT_SHA256", "E_DOCUMENT_KIND", "E_DOCUMENT_NAME", "E_ISSUE", "E_ISSUE_MISSING",
          "E_ISSUE_CLOSED", "E_ISSUE_HOLDER", "E_ISSUE_PAYER", "E_ISSUE_SEATS", "E_ISSUE_AMOUNT")
# the closed vocabularies of the law's s5 and of the harness's answers: every token, the accepted
# answer, each reading on each side, each combination of the four a proposal can take, and misuse
COMBOS = ("readings:ffff", "readings:ftff", "readings:tfff", "readings:ttff", "readings:tfft", "readings:ttft",
          "readings:tftt", "readings:tttt")   # structural, contribution, priced, gated
VOCAB = (["token:" + t for t in TOKENS] + ["check:ok", "structural:true", "structural:false", "contribution:true",
         "contribution:false", "priced:true", "priced:false", "gated:true", "gated:false"] + list(COMBOS) + ["misuse"])


def labels_of(case):
    """The labels a case witnesses, by its prediction."""
    pred = case["predicted"]
    if pred is None:
        return ["misuse"]
    if not pred["ok"]:
        return ["token:" + pred["token"]]
    tf = lambda v: "true" if v else "false"
    return ["check:ok", "structural:" + tf(pred["structural"]), "contribution:" + tf(pred["contribution"]), "priced:" + tf(pred["priced"]),
            "gated:" + tf(pred["gated"]),
            "readings:" + tf(pred["structural"])[0] + tf(pred["contribution"])[0] + tf(pred["priced"])[0] + tf(pred["gated"])[0]]


# The boundary list (law s8.1): a precondition on the corpus, written here before any case is
# drawn and carried in the manifest.  A row is (name, one side, the other side), a side a list
# of (slug, spec): the case and what the criterion must answer on it, `ok`, `ok:` with the members
# its answer must carry (`ok:structural=true,priced=false`), a token with its index (`E_X`,
# `E_X@k`), or `exit2`.  compare.py tests every pair at every seed.
BOUNDARIES = [
    ('§2.5 tests 1 through 6 and canonical before the root',
     [],
     [('canon_utf8', 'E_UTF8'), ('canon_json', 'E_JSON'), ('canon_number', 'E_NUMBER'), ('canon_depth', 'E_DEPTH'), ('canon_dup_key', 'E_DUP_KEY'), ('canon_key_charset', 'E_KEY_CHARSET'), ('canon_value_charset', 'E_VALUE_CHARSET'), ('canon_value_charset_name', 'E_VALUE_CHARSET'), ('canon_pretty', 'E_NOT_CANONICAL'), ('canon_unsorted', 'E_NOT_CANONICAL'), ('canon_root_pretty', 'E_NOT_CANONICAL')]),
    ('§2.2 the integer bound, both sides',
     [('ok_chain_big', 'ok')],
     [('canon_number_2p53', 'E_NUMBER')]),
    ('§2.5 depth 128 passing and 129 failing',
     [('canon_depth_128', 'E_PROPOSAL')],
     [('canon_depth', 'E_DEPTH')]),
    ('§2.1 and §2.5 the rules stated by example: +, ., 0x10, -Infinity, NaN, an exponent, a lone and a paired surrogate escape, a byte order mark, a raw control byte inside a prose string',
     [],
     [('canon_plus', 'E_NUMBER'), ('canon_dot', 'E_NUMBER'), ('canon_0x', 'E_JSON'), ('canon_neg_infinity', 'E_NUMBER'), ('canon_nan', 'E_JSON'), ('canon_exponent', 'E_NUMBER'), ('canon_surrogate_lone', 'E_JSON'), ('canon_surrogate_pair', 'E_JSON'), ('canon_bom', 'E_JSON'), ('canon_raw_tab_in_prose', 'E_JSON')]),
    ('§2.5 the earliest triggering byte between E_DEPTH and E_NUMBER',
     [],
     [('canon_depth_before_number', 'E_DEPTH'), ('canon_number_before_depth', 'E_NUMBER')]),
    ('§2.5 order, every adjacent pair of tests 1 through 6; test 2 decided whole before test 3; position never selecting among tests 3 through 6',
     [],
     [('canon_order_utf8_before_json', 'E_UTF8'), ('canon_order_json_before_dup', 'E_JSON'), ('canon_order_json_before_dup_closed', 'E_JSON'), ('canon_order_dup_before_key', 'E_DUP_KEY'), ('canon_order_dup_after_bad_key', 'E_DUP_KEY'), ('canon_order_key_before_value', 'E_KEY_CHARSET'), ('canon_order_key_after_bad_value', 'E_KEY_CHARSET'), ('canon_order_value_after_bad_order', 'E_VALUE_CHARSET'), ('canon_order_value_before_canonical', 'E_VALUE_CHARSET')]),
    ('§2.3 the charset edges: the empty key, U+001F and U+007F in a key and in a value, an escaped control outside prose',
     [('ok_tags_spaces', 'ok'), ('charset_pass_key_space_tilde', 'E_PROPOSAL_CLOSED')],
     [('canon_key_empty', 'E_KEY_CHARSET'), ('canon_key_1f', 'E_KEY_CHARSET'), ('canon_key_del', 'E_KEY_CHARSET'), ('canon_value_1f', 'E_VALUE_CHARSET'), ('canon_value_del', 'E_VALUE_CHARSET'), ('canon_value_escaped_lf', 'E_VALUE_CHARSET')]),
    ('§2.3 the suffix decided after escape decoding',
     [('value_charset_escaped_suffix', 'E_NOT_CANONICAL')],
     []),
    ('§2.4 the lowercase escape',
     [('ok_unicode_note', 'ok')],
     [('canon_escape_upper_hex', 'E_NOT_CANONICAL')]),
    ('§2.3 the prose subtree, witnessed with a non-ASCII value',
     [('ok_unicode_note', 'ok')],
     [('canon_value_charset', 'E_VALUE_CHARSET'), ('canon_value_charset_name', 'E_VALUE_CHARSET'), ('value_charset_note_without_suffix', 'E_VALUE_CHARSET'), ('value_charset_md_mid_key', 'E_VALUE_CHARSET'), ('value_charset_suffix_md_only', 'E_VALUE_CHARSET'), ('value_charset_suffix_upper', 'E_VALUE_CHARSET'), ('closed_md_bare', 'E_PROPOSAL_CLOSED'), ('call_closed', 'E_CALL_CLOSED@0'), ('note_array', 'E_PROPOSAL_NOTE')]),
    ('root an object',
     [],
     [('root_array', 'E_PROPOSAL'), ('root_int', 'E_PROPOSAL')]),
    ('required, then closed; _md bare; note without the suffix',
     [('ok_spend', 'ok'), ('ok_all_members', 'ok')],
     [('missing_note', 'E_PROPOSAL_MISSING'), ('missing_calls', 'E_PROPOSAL_MISSING'), ('missing_and_extra', 'E_PROPOSAL_MISSING'), ('closed', 'E_PROPOSAL_CLOSED'), ('closed_md_bare', 'E_PROPOSAL_CLOSED'), ('closed_note_without_suffix', 'E_PROPOSAL_CLOSED'), ('closed_before_v', 'E_PROPOSAL_CLOSED'), ('empty_object', 'E_PROPOSAL_MISSING')]),
    ('v, chain, window',
     [('ok_chain_big', 'ok'), ('ok_chain_zero', 'ok'), ('ok_window', 'ok'), ('ok_window_one', 'ok'), ('ok_window_max', 'ok')],
     [('v_2', 'E_PROPOSAL_V'), ('v_null', 'E_PROPOSAL_V'), ('chain_string', 'E_PROPOSAL_CHAIN'), ('chain_bool', 'E_PROPOSAL_CHAIN'), ('window_zero', 'E_PROPOSAL_WINDOW'), ('window_null', 'E_PROPOSAL_WINDOW'), ('window_string', 'E_PROPOSAL_WINDOW')]),
    ("calls an array; each call's table with its index; the hex20 edges of to (zero, short, long, uppercase digits, uppercase prefix, no prefix); the hexbytes edges of data (odd, uppercase digits, uppercase prefix, no prefix)",
     [('ok_spend', 'ok'), ('ok_empty_data', 'ok'), ('ok_value', 'ok'), ('ok_many_calls', 'ok'), ('ok_contribution', 'ok')],
     [('calls_object', 'E_PROPOSAL_CALLS'), ('calls_string', 'E_PROPOSAL_CALLS'), ('call_string', 'E_CALL@0'), ('call_missing', 'E_CALL_MISSING@0'), ('call_missing_and_closed', 'E_CALL_MISSING@0'), ('call_closed', 'E_CALL_CLOSED@0'), ('call_to_zero', 'E_CALL_TO@0'), ('call_to_null', 'E_CALL_TO@0'), ('call_data_null', 'E_CALL_DATA@0'), ('call_to_short', 'E_CALL_TO@0'), ('call_to_long', 'E_CALL_TO@0'), ('call_to_odd_short', 'E_CALL_TO@0'), ('call_to_odd_long', 'E_CALL_TO@0'), ('call_to_upper', 'E_CALL_TO@0'), ('call_to_prefix_upper', 'E_CALL_TO@0'), ('call_to_no_prefix', 'E_CALL_TO@0'), ('call_value_leading_zero', 'E_CALL_VALUE@0'), ('call_value_int', 'E_CALL_VALUE@0'), ('call_value_over', 'E_CALL_VALUE@0'), ('call_value_empty', 'E_CALL_VALUE@0'), ('call_value_plus', 'E_CALL_VALUE@0'), ('call_value_minus_zero', 'E_CALL_VALUE@0'), ('call_value_space', 'E_CALL_VALUE@0'), ('call_value_hex', 'E_CALL_VALUE@0'), ('call_data_odd', 'E_CALL_DATA@0'), ('call_data_upper', 'E_CALL_DATA@0'), ('call_data_prefix_upper', 'E_CALL_DATA@0'), ('call_data_no_prefix', 'E_CALL_DATA@0'), ('call_data_empty_string', 'E_CALL_DATA@0'), ('call_data_int', 'E_CALL_DATA@0'), ('call_second_faulting', 'E_CALL_DATA@1'), ('call_first_of_two', 'E_CALL_TO@0')]),
    ("documents an array; each document's table with its index; the hex32 edges of sha256 (zero, short, long, uppercase digits, uppercase prefix, no prefix); the symbol edges of kind and a name with a space; the repeat",
     [('ok_documents', 'ok'), ('ok_kind_symbol_edges', 'ok'), ('ok_kind_one_char_low', 'ok'), ('ok_kind_one_char_high', 'ok'), ('ok_no_documents_no_tags', 'ok')],
     [('documents_object', 'E_PROPOSAL_DOCUMENTS'), ('documents_null', 'E_PROPOSAL_DOCUMENTS'), ('document_string', 'E_DOCUMENT@0'), ('document_missing', 'E_DOCUMENT_MISSING@0'), ('document_missing_and_closed', 'E_DOCUMENT_MISSING@0'), ('document_closed', 'E_DOCUMENT_CLOSED@0'), ('document_sha_zero', 'E_DOCUMENT_SHA256@0'), ('document_sha_null', 'E_DOCUMENT_SHA256@0'), ('document_sha_short', 'E_DOCUMENT_SHA256@0'), ('document_sha_odd_short', 'E_DOCUMENT_SHA256@0'), ('document_sha_odd_long', 'E_DOCUMENT_SHA256@0'), ('document_sha_long', 'E_DOCUMENT_SHA256@0'), ('document_sha_upper', 'E_DOCUMENT_SHA256@0'), ('document_sha_prefix_upper', 'E_DOCUMENT_SHA256@0'), ('document_sha_no_prefix', 'E_DOCUMENT_SHA256@0'), ('document_kind_empty', 'E_DOCUMENT_KIND@0'), ('document_kind_space', 'E_DOCUMENT_KIND@0'), ('document_kind_int', 'E_DOCUMENT_KIND@0'), ('document_name_empty', 'E_DOCUMENT_NAME@0'), ('document_name_int', 'E_DOCUMENT_NAME@0'), ('document_second_faulting', 'E_DOCUMENT_NAME@1'), ('document_first_of_two', 'E_DOCUMENT_SHA256@0'), ('document_dup', 'E_PROPOSAL_DUP_DOCUMENT@1'), ('document_dup_first_of_two', 'E_PROPOSAL_DUP_DOCUMENT@2')]),
    ('token, share, the pairing',
     [('ok_contribution', 'ok'), ('ok_share_one', 'ok'), ('ok_share_max', 'ok')],
     [('token_zero', 'E_PROPOSAL_TOKEN'), ('token_short', 'E_PROPOSAL_TOKEN'), ('token_long', 'E_PROPOSAL_TOKEN'), ('token_odd_short', 'E_PROPOSAL_TOKEN'), ('token_odd_long', 'E_PROPOSAL_TOKEN'), ('token_upper', 'E_PROPOSAL_TOKEN'), ('token_prefix_upper', 'E_PROPOSAL_TOKEN'), ('token_no_prefix', 'E_PROPOSAL_TOKEN'), ('token_null', 'E_PROPOSAL_TOKEN'), ('share_leading_zero', 'E_PROPOSAL_SHARE'), ('share_plus', 'E_PROPOSAL_SHARE'), ('share_minus_zero', 'E_PROPOSAL_SHARE'), ('share_space', 'E_PROPOSAL_SHARE'), ('share_empty', 'E_PROPOSAL_SHARE'), ('share_int', 'E_PROPOSAL_SHARE'), ('share_over', 'E_PROPOSAL_SHARE'), ('contribution_token_alone', 'E_PROPOSAL_CONTRIBUTION'), ('contribution_share_alone', 'E_PROPOSAL_CONTRIBUTION')]),
    ("issue non-empty; token present; each issue's table with its index; the repeat",
     [('ok_issue', 'ok'), ('ok_issue_two', 'ok'), ('ok_issue_seats_max', 'ok'), ('issue_same_payer_two_holders', 'ok')],
     [('issue_empty', 'E_PROPOSAL_ISSUE'), ('issue_object', 'E_PROPOSAL_ISSUE'), ('issue_null', 'E_PROPOSAL_ISSUE'), ('issue_without_token', 'E_PROPOSAL_ISSUE_TOKEN'), ('issue_element_string', 'E_ISSUE@0'), ('issue_missing', 'E_ISSUE_MISSING@0'), ('issue_missing_and_closed', 'E_ISSUE_MISSING@0'), ('issue_closed', 'E_ISSUE_CLOSED@0'), ('issue_holder_zero', 'E_ISSUE_HOLDER@0'), ('issue_holder_null', 'E_ISSUE_HOLDER@0'), ('issue_holder_int', 'E_ISSUE_HOLDER@0'), ('issue_holder_short', 'E_ISSUE_HOLDER@0'), ('issue_holder_odd_short', 'E_ISSUE_HOLDER@0'), ('issue_holder_odd_long', 'E_ISSUE_HOLDER@0'), ('issue_holder_prefix_upper', 'E_ISSUE_HOLDER@0'), ('issue_holder_upper', 'E_ISSUE_HOLDER@0'), ('issue_holder_long', 'E_ISSUE_HOLDER@0'), ('issue_holder_no_prefix', 'E_ISSUE_HOLDER@0'), ('issue_payer_zero', 'E_ISSUE_PAYER@0'), ('issue_payer_short', 'E_ISSUE_PAYER@0'), ('issue_payer_upper', 'E_ISSUE_PAYER@0'), ('issue_payer_prefix_upper', 'E_ISSUE_PAYER@0'), ('issue_payer_long', 'E_ISSUE_PAYER@0'), ('issue_payer_odd_short', 'E_ISSUE_PAYER@0'), ('issue_payer_odd_long', 'E_ISSUE_PAYER@0'), ('issue_payer_no_prefix', 'E_ISSUE_PAYER@0'), ('issue_seats_zero', 'E_ISSUE_SEATS@0'), ('issue_seats_string', 'E_ISSUE_SEATS@0'), ('issue_amount_leading_zero', 'E_ISSUE_AMOUNT@0'), ('issue_amount_plus', 'E_ISSUE_AMOUNT@0'), ('issue_amount_minus_zero', 'E_ISSUE_AMOUNT@0'), ('issue_amount_space', 'E_ISSUE_AMOUNT@0'), ('issue_amount_empty', 'E_ISSUE_AMOUNT@0'), ('issue_amount_int', 'E_ISSUE_AMOUNT@0'), ('issue_amount_over', 'E_ISSUE_AMOUNT@0'), ('issue_second_faulting', 'E_ISSUE_AMOUNT@1'), ('issue_first_of_two', 'E_ISSUE_SEATS@0'), ('issue_dup', 'E_PROPOSAL_DUP_ISSUE@1'), ('issue_dup_first_of_two', 'E_PROPOSAL_DUP_ISSUE@2')]),
    ('share zero only beside an issue; the empty rule',
     [('ok_issue_share_zero', 'ok'), ('ok_contribution', 'ok'), ('ok_contribution_with_calls', 'ok'), ('ok_consent_call', 'ok')],
     [('share_zero_no_issue', 'E_PROPOSAL_SHARE_ZERO'), ('share_zero_with_calls', 'E_PROPOSAL_SHARE_ZERO'), ('empty', 'E_PROPOSAL_EMPTY')]),
    ('tags, note_md',
     [('ok_tags_spaces', 'ok'), ('ok_empty_note', 'ok')],
     [('tags_object', 'E_PROPOSAL_TAGS'), ('tags_string', 'E_PROPOSAL_TAGS'), ('tag_empty', 'E_TAG@1'), ('tag_int', 'E_TAG@0'), ('tag_null', 'E_TAG@0'), ('tag_first_of_two', 'E_TAG@0'), ('note_int', 'E_PROPOSAL_NOTE'), ('note_null', 'E_PROPOSAL_NOTE'), ('note_array', 'E_PROPOSAL_NOTE')]),
    ("the order of decision, stated per test over the six tests of §2.5 and every test of §3.3 and §3.4 in one sequence: for every test T the corpus carries a document whose first fault in that sequence is the nearest earlier test T' that a document can fail beside T with every member T and T' read well formed, and another whose first fault is T itself beside the nearest later such test, so that no test moved earlier or later, whether or not it runs only on well-formed members, survives (order_canonical_before_missing: canonical form whole before any member is read; the witnesses across the exclusive element blocks and against guarded moves: order_calls_before_documents, order_documents_before_token, order_tags_before_note, order_document_element_before_token, order_call_element_before_dup_document, order_contribution_before_issue_token, order_issue_token_before_dup_issue; order_window_before_call_element, order_call_element_before_document_element, order_issue_token_before_empty, order_issue_before_empty, order_contribution_before_share_zero, order_empty_before_tag_element, order_issue_element_before_tags)",
     [],
     [('missing_and_extra', 'E_PROPOSAL_MISSING'), ('closed_before_v', 'E_PROPOSAL_CLOSED'), ('order_v_before_chain', 'E_PROPOSAL_V'), ('order_chain_before_window', 'E_PROPOSAL_CHAIN'), ('order_window_before_calls', 'E_PROPOSAL_WINDOW'), ('order_calls_before_element', 'E_PROPOSAL_CALLS'), ('order_call_element_before_documents', 'E_CALL@0'), ('order_documents_before_element', 'E_PROPOSAL_DOCUMENTS'), ('order_document_element_before_dup', 'E_DOCUMENT@2'), ('order_dup_before_token', 'E_PROPOSAL_DUP_DOCUMENT@1'), ('order_token_before_share', 'E_PROPOSAL_TOKEN'), ('order_share_before_contribution', 'E_PROPOSAL_SHARE'), ('order_contribution_before_issue', 'E_PROPOSAL_CONTRIBUTION'), ('order_issue_before_issue_token', 'E_PROPOSAL_ISSUE'), ('order_issue_token_before_element', 'E_PROPOSAL_ISSUE_TOKEN'), ('order_issue_element_before_dup', 'E_ISSUE@2'), ('order_empty_before_tags', 'E_PROPOSAL_EMPTY'), ('order_dup_issue_before_tags', 'E_PROPOSAL_DUP_ISSUE@1'), ('order_share_zero_before_tags', 'E_PROPOSAL_SHARE_ZERO'), ('order_issue_token_before_tags', 'E_PROPOSAL_ISSUE_TOKEN'), ('order_issue_before_tags', 'E_PROPOSAL_ISSUE'), ('order_tag_before_note', 'E_TAG@0'), ('dup_issue_share_zero', 'E_PROPOSAL_DUP_ISSUE@1'), ('order_contribution_before_share_zero', 'E_PROPOSAL_CONTRIBUTION'), ('order_calls_before_element', 'E_PROPOSAL_CALLS'), ('order_documents_before_element', 'E_PROPOSAL_DOCUMENTS'), ('order_tags_before_tag', 'E_PROPOSAL_TAGS'), ('call_missing_and_closed', 'E_CALL_MISSING@0'), ('call_order_closed_before_to', 'E_CALL_CLOSED@0'), ('call_order_to_before_value', 'E_CALL_TO@0'), ('call_order_value_before_data', 'E_CALL_VALUE@0'), ('document_missing_and_closed', 'E_DOCUMENT_MISSING@0'), ('document_order_closed_before_sha', 'E_DOCUMENT_CLOSED@0'), ('document_order_sha_before_kind', 'E_DOCUMENT_SHA256@0'), ('document_order_kind_before_name', 'E_DOCUMENT_KIND@0'), ('issue_missing_and_closed', 'E_ISSUE_MISSING@0'), ('issue_order_closed_before_holder', 'E_ISSUE_CLOSED@0'), ('issue_order_holder_before_payer', 'E_ISSUE_HOLDER@0'), ('issue_order_payer_before_seats', 'E_ISSUE_PAYER@0'), ('issue_order_seats_before_amount', 'E_ISSUE_SEATS@0')]),
    ("§2.5 the 129th bracket: opening a container, and refused by the grammar",
     [("canon_depth", "E_DEPTH")],
     [("canon_depth_refused_bracket", "E_JSON")]),
    ("§2.1 the bytes there: 0- one run and no integer, 0x10 the run 0 and then a grammar fault",
     [("canon_zero_minus", "E_NUMBER")],
     [("canon_0x", "E_JSON")]),
    ("§2.1 a number at a value position, and a sign after a value where the grammar admits none",
     [("canon_number", "E_NUMBER")],
     [("canon_array_space_minus", "E_JSON")]),
    ("§4.2 structural by issue, and with no issue and no selector of the thirteen",
     [("ok_issue", "ok:structural=true"), ("reading_gift_seats", "ok:structural=true")],
     [("reading_spend", "ok:structural=false"), ("reading_contribution", "ok:structural=false")]),
] + [
    ("§4.2 the selector of %s at the head of a data of at least 4 bytes, and missed: three bytes, a fourth byte off, offset 1, offset 4, the hash without its head" % n,
     [("structural_" + n.split("(")[0], "ok:structural=true")],
     [(k + n.split("(")[0], "ok:structural=false") for k in ("miss_short_", "miss_prefix3_", "miss_offset1_", "miss_offset4_", "miss_hash_tail_")])
    for n in G.STRUCTURAL
] + [
    ("§4.2 a data of exactly 4 bytes, and of 3",
     [("structural_selector_alone", "ok:structural=true")],
     [("not_structural_three_bytes", "ok:structural=false"), ("not_structural_prefix_only", "ok:structural=false"), ("not_structural_offset", "ok:structural=false"), ("not_structural_allow_offset", "ok:structural=false")]),
    ("§4.2 the bytes alone, whatever `to` names, whatever value the call carries, and whichever element of calls carries them",
     [("structural_foreign_target", "ok:structural=true"), ("structural_with_value", "ok:structural=true"), ("structural_allow_on_own_wallet", "ok:structural=true"), ("structural_bindWallet_at_upper", "ok:structural=true"), ("structural_approveSeats_at_upper", "ok:structural=true"), ("structural_second_call", "ok:structural=true")],
     []),
    ("§4.2 the whole hash of a string begins with its selector; a string one byte off or one argument over hashes elsewhere",
     [("structural_full_hash", "ok:structural=true")],
     [("not_structural_similar_string", "ok:structural=false"), ("not_structural_setSuccessor_2", "ok:structural=false")]),
    ("§4.2 the approval is of the thirteen; the operator's move and its hold, the allowance's view and every entry of the book are not",
     [("structural_approveSeats", "ok:structural=true")],
     [("not_structural_" + n, "ok:structural=false") for n in ("transferSeatsFrom", "seatAllowance", "holdSeats", "releaseSeats", "heldSeats", "sale_after_approval", "open", "bookOf", "bid", "sell", "requestCancel", "withdraw_2", "declare", "bidIssue", "close", "endorse", "settle", "void", "refund",
                                                               "bidAcross", "sellAcross", "freeze", "release", "thaw", "subscribe", "collect", "unlock", "declareAcross", "bidIssueAcross", "note", "mint")]),
    ("§4.2 the four strings of the two books, and their neighbours: the book's own declare of six arguments, the views of the two books, the arguments exchanged or one over",
     [("structural_declare", "ok:structural=true"), ("structural_accede", "ok:structural=true"), ("structural_record", "ok:structural=true"), ("structural_strike", "ok:structural=true")],
     [("not_structural_" + n, "ok:structural=false") for n in ("declare", "current", "root", "pending", "entered", "record", "strike", "copyOf", "chainsOf")]),
    ("§4.2 every other entry of the standard and its organs, and the views named",
     [],
     [("not_structural_" + n, "ok:structural=false") for n in ("dismiss", "acceptFunding", "pay", "found", "propose", "object", "objectUpstream", "executeProposal", "finalize", "standing", "consentIssue", "rescue", "book", "withdraw", "withdrawFor", "withdrawUpTo", "pull", "fund", "sweep", "init")]),
    ("§4.3 contribution under a nonzero share, one bit set in each byte of its 32 and the top bit among them, and under a zero share beside an issue",
     [("reading_contribution", "ok:contribution=true"), ("reading_contribution_share_max", "ok:contribution=true"), ("ok_contribution", "ok:contribution=true"), ("reading_contribution_gift", "ok:contribution=true")]
     + [("reading_contribution_share_2p%d" % k, "ok:contribution=true") for k in ONE_BITS],
     [("ok_issue_share_zero", "ok:contribution=false"), ("reading_gift_seats", "ok:contribution=false"), ("reading_auction_issue", "ok:contribution=false"), ("reading_zero_share_issue_with_calls", "ok:contribution=false")]),
    ("§4.3 contribution with no token",
     [("ok_contribution_with_calls", "ok:contribution=true")],
     [("reading_spend", "ok:contribution=false"), ("reading_structural_call", "ok:contribution=false")]),
    ("§3.3 a zero share beside an issue, and with none: the file predicate where the reading was moved",
     [("ok_issue_share_zero", "ok:contribution=false")],
     [("share_zero_no_issue", "E_PROPOSAL_SHARE_ZERO"), ("share_zero_with_calls", "E_PROPOSAL_SHARE_ZERO")]),
    ("§4.3 priced under a nonzero amount, one or the first or the last of several, one bit set in each byte of its 32 and the top bit among them, two that sum to 2^256, and under an issue of zero amounts alone",
     [("reading_priced_one", "ok:priced=true"), ("reading_priced_last_of_three", "ok:priced=true"), ("reading_priced_first_of_three", "ok:priced=true"), ("reading_priced_amount_max", "ok:priced=true"),
      ("reading_gated_amount_2p128_last_of_three", "ok:priced=true"), ("reading_priced_amounts_sum_2p256", "ok:priced=true")]
     + [("reading_priced_amount_2p%d" % k, "ok:priced=true") for k in AMOUNT_BITS],
     [("reading_gift_seats", "ok:priced=false"), ("reading_gift_seats_three", "ok:priced=false"), ("reading_contribution_gift", "ok:priced=false")]),
    ("§4.3 priced with no issue",
     [("reading_all_three", "ok:priced=true")],
     [("reading_spend", "ok:priced=false"), ("reading_contribution", "ok:priced=false"), ("reading_structural_call", "ok:priced=false")]),
    ("§4.3 gated under a nonzero amount, whoever pays, one or the first or the last of several every element of which names one address twice, one bit set in each byte of its 32 and the top bit among them and two that sum to 2^256, and under a zero amount whose payer is its holder",
     [("reading_priced_one", "ok:gated=true"), ("reading_gated_priced_own_payer", "ok:priced=true,gated=true"), ("reading_priced_amount_max", "ok:gated=true"),
      ("reading_gated_amount_first_of_three_own", "ok:priced=true,gated=true"), ("reading_gated_amount_last_of_three_own", "ok:priced=true,gated=true"),
      ("reading_gated_amount_2p128_last_of_three", "ok:priced=true,gated=true"), ("reading_priced_amounts_sum_2p256", "ok:priced=true,gated=true")]
     + [("reading_priced_amount_2p%d" % k, "ok:priced=true,gated=true") for k in AMOUNT_BITS],
     [("reading_gift_own_payer", "ok:gated=false"), ("reading_gift_own_payer_three", "ok:gated=false")]),
    ("§4.3 gated under a zero amount whose payer is not its holder, one or the first or the last of several or two each paying for the other, and where every element names one address twice",
     [("reading_gated_zero_other_payer", "ok:priced=false,gated=true"), ("reading_gated_first_of_three", "ok:priced=false,gated=true"), ("reading_gated_last_of_three", "ok:priced=false,gated=true"), ("reading_gift_seats", "ok:priced=false,gated=true"),
      ("reading_gated_swapped_payers", "ok:priced=false,gated=true")],
     [("reading_gift_own_payer", "ok:gated=false"), ("reading_gift_own_payer_three", "ok:gated=false"), ("reading_contribution_gift_own_payer", "ok:gated=false")]),
    ("§4.3 gated with no issue",
     [("reading_across_issue", "ok:gated=true")],
     [("reading_spend", "ok:gated=false"), ("reading_contribution", "ok:gated=false"), ("reading_structural_call", "ok:gated=false")]),
    ("§4.2, §4.3 the four readings together: every combination a proposal can take",
     [("reading_spend", "ok:structural=false,contribution=false,priced=false,gated=false"), ("reading_contribution", "ok:structural=false,contribution=true,priced=false,gated=false"),
      ("reading_structural_call", "ok:structural=true,contribution=false,priced=false,gated=false"), ("reading_contribution_structural_call", "ok:structural=true,contribution=true,priced=false,gated=false"),
      ("reading_across_issue", "ok:structural=true,contribution=false,priced=false,gated=true"), ("reading_contribution_gated_zero", "ok:structural=true,contribution=true,priced=false,gated=true"),
      ("reading_auction_issue", "ok:structural=true,contribution=false,priced=true,gated=true"), ("reading_all_three", "ok:structural=true,contribution=true,priced=true,gated=true")],
     []),
    ("§4.3 a token under a zero share and an issue each of whose elements pays nothing and names one address twice reads false on all three",
     [("reading_gift_own_payer", "ok:structural=true,contribution=false,priced=false,gated=false"), ("reading_gift_own_payer_three", "ok:structural=true,contribution=false,priced=false,gated=false")],
     []),
    ("HARNESS the argument list: no command, an unknown command, short, beyond, an unreadable path, a path beginning with -",
     [("dash_path_is_a_path", "ok")],
     [("misuse_harness_no_command", "exit2"), ("misuse_harness_an_unknown_command", "exit2"), ("misuse_harness_beyond_the_list", "exit2"), ("check_02", "exit2"), ("check_03", "exit2"), ("check_04", "exit2")]),
] + G.canon_family_rows(FAMILY)
# the boundaries whose two sides give one answer on every input
UNOBSERVABLE = [
    ("§4.2 the order in which the thirteen strings are written",
     "the reading asks whether the first 4 bytes of a data equal the selector of one of the thirteen, and a set has no order on any input"),
    ("§4.3 gated over an issue beside an absent token",
     "§3.3 refuses an issue without a token before any reading is taken, so no accepted proposal carries one"),
    ("§4.3 gated: the two addresses compared as addresses, and as the strings that spell them",
     "§1 admits one spelling of an address, lower-case hex under 0x, so two accepted strings differ exactly where the addresses do"),
    ("§4.3 priced over an issue beside an absent token",
     "§3.3 refuses an issue without a token before any reading is taken, so no accepted proposal carries one"),
    ("§4.3 contribution over a share beside an absent token",
     "§3.3 refuses a share without a token before any reading is taken, so no accepted proposal carries one"),
    ("§3.3 the empty rule beside a present token",
     "a present token passes the empty rule, and a token that reached it has a nonzero share or an issue, the pairing and the zero-share rule coming first"),
]


def boundaries():
    """The boundary list whole: the rows above, each with both its sides named, and the rows of
    the member tables, whose cases gen_tables writes."""
    OKP = [("ok_spend", "ok")]
    rows = G.complete_rows(BOUNDARIES, fills=[
        ("§2.5 tests 1 through 6", 0, OKP),
        ("§2.1 and §2.5 the rules stated by example", 0, OKP),
        ("§2.5 order, every adjacent pair", 0, OKP),
        ("root an object", 0, OKP),
        ("the order of decision", 0, OKP),
        ("§2.3 the suffix decided after escape decoding", 1, [("value_charset_md_mid_key", "E_VALUE_CHARSET")]),
        ("§4.2 the bytes alone, whatever `to` names", 1, [("reading_spend", "ok:structural=false"), ("not_structural_sale_after_approval", "ok:structural=false")]),
        ("§4.2 every other entry of the standard and its organs, and the views named", 0, [("structural_affirm", "ok:structural=true")]),
        ("§4.2 every other entry of the standard and its organs, and the views named", 1, [("not_structural_init_2", "ok:structural=false")]),
        ("§4.3 a token under a zero share and an issue each of whose elements pays nothing", 1,
         [("reading_priced_one", "ok:contribution=false,priced=true"), ("reading_contribution_gift_own_payer", "ok:contribution=true,priced=false,gated=false"),
          ("reading_gated_zero_other_payer", "ok:contribution=false,priced=false,gated=true")]),
    ], swaps=[("§2.5 the earliest triggering byte", ["canon_depth_before_number"])],
        drops=["§4.2, §4.3 the four readings together"])
    return rows + [
        ("§3.3, §3.4 each required member absent alone, every other member well formed", OKP, ROWS["absent"]),
        ("§1 a member present as null is a member present and fails its own row", [("ok_all_members", "ok")], ROWS["null"]),
        ("§1 the int form refuses a boolean, in every int row", [("ok_window_one", "ok")], ROWS["bool"]),
        ("§1 the digit alphabet of hex20, hex32 and hexbytes, at the right length under the right prefix", [("ok_issue", "ok")], ROWS["hex"]),
        ("§1 dec256: digits and nothing beside them", [("ok_value", "ok")], ROWS["dec"]),
        ("§1 dec256: a digit string of any length is answered, 78 digits holding 2^256 - 1",
         [("ok_value", "ok"), ("ok_share_max", "ok"), ("reading_priced_amount_max", "ok")], ROWS["declen"]),
        ("§3.3 the first element an earlier one answers, the key alone repeating", [("ok_documents", "ok"), ("ok_issue_two", "ok")],
         ROWS["repeat"] + [("document_dup", "E_PROPOSAL_DUP_DOCUMENT@1"), ("issue_dup", "E_PROPOSAL_DUP_ISSUE@1")]),
        ("§3.2, §3.4 what no rule makes distinct: a tag, a document's name, a call, a holder and its payer",
         [("ok_tag_twice", "ok"), ("ok_documents_one_name", "ok"), ("ok_call_twice", "ok"), ("ok_issue_holder_is_payer", "ok")],
         [("document_dup", "E_PROPOSAL_DUP_DOCUMENT@1")]),
        ("HARNESS a directory is no readable path", [("dash_path_is_a_path", "ok")], [("misuse_check_directory", "exit2")]),
    ]


def main():
    global C
    ap = argparse.ArgumentParser()
    ap.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    G.seed(a.seed)
    C = G.Corpus(HERE, ["docs"])
    gen_ok()
    gen_faults()
    gen_tables()
    gen_family()
    gen_seeded()
    gen_misuse()
    n = C.finish(a.seed, "docs/chelek-proposal-v1.md", "chelek-conformance/HARNESS-PROPOSAL.md", VOCAB, labels_of, boundaries(), UNOBSERVABLE)
    print("proposal corpus: %d cases, seed %d" % (n, a.seed))


if __name__ == "__main__":
    main()
