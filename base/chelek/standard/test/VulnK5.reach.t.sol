// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN k5: what one receipt sets free. A receipt is a signature over a deal
/// alone; every hold, lock and minting that waits on that deal under a list
/// those signatures satisfy is opened by it, on any book. These tests list
/// everything one receipt opens across two companies' books and the minting,
/// fired by a stranger, and show that each opened thing is one whose maker
/// named the deal, that the stranger gains nothing, and that nothing else on
/// the books moves.
contract VulnK5Reach is AcrossBase {
    Chelek internal co2;
    ChelekBook internal book2;

    function setUp() public {
        setUpAcross();
        co2 = foundCompany(allWeekCharter(keccak256("the second company"))); // A 10, B 6, C 4
        bind(co2, A, FA);
        bind(co2, B, FB);
        bind(co2, C, FC);
        book2 = ChelekBook(bookLogic.open(address(co2)));
        admit(co2, X);
        admit(co2, Y);
        approveBook(co, book, A, 100);
        approveBook(co, book, B, 100);
        approveBook(co, book, C, 100);
        approveBook(co2, book2, A, 100);
        approveBook(co2, book2, B, 100);
    }

    function _bal(address a) internal view returns (uint256) {
        return tok.balanceOf(a);
    }

    /// A sale's deal named by holds of other sellers, for other receivers and
    /// under other lists: the sale's receipt opens the holds whose list it
    /// satisfies (their sellers' own seats) and the sale's lock pays once, by
    /// its own hold.
    function test_k5_saleDeal_namedByOthers_lockPaysOnceByItsOwnHold() public {
        uint256 bz = bidAcrossAs(Z, 70, 5, l1(S1), 50_000);
        uint256 nextLock = book.lockCount() + 1;
        bytes32 predicted = specDeal(block.chainid, address(book), nextLock);
        // C names the deal before it exists, A after, under another list
        uint256 fC = freezeAs(C, predicted, W, 2, l1(S1), now_() + 40_000);
        (bytes32 dS, uint256 fS, uint256 lS) = sellAcrossAs(B, bz, 3, OUT);
        assertEq(dS, predicted);
        uint256 fA = freezeAs(A, dS, Z, 1, l1(S2), now_() + 40_000);
        uint256 bookBefore = _bal(address(book));

        vm.prank(T);
        book.release(fC, r1(k1, dS));
        assertEq(_bal(OUT), 0, "C's hold pays no lock");
        assertEq(_bal(address(book)), bookBefore);
        assertEq(co.seatsOf(W), 2);
        assertEq(co.seatsOf(C), 2);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fA, r1(k1, dS));

        vm.prank(T);
        book.release(fS, r1(k1, dS));
        assertEq(_bal(OUT), 210, "paid once, by its own hold");
        assertEq(bookBefore - _bal(address(book)), 210);
        assertEq(co.seatsOf(Z), 3);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(fS, r1(k1, dS));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lS, r1(k1, dS));
        // A's hold, named under S2, waits for S2 or its last second
        vm.warp(now_() + 40_001);
        book.thaw(fA);
        assertEq(co.seatsOf(A), 10);
        (uint256 mine,) = co.heldSeats(A, address(book));
        assertEq(mine, 0);
        // the rest of Z's bid stands untouched
        (address bidder,,,, uint256 seats,,) = book.bidOf(bz);
        assertEq(bidder, Z);
        assertEq(seats, 2);
    }

}
