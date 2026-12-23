// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// ADV k1: "only the current key" (revision s1.1 (1) to (3), s1.2.1;
/// standard document s8 Keys; book document s2), each sentence as a target,
/// against the family's own succession book at its address. Every step of
/// every scenario below is taken by a key AFTER its retirement (the
/// declaration and the accession both landed); what the key left behind
/// while in office (a bid, a lock, a stake, a binding) is only read.
contract AdvK1Keys is AcrossBase {
    address internal A2 = address(0xA2A2);
    address internal X2 = address(0xC2C2);
    GaleedSuccessionBook internal fam;

    function setUp() public {
        setUpAcross();
        fam = putFamily();
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        give(tok, A, address(book), 1e24); // A bids too, from its own address
    }

    // ---- "a key that has been replaced does nothing at a book" ----

    function test_advk1_retiredHolder_refusedAtEveryCompanyEntryThatReadsItsCaller() public {
        uint256 pid = post(co, B, oneCall(address(tok), abi.encodeWithSignature("totalSupply()")));
        handOnFamily(A, A2); // A retired: every call below is A's, after the accession
        bytes[] memory calls = new bytes[](14);
        calls[0] = abi.encodeCall(Chelek.propose, (0, oneCall(address(tok), hex"18160ddd"), address(0), 0, noIssue(), bytes32(0)));
        calls[1] = abi.encodeCall(Chelek.object, (pid));
        calls[2] = abi.encodeCall(Chelek.objectUpstream, (address(co), pid, new address[](0)));
        calls[3] = abi.encodeCall(Chelek.affirm, (pid));
        calls[4] = abi.encodeCall(Chelek.consentIssue, (pid));
        calls[5] = abi.encodeCall(Chelek.dismiss, (B));
        calls[6] = abi.encodeCall(Chelek.bindWallet, (A, A));
        calls[7] = abi.encodeCall(Chelek.acceptFunding, (A));
        calls[8] = abi.encodeCall(Chelek.transferSeats, (X, 1));
        calls[9] = abi.encodeCall(Chelek.approveSeats, (X, 1));
        calls[10] = abi.encodeCall(Chelek.transferSeatsFrom, (A, X, 1));
        calls[11] = abi.encodeCall(Chelek.holdSeats, (A, 1));
        calls[12] = abi.encodeCall(Chelek.releaseSeats, (A, X, 1));
        calls[13] = abi.encodeCall(Chelek.transferSeatsFrom, (A, A, 1));
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(A);
            (bool ok, bytes memory ret) = address(co).call(calls[i]);
            assertFalse(ok, vm.toString(i));
            assertEq(bytes4(ret), Chelek.NotCurrent.selector, vm.toString(i));
        }
        assertEq(co.seatsOf(A), 10, "nothing moved");
        (uint256 heldAll,) = co.heldSeats(A, address(book));
        assertEq(heldAll, 0);
    }

    function test_advk1_retiredHolder_refusedAtEveryBookEntryThatReadsItsCaller() public {
        uint256 standing = placeBid(X, 7, 3);
        uint256 xAcross = bidAcrossAs(X, 9, 2, l1(S2), 600);
        handOnFamily(A, A2);
        bytes[] memory calls = new bytes[](7);
        calls[0] = abi.encodeCall(ChelekBook.bid, (address(tok), 10, 1, A, vm.getBlockTimestamp() + LIFE, postedOf(book)));
        calls[1] = abi.encodeCall(ChelekBook.bidAcross, (address(tok), 10, 1, A, l1(S1), vm.getBlockTimestamp() + 600));
        calls[2] = abi.encodeCall(ChelekBook.sell, (address(tok), 1, 0, nobody(), one(standing), A));
        calls[3] = abi.encodeCall(ChelekBook.sellAcross, (xAcross, 1, A, now_() + 600));
        calls[4] = abi.encodeCall(ChelekBook.freeze, (keccak256("d"), X, 1, l1(S1), now_() + 100));
        calls[5] = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 10, 1, A, l1(S1), now_() + 100));
        calls[6] = abi.encodeCall(ChelekBook.subscribe, (address(tok), 10, 1, A, now_() + 100, postedOf(book) + 1));
        for (uint256 i = 0; i < calls.length; i++) {
            vm.prank(A);
            (bool ok, bytes memory ret) = address(book).call(calls[i]);
            assertFalse(ok, vm.toString(i));
            assertEq(bytes4(ret), ChelekBook.NotCurrent.selector, vm.toString(i));
        }
        // the seat allowance A left serves no sale of A's: the book moves the caller's seats alone
        assertEq(co.seatAllowance(A, address(book)), 10);
        vm.prank(A2);
        vm.expectRevert(); // A2 holds nothing yet
        book.sell(address(tok), 1, 0, nobody(), one(standing), A2);
        assertEq(co.seatsOf(A), 10);
    }

    // ---- "money that goes back goes to the current key; what a former key bound receives nothing" ----

    function test_advk1_retiredPayer_everyReturnAndEveryClaimReachesTheCurrentKeyAlone() public {
        // in office: A bids and subscribes; A is bound to FA
        vm.prank(A);
        uint256 plain = book.bid(address(tok), 10, 2, A, now_() + 300, postedOf(book));
        vm.prank(A);
        (, uint256 lid) = book.subscribeAcross(address(tok), 500, 1, A, l1(S1), now_() + 600);
        // revenue booked to A's seats
        tok.mint(co.ledger(), 2000);
        co.book(address(tok));
        handOnFamily(A, A2); // retired
        uint256 a0 = tok.balanceOf(A);
        uint256 fa0 = tok.balanceOf(FA);
        // the bid's time over, anyone withdraws it to the current key
        vm.warp(now_() + 301);
        book.withdraw(plain);
        assertEq(tok.balanceOf(A2), 20, "the bid back to the current key");
        // the lock lapses and goes back to the current key
        vm.warp(now_() + 300);
        book.unlock(lid);
        assertEq(tok.balanceOf(A2), 520);
        // A's share of the booked revenue, claimed by a stranger for the former key
        vm.prank(T);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(A2), 520 + 1000, "half the arrival: 10 of 20 seats, at the current key's own address");
        assertEq(tok.balanceOf(A), a0, "the former key received nothing");
        assertEq(tok.balanceOf(FA), fa0, "the address the former key bound received nothing");
    }

    // ---- the read of the current key starved of gas ----

    /// `_ask` reads a failed call as "no book". A caller that sets the gas so
    /// that the read of the succession book runs dry while the entry itself
    /// goes on would be admitted as its own current key. Under EIP-150 the
    /// entry keeps a 64th of what it forwarded, and the family's `current`
    /// needs about 5 k, so the entry keeps under 90 gas when the read runs
    /// dry: never enough to finish. Swept over every 37th gas from 2,000 to
    /// 160,000, with the book and the company made cold before every try as a
    /// fresh transaction finds them.
    function test_advk1_aStarvedRead_neverAdmitsAFormerKey_transferSeats() public {
        handOnFamily(A, A2);
        uint256 wins;
        for (uint256 g = 2000; g < 160_000; g += 37) {
            vm.cool(SUCCESSION);
            vm.cool(address(co));
            vm.prank(A);
            (bool ok,) = address(co).call{gas: g}(abi.encodeCall(Chelek.transferSeats, (X, 1)));
            if (ok) wins++;
        }
        assertEq(wins, 0);
        assertEq(co.seatsOf(A), 10);
    }

    function test_advk1_aStarvedRead_neverAdmitsAFormerKey_bid() public {
        handOnFamily(A, A2);
        uint256 until = vm.getBlockTimestamp() + LIFE;
        uint256 wins;
        for (uint256 g = 2000; g < 120_000; g += 37) {
            vm.cool(SUCCESSION);
            vm.cool(address(book));
            vm.cool(address(bookLogic));
            vm.prank(A);
            (bool ok,) = address(book).call{gas: g}(abi.encodeCall(ChelekBook.bid, (address(tok), 10, 2, A, until, postedOf(book))));
            if (ok) wins++;
        }
        assertEq(wins, 0);
        assertEq(book.bidCount(), 0);
    }

    /// A starved read in an entry anyone may call would send the money to the
    /// former key. Every gas that lets the withdrawal through pays the current key.
    function test_advk1_aStarvedRead_neverPaysAFormerKey_withdrawAndUnlockAndClaim() public {
        vm.prank(A);
        uint256 plain = book.bid(address(tok), 10, 2, A, now_() + 300, postedOf(book));
        vm.prank(A);
        (, uint256 lid) = book.subscribeAcross(address(tok), 500, 1, A, l1(S1), now_() + 600);
        tok.mint(co.ledger(), 2000);
        co.book(address(tok));
        handOnFamily(A, A2);
        vm.warp(now_() + 601);
        uint256 a0 = tok.balanceOf(A);
        uint256 fa0 = tok.balanceOf(FA);
        uint256 paid;
        bytes[3] memory data = [
            abi.encodeCall(ChelekBook.withdraw, (plain)),
            abi.encodeCall(ChelekBook.unlock, (lid)),
            abi.encodeWithSignature("withdrawFor(address,address)", A, address(tok))
        ];
        address[3] memory at = [address(book), address(book), address(co)];
        for (uint256 k = 0; k < 3; k++) {
            for (uint256 g = 5000; g < 260_000; g += 101) {
                uint256 snap = vm.snapshotState();
                vm.cool(SUCCESSION);
                vm.cool(address(book));
                vm.cool(address(co));
                vm.cool(address(tok));
                vm.cool(co.ledger());
                vm.prank(T);
                (bool ok,) = at[k].call{gas: g}(data[k]);
                if (ok) {
                    paid++;
                    assertEq(tok.balanceOf(A), a0, "never the former key");
                    assertEq(tok.balanceOf(FA), fa0, "never the former key's binding");
                    assertGt(tok.balanceOf(A2), 0, "the current key");
                }
                vm.revertToStateAndDelete(snap);
            }
        }
        assertGt(paid, 0, "the sweep reached gas enough to pay");
    }

    // ---- "the allowance-free move is one move" ----

    function test_advk1_onlyTheCurrentKeyGathers_andOnlyIntoItsOwnName() public {
        handOnFamily(A, A2);
        // the current key cannot send a former key's seats to anyone else without an allowance
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, X, 1);
        // nobody else gathers them: an outsider naming itself as `to`
        vm.prank(X);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, X, 1);
        // a key that later joins the record by its own accession is the current key; the earlier current key is not
        handOnFamily(A2, X2);
        vm.prank(A2);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(A, A2, 1);
        vm.prank(X2);
        co.transferSeatsFrom(A, X2, 10);
        assertEq(co.seatsOf(X2), 10);
        // an unrelated outsider declaring towards a holder changes nothing for that holder
        vm.prank(T);
        fam.declare(B);
        vm.prank(B);
        co.transferSeats(C, 1);
        assertEq(co.seatsOf(C), 5);
    }
}
