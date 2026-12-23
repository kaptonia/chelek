// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, first round on the redesigned book: the money of one bid with
/// signers through three sales into it, a release, two prices restored to
/// the bid, the bid's own last second, and the bid withdrawn before the
/// last lock is unlocked. At every step the book holds exactly what its
/// bids still hold and what its live locks hold, and at the end nothing.
contract SecA1LedgerTest is R0Base {
    function setUp() public {
        setUpR0();
    }

    function held_() internal view returns (uint256 sum) {
        for (uint256 i = 1; i <= book.bidCount(); i++) {
            BidV memory b = bidV(book, i);
            if (b.bidder != address(0)) sum += b.price * b.seats;
        }
        for (uint256 i = 1; i <= book.lockCount(); i++) {
            LockV memory k = lockV(book, i);
            if (k.live) sum += k.amount;
        }
    }

    function check() internal view {
        assertEq(bal(address(book)), held_(), "book balance = bids + live locks");
    }

    function test_oneSignedBid_threeSales_restoresAtTheEdges_drainsToZero() public {
        uint256 t0 = now_();
        uint256 U = t0 + 3 days;
        uint256 x0 = bal(X);
        uint256 id = bidAcrossAs(X, 7, 6, l1(S1), U);
        check();
        (, uint256 f1, uint256 L1) = sellAcrossAs(A, id, 2, t0 + 1 days);
        (, uint256 f2, uint256 L2) = sellAcrossAs(B, id, 3, U);
        (bytes32 d3, uint256 f3, uint256 L3) = sellAcrossAs(C, id, 1, t0 + 2 days);
        assertEq(bidV(book, id).seats, 0);
        check();

        // the third sale settles on the buyer's receipt
        book.release(f3, r1(k1, d3));
        assertEq(bal(OUT), 7);
        assertEq(co.seatsOf(X), 1);
        assertFalse(lockV(book, L3).live);
        check();

        // the first lapses: its price goes back into the bid, its seats to A
        vm.warp(t0 + 1 days + 1);
        bytes[] memory late = r1(k1, lockV(book, L1).deal);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(f1, late);
        book.unlock(L1);
        assertEq(bidV(book, id).seats, 2);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(L1);
        book.thaw(f1);
        check();

        // the restored seats are taken again and lapse again, one second before the bid's own end
        (,, uint256 L4) = sellAcrossAs(A, id, 2, U - 100);
        assertEq(bidV(book, id).seats, 0);
        vm.warp(U - 99);
        book.unlock(L4);
        assertEq(bidV(book, id).seats, 2);
        check();

        // the bid's last second: no sale can be made, nothing leaves
        vm.warp(U);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, OUT, U);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L2);
        check();

        // after it: the bid is withdrawn first, then the lock that still stands goes to the payer
        vm.warp(U + 1);
        book.withdraw(id);
        assertEq(bidV(book, id).bidder, address(0));
        book.unlock(L2);
        assertEq(bal(address(book)), 0);
        assertEq(bal(X), x0 - 7);
        assertEq(co.seatsOf(X), 1);
        book.thaw(f2);
        assertEq(co.seatsOf(B), 6);
        (, uint256 heldB) = co.heldSeats(B, address(book));
        assertEq(heldB, 0);
    }
}
