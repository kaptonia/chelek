// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";
import {K3HookTok, IK3Hook} from "./VulnK3.tied.t.sol";

/// A payee that takes a transfer only in a transaction its seller sends.
contract K3OriginPayee is IK3Hook {
    address public immutable seller;

    constructor(address s) {
        seller = s;
    }

    function onReceived(address, uint256) external view {
        require(tx.origin == seller, "not now");
    }
}

/// VULN, third round: the closing of a company with every kind of money and
/// hold standing at its book; a stranger at the family's succession book
/// trying to turn a victim's refunds to itself; a minting the book is one
/// of two payers of.
contract VulnK3Misc is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _postClosing() internal returns (uint256 s) {
        s = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x5ECC)))));
    }

    function _closeBy(uint256 s) internal {
        vm.prank(A);
        co.affirm(s);
        vm.prank(B);
        co.affirm(s);
        vm.prank(C);
        co.affirm(s);
        co.executeProposal(s); // every seat: at once
        assertEq(co.successor(), address(0x5ECC));
    }

    /// Closed by its successor pointer while a standing bid, a sale across
    /// chains, a subscription with signers and one without, whose minting
    /// is finalized, all stand at its book: no proposal runs any more, and
    /// every wei and every held seat still has its way out; the book ends
    /// holding nothing.
    function test_k3_aClosedCompany_locksNothingAtItsBook() public {
        // the closing is posted first: the orders with no signers stand on it, and the minting is
        // the last proposal posted
        uint256 s = _postClosing();
        uint256 xBid = bidAcrossAs(X, 100, 5, l1(S1), 20 * WINDOW);
        approveBook(co, book, A, 2);
        (bytes32 dSale, uint256 fSale, uint256 lSale) = sellAcrossAs(A, xBid, 2, OUT);
        (, uint256 lSub) = subscribeAs(W, 1000, l1(S3), now_() + 20 * WINDOW);
        (bytes32 dY, uint256 lY) = subscribeAs(Y, 12, 4, noSigners(), now_() + 20 * WINDOW);
        uint256 pid = postMint(Y, 4, dY, noSigners(), now_() + 10 * WINDOW);
        uint256 zBid = placeBid(Z, 5, 3);
        affirmMajority(pid);
        _closeBy(s);
        // nothing fires any more, and the subscription stays
        warpPast(co, pid);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(pid, new bytes[](0));
        assertTrue(lockV(book, lY).live);
        // the held seats and the sale's price still go together
        book.release(fSale, r1(k1, dSale));
        assertEq(co.seatsOf(X), 2);
        assertEq(tok.balanceOf(OUT), 200);
        assertFalse(lockV(book, lSale).live);
        // a seller still sells into the standing bid at a closed table
        approveBook(co, book, B, 3);
        vm.prank(B);
        book.sell(address(tok), 3, 0, nobody(), one(zBid), OUT);
        assertEq(co.seatsOf(Z), 3);
        // and the rest goes back after its time
        vm.warp(now_() + 40 * WINDOW);
        book.unlock(lSub);
        book.unlock(lY);
        book.withdraw(xBid);
        assertEq(tok.balanceOf(address(book)), 0, "the book ends holding nothing");
        (uint256 held, uint256 all) = heldBy(co, A, address(book));
        assertEq(held + all, 0, "and no seat on its hold");
    }

    /// A stranger at the family's book declares the victim as its own
    /// successor and tries to accede to the victim's record: the victim's
    /// current key stays the victim, so its refunds and its unlocked price
    /// go to it; and the victim can still pass its record on.
    function test_k3_aStrangerAtTheSuccessionBook_turnsNoRefund() public {
        GaleedSuccessionBook s = putFamily();
        address evil = address(0xE11);
        uint256 xBid = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        (,, uint256 lid) = sellAcrossAs(A, xBid, 2, OUT);
        vm.prank(evil);
        s.declare(X);
        vm.prank(evil);
        vm.expectRevert();
        s.accede(X);
        assertEq(s.current(X), X);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(now_() + WINDOW + 1);
        book.unlock(lid);
        assertEq(tok.balanceOf(X), x0 + 200);
        assertEq(tok.balanceOf(evil), 0);
        address X2 = address(0x1001A2);
        handOnFamily(X, X2); // still the victim's to do
        assertEq(s.current(X), X2);
    }

    /// A minting with a note first that names the book as the payer of one
    /// issue and another address as the payer of the other is fired by no
    /// one: the company's gate wants one payer, and the book is not the other.
    function test_k3_aMintingWithTwoPayers_isFiredByNoOne() public {
        bytes32 deal = keccak256("two payers");
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(X, address(book), 1, 0);
        issue[1] = Chelek.Issue(Y, Z, 1, 0);
        vm.prank(A);
        uint256 pid = co.propose(
            0, oneCall(address(book), noteData(deal, l1(S1), now_() + 3 * WINDOW)), address(tok), 0, issue, keccak256("m")
        );
        passAndFinalize(co, pid);
        vm.expectRevert(Chelek.NotPayer.selector);
        book.mint(pid, r1(k1, deal));
        vm.prank(Z);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        assertEq(co.seatsOf(X), 0);
    }

    /// A bid across chains in a token that calls its receiver back, the
    /// seller's payee taking the price only in a transaction the seller
    /// sends: the buyer's release fails, and `collect` is refused to the
    /// seller at every second. The seller is paid only by sending the
    /// release itself, which moves the seats with the price; where it does
    /// not, past `until` the seats stay its own and the price returns.
    function test_k3_aCallbackToken_theSellerTakesThePriceOnlyWithTheSeats() public {
        K3HookTok h = new K3HookTok();
        K3OriginPayee payee = new K3OriginPayee(A);
        h.mint(X, 1e24);
        vm.prank(X);
        h.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(h), 100, 5, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        uint256 until = now_() + WINDOW;
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, address(payee), untilOfBid(book, bidId));
        uint256 x0 = h.balanceOf(X);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        // the seller's own collect, at the moment of its choosing: refused
        vm.warp(until);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        uint256 snap = vm.snapshotState();
        // the seller waits: the deal lapses whole
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10);
        assertEq(h.balanceOf(address(payee)), 0);
        assertEq(h.balanceOf(X), x0 + 300);
        vm.revertToState(snap);
        // the seller releases: the seats and the price go together
        vm.prank(A, A);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(h.balanceOf(address(payee)), 300);
        assertFalse(lockV(book, lid).live);
    }
}
