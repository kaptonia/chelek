// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// `collect` refuses, in this order: a lock already ended (`NotLive`), one
/// past its `until` (`TooLate`), a lock whose own minting stands finalized
/// at the company (`TooEarly`: the standing issue's first call is this
/// book's `note` of the lock's deal), and a receipt not of the lock's own
/// signers (`BadReceipt`). A finalized issue that names another deal, or
/// none, holds nothing back: the receipt pays while it stands. Once the
/// lock's own minting is executed or its window over, or where it was never
/// finalized, the receipt pays.
contract R1Collect is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    /// A gift of one seat to A, passed by A and B and finalized: it stands
    /// from now through its expiry, which is returned.
    function _standingGift() internal returns (uint256 pid, uint256 expiry) {
        pid = postRaw(co, noCalls(), 0, oneIssue(A, A, 1, 0));
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        (,,,, expiry,,,,,,) = co.proposalOf(pid);
    }

    function _expiry(uint256 pid) internal view returns (uint256 expiry) {
        (,,,, expiry,,,,,,) = co.proposalOf(pid);
    }

    function test_refusalOrder_NotLive_TooLate_TooEarly_BadReceipt() public {
        uint256 t0 = now_();
        (bytes32 d1, uint256 l1_) = subscribeAs(X, P, 1, l1(S1), t0 + 10 days); // collected first
        (bytes32 d2, uint256 l2_) = subscribeAs(Y, P, 1, l1(S2), t0 + 1 hours + 30 minutes); // short
        (bytes32 d3, uint256 l3_) = subscribeAs(Z, P, 1, l1(S3), t0 + 10 days);
        book.collect(l1_, r1(k1, d1)); // no issue stands yet
        uint256 m2 = postMint(Y, 1, d2, l1(S2), t0 + 10 days);
        passAndFinalize(co, m2); // Y's own minting stands; now = deadline, about t0 + 1 hour
        uint256 expiry = _expiry(m2);
        // in time, its own minting standing: TooEarly, before any receipt is read
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(l2_, noSigs());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(l2_, r1(k2, d2));
        // another lock under Y's standing minting: its receipt is read at once
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(l3_, r1(k1, d3));
        // ended: NotLive, before the time and the issue
        vm.warp(t0 + 1 hours + 30 minutes + 1);
        assertLe(now_(), expiry);
        assertEq(co.standing(), m2 + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(l1_, r1(k1, d1));
        // past its until, its own minting standing: TooLate, before the issue
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(l2_, r1(k2, d2));
        // the window over: the receipt is read
        vm.warp(expiry + 1);
        assertEq(co.standing(), 0);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(l3_, r1(k1, d3));
        uint256 w0 = bal(co.wallet());
        book.collect(l3_, r1(k3, d3));
        assertEq(bal(co.wallet()), w0 + P);
    }

    /// Locks without signers of their own: under an issue that names
    /// another deal or none the receipt is read and refused (`BadReceipt`);
    /// under the unsigned subscription's own finalized minting the gate
    /// answers it first (`TooEarly`) while the sale's lock is still refused
    /// on its receipt, and both are `BadReceipt` again once it is gone.
    function test_unsignedSubscriptionAndSaleLock_BadReceiptUnderAnotherIssue_unsignedTooEarlyUnderItsOwnMinting() public {
        uint256 until = now_() + 10 days;
        (bytes32 du, uint256 lu) = subscribeAs(X, P, 1, noSigners(), until);
        uint256 bidId = bidAcrossAs(Y, P, 1, l1(S1), until);
        (bytes32 ds,, uint256 ls) = sellAcrossAs(C, bidId, 1, until);
        (uint256 pid,) = _standingGift();
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lu, noSigs());
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(ls, r1(k1, ds));
        co.executeProposal(pid);
        assertEq(co.standing(), 0);
        // the unsigned subscription's own minting, finalized
        uint256 mu = postMint(X, 1, du, noSigners(), until);
        passAndFinalize(co, mu);
        assertEq(co.standing(), mu + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lu, r1(k1, du));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(ls, r1(k1, ds));
        vm.warp(_expiry(mu) + 1);
        assertEq(co.standing(), 0);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lu, r1(k1, du));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(ls, r1(k1, ds));
    }

    /// Another subscription's finalized minting stands: X's receipt pays
    /// at once, Y's waits (`TooEarly`), and Y's minting still fires, paying
    /// Y's price with Y's seats.
    function test_anotherSubscriptionsMintingStands_collectPays_andThatMintingStillFires() public {
        uint256 until = now_() + 10 days;
        (bytes32 dx, uint256 lx) = subscribeAs(X, P, 2, l1(S1), until);
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 3, l1(S2), until);
        uint256 py = postMint(Y, 3, dy, l1(S2), until);
        passAndFinalize(co, py);
        uint256 w0 = bal(co.wallet());
        book.collect(lx, r1(k1, dx));
        assertEq(bal(co.wallet()), w0 + 2 * P);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(ly, r1(k2, dy));
        book.mint(py, r1(k2, dy));
        assertEq(co.standing(), 0);
        assertEq(co.seatsOf(Y), 3);
        assertEq(bal(co.wallet()), w0 + 5 * P);
        assertTrue(lockV(book, lx).paid);
        assertTrue(lockV(book, ly).paid);
        assertEq(bal(address(book)), 0);
    }

    /// A gift stands finalized: the receipt pays at once, and the gift is
    /// executed afterwards as it would have been.
    function test_standingGift_collectPays_andTheGiftExecutesAfter() public {
        uint256 until = now_() + 10 days;
        (bytes32 d, uint256 l) = subscribeAs(X, P, 2, l1(S1), until);
        (uint256 pid,) = _standingGift();
        uint256 w0 = bal(co.wallet());
        book.collect(l, r1(k1, d));
        assertTrue(lockV(book, l).paid);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertEq(co.standing(), pid + 1);
        uint256 a0 = co.seatsOf(A);
        co.executeProposal(pid);
        assertEq(co.seatsOf(A), a0 + 1);
    }

    /// At a standing gift's expiry second the receipt pays; at the lock's
    /// own standing minting's expiry second it is `TooEarly`, and the second
    /// after it pays.
    function test_standingGiftAtItsExpiry_pays_ownMintingAtItsExpiry_TooEarly_theSecondAfter_pays() public {
        uint256 until = now_() + 10 days;
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 1, l1(S2), until);
        (, uint256 gExpiry) = _standingGift();
        vm.warp(gExpiry);
        assertGt(co.standing(), 0);
        book.collect(ly, r1(k2, dy));
        assertTrue(lockV(book, ly).paid);
        vm.warp(gExpiry + 1);
        (bytes32 d, uint256 l) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMint(X, 2, d, l1(S1), until);
        passAndFinalize(co, m);
        uint256 expiry = _expiry(m);
        vm.warp(expiry);
        assertEq(co.standing(), m + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(l, r1(k1, d));
        vm.warp(expiry + 1);
        book.collect(l, r1(k1, d));
        assertTrue(lockV(book, l).paid);
        assertEq(co.seatsOf(X), 0);
    }

    /// A minting objected to never stands, nor does one passed and not
    /// finalized: the receipt pays.
    function test_mintingObjectedOrNotFinalized_collectPays() public {
        uint256 until = now_() + 10 days;
        (bytes32 dx, uint256 lx) = subscribeAs(X, P, 2, l1(S1), until);
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 2, l1(S2), until);
        uint256 px = postMint(X, 2, dx, l1(S1), until);
        vm.prank(C);
        co.object(px);
        uint256 py = postMint(Y, 2, dy, l1(S2), until);
        affirmAB(co, py);
        warpPast(co, py);
        assertEq(co.standing(), 0);
        book.collect(lx, r1(k1, dx));
        book.collect(ly, r1(k2, dy));
        assertTrue(lockV(book, lx).paid);
        assertTrue(lockV(book, ly).paid);
        // Y's minting, passed and not finalized, mints and pays nothing more
        uint256 w0 = bal(co.wallet());
        book.mint(py, r1(k2, dy));
        assertEq(co.seatsOf(Y), 2);
        assertEq(bal(co.wallet()), w0);
    }

    /// Collected while nothing stands, then its minting finalized and fired:
    /// the seats are minted and nothing is paid twice.
    function test_collectThenFinalizedMinting_mintsWithoutPayingAgain() public {
        uint256 until = now_() + 10 days;
        (bytes32 d, uint256 l) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 pid = postMint(X, 3, d, l1(S1), until);
        book.collect(l, r1(k1, d));
        uint256 w0 = bal(co.wallet());
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(l, r1(k1, d));
        book.mint(pid, r1(k1, d));
        assertEq(co.seatsOf(X), 3);
        assertEq(bal(co.wallet()), w0);
        assertEq(bal(address(book)), 0);
    }

    /// While the minting stands finalized, its price leaves the book only in
    /// the call that mints its seats.
    function test_whileTheMintingStands_thePriceLeavesOnlyWithTheSeats() public {
        uint256 until = now_() + 10 days;
        (bytes32 d, uint256 l) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 pid = postMint(X, 3, d, l1(S1), until);
        passAndFinalize(co, pid);
        uint256 w0 = bal(co.wallet());
        vm.prank(X);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(l, r1(k1, d));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(l);
        assertEq(bal(co.wallet()), w0);
        book.mint(pid, r1(k1, d));
        assertEq(bal(co.wallet()), w0 + 3 * P);
        assertEq(co.seatsOf(X), 3);
    }
}
