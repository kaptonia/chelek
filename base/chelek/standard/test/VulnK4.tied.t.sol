// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

interface IK4Hook {
    function onReceived(address from, uint256 value) external;
    function onPulled(address to, uint256 value) external;
}

/// A token that calls back the receiver of every transfer and the payer of
/// every transferFrom, where they are contracts.
contract K4HookTok is MockERC20 {
    mapping(address => bool) public hooked;

    function hook(address a) external {
        hooked[a] = true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (hooked[to]) IK4Hook(to).onReceived(msg.sender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        if (hooked[from]) IK4Hook(from).onPulled(to, value);
        return true;
    }
}

/// A contract party: a seller that is its own payee, or a subscriber that is
/// its own payer. In the token's call back it tries every road around the
/// book's rule that the price of a sale across chains leaves only with the seats.
contract K4Party is IK4Hook {
    Chelek public co;
    ChelekBook public book;
    uint256 public mode; // 0 accept quietly; 1 try every way round; 2 refuse
    uint256 public fid;
    uint256 public lid;
    bytes[] internal _sigs;
    uint256 public got; // entries that answered inside the call back
    uint256 public tried;

    constructor(Chelek c, ChelekBook b) {
        co = c;
        book = b;
    }

    function setUp_(uint256 m, uint256 f, uint256 l, bytes[] memory s) external {
        mode = m;
        fid = f;
        lid = l;
        delete _sigs;
        for (uint256 i = 0; i < s.length; i++) {
            _sigs.push(s[i]);
        }
    }

    function bindSelf() external {
        co.bindWallet(address(this), address(0));
        co.acceptFunding(address(this));
    }

    function approveSeats(uint256 n) external {
        co.approveSeats(address(book), n);
    }

    function approveTok(address t) external {
        MockERC20(t).approve(address(book), type(uint256).max);
    }

    function sellAcross(uint256 bidId, uint256 n) external returns (bytes32 deal, uint256 f, uint256 l) {
        (,,,,, uint256 until,) = book.bidOf(bidId);
        (deal, f, l) = book.sellAcross(bidId, n, address(this), until);
    }

    function subscribe(address t, uint256 amount, address[] calldata signers, uint256 until)
        external
        returns (bytes32 deal, uint256 l)
    {
        (deal, l) = book.subscribeAcross(t, amount, 1, address(this), signers, until);
    }

    function _everyRoad() internal {
        bytes[] memory s = _sigs;
        tried++;
        try book.collect(lid, s) {
            got++;
        } catch {}
        try book.collect(lid, new bytes[](0)) {
            got++;
        } catch {}
        try book.release(fid, s) {
            got++;
        } catch {}
        try book.unlock(lid) {
            got++;
        } catch {}
        try book.thaw(fid) {
            got++;
        } catch {}
        // the seats on the book's hold: no road moves them to anyone else
        try co.transferSeats(address(0xdead), 1) {
            got++;
        } catch {}
    }

    function onReceived(address, uint256) external {
        if (mode == 1) _everyRoad();
        if (mode == 2) revert("refused");
    }

    function onPulled(address, uint256) external {
        if (mode == 1) _everyRoad();
        if (mode == 2) revert("refused");
    }
}

/// The fourth round's attack on the new code of the book: the lock of a sale
/// across chains names no signers and is paid by the release of its hold
/// alone; `subscribe` writes its signers after the lock and before the pull;
/// `sellAcross` ties the hold to be made before it calls the company.
contract VulnK4TiedTest is AcrossBase {
    uint256 internal constant TIED_SLOT = 10; // ChelekBook._tied
    uint256 internal constant FREEZECOUNT_SLOT = 5;
    uint256 internal constant LOCKCOUNT_SLOT = 4;
    uint256 internal constant SETCOUNT_SLOT = 6;

    uint256 internal bid1;

    function setUp() public {
        setUpAcross();
        // X bids across chains: 5 seats at 100, its signer S1, a hold of 1,000 seconds
        bid1 = bidAcrossAs(X, 100, 5, l1(S1), 1000);
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        approveBook(co, book, C, 4);
    }

    function tiedOf(uint256 freezeId) internal view returns (uint256) {
        return uint256(vm.load(address(book), keccak256(abi.encode(freezeId, TIED_SLOT))));
    }

    function slotOf(uint256 s) internal view returns (uint256) {
        return uint256(vm.load(address(book), bytes32(s)));
    }

    function test_k4_layout_matchesTheCounters() public {
        sellAcrossAs(A, bid1, 1, OUT);
        subscribeAs(Y, 7, l2(S2, S3), now_() + 100);
        assertEq(slotOf(FREEZECOUNT_SLOT), book.freezeCount());
        assertEq(slotOf(LOCKCOUNT_SLOT), book.lockCount());
        assertEq(slotOf(SETCOUNT_SLOT), 2); // the bid's list, the subscription's
        assertEq(tiedOf(1), 1);
    }

    // ---- collect on the three kinds of lock ----

    function test_k4_saleLock_collectRefusesEveryReceipt_inOrder() public {
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 3, OUT);
        LockV memory k = lockV(book, lid);
        assertEq(k.signers.length, 0);
        assertEq(k.payer, X);
        assertEq(k.payee, OUT);
        assertEq(k.amount, 300);
        assertFalse(k.paid);
        assertTrue(k.live);
        FreezeV memory f = freezeV(book, fid);
        assertEq(f.signers.length, 1);
        assertEq(f.signers[0], S1);

        // no receipt of any shape answers the lock itself
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r2(k1, k2, deal));
        bytes[] memory junk = new bytes[](1);
        junk[0] = new bytes(65);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, junk);
        // in the last second too
        vm.warp(k.until);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        // the order of refusals: TooLate past until, NotLive once ended
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 0);
    }

    function test_k4_saleLock_releasedInTheLastSecond_thenCollectIsNotLive() public {
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 2, OUT);
        vm.warp(lockV(book, lid).until);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 2);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(now_() + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(fid);
    }

    function test_k4_lockOf_threeKinds() public {
        (, , uint256 saleLock) = sellAcrossAs(A, bid1, 1, OUT);
        (, uint256 subLock) = subscribeAs(Y, 9, l2(S2, S3), now_() + 5000);
        (bytes32 bareDeal, uint256 bareLock) = subscribeAs(X, 3, 4, noSigners(), now_() + 5000);
        assertEq(lockV(book, saleLock).signers.length, 0);
        address[] memory s = lockV(book, subLock).signers;
        assertEq(s.length, 2);
        assertEq(s[0], S2);
        assertEq(s[1], S3);
        LockV memory a = lockV(book, bareLock);
        assertEq(a.signers.length, 0);
        assertEq(a.payer, X);
        assertEq(a.amount, 12);
        assertEq(termsV(book, bareLock).seats, 4);
        // each answers its own receipt; the sale's lock and the subscription with no signers none
        bytes32 subDeal = lockV(book, subLock).deal;
        book.collect(subLock, r2(k2, k3, subDeal));
        bytes32 saleDeal = lockV(book, saleLock).deal;
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(saleLock, r1(k1, saleDeal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(bareLock, r1(k1, bareDeal));
    }

    // ---- the tie: every hold to its own lock, and no other ----

    function test_k4_tie_interleavedWithFreezeAndSubscribe() public {
        bytes32 any = keccak256("any deal");
        uint256 f1 = freezeAs(B, any, X, 1, l1(S1), now_() + 500); // a plain hold first
        (bytes32 d2, uint256 f2, uint256 l2_) = sellAcrossAs(A, bid1, 2, OUT);
        // B holds its own seats under the sale's very deal and signers
        uint256 f3 = freezeAs(B, d2, X, 1, l1(S1), now_() + 500);
        address out4 = address(0x4444);
        (bytes32 d4, uint256 f4, uint256 l4_) = sellAcrossAs(C, bid1, 1, out4);
        (bytes32 dS, uint256 lS) = subscribeAs(Y, 50, l1(S2), now_() + 100);
        assertEq(f1, 1);
        assertEq(f2, 2);
        assertEq(f3, 3);
        assertEq(f4, 4);
        assertEq(l2_, 1);
        assertEq(l4_, 2);
        assertEq(lS, 3);
        assertEq(tiedOf(1), 0);
        assertEq(tiedOf(2), 1);
        assertEq(tiedOf(3), 0);
        assertEq(tiedOf(4), 2);
        assertEq(tiedOf(5), 0);

        // B's hold under the sale's deal moves B's seat and pays nothing
        book.release(f3, r1(k1, d2));
        assertEq(co.seatsOf(X), 1);
        assertTrue(lockV(book, l2_).live);
        assertEq(tok.balanceOf(OUT), 0);
        // the plain hold pays nothing
        book.release(f1, r1(k1, any));
        assertEq(co.seatsOf(X), 2);
        assertTrue(lockV(book, l2_).live);
        assertTrue(lockV(book, l4_).live);
        // the sale's hold pays its lock and that one alone
        book.release(f2, r1(k1, d2));
        assertEq(tok.balanceOf(OUT), 200);
        assertFalse(lockV(book, l2_).live);
        assertTrue(lockV(book, l4_).live);
        assertTrue(lockV(book, lS).live);
        // the other sale's receipt pays the other lock
        book.release(f4, r1(k1, d4));
        assertEq(tok.balanceOf(out4), 100);
        assertTrue(lockV(book, lS).live);
        // the subscription stands, paid by its own receipt alone
        book.collect(lS, r1(k2, dS));
        assertEq(tok.balanceOf(co.wallet()), 50);
        assertEq(co.seatsOf(X), 5);
        assertEq(tok.balanceOf(address(book)), 200); // X's last two seats still on its bid
    }

    function test_k4_tie_aRevertedSaleLeavesNoTie_andTheNextHoldPaysNothing() public {
        // D holds a seat but never approved the book: its sale reverts at the company's hold
        address D = address(0xD0D0);
        vm.prank(A);
        co.transferSeats(D, 2);
        uint256 fc = book.freezeCount();
        uint256 lc = book.lockCount();
        vm.prank(D);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(bid1, 1, OUT, untilOfBid(book, bid1));
        assertEq(book.freezeCount(), fc);
        assertEq(book.lockCount(), lc);
        assertEq(tiedOf(fc + 1), 0);
        // the next hold takes that number and is tied to nothing; the deal the
        // reverted sale would have named is computable, and B holds under it
        bytes32 future = specDeal(block.chainid, address(book), lc + 1);
        uint256 fB = freezeAs(B, future, X, 1, l1(S1), now_() + 2000);
        assertEq(fB, fc + 1);
        assertEq(tiedOf(fB), 0);
        // A's sale now makes that lock, under that deal, tied to A's own hold
        (bytes32 dA, uint256 fA, uint256 lA) = sellAcrossAs(A, bid1, 2, OUT);
        assertEq(dA, future);
        assertEq(lA, lc + 1);
        assertEq(tiedOf(fA), lA);
        assertEq(tiedOf(fB), 0);
        // the receipt releases both holds; B's pays nothing, A's pays the lock once
        book.release(fB, r1(k1, future));
        assertEq(tok.balanceOf(OUT), 0);
        assertTrue(lockV(book, lA).live);
        book.release(fA, r1(k1, future));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 3);
    }

    function test_k4_tie_manySalesOfOneBid_eachToItsOwn() public {
        uint256 bid2 = bidAcrossAs(Y, 7, 30, l1(S2), 1000);
        address[3] memory sellers = [A, B, C];
        uint256[] memory fids = new uint256[](6);
        uint256[] memory lids = new uint256[](6);
        bytes32[] memory deals = new bytes32[](6);
        for (uint256 i = 0; i < 6; i++) {
            (deals[i], fids[i], lids[i]) = sellAcrossAs(sellers[i % 3], bid2, 1, address(uint160(0x9000 + i)));
            if (i % 2 == 0) freezeAs(sellers[(i + 1) % 3], deals[i], Y, 1, l1(S2), now_() + 10);
        }
        // released in reverse order, each pays its own payee seven
        for (uint256 j = 6; j > 0; j--) {
            uint256 i = j - 1;
            assertEq(tiedOf(fids[i]), lids[i]);
            book.release(fids[i], r1(k2, deals[i]));
            assertEq(tok.balanceOf(address(uint160(0x9000 + i))), 7);
            for (uint256 m = 0; m < i; m++) {
                assertTrue(lockV(book, lids[m]).live);
            }
        }
    }

    // ---- the payee's call back ----

    function test_k4_payeeCallBack_findsEveryRoadShut() public {
        K4HookTok ht = new K4HookTok();
        K4Party p = new K4Party(co, book);
        ht.hook(address(p));
        vm.prank(A);
        co.transferSeats(address(p), 3);
        p.approveSeats(3);
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 hb = book.bidAcross(address(ht), 10, 3, X, l1(S1), vm.getBlockTimestamp() + 1000);
        (bytes32 deal, uint256 fid, uint256 lid) = p.sellAcross(hb, 3);
        p.setUp_(1, fid, lid, r1(k1, deal));
        book.release(fid, r1(k1, deal));
        assertEq(p.tried(), 1);
        assertEq(p.got(), 0); // every entry and the held seats refused inside the call back
        assertEq(ht.balanceOf(address(p)), 30);
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatsOf(address(p)), 0);
    }

    function test_k4_payeeThatRefuses_stopsTheWhole_thenEachGetsItsOwnBack() public {
        K4HookTok ht = new K4HookTok();
        K4Party p = new K4Party(co, book);
        ht.hook(address(p));
        vm.prank(A);
        co.transferSeats(address(p), 3);
        p.approveSeats(3);
        ht.mint(X, 1e24);
        vm.prank(X);
        ht.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 hb = book.bidAcross(address(ht), 10, 3, X, l1(S1), vm.getBlockTimestamp() + 1000);
        (bytes32 deal, uint256 fid, uint256 lid) = p.sellAcross(hb, 3);
        uint256 until = lockV(book, lid).until;
        p.setUp_(2, fid, lid, r1(k1, deal));
        uint256 xBefore = ht.balanceOf(X);
        vm.warp(until);
        vm.expectRevert();
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        // the seller now lets the payment in; too late, and nothing else pays it
        p.setUp_(0, fid, lid, r1(k1, deal));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        book.unlock(lid);
        book.thaw(fid);
        assertEq(ht.balanceOf(X), xBefore + 30);
        assertEq(ht.balanceOf(address(p)), 0);
        assertEq(co.seatsOf(address(p)), 3);
        assertEq(co.seatsOf(X), 0);
    }

    // ---- subscribe: the lock, its signers, the pull ----

    function test_k4_subscribe_payerCallBackInsideThePull_findsTheLockShut() public {
        K4HookTok ht = new K4HookTok();
        K4Party p = new K4Party(co, book);
        ht.hook(address(p));
        p.bindSelf();
        ht.mint(address(p), 1000);
        p.approveTok(address(ht));
        uint256 lc = book.lockCount();
        bytes32 deal = specDeal(block.chainid, address(book), lc + 1); // computable before the lock
        p.setUp_(1, 0, lc + 1, r1(k2, deal));
        (bytes32 d, uint256 l) = p.subscribe(address(ht), 600, l1(S2), now_() + 100);
        assertEq(d, deal);
        assertEq(l, lc + 1);
        assertEq(p.tried(), 1);
        assertEq(p.got(), 0);
        LockV memory k = lockV(book, l);
        assertEq(k.signers.length, 1);
        assertEq(k.signers[0], S2);
        book.collect(l, r1(k2, deal));
        assertEq(ht.balanceOf(co.wallet()), 600);
    }

    function test_k4_subscribe_aFailedPullWritesNothing() public {
        K4HookTok ht = new K4HookTok();
        K4Party p = new K4Party(co, book);
        ht.hook(address(p));
        p.bindSelf();
        ht.mint(address(p), 1000);
        p.approveTok(address(ht));
        p.setUp_(2, 0, 0, new bytes[](0)); // the payer refuses inside its own pull
        uint256 lc = book.lockCount();
        uint256 sc = slotOf(SETCOUNT_SLOT);
        vm.expectRevert();
        p.subscribe(address(ht), 600, l1(S2), now_() + 100);
        assertEq(book.lockCount(), lc);
        assertEq(slotOf(SETCOUNT_SLOT), sc);
        LockV memory k = lockV(book, lc + 1);
        assertFalse(k.live);
        assertEq(k.amount, 0);
        assertEq(k.signers.length, 0);
        // and a pull short of allowance likewise
        vm.prank(Z);
        tok.approve(address(book), 5);
        vm.prank(Z);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.subscribeAcross(address(tok), 6, 1, Z, l1(S3), now_() + 100);
        assertEq(book.lockCount(), lc);
    }

    // ---- gas: no limit stops a call between its two outside calls ----

    function test_k4_release_atEveryGasLimit_isWholeOrNothing() public {
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 2, OUT);
        bytes memory cd = abi.encodeCall(ChelekBook.release, (fid, r1(k1, deal)));
        uint256 snap = vm.snapshotState();
        uint256 oks;
        uint256 fails;
        for (uint256 g = 30_000; g < 700_000; g += 2_500) {
            vm.revertToState(snap);
            (bool ok,) = address(book).call{gas: g}(cd);
            bool fl = freezeV(book, fid).live;
            bool ll = lockV(book, lid).live;
            uint256 paid = tok.balanceOf(OUT);
            uint256 xs = co.seatsOf(X);
            (uint256 held,) = heldBy(co, A, address(book));
            if (ok) {
                oks++;
                assertTrue(!fl && !ll, "ended both");
                assertEq(paid, 200);
                assertEq(xs, 2);
                assertEq(held, 0);
            } else {
                fails++;
                assertTrue(fl && ll, "both stand");
                assertEq(paid, 0);
                assertEq(xs, 0);
                assertEq(held, 2);
            }
        }
        assertGt(oks, 0);
        assertGt(fails, 0);
    }

    function test_k4_sellAcross_atEveryGasLimit_isWholeOrNothing() public {
        bytes memory cd = abi.encodeCall(ChelekBook.sellAcross, (bid1, 2, OUT, untilOfBid(book, bid1)));
        uint256 snap = vm.snapshotState();
        uint256 oks;
        uint256 fails;
        for (uint256 g = 30_000; g < 900_000; g += 2_500) {
            vm.revertToState(snap);
            vm.prank(A);
            (bool ok,) = address(book).call{gas: g}(cd);
            uint256 fc = book.freezeCount();
            uint256 lc = book.lockCount();
            (,,,, uint256 left,,) = book.bidOf(bid1);
            (uint256 held,) = heldBy(co, A, address(book));
            if (ok) {
                oks++;
                assertEq(fc, 1);
                assertEq(lc, 1);
                assertEq(tiedOf(1), 1);
                assertEq(left, 3);
                assertEq(held, 2);
            } else {
                fails++;
                assertEq(fc, 0);
                assertEq(lc, 0);
                assertEq(tiedOf(1), 0);
                assertEq(left, 5);
                assertEq(held, 0);
            }
        }
        assertGt(oks, 0);
        assertGt(fails, 0);
    }

    function test_k4_subscribe_atEveryGasLimit_isWholeOrNothing() public {
        bytes memory cd = abi.encodeCall(ChelekBook.subscribeAcross, (address(tok), 77, 1, Y, l2(S1, S2), now_() + 100));
        uint256 snap = vm.snapshotState();
        uint256 oks;
        uint256 fails;
        uint256 yBefore = tok.balanceOf(Y);
        for (uint256 g = 30_000; g < 700_000; g += 2_500) {
            vm.revertToState(snap);
            vm.prank(Y);
            (bool ok,) = address(book).call{gas: g}(cd);
            LockV memory k = lockV(book, 1);
            if (ok) {
                oks++;
                assertTrue(k.live);
                assertEq(k.signers.length, 2);
                assertEq(tok.balanceOf(Y), yBefore - 77);
            } else {
                fails++;
                assertFalse(k.live);
                assertEq(k.signers.length, 0);
                assertEq(tok.balanceOf(Y), yBefore);
                assertEq(book.lockCount(), 0);
            }
        }
        assertGt(oks, 0);
        assertGt(fails, 0);
    }

    // ---- the last second, by actor ----

    function test_k4_lastSecond_matrix() public {
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bid1, 1, OUT);
        uint256 until = lockV(book, lid).until;
        uint256 snap = vm.snapshotState();
        // until - 1 and until: release pays, collect never; unlock and thaw too early
        for (uint256 t = until - 1; t <= until; t++) {
            vm.revertToState(snap);
            vm.warp(t);
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.unlock(lid);
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.thaw(fid);
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.collect(lid, r1(k1, deal));
            vm.prank(A);
            book.release(fid, r1(k1, deal));
            assertEq(tok.balanceOf(OUT), 100);
            assertEq(co.seatsOf(X), 1);
        }
        // until + 1: release and collect too late; unlock and thaw return each its own
        vm.revertToState(snap);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lid, r1(k1, deal));
        uint256 xb = tok.balanceOf(X);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(tok.balanceOf(X), xb + 100);
        assertEq(co.seatsOf(A), 10);
        (uint256 held,) = heldBy(co, A, address(book));
        assertEq(held, 0);
    }
}
