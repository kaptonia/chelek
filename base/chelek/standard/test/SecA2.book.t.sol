// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IChelekWallet} from "../src/interfaces.sol";

/// Audit round two, seat SEC: the edges of the rewritten book that the R0
/// and R1 suites leave open. Each test asserts what the bytes do; the
/// report says which of them bear on a text of the documents.
contract SecA2Book is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    function _expiry(uint256 pid) internal view returns (uint256 expiry) {
        (,,,, expiry,,,,,,) = co.proposalOf(pid);
    }

    function _deadline(uint256 pid) internal view returns (uint256 deadline) {
        (,,, deadline,,,,,,,) = co.proposalOf(pid);
    }

    function _seats(address who) internal view returns (uint256) {
        return co.seatsOf(who);
    }

    // ------------------------------------------------------------------
    // the book's text, §8: "No act passed while the subscription stood
    // runs behind its minting, a spend of the price just paid among such."
    // ------------------------------------------------------------------

    /// A spend of the wallet posted before the subscriber read the table is
    /// finalized while the subscription stands; the minting fires and pays
    /// the wallet; the spend then executes and carries the price off. The
    /// subscriber read the spend on the table before subscribing.
    function test_spendReadBeforeSubscribing_finalizedWhileItStood_runsBehindTheMinting() public {
        uint256 t0 = now_();
        address wallet = co.wallet();
        uint256 spend = post(co, A, oneCall(wallet, abi.encodeCall(IChelekWallet.pay, (address(tok), A, 2 * P))));
        // X reads the table, the spend on it, and subscribes at the count and one
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), t0 + 10 days);
        assertEq(termsV(book, lockId).posted, spend + 2);
        uint256 r = postMint(X, 2, deal, noSigners(), t0 + 10 days);
        affirmAB(co, r);
        warpPast(co, r);
        // the spend passes and is finalized while the subscription stands
        co.finalize(spend);
        // before the minting the wallet holds nothing to spend
        vm.expectRevert();
        co.executeProposal(spend);
        uint256 w0 = bal(wallet);
        uint256 a0 = bal(A);
        book.mint(r, noSigs());
        assertEq(_seats(X), 2);
        assertEq(bal(wallet), w0 + 2 * P);
        assertTrue(lockV(book, lockId).paid);
        // the act finalized while the subscription stood runs behind the minting
        co.executeProposal(spend);
        assertEq(bal(wallet), w0);
        assertEq(bal(A), a0 + 2 * P);
    }

    // ------------------------------------------------------------------
    // the gate at the standing minting's last second
    // ------------------------------------------------------------------

    function _standingMinting() internal returns (bytes32 deal, uint256 lockId, uint256 r) {
        uint256 until = now_() + 10 days;
        (deal, lockId) = subscribeAs(X, P, 2, l1(S1), until);
        r = postMint(X, 2, deal, l1(S1), until - 1 days);
        passAndFinalize(co, r);
        assertEq(co.standing(), r + 1);
    }

    /// At the standing minting's expiry second it still stands, and `mint`
    /// of it pays and mints in one call.
    function test_gate_atTheExpirySecond_mintOfTheStandingMintingPaysAndMints() public {
        (bytes32 deal, uint256 lockId, uint256 r) = _standingMinting();
        vm.warp(_expiry(r));
        assertEq(co.standing(), r + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, r1(k1, deal));
        uint256 w0 = bal(co.wallet());
        book.mint(r, r1(k1, deal));
        assertEq(_seats(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertEq(co.standing(), 0);
    }

    /// The second after, the minting is dead at the company and stands no
    /// longer: `mint` reverts whole (the company's refusal) and the receipt
    /// pays by `collect`, the company's fallback, with no seat minted here.
    function test_gate_theSecondAfterExpiry_mintRefusedWhole_collectPays() public {
        (bytes32 deal, uint256 lockId, uint256 r) = _standingMinting();
        vm.warp(_expiry(r) + 1);
        assertEq(co.standing(), 0);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        book.mint(r, r1(k1, deal));
        assertTrue(lockV(book, lockId).live);
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertEq(_seats(X), 0);
    }

    // ------------------------------------------------------------------
    // a minting with no signers while another issue stands
    // ------------------------------------------------------------------

    /// An issue read by the subscriber is finalized and stands; the minting
    /// posted after it is the last proposal and passes. The standing issue
    /// names no deal, so the book lets the payment through, and the company
    /// refuses to fire the minting while that issue stands (`BeforeDeadline`
    /// before the minting's deadline, `Held` from it): the whole call
    /// reverts and the money stays in the book. Once that issue's window is
    /// over the minting pays and mints.
    function test_unsigned_anotherFinalizedIssueStands_companyRefuses_thenAfterItsExpiryMints() public {
        uint256 s = postRaw(co, noCalls(), 0, oneIssue(A, A, 1, 0));
        passAndFinalize(co, s);
        assertEq(co.standing(), s + 1);
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        uint256 r = postMint(X, 2, deal, noSigners(), until);
        affirmAB(co, r);
        uint256 w0 = bal(co.wallet());
        // the other issue stands: the company refuses, the book's payment unwinds with it
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        book.mint(r, noSigs());
        uint256 expS = _expiry(s);
        assertLe(_deadline(r), expS);
        vm.warp(expS);
        assertEq(co.standing(), s + 1);
        vm.expectRevert(Chelek.Held.selector);
        book.mint(r, noSigs());
        assertTrue(lockV(book, lockId).live);
        assertEq(bal(co.wallet()), w0);
        vm.warp(expS + 1);
        assertEq(co.standing(), 0);
        book.mint(r, noSigs());
        assertEq(_seats(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertTrue(lockV(book, lockId).paid);
    }

    // ------------------------------------------------------------------
    // a note carrying value
    // ------------------------------------------------------------------

    /// The book reads no `value` of the note's call; the company makes the
    /// call with it and `note`, being pure, refuses value: the minting never
    /// fires and the subscription waits out its term or the next proposal,
    /// its money whole.
    function test_noteCarryingValue_neverFires_moneyComesBackWhole() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        Chelek.Call[] memory calls = new Chelek.Call[](1);
        calls[0] = Chelek.Call(address(book), 1, noteData(deal, noSigners(), until));
        uint256 r = postRaw(co, calls, 0, oneIssue(X, address(book), 2, 0));
        affirmAB(co, r);
        warpPast(co, r);
        vm.deal(address(co), 1 ether);
        vm.expectRevert();
        book.mint(r, noSigs());
        assertTrue(lockV(book, lockId).live);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 x0 = bal(X);
        vm.warp(until + 1);
        book.unlock(lockId);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(_seats(X), 0);
    }

    // ------------------------------------------------------------------
    // a bid with signers at its own last second
    // ------------------------------------------------------------------

    /// At the second `until` a bid with no signers is still sold into, while
    /// a bid with signers can no longer be: the sale's own term must be after
    /// now and no later than the bid's.
    function test_atTheBidsLastSecond_sellFills_sellAcrossBadSale() public {
        uint256 u = now_() + 1 days;
        uint256 unsigned = bidAs(Z, P, 1, u);
        uint256 signed = bidAcrossAs(Y, P, 1, l1(S1), u);
        vm.warp(u);
        vm.prank(C);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(signed, 1, OUT, u);
        vm.prank(C);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(signed, 1, OUT, u + 1);
        (uint256 sold,) = sellAs(C, 1, one(unsigned));
        assertEq(sold, 1);
    }

    // ------------------------------------------------------------------
    // the ledger through a mixed history
    // ------------------------------------------------------------------

    /// What the book owes in `tok` by its own views: every standing bid's
    /// escrow and every lock that still stands.
    function _owed() internal view returns (uint256 sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (,, address t, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (t == address(tok)) sum += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            (, address t, uint256 amount,,,,, bool live,) = book.lockOf(i);
            if (live && t == address(tok)) sum += amount;
        }
    }

    function _balanced() internal view {
        assertEq(bal(address(book)), _owed());
    }

    /// Every road in and out of the book, on one token: the book's balance is
    /// the escrow of its bids and the amount of its standing locks at each
    /// step, and nothing at the end.
    function test_ledger_mixedHistory_balancedAtEveryStep_emptyAtTheEnd() public {
        uint256 t0 = now_();
        uint256 u = t0 + 5 days;
        uint256 yb = bidAcrossAs(Y, P, 5, l1(S1), u);
        uint256 zb = bidAs(Z, 2 * P, 3, u);
        (, uint256 xl) = subscribeAs(X, P, 2, noSigners(), u);
        (, uint256 wl) = subscribeAs(W, 3 * P, 1, l1(S2), u);
        _balanced();
        (,, uint256 l1_) = sellAcrossAs(C, yb, 2, t0 + 1 days);
        (bytes32 d2, uint256 f2, uint256 l2_) = sellAcrossAs(B, yb, 3, t0 + 2 days);
        assertEq(bidV(book, yb).seats, 0);
        _balanced();
        vm.warp(t0 + 1 days + 1);
        book.unlock(l1_); // back into the bid
        assertEq(bidV(book, yb).seats, 2);
        _balanced();
        book.release(f2, r1(k1, d2)); // pays the lock as it moves the seats
        assertTrue(lockV(book, l2_).paid);
        assertEq(_seats(Y), 3);
        _balanced();
        sellAs(A, 1, one(zb)); // one seat into the bid with no signers
        _balanced();
        post(co, A, oneCall(address(tok), "")); // a proposal past the bid's count
        book.withdraw(zb);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(xl); // the subscription's count is one more
        post(co, A, oneCall(address(tok), "")); // and one past the subscription's
        book.unlock(xl);
        _balanced();
        (,, uint256 l3_) = sellAcrossAs(A, yb, 2, u);
        _balanced();
        vm.warp(u + 1);
        book.unlock(l3_); // the bid's time over: back to its payer
        book.withdraw(yb);
        book.unlock(wl);
        _balanced();
        assertEq(bal(address(book)), 0);
    }
}
