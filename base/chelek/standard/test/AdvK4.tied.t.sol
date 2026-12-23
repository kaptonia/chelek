// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token that answers false to every `transferFrom` while it is set to.
contract AdvK4FalseTok is MockERC20 {
    bool public refuse;

    function setRefuse(bool r) external {
        refuse = r;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        if (refuse) return false;
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// A token whose `transferFrom` tries, in the middle of a subscription's
/// pull, to collect the very lock that subscription is making, and records
/// the book's answer; then it moves the money as a plain token does.
contract AdvK4PeekTok is MockERC20 {
    ChelekBook public b;
    uint256 public target;
    bytes[] internal sigs;
    bytes4 public answer;
    bool public tried;

    function arm(ChelekBook b_, uint256 target_, bytes[] memory s) external {
        b = b_;
        target = target_;
        delete sigs;
        for (uint256 i = 0; i < s.length; i++) {
            sigs.push(s[i]);
        }
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        if (address(b) != address(0) && !tried) {
            tried = true;
            (bool ok, bytes memory ret) = address(b).call(abi.encodeCall(ChelekBook.collect, (target, sigs)));
            answer = ok ? bytes4(0xffffffff) : bytes4(ret);
        }
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// A token whose issuer can pause every move and block any address.
contract AdvK4AdminTok is MockERC20 {
    address public admin;
    bool public paused;
    mapping(address => bool) public blocked;

    constructor(address a) {
        admin = a;
    }

    function setPaused(bool p) external {
        require(msg.sender == admin, "admin");
        paused = p;
    }

    function setBlocked(address who, bool on) external {
        require(msg.sender == admin, "admin");
        blocked[who] = on;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!paused && !blocked[msg.sender] && !blocked[to], "stopped");
        _move(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        require(!paused && !blocked[from] && !blocked[to], "stopped");
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// ADV, round 4 of the revision of 2026-12-12: the code the third round's
/// fold wrote (the lock of a sale across chains names no signers; `_lock`
/// writes none and `subscribe` writes its own before its pull; the hold
/// `sellAcross` makes is tied to its lock before the company is called).
contract AdvK4Tied is AcrossBase {
    address internal constant OUT2 = address(0x7778);

    function setUp() public {
        setUpAcross();
    }

    function _eqList(address[] memory a, address[] memory b) internal pure returns (bool) {
        if (a.length != b.length) return false;
        for (uint256 i = 0; i < a.length; i++) {
            if (a[i] != b[i]) return false;
        }
        return true;
    }

    /// Holds and locks of every kind made in an interleaved order, a sale
    /// that reverts at the company in between: each hold `sellAcross` made
    /// pays exactly the lock made with it and no other; a hold `freeze`
    /// made pays nothing, the one made right after the reverted sale among
    /// them; each kind of lock lists the signers it waits on.
    function test_advk4_tiesAlign_underInterleaving_andARevertedSale() public {
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 2);
        uint256 bid1 = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        uint256 bid2 = bidAcrossAs(Y, 200, 3, l2(S2, S3), WINDOW);
        uint256 until = now_() + WINDOW / 2;
        // a hold freeze makes, under the deal a lock will soon open
        bytes32 future = specDeal(block.chainid, address(book), 1);
        uint256 f1 = freezeAs(A, future, X, 1, l1(S1), until);
        (bytes32 d1, uint256 f2, uint256 lk1) = sellAcrossAs(A, bid1, 2, OUT);
        assertEq(d1, future);
        (bytes32 d2, uint256 lk2) = subscribeAs(Z, 77, l1(S3), now_() + WINDOW);
        // B sells beyond its allowance: the company refuses the hold, and nothing of the sale stays
        vm.prank(B);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(bid2, 3, OUT2, untilOfBid(book, bid2));
        assertEq(book.lockCount(), 2);
        assertEq(book.freezeCount(), 2);
        // the next hold is a freeze's, and is tied to nothing
        uint256 f3 = freezeAs(B, d2, Z, 1, l1(S3), until);
        assertEq(f3, 3);
        (bytes32 d3, uint256 f4, uint256 lk3) = sellAcrossAs(B, bid2, 1, OUT2);
        (bytes32 d4, uint256 f5, uint256 lk4) = sellAcrossAs(A, bid1, 1, OUT);
        assertEq(lk3, 3);
        assertEq(lk4, 4);
        assertEq(f4, 4);
        assertEq(f5, 5);
        // the signers each lock lists
        assertEq(lockV(book, lk1).signers.length, 0, "a sale's lock names none");
        assertEq(lockV(book, lk3).signers.length, 0);
        assertEq(lockV(book, lk4).signers.length, 0);
        assertTrue(_eqList(lockV(book, lk2).signers, l1(S3)), "a subscription names its own");
        assertTrue(_eqList(freezeV(book, f4).signers, l2(S2, S3)), "a sale's hold names the bid's");
        // every collect on a sale's lock answers BadReceipt, whatever is shown
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk1, r1(k1, d1));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk3, r2(k2, k3, d3));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk4, new bytes[](0));
        // the freeze's hold under the sale's deal pays nothing
        uint256 out0 = tok.balanceOf(OUT);
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), out0);
        assertTrue(lockV(book, lk1).live);
        // the freeze's hold right after the reverted sale pays nothing either
        uint256 w0 = tok.balanceOf(co.wallet());
        book.release(f3, r1(k3, d2));
        assertEq(tok.balanceOf(co.wallet()), w0);
        assertTrue(lockV(book, lk2).live);
        // each sale's hold pays its own lock and moves its own seats
        book.release(f5, r1(k1, d4));
        assertEq(tok.balanceOf(OUT), out0 + 100);
        assertTrue(lockV(book, lk1).live, "the first sale's lock still waits");
        assertFalse(lockV(book, lk4).live);
        book.release(f2, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), out0 + 300);
        book.release(f4, r2(k2, k3, d3));
        assertEq(tok.balanceOf(OUT2), 200);
        book.collect(lk2, r1(k3, d2));
        assertEq(tok.balanceOf(co.wallet()), w0 + 77);
        // A 10 - 1 - 2 - 1, B 6 - 1 - 1; X 1 + 2 + 1, Y 1, Z 1
        assertEq(co.seatsOf(A), 6);
        assertEq(co.seatsOf(B), 4);
        assertEq(co.seatsOf(X), 4);
        assertEq(co.seatsOf(Y), 1);
        assertEq(co.seatsOf(Z), 1);
        assertEq(co.seatsOf(address(book)), 0);
        // what is left in the book is what the two bids still escrow
        assertEq(tok.balanceOf(address(book)), 2 * 100 + 2 * 200);
    }

    /// `collect` on each kind of lock, and its order of refusals:
    /// `NotLive`, then `TooLate`, then `BadReceipt`.
    function test_advk4_collect_threeKinds_andTheOrderOfRefusals() public {
        approveBook(co, book, A, 10);
        // a sale's lock: BadReceipt while it stands and its time lasts, at its last second too
        uint256 bid1 = bidAcrossAs(X, 100, 4, l1(S1), WINDOW);
        (bytes32 d1, uint256 f1, uint256 lk1) = sellAcrossAs(A, bid1, 1, OUT);
        (bytes32 d2,, uint256 lk2) = sellAcrossAs(A, bid1, 1, OUT);
        bytes[] memory forged = new bytes[](1);
        forged[0] = new bytes(65);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk1, forged);
        vm.warp(now_() + WINDOW);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk1, r1(k1, d1));
        // released, it is not live
        book.release(f1, r1(k1, d1));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk1, r1(k1, d1));
        // the next second the other sale's lock is too late, whatever is shown
        vm.warp(now_() + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lk2, r1(k1, d2));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lk2, new bytes[](0));
        book.unlock(lk2);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk2, new bytes[](0));
        // a subscription's lock: its own signers, and theirs alone
        (bytes32 d3, uint256 lk3) = subscribeAs(Y, 500, l2(S2, S3), now_() + WINDOW);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk3, r1(k2, d3));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk3, r2(k3, k2, d3));
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lk3, r2(k2, k3, d3));
        assertEq(tok.balanceOf(co.wallet()), w0 + 500);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk3, r2(k2, k3, d3));
        // a subscription with no signers: no receipt collects it
        (bytes32 d4, uint256 lk4) = subscribeAs(Y, 60, noSigners(), now_() + WINDOW);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk4, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk4, r2(k2, k3, d4));
        assertEq(tok.balanceOf(co.wallet()), w0 + 500);
        assertTrue(lockV(book, lk4).live);
    }

    /// A subscription whose pull fails leaves no lock, no deal and no list
    /// behind: the next subscription takes the same lock id, deal and list
    /// slot, and waits on its own signers.
    function test_advk4_subscribe_aFailedPull_leavesNothing() public {
        AdvK4FalseTok ft = new AdvK4FalseTok();
        ft.mint(Y, 1e24);
        vm.prank(Y);
        ft.approve(address(book), type(uint256).max);
        ft.setRefuse(true);
        vm.prank(Y);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.subscribeAcross(address(ft), 500, 1, Y, l1(S2), now_() + WINDOW);
        assertEq(book.lockCount(), 0);
        ft.setRefuse(false);
        vm.prank(Y);
        (bytes32 deal, uint256 lid) = book.subscribeAcross(address(ft), 500, 1, Y, l1(S3), now_() + WINDOW);
        assertEq(lid, 1);
        assertEq(deal, specDeal(block.chainid, address(book), 1));
        assertTrue(_eqList(lockV(book, lid).signers, l1(S3)));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k2, deal));
        book.collect(lid, r1(k3, deal));
        assertEq(ft.balanceOf(co.wallet()), 500);
    }

    /// Inside a subscription's pull the lock already names its signers and
    /// stands, but every entry of the book is locked: the token's attempt
    /// to collect it then and there is refused, and the lock waits whole.
    function test_advk4_subscribe_theLockIsUnderTheBooksLockDuringThePull() public {
        AdvK4PeekTok pt = new AdvK4PeekTok();
        pt.mint(Y, 1e24);
        vm.prank(Y);
        pt.approve(address(book), type(uint256).max);
        bytes32 deal = specDeal(block.chainid, address(book), 1);
        pt.arm(book, 1, r1(k2, deal));
        vm.prank(Y);
        (bytes32 d, uint256 lid) = book.subscribeAcross(address(pt), 500, 1, Y, l1(S2), now_() + WINDOW);
        assertEq(d, deal);
        assertEq(pt.answer(), ChelekBook.Reentered.selector);
        assertTrue(lockV(book, lid).live);
        assertEq(pt.balanceOf(address(book)), 500);
        book.collect(lid, r1(k2, deal));
        assertEq(pt.balanceOf(co.wallet()), 500);
    }

    /// The head target under an issuer's pause, the issuer a third party:
    /// paused through the last second, every release fails; after it the
    /// seats come back at once, and the money once the issuer lets it move.
    /// Under a pause lifted inside the time, the release pays and moves together.
    function test_advk4_issuerPause_stopsBoth_andNeitherGoesWithoutTheOther() public {
        address issuer = address(0x15500E);
        AdvK4AdminTok at = new AdvK4AdminTok(issuer);
        at.mint(X, 1e24);
        vm.prank(X);
        at.approve(address(book), type(uint256).max);
        approveBook(co, book, A, 6);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(at), 100, 6, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        vm.prank(A);
        (bytes32 d1, uint256 f1, uint256 lk1) = book.sellAcross(bidId, 3, OUT, untilOfBid(book, bidId));
        vm.prank(A);
        (bytes32 d2, uint256 f2,) = book.sellAcross(bidId, 3, OUT2, untilOfBid(book, bidId));
        uint256 until = now_() + WINDOW;
        vm.prank(issuer);
        at.setPaused(true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f1, r1(k1, d1));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f2, r1(k1, d2));
        // the pause lifts inside the time for the second sale alone
        vm.prank(issuer);
        at.setPaused(false);
        book.release(f2, r1(k1, d2));
        assertEq(at.balanceOf(OUT2), 300);
        assertEq(co.seatsOf(X), 3);
        vm.prank(issuer);
        at.setPaused(true);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f1, r1(k1, d1));
        vm.warp(until + 1);
        book.thaw(f1);
        assertEq(co.seatsOf(A), 7, "the first sale's seats are back");
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.unlock(lk1);
        vm.prank(issuer);
        at.setPaused(false);
        uint256 x0 = at.balanceOf(X);
        book.unlock(lk1);
        assertEq(at.balanceOf(X), x0 + 300);
        assertEq(at.balanceOf(OUT), 0);
        assertEq(at.balanceOf(address(book)), 0);
        assertEq(co.seatsOf(X), 3);
    }

    /// A buyer that administers its token blocks the seller's payee: on the
    /// chain of the money the release fails whole and both come back after
    /// the last second (the limit the book document states for the other
    /// chains is the buyer's to take there, never here).
    function test_advk4_buyerAdministeredToken_onTheChainOfTheMoney_bothComeBack() public {
        AdvK4AdminTok at = new AdvK4AdminTok(X);
        at.mint(X, 1e24);
        vm.prank(X);
        at.approve(address(book), type(uint256).max);
        approveBook(co, book, A, 3);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(at), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        vm.prank(A);
        (bytes32 d, uint256 f, uint256 lk) = book.sellAcross(bidId, 3, OUT, untilOfBid(book, bidId));
        uint256 until = now_() + WINDOW;
        vm.prank(X);
        at.setBlocked(OUT, true);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f, r1(k1, d));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, r1(k1, d));
        vm.warp(until + 1);
        book.thaw(f);
        book.unlock(lk);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(X), 0);
        assertEq(at.balanceOf(OUT), 0);
        assertEq(at.balanceOf(X), 1e24);
    }

    /// The payee is the book itself or the token: the payment can never be
    /// made, so the release never goes; the seller's choice hurts the seller
    /// alone, and both come back.
    function test_advk4_aPayeeThatCanNeverBePaid_bothComeBack() public {
        approveBook(co, book, A, 4);
        uint256 bidId = bidAcrossAs(X, 100, 4, l1(S1), WINDOW);
        (bytes32 d1, uint256 f1, uint256 lk1) = sellAcrossAs(A, bidId, 2, address(book));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(f1, r1(k1, d1));
        uint256 x0 = tok.balanceOf(X);
        vm.warp(now_() + WINDOW + 1);
        book.thaw(f1);
        book.unlock(lk1);
        assertEq(tok.balanceOf(X), x0 + 200);
        assertEq(co.seatsOf(A), 10);
        assertEq(tok.balanceOf(address(book)), 200, "the rest of the bid");
    }

    // the fuzz's record of each sale
    uint256[] internal sFid;
    uint256[] internal sLid;
    bytes32[] internal sDeal;
    uint256[] internal sBid;
    uint256[] internal sDue;
    uint8[] internal sEnd; // 0 standing, 1 released, 2 thawed

    /// Bounded fuzz over many sales into two bids by two sellers, holds
    /// freeze makes under the same deals, and releases, thaws, unlocks and
    /// collects at random seconds: for every sale, its price reached its
    /// payee if and only if its hold ended by its release; collect never
    /// pays a sale's lock; the book never holds a seat; at the end the
    /// book's balance is what the bids still escrow.
    function testFuzz_advk4_everySale_paidIffReleased(uint256 seed) public {
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        // the bids stand through the whole play; each sale holds for its own term, 600 or 900 seconds
        uint256[2] memory bids = [bidAcrossAs(X, 7, 40, l1(S1), 20_600), bidAcrossAs(Y, 11, 40, l2(S2, S3), 20_900)];
        address[2] memory buyers = [X, Y];
        address[2] memory sellers = [A, B];
        uint256 freezes;
        for (uint256 step = 0; step < 48; step++) {
            seed = uint256(keccak256(abi.encode(seed, step)));
            uint256 op = seed % 6;
            uint256 nSales = sFid.length;
            if (op == 0 && nSales < 16) {
                uint256 which = (seed >> 8) % 2;
                address seller = sellers[(seed >> 16) % 2];
                uint256 n = 1 + (seed >> 24) % 3;
                (,,,, uint256 left,,) = book.bidOf(bids[which]);
                (, uint256 held) = co.heldSeats(seller, address(book));
                if (n > left || n > co.seatsOf(seller) - held || n > co.seatAllowance(seller, address(book))) continue;
                vm.prank(seller);
                (bytes32 d, uint256 f, uint256 l) = book.sellAcross(bids[which], n, address(uint160(0xE000 + nSales)), now_() + (which == 0 ? 600 : 900));
                sFid.push(f);
                sLid.push(l);
                sDeal.push(d);
                sBid.push(which);
                sDue.push(n * (which == 0 ? 7 : 11));
                sEnd.push(0);
                freezes++;
            } else if (op == 1 && nSales != 0) {
                // a hold freeze makes under a sale's deal, of either seller's free seats, to that sale's buyer
                uint256 s = (seed >> 8) % nSales;
                address seller = sellers[(seed >> 16) % 2];
                (, uint256 held) = co.heldSeats(seller, address(book));
                if (co.seatsOf(seller) - held == 0 || co.seatAllowance(seller, address(book)) == 0) continue;
                address[] memory signers = sBid[s] == 0 ? l1(S1) : l2(S2, S3);
                vm.prank(seller);
                book.freeze(sDeal[s], buyers[sBid[s]], 1, signers, now_() + 1 + (seed >> 24) % 900);
                freezes++;
            } else if (op == 2 && nSales != 0) {
                uint256 s = (seed >> 8) % nSales;
                bytes[] memory rc = sBid[s] == 0 ? r1(k1, sDeal[s]) : r2(k2, k3, sDeal[s]);
                (bool cok,) = address(book).call(abi.encodeCall(ChelekBook.collect, (sLid[s], rc)));
                assertFalse(cok, "collect never pays a sale's lock");
                (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.release, (sFid[s], rc)));
                ok;
            } else if (op == 3) {
                vm.warp(now_() + (seed >> 8) % 400);
            } else if (op == 4 && nSales != 0) {
                uint256 s = (seed >> 8) % nSales;
                (bool ok1,) = address(book).call(abi.encodeCall(ChelekBook.thaw, (sFid[s])));
                (bool ok2,) = address(book).call(abi.encodeCall(ChelekBook.unlock, (sLid[s])));
                (ok1, ok2);
            } else if (op == 5 && freezes != 0) {
                // any hold by its number, with its own signers' receipt of its deal
                uint256 f = 1 + (seed >> 8) % freezes;
                (,,, bytes32 d, address[] memory signers,,) = book.freezeOf(f);
                bytes[] memory rc = signers.length == 1 ? r1(k1, d) : r2(k2, k3, d);
                (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.release, (f, rc)));
                ok;
            }
            _checkSales();
        }
        vm.warp(now_() + 2000);
        for (uint256 f = 1; f <= freezes; f++) {
            (,,,,,, bool live) = book.freezeOf(f);
            if (live) book.thaw(f);
        }
        for (uint256 s = 0; s < sLid.length; s++) {
            if (lockV(book, sLid[s]).live) book.unlock(sLid[s]);
        }
        _checkSales();
        for (uint256 s = 0; s < sLid.length; s++) {
            assertTrue(sEnd[s] != 0, "every sale ended");
        }
        (,,,, uint256 left0,,) = book.bidOf(bids[0]);
        (,,,, uint256 left1,,) = book.bidOf(bids[1]);
        assertEq(tok.balanceOf(address(book)), 7 * left0 + 11 * left1, "the book holds the bids' escrow alone");
        (, uint256 heldA) = co.heldSeats(A, address(book));
        (, uint256 heldB) = co.heldSeats(B, address(book));
        assertEq(heldA + heldB, 0);
    }

    /// Classifies each sale's end by the second its hold ended, and checks
    /// that the payee was paid, whole, exactly where the hold was released.
    function _checkSales() internal {
        for (uint256 s = 0; s < sFid.length; s++) {
            (,,,,, uint256 until, bool flive) = book.freezeOf(sFid[s]);
            if (sEnd[s] == 0 && !flive) sEnd[s] = now_() <= until ? 1 : 2;
            uint256 paid = tok.balanceOf(address(uint160(0xE000 + s)));
            LockV memory k = lockV(book, sLid[s]);
            if (sEnd[s] == 1) {
                assertEq(paid, sDue[s], "released, so paid whole");
                assertFalse(k.live);
            } else {
                assertEq(paid, 0, "not released, so not paid");
            }
            if (flive && now_() <= until) assertTrue(k.live, "a hold in its time keeps its lock");
        }
        assertEq(co.seatsOf(address(book)), 0);
    }
}
