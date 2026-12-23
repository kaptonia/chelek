// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A bid with no signers names `posted`, the most proposals the company may
/// have posted when it is sold into: it is placed only while the company's
/// proposal count is at most `posted`, filled only while it still is, and
/// free before `until` once the count is past it. A bid with signers names
/// no count (zero) and reads none.
contract R1Posted is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    /// One proposal more, posted by A and never executed.
    function _postOne() internal returns (uint256 pid) {
        pid = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", address(co))));
    }

    // ------------------------------------------------------------------
    // placing
    // ------------------------------------------------------------------

    function test_bid_countEqualToPosted_placed_andPostedRecorded() public {
        _postOne();
        _postOne();
        uint256 pc = co.proposalCount();
        uint256 until = now_() + 1 days;
        vm.recordLogs();
        uint256 id = bidAsP(X, P, 2, until, pc);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        BidV memory b = bidV(book, id);
        assertEq(b.posted, pc);
        assertEq(b.bidder, X);
        assertEq(b.seats, 2);
        assertEq(book.signersOf(id).length, 0);
        bool seen;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(book) && logs[i].topics[0] == BidPlaced.selector) {
                assertEq(logs[i].data, abi.encode(address(tok), P, uint256(2), X, until));
                seen = true;
            }
        }
        assertTrue(seen, "BidPlaced");
    }

    function test_bid_countBelowPosted_placed() public {
        uint256 pc = co.proposalCount();
        uint256 id = bidAsP(X, P, 1, now_() + 1 days, pc + 5);
        assertEq(bidV(book, id).posted, pc + 5);
        uint256 any = bidAsP(Y, P, 1, now_() + 1 days, type(uint256).max);
        assertEq(bidV(book, any).posted, type(uint256).max);
    }

    function test_bid_countAbovePosted_refusedBadBid_nothingPulled() public {
        _postOne();
        uint256 pc = co.proposalCount();
        uint256 x0 = bal(X);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), P, 1, X, now_() + 1 days, pc - 1);
        assertEq(bal(X), x0);
        assertEq(book.bidCount(), 0);
    }

    /// The count is read after the caller's key, admission and payer: those
    /// refusals come first.
    function test_bid_refusalOrder_keyAdmissionPayerBeforeTheCount() public {
        _postOne();
        vm.prank(T);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.bid(address(tok), P, 1, T, now_() + 1 days, 0);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), P, 1, Y, now_() + 1 days, 0);
    }

    // ------------------------------------------------------------------
    // selling
    // ------------------------------------------------------------------

    function test_sell_countEqualToPosted_fills() public {
        uint256 pc = co.proposalCount();
        uint256 id = bidAsP(X, P, 2, now_() + 1 days, pc + 1);
        _postOne(); // the count reaches posted exactly
        assertEq(co.proposalCount(), pc + 1);
        (uint256 sold, uint256 proceeds) = sellAs(C, 2, one(id));
        assertEq(sold, 2);
        assertEq(proceeds, 2 * P);
        assertEq(co.seatsOf(X), 2);
    }

    function test_sell_countOnePastPosted_passedOver() public {
        uint256 pc = co.proposalCount();
        uint256 id = bidAsP(X, P, 2, now_() + 1 days, pc + 1);
        _postOne();
        _postOne(); // one past
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(id), OUT);
        assertEq(bidV(book, id).seats, 2, "untouched");
    }

    /// Among candidates, those naming a count at or above the company's
    /// fill and those below it are passed over, in the order given.
    function test_sell_mixedCandidates_onlyThoseNamingEnoughFill() public {
        uint256 pc = co.proposalCount();
        uint256 a = bidAsP(X, P, 1, now_() + 1 days, pc); // void after one proposal
        uint256 b = bidAsP(Y, P, 1, now_() + 1 days, pc + 1); // stands
        uint256 c = bidAsP(Z, P, 1, now_() + 1 days, type(uint256).max); // stands
        _postOne();
        uint256[] memory ids = new uint256[](3);
        ids[0] = a;
        ids[1] = b;
        ids[2] = c;
        (uint256 sold,) = sellAs(C, 3, ids);
        assertEq(sold, 2);
        assertEq(co.seatsOf(X), 0);
        assertEq(co.seatsOf(Y), 1);
        assertEq(co.seatsOf(Z), 1);
        assertEq(bidV(book, a).seats, 1);
    }

    // ------------------------------------------------------------------
    // withdrawing
    // ------------------------------------------------------------------

    function test_withdraw_beforeTheCountPasses_NotWithdrawable_rightAfter_returned() public {
        uint256 pc = co.proposalCount();
        uint256 id = bidAsP(X, P, 3, now_() + 1 days, pc + 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        _postOne(); // equal: still standing
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        _postOne(); // past
        uint256 x0 = bal(X);
        vm.expectEmit(true, true, false, true, address(book));
        emit Withdrawn(id, X, 3 * P);
        vm.prank(T);
        book.withdraw(id);
        assertEq(bal(X), x0 + 3 * P);
        assertEq(bidV(book, id).bidder, address(0));
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
    }

    function test_withdraw_partlyFilledVoidBid_returnsTheRest() public {
        uint256 id = bidAs(X, P, 3, now_() + 1 days);
        sellAs(C, 1, one(id));
        _postOne();
        uint256 x0 = bal(X);
        book.withdraw(id);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(bal(address(book)), 0);
    }

    function test_withdraw_wideCount_waitsItsTerm() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAsP(X, P, 1, until, type(uint256).max);
        for (uint256 i = 0; i < 5; i++) {
            _postOne();
        }
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(until + 1);
        book.withdraw(id);
    }

    // ------------------------------------------------------------------
    // bids with signers read no count
    // ------------------------------------------------------------------

    function test_bidAcross_recordsZero_noProposalTouchesIt_sellAcrossTakesIt() public {
        _postOne();
        uint256 until = now_() + 2 days;
        uint256 id = bidAcrossAs(Y, P, 3, l1(S1), until);
        assertEq(bidV(book, id).posted, 0, "names no count");
        assertGt(co.proposalCount(), 0);
        for (uint256 i = 0; i < 3; i++) {
            _postOne();
        }
        growBy(co, A);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // `sell` never takes it, whatever the count
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        (bytes32 deal, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, until);
        assertEq(termsV(book, lockId).posted, 0);
        _postOne();
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(Y), 2);
        assertEq(bal(OUT), 2 * P);
        vm.warp(until + 1);
        uint256 y0 = bal(Y);
        book.withdraw(id);
        assertEq(bal(Y), y0 + P);
    }

    /// A sale's lock reads no count: posted proposals neither unlock it early
    /// nor stop its release.
    function test_saleLock_proposalsNeitherUnlockNorStopIt() public {
        uint256 until = now_() + 2 days;
        uint256 id = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 deal, uint256 fid, uint256 lockId) = sellAcrossAs(C, id, 2, until);
        _postOne();
        _postOne();
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        book.release(fid, r1(k1, deal));
        assertTrue(lockV(book, lockId).paid);
    }
}
