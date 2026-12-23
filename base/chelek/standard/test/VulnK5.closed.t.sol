// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN k5: a company that names its successor while every kind of thing
/// stands at its book. After the closing no proposal is fired (`mint`), and
/// every hold, lock and bid keeps an end that pays or returns: nothing is
/// locked for good, and nobody's money or seats are taken by the closing.
contract VulnK5Closed is AcrossBase {
    function setUp() public {
        setUpAcross();
        approveBook(co, book, A, 100);
        approveBook(co, book, B, 100);
        approveBook(co, book, C, 100);
    }

    function _close() internal {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.successor(), address(0xBEEF));
    }

    function test_k5_closing_leavesEveryThingAtTheBookAnEnd() public {
        uint256 sbid = placeBidUntil(X, 10, 3, now_() + 60_000);
        uint256 bz = bidAcrossAs(Z, 50, 4, l1(S1), 60_000);
        (bytes32 dS, uint256 fS,) = sellAcrossAs(B, bz, 2, OUT);
        (, uint256 fS2, uint256 lS2) = sellAcrossAs(B, bz, 1, OUT);
        (bytes32 dW, uint256 lW) = subscribeAs(W, 777, l1(S2), now_() + 60_000);
        (, uint256 lY) = subscribeAs(Y, 300, 5, noSigners(), now_() + 60_000);
        uint256 fA = freezeAs(A, keccak256("elsewhere"), Z, 2, l1(S3), now_() + 60_000);
        uint256 pidW = postMint(W, 2, dW, l1(S2), now_() + 50_000);
        passAndFinalize(co, pidW);
        uint256 seatsBefore = co.seatCount();

        _close();

        // no proposal is fired any more, and the subscription it would have paid stands
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(pidW, r1(k2, dW));
        assertEq(co.seatCount(), seatsBefore);
        assertTrue(lockV(book, lW).live);

        // the sale's hold releases with its price
        vm.prank(T);
        book.release(fS, r1(k1, dS));
        assertEq(co.seatsOf(Z), 2);
        assertEq(tok.balanceOf(OUT), 100);
        // a bid with no signers placed before the closing is past the proposals it names: no sale
        // fills it, and its money is free at once
        vm.expectRevert(ChelekBook.NothingSold.selector);
        sellInto(C, 2, 0, one(sbid));
        uint256 xBefore = tok.balanceOf(X);
        book.withdraw(sbid);
        assertEq(tok.balanceOf(X) - xBefore, 30);
        // one placed after the closing stands on every proposal posted, and fills at the closed table
        uint256 sbid2 = placeBidUntil(X, 10, 3, now_() + 60_000);
        sellInto(C, 2, 0, one(sbid2));
        assertEq(co.seatsOf(X), 2);
        // the rest lapse and return
        vm.warp(now_() + 60_001);
        xBefore = tok.balanceOf(X);
        book.withdraw(sbid2);
        assertEq(tok.balanceOf(X) - xBefore, 10);
        book.unlock(lS2);
        book.thaw(fS2);
        book.unlock(lW);
        book.unlock(lY);
        book.thaw(fA);
        // nothing stays on hold, and the rest of Z's bid goes back
        assertEq(tok.balanceOf(address(book)), 50, "the rest of Z's bid");
        (uint256 mineA,) = co.heldSeats(A, address(book));
        (uint256 mineB,) = co.heldSeats(B, address(book));
        assertEq(mineA + mineB, 0);
        book.withdraw(bz);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    /// After the closing the book still takes bids and subscriptions of
    /// either form (it reads no `successor()`); none of them can mint, and
    /// each returns its money at its end.
    function test_k5_closedCompany_bookStillTakesNewBusiness_whichOnlyReturns() public {
        _close();
        uint256 bx = bidAcrossAs(X, 100, 10, l1(S1), 100_000);
        (bytes32 dW, uint256 lW) = subscribeAs(W, 500, l1(S2), now_() + 100_000);
        (bytes32 dY, uint256 lY) = subscribeAs(Y, 50, 2, noSigners(), now_() + 100_000);
        // their mintings cannot even be posted
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(W, address(book), 2, 0);
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(book), noteData(dW, l1(S2), now_() + 1000)), address(tok), 0, issue, 0);
        issue[0] = Chelek.Issue(Y, address(book), 2, 0);
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(book), noteData(dY, noSigners(), now_() + 1000)), address(tok), 0, issue, 0);
        // with no receipt every one of them comes back whole
        vm.warp(now_() + 100_001);
        uint256 xBefore = tok.balanceOf(X);
        book.withdraw(bx);
        assertEq(tok.balanceOf(X) - xBefore, 1000);
        uint256 wBefore = tok.balanceOf(W);
        book.unlock(lW);
        assertEq(tok.balanceOf(W) - wBefore, 500);
        uint256 yBefore = tok.balanceOf(Y);
        book.unlock(lY);
        assertEq(tok.balanceOf(Y) - yBefore, 100);
        assertEq(tok.balanceOf(address(book)), 0);
    }
}
