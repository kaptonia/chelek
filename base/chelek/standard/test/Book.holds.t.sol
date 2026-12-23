// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// Holds (revision s1.2.4): every refusal of `freeze`; held seats that no
/// one but the book moves, neither their holder nor another operator nor
/// the current key taking a former key's seats; `release` to `to` alone
/// through `until`, `thaw` back to the seller after; an ended hold that
/// ends once; a book that never holds a seat; `heldSeats` step by step;
/// and a seller who governs, earns and contributes as before.
contract BookHolds is AcrossBase {
    bytes32 internal constant D1 = keccak256("deal one");
    bytes32 internal constant D2 = keccak256("deal two");

    function setUp() public {
        setUpAcross();
    }

    function _seatsAt(address who) internal view returns (uint256) {
        return co.seatsOf(who);
    }

    // ---- the refusals of freeze ----

    function test_freeze_refusesANonCurrentKey() public {
        address A2 = address(0xA2);
        approveBook(co, book, A, 10);
        putStub().handOn(A, A2);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(D1, X, 1, l1(S1), now_() + 600);
    }

    function test_freeze_refusesTheCompanyAndAnyoneNotBoundOnBothHalves() public {
        approveBook(co, book, A, 10);
        uint256 until = now_() + 600;
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.freeze(D1, address(co), 1, l1(S1), until);
        // bound nowhere
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.freeze(D1, T, 1, l1(S1), until);
        // the first half alone
        vm.prank(T);
        co.bindWallet(address(0xF7), address(0));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.freeze(D1, T, 1, l1(S1), until);
        // a wallet's word for T that T never named
        vm.prank(address(0xF8));
        co.acceptFunding(T);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.freeze(D1, T, 1, l1(S1), until);
        // both halves: admitted
        vm.prank(address(0xF7));
        co.acceptFunding(T);
        vm.prank(A);
        book.freeze(D1, T, 1, l1(S1), until);
        (uint256 mine,) = heldBy(co, A, address(book));
        assertEq(mine, 1);
    }

    function test_freeze_refusesAnUntilNotAfterNow() public {
        approveBook(co, book, A, 10);
        vm.prank(A);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.freeze(D1, X, 1, l1(S1), now_());
        vm.prank(A);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.freeze(D1, X, 1, l1(S1), now_() - 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.freeze(D1, X, 1, l1(S1), 0);
        vm.prank(A);
        book.freeze(D1, X, 1, l1(S1), now_() + 1);
    }

    function test_freeze_refusesNoSeatsMoreThanTheUnheldAndBeyondTheAllowance() public {
        approveBook(co, book, A, 15); // an allowance above the seats
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.freeze(D1, X, 0, l1(S1), now_() + 600);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.freeze(D1, X, 11, l1(S1), now_() + 600);
        freezeAs(A, D1, X, 7, l1(S1), now_() + 600);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.freeze(D2, X, 4, l1(S1), now_() + 600); // 3 unheld are left
        freezeAs(A, D2, X, 3, l1(S1), now_() + 600);
        // beyond the allowance
        approveBook(co, book, B, 2);
        vm.prank(B);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.freeze(D1, X, 3, l1(S1), now_() + 600);
        // nothing given at all
        vm.prank(C);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.freeze(D1, X, 1, l1(S1), now_() + 600);
        // a third party freezes nothing of anyone's: it has no seats to give
        vm.prank(X);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.freeze(D1, Y, 1, l1(S1), now_() + 600);
    }

    // ---- held seats move for the book alone ----

    function test_heldSeats_moveForNoOneButTheBook() public {
        approveBook(co, book, A, 6);
        uint256 f = freezeAs(A, D1, X, 6, l1(S1), now_() + 600);
        // the holder itself
        uint256 snap = vm.snapshotState();
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 5);
        vm.prank(A);
        co.transferSeats(B, 4); // the unheld four go
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 1);
        assertEq(_seatsAt(A), 6);
        vm.revertToState(snap);
        // another operator, with an allowance of all ten
        vm.prank(A);
        co.approveSeats(OP, 10);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, Y, 5);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 5);
        vm.prank(OP);
        co.transferSeatsFrom(A, Y, 4);
        vm.revertToState(snap);
        // the book's own other entry: a sale into a standing bid
        uint256 bidId = placeBid(Y, 10, 10);
        vm.prank(A);
        co.approveSeats(address(book), 10);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.sell(address(tok), 10, 0, nobody(), one(bidId), OUT);
        vm.prank(A);
        book.sell(address(tok), 4, 0, nobody(), one(bidId), OUT);
        assertEq(_seatsAt(A), 6);
        vm.revertToState(snap);
        // the current key taking over the former key's seats
        address A2 = address(0xA2);
        putStub().handOn(A, A2);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 4);
        assertEq(_seatsAt(A2), 4);
        assertEq(_seatsAt(A), 6);
        // the receipt still sends the held six to the buyer, from the former key's name
        book.release(f, r1(k1, D1));
        assertEq(_seatsAt(X), 6);
        assertEq(_seatsAt(A), 0);
    }

    // ---- release and thaw ----

    function test_release_sendsToToAlone_throughTheLastSecond() public {
        approveBook(co, book, A, 6);
        uint256 until = now_() + 600;
        uint256 f = freezeAs(A, D1, X, 6, l2(S1, S2), until);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(f); // not yet: the last second is the buyer's
        vm.prank(T); // anyone carries the receipt
        vm.expectEmit(true, true, false, false, address(book));
        emit Released(f, D1);
        book.release(f, r2(k1, k2, D1));
        assertEq(_seatsAt(X), 6);
        assertEq(_seatsAt(A), 4);
        assertEq(_seatsAt(T), 0);
        (uint256 mine, uint256 all) = heldBy(co, A, address(book));
        assertEq(mine + all, 0);
        assertFalse(freezeV(book, f).live);
        // ended once
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(f, r2(k1, k2, D1));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(f);
        assertEq(_seatsAt(address(book)), 0);
    }

    function test_afterUntil_onlyThaw_andItReturnsToTheSeller() public {
        approveBook(co, book, A, 6);
        uint256 until = now_() + 600;
        uint256 f = freezeAs(A, D1, X, 6, l1(S1), until);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(f, r1(k1, D1));
        vm.prank(T);
        vm.expectEmit(true, true, false, false, address(book));
        emit Thawed(f, D1);
        book.thaw(f);
        assertEq(_seatsAt(A), 10);
        assertEq(_seatsAt(X), 0);
        (uint256 mine, uint256 all) = heldBy(co, A, address(book));
        assertEq(mine + all, 0);
        // the seats are the seller's to move again
        vm.prank(A);
        co.transferSeats(B, 10);
        // ended once
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(f);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(f, r1(k1, D1));
        assertEq(_seatsAt(address(book)), 0);
    }

    function test_aHoldThatNeverWas_isNotLive() public {
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(1, r1(k1, D1));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(7);
    }

    function test_theRecordOfAHold_answersWhatWasWritten() public {
        approveBook(co, book, A, 6);
        uint256 until = now_() + 777;
        vm.expectEmit(true, true, true, true, address(book));
        emit Frozen(1, D1, A, X, 5, until);
        uint256 f = freezeAs(A, D1, X, 5, l3(S1, S2, S3), until);
        assertEq(f, 1);
        assertEq(book.freezeCount(), 1);
        FreezeV memory v = freezeV(book, f);
        assertEq(v.seller, A);
        assertEq(v.to, X);
        assertEq(v.seats, 5);
        assertEq(v.deal, D1);
        assertEq(v.signers.length, 3);
        assertEq(v.signers[0], S1);
        assertEq(v.signers[1], S2);
        assertEq(v.signers[2], S3);
        assertEq(v.until, until);
        assertTrue(v.live);
    }

    // ---- the book holds no seat; heldSeats step by step ----

    function test_heldSeats_stepByStep_andTheBookNeverHoldsASeat() public {
        approveBook(co, book, A, 10);
        vm.prank(A);
        co.approveSeats(OP, 5);
        uint256 u = now_() + 600;
        uint256 f1 = freezeAs(A, D1, X, 3, l1(S1), u);
        _held(3, 3, 0);
        uint256 f2 = freezeAs(A, D2, Y, 2, l1(S2), u + 100);
        _held(5, 5, 0);
        assertEq(co.seatAllowance(A, address(book)), 5);
        vm.prank(OP);
        co.holdSeats(A, 1);
        _held(5, 6, 1);
        book.release(f1, r1(k1, D1));
        _held(2, 3, 1);
        assertEq(_seatsAt(A), 7);
        vm.warp(u + 101);
        book.thaw(f2);
        _held(0, 1, 1);
        assertEq(co.seatAllowance(A, address(book)), 5, "a thaw gives no allowance back");
        vm.prank(OP);
        co.releaseSeats(A, A, 1);
        _held(0, 0, 0);
        assertEq(_seatsAt(A), 7);
        assertEq(_seatsAt(X), 3);
        assertEq(_seatsAt(Y), 0);
    }

    function _held(uint256 book_, uint256 all, uint256 op) internal view {
        (uint256 mine, uint256 total) = heldBy(co, A, address(book));
        assertEq(mine, book_, "held by the book");
        assertEq(total, all, "held in all");
        (uint256 opMine, uint256 total2) = heldBy(co, A, OP);
        assertEq(opMine, op, "held by the other operator");
        assertEq(total2, all);
        assertEq(_seatsAt(address(book)), 0, "the book holds no seat");
        assertFalse(co.holds(address(book)));
    }

    // ---- the seller while its seats are held ----

    function test_whileHeld_theSellerGovernsEarnsAndContributesAsBefore() public {
        approveBook(co, book, A, 10);
        freezeAs(A, D1, X, 10, l1(S1), now_() + 30 * WINDOW); // every seat of A
        // it posts
        uint256 p1 = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        // it objects
        uint256 p2 = post(co, B, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        vm.prank(A);
        co.object(p2);
        assertTrue(stateOf(co, p2) == Chelek.State.Objected);
        // it affirms, and every seat affirming fires at once: a hold does not stop it
        vm.prank(A);
        co.affirm(p1);
        vm.prank(B);
        co.affirm(p1);
        vm.prank(C);
        co.affirm(p1);
        co.executeProposal(p1);
        assertTrue(stateOf(co, p1) == Chelek.State.Executed);
        // its held seats count toward a structural majority
        string[] memory tags = new string[](0);
        uint256 p3 = post(co, B, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0x3A3A), tags))));
        vm.prank(A);
        co.affirm(p3);
        vm.prank(C);
        co.affirm(p3); // 14 of 20, ten of them held
        warpPast(co, p3);
        co.executeProposal(p3);
        (bool active,,) = co.managerOf(address(0x3A3A));
        assertTrue(active);
        // it dismisses
        vm.prank(A);
        co.dismiss(address(0x3A3A));
        (active,,) = co.managerOf(address(0x3A3A));
        assertFalse(active);
        // it earns on every seat
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(FA), 1000);
        // it is drawn on for a contribution on every seat
        fund(FA, 50, address(co));
        fund(FB, 30, address(co));
        fund(FC, 20, address(co));
        uint256 p4;
        vm.prank(A);
        p4 = co.propose(0, noCalls(), address(tok), 5, noIssue(), keccak256("contribution"));
        vm.prank(A);
        co.affirm(p4);
        vm.prank(B);
        co.affirm(p4);
        vm.prank(C);
        co.affirm(p4);
        uint256 w0 = tok.balanceOf(co.wallet());
        co.executeProposal(p4);
        assertEq(tok.balanceOf(co.wallet()), w0 + 100);
        assertEq(tok.balanceOf(FA), 1000);
        // it sweeps
        ChelekWallet cw = ChelekWallet(co.wallet());
        vm.prank(A);
        cw.sweep(address(tok));
        assertEq(tok.balanceOf(co.wallet()), 0);
        // and the hold stands through all of it
        (uint256 mine, uint256 all) = heldBy(co, A, address(book));
        assertEq(mine, 10);
        assertEq(all, 10);
        assertEq(_seatsAt(A), 10);
    }
}
