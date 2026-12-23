// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose issuer can stop one address from receiving.
contract TiedRefusingTok is MockERC20 {
    mapping(address => bool) public refused;

    function refuse(address who, bool r) external {
        refused[who] = r;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!refused[to], "refused");
        _move(msg.sender, to, value);
        return true;
    }
}

/// The release of a hold that `sellAcross` made pays that hold's lock in
/// the same call (book document s6, s7), and nothing else pays that lock:
/// on the chain of the money the seats and their price move together or not
/// at all. The lock names no signers of its own, so `collect` answers it
/// with `BadReceipt` through `until` and moves nothing. A hold that
/// `freeze` made pays nothing, whatever deal it names; a lock the release
/// paid answers `collect` and `unlock` with `NotLive`; where nothing is
/// shown in time the hold thaws and the lock unlocks as before.
contract BookTied is AcrossBase {
    bytes32 internal constant COLLECTED = keccak256("Collected(uint256,bytes32)");
    bytes32 internal constant RELEASED = keccak256("Released(uint256,bytes32)");
    bytes32 internal constant SETTLED = keccak256("Settled(uint256)");

    address internal OUT2 = address(0x7778);

    function setUp() public {
        setUpAcross();
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    /// What the book owes by its views: standing bids and live locks.
    function _owedNow() internal view returns (uint256 sum) {
        sum = owed();
    }

    function _balanced() internal view {
        assertEq(_bal(), _owedNow(), "the book holds what it owes");
    }

    /// X bids 100 a seat for five across chains, S1 its signer; A sells `n` into it, paid to OUT.
    function _sale(uint256 n, uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), hold);
        approveBook(co, book, A, n);
        until = now_() + hold;
        (deal, fid, lid) = sellAcrossAs(A, bidId, n, OUT);
    }

    // ------------------------------------------------------------------
    // the last second, and the next
    // ------------------------------------------------------------------

    function test_tied_atUntil_theReleasePaysThePrice_movesTheSeats_andEndsBoth() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        assertEq(x0 - tok.balanceOf(X), 500, "the bid's escrow");
        assertEq(_bal(), 500);
        vm.warp(until);
        vm.prank(T); // anyone carries the receipt
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300, "the seller's payee has the whole price");
        assertEq(co.seatsOf(X), 3, "the seats are the buyer's");
        assertEq(co.seatsOf(A), 7);
        (uint256 held, uint256 all) = heldBy(co, A, address(book));
        assertEq(held, 0);
        assertEq(all, 0);
        assertFalse(lockV(book, lid).live, "the lock is ended");
        assertFalse(freezeV(book, fid).live, "the hold is ended");
        assertEq(_bal(), 200, "the two seats not sold stay in the bid");
        _balanced();
        // every other end of the deal answers NotLive, now and after `until`
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(fid, r1(k1, deal));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(fid);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(tok.balanceOf(X), x0 - 500);
        _balanced();
    }

    function test_tied_fromUntilPlusOne_theReleaseIsTooLate_andThawAndUnlockPutBothBack() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        book.thaw(fid);
        assertEq(co.seatsOf(A), 10, "the seats stayed the seller's");
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0, "and are free again");
        assertTrue(lockV(book, lid).live, "the thaw leaves the lock to its own end");
        _balanced();
        book.unlock(lid);
        assertEq(tok.balanceOf(X), x0 - 200, "the price of the three comes back; two stay bid");
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(co.seatsOf(X), 0);
        _balanced();
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        // the seller moves its seats freely again
        vm.prank(A);
        co.transferSeats(B, 10);
        assertEq(co.seatsOf(B), 16);
    }

    // ------------------------------------------------------------------
    // the two orders
    // ------------------------------------------------------------------

    /// The receipt carried to `collect` first, by anyone: refused, nothing
    /// moves; the release then pays the price and moves the seats together.
    function test_tied_collectFirst_byAnyone_isRefused_thenTheReleasePaysAndMoves() public {
        (bytes32 deal, uint256 fid, uint256 lid,) = _sale(3, WINDOW);
        uint256 b0 = _bal();
        vm.prank(T);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 0, "collect paid nothing");
        assertEq(_bal(), b0);
        assertTrue(lockV(book, lid).live, "the lock stands");
        assertTrue(freezeV(book, fid).live, "the hold waits for its own release");
        vm.recordLogs();
        vm.prank(Z);
        book.release(fid, r1(k1, deal));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        (uint256 c,) = _count(logs, COLLECTED);
        assertEq(c, 1, "the release pays the lock once");
        assertEq(b0 - _bal(), 300, "the release pays the price");
        assertEq(tok.balanceOf(OUT), 300, "paid once");
        assertEq(co.seatsOf(X), 3);
        _balanced();
    }

    function test_tied_releaseFirst_thenCollectAndUnlock_answerNotLive() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(2, WINDOW);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(tok.balanceOf(X), x0 - 500);
        assertEq(co.seatsOf(X), 2);
        _balanced();
    }

    /// The events of a release that pays: `Released`, then `Collected` once.
    function test_tied_theReleaseThatPays_emitsReleasedThenCollected() public {
        (bytes32 deal, uint256 fid, uint256 lid,) = _sale(1, WINDOW);
        vm.recordLogs();
        book.release(fid, r1(k1, deal));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        (uint256 r, uint256 rAt) = _count(logs, RELEASED);
        (uint256 c, uint256 cAt) = _count(logs, COLLECTED);
        assertEq(r, 1);
        assertEq(c, 1);
        assertLt(rAt, cAt, "Released, then Collected");
        assertEq(uint256(_topic1(logs, cAt)), lid);
        assertEq(logs[cAt].topics[2], deal);
    }

    // ------------------------------------------------------------------
    // a hold `freeze` made pays nothing
    // ------------------------------------------------------------------

    /// The seller holds one more seat under the deal of a lock that stands,
    /// for an admitted address and its own signer, and releases it on its
    /// own signature: the lock is untouched; the buyer's receipt then opens
    /// it as before.
    function test_tied_aFreezeUnderALiveLocksDeal_releasesAndPaysNothing() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        approveBook(co, book, A, 1);
        uint256 own = freezeAs(A, deal, Y, 1, l1(S2), until);
        assertEq(freezeV(book, own).deal, deal, "the same deal");
        uint256 b0 = _bal();
        vm.recordLogs();
        book.release(own, r1(k2, deal));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        (uint256 c,) = _count(logs, COLLECTED);
        assertEq(c, 0, "no Collected");
        assertEq(co.seatsOf(Y), 1, "the held seat moved");
        LockV memory kv = lockV(book, lid);
        assertTrue(kv.live, "the lock stands");
        assertEq(kv.amount, 300);
        assertEq(_bal(), b0, "no money moved");
        assertEq(tok.balanceOf(OUT), 0);
        _balanced();
        // the buyer's receipt opens the lock as before, by its own hold's release
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        assertFalse(lockV(book, lid).live);
        // a second hold of the seller's under the deal, released after the lock ended: nothing again
        approveBook(co, book, A, 1);
        uint256 own2 = freezeAs(A, deal, Y, 1, l1(S2), until);
        book.release(own2, r1(k2, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(Y), 2);
        _balanced();
    }

    /// The same hold, the buyer's receipt then shown at `collect`: refused;
    /// the lock is left to its own hold's release.
    function test_tied_aFreezeUnderALiveLocksDeal_leavesTheLockToItsOwnRelease() public {
        (bytes32 deal, uint256 fid, uint256 lid,) = _sale(2, WINDOW);
        approveBook(co, book, A, 1);
        uint256 own = freezeAs(A, deal, Y, 1, l1(S2), now_() + WINDOW);
        book.release(own, r1(k2, deal));
        assertTrue(lockV(book, lid).live);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k2, deal));
        assertEq(tok.balanceOf(OUT), 0);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 2);
        _balanced();
    }

    // ------------------------------------------------------------------
    // two sales from one bid
    // ------------------------------------------------------------------

    function test_tied_twoSalesFromOneBid_eachHoldPaysItsOwnLock() public {
        uint256 bidId = bidAcrossAs(X, 100, 6, l1(S1), WINDOW);
        approveBook(co, book, A, 2);
        (bytes32 d1, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 2, OUT);
        approveBook(co, book, B, 3);
        (bytes32 d2, uint256 f2, uint256 l2_) = sellAcrossAs(B, bidId, 3, OUT2);
        assertTrue(d1 != d2);
        assertEq(_bal(), 600);
        // the second first
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(f2, r1(k1, d1));
        book.release(f2, r1(k1, d2));
        assertEq(tok.balanceOf(OUT2), 300);
        assertEq(tok.balanceOf(OUT), 0, "the first sale's lock is untouched");
        assertTrue(lockV(book, l1_).live);
        assertTrue(freezeV(book, f1).live);
        assertFalse(lockV(book, l2_).live);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(B), 3);
        assertEq(co.seatsOf(A), 10);
        _balanced();
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(tok.balanceOf(OUT2), 300);
        assertEq(co.seatsOf(X), 5);
        assertEq(co.seatsOf(A), 8);
        assertEq(_bal(), 100, "the sixth seat's escrow stays bid");
        _balanced();
    }

    /// Two sales of one seller from one bid, one released and one lapsed.
    function test_tied_twoSalesFromOneBid_oneReleased_oneLapsed() public {
        uint256 x0 = tok.balanceOf(X);
        uint256 bidId = bidAcrossAs(X, 100, 4, l1(S1), WINDOW);
        approveBook(co, book, A, 4);
        (bytes32 d1, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 2, OUT);
        (, uint256 f2, uint256 l2_) = sellAcrossAs(A, bidId, 2, OUT2);
        book.release(f1, r1(k1, d1));
        vm.warp(now_() + WINDOW + 1);
        book.thaw(f2);
        book.unlock(l2_);
        assertFalse(lockV(book, l1_).live);
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(tok.balanceOf(OUT2), 0);
        assertEq(tok.balanceOf(X), x0 - 200);
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(A), 8);
        assertEq(_bal(), 0);
    }

    // ------------------------------------------------------------------
    // a payee that refuses
    // ------------------------------------------------------------------

    function test_tied_aPayeeThatRefuses_revertsTheWholeRelease_andTheExitsStillWork() public {
        TiedRefusingTok rt = new TiedRefusingTok();
        rt.mint(X, 1e24);
        vm.prank(X);
        rt.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(rt), 7, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        uint256 until = now_() + WINDOW;
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, OUT);
        rt.refuse(OUT, true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        assertTrue(freezeV(book, fid).live, "the hold stands");
        assertTrue(lockV(book, lid).live, "the lock stands");
        assertEq(co.seatsOf(X), 0, "no seat moved");
        assertEq(co.seatsOf(A), 10);
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 3);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(rt.balanceOf(address(book)), 21);
        // past `until` each exit goes its way
        vm.warp(until + 1);
        book.thaw(fid);
        assertEq(co.seatsOf(A), 10);
        (held,) = heldBy(co, A, address(book));
        assertEq(held, 0);
        uint256 x0 = rt.balanceOf(X);
        book.unlock(lid);
        assertEq(rt.balanceOf(X) - x0, 21, "the price back to the buyer");
        assertEq(rt.balanceOf(OUT), 0);
        assertEq(rt.balanceOf(address(book)), 0);
    }

    /// A payee that takes again inside the time: the release then goes through.
    function test_tied_aPayeeThatRefusesForAWhile_isPaidOnceItTakes() public {
        TiedRefusingTok rt = new TiedRefusingTok();
        rt.mint(X, 1e24);
        vm.prank(X);
        rt.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(rt), 7, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid,) = sellAcrossAs(A, bidId, 3, OUT);
        rt.refuse(OUT, true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        rt.refuse(OUT, false);
        book.release(fid, r1(k1, deal));
        assertEq(rt.balanceOf(OUT), 21);
        assertEq(co.seatsOf(X), 3);
    }

    // ------------------------------------------------------------------
    // a company as seller
    // ------------------------------------------------------------------

    /// A company P (P1 15, P2 5) that holds five seats at `co` and is bound there.
    function _companyP() internal returns (Chelek P) {
        CharterValues memory c = allWeekCharter(keccak256("a company that sells across chains"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(address(0xA1), 15);
        c.holders[1] = Chelek.Holder(address(0xA2), 5);
        P = foundCompany(c);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (P.wallet(), P.ledger())));
        calls[1] = Chelek.Call(P.wallet(), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _everySeatOfP(P, calls);
        vm.prank(A);
        co.transferSeats(address(P), 5);
    }

    function _everySeatOfP(Chelek P, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(P, address(0xA1), calls);
        vm.prank(address(0xA1));
        P.affirm(id);
        vm.prank(address(0xA2));
        P.affirm(id);
        P.executeProposal(id);
    }

    function test_tied_aCompanySells_byItsProposal_andTheReleasePaysItsWallet() public {
        Chelek P = _companyP();
        address pw = P.wallet();
        uint256 bidId = bidAcrossAs(Y, 40, 4, l1(S1), 2 * WINDOW);
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 3)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.sellAcross, (bidId, 3, pw, untilOfBid(book, bidId))));
        calls[2] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.approveSeats, (address(book), 0)));
        _everySeatOfP(P, calls);
        assertEq(co.seatAllowance(address(P), address(book)), 0, "no allowance outlives the act");
        FreezeV memory f = freezeV(book, 1);
        LockV memory k = lockV(book, 1);
        assertEq(f.seller, address(P));
        assertEq(k.payee, pw);
        uint256 w0 = tok.balanceOf(pw);
        vm.warp(k.until);
        book.release(1, r1(k1, k.deal));
        assertEq(tok.balanceOf(pw) - w0, 120, "the release pays the company's wallet");
        assertEq(co.seatsOf(Y), 3);
        assertEq(co.seatsOf(address(P)), 2);
        assertFalse(lockV(book, 1).live);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(1, r1(k1, k.deal));
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(1);
        _balanced();
    }

    // ------------------------------------------------------------------
    // the events of a lock's collection
    // ------------------------------------------------------------------

    function _count(Vm.Log[] memory logs, bytes32 topic) internal view returns (uint256 n, uint256 at) {
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(book) && logs[i].topics[0] == topic) {
                n++;
                at = i;
            }
        }
    }

    function _topic1(Vm.Log[] memory logs, uint256 i) internal pure returns (bytes32) {
        return logs[i].topics[1];
    }

    // ------------------------------------------------------------------
    // random courses
    // ------------------------------------------------------------------

    struct Course {
        uint256 n;
        uint256 price;
        uint256 hold;
        uint256 t0;
        uint256 until;
        uint256 at; // the moment the receipt is shown
        uint256 order; // 0 release first, 1 collect (refused) then release, 2 collect alone (refused), 3 neither
        uint256 x1; // X's balance once its bid is made
        bool released;
    }

    /// A random sale across chains, a random moment (before `until`, at it,
    /// after it) and a random order of the two ends; the book's account
    /// holds after every step. `collect` on the sale's lock moves nothing on
    /// any course. At the end the seller's payee and the buyer's return add
    /// up to the lock exactly, and the seats and the money have either both
    /// gone or both come back: the money goes exactly where the seats go.
    function testFuzz_tied_course(uint256 n, uint256 price, uint256 hold, uint256 when, uint256 order) public {
        Course memory c;
        c.n = bound(n, 1, 5);
        c.price = bound(price, 1, 1e24);
        c.hold = bound(hold, 1, 30 days);
        c.order = order % 4;
        c.t0 = now_();
        c.until = c.t0 + c.hold;
        uint256 kind = when % 3;
        if (kind == 0) c.at = c.t0 + (when >> 8) % c.hold;
        else if (kind == 1) c.at = c.until;
        else c.at = c.until + 1 + (when >> 8) % 100_000;
        uint256 bidId = bidAcrossAs(X, c.price, 5, l1(S1), c.hold);
        c.x1 = tok.balanceOf(X);
        approveBook(co, book, A, c.n);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, c.n, OUT);
        _balanced();
        vm.warp(c.at);
        bool inTime = c.at <= c.until;
        if (c.order == 0) {
            _tryRelease(c, fid, deal, inTime);
            vm.expectRevert(c.released ? ChelekBook.NotLive.selector : ChelekBook.TooLate.selector);
            book.collect(lid, r1(k1, deal));
        } else if (c.order == 1) {
            _tryCollect(c, lid, deal, inTime);
            _tryRelease(c, fid, deal, inTime);
        } else if (c.order == 2) {
            _tryCollect(c, lid, deal, inTime);
        }
        _balanced();
        // the exits past `until`
        vm.warp(c.until + 1 + (when >> 64) % 1000);
        if (freezeV(book, fid).live) book.thaw(fid);
        else {
            vm.expectRevert(ChelekBook.NotLive.selector);
            book.thaw(fid);
        }
        _balanced();
        if (lockV(book, lid).live) book.unlock(lid);
        else {
            vm.expectRevert(ChelekBook.NotLive.selector);
            book.unlock(lid);
        }
        _balanced();
        // the end
        uint256 amount = c.price * c.n;
        uint256 gotSeller = tok.balanceOf(OUT);
        uint256 backBuyer = tok.balanceOf(X) - c.x1;
        assertEq(gotSeller + backBuyer, amount, "seller's and buyer's ends add up to the lock");
        bool paid = gotSeller == amount;
        assertTrue(paid || gotSeller == 0, "all or nothing");
        if (c.released) {
            assertEq(co.seatsOf(X), c.n);
            assertEq(co.seatsOf(A), 10 - c.n);
        } else {
            assertEq(co.seatsOf(X), 0);
            assertEq(co.seatsOf(A), 10);
        }
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0);
        assertEq(paid, c.released, "the money goes where the seats go, and only there");
        bool releasedInTime = inTime && (c.order == 0 || c.order == 1);
        if (releasedInTime) assertTrue(paid, "a release in time pays");
        if (!releasedInTime) {
            assertFalse(paid);
            assertFalse(c.released);
        }
        assertEq(_bal(), c.price * (5 - c.n), "what is left of the bid");
    }

    function _tryRelease(Course memory c, uint256 fid, bytes32 deal, bool inTime) internal {
        uint256 o0 = tok.balanceOf(OUT);
        if (!inTime) {
            vm.expectRevert(ChelekBook.TooLate.selector);
            book.release(fid, r1(k1, deal));
            return;
        }
        book.release(fid, r1(k1, deal));
        c.released = true;
        uint256 paidNow = tok.balanceOf(OUT) - o0;
        assertEq(paidNow, c.price * c.n, "the release pays the whole lock");
        _balanced();
    }

    /// `collect` on the sale's lock: `BadReceipt` through `until`, `TooLate`
    /// after; either way nothing moves.
    function _tryCollect(Course memory c, uint256 lid, bytes32 deal, bool inTime) internal {
        uint256 o0 = tok.balanceOf(OUT);
        uint256 b0 = _bal();
        vm.expectRevert(inTime ? ChelekBook.BadReceipt.selector : ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), o0);
        assertEq(_bal(), b0);
        assertTrue(lockV(book, lid).live);
        assertEq(c.price * c.n, lockV(book, lid).amount);
        _balanced();
    }
}
