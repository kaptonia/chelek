// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, round 3: keys across the release that pays its lock, under the
/// family's own succession book. Every step is marked in office or after
/// retirement.
contract AdvK3Keys is AcrossBase {
    address internal A2 = address(0xA2A2);
    address internal X2 = address(0x2222);

    function setUp() public {
        setUpAcross();
        putFamily();
    }

    /// In office: A sells three seats across chains to X, its payee OUT.
    /// After A retires (A2 accedes): A acts nowhere at the book; the
    /// receipt still sends the three seats held under A to X and pays OUT;
    /// A2 gathers what stands under A on no hold and none of what is held.
    function test_advk3_sellerRetiresAfterTheSale_theReleaseStillPaysAndMoves() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW); // in office
        approveBook(co, book, A, 5); // in office
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT); // in office
        handOnFamily(A, A2); // A retires
        // after retirement: every entry that reads its caller refuses A
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(bidId, 1, OUT, untilOfBid(book, bidId));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(deal, X, 1, l1(S1), now_() + 10);
        // A2 gathers what is on no hold, and cannot reach the held three
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 7);
        assertEq(co.seatsOf(A), 3);
        // the receipt, by anyone
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 0);
        assertEq(co.seatsOf(A2), 7);
        assertEq(tok.balanceOf(OUT), 300, "paid where the sale, made in office, said");
        // the allowance A left at the book serves nobody
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector); // the book holds the caller's own seats, under the caller's allowance
        book.sellAcross(bidId, 2, OUT, untilOfBid(book, bidId));
        assertEq(co.seatAllowance(A, address(book)), 2, "A's allowance stands, and serves no one");
    }

    /// In office: X bids across. X retires to X2. A sells into the bid (A in
    /// office): the hold names X, the lock X as payer. Lapsed, the money
    /// goes to X2; released, the seats land under X and X2 gathers them.
    /// The money never reaches X.
    function test_advk3_buyerRetiresBeforeTheSale_moneyBackToTheCurrentKey_seatsGathered() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW); // X in office
        handOnFamily(X, X2); // X retires
        approveBook(co, book, A, 5);
        (bytes32 d1, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 2, OUT);
        (, uint256 f2, uint256 l2_) = sellAcrossAs(A, bidId, 3, OUT);
        // the first is released: two seats to X's name, gathered by X2
        book.release(f1, r1(k1, d1));
        assertEq(co.seatsOf(X), 2);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        assertEq(co.seatsOf(X2), 2);
        assertEq(tok.balanceOf(OUT), 200);
        // the second lapses: its price goes to X2, not to X
        uint256 x0 = tok.balanceOf(X);
        uint256 y0 = tok.balanceOf(X2);
        vm.warp(lockV(book, l2_).until + 1);
        book.thaw(f2);
        book.unlock(l2_);
        assertEq(tok.balanceOf(X), x0, "nothing to the former key");
        assertEq(tok.balanceOf(X2) - y0, 300, "the current key");
        assertFalse(lockV(book, l1_).live);
    }
}
