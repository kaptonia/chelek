// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FUZZ seat, round 3: the tie of a hold to its lock, read where hold and
/// lock numbers part. `sellAcross` writes `_tied[freezeId] = lockId` in the
/// eleventh slot of the book's storage (slot 10, after `_sets`); `freeze`
/// writes nothing there; `_locks[0]` is never written, so the release of a
/// hold `freeze` made reads a lock that never stands. Here holds and locks
/// are made in an order that keeps their numbers apart (plain holds and a
/// subscription first), so a release that read the hold's own number, the
/// tie of another hold, or a lock beside its own would pay the wrong lock.
contract FK3Tied is AcrossBase {
    uint256 internal constant SLOT_LOCKS = 7;
    uint256 internal constant SLOT_FREEZES = 8;
    uint256 internal constant SLOT_SETS = 9;
    uint256 internal constant SLOT_TIED = 10;

    function setUp() public {
        setUpAcross();
    }

    function _tiedAt(uint256 fid) internal view returns (uint256) {
        return uint256(vm.load(address(book), keccak256(abi.encode(fid, SLOT_TIED))));
    }

    function _lockZeroIsBlank() internal view {
        bytes32 base = keccak256(abi.encode(uint256(0), SLOT_LOCKS));
        for (uint256 i = 0; i < 11; i++) {
            assertEq(vm.load(address(book), bytes32(uint256(base) + i)), bytes32(0), "_locks[0] written");
        }
        (,,,,,,, bool live,) = book.lockOf(0);
        assertFalse(live);
    }

    struct Course {
        uint256 plain1;
        uint256 plain2;
        uint256 subLock;
        bytes32 subDeal;
        bytes32 deal1;
        uint256 fid1;
        uint256 lid1;
        bytes32 deal2;
        uint256 fid2;
        uint256 lid2;
    }

    /// Two plain holds by B (holds 1 and 2), a subscription by Y (lock 1),
    /// then two sales across chains by A into X's bid (holds 3 and 4, locks
    /// 2 and 3), the first paid to OUT and the second to another payee.
    function _course() internal returns (Course memory c) {
        approveBook(co, book, B, 2);
        c.plain1 = freezeAs(B, keccak256("plain one"), X, 1, l1(S2), now_() + WINDOW);
        c.plain2 = freezeAs(B, keccak256("plain two"), Y, 1, l1(S2), now_() + WINDOW);
        (c.subDeal, c.subLock) = subscribeAs(Y, 500, l1(S3), now_() + 2 * WINDOW);
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 5);
        (c.deal1, c.fid1, c.lid1) = sellAcrossAs(A, bidId, 2, OUT);
        (c.deal2, c.fid2, c.lid2) = sellAcrossAs(A, bidId, 3, address(0x7779));
        assertEq(c.plain1, 1);
        assertEq(c.plain2, 2);
        assertEq(c.subLock, 1);
        assertEq(c.fid1, 3);
        assertEq(c.lid1, 2);
        assertEq(c.fid2, 4);
        assertEq(c.lid2, 3);
    }

    function test_fk3_theTieSitsInSlot10_byTheHold_andFreezeWritesNone() public {
        Course memory c = _course();
        assertEq(_tiedAt(c.plain1), 0);
        assertEq(_tiedAt(c.plain2), 0);
        assertEq(_tiedAt(c.fid1), c.lid1);
        assertEq(_tiedAt(c.fid2), c.lid2);
        // nothing written by a lock's number
        assertEq(_tiedAt(c.subLock), 0, "slot of hold 1 is a plain hold's");
        for (uint256 k = 5; k < 9; k++) {
            assertEq(_tiedAt(k), 0);
        }
        _lockZeroIsBlank();
    }

    function test_fk3_eachReleasePaysItsOwnLock_whereTheNumbersPart() public {
        Course memory c = _course();
        uint256 out0 = tok.balanceOf(OUT);
        uint256 w0 = tok.balanceOf(address(0x7779));
        uint256 wal0 = tok.balanceOf(co.wallet());
        uint256 b0 = tok.balanceOf(address(book));
        // the plain holds pay nothing, though locks 1 and 2 stand
        book.release(c.plain2, r1(k2, keccak256("plain two")));
        book.release(c.plain1, r1(k2, keccak256("plain one")));
        assertEq(tok.balanceOf(address(book)), b0, "a plain hold paid");
        assertTrue(lockV(book, c.subLock).live);
        assertTrue(lockV(book, c.lid1).live);
        assertTrue(lockV(book, c.lid2).live);
        // the second sale first: it pays lock 3 alone, to its payee
        book.release(c.fid2, r1(k1, c.deal2));
        assertEq(tok.balanceOf(address(0x7779)) - w0, 300);
        assertEq(tok.balanceOf(OUT), out0);
        assertTrue(lockV(book, c.lid1).live, "lock 2 untouched");
        assertTrue(lockV(book, c.subLock).live, "the subscription untouched");
        assertFalse(lockV(book, c.lid2).live);
        // then the first: lock 2, to OUT
        book.release(c.fid1, r1(k1, c.deal1));
        assertEq(tok.balanceOf(OUT) - out0, 200);
        assertFalse(lockV(book, c.lid1).live);
        assertTrue(lockV(book, c.subLock).live, "the subscription untouched");
        assertEq(tok.balanceOf(co.wallet()), wal0);
        assertEq(tok.balanceOf(address(book)), b0 - 500, "the book paid the two sales and nothing more");
        assertEq(co.seatsOf(X), 5 + 1);
        // the subscription still collects whole
        book.collect(c.subLock, r1(k3, c.subDeal));
        assertEq(tok.balanceOf(co.wallet()) - wal0, 500);
        assertEq(tok.balanceOf(address(book)), 0);
        _lockZeroIsBlank();
    }

    /// A lock made after a sale does not ride on that sale's release.
    function test_fk3_aLockMadeAfter_isNotPaidByTheRelease() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        (, uint256 later) = subscribeAs(Y, 700, l1(S3), now_() + WINDOW);
        assertEq(later, lid + 1);
        uint256 b0 = tok.balanceOf(address(book));
        book.release(fid, r1(k1, deal));
        assertEq(b0 - tok.balanceOf(address(book)), 200);
        assertTrue(lockV(book, later).live);
    }

    /// The hold thaws after `until` and pays nothing; the lock returns to the
    /// payer by `unlock` alone; neither touches the other.
    function test_fk3_thawPaysNothing_unlockMovesNoSeat() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        uint256 until = now_() + WINDOW;
        (, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        vm.warp(until + 1);
        uint256 b0 = tok.balanceOf(address(book));
        book.thaw(fid);
        assertEq(tok.balanceOf(address(book)), b0, "the thaw paid");
        assertTrue(lockV(book, lid).live);
        uint256 x0 = tok.balanceOf(X);
        book.unlock(lid);
        assertEq(tok.balanceOf(X) - x0, 200);
        assertEq(co.seatsOf(A), 10);
        (, uint256 held) = co.heldSeats(A, address(book));
        assertEq(held, 0);
    }

    /// Every release pays exactly the lock its sale made, whatever came
    /// before: a random count of plain holds and subscriptions, then a
    /// sale, then more of both, then the release.
    function testFuzz_fk3_theTiePicksItsLock(uint8 before, uint8 afterward, uint256 n) public {
        before = uint8(bound(before, 0, 6));
        afterward = uint8(bound(afterward, 0, 6));
        n = bound(n, 1, 5);
        approveBook(co, book, B, 6);
        for (uint256 i = 0; i < before; i++) {
            if (i % 2 == 0) freezeAs(B, keccak256(abi.encode("p", i)), X, 1, l1(S2), now_() + WINDOW);
            else subscribeAs(Y, 10 + i, l1(S3), now_() + WINDOW);
        }
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, n);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, n, OUT);
        for (uint256 i = 0; i < afterward; i++) {
            if (i % 2 == 1 && co.seatsOf(B) > 3) freezeAs(B, keccak256(abi.encode("q", i)), X, 1, l1(S2), now_() + WINDOW);
            else subscribeAs(Y, 20 + i, l1(S3), now_() + WINDOW);
        }
        uint256 nl = book.lockCount();
        bool[] memory liveBefore = new bool[](nl + 1);
        for (uint256 l = 1; l <= nl; l++) {
            liveBefore[l] = lockV(book, l).live;
        }
        uint256 b0 = tok.balanceOf(address(book));
        uint256 out0 = tok.balanceOf(OUT);
        book.release(fid, r1(k1, deal));
        assertEq(b0 - tok.balanceOf(address(book)), 100 * n);
        assertEq(tok.balanceOf(OUT) - out0, 100 * n);
        for (uint256 l = 1; l <= nl; l++) {
            assertEq(lockV(book, l).live, l == lid ? false : liveBefore[l]);
        }
        assertEq(_tiedAt(fid), lid);
        _lockZeroIsBlank();
    }
}
