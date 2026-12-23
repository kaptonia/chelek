// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// Keys around the sale across chains and the subscription, with the
/// family's own succession book at its address. Every step of a former key
/// below is taken after its record was handed on (retired), unless a line
/// says otherwise.
contract VulnK4KeysTest is AcrossBase {
    GaleedSuccessionBook internal sb;
    uint256 internal bid1;
    address internal X2 = address(0x2001);
    address internal A2 = address(0xA2);

    function setUp() public {
        setUpAcross();
        sb = putFamily();
        bid1 = bidAcrossAs(X, 100, 5, l1(S1), 1000);
        approveBook(co, book, A, 10);
    }

    /// The buyer's key is handed on after the sale (retired X): its seats
    /// still come with the price paid, at its former address, where its
    /// current key gathers them; its former key acts nowhere.
    function test_k4_retiredBuyer_saleStaysWhole() public {
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 2, OUT);
        handOnFamily(X, X2);
        // retired X: no bid, no sale, no hold, no subscription
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), 1, 1, X, l1(S1), vm.getBlockTimestamp() + 10);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 10);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 2);
        // the current key gathers; the former key cannot move them
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(T, 1);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        assertEq(co.seatsOf(X2), 2);
        assertFalse(lockV(book, lid).live);
        // the rest of the bid goes back to the current key, once its time is over
        vm.warp(untilOfBid(book, bid1) + 1);
        uint256 b2 = tok.balanceOf(X2);
        book.withdraw(bid1);
        assertEq(tok.balanceOf(X2), b2 + 300);
    }

    /// The buyer's key is handed on and no receipt comes: the price goes
    /// back to the current key of the payer's record, never to the former.
    function test_k4_retiredBuyer_unlockPaysTheCurrentKey() public {
        (, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 2, OUT);
        handOnFamily(X, X2);
        vm.warp(lockV(book, lid).until + 1);
        uint256 x = tok.balanceOf(X);
        uint256 x2 = tok.balanceOf(X2);
        book.unlock(lid);
        book.thaw(fid);
        assertEq(tok.balanceOf(X), x);
        assertEq(tok.balanceOf(X2), x2 + 200);
        assertEq(co.seatsOf(A), 10);
    }

    /// The seller's key is handed on while its seats are on the book's hold
    /// (retired A): the current key's gathering cannot reach the held
    /// seats, the receipt still moves them with the price, and what was not
    /// sold the current key gathers.
    function test_k4_retiredSeller_heldSeatsStayHeld() public {
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bid1, 3, OUT);
        handOnFamily(A, A2);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 7);
        // retired A: no sale, no hold
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(bid1, 1, OUT, untilOfBid(book, bid1));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(deal, X, 1, l1(S1), now_() + 10);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 0);
        assertEq(co.seatsOf(A2), 7);
        assertEq(tok.balanceOf(OUT), 300);
    }

    /// The same, with no receipt: thawed seats return to the former key's
    /// name, where only the current key gathers them.
    function test_k4_retiredSeller_thawThenGather() public {
        (, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 3, OUT);
        handOnFamily(A, A2);
        vm.warp(lockV(book, lid).until + 1);
        book.thaw(fid);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(T, 1);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(co.seatsOf(A2), 10);
    }

    /// A stranger declares the buyer's new key before it accedes: the
    /// accession still goes through, and the stranger gains no road to the
    /// buyer's seats or money.
    function test_k4_strangerAheadOfTheAccession() public {
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bid1, 2, OUT);
        vm.prank(X);
        sb.declare(X2);
        vm.prank(T);
        sb.declare(X2);
        vm.prank(X2);
        sb.accede(X);
        assertEq(sb.current(X), X2);
        book.release(fid, r1(k1, deal));
        vm.prank(T);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(X, T, 1);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        assertEq(co.seatsOf(X2), 2);
    }

    /// A subscription whose payer's key is handed on before the deal ends
    /// (retired Y): the receipt still pays the wallet; without it the money
    /// returns to Y's current key alone.
    function test_k4_retiredSubscriber_bothEnds() public {
        address Y2 = address(0x2002);
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 40, l1(S2), now_() + 100);
        (, uint256 lid2) = subscribeAs(Y, 60, l1(S2), now_() + 100);
        handOnFamily(Y, Y2);
        book.collect(lid, r1(k2, deal));
        assertEq(tok.balanceOf(co.wallet()), 40);
        vm.warp(now_() + 101);
        uint256 y = tok.balanceOf(Y);
        book.unlock(lid2);
        assertEq(tok.balanceOf(Y), y);
        assertEq(tok.balanceOf(Y2), 60);
    }
}
