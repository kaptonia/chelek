// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {SuccessionStub} from "./Chelek.finality.t.sol";

/// Locks: two exits and no third. The bid's withdrawal, a proposal posted
/// and a proposal objected to take nothing from a lock with signers and
/// give nothing back; the paying exit through the last second (`collect`
/// for a subscription's lock, the release of its hold for a sale's lock,
/// which `collect` never pays), `unlock` after; paid once, returned once;
/// and a return that goes to the current key of the payer's record, or to
/// the company wallet that paid.
contract BookLocks is AcrossBase {
    Chelek internal P; // a company that bids at `co`'s book from its wallet
    ChelekWallet internal pw;
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);

    function setUp() public {
        setUpAcross();
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
    }

    function _withP() internal {
        CharterValues memory c = allWeekCharter(keccak256("the investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _passAtP(calls);
    }

    function _passAtP(Chelek.Call[] memory calls) internal {
        uint256 id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    /// Y bids 10 a seat for five across chains; A sells two into it, paid to OUT.
    function _saleLock() internal returns (uint256 bidId, bytes32 deal, uint256 freezeId, uint256 lockId) {
        bidId = bidAcrossAs(Y, 10, 5, l1(S1), 600);
        (deal, freezeId, lockId) = sellAcrossAs(A, bidId, 2, OUT);
    }

    // ---- nothing else reaches a lock ----

    function test_aSaleLock_outlivesAProposalPosted_andItsBidsWithdrawal() public {
        (uint256 bidId, bytes32 deal, uint256 freezeId, uint256 lockId) = _saleLock();
        uint256 y0 = tok.balanceOf(Y);
        assertEq(_bal(), 50);
        // the company posts a proposal (a gift: the seat count moves too): neither a bid with signers
        // nor its sale's lock is freed by it
        growBy(co, C);
        assertEq(co.seatCount(), 21);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        assertTrue(lockV(book, lockId).live);
        assertEq(lockV(book, lockId).amount, 20);
        uint256 snap = vm.snapshotState();
        // exit one: the receipt, by the release of the sale's hold, pays the seller's payee
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 0, "collect pays a sale's lock nothing");
        book.release(freezeId, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 20);
        assertEq(co.seatsOf(Y), 2);
        assertEq(_bal(), 30, "the rest of the bid alone");
        vm.revertToState(snap);
        // exit two: past the last second the bid's rest is withdrawn, and the lock goes back to the payer
        vm.warp(lockV(book, lockId).until + 1);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(Y), y0 + 30);
        assertEq(_bal(), 20);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        book.unlock(lockId);
        assertEq(tok.balanceOf(Y), y0 + 50);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(_bal(), 0);
    }

    function test_aBidSoldOut_standsEmpty_andTheLockStands() public {
        uint256 bidId = bidAcrossAs(Y, 10, 2, l1(S1), 600);
        (bytes32 deal, uint256 freezeId, uint256 lockId) = sellAcrossAs(A, bidId, 2, OUT);
        (address bidder,,,, uint256 left,,) = book.bidOf(bidId);
        assertEq(bidder, Y);
        assertEq(left, 0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        assertTrue(lockV(book, lockId).live);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1, deal));
        book.release(freezeId, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 20);
        assertFalse(lockV(book, lockId).live);
        // past its last second the empty record is withdrawn, paying nothing
        vm.warp(untilOfBid(book, bidId) + 1);
        uint256 y0 = tok.balanceOf(Y);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(Y), y0);
        (bidder,,,,,,) = book.bidOf(bidId);
        assertEq(bidder, address(0));
    }

    function test_aSubscriptionLock_outlivesItsProposalObjected_andAProposalPosted() public {
        uint256 until = now_() + 5 * WINDOW;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1000, l1(S1), until);
        uint256 pid = postMint(X, 3, deal, l1(S1), until - WINDOW);
        vm.prank(C);
        co.object(pid);
        assertTrue(stateOf(co, pid) == Chelek.State.Objected);
        growBy(co, B);
        assertTrue(lockV(book, lockId).live);
        uint256 snap = vm.snapshotState();
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
        vm.revertToState(snap);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(until + 1);
        book.unlock(lockId);
        assertEq(tok.balanceOf(X), x0 + 1000);
        assertEq(_bal(), 0);
    }

    // ---- the last second ----

    /// A subscription's lock: `collect` in the last second, `unlock` alone from the next.
    function test_theLastSecond_collects_andTheNextOnlyUnlocks() public {
        (, uint256 lockId) = subscribeAs(X, 20, l1(S1), now_() + 600);
        LockV memory k = lockV(book, lockId);
        address w = co.wallet();
        uint256 x0 = tok.balanceOf(X);
        uint256 snap = vm.snapshotState();
        vm.warp(k.until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        book.collect(lockId, r1(k1, k.deal));
        assertEq(tok.balanceOf(w), 20);
        vm.revertToState(snap);
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lockId, r1(k1, k.deal));
        book.unlock(lockId);
        assertEq(tok.balanceOf(w), 0);
        assertEq(tok.balanceOf(X), x0 + 20);
    }

    /// A sale's lock: in the last second `collect` is refused and the
    /// release pays; from the next, `collect` and the release are too late
    /// and `unlock` alone returns the price.
    function test_theLastSecond_aSalesLock_paysByTheReleaseAlone_andTheNextOnlyUnlocks() public {
        (,, uint256 freezeId, uint256 lockId) = _saleLock();
        LockV memory k = lockV(book, lockId);
        uint256 snap = vm.snapshotState();
        vm.warp(k.until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k1, k.deal));
        book.release(freezeId, r1(k1, k.deal));
        assertEq(tok.balanceOf(OUT), 20);
        vm.revertToState(snap);
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lockId, r1(k1, k.deal));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(freezeId, r1(k1, k.deal));
        book.unlock(lockId);
        assertEq(tok.balanceOf(OUT), 0);
    }

    // ---- once ----

    /// A subscription's lock: collected once, returned once.
    function test_paidOnce_returnedOnce() public {
        (, uint256 lockId) = subscribeAs(X, 20, l1(S1), now_() + 600);
        LockV memory k = lockV(book, lockId);
        address w = co.wallet();
        uint256 snap = vm.snapshotState();
        book.collect(lockId, r1(k1, k.deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, k.deal));
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        assertEq(tok.balanceOf(w), 20);
        assertEq(_bal(), 0);
        vm.revertToState(snap);
        vm.warp(k.until + 1);
        book.unlock(lockId);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        vm.warp(k.until - 1); // even inside the window again, a returned lock pays nobody
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, k.deal));
        assertEq(tok.balanceOf(w), 0);
        assertEq(_bal(), 0);
    }

    /// A sale's lock: paid once, by its release; returned once, by `unlock`.
    function test_aSalesLock_paidOnce_returnedOnce() public {
        (,, uint256 freezeId, uint256 lockId) = _saleLock();
        LockV memory k = lockV(book, lockId);
        uint256 snap = vm.snapshotState();
        book.release(freezeId, r1(k1, k.deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(freezeId, r1(k1, k.deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, k.deal));
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        assertEq(tok.balanceOf(OUT), 20);
        assertEq(_bal(), 30); // the rest of the bid alone
        vm.revertToState(snap);
        vm.warp(k.until + 1);
        book.unlock(lockId);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        book.thaw(freezeId);
        vm.warp(k.until - 1); // even inside the window again, a returned lock pays nobody
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, k.deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(freezeId, r1(k1, k.deal));
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(_bal(), 30); // the rest of the bid alone
    }

    function test_aLockThatNeverWas_isNotLive() public {
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(1, r1(k1, bytes32(0)));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(3);
    }

    // ---- where a return goes ----

    function _returnsToTheCurrentKey(bool family) internal {
        address Y2 = address(0xB2);
        address X2 = address(0xC2);
        (,,, uint256 lockId) = _saleLock();
        (, uint256 subId) = subscribeAs(X, 700, l1(S2), now_() + 600);
        if (family) {
            putFamily();
            handOnFamily(Y, Y2);
            handOnFamily(X, X2);
        } else {
            SuccessionStub sb = putStub();
            sb.handOn(Y, Y2);
            sb.handOn(X, X2);
        }
        uint256 y0 = tok.balanceOf(Y);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(now_() + 601);
        book.unlock(lockId);
        book.unlock(subId);
        assertEq(tok.balanceOf(Y2), 20);
        assertEq(tok.balanceOf(X2), 700);
        assertEq(tok.balanceOf(Y), y0, "the former key of the bidder gets nothing");
        assertEq(tok.balanceOf(X), x0, "the former key of the subscriber gets nothing");
        // the record keeps the payer it was written with
        assertEq(lockV(book, lockId).payer, Y);
    }

    function test_unlock_paysThePayersCurrentKey_stub() public {
        _returnsToTheCurrentKey(false);
    }

    function test_unlock_paysThePayersCurrentKey_family() public {
        _returnsToTheCurrentKey(true);
    }

    function test_unlock_paysTheCompanysWallet_thatPaid() public {
        _withP();
        // P bids across chains from its wallet, and subscribes from it, each by a proposal
        Chelek.Call[] memory calls = new Chelek.Call[](4);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1500)));
        calls[1] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.bidAcross, (address(tok), 100, 5, address(pw), l1(S1), vm.getBlockTimestamp() + 900))
        );
        calls[2] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1000, 1, address(pw), l1(S2), now_() + 900))
        );
        calls[3] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 0)));
        uint256 w0 = tok.balanceOf(address(pw));
        _passAtP(calls);
        assertEq(tok.balanceOf(address(pw)), w0 - 1500);
        (address bidder, address payer,,,,,) = book.bidOf(1);
        assertEq(bidder, address(P));
        assertEq(payer, address(pw));
        (,, uint256 saleLock) = sellAcrossAs(A, 1, 3, OUT);
        assertEq(lockV(book, saleLock).payer, address(pw));
        assertEq(lockV(book, 1).payer, address(pw)); // the subscription
        vm.warp(now_() + 901);
        book.unlock(saleLock);
        book.unlock(1);
        assertEq(tok.balanceOf(address(pw)), w0 - 200, "all but the unsold rest of the bid is back");
        // and the rest of the bid goes back to the wallet too
        book.withdraw(1);
        assertEq(tok.balanceOf(address(pw)), w0);
        assertEq(_bal(), 0);
    }

    // ---- the record ----

    function test_theRecordOfALock_answersWhatWasWritten() public {
        uint256 bidId = bidAcrossAs(Y, 10, 5, l2(S1, S2), 600);
        uint256 t = now_();
        bytes32 expect = specDeal(31337, address(book), 1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Locked(1, expect, Y, address(tok), 30, OUT, t + 600);
        (bytes32 deal, uint256 freezeId, uint256 lockId) = sellAcrossAs(A, bidId, 3, OUT);
        assertEq(book.lockCount(), 1);
        LockV memory k = lockV(book, lockId);
        assertEq(k.payer, Y);
        assertEq(k.token, address(tok));
        assertEq(k.amount, 30);
        assertEq(k.payee, OUT);
        assertEq(k.deal, deal);
        assertEq(k.deal, expect);
        assertEq(k.signers.length, 0, "a sale's lock names no signers of its own");
        FreezeV memory f = freezeV(book, freezeId);
        assertEq(f.signers.length, 2, "its hold names the bid's");
        assertEq(f.signers[0], S1);
        assertEq(f.signers[1], S2);
        assertEq(k.until, t + 600);
        assertTrue(k.live);
        assertFalse(k.paid);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k2, deal));
        vm.expectEmit(true, true, false, false, address(book));
        emit Collected(lockId, deal);
        book.release(freezeId, r2(k1, k2, deal));
        assertFalse(lockV(book, lockId).live);
        assertTrue(lockV(book, lockId).paid);
        // a subscription's lock names its own signers
        (bytes32 sd, uint256 sl) = subscribeAs(X, 40, l2(S2, S3), t + 900);
        LockV memory ks = lockV(book, sl);
        assertEq(ks.payer, X);
        assertEq(ks.payee, co.wallet());
        assertEq(ks.deal, sd);
        assertEq(ks.signers.length, 2);
        assertEq(ks.signers[0], S2);
        assertEq(ks.signers[1], S3);
        assertEq(ks.until, t + 900);
        uint256 b2 = bidAcrossAs(Y, 10, 1, l1(S1), 5);
        (bytes32 d2,, uint256 lk2) = sellAcrossAs(A, b2, 1, OUT);
        vm.warp(now_() + 6);
        vm.expectEmit(true, true, false, false, address(book));
        emit Unlocked(lk2, d2);
        book.unlock(lk2);
    }

    // ---- collect waits out the deal's own standing minting, and nothing else ----

    /// A finalized issue that names no deal stands at the company: a whole
    /// receipt in time collects while it stands.
    function test_collect_whileAnUnrelatedFinalizedIssueStands_collects() public {
        (bytes32 deal, uint256 lk) = subscribeAs(X, 1000, l1(S1), now_() + 10 * WINDOW);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(C, C, 1, 0);
        uint256 g = postIssue(issue);
        passAndFinalize(co, g);
        assertEq(co.standing(), g + 1);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lk, r1(k1, deal));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
        assertTrue(lockV(book, lk).paid);
        assertEq(co.standing(), g + 1);
    }

    /// The lock's own minting stands finalized: a whole receipt in time is
    /// answered `TooEarly` through the minting's expiry second; the second
    /// after, the minting stands no longer and the same receipt collects.
    function test_collect_whileItsOwnMintingStands_isTooEarly_andCollectsTheSecondAfterItsExpiry() public {
        uint256 until = now_() + 10 * WINDOW;
        (bytes32 deal, uint256 lk) = subscribeAs(X, 1000, l1(S1), until);
        uint256 m = postMint(X, 1, deal, l1(S1), until);
        passAndFinalize(co, m);
        assertEq(co.standing(), m + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lk, r1(k1, deal));
        uint256 e = expiryOf(co, m);
        assertLt(e, until);
        vm.warp(e);
        assertEq(co.standing(), m + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lk, r1(k1, deal));
        assertTrue(lockV(book, lk).live);
        vm.warp(e + 1);
        assertEq(co.standing(), 0);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lk, r1(k1, deal));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
    }

    /// A subscription across chains names one signer at least: an empty list
    /// is refused before anything else is read.
    function test_subscribeAcross_anEmptyList_isRefused() public {
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), 0, 1, X, noSigners(), now_() + 100);
        assertEq(book.lockCount(), 0);
    }
}

interface GaleedSuccessionBookLike {
    function declare(address to) external;
}
