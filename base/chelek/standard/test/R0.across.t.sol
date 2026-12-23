// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A sale into a bid that names signers: the seller sets the sale's last
/// second, no later than the bid's; the price waits in a lock that the
/// release of the hold alone pays; unpaid, it goes back to the bid while the
/// bid stands, and to the payer's current key once the bid's time is over.
contract R0Across is R0Base {
    uint256 internal constant P = 1e18;
    address internal Y2 = address(0x2002); // Y's next key

    function setUp() public {
        setUpR0();
    }

    function _held(address seller) internal view returns (uint256) {
        return held(co, seller);
    }

    /// The book's money: what each bid still holds, plus what each lock
    /// that stands holds.
    function _owed() internal view returns (uint256 sum) {
        for (uint256 i = 1; i <= book.bidCount(); i++) {
            BidV memory b = bidV(book, i);
            sum += b.price * b.seats;
        }
        for (uint256 i = 1; i <= book.lockCount(); i++) {
            LockV memory k = lockV(book, i);
            if (k.live) sum += k.amount;
        }
    }

    function _checkBooks() internal view {
        assertEq(bal(address(book)), _owed(), "book = bids + live locks");
    }

    // ------------------------------------------------------------------
    // the seller's last second
    // ------------------------------------------------------------------

    function test_sellAcross_until_mustBeAfterNowAndNoLaterThanTheBids() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), U);
        uint256[3] memory bad = [now_(), now_() - 1, U + 1];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(C);
            vm.expectRevert(ChelekBook.BadSale.selector);
            book.sellAcross(id, 1, OUT, bad[i]);
        }
        (,, uint256 lockId) = sellAcrossAs(C, id, 1, U);
        assertEq(lockV(book, lockId).until, U, "the bid's own until is admitted");
        vm.warp(U + 1);
        uint256[3] memory late = [now_() + 1, U, now_() + 1 days];
        for (uint256 i = 0; i < late.length; i++) {
            vm.prank(C);
            vm.expectRevert(ChelekBook.BadSale.selector);
            book.sellAcross(id, 1, OUT, late[i]);
        }
    }

    function test_sellAcross_otherRefusals() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), U);
        uint256 plain = bidAs(Z, P, 3, U);
        vm.startPrank(C);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(plain, 1, OUT, U); // names no signers
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 0, OUT, U);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 4, OUT, U);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, address(0), U);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(99, 1, OUT, U);
        vm.stopPrank();
        // the bidder's own bid, from a key that holds seats
        uint256 own = bidAcrossAs(X, P, 1, l1(S1), U);
        vm.prank(C);
        co.transferSeats(X, 1);
        approveBook(co, book, X, 1);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(own, 1, OUT, U);
        // a former key
        handOn(C, address(0xC2));
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(id, 1, OUT, U);
    }

    // ------------------------------------------------------------------
    // what a sale writes
    // ------------------------------------------------------------------

    function test_sellAcross_writesTheLockTheHoldAndTheBid_inThatOrder() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l2(S1, S2), U);
        uint256 until = now_() + 2 hours;
        uint256 lockIdExp = book.lockCount() + 1;
        bytes32 dealExp = specDeal(block.chainid, address(book), lockIdExp);
        vm.recordLogs();
        (bytes32 deal, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, until);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(lockId, lockIdExp);
        assertEq(deal, dealExp, "the deal of the specification");
        // Locked, then Frozen, from the book (the company's SeatsHeld between or after)
        uint256 iLocked = type(uint256).max;
        uint256 iFrozen = type(uint256).max;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter != address(book)) continue;
            if (logs[i].topics[0] == Locked.selector) iLocked = i;
            if (logs[i].topics[0] == Frozen.selector) iFrozen = i;
        }
        assertLt(iLocked, iFrozen, "Locked before Frozen");
        assertEq(logs[iLocked].topics[1], bytes32(lockId));
        assertEq(logs[iLocked].topics[2], deal);
        assertEq(logs[iLocked].data, abi.encode(Y, address(tok), 2 * P, OUT, until));
        assertEq(logs[iFrozen].topics[1], bytes32(fid));
        assertEq(logs[iFrozen].topics[2], deal);
        assertEq(logs[iFrozen].topics[3], bytes32(uint256(uint160(C))));
        assertEq(logs[iFrozen].data, abi.encode(Y, uint256(2), until));

        LockV memory k = lockV(book, lockId);
        assertEq(k.payer, Y);
        assertEq(k.token, address(tok));
        assertEq(k.amount, 2 * P);
        assertEq(k.payee, OUT);
        assertEq(k.deal, deal);
        assertEq(k.signers.length, 0, "the price names no signers of its own");
        assertEq(k.until, until);
        assertTrue(k.live);
        assertFalse(k.paid);
        TermsV memory t = termsV(book, lockId);
        assertEq(t.seats, 2);
        assertEq(t.buyer, Y);
        assertEq(t.bidId, id);
        assertEq(t.posted, 0);
        assertEq(book.subscriptionOf(deal), 0, "a sale is no subscription");
        FreezeV memory f = freezeV(book, fid);
        assertEq(f.seller, C);
        assertEq(f.to, Y);
        assertEq(f.seats, 2);
        assertEq(f.deal, deal);
        assertEq(f.signers.length, 2);
        assertEq(f.signers[0], S1);
        assertEq(f.signers[1], S2);
        assertEq(f.until, until);
        assertTrue(f.live);
        assertEq(_held(C), 2, "the seller's seats on the book's hold");
        assertEq(bidV(book, id).seats, 1, "the bid holds the rest");
        _checkBooks();
        // sold out, the record stays at zero
        (,, uint256 lock2) = sellAcrossAs(B, id, 1, until);
        BidV memory b = bidV(book, id);
        assertEq(b.bidder, Y, "the record stays");
        assertEq(b.seats, 0);
        assertEq(book.signersOf(id).length, 2);
        assertEq(lockV(book, lock2).amount, P);
        _checkBooks();
    }

    // ------------------------------------------------------------------
    // receipt in time: the release pays; collect never does
    // ------------------------------------------------------------------

    function test_release_paysAndTransfersInOneCall_collectNeverPaysASale() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), U);
        (bytes32 deal, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, U);
        bytes[] memory good = r1(k1, deal);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, good);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, noSigs());
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r1(k2, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, r2(k1, k2, deal));
        uint256 out = bal(OUT);
        vm.warp(U); // the last second
        vm.prank(T);
        book.release(fid, good);
        assertEq(bal(OUT), out + 2 * P, "the price to the seller's payee");
        assertEq(co.seatsOf(Y), 2, "the seats to the bidder");
        assertEq(co.seatsOf(C), 2);
        assertEq(_held(C), 0);
        LockV memory k = lockV(book, lockId);
        assertFalse(k.live);
        assertTrue(k.paid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, good);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(fid, good);
        _checkBooks();
    }

    function test_release_afterTheSalesUntil_isTooLate() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), U);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(C, id, 2, now_() + 1 hours);
        vm.warp(now_() + 1 hours + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
    }

    // ------------------------------------------------------------------
    // no receipt: seats back to the seller, price back to the bid or payer
    // ------------------------------------------------------------------

    function test_noReceipt_bidStanding_priceGoesBackToTheBid_andSellsAgain() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), U);
        uint256 until = now_() + 1 hours;
        (, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, until);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        vm.warp(until + 1);
        vm.prank(T);
        book.thaw(fid);
        assertEq(_held(C), 0, "the seller's seats are free");
        assertEq(co.seatsOf(C), 4);
        uint256 bookBal = bal(address(book));
        uint256 yb = bal(Y);
        bytes32 deal1 = lockV(book, lockId).deal;
        vm.expectEmit(true, true, false, true, address(book));
        emit Unlocked(lockId, deal1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Restored(id, lockId, 2);
        vm.prank(T);
        book.unlock(lockId);
        assertEq(bidV(book, id).seats, 3, "the seats stand in the bid again");
        assertEq(bal(address(book)), bookBal, "the book's balance does not move");
        assertEq(bal(Y), yb, "nothing to the payer");
        LockV memory k = lockV(book, lockId);
        assertFalse(k.live);
        assertFalse(k.paid);
        _checkBooks();
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // another seller takes the bid again and the sale settles
        (bytes32 deal2, uint256 fid2, uint256 lock2) = sellAcrossAs(B, id, 3, U);
        uint256 out = bal(OUT);
        book.release(fid2, r1(k1, deal2));
        assertEq(bal(OUT), out + 3 * P);
        assertEq(co.seatsOf(Y), 3);
        assertTrue(lockV(book, lock2).paid);
        assertEq(bal(address(book)), 0);
        _checkBooks();
    }

    function test_noReceipt_bidOver_priceGoesToThePayersCurrentKey_withdrawFirst() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 5, l1(S1), U);
        (, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, U);
        handOn(Y, Y2); // Y retires; Y2 is its record's current key
        vm.warp(U + 1);
        book.withdraw(id); // the three unsold
        assertEq(bal(Y2), 3 * P);
        assertEq(bidV(book, id).bidder, address(0));
        book.unlock(lockId);
        assertEq(bal(Y2), 5 * P, "the price to the payer's current key");
        book.thaw(fid);
        assertEq(bal(address(book)), 0);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        assertEq(bal(Y2), 5 * P, "once each");
    }

    function test_noReceipt_bidOver_priceGoesToThePayersCurrentKey_unlockFirst() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 5, l1(S1), U);
        (,, uint256 lockId) = sellAcrossAs(C, id, 2, U - 1 hours);
        uint256 yb = bal(Y);
        vm.warp(U + 1);
        book.unlock(lockId);
        assertEq(bal(Y), yb + 2 * P, "the bid is over: the price to the payer");
        assertEq(bidV(book, id).seats, 3, "nothing restored to a bid that is over");
        book.withdraw(id);
        assertEq(bal(Y), yb + 5 * P);
        assertEq(bal(address(book)), 0);
    }

    function test_noReceipt_restoredInTheBidsLastSecond_thenWithdrawnWhole() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(Y, P, 5, l1(S1), U);
        (,, uint256 lockId) = sellAcrossAs(C, id, 2, U - 1 hours);
        vm.warp(U); // the sale is over, the bid stands in its last second
        book.unlock(lockId);
        assertEq(bidV(book, id).seats, 5, "restored");
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        uint256 yb = bal(Y);
        vm.warp(U + 1);
        book.withdraw(id);
        assertEq(bal(Y), yb + 5 * P);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // one bid, several sellers
    // ------------------------------------------------------------------

    function test_oneBid_severalSellers_someSettleSomeLapse_theBooksAlwaysBalance() public {
        uint256 U = now_() + 1 days;
        uint256 yb0 = bal(Y);
        uint256 id = bidAcrossAs(Y, P, 6, l1(S1), U);
        _checkBooks();
        // C sells 2 and the receipt comes
        (bytes32 dC, uint256 fC,) = sellAcrossAs(C, id, 2, U - 10 hours);
        // B sells 2 for an hour and nothing comes
        (, uint256 fB, uint256 lB) = sellAcrossAs(B, id, 2, now_() + 1 hours);
        // A sells 2 to the bid's last second and nothing comes
        (, uint256 fA, uint256 lA) = sellAcrossAs(A, id, 2, U);
        assertEq(bidV(book, id).seats, 0);
        _checkBooks();
        book.release(fC, r1(k1, dC));
        _checkBooks();
        vm.warp(now_() + 1 hours + 1);
        book.thaw(fB);
        book.unlock(lB); // back to the bid
        assertEq(bidV(book, id).seats, 2);
        _checkBooks();
        // C sells the restored two again, and the receipt comes
        (bytes32 dC2, uint256 fC2,) = sellAcrossAs(C, id, 2, U);
        book.release(fC2, r1(k1, dC2));
        _checkBooks();
        vm.warp(U + 1);
        book.thaw(fA);
        book.unlock(lA); // the bid is over: to the payer
        book.withdraw(id); // nothing left in it
        _checkBooks();
        assertEq(bal(address(book)), 0);
        assertEq(co.seatsOf(Y), 4, "four seats bought");
        assertEq(bal(OUT), 4 * P, "four seats paid");
        assertEq(bal(Y), yb0 - 4 * P, "the rest came back");
        assertEq(co.seatsOf(A) + co.seatsOf(B) + co.seatsOf(C), 16);
    }
}
