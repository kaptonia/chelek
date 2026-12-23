// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IChelekWallet} from "../src/interfaces.sol";

/// VULN, audit round 3 of the book without bidding contests. Each test is an
/// attempt at an exploit against the bytes of 3ee9e10aa; every one of them
/// fails, and the test holds the way it fails.
contract VulnA3Probes is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    function _expiry(uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = co.proposalOf(pid);
    }

    function _deadline(uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = co.proposalOf(pid);
    }

    /// A note whose head points its signers past one word of padding.
    function _paddedNote(bytes32 deal, address s, uint256 until) internal pure returns (bytes memory) {
        return abi.encodePacked(
            ChelekBook.note.selector, deal, uint256(0x80), until, bytes32("junk"), uint256(1), uint256(uint160(s))
        );
    }

    /// The canonical note with a word of junk after it.
    function _trailingNote(bytes32 deal, address s, uint256 until) internal pure returns (bytes memory) {
        return abi.encodePacked(noteData(deal, l1(s), until), bytes32("tail"));
    }

    function _postIssueWith(bytes memory first, address holder, uint256 seats) internal returns (uint256) {
        return postRaw(co, oneCall(address(book), first), 0, oneIssue(holder, address(book), seats, 0));
    }

    // ------------------------------------------------------------------
    // 1. the gate reads every minting `mint` can fire
    // ------------------------------------------------------------------

    /// The standing minting carries its note in a non-canonical encoding
    /// that `mint` decodes (padding in the head, junk at the end). The gate
    /// still reads it as the deal's minting: `collect` and `mint` of another
    /// passed note of the deal answer `TooEarly`; the minting itself pays
    /// and mints in one call.
    function test_vulnA3_gate_nonCanonicalNotes_stillReadAsTheDealsMinting() public {
        for (uint256 form = 0; form < 2; form++) {
            uint256 until = now_() + 30 days;
            (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
            bytes memory nd = form == 0 ? _paddedNote(deal, S1, until) : _trailingNote(deal, S1, until);
            uint256 m = _postIssueWith(nd, X, 2);
            uint256 rival = post(co, A, oneCall(address(book), noteData(deal, l1(S1), until)));
            affirmAB(co, rival);
            passAndFinalize(co, m);
            assertEq(co.standing(), m + 1);
            bytes[] memory rc = r1(k1, deal);
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.collect(lockId, rc);
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.mint(rival, rc);
            uint256 seats0 = co.seatsOf(X);
            uint256 w0 = bal(co.wallet());
            book.mint(m, rc);
            assertEq(co.seatsOf(X), seats0 + 2);
            assertEq(bal(co.wallet()), w0 + 2 * P);
            assertEq(co.standing(), 0);
        }
    }

    // ------------------------------------------------------------------
    // 2. the company's fallback: no one but a majority stands a note of the deal
    // ------------------------------------------------------------------

    /// The receipt is out and the company's own minting was objected to.
    /// C (4 of 20 seats) posts an issue whose first call is the deal's note
    /// and affirms it; B joins (10 of 20): `finalize` answers `NoMajority`,
    /// nothing stands, and `collect` pays the wallet through the `until`.
    function test_vulnA3_fallback_minorityCannotStandANoteOfTheDeal() public {
        uint256 until = now_() + 30 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMint(X, 2, deal, l1(S1), until);
        vm.prank(C);
        co.object(m);
        vm.prank(C);
        uint256 q = co.propose(0, oneCall(address(book), noteData(deal, l1(S1), until)), address(tok), 0,
            oneIssue(C, address(book), 1, 0), keccak256("C"));
        vm.prank(C);
        co.affirm(q);
        vm.prank(B);
        co.affirm(q);
        warpPast(co, q);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.finalize(q);
        assertEq(co.standing(), 0);
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + 2 * P);
    }

    // ------------------------------------------------------------------
    // 3. a closing act run while the minting stands
    // ------------------------------------------------------------------

    /// The minting is posted with a long window; once it stands, a closing
    /// act posted after its finalization runs at its own deadline, before
    /// the minting's expiry, and the minting can no longer fire (`Closed`).
    /// The gate holds the price through the expiry; the second after, a
    /// receipt pays the closed company's wallet. The act sat on the table a
    /// whole window before it could run: a subscriber that reads the table
    /// and `successor()` before it signs (course 4, step 4) and lands its
    /// `mint` at once never meets it.
    function test_vulnA3_closingWhileTheMintingStands_needsAWindowOnTheTable() public {
        uint256 until = now_() + 60 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        vm.prank(A);
        uint256 m = co.propose(10 * WINDOW, oneCall(address(book), noteData(deal, l1(S1), until)), address(tok), 0,
            oneIssue(X, address(book), 2, 0), keccak256("long"));
        passAndFinalize(co, m);
        uint256 shut = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        affirmAB(co, shut);
        warpPast(co, shut);
        assertLt(now_(), _expiry(m));
        assertEq(co.standing(), m + 1);
        co.executeProposal(shut);
        bytes[] memory rc = r1(k1, deal);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(m, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, rc);
        vm.warp(_expiry(m) + 1);
        book.collect(lockId, rc);
        assertEq(co.seatsOf(X), 0);
        assertTrue(lockV(book, lockId).paid);
    }

    // ------------------------------------------------------------------
    // 4. an outsider's money stays to its term
    // ------------------------------------------------------------------

    /// X holds no seat and manages nothing. With a bid and a subscription of
    /// no signers, a bid with signers and a subscription with signers in the
    /// book, X tries every entry it has: it cannot post, object upstream or
    /// dismiss; finalizing and executing what is on the table moves no count;
    /// a friendly holder that takes its bid with signers and lets the deal
    /// lapse puts the price back into the bid. Nothing returns before `until`.
    function test_vulnA3_outsider_everyEntry_nothingBeforeUntil() public {
        uint256 until = now_() + 20 days;
        uint256 passed = post(co, A, oneCall(address(tok), abi.encodeWithSignature("totalSupply()")));
        uint256 b0 = bidAs(X, P, 2, until);
        (, uint256 s0) = subscribeAs(X, P, 2, noSigners(), until);
        uint256 b1 = bidAcrossAs(X, P, 3, l1(S1), until);
        (, uint256 s1) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 count = co.proposalCount();
        vm.startPrank(X);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), ""), address(0), 0, noIssue(), bytes32(0));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.objectUpstream(address(co), passed, new address[](0));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.dismiss(A);
        vm.stopPrank();
        warpPast(co, passed);
        vm.prank(X);
        co.executeProposal(passed);
        assertEq(co.proposalCount(), count);
        // a friendly holder takes the bid with signers for a minute and lets it lapse
        (, uint256 f, uint256 k) = sellAcrossAs(C, b1, 3, now_() + 60);
        vm.warp(now_() + 61);
        book.thaw(f);
        book.unlock(k);
        assertEq(bidV(book, b1).seats, 3);
        uint256 x0 = bal(X);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(b0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(b1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(s0);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(s1);
        assertEq(bal(X), x0);
        vm.warp(until + 1);
        book.withdraw(b0);
        book.withdraw(b1);
        book.unlock(s0);
        book.unlock(s1);
        assertEq(bal(X), x0 + 9 * P);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // 5. the account of a bid with signers taken by several sellers
    // ------------------------------------------------------------------

    /// Three sellers take parts of one bid with signers, each with its own
    /// term; each deal is released or lapses, and each lapsed lock is
    /// unlocked inside or after the bid's own term. At every step the book
    /// holds exactly what the bid and the live locks owe; the bid never
    /// wants more than it was placed for; at the end the payer has back
    /// exactly what was not paid, and the sellers' payee what was.
    function testFuzz_vulnA3_restoredBid_account(uint8 plan, uint16 t0, uint16 t1, uint16 t2, uint16 late) public {
        uint256 start = now_();
        uint256 bidUntil = start + 30 days;
        uint256 b = bidAcrossAs(X, P, 9, l1(S1), bidUntil);
        uint256 x0 = bal(X);
        address[3] memory sellers = [A, B, C];
        uint256[3] memory ts = [uint256(t0), uint256(t1), uint256(t2)];
        uint256[3] memory fz;
        uint256[3] memory lk;
        bytes32[3] memory dl;
        for (uint256 i = 0; i < 3; i++) {
            uint256 term = start + 1 + (ts[i] % (30 days));
            (dl[i], fz[i], lk[i]) = sellAcrossAs(sellers[i], b, 3, term);
        }
        assertEq(bidV(book, b).seats, 0);
        uint256 paid;
        for (uint256 i = 0; i < 3; i++) {
            if ((plan >> i) & 1 == 1) {
                book.release(fz[i], r1(k1, dl[i]));
                paid += 3 * P;
            }
            _account(b, lk);
        }
        // the lapsed ones: unlocked inside the bid's term or after it
        vm.warp(((plan >> 3) & 1 == 1) ? bidUntil + 1 + late : start + 30 days);
        for (uint256 i = 0; i < 3; i++) {
            if ((plan >> i) & 1 == 0) {
                (,,,,, uint256 term, bool live) = book.freezeOf(fz[i]);
                if (live && now_() > term) {
                    book.thaw(fz[i]);
                    book.unlock(lk[i]);
                }
            }
            _account(b, lk);
            assertLe(bidV(book, b).seats, 9);
        }
        vm.warp(bidUntil + 1 + late);
        for (uint256 i = 0; i < 3; i++) {
            if (lockV(book, lk[i]).live) {
                (,,,,,, bool live) = book.freezeOf(fz[i]);
                if (live) book.thaw(fz[i]);
                book.unlock(lk[i]);
            }
        }
        if (bidV(book, b).bidder != address(0)) book.withdraw(b);
        assertEq(bal(address(book)), 0);
        assertEq(bal(X), x0 + 9 * P - paid);
        assertEq(bal(OUT), paid);
    }

    function _account(uint256 b, uint256[3] memory lk) internal view {
        uint256 owed = bidV(book, b).price * bidV(book, b).seats;
        for (uint256 i = 0; i < 3; i++) {
            LockV memory k = lockV(book, lk[i]);
            if (k.live) owed += k.amount;
        }
        assertEq(bal(address(book)), owed);
    }

    // ------------------------------------------------------------------
    // 6. what the gate costs while an unrelated issue stands
    // ------------------------------------------------------------------

    /// `_unheld` copies every call of the standing issue to read the first.
    /// An unrelated gift the majority passed with `words` words of call data
    /// stands; `collect` of another deal pays, and its gas grows with the
    /// gift's size, by a small part of what posting that data cost.
    function test_vulnA3_gateGas_growsWithTheStandingIssuesCalls() public {
        uint256[3] memory sizes = [uint256(0), 256, 1024];
        uint256[3] memory used;
        for (uint256 j = 0; j < 3; j++) {
            uint256 snap = vm.snapshotState();
            uint256 until = now_() + 30 days;
            (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, l1(S1), until);
            Chelek.Call[] memory calls = sizes[j] == 0 ? noCalls()
                : oneCall(address(tok), abi.encodePacked(bytes4(keccak256("totalSupply()")), new bytes(32 * sizes[j])));
            uint256 g = postRaw(co, calls, 0, oneIssue(A, A, 1, 0));
            passAndFinalize(co, g);
            bytes[] memory rc = r1(k1, deal);
            uint256 g0 = gasleft();
            book.collect(lockId, rc);
            used[j] = g0 - gasleft();
            assertTrue(lockV(book, lockId).paid);
            vm.revertToStateAndDelete(snap);
        }
        emit log_named_uint("collect gas, gift with no calls", used[0]);
        emit log_named_uint("collect gas, gift with 256 words of call data", used[1]);
        emit log_named_uint("collect gas, gift with 1024 words of call data", used[2]);
        assertLt(used[2], used[0] + 3_000_000);
    }
}
