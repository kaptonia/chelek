// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {AdvK3HookTok, IAdvK3Recipient} from "./AdvK3.tied.t.sol";

/// A recipient whose implementer, called while the book pays it, tries the
/// book's entries the brief of round 4 names, and more, and records what
/// each answered.
contract SecR4Reenterer is IAdvK3Recipient {
    ChelekBook internal b;
    address internal tokn;
    uint256 internal fid;
    uint256 internal lid;
    bytes[] internal sigs;
    bytes4[] public answers;

    function arm(ChelekBook b_, address t, uint256 fid_, uint256 lid_, bytes[] memory sigs_) external {
        (b, tokn, fid, lid) = (b_, t, fid_, lid_);
        delete sigs;
        for (uint256 i = 0; i < sigs_.length; i++) {
            sigs.push(sigs_[i]);
        }
    }

    function register(AdvK3HookTok t) external {
        t.setImplementer(address(this));
    }

    function _try(bytes memory data) internal {
        (bool ok, bytes memory ret) = address(b).call(data);
        answers.push(ok ? bytes4(0xffffffff) : (ret.length >= 4 ? bytes4(ret) : bytes4(0)));
    }

    function tokensReceived(address, address, uint256) external {
        if (address(b) == address(0)) return;
        address[] memory one = new address[](1);
        one[0] = address(this);
        _try(abi.encodeCall(ChelekBook.release, (fid, sigs)));
        _try(abi.encodeCall(ChelekBook.collect, (lid, sigs)));
        _try(abi.encodeCall(ChelekBook.unlock, (lid)));
        _try(abi.encodeCall(ChelekBook.thaw, (fid)));
        _try(abi.encodeCall(ChelekBook.sellAcross, (1, 1, address(this), type(uint64).max)));
        _try(abi.encodeCall(ChelekBook.freeze, (bytes32(0), address(this), 1, one, type(uint64).max)));
        _try(abi.encodeCall(ChelekBook.subscribeAcross, (tokn, 1, 1, address(this), one, type(uint64).max)));
        _try(abi.encodeCall(ChelekBook.withdraw, (1)));
        _try(abi.encodeCall(ChelekBook.bid, (tokn, 1, 1, address(this), block.timestamp + 400 days, Chelek(b.company()).proposalCount())));
        _try(abi.encodeCall(ChelekBook.mint, (0, sigs)));
        _try(abi.encodeCall(ChelekBook.bidAcross, (tokn, 1, 1, address(this), one, block.timestamp + 400 days)));
        _try(abi.encodeCall(ChelekBook.sell, (tokn, 1, 0, new address[](0), new uint256[](0), address(this))));
    }

    function count() external view returns (uint256) {
        return answers.length;
    }
}

/// SEC, round 4 of the revision of 2026-12-12: the lock of a sale across
/// chains names no signers and is paid by the release of its hold alone.
/// Line by line: the three makings of a lock (`close`, `sellAcross`,
/// `subscribe`), the tie written before the company is called, `collect`
/// and `lockOf` over the three kinds, and the book's account over random
/// courses of sales, holds, releases, thaws, unlocks and collections.
contract SecR4 is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _key(address s) internal view returns (uint256) {
        if (s == S1) return k1;
        if (s == S2) return k2;
        if (s == S3) return k3;
        revert("unknown signer");
    }

    /// The receipt of `deal` by the hold's own signers, read back from the book.
    function _receiptFor(address[] memory signers, bytes32 deal) internal view returns (bytes[] memory s) {
        s = new bytes[](signers.length);
        for (uint256 i = 0; i < signers.length; i++) {
            s[i] = sig(_key(signers[i]), deal);
        }
    }

    // ------------------------------------------------------------------
    // collect and lockOf over the three kinds of lock
    // ------------------------------------------------------------------

    function test_secr4_threeKinds_lockOfAndCollect() public {
        // a sale across chains
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), WINDOW);
        approveBook(co, book, A, 5);
        (bytes32 dS, uint256 fS, uint256 lS) = sellAcrossAs(A, bidId, 2, OUT);
        // a subscription
        (bytes32 dU, uint256 lU) = subscribeAs(Y, 1000, l2(S2, S3), now_() + 2 * WINDOW);
        // a subscription with no signers
        (bytes32 dA, uint256 lA) = subscribeAs(Z, 8, 10, noSigners(), now_() + 2 * WINDOW);

        assertEq(lS, 1);
        assertEq(lU, 2);
        assertEq(lA, 3);
        assertEq(fS, 1);

        LockV memory s = lockV(book, lS);
        assertEq(s.signers.length, 0, "a sale's lock names none");
        assertEq(s.payer, X);
        assertEq(s.payee, OUT);
        assertEq(s.amount, 200);
        assertFalse(s.paid);
        assertTrue(s.live);
        LockV memory u = lockV(book, lU);
        assertEq(u.signers.length, 2);
        assertEq(u.signers[0], S2);
        assertEq(u.signers[1], S3);
        assertEq(u.payee, co.wallet());
        LockV memory a = lockV(book, lA);
        assertEq(a.payer, Z);
        assertEq(a.signers.length, 0, "a subscription with no signers names none");
        assertEq(a.amount, 8 * 10);

        // the sale's lock: every receipt is refused while it stands and its time lasts
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lS, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lS, r1(k1, dS));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lS, r2(k1, k1, dS));
        // the subscription with signers collects on their receipt; the one with none on no receipt
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lU, r2(k2, k3, dU));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lA, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lA, r1(k1, dA));
        assertEq(tok.balanceOf(co.wallet()), w0 + 1000);
        // the order of the refusals: NotLive, TooLate, BadReceipt
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lU, r2(k2, k3, dU));
        vm.warp(s.until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(lS, r1(k1, dS));
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fS, r1(k1, dS));
        book.unlock(lS);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lS, r1(k1, dS));
        book.thaw(fS);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(X), 0);
        // what is left: X's bid for 3 seats, and the subscription with no signers
        assertEq(tok.balanceOf(address(book)), 300 + 80);
    }

    // ------------------------------------------------------------------
    // the tie: written before the company is called, to the hold made next
    // ------------------------------------------------------------------

    function test_secr4_tie_interleaved_andAfterARevertedSale() public {
        uint256 bidId = bidAcrossAs(X, 100, 6, l1(S1), WINDOW);
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        (bytes32 d1, uint256 f1, uint256 lk1) = sellAcrossAs(A, bidId, 1, OUT);
        // B holds a seat of its own under A's deal and A's signers
        uint256 f2 = freezeAs(B, d1, X, 1, l1(S1), now_() + WINDOW);
        // C has no allowance: its sale reverts whole, the tie with it
        vm.prank(C);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(bidId, 1, C, untilOfBid(book, bidId));
        assertEq(book.freezeCount(), 2);
        assertEq(book.lockCount(), 1);
        approveBook(co, book, C, 2);
        uint256 f3 = freezeAs(C, bytes32("own"), C, 1, l1(S2), now_() + WINDOW);
        address P2 = address(0xB0B0);
        (bytes32 d2, uint256 f4, uint256 lk2) = sellAcrossAs(A, bidId, 2, P2);
        assertEq(f1, 1);
        assertEq(f2, 2);
        assertEq(f3, 3);
        assertEq(f4, 4);
        assertEq(lk1, 1);
        assertEq(lk2, 2);

        // the hold `freeze` made under A's deal pays nothing and leaves A's lock standing
        book.release(f2, r1(k1, d1));
        assertEq(co.seatsOf(X), 1);
        assertEq(tok.balanceOf(OUT), 0);
        assertTrue(lockV(book, lk1).live);
        // the hold of the reverted sale's place pays nothing
        book.release(f3, r1(k2, bytes32("own")));
        assertEq(co.seatsOf(C), 4);
        // each hold of a sale pays its own lock
        book.release(f4, r1(k1, d2));
        assertEq(tok.balanceOf(P2), 200);
        assertTrue(lockV(book, lk1).live);
        assertEq(co.seatsOf(X), 3);
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), 100);
        assertFalse(lockV(book, lk1).live);
        assertFalse(lockV(book, lk2).live);
        assertEq(co.seatsOf(X), 4);
        assertEq(co.seatsOf(A), 7);
        assertEq(co.seatsOf(B), 5);
        // the rest of the bid: 3 seats
        assertEq(tok.balanceOf(address(book)), 300);
    }

    // ------------------------------------------------------------------
    // subscribe: lock, signers, pull; a failed pull writes nothing
    // ------------------------------------------------------------------

    function test_secr4_subscribe_aFailedPull_leavesNoLockAndNoSigners() public {
        address V = address(0x5151);
        admit(co, V); // bound, but holding and approving nothing
        vm.prank(V);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.subscribeAcross(address(tok), 100, 1, V, l1(S1), now_() + WINDOW);
        assertEq(book.lockCount(), 0);
        LockV memory k = lockV(book, 1);
        assertFalse(k.live);
        assertEq(k.signers.length, 0);
        (bytes32 d, uint256 lid) = subscribeAs(Y, 100, l2(S3, S2), now_() + WINDOW);
        assertEq(lid, 1);
        k = lockV(book, 1);
        assertEq(k.signers.length, 2);
        assertEq(k.signers[0], S3);
        // the receipt of the signers it wrote, and no other, pays it
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(1, r1(k1, d));
        book.collect(1, r2(k3, k2, d));
        assertEq(tok.balanceOf(co.wallet()), 100);
    }

    // ------------------------------------------------------------------
    // a payee that can never take: neither end is stuck
    // ------------------------------------------------------------------

    function test_secr4_aSaleToTheBookItself_neverReleases_andBothReturn() public {
        uint256 bidId = bidAcrossAs(X, 100, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        uint256 xBefore = tok.balanceOf(X);
        (bytes32 d, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, address(book));
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, d));
        vm.warp(lockV(book, lid).until + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(co.seatsOf(A), 10);
        assertEq(tok.balanceOf(X), xBefore + 300);
        assertEq(tok.balanceOf(address(book)), 0);
        (uint256 mine, uint256 all) = heldBy(co, A, address(book));
        assertEq(mine, 0);
        assertEq(all, 0);
    }

    // ------------------------------------------------------------------
    // the payment of a release is made under the book's lock
    // ------------------------------------------------------------------

    function test_secr4_theReleasePays_underTheLock_twelveEntriesAnswerReentered() public {
        AdvK3HookTok hk = new AdvK3HookTok();
        hk.mint(X, 1e24);
        vm.prank(X);
        hk.approve(address(book), type(uint256).max);
        SecR4Reenterer r = new SecR4Reenterer();
        r.register(hk);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(hk), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, address(r), untilOfBid(book, bidId));
        r.arm(book, address(hk), fid, lid, r1(k1, deal));
        book.release(fid, r1(k1, deal));
        assertEq(r.count(), 12);
        for (uint256 i = 0; i < 12; i++) {
            assertEq(r.answers(i), ChelekBook.Reentered.selector);
        }
        assertEq(hk.balanceOf(address(r)), 300);
        assertEq(co.seatsOf(X), 3);
        assertFalse(lockV(book, lid).live);
        assertFalse(freezeV(book, fid).live);
    }

    // ------------------------------------------------------------------
    // keys: every step below is taken after the key named has retired
    // ------------------------------------------------------------------

    function test_secr4_afterRetirement_theSaleStillMovesTogether_orReturnsToTheCurrentKeys() public {
        putFamily();
        address A2 = address(0xA2A2);
        address X2 = address(0x5E5E);
        uint256 bidId = bidAcrossAs(X, 100, 4, l1(S1), WINDOW);
        approveBook(co, book, A, 4);
        (bytes32 d1, uint256 f1, uint256 lk1) = sellAcrossAs(A, bidId, 2, OUT);
        (, uint256 f2, uint256 lk2) = sellAcrossAs(A, bidId, 1, OUT);
        // A hands its record to A2, and X to X2 (both retired from here on)
        handOnFamily(A, A2);
        handOnFamily(X, X2);
        // the retired seller acts at no entry with the allowance it left
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(bidId, 1, OUT, untilOfBid(book, bidId));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(d1, X, 1, l1(S1), now_() + 10);
        // the release on the receipt still pays and moves together
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT), 200);
        assertEq(co.seatsOf(X), 2, "under the address that bid");
        // the other lapses: seats back to A's name, money to X's current key
        vm.warp(lockV(book, lk2).until + 1);
        uint256 x2Before = tok.balanceOf(X2);
        book.thaw(f2);
        book.unlock(lk2);
        assertEq(tok.balanceOf(X2), x2Before + 100);
        assertFalse(lockV(book, lk1).live);
        // the current keys gather what stands under the former ones, allowance-free
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 8);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        assertEq(co.seatsOf(A2), 8);
        assertEq(co.seatsOf(X2), 2);
        assertEq(co.seatsOf(A), 0);
        // what is left of the bid, its time over, goes to X's current key
        book.withdraw(bidId);
        assertEq(tok.balanceOf(X2), x2Before + 200);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // random courses: the book's account and «together or not at all»
    // ------------------------------------------------------------------

    uint256 internal constant STEPS = 24;

    struct Sale {
        uint256 fid;
        uint256 lid;
        address payee;
        uint256 amount;
        address seller;
        address buyer;
        uint256 seats;
        uint256 until_;
    }

    Sale[] internal sales;
    address[3] internal payees = [address(0xAA01), address(0xAA02), address(0xAA03)];
    uint256[3] internal paidTo;
    uint256[] internal bidIds;
    uint256 internal seed;
    uint256 internal paidReleases;
    uint256 internal refusedCollects;

    function _rand(uint256 m) internal returns (uint256) {
        seed = uint256(keccak256(abi.encode(seed)));
        return m == 0 ? 0 : seed % m;
    }

    function _liveLocksAndBids() internal view returns (uint256 sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            (,, address t, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (t == address(tok)) sum += price * seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            LockV memory k = lockV(book, i);
            if (k.live) sum += k.amount;
        }
    }

    function _check() internal view {
        assertEq(tok.balanceOf(address(book)), _liveLocksAndBids(), "account");
        uint256 total = co.seatsOf(A) + co.seatsOf(B) + co.seatsOf(C) + co.seatsOf(X) + co.seatsOf(Y);
        assertEq(total, 20, "seats");
        // a sale's lock is paid iff its hold was released; returned only after its hold could no longer be
        for (uint256 i = 0; i < sales.length; i++) {
            Sale memory s = sales[i];
            LockV memory k = lockV(book, s.lid);
            FreezeV memory f = freezeV(book, s.fid);
            assertEq(k.signers.length, 0, "no signers");
            assertEq(f.deal, k.deal, "one deal");
            assertEq(f.until, k.until, "one until");
            assertEq(f.to, s.buyer);
            if (f.live && vm.getBlockTimestamp() <= f.until) assertTrue(k.live, "a live hold has its lock");
            if (!k.live && vm.getBlockTimestamp() <= k.until) assertFalse(f.live, "paid within time: released");
            if (!f.live && vm.getBlockTimestamp() <= f.until) assertFalse(k.live, "released: paid");
        }
        // each payee holds exactly what the released holds owed it, wherever released
        for (uint256 j = 0; j < 3; j++) {
            assertEq(tok.balanceOf(payees[j]), paidTo[j], "payee");
        }
        // the seats on the book's hold are those of the live holds
        address[3] memory hs = [A, B, C];
        for (uint256 h = 0; h < 3; h++) {
            uint256 want;
            uint256 nf = book.freezeCount();
            for (uint256 i = 1; i <= nf; i++) {
                FreezeV memory f = freezeV(book, i);
                if (f.live && f.seller == hs[h]) want += f.seats;
            }
            (uint256 mine,) = heldBy(co, hs[h], address(book));
            assertEq(mine, want, "held");
        }
    }

    function _step() internal {
        uint256 kind = _rand(9);
        address[3] memory hs = [A, B, C];
        if (kind == 0) {
            // a new bid across chains by X or Y
            address who = _rand(2) == 0 ? X : Y;
            address[] memory sg = _rand(2) == 0 ? l1(S1) : l2(S2, S3);
            uint256 price = 1 + _rand(50);
            uint256 seats = 1 + _rand(4);
            uint256 hold = 1 + _rand(2 * WINDOW);
            vm.prank(who);
            try book.bidAcross(address(tok), price, seats, who, sg, vm.getBlockTimestamp() + hold) returns (
                uint256 id
            ) {
                bidIds.push(id);
            } catch {}
        } else if (kind == 1 || kind == 2) {
            // a sale into a bid
            if (bidIds.length == 0) return;
            uint256 bidId = bidIds[_rand(bidIds.length)];
            address seller = hs[_rand(3)];
            uint256 n = 1 + _rand(3);
            address payee = payees[_rand(3)];
            (address bidder,,,,,,) = book.bidOf(bidId);
            vm.prank(seller);
            try book.sellAcross(bidId, n, payee, untilOfBid(book, bidId)) returns (bytes32, uint256 fid, uint256 lid) {
                LockV memory k = lockV(book, lid);
                sales.push(Sale(fid, lid, payee, k.amount, seller, bidder, n, k.until));
            } catch {}
        } else if (kind == 3) {
            // a hold by `freeze`, under a sale's deal or under its own
            address seller = hs[_rand(3)];
            bytes32 d = sales.length != 0 && _rand(2) == 0 ? lockV(book, sales[_rand(sales.length)].lid).deal : bytes32(_rand(1000));
            uint256 until = vm.getBlockTimestamp() + 1 + _rand(WINDOW);
            address[] memory one = l1(S1);
            vm.prank(seller);
            try book.freeze(d, X, 1, one, until) {} catch {}
        } else if (kind == 4) {
            // a release of any hold, on its own signers' receipt
            uint256 nf = book.freezeCount();
            if (nf == 0) return;
            uint256 fid = 1 + _rand(nf);
            FreezeV memory f = freezeV(book, fid);
            uint256 paysTo = 3;
            uint256 amount;
            for (uint256 i = 0; i < sales.length; i++) {
                if (sales[i].fid == fid) {
                    for (uint256 j = 0; j < 3; j++) {
                        if (payees[j] == sales[i].payee) paysTo = j;
                    }
                    amount = sales[i].amount;
                }
            }
            try book.release(fid, _receiptFor(f.signers, f.deal)) {
                if (paysTo < 3) {
                    paidTo[paysTo] += amount;
                    paidReleases++;
                }
            } catch {}
        } else if (kind == 5) {
            uint256 nf = book.freezeCount();
            if (nf == 0) return;
            try book.thaw(1 + _rand(nf)) {} catch {}
        } else if (kind == 6) {
            uint256 nl = book.lockCount();
            if (nl == 0) return;
            try book.unlock(1 + _rand(nl)) {} catch {}
        } else if (kind == 7) {
            // a collect of a sale's lock on the bid's own signers' receipt: never pays
            if (sales.length == 0) return;
            Sale memory s = sales[_rand(sales.length)];
            FreezeV memory f = freezeV(book, s.fid);
            bool live = lockV(book, s.lid).live && vm.getBlockTimestamp() <= s.until_;
            try book.collect(s.lid, _receiptFor(f.signers, f.deal)) {
                revert("a sale's lock was collected");
            } catch (bytes memory err) {
                if (live) {
                    assertEq(bytes4(err), ChelekBook.BadReceipt.selector);
                    refusedCollects++;
                }
            }
        } else {
            vm.warp(vm.getBlockTimestamp() + _rand(WINDOW));
            vm.roll(vm.getBlockNumber() + 1);
        }
    }

    function testFuzz_secr4_saleCourses_keepTheAccount(uint256 s0) public {
        _course(s0);
    }

    /// Four courses played one after another on one book: every end is
    /// reached, so that the checks above do not hold vacuously.
    function test_secr4_courses_reachEveryEnd() public {
        for (uint256 i = 1; i <= 4; i++) {
            _course(i);
        }
        // every sale has ended, each hold and its lock together
        for (uint256 i = 0; i < sales.length; i++) {
            assertFalse(freezeV(book, sales[i].fid).live);
            assertFalse(lockV(book, sales[i].lid).live);
        }
        uint256 lapsed;
        lapsed = sales.length - paidReleases;
        emit log_named_uint("sales", sales.length);
        emit log_named_uint("paying releases", paidReleases);
        emit log_named_uint("refused collects of a live sale lock", refusedCollects);
        emit log_named_uint("lapsed sales", lapsed);
        assertGt(paidReleases, 0);
        assertGt(refusedCollects, 0);
        assertGt(lapsed, 0);
    }

    function _course(uint256 s0) internal {
        admit(co, Y);
        seed = s0;
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
        approveBook(co, book, C, 4);
        for (uint256 i = 0; i < STEPS; i++) {
            _step();
            _check();
        }
        // run every clock out: whatever stands thaws and unlocks, and the book keeps the bids alone
        vm.warp(vm.getBlockTimestamp() + 3 * WINDOW);
        for (uint256 i = 1; i <= book.freezeCount(); i++) {
            if (freezeV(book, i).live) book.thaw(i);
        }
        for (uint256 i = 1; i <= book.lockCount(); i++) {
            if (lockV(book, i).live) book.unlock(i);
        }
        _check();
        uint256 bids;
        for (uint256 i = 1; i <= book.bidCount(); i++) {
            (,, address t, uint256 price, uint256 seats,,) = book.bidOf(i);
            if (t == address(tok)) bids += price * seats;
        }
        assertEq(tok.balanceOf(address(book)), bids);
        for (uint256 h = 0; h < 3; h++) {
            (, uint256 all) = heldBy(co, [A, B, C][h], address(book));
            assertEq(all, 0);
        }
    }
}
