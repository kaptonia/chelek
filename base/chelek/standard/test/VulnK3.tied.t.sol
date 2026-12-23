// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

interface IK3Hook {
    function onReceived(address from, uint256 value) external;
}

/// A token that calls the receiver of every transfer back (an ERC-777-like hook).
contract K3HookTok is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (to.code.length != 0) IK3Hook(to).onReceived(msg.sender, value);
        return true;
    }
}

/// A seller that is a contract: it holds seats, sells into a bid across
/// chains, is its own payee, and acts when the price reaches it.
contract K3Seller is IK3Hook {
    Chelek public co;
    ChelekBook public book;
    uint256 public mode; // 1: re-enter every book entry; 2: refuse where the hold is already ended; 3: move its free seats, drop the allowance
    uint256 public fid;
    uint256 public lid;
    bytes[] internal _sigs;
    uint256 public reentered; // entries the hook got into
    uint256 public hits;
    address public sink;

    constructor(Chelek c, ChelekBook b) {
        co = c;
        book = b;
    }

    function setMode(uint256 m, uint256 f, uint256 l, bytes[] memory s, address sink_) external {
        mode = m;
        fid = f;
        lid = l;
        delete _sigs;
        for (uint256 i = 0; i < s.length; i++) {
            _sigs.push(s[i]);
        }
        sink = sink_;
    }

    function approveBook(uint256 n) external {
        co.approveSeats(address(book), n);
    }

    function sellAcross(uint256 bidId, uint256 n) external returns (bytes32 deal, uint256 f, uint256 l) {
        (,,,,, uint256 until,) = book.bidOf(bidId);
        (deal, f, l) = book.sellAcross(bidId, n, address(this), until);
    }

    function onReceived(address, uint256) external {
        hits++;
        if (mode == 1) {
            bytes[] memory s = _sigs;
            try book.collect(lid, s) {
                reentered++;
            } catch {}
            try book.release(fid, s) {
                reentered++;
            } catch {}
            try book.unlock(lid) {
                reentered++;
            } catch {}
            try book.thaw(fid) {
                reentered++;
            } catch {}
            try book.withdraw(1) {
                reentered++;
            } catch {}
        } else if (mode == 2) {
            (,,,,,, bool live) = book.freezeOf(fid);
            require(live, "refused at the release");
        } else if (mode == 3) {
            uint256 free = co.seatsOf(address(this));
            (, uint256 held) = co.heldSeats(address(this), address(book));
            if (free > held) co.transferSeats(sink, free - held);
            co.approveSeats(address(book), 0);
        }
    }
}

/// VULN, third round: the release that pays its lock (ChelekBook.release,
/// `_tied`, `_pay`) on the chain of the money, and `collect`, which never
/// pays the lock of a sale across chains. Each attempt is written as the
/// exploit it would be, and each fails: the price and the seats move
/// together or not at all.
contract VulnK3Tied is AcrossBase {
    address internal OUT2 = address(0x7778);

    function setUp() public {
        setUpAcross();
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    /// X bids 100 a seat for five across chains, S1 its signer; A sells `n` into it, paid to OUT.
    function _sale(uint256 n, uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), hold);
        approveBook(co, book, A, n);
        until = now_() + hold;
        (deal, fid, lid) = sellAcrossAs(A, bidId, n, OUT);
    }

    // ------------------------------------------------------------------
    // K3-1: the lock of a sale across chains has no paying end but its
    // hold's release; `collect` on it is refused
    // ------------------------------------------------------------------

    /// The buyer first shows its receipt on the chain of the money in the
    /// hold's last block, by `release`, as the book document s8 says it
    /// may. The producer of that block (the seller, or one the seller pays)
    /// copies the receipt out of the pending release into `collect`,
    /// includes that, and leaves the release out: the collect is refused and
    /// pays nothing. From the next second the release is too late, the hold
    /// thaws and the lock returns the price: the deal lapses whole. No step
    /// changes a key.
    function test_k3_1_theLastBlock_aProducersCollectIsRefused_andBothGoBack() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        uint256 x0 = tok.balanceOf(X); // after the escrow of 500
        bytes[] memory receipt = r1(k1, deal); // in the buyer's pending release
        vm.warp(until); // the last block of the hold
        vm.prank(A); // the producer's own transaction, ahead of and instead of the buyer's
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receipt);
        assertEq(tok.balanceOf(OUT), 0, "the seller's payee has nothing");
        vm.warp(until + 1); // the buyer's release lands one block later
        vm.prank(X);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, receipt);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10, "the seller keeps every seat");
        assertEq(co.seatsOf(X), 0, "the buyer has none");
        assertEq(tok.balanceOf(X), x0 + 300, "and the 300 come back");
        assertEq(tok.balanceOf(OUT), 0);
    }

    /// In the same block both land: the collect first is refused, and the
    /// release after it pays the price and moves the seats in one call.
    function test_k3_1_bothInTheLastBlock_theCollectIsRefused_theReleasePaysAndMoves() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        bytes[] memory receipt = r1(k1, deal);
        vm.warp(until);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receipt); // front-run
        vm.prank(X);
        book.release(fid, receipt); // the buyer's, in the same block
        assertEq(co.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertFalse(lockV(book, lid).live);
    }

    /// The receipt is first shown on another chain (the order of the book
    /// document s9, step 4), the seller's client brings it to `collect`
    /// here at once and is refused; the buyer's release here does not land
    /// before `until` (congestion, a censored chain). Nothing is paid, the
    /// seats here thaw back and the price returns.
    function test_k3_1_receiptShownElsewhere_collectIsRefused_aLateReleaseLetsBothGoBack() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(2, WINDOW);
        uint256 x0 = tok.balanceOf(X);
        bytes[] memory receipt = r1(k1, deal);
        vm.warp(until - WINDOW / 2); // shown on chain B
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receipt); // the seller's client, here, at once
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, receipt);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(tok.balanceOf(X), x0 + 200);
    }

    // ------------------------------------------------------------------
    // what the release pays, and only that
    // ------------------------------------------------------------------

    /// Two bids across chains by two bidders, two sales: each release pays
    /// its own lock and no other, whichever is released first, and a hold
    /// `freeze` made under the other sale's deal pays nothing.
    function test_k3_aReleasePaysItsOwnLockAlone() public {
        uint256 bx = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        uint256 by = bidAcrossAs(Y, 70, 5, l1(S2), WINDOW);
        approveBook(co, book, A, 4);
        (bytes32 dX, uint256 fX, uint256 lX) = sellAcrossAs(A, bx, 2, OUT);
        (bytes32 dY, uint256 fY, uint256 lY) = sellAcrossAs(A, by, 2, OUT2);
        assertTrue(dX != dY);
        // the seller's own hold under X's deal, X's signer, to Y
        approveBook(co, book, B, 1);
        uint256 fB = freezeAs(B, dX, Y, 1, l1(S1), now_() + 100);
        // the receipt of X's deal opens Y's hold nowhere
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fY, r1(k1, dX));
        // B's hold under X's deal releases and pays nothing
        uint256 b0 = _bal();
        book.release(fB, r1(k1, dX));
        assertEq(_bal(), b0, "a hold freeze made pays nothing");
        assertEq(co.seatsOf(Y), 1);
        assertTrue(lockV(book, lX).live, "X's lock still stands");
        // Y's release pays Y's lock alone
        book.release(fY, r1(k2, dY));
        assertEq(tok.balanceOf(OUT2), 140);
        assertEq(tok.balanceOf(OUT), 0);
        assertFalse(lockV(book, lY).live, "Y's lock ended");
        assertTrue(lockV(book, lX).live);
        book.release(fX, r1(k1, dX));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(Y), 3);
        // lock zero and every lock id past the count stand nowhere
        assertFalse(lockV(book, 0).live);
        assertFalse(lockV(book, book.lockCount() + 1).live);
    }

    /// A subscription's lock and an auction's lock are never reached by a
    /// release: holds name deals, and only `sellAcross` ties a lock.
    function test_k3_aHoldUnderASubscriptionsDeal_paysNothing_andTheLockStaysToCollect() public {
        (bytes32 deal, uint256 lid) = subscribeAs(X, 1000, l1(S1), now_() + WINDOW);
        approveBook(co, book, A, 2);
        uint256 f = freezeAs(A, deal, X, 2, l1(S1), now_() + 100);
        uint256 b0 = _bal();
        book.release(f, r1(k1, deal));
        assertEq(_bal(), b0);
        assertTrue(lockV(book, lid).live);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(co.wallet()), 1000);
    }

    // ------------------------------------------------------------------
    // re-entry, callbacks, and gas between the two calls
    // ------------------------------------------------------------------

    function _hookSale(K3HookTok h, address payee, uint256 n) internal returns (bytes32 deal, uint256 fid, uint256 lid) {
        h.mint(X, 1e24);
        vm.prank(X);
        h.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(h), 100, 5, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, n);
        vm.prank(A);
        (deal, fid, lid) = book.sellAcross(bidId, n, payee, untilOfBid(book, bidId));
    }

    /// The payee's callback during the release's payment finds every entry
    /// of the book locked: no second payment, no second release.
    function test_k3_aCallbackInsideThePayment_findsEveryEntryLocked() public {
        K3HookTok h = new K3HookTok();
        K3Seller s = new K3Seller(co, book);
        (bytes32 deal, uint256 fid, uint256 lid) = _hookSale(h, address(s), 3);
        s.setMode(1, fid, lid, r1(k1, deal), address(0));
        book.release(fid, r1(k1, deal));
        assertEq(s.hits(), 1, "paid once");
        assertEq(s.reentered(), 0, "no entry let the callback in");
        assertEq(h.balanceOf(address(s)), 300);
        assertEq(co.seatsOf(X), 3);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
    }

    /// A payee that would take the money by `collect` and refuses it at the
    /// release: `collect` is refused, every release reverts on the payee's
    /// refusal, and past `until` the seats stay the seller's and the price
    /// returns. The seller gains nothing over a plain payee.
    function test_k3_aPayeeThatRefusesAtTheRelease_takesNothing_andBothGoBack() public {
        K3HookTok h = new K3HookTok();
        K3Seller s = new K3Seller(co, book);
        (bytes32 deal, uint256 fid, uint256 lid) = _hookSale(h, address(s), 3);
        uint256 x0 = h.balanceOf(X);
        s.setMode(2, fid, lid, r1(k1, deal), address(0));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        vm.warp(now_() + WINDOW + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(X), 0);
        assertEq(co.seatsOf(A), 10);
        assertEq(h.balanceOf(address(s)), 0);
        assertEq(h.balanceOf(X), x0 + 300);
    }

    /// A seller that is a contract and its own payee moves its free seats
    /// away and drops the book's allowance inside the payment: the held
    /// seats still go to the buyer in the same call.
    function test_k3_aSellerActingInsideThePayment_cannotStopTheSeats() public {
        K3HookTok h = new K3HookTok();
        K3Seller s = new K3Seller(co, book);
        vm.prank(A);
        co.transferSeats(address(s), 5);
        admit(co, address(s));
        s.approveBook(3);
        h.mint(X, 1e24);
        vm.prank(X);
        h.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(h), 100, 5, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        (bytes32 deal, uint256 fid, uint256 lid) = s.sellAcross(bidId, 3);
        s.setMode(3, fid, lid, r1(k1, deal), B);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3, "the held seats reached the buyer");
        assertEq(co.seatsOf(address(s)), 0);
        assertEq(co.seatsOf(B), 6 + 2, "the free two went where the seller sent them");
        assertEq(h.balanceOf(address(s)), 300);
    }

    /// Under every gas limit the release either pays and moves or does
    /// neither: no limit lands between the payment and the company's move.
    function test_k3_everyGasLimit_payAndMoveTogetherOrNeither() public {
        (bytes32 deal, uint256 fid, uint256 lid,) = _sale(3, WINDOW);
        bytes memory call_ = abi.encodeCall(ChelekBook.release, (fid, r1(k1, deal)));
        uint256 okCount;
        uint256 failCount;
        for (uint256 g = 20_000; g <= 420_000; g += 2_000) {
            uint256 snap = vm.snapshotState();
            (bool ok,) = address(book).call{gas: g}(call_);
            bool paid = tok.balanceOf(OUT) == 300;
            bool moved = co.seatsOf(X) == 3;
            bool lockLive = lockV(book, lid).live;
            bool holdLive = freezeV(book, fid).live;
            if (ok) {
                okCount++;
                assertTrue(paid && moved && !lockLive && !holdLive, "a success did both");
            } else {
                failCount++;
                assertTrue(!paid && !moved && lockLive && holdLive, "a failure did neither");
            }
            vm.revertToState(snap);
        }
        assertGt(okCount, 0);
        assertGt(failCount, 0);
    }

    /// The payee is the book itself: its own transfer counts as nothing
    /// leaving, so the release reverts and `collect` is refused, and after
    /// `until` the seats and the money go back. The seller's choice harms
    /// itself alone.
    function test_k3_aPayeeThatIsTheBook_endsInBothGoingBack() public {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        uint256 x0 = tok.balanceOf(X);
        uint256 until = now_() + WINDOW;
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, address(book));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(tok.balanceOf(X), x0 + 300);
        assertEq(co.seatsOf(A), 10);
    }

    // ------------------------------------------------------------------
    // keys around a tied hold (every step after the retirement)
    // ------------------------------------------------------------------

    /// The seller's key retires while its seats wait on a tied hold. After
    /// the retirement: the release still pays the payee the seller wrote and
    /// moves the held seats from the former key to the buyer; on the other
    /// path the thaw gives the seats back to the former key and the current
    /// key gathers them. The former key acts at no entry. The buyer's key
    /// retires instead: the unlocked price goes to its current key.
    function test_k3_keysAroundATiedHold() public {
        putFamily();
        address A2 = address(0xA2A2);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        uint256 snap = vm.snapshotState();
        handOnFamily(A, A2); // the seller's record passes; every later step is after the retirement
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(deal, X, 1, l1(S1), now_() + 10);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        vm.revertToState(snap);
        handOnFamily(A, A2);
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(co.seatsOf(A2), 10, "the current key gathers what thawed");
        vm.revertToState(snap);
        address X2 = address(0x1001A2);
        handOnFamily(X, X2); // the buyer's record passes
        uint256 x2 = tok.balanceOf(X2);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(until + 1);
        book.unlock(lid);
        assertEq(tok.balanceOf(X2), x2 + 300, "the price returns to the buyer's current key");
        assertEq(tok.balanceOf(X), x0, "and nothing to the former key");
    }

    // ------------------------------------------------------------------
    // many sales, holds and ends in any order: nothing paid twice, nothing
    // paid that is not owed, seats and money of a tied pair end together;
    // `collect` on a sale's lock is refused at every step
    // ------------------------------------------------------------------

    struct Pair {
        bytes32 deal;
        uint256 fid;
        uint256 lid;
        uint256 until;
        uint256 pk;
        uint256 n;
        uint256 price;
        address payee;
        bool collected;
        bool released;
    }

    function testFuzz_k3_manyTiedPairs(uint256 seed) public {
        Pair[4] memory ps;
        uint256 x0 = tok.balanceOf(X);
        uint256 y0 = tok.balanceOf(Y);
        // each sale holds for its bid's term from its own second; the bids stand past every sale
        uint256[2] memory term = [50 + (seed % 500), 1 + ((seed >> 8) % 500)];
        uint256 bx = bidAcrossAs(X, 100, 12, l1(S1), term[0] + 30);
        uint256 by = bidAcrossAs(Y, 30, 12, l2(S2, S3), term[1] + 30);
        approveBook(co, book, A, 6);
        approveBook(co, book, B, 6);
        // ids of locks and holds put out of step: a subscription's lock and a hold `freeze` made, first
        uint256 subLock;
        uint256 plainHold;
        if (seed & (1 << 200) != 0) (, subLock) = subscribeAs(Z, 77, l1(S3), now_() + 10);
        if (seed & (1 << 201) != 0) {
            approveBook(co, book, C, 1);
            plainHold = freezeAs(C, bytes32(seed), X, 1, l1(S1), now_() + 5);
        }
        address[4] memory sellers = [A, B, A, B];
        address[4] memory payees = [OUT, OUT2, address(0x7779), address(0x777A)];
        for (uint256 i = 0; i < 4; i++) {
            bool onX = (seed >> (16 + i)) & 1 == 0;
            uint256 n = 1 + ((seed >> (24 + 4 * i)) % 3);
            vm.prank(sellers[i]);
            (ps[i].deal, ps[i].fid, ps[i].lid) = book.sellAcross(onX ? bx : by, n, payees[i], now_() + term[onX ? 0 : 1]);
            (,,,,, ps[i].until,) = book.freezeOf(ps[i].fid);
            ps[i].pk = onX ? 1 : 2;
            ps[i].n = n;
            ps[i].price = onX ? 100 : 30;
            ps[i].payee = payees[i];
            vm.warp(now_() + ((seed >> (40 + 4 * i)) % 7));
        }
        // the ends, in an order and at moments the seed picks
        for (uint256 step = 0; step < 12; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            Pair memory p = ps[r % 4];
            bytes[] memory rc = p.pk == 1 ? r1(k1, p.deal) : r2(k2, k3, p.deal);
            uint256 what = (r >> 8) % 4;
            if (what == 0) {
                try book.release(p.fid, rc) {
                    ps[r % 4].released = true;
                } catch {}
            } else if (what == 1) {
                uint256 b0 = _bal();
                try book.collect(p.lid, rc) {
                    ps[r % 4].collected = true;
                } catch {}
                assertEq(_bal(), b0, "collect moved no money");
            } else if (what == 2) {
                try book.thaw(p.fid) {} catch {}
            } else {
                try book.unlock(p.lid) {} catch {}
            }
            vm.warp(now_() + ((r >> 16) % 300));
        }
        // everything left ends
        vm.warp(now_() + 1000);
        for (uint256 i = 0; i < 4; i++) {
            try book.thaw(ps[i].fid) {} catch {}
            try book.unlock(ps[i].lid) {} catch {}
        }
        if (subLock != 0) book.unlock(subLock);
        if (plainHold != 0) book.thaw(plainHold);
        assertEq(co.seatsOf(C), 4);
        // the account: what each payee holds is the price of its pair or nothing;
        // a pair's seats moved iff its hold was released, and its price was paid
        // iff its seats moved
        uint256 toX;
        uint256 toY;
        uint256 paidX;
        uint256 paidY;
        for (uint256 i = 0; i < 4; i++) {
            Pair memory p = ps[i];
            uint256 got = tok.balanceOf(p.payee);
            assertTrue(got == 0 || got == p.price * p.n, "a payee holds its price or nothing");
            FreezeV memory f = freezeV(book, p.fid);
            assertFalse(f.live);
            assertFalse(lockV(book, p.lid).live);
            bool released = p.released;
            assertFalse(p.collected, "collect never pays a sale's lock");
            if (released) assertEq(got, p.price * p.n, "seats moved only with their price");
            assertEq(got != 0, released, "the price is paid exactly where the seats moved");
            if (p.price == 100) {
                if (released) toX += p.n;
                if (got != 0) paidX += got;
            } else {
                if (released) toY += p.n;
                if (got != 0) paidY += got;
            }
        }
        assertEq(co.seatsOf(X), toX);
        assertEq(co.seatsOf(Y), toY);
        // what the bidders lost is exactly what was paid; the rest of the bids still stand
        (,,,, uint256 leftX,,) = book.bidOf(bx);
        (,,,, uint256 leftY,,) = book.bidOf(by);
        assertEq(x0 - tok.balanceOf(X), paidX + 100 * leftX);
        assertEq(y0 - tok.balanceOf(Y), paidY + 30 * leftY);
        assertEq(_bal(), 100 * leftX + 30 * leftY, "the book holds the two bids' remains and nothing else");
    }
}
