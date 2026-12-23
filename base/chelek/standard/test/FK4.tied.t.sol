// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// Reads, from inside a pull, the lock the book is making.
contract FK4Peeker {
    ChelekBook public book;
    uint256 public seenSigners = type(uint256).max;
    address public seenPayee;
    bool public seenLive;
    uint256 public peeks;

    function setBook(ChelekBook b) external {
        book = b;
    }

    function peek() external {
        if (address(book) == address(0)) return;
        uint256 l = book.lockCount();
        if (l == 0) return;
        peeks++;
        (,,, address payee,, address[] memory signers,, bool live,) = book.lockOf(l);
        seenSigners = signers.length;
        seenPayee = payee;
        seenLive = live;
    }
}

/// A token that calls the peeker after every pull.
contract FK4PeekTok is MockERC20 {
    FK4Peeker public peeker;

    constructor(FK4Peeker p) {
        peeker = p;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        peeker.peek();
        return true;
    }
}

/// FUZZ seat, round 4: the round-3 sale lock written by hand, every way the
/// new lines can part from their reading. A lock is made with no signers;
/// a subscription writes its own list before it pulls; `sellAcross` ties
/// the hold it is about to make to its lock before the company is called;
/// a sale's lock and its hold share one `until`, so at that second the
/// lock still stands and from the next the exits open together; `collect`
/// answers NotLive, TooLate and BadReceipt in that order.
contract FK4Tied is AcrossBase {
    address internal OUT2 = address(0x7778);
    address internal OUT3 = address(0x7779);

    function setUp() public {
        setUpAcross();
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    // ------------------------------------------------------------------
    // the order of collect's refusals
    // ------------------------------------------------------------------

    /// An ended lock answers NotLive before, at and after its until.
    function test_fk4_anEndedLock_answersNotLive_evenPastUntil() public {
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 500, l1(S1), now_() + 100);
        book.collect(sl, r1(k1, sd));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(sl, r1(k1, sd));
        vm.warp(now_() + 101);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(sl, r1(k1, sd));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(sl);

        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), 100);
        approveBook(co, book, A, 2);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(now_() + 101);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
    }

    /// A sale's standing lock: BadReceipt through until whatever is offered, TooLate after.
    function test_fk4_aSalesLock_badReceiptThenTooLate() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l2(S1, S2), 100);
        approveBook(co, book, A, 2);
        uint256 until = now_() + 100;
        (bytes32 deal,, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r2(k1, k2, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(until);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, new bytes[](0));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, new bytes[](0));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r2(k1, k2, deal));
    }

    // ------------------------------------------------------------------
    // one until for the lock and its hold
    // ------------------------------------------------------------------

    /// At the hold's last second the lock stands: unlock is too early and the release pays.
    function test_fk4_atTheLastSecond_theLockStands_andTheReleasePays() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), 100);
        approveBook(co, book, A, 2);
        uint256 until = now_() + 100;
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        assertEq(lockV(book, lid).until, until, "the lock's until");
        assertEq(freezeV(book, fid).until, until, "the hold's until");
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        uint256 out0 = tok.balanceOf(OUT);
        uint256 x0 = tok.balanceOf(X);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), out0 + 200, "paid at the last second");
        assertEq(tok.balanceOf(X), x0, "nothing back to the buyer");
        assertEq(co.seatsOf(X), 2);
        assertFalse(lockV(book, lid).live);
    }

    /// From the next second the release is too late and both exits open at once.
    function test_fk4_theNextSecond_bothExitsOpen_andTheReleaseIsLate() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), 100);
        approveBook(co, book, A, 2);
        uint256 until = now_() + 100;
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 2, OUT);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        uint256 x0 = tok.balanceOf(X);
        book.unlock(lid);
        assertEq(tok.balanceOf(X), x0 + 200, "the price back to the buyer");
        book.thaw(fid);
        (uint256 mine,) = heldBy(co, A, address(book));
        assertEq(mine, 0, "the seats free again");
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // a subscription's list, written before the pull
    // ------------------------------------------------------------------

    function test_fk4_theSubscriptionsListStands_duringItsPull() public {
        FK4Peeker p = new FK4Peeker();
        FK4PeekTok pt = new FK4PeekTok(p);
        pt.mint(Y, 1e9);
        vm.prank(Y);
        pt.approve(address(book), type(uint256).max);
        p.setBook(book);
        vm.prank(Y);
        (, uint256 lid) = book.subscribeAcross(address(pt), 1000, 1, Y, l3(S1, S2, S3), now_() + 100);
        assertEq(p.peeks(), 1, "the pull peeked once");
        assertEq(p.seenSigners(), 3, "the list stood when the money came");
        assertTrue(p.seenLive());
        assertEq(p.seenPayee(), co.wallet());
        assertEq(lockV(book, lid).signers.length, 3);
    }

    /// Each subscription's lock names its own list, whatever lists stand around it.
    function test_fk4_eachSubscriptionNamesItsOwnList() public {
        uint256 b1 = bidAcrossAs(X, 100, 5, l1(S3), 100); // a list before
        (bytes32 d1, uint256 a) = subscribeAs(Y, 500, l1(S1), now_() + 100);
        bidAcrossAs(Z, 100, 5, l2(S3, S1), 100); // a list between
        (bytes32 d2, uint256 b) = subscribeAs(W, 700, l2(S2, S3), now_() + 100);
        bidAcrossAs(X, 100, 1, l3(S1, S2, S3), 100); // a list after
        assertEq(lockV(book, a).signers, l1(S1));
        assertEq(lockV(book, b).signers, l2(S2, S3));
        // and a sale between them names none
        approveBook(co, book, A, 1);
        (,, uint256 lid) = sellAcrossAs(A, b1, 1, OUT);
        assertEq(lockV(book, lid).signers.length, 0, "a sale's lock names no signers");
        assertEq(lockV(book, a).signers, l1(S1));
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(a, r1(k1, d1));
        book.collect(b, r2(k2, k3, d2));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1200);
    }

    // ------------------------------------------------------------------
    // the tie, interleaved
    // ------------------------------------------------------------------

    struct Made {
        bytes32 deal;
        uint256 fid;
        uint256 lid;
    }

    /// Plain holds and sales made in turn, two sales from one bid among them:
    /// the plain releases pay nothing, and each sale's release pays its own
    /// lock to its own payee, whatever order they come in.
    function test_fk4_interleaved_eachReleasePaysItsOwnLock() public {
        uint256 bx = bidAcrossAs(X, 100, 5, l1(S1), 1000);
        uint256 bz = bidAcrossAs(Z, 300, 2, l2(S2, S1), 1000);
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        uint256 f0 = freezeAs(B, keccak256("p0"), W, 1, l1(S3), now_() + 1000);
        Made memory s1;
        (s1.deal, s1.fid, s1.lid) = sellAcrossAs(A, bx, 2, OUT);
        uint256 f1 = freezeAs(A, s1.deal, X, 1, l1(S1), now_() + 1000); // under the first sale's deal and signers
        Made memory s2;
        (s2.deal, s2.fid, s2.lid) = sellAcrossAs(B, bz, 1, OUT2);
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 999, l1(S3), now_() + 1000);
        Made memory s3;
        (s3.deal, s3.fid, s3.lid) = sellAcrossAs(A, bx, 3, OUT3);
        uint256 f2 = freezeAs(B, keccak256("p2"), Y, 1, l1(S2), now_() + 1000);
        assertEq(f0, 1);
        assertEq(s1.fid, 2);
        assertEq(f1, 3);
        assertEq(s2.fid, 4);
        assertEq(s3.fid, 5);
        assertEq(f2, 6);
        assertEq(s1.lid, 1);
        assertEq(s2.lid, 2);
        assertEq(sl, 3);
        assertEq(s3.lid, 4);

        uint256 b0 = _bal();
        book.release(f2, r1(k2, keccak256("p2")));
        book.release(f1, r1(k1, s1.deal));
        book.release(f0, r1(k3, keccak256("p0")));
        assertEq(_bal(), b0, "plain releases pay nothing");
        assertTrue(lockV(book, s1.lid).live && lockV(book, s2.lid).live && lockV(book, s3.lid).live && lockV(book, sl).live);

        book.release(s3.fid, r1(k1, s3.deal));
        assertEq(tok.balanceOf(OUT3), 300, "the third sale pays its payee");
        assertFalse(lockV(book, s3.lid).live);
        assertTrue(lockV(book, s1.lid).live && lockV(book, s2.lid).live && lockV(book, sl).live);
        book.release(s1.fid, r1(k1, s1.deal));
        assertEq(tok.balanceOf(OUT), 200, "the first sale pays its payee");
        book.release(s2.fid, r2(k2, k1, s2.deal));
        assertEq(tok.balanceOf(OUT2), 300, "the second sale pays its payee");
        assertEq(_bal(), b0 - 800);
        assertTrue(lockV(book, sl).live, "the subscription untouched");
        book.collect(sl, r1(k3, sd));
        assertEq(_bal(), b0 - 1799);
        assertEq(co.seatsOf(X), 5 + 1);
        assertEq(co.seatsOf(Z), 1);
    }

    /// A sale that reverts leaves no tie: the hold made next by `freeze`
    /// takes the number it would have had and pays nothing, and the next sale
    /// ties its own.
    function test_fk4_aRevertedSale_leavesNoTie() public {
        uint256 bx = bidAcrossAs(X, 100, 5, l1(S1), 1000);
        // no allowance: the company refuses the hold and the whole sale reverts
        vm.prank(A);
        vm.expectRevert();
        book.sellAcross(bx, 2, OUT, untilOfBid(book, bx));
        assertEq(book.freezeCount(), 0);
        assertEq(book.lockCount(), 0);
        approveBook(co, book, B, 1);
        bytes32 pd = keccak256("plain");
        uint256 f1 = freezeAs(B, pd, Y, 1, l1(S1), now_() + 1000);
        assertEq(f1, 1, "the plain hold takes the number");
        uint256 b0 = _bal();
        book.release(f1, r1(k1, pd));
        assertEq(_bal(), b0, "the plain hold pays nothing");
        approveBook(co, book, A, 2);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bx, 2, OUT);
        assertEq(fid, 2);
        assertEq(lid, 1);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
        assertFalse(lockV(book, lid).live);
    }

    /// Plain holds made after a sale, under any deal, never reach its lock;
    /// the sale's own release still pays it.
    function test_fk4_holdsAfterASale_neverReachItsLock() public {
        uint256 bx = bidAcrossAs(X, 100, 5, l1(S1), 1000);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bx, 2, OUT);
        approveBook(co, book, B, 6);
        uint256 g1 = freezeAs(B, deal, X, 1, l1(S1), now_() + 1000);
        uint256 g2 = freezeAs(B, keccak256("x"), Y, 1, l1(S2), now_() + 1000);
        uint256 g3 = freezeAs(B, deal, X, 1, l1(S1), now_() + 10);
        assertEq(g1, fid + 1);
        book.release(g1, r1(k1, deal));
        book.release(g2, r1(k2, keccak256("x")));
        book.release(g3, r1(k1, deal));
        assertTrue(lockV(book, lid).live, "the sale's lock still stands");
        assertEq(tok.balanceOf(OUT), 0);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
    }

    /// Random turns of the three makers, then every release and collect:
    /// every sale pays its own payee its own price, no plain hold pays, and
    /// every subscription still stands for its own receipt.
    function testFuzz_fk4_tiesInAnyOrder(uint256 seed) public {
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        approveBook(co, book, C, 4);
        uint256 bx = bidAcrossAs(X, 7, 20, l1(S1), 1000);
        uint256 by = bidAcrossAs(Y, 11, 20, l2(S2, S3), 1000);
        uint256 steps = 4 + seed % 9;
        bytes32[] memory deals = new bytes32[](steps);
        uint256[] memory ids = new uint256[](steps);
        uint256[] memory locks = new uint256[](steps);
        uint8[] memory kind = new uint8[](steps);
        address[] memory payee = new address[](steps);
        uint256[] memory price = new uint256[](steps);
        address[3] memory sellers = [A, B, C];
        address[3] memory outs = [OUT, OUT2, OUT3];
        for (uint256 i = 0; i < steps; i++) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            kind[i] = uint8(r % 3);
            address s = sellers[(r >> 8) % 3];
            if (co.seatsOf(s) - _held(s) == 0) s = sellers[((r >> 8) + 1) % 3];
            if (co.seatsOf(s) - _held(s) == 0) s = sellers[((r >> 8) + 2) % 3];
            if (co.seatsOf(s) - _held(s) == 0) kind[i] = 2;
            if (kind[i] == 0) {
                bool onX = (r >> 16) % 2 == 0;
                payee[i] = outs[(r >> 24) % 3];
                price[i] = onX ? 7 : 11;
                (deals[i], ids[i], locks[i]) = sellAcrossAs(s, onX ? bx : by, 1, payee[i]);
            } else if (kind[i] == 1) {
                deals[i] = (r >> 32) % 2 == 0 && i > 0 ? deals[i - 1] : keccak256(abi.encode(r));
                ids[i] = freezeAs(s, deals[i], Z, 1, l1(S1), now_() + 1000);
            } else {
                (deals[i], locks[i]) = subscribeAs(W, 1 + r % 1000, l1(S2), now_() + 1000);
            }
        }
        uint256[3] memory before = [tok.balanceOf(OUT), tok.balanceOf(OUT2), tok.balanceOf(OUT3)];
        uint256 paid;
        for (uint256 j = steps; j > 0; j--) {
            uint256 i = j - 1;
            uint256 b0 = _bal();
            if (kind[i] == 0) {
                address[] memory sg = freezeV(book, ids[i]).signers;
                bytes[] memory rc = sg.length == 1 ? r1(k1, deals[i]) : r2(k2, k3, deals[i]);
                uint256 p0 = tok.balanceOf(payee[i]);
                book.release(ids[i], rc);
                assertEq(tok.balanceOf(payee[i]), p0 + price[i], "a sale paid its own payee");
                assertEq(_bal(), b0 - price[i]);
                assertFalse(lockV(book, locks[i]).live);
                paid += price[i];
            } else if (kind[i] == 1) {
                book.release(ids[i], r1(k1, deals[i]));
                assertEq(_bal(), b0, "a plain hold paid");
            } else {
                assertTrue(lockV(book, locks[i]).live, "a subscription reached");
            }
        }
        assertEq(
            tok.balanceOf(OUT) + tok.balanceOf(OUT2) + tok.balanceOf(OUT3), before[0] + before[1] + before[2] + paid
        );
        for (uint256 i = 0; i < steps; i++) {
            if (kind[i] == 2) book.collect(locks[i], r1(k2, deals[i]));
        }
    }

    function _held(address a) internal view returns (uint256 all) {
        (, all) = heldBy(co, a, address(book));
    }
}
