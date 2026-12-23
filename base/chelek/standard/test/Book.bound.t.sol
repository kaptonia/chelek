// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {MockERC20} from "./MockERC20.sol";

interface IBoundHook {
    function received(address from, uint256 value) external;
}

/// A token that calls a recipient with code back on every transfer to it,
/// and lets it refuse (the shape of ERC-777's `tokensReceived`).
contract BoundHookTok is MockERC20 {
    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (to.code.length != 0) IBoundHook(to).received(msg.sender, value);
        return true;
    }
}

/// The seller's payee: it takes the price only in a transaction the seller sends.
contract BoundOriginPayee is IBoundHook {
    address public immutable seller;

    constructor(address s) {
        seller = s;
    }

    function received(address, uint256) external view {
        require(tx.origin == seller, "not now");
    }
}

/// A token whose admin can stop any address from receiving, and start it again.
contract BoundAdminTok is MockERC20 {
    address public immutable admin;
    mapping(address => bool) public frozen;

    constructor(address a) {
        admin = a;
    }

    function setFrozen(address who, bool f) external {
        require(msg.sender == admin, "admin");
        frozen[who] = f;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!frozen[to], "frozen");
        _move(msg.sender, to, value);
        return true;
    }
}

/// The lock of a sale across chains is paid by its hold's release alone
/// (book document s6, s7): it names no signers of its own, so `collect`
/// refuses it with `BadReceipt` through `until` whatever receipt and
/// whoever calls, `TooLate` after, `NotLive` once ended, and moves nothing.
/// The other kinds of lock keep their signers and their `collect`. A hold
/// is tied, before the company is called, to the lock of the sale that made
/// it and to no other. A payee that can refuse lets the seller stop the
/// deal on the chain of the money, never split it: the seats and the price
/// move together or both go back.
contract BookBound is AcrossBase {
    /// The slot of `_tied` in the book's storage (`forge inspect ChelekBook storageLayout`).
    uint256 internal constant TIED_SLOT = 10;
    address internal OUT2 = address(0x7778);
    address internal OUT3 = address(0x7779);

    function setUp() public {
        setUpAcross();
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    function _tiedOf(uint256 freezeId) internal view returns (uint256) {
        return uint256(vm.load(address(book), keccak256(abi.encode(freezeId, TIED_SLOT))));
    }

    /// X bids 100 a seat for five across chains, S1 and S2 its signers; A sells `n` into it, paid to OUT.
    function _sale(uint256 n, uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l2(S1, S2), hold);
        approveBook(co, book, A, n);
        until = now_() + hold;
        (deal, fid, lid) = sellAcrossAs(A, bidId, n, OUT);
    }

    /// Everything a refused `collect` could touch, in one word.
    function _world(uint256 fid, uint256 lid) internal view returns (bytes32) {
        LockV memory k = lockV(book, lid);
        FreezeV memory f = freezeV(book, fid);
        (uint256 held, uint256 all) = heldBy(co, A, address(book));
        return keccak256(
            abi.encode(
                abi.encode(k.payer, k.token, k.amount, k.payee, k.deal, k.signers, k.until, k.live, k.paid),
                abi.encode(f.seller, f.to, f.seats, f.deal, f.signers, f.until, f.live),
                abi.encode(
                    _bal(),
                    tok.balanceOf(OUT),
                    tok.balanceOf(X),
                    co.seatsOf(A),
                    co.seatsOf(X),
                    held,
                    all,
                    book.lockCount(),
                    book.freezeCount()
                )
            )
        );
    }

    /// The receipts tried at `collect`: the right one, none, others', one short, one over.
    function _receipts(bytes32 deal) internal view returns (bytes[][5] memory rs) {
        rs[0] = r2(k1, k2, deal);
        rs[1] = new bytes[](0);
        rs[2] = r2(k3, k1, deal);
        rs[3] = r1(k1, deal);
        rs[4] = new bytes[](3);
        rs[4][0] = sig(k1, deal);
        rs[4][1] = sig(k2, deal);
        rs[4][2] = sig(k3, deal);
    }

    function _refusedEveryWay(uint256 fid, uint256 lid, bytes32 deal, bytes4 err) internal {
        bytes[][5] memory rs = _receipts(deal);
        address[3] memory callers = [A, X, T];
        bytes32 before = _world(fid, lid);
        for (uint256 c = 0; c < callers.length; c++) {
            for (uint256 i = 0; i < rs.length; i++) {
                vm.prank(callers[c], callers[c]);
                vm.expectRevert(err);
                book.collect(lid, rs[i]);
                assertEq(_world(fid, lid), before, "a refused collect moves nothing");
            }
        }
    }

    // ------------------------------------------------------------------
    // `collect` on the lock of a sale
    // ------------------------------------------------------------------

    function test_bound_aSalesCollect_isRefusedWhateverTheReceiptAndTheCaller() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        _refusedEveryWay(fid, lid, deal, ChelekBook.BadReceipt.selector);
        vm.warp(until - 1);
        _refusedEveryWay(fid, lid, deal, ChelekBook.BadReceipt.selector);
        vm.warp(until);
        _refusedEveryWay(fid, lid, deal, ChelekBook.BadReceipt.selector);
        uint256 snap = vm.snapshotState();
        // the release in the last second pays it; from then on `collect` finds it ended
        book.release(fid, r2(k1, k2, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        _refusedEveryWay(fid, lid, deal, ChelekBook.NotLive.selector);
        vm.warp(until + 1);
        _refusedEveryWay(fid, lid, deal, ChelekBook.NotLive.selector);
        vm.revertToState(snap);
        // the next second it is too late; after the unlock it is ended
        vm.warp(until + 1);
        _refusedEveryWay(fid, lid, deal, ChelekBook.TooLate.selector);
        uint256 x0 = tok.balanceOf(X);
        book.unlock(lid);
        assertEq(tok.balanceOf(X), x0 + 300);
        _refusedEveryWay(fid, lid, deal, ChelekBook.NotLive.selector);
        book.thaw(fid);
        vm.warp(until - 10); // a clock read inside the time again finds it ended all the same
        _refusedEveryWay(fid, lid, deal, ChelekBook.NotLive.selector);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(co.seatsOf(A), 10);
    }

    // ------------------------------------------------------------------
    // `lockOf`, each kind of lock
    // ------------------------------------------------------------------

    function _eight() internal returns (address[] memory s, uint256[] memory pks) {
        s = new address[](8);
        pks = new uint256[](8);
        for (uint256 i = 0; i < 8; i++) {
            (s[i], pks[i]) = makeAddrAndKey(string(abi.encodePacked("bound signer ", vm.toString(i))));
        }
    }

    function test_bound_lockOf_answersEachKindAsWritten() public {
        uint256 t = now_();
        // a sale: every field as written, no signers; its hold names the bid's
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3, WINDOW);
        LockV memory k = lockV(book, lid);
        assertEq(k.payer, X);
        assertEq(k.token, address(tok));
        assertEq(k.amount, 300);
        assertEq(k.payee, OUT);
        assertEq(k.deal, deal);
        assertEq(k.deal, specDeal(31337, address(book), lid));
        assertEq(k.signers.length, 0, "a sale's lock names no signers");
        assertEq(k.until, until);
        assertEq(k.until, t + WINDOW);
        assertTrue(k.live);
        assertFalse(k.paid);
        TermsV memory tm = termsV(book, lid);
        assertEq(tm.seats, 3);
        assertEq(tm.buyer, X, "the bidder");
        assertEq(tm.bidId, 1);
        assertEq(tm.posted, 0, "a sale's lock names no proposals");
        FreezeV memory f = freezeV(book, fid);
        assertEq(keccak256(abi.encode(f.signers)), keccak256(abi.encode(l2(S1, S2))), "the hold names the bid's");
        // a subscription with one signer, and one with eight: its own list
        (bytes32 d1, uint256 s1) = subscribeAs(Y, 70, l1(S3), t + 2 * WINDOW);
        LockV memory ks = lockV(book, s1);
        assertEq(ks.payer, Y);
        assertEq(ks.payee, co.wallet());
        assertEq(ks.amount, 70);
        assertEq(ks.deal, d1);
        assertEq(keccak256(abi.encode(ks.signers)), keccak256(abi.encode(l1(S3))));
        assertEq(ks.until, t + 2 * WINDOW);
        assertTrue(ks.live);
        (address[] memory eight,) = _eight();
        (, uint256 s8) = subscribeAs(Z, 80, eight, t + 3 * WINDOW);
        assertEq(keccak256(abi.encode(lockV(book, s8).signers)), keccak256(abi.encode(eight)));
        // a subscription with no signers: none, and the proposals it stands on
        uint256 n0 = co.proposalCount();
        (bytes32 d0, uint256 s0) = subscribeAs(W, 25, 4, noSigners(), t + 4 * WINDOW);
        LockV memory k0 = lockV(book, s0);
        assertEq(k0.amount, 100, "price times seats");
        assertEq(k0.deal, d0);
        assertEq(k0.signers.length, 0);
        TermsV memory t0 = termsV(book, s0);
        assertEq(t0.seats, 4);
        assertEq(t0.buyer, W);
        assertEq(t0.bidId, 0);
        assertEq(t0.posted, n0 + 1, "the proposals posted and its minting");
        assertEq(book.subscriptionOf(d0), s0);
        assertEq(book.subscriptionOf(deal), 0, "a sale names no subscription");
        // the sale's record is still what was written
        LockV memory k2_ = lockV(book, lid);
        assertEq(keccak256(abi.encode(k2_.signers)), keccak256(abi.encode(k.signers)));
        assertEq(k2_.amount, 300);
    }

    // ------------------------------------------------------------------
    // the subscription's lock, as before
    // ------------------------------------------------------------------

    function test_bound_aSubscription_oneSigner_collects_refusesABadReceipt_andUnlocksAfter() public {
        address w = co.wallet();
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 500, l1(S1), now_() + WINDOW);
        uint256 snap = vm.snapshotState();
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k2, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r2(k1, k1, deal));
        assertEq(tok.balanceOf(w), 0);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(w), 500);
        assertFalse(lockV(book, lid).live);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.revertToState(snap);
        uint256 y0 = tok.balanceOf(Y);
        vm.warp(now_() + WINDOW + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        book.unlock(lid);
        assertEq(tok.balanceOf(Y), y0 + 500);
        assertEq(_bal(), 0);
    }

    function test_bound_aSubscription_eightSigners_collectsOnTheWholeReceiptAlone() public {
        address w = co.wallet();
        (address[] memory eight, uint256[] memory pks) = _eight();
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 800, eight, now_() + WINDOW);
        uint256[] memory seven = new uint256[](7);
        for (uint256 i = 0; i < 7; i++) {
            seven[i] = pks[i];
        }
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receiptOf(seven, deal));
        uint256[] memory swapped = new uint256[](8);
        for (uint256 i = 0; i < 8; i++) {
            swapped[i] = pks[i];
        }
        (swapped[0], swapped[7]) = (swapped[7], swapped[0]);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receiptOf(swapped, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, receiptOf(pks, ~deal));
        book.collect(lid, receiptOf(pks, deal));
        assertEq(tok.balanceOf(w), 800);
    }

    /// A subscription whose money cannot be pulled reverts whole: no lock,
    /// no list, no number taken.
    function test_bound_aSubscriptionWhosePullFails_leavesNoLock() public {
        address P = address(0x2222);
        admit(co, P);
        tok.mint(P, 1e24); // no allowance to the book
        uint256 n0 = book.lockCount();
        vm.prank(P);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.subscribeAcross(address(tok), 100, 1, P, l1(S1), now_() + WINDOW);
        assertEq(book.lockCount(), n0);
        assertFalse(lockV(book, n0 + 1).live);
        assertEq(lockV(book, n0 + 1).amount, 0);
        assertEq(_bal(), 0);
        // the next lock takes the next number, and is the next subscription's alone
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 30, l1(S2), now_() + WINDOW);
        assertEq(lid, n0 + 1);
        assertEq(keccak256(abi.encode(lockV(book, lid).signers)), keccak256(abi.encode(l1(S2))));
        book.collect(lid, r1(k2, deal));
        assertEq(tok.balanceOf(co.wallet()), 30);
    }

    // ------------------------------------------------------------------
    // the tie, written before the company is called
    // ------------------------------------------------------------------

    /// Sales and holds interleaved, a subscription between: each sale's
    /// hold is tied to its own lock, every hold `freeze` made to none, even
    /// one under the deal and the signers of a sale that stands; each
    /// release pays its own lock alone.
    function test_bound_theTie_followsEachSale_andNoHoldOfFreeze() public {
        uint256 bidId = bidAcrossAs(X, 100, 10, l1(S1), WINDOW);
        approveBook(co, book, A, 10);
        uint256 until = now_() + WINDOW;
        (bytes32 d1, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 1, OUT);
        (bytes32 ds, uint256 ls) = subscribeAs(Y, 40, l1(S3), until); // a lock id between
        uint256 f2 = freezeAs(A, d1, Y, 1, l1(S2), until);
        (bytes32 d3, uint256 f3, uint256 l3_) = sellAcrossAs(A, bidId, 1, OUT2);
        uint256 f4 = freezeAs(A, keccak256("elsewhere"), Y, 1, l1(S2), until);
        uint256 f5 = freezeAs(A, d3, Y, 1, l1(S1), until); // the deal and the signers of a standing sale
        (bytes32 d6, uint256 f6, uint256 l6_) = sellAcrossAs(A, bidId, 1, OUT3);
        assertEq(f1, 1);
        assertEq(f6, 6);
        assertEq(l1_, 1);
        assertEq(ls, 2);
        assertEq(l3_, 3);
        assertEq(l6_, 4);
        assertEq(_tiedOf(f1), l1_);
        assertEq(_tiedOf(f2), 0);
        assertEq(_tiedOf(f3), l3_);
        assertEq(_tiedOf(f4), 0);
        assertEq(_tiedOf(f5), 0);
        assertEq(_tiedOf(f6), l6_);
        assertEq(_tiedOf(0), 0);
        assertEq(_tiedOf(7), 0);
        assertEq(_bal(), 1000 + 40);
        // holds of `freeze` pay nothing
        book.release(f5, r1(k1, d3));
        book.release(f2, r1(k2, d1));
        book.release(f4, r1(k2, keccak256("elsewhere")));
        assertEq(_bal(), 1040, "no hold of freeze paid anything");
        assertEq(co.seatsOf(Y), 3);
        assertTrue(lockV(book, l1_).live && lockV(book, l3_).live && lockV(book, l6_).live && lockV(book, ls).live);
        // each sale's release pays its own lock alone
        book.release(f6, r1(k1, d6));
        assertEq(tok.balanceOf(OUT3), 100);
        assertEq(tok.balanceOf(OUT) + tok.balanceOf(OUT2), 0);
        assertTrue(lockV(book, l1_).live && lockV(book, l3_).live && lockV(book, ls).live);
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), 100);
        assertEq(tok.balanceOf(OUT2), 0);
        assertTrue(lockV(book, l3_).live);
        book.release(f3, r1(k1, d3));
        assertEq(tok.balanceOf(OUT2), 100);
        assertEq(co.seatsOf(X), 3);
        assertTrue(lockV(book, ls).live, "the subscription's lock is no hold's");
        assertEq(_bal(), 700 + 40);
        book.collect(ls, r1(k3, ds));
        assertEq(_bal(), 700);
    }

    /// A sale the company refuses (no allowance, too few free seats) reverts
    /// whole: no hold, no lock, no tie left behind; the next hold and the
    /// next sale take the next numbers and their own ties.
    function test_bound_aRefusedSale_leavesNoTie_andTheNextNumbersRunOn() public {
        uint256 bidId = bidAcrossAs(X, 100, 10, l1(S1), WINDOW);
        uint256 until = now_() + WINDOW;
        approveBook(co, book, A, 1);
        (, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 1, OUT);
        // B has given the book no allowance
        vm.prank(B);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(bidId, 1, OUT2, untilOfBid(book, bidId));
        // B allows seven, holds six
        approveBook(co, book, B, 7);
        vm.prank(B);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.sellAcross(bidId, 7, OUT2, untilOfBid(book, bidId));
        assertEq(book.freezeCount(), f1);
        assertEq(book.lockCount(), l1_);
        assertEq(_tiedOf(f1 + 1), 0, "no tie left for the next hold");
        assertFalse(lockV(book, l1_ + 1).live);
        (,,,, uint256 left,,) = book.bidOf(bidId);
        assertEq(left, 9, "the bid is as it was");
        assertEq(_bal(), 1000);
        // the next hold is freeze's: tied to nothing, pays nothing
        approveBook(co, book, C, 1);
        uint256 f2 = freezeAs(C, keccak256("c"), Y, 1, l1(S2), until);
        assertEq(f2, f1 + 1);
        assertEq(_tiedOf(f2), 0);
        book.release(f2, r1(k2, keccak256("c")));
        assertEq(_bal(), 1000);
        // the next sale: the next numbers, tied to its own lock
        (bytes32 d3, uint256 f3, uint256 l3_) = sellAcrossAs(B, bidId, 2, OUT2);
        assertEq(f3, f2 + 1);
        assertEq(l3_, l1_ + 1);
        assertEq(_tiedOf(f3), l3_);
        book.release(f3, r1(k1, d3));
        assertEq(tok.balanceOf(OUT2), 200);
        assertEq(tok.balanceOf(OUT), 0);
        assertTrue(lockV(book, l1_).live);
    }

    // ------------------------------------------------------------------
    // a payee that refuses, on one chain
    // ------------------------------------------------------------------

    /// The payee takes the price only in the seller's own transaction.
    function test_bound_anOriginPayee_oneChain_theSellerIsPaidOnlyWithTheSeats() public {
        BoundHookTok h = new BoundHookTok();
        BoundOriginPayee payee = new BoundOriginPayee(A);
        give(MockERC20(address(h)), X, address(book), 1e24);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(h), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        uint256 x0 = h.balanceOf(X);
        approveBook(co, book, A, 3);
        uint256 until = now_() + WINDOW;
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, address(payee), untilOfBid(book, bidId));
        bytes[] memory rc = r1(k1, deal);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.prank(T, T);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.warp(until);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        assertEq(h.balanceOf(address(payee)), 0);
        uint256 snap = vm.snapshotState();
        // the seller's own release: price and seats together
        vm.prank(A, A);
        book.release(fid, rc);
        assertEq(h.balanceOf(address(payee)), 300);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(A), 7);
        vm.revertToState(snap);
        // or it waits: both go back
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(h.balanceOf(X), x0 + 300);
        assertEq(h.balanceOf(address(payee)), 0);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(X), 0);
    }

    /// The seller is the token's admin: it stops its own payee, then starts it again.
    function test_bound_anAdminSeller_oneChain_stopsItsPayee_andIsPaidOnlyWithTheSeats() public {
        BoundAdminTok at = new BoundAdminTok(A);
        give(MockERC20(address(at)), X, address(book), 1e24);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(at), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        uint256 x0 = at.balanceOf(X);
        approveBook(co, book, A, 3);
        uint256 until = now_() + WINDOW;
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, OUT, untilOfBid(book, bidId));
        vm.prank(A);
        at.setFrozen(OUT, true);
        bytes[] memory rc = r1(k1, deal);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.prank(T, T);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, rc);
        vm.warp(until);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, rc);
        uint256 snap = vm.snapshotState();
        // the seller starts its payee again in the last second and releases: price and seats together
        vm.prank(A);
        at.setFrozen(OUT, false);
        vm.prank(A, A);
        book.release(fid, rc);
        assertEq(at.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        vm.revertToState(snap);
        // or it keeps it stopped: both go back, the money to the buyer
        vm.warp(until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(at.balanceOf(X), x0 + 300);
        assertEq(at.balanceOf(OUT), 0);
        assertEq(co.seatsOf(A), 10);
    }

    // ------------------------------------------------------------------
    // random courses
    // ------------------------------------------------------------------

    struct Pair {
        bytes32 deal;
        uint256 fid;
        uint256 lid;
        uint256 until;
        uint256 n;
        address seller;
        address payee;
        bool released;
        bool returned;
    }

    /// What the book owes in `t`: the rest of the bid and every lock that stands.
    function _owedIn(MockERC20 t, uint256 bidId) internal view returns (uint256 sum) {
        (,,, uint256 price, uint256 left,,) = book.bidOf(bidId);
        sum = price * left;
        uint256 nl = book.lockCount();
        for (uint256 l = 1; l <= nl; l++) {
            LockV memory k = lockV(book, l);
            if (k.live && k.token == address(t)) sum += k.amount;
        }
    }

    /// Random n, price, hold and moments; random releases, collects, thaws
    /// and unlocks, the payees stopped and started at random. After every
    /// step the book holds what it owes; `collect` never moves anything; at
    /// the end every sale either paid its payee and moved its seats to the
    /// buyer, or returned its price and left its seats with the seller.
    function testFuzz_bound_eachSaleEndsWhole(uint256 seed) public {
        BoundAdminTok at = new BoundAdminTok(address(this));
        give(MockERC20(address(at)), X, address(book), 1e30);
        uint256 price = 1 + seed % 1e20;
        uint256 hold = 1 + (seed >> 72) % 5000;
        uint256 x0 = at.balanceOf(X); // before the escrow
        vm.prank(X);
        // the bid stands through every sale below; each sale holds for `hold` from its own second
        uint256 bidId = book.bidAcross(address(at), price, 12, X, l1(S1), vm.getBlockTimestamp() + 4 * hold);
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        Pair[3] memory ps;
        address[3] memory payees = [OUT, OUT2, OUT3];
        // one sale of B's (six seats) at most, the rest A's (ten)
        uint256 bAt = (seed >> 100) % 4; // 3: no sale of B's
        for (uint256 i = 0; i < 3; i++) {
            ps[i].seller = i == bAt ? B : A;
            ps[i].n = 1 + (seed >> (104 + 2 * i)) % 3;
            ps[i].payee = payees[i];
            vm.prank(ps[i].seller);
            (ps[i].deal, ps[i].fid, ps[i].lid) = book.sellAcross(bidId, ps[i].n, ps[i].payee, now_() + hold);
            ps[i].until = lockV(book, ps[i].lid).until;
            vm.warp(now_() + (seed >> (112 + 8 * i)) % (hold + 1));
        }
        assertEq(at.balanceOf(address(book)), _owedIn(at, bidId));
        for (uint256 step = 0; step < 24; step++) {
            uint256 r = uint256(keccak256(abi.encode(seed, step)));
            uint256 i = r % 3;
            Pair memory p = ps[i];
            uint256 what = (r >> 8) % 6;
            uint256 b0 = at.balanceOf(address(book));
            uint256 pay0 = at.balanceOf(p.payee);
            if (what == 0) {
                uint256 xs = co.seatsOf(X);
                try book.release(p.fid, r1(k1, p.deal)) {
                    ps[i].released = true;
                    assertEq(at.balanceOf(p.payee), pay0 + price * p.n, "the release paid the price");
                    assertEq(co.seatsOf(X), xs + p.n, "and moved the seats");
                } catch {
                    assertEq(at.balanceOf(address(book)), b0, "a refused release moved no money");
                    assertEq(co.seatsOf(X), xs, "and no seat");
                }
            } else if (what == 1) {
                LockV memory k = lockV(book, p.lid);
                bytes4 want = !k.live
                    ? ChelekBook.NotLive.selector
                    : now_() > k.until
                        ? ChelekBook.TooLate.selector
                        : (co.standing() != 0 ? ChelekBook.TooEarly.selector : ChelekBook.BadReceipt.selector);
                vm.prank((r >> 16) % 2 == 0 ? p.seller : X);
                vm.expectRevert(want);
                book.collect(p.lid, r1(k1, p.deal));
                assertEq(at.balanceOf(address(book)), b0, "collect moved no money");
                assertEq(at.balanceOf(p.payee), pay0);
            } else if (what == 2) {
                try book.thaw(p.fid) {} catch {}
            } else if (what == 3) {
                try book.unlock(p.lid) {
                    ps[i].returned = true;
                } catch {}
            } else if (what == 4) {
                at.setFrozen(p.payee, !at.frozen(p.payee));
            } else {
                vm.warp(now_() + (r >> 24) % (hold / 2 + 2));
            }
            assertEq(at.balanceOf(address(book)), _owedIn(at, bidId), "the book holds what it owes");
            assertFalse(ps[i].released && ps[i].returned, "paid and returned");
        }
        // everything left ends
        vm.warp(now_() + hold + 1);
        for (uint256 i = 0; i < 3; i++) {
            try book.thaw(ps[i].fid) {} catch {}
            if (lockV(book, ps[i].lid).live) {
                book.unlock(ps[i].lid);
                ps[i].returned = true;
            }
        }
        assertEq(at.balanceOf(address(book)), _owedIn(at, bidId));
        uint256 toX;
        uint256 paid;
        for (uint256 i = 0; i < 3; i++) {
            Pair memory p = ps[i];
            assertFalse(lockV(book, p.lid).live);
            assertFalse(freezeV(book, p.fid).live);
            uint256 got = at.balanceOf(p.payee);
            if (p.released) {
                assertFalse(p.returned);
                assertEq(got, price * p.n, "released: the payee has the price");
                toX += p.n;
                paid += got;
            } else {
                assertTrue(p.returned);
                assertEq(got, 0, "returned: the payee has nothing");
            }
        }
        assertEq(co.seatsOf(X), toX, "the buyer holds exactly the seats of the sales that paid");
        assertEq(co.seatsOf(A) + co.seatsOf(B) + toX, 16, "the sellers kept every other seat");
        (,,,, uint256 left,,) = book.bidOf(bidId);
        assertEq(x0 - at.balanceOf(X), paid + price * left, "the buyer paid exactly the sales that moved");
        (uint256 heldA,) = heldBy(co, A, address(book));
        (uint256 heldB,) = heldBy(co, B, address(book));
        assertEq(heldA + heldB, 0);
    }
}

/// Two chains: the sale on the chain of the money, the hold on the other.
/// A payee that refuses on the chain of the money leaves the buyer the
/// seats it took elsewhere by its receipt (the seller's own doing) and,
/// there, either both price and seats moved together by the seller's own
/// release, or both back.
contract BookBoundTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("bound, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("bound, chain 10")));
        bookA = ChelekBook(bookLogic.open(address(coA)));
        bookB = ChelekBook(bookLogic.open(address(coB)));
        Chelek[2] memory both = [coA, coB];
        uint256[2] memory chains = [CH_A, CH_B];
        for (uint256 i = 0; i < 2; i++) {
            vm.chainId(chains[i]);
            bind(both[i], A, FA);
            bind(both[i], B, FB);
            bind(both[i], C, FC);
            admit(both[i], X);
        }
        vm.chainId(CH_A);
        _unanimous(coA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(coB)))));
        vm.chainId(CH_B);
        _unanimous(coB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(coA)))));
        vm.chainId(CH_A);
    }

    function _unanimous(Chelek c, Chelek.Call[] memory calls) internal {
        uint256 id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        vm.prank(C);
        c.affirm(id);
        c.executeProposal(id);
    }

    /// The sale on chain 1 in `t` to `payee`, the hold on chain 10, the
    /// receipt carried to chain 10 first, where the seats move.
    function _course(MockERC20 t, address payee)
        internal
        returns (bytes32 deal, uint256 fA, uint256 lockA, uint256 untilA, uint256 x0)
    {
        vm.chainId(CH_A);
        give(t, X, address(bookA), 1e24);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(t), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        x0 = t.balanceOf(X);
        approveBook(coA, bookA, A, 3);
        untilA = now_() + 2 * WINDOW;
        vm.prank(A);
        (deal, fA, lockA) = bookA.sellAcross(bidId, 3, payee, untilOfBid(bookA, bidId));
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        uint256 fB = bookB.freeze(deal, X, 3, l1(S1), now_() + WINDOW);
        vm.prank(X, X);
        bookB.release(fB, r1(k1, deal));
        assertEq(coB.seatsOf(X), 3, "chain 10: the seats moved on the receipt");
        vm.chainId(CH_A);
    }

    function _refusedOnA(bytes32 deal, uint256 fA, uint256 lockA, uint256 untilA) internal {
        bytes[] memory rc = r1(k1, deal);
        vm.prank(X, X);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, rc);
        vm.prank(T, T);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        bookA.release(fA, rc);
        vm.warp(untilA);
        vm.prank(A, A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockA, rc);
    }

    function _bothBackOnA(MockERC20 t, address payee, uint256 fA, uint256 lockA, uint256 untilA, uint256 x0)
        internal
    {
        vm.warp(untilA + 1);
        bookA.thaw(fA);
        bookA.unlock(lockA);
        assertEq(t.balanceOf(X), x0 + 300, "chain 1: the buyer has its price back");
        assertEq(t.balanceOf(payee), 0, "chain 1: the seller has nothing");
        assertEq(coA.seatsOf(A), 10, "chain 1: the seller keeps its seats");
        assertEq(coA.seatsOf(X), 0);
        assertEq(coB.seatsOf(X), 3, "chain 10: the buyer keeps the seats the seller let go");
    }

    function test_bound_twoChains_anOriginPayee_paidOnlyWithTheSeats() public {
        vm.chainId(CH_A);
        BoundHookTok h = new BoundHookTok();
        BoundOriginPayee payee = new BoundOriginPayee(A);
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 untilA, uint256 x0) =
            _course(MockERC20(address(h)), address(payee));
        _refusedOnA(deal, fA, lockA, untilA);
        uint256 snap = vm.snapshotState();
        vm.prank(A, A);
        bookA.release(fA, r1(k1, deal));
        assertEq(h.balanceOf(address(payee)), 300);
        assertEq(coA.seatsOf(X), 3);
        assertEq(coA.seatsOf(A), 7);
        vm.revertToState(snap);
        _bothBackOnA(MockERC20(address(h)), address(payee), fA, lockA, untilA, x0);
    }

    function test_bound_twoChains_anAdminSeller_paidOnlyWithTheSeats() public {
        vm.chainId(CH_A);
        BoundAdminTok at = new BoundAdminTok(A);
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 untilA, uint256 x0) = _course(MockERC20(address(at)), OUT);
        vm.prank(A);
        at.setFrozen(OUT, true);
        _refusedOnA(deal, fA, lockA, untilA);
        uint256 snap = vm.snapshotState();
        vm.prank(A);
        at.setFrozen(OUT, false);
        vm.prank(A, A);
        bookA.release(fA, r1(k1, deal));
        assertEq(at.balanceOf(OUT), 300);
        assertEq(coA.seatsOf(X), 3);
        vm.revertToState(snap);
        _bothBackOnA(MockERC20(address(at)), OUT, fA, lockA, untilA, x0);
    }
}
