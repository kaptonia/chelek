// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// VULN k5: a company as the party of a trade across chains, each step by a
/// proposal of its own: buyer by a bid across chains from its wallet, seller
/// by `sellAcross`, subscriber, and bidder at an auction across chains. In
/// each, the money comes back to the company's wallet and to nothing else,
/// the seats reach the company's address, nobody but the company acts for
/// it, and its closing leaves its holds and locks their two ends.
contract VulnK5Party is AcrossBase {
    Chelek internal P; // P1 15, P2 5
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    ChelekWallet internal pw;

    function setUp() public {
        setUpAcross();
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
        approveBook(co, book, A, 100);
        approveBook(co, book, B, 100);
    }

    function _passAtP(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    function _two(address t0, bytes memory d0, address t1, bytes memory d1)
        internal
        pure
        returns (Chelek.Call[] memory c)
    {
        c = new Chelek.Call[](2);
        c[0] = Chelek.Call(t0, 0, d0);
        c[1] = Chelek.Call(t1, 0, d1);
    }

    function test_k5_companyBuysAcross_paysOnlyOnRelease_andTakesTheRestBackToItsWallet() public {
        uint256 start = tok.balanceOf(address(pw));
        _passAtP(
            _two(
                address(pw),
                abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 600)),
                address(book),
                abi.encodeCall(ChelekBook.bidAcross, (address(tok), 100, 6, address(pw), l1(S1), vm.getBlockTimestamp() + 5000))
            )
        );
        uint256 bidId = book.bidCount();
        (address bidder, address payer,,,,,) = book.bidOf(bidId);
        assertEq(bidder, address(P));
        assertEq(payer, address(pw));
        assertEq(start - tok.balanceOf(address(pw)), 600);
        // nobody acts for the company: an admitted stranger naming its wallet
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 1, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), 1, 1, address(pw), l1(S1), now_() + 10);

        (bytes32 d1, uint256 f1,) = sellAcrossAs(A, bidId, 2, OUT);
        (, uint256 f2, uint256 l2_) = sellAcrossAs(B, bidId, 1, OUT);
        vm.prank(T);
        book.release(f1, r1(k1, d1));
        assertEq(co.seatsOf(address(P)), 2);
        assertEq(tok.balanceOf(OUT), 200);
        // the bid's time runs out: the second sale lapses and the rest goes back
        vm.warp(now_() + 5001);
        vm.prank(T);
        book.withdraw(bidId);
        vm.prank(T);
        book.unlock(l2_);
        vm.prank(T);
        book.thaw(f2);
        assertEq(co.seatsOf(B), 6);
        assertEq(start - tok.balanceOf(address(pw)), 200, "paid for the two seats it took, and nothing else");
        assertEq(tok.balanceOf(address(book)), 0);
        assertEq(tok.balanceOf(T), 0);
    }

    function test_k5_companySellsAcross_closesAfter_andItsHoldsKeepBothEnds() public {
        vm.prank(A);
        co.transferSeats(address(P), 6);
        uint256 bx = bidAcrossAs(X, 100, 6, l1(S1), 5000);
        uint256 lc = book.lockCount();
        uint256 fc = book.freezeCount();
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 4)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sellAcross, (bx, 2, P.ledger(), untilOfBid(book, bx))));
        calls[2] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sellAcross, (bx, 2, P.ledger(), untilOfBid(book, bx))));
        _passAtP(calls);
        bytes32 d1 = specDeal(block.chainid, address(book), lc + 1);
        assertEq(lockV(book, lc + 1).deal, d1);
        assertEq(freezeV(book, fc + 1).seller, address(P));
        (uint256 mine,) = co.heldSeats(address(P), address(book));
        assertEq(mine, 4);
        // the company closes: it names its successor
        _passAtP(oneCall(address(P), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        assertEq(P.successor(), address(0xBEEF));
        // the first sale is released after the closing: seats and price together
        vm.prank(T);
        book.release(fc + 1, r1(k1, d1));
        assertEq(co.seatsOf(X), 2);
        assertEq(tok.balanceOf(P.ledger()), 200);
        // the second lapses: the seats come off hold at the company, the money back to X
        vm.warp(now_() + 5001);
        uint256 xBefore = tok.balanceOf(X);
        book.unlock(lc + 2);
        book.thaw(fc + 2);
        assertEq(tok.balanceOf(X) - xBefore, 200);
        (mine,) = co.heldSeats(address(P), address(book));
        assertEq(mine, 0);
        assertEq(co.seatsOf(address(P)), 4);
        // and the company can still move them only by a proposal, which it no longer runs
        uint256 pid;
        vm.prank(P1);
        vm.expectRevert(Chelek.Closed.selector);
        pid = P.propose(0, oneCall(address(co), abi.encodeCall(Chelek.transferSeats, (P1, 1))), address(0), 0, noIssue(), 0);
    }

    function test_k5_companySubscribes_mintedOnTheReceipt_orReturnedToItsWallet() public {
        uint256 start = tok.balanceOf(address(pw));
        _passAtP(
            _two(
                address(pw),
                abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1500)),
                address(book),
                abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 1000, 1, address(pw), l1(S1), now_() + 20_000))
            )
        );
        uint256 lk = book.lockCount();
        bytes32 dl = lockV(book, lk).deal;
        assertEq(lockV(book, lk).payer, address(pw));
        uint256 pid = postMint(address(P), 3, dl, l1(S1), now_() + 15_000);
        passAndFinalize(co, pid);
        uint256 wBefore = tok.balanceOf(co.wallet());
        vm.startPrank(T);
        book.mint(pid, r1(k1, dl)); // pays the subscription in the same call
        vm.stopPrank();
        assertFalse(lockV(book, lk).live);
        assertEq(co.seatsOf(address(P)), 3);
        assertEq(tok.balanceOf(co.wallet()) - wBefore, 1000);
        // a second subscription with no receipt returns to the company's wallet, and the allowance left is 500
        _passAtP(
            oneCall(
                address(book),
                abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 500, 1, address(pw), l1(S1), now_() + 100))
            )
        );
        vm.warp(now_() + 101);
        vm.prank(T);
        book.unlock(book.lockCount());
        assertEq(start - tok.balanceOf(address(pw)), 1000);
        assertEq(tok.allowance(address(pw), address(book)), 0);
    }

}
