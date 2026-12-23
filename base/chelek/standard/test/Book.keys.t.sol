// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {SuccessionStub, GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// A succession book that answers nothing: every call reverts.
contract MuteSuccession {
    fallback() external {
        assembly {
            revert(0, 0)
        }
    }
}

/// A succession book that answers 64 bytes to every question.
contract WideSuccession {
    fallback() external {
        assembly {
            mstore(0, 0xdead)
            mstore(32, 0xdead)
            return(0, 64)
        }
    }
}

/// A succession book that answers no bytes at all.
contract EmptySuccession {
    fallback() external {
        assembly {
            return(0, 0)
        }
    }
}

/// A succession book that names one other key for every address.
contract ElsewhereSuccession {
    fallback() external {
        assembly {
            mstore(0, 0xdead)
            return(0, 32)
        }
    }
}

/// The current key alone (revision s1.2.1), with the succession book at its
/// address as a stub and as the family's own code: a retired key refused at
/// every entry that reads its caller; withdrawals and unlocks paid to the
/// payer's current key; the entries open to anyone ungated; a book absent, mute or
/// answering 64 bytes leaving the base's behaviour. And the two bounds
/// (s1.2.4): a third party moves no one's seats and no one's money, and the
/// entries open to anyone end alike whoever calls them.
contract BookKeys is AcrossBase {
    address internal A2 = address(0xA2);
    address internal X2 = address(0xC2);
    address internal Y2 = address(0xB2);

    function setUp() public {
        setUpAcross();
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
    }

    function _handOn(bool family, address from, address to) internal {
        if (family) handOnFamily(from, to);
        else SuccessionStub(SUCCESSION).handOn(from, to);
    }

    function _put(bool family) internal {
        if (family) putFamily();
        else putStub();
    }

    // ---- a retired key, at every entry that reads its caller ----

    function _retiredEverywhere(bool family) internal {
        uint256 plainBid = placeBid(Y, 10, 3);
        uint256 acrossBid = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        _put(family);
        _handOn(family, A, A2);
        _handOn(family, X, X2);
        uint256 u = now_() + 600;
        // the seller's former key
        vm.startPrank(A);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sell(address(tok), 1, 0, nobody(), one(plainBid), OUT);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(acrossBid, 1, OUT, untilOfBid(book, acrossBid));
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(keccak256("d"), Y, 1, l1(S1), u);
        vm.stopPrank();
        // the bidder's and the subscriber's former key
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 10, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), 10, 1, X, l1(S1), vm.getBlockTimestamp() + 600);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), 100, 1, X, l1(S1), u);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribe(address(tok), 100, 1, X, u, postedOf(book) + 1);
        vm.stopPrank();
        assertEq(tok.balanceOf(address(book)), 60, "only the two bids of Y");
        // the current keys act: A2 takes the former key's seats into its name and sells them
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        approveBook(co, book, A2, 10);
        vm.prank(A2);
        book.sellAcross(acrossBid, 1, OUT, untilOfBid(book, acrossBid));
        vm.prank(A2);
        book.sell(address(tok), 1, 0, nobody(), one(plainBid), OUT);
        assertEq(co.seatsOf(Y), 1);
        // X2, once bound at the company in its own right, bids
        admit(co, X2);
        give(tok, X2, address(book), 1e6);
        vm.prank(X2);
        book.subscribeAcross(address(tok), 100, 1, X2, l1(S1), u);
        vm.prank(X2);
        book.bid(address(tok), 10, 1, X2, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    function test_aRetiredKey_isRefusedAtEveryEntry_stub() public {
        _retiredEverywhere(false);
    }

    function test_aRetiredKey_isRefusedAtEveryEntry_family() public {
        _retiredEverywhere(true);
    }

    /// Seats bought under a key that later changed: the current key takes them into its name.
    function test_seatsBoughtUnderAFormerKey_followTheRecord() public {
        uint256 id = placeBid(X, 10, 3);
        sellInto(A, 3, 0, one(id));
        assertEq(co.seatsOf(X), 3);
        putFamily();
        handOnFamily(X, X2);
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(Y, 1);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 3);
        assertEq(co.seatsOf(X2), 3);
        assertEq(co.seatsOf(X), 0);
    }

    // ---- where the money goes back ----

    function _paidToTheCurrentKey(bool family) internal {
        uint256 bidId = placeBid(Y, 10, 3);
        uint256 acrossBid = bidAcrossAs(Y, 20, 2, l1(S1), 600);
        (,, uint256 lockId) = sellAcrossAs(A, acrossBid, 2, OUT);
        (, uint256 subId) = subscribeAs(Y, 12, 4, noSigners(), now_() + LIFE);
        _put(family);
        _handOn(family, Y, Y2);
        uint256 y0 = tok.balanceOf(Y);
        // two proposals posted: past the bid's count (the proposals posted when it was placed) and past
        // the subscription's (those and one, its minting); both are free, to the current key
        growBy(co, C);
        post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        vm.prank(T);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(Y2), 30, "the withdrawal");
        vm.prank(T);
        book.unlock(subId);
        assertEq(tok.balanceOf(Y2), 30 + 48, "the subscription back");
        // the lock runs out; it goes back to the current key
        vm.warp(now_() + 601);
        book.unlock(lockId);
        assertEq(tok.balanceOf(Y2), 30 + 48 + 40, "the unlock");
        assertEq(tok.balanceOf(Y), y0, "the former key gets nothing");
        assertEq(tok.balanceOf(address(book)), 0);
    }

    function test_moneyGoesBackToThePayersCurrentKey_stub() public {
        _paidToTheCurrentKey(false);
    }

    function test_moneyGoesBackToThePayersCurrentKey_family() public {
        _paidToTheCurrentKey(true);
    }

    // ---- the entries open to anyone ----

    function test_theEntriesOpenToAnyone_takeARetiredKey() public {
        address R = Z; // a key that has retired
        address R2 = address(0xD2);
        // the material, made while every key is current
        uint256 bidId = placeBidUntil(Y, 10, 2, now_() + 500);
        uint256 f1 = freezeAs(A, keccak256("f1"), X, 1, l1(S1), now_() + 600);
        uint256 f2 = freezeAs(A, keccak256("f2"), X, 1, l1(S1), now_() + 600);
        (bytes32 s1, uint256 l1_) = subscribeAs(X, 100, l1(S1), now_() + 600);
        (, uint256 l2_) = subscribeAs(X, 100, l1(S1), now_() + 600);
        (bytes32 sm, uint256 lm) = subscribeAs(Y, 7, 1, noSigners(), now_() + 20 * WINDOW);
        putStub().handOn(R, R2);
        vm.startPrank(R);
        book.release(f1, r1(k1, keccak256("f1")));
        book.collect(l1_, r1(k1, s1));
        vm.warp(now_() + 501);
        book.withdraw(bidId);
        vm.warp(now_() + 100);
        book.thaw(f2);
        book.unlock(l2_);
        vm.stopPrank();
        // a minting with no signers, paying its subscription, and one on a receipt
        uint256 pm = postMint(Y, 1, sm, noSigners(), now_() + 5 * WINDOW);
        affirmMajority(pm);
        warpPast(co, pm);
        vm.prank(R);
        book.mint(pm, new bytes[](0));
        assertFalse(lockV(book, lm).live);
        bytes32 dm = keccak256("dm");
        uint256 pm2 = postMint(Y, 1, dm, l1(S1), now_() + 5 * WINDOW);
        affirmMajority(pm2);
        warpPast(co, pm2);
        vm.prank(R);
        book.mint(pm2, r1(k1, dm));
        assertEq(co.seatsOf(X), 1);
        assertEq(co.seatsOf(Y), 2);
        assertEq(tok.balanceOf(co.wallet()), 107);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    // ---- a succession book absent, mute, empty or answering 64 bytes ----

    function _baseBehaviour() internal {
        address[] memory s = l1(S1);
        uint256 plainBid = placeBid(X, 10, 2);
        uint256 acrossBid = bidAcrossAs(X, 10, 2, s, 600);
        sellInto(A, 1, 0, one(plainBid));
        (bytes32 deal, uint256 f, uint256 lk) = sellAcrossAs(A, acrossBid, 1, OUT);
        uint256 f2 = freezeAs(B, keccak256("b"), X, 1, s, now_() + 600);
        (bytes32 sd, uint256 sl) = subscribeAs(X, 50, s, now_() + 600);
        (, uint256 sy) = subscribeAs(Y, 12, 4, s, now_() + 600);
        uint256 o0 = tok.balanceOf(OUT);
        book.release(f, r1(k1, deal)); // the hold `sellAcross` made pays its lock
        assertEq(tok.balanceOf(OUT) - o0, 10, "the sale paid at its release");
        assertFalse(lockV(book, lk).live);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, r1(k1, deal));
        book.collect(sl, r1(k1, sd));
        vm.warp(untilOfBid(book, plainBid) + 1);
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(plainBid);
        assertEq(tok.balanceOf(X), x0 + 10, "the withdrawal to the payer itself");
        book.thaw(f2);
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(B), 6);
        uint256 y0 = tok.balanceOf(Y);
        book.unlock(sy);
        assertEq(tok.balanceOf(Y), y0 + 48, "the subscription back to the payer itself");
    }

    function test_noSuccessionBook_isTheBase() public {
        assertEq(SUCCESSION.code.length, 0);
        _baseBehaviour();
    }

    function test_aMuteSuccessionBook_isTheBase() public {
        vm.etch(SUCCESSION, address(new MuteSuccession()).code);
        _baseBehaviour();
    }

    function test_aSuccessionBookAnswering64Bytes_isTheBase() public {
        vm.etch(SUCCESSION, address(new WideSuccession()).code);
        _baseBehaviour();
    }

    function test_aSuccessionBookAnsweringNothing_isTheBase() public {
        vm.etch(SUCCESSION, address(new EmptySuccession()).code);
        _baseBehaviour();
    }

    /// The control: a book that answers 32 bytes is read, and names another key for everyone.
    function test_aSuccessionBookAnswering32Bytes_isRead() public {
        vm.etch(SUCCESSION, address(new ElsewhereSuccession()).code);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 10, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    /// A succession book deployed later: the rule holds from that moment.
    function test_aSuccessionBookDeployedLater_rulesFromThatMoment() public {
        placeBid(X, 10, 1);
        GaleedSuccessionBook sb = putFamily();
        placeBid(X, 10, 1); // nobody has moved: X is its own current key
        vm.prank(X);
        sb.declare(X2);
        placeBid(X, 10, 1); // declared, not taken up: still X's
        vm.prank(X2);
        sb.accede(X);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 10, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    // ---- the two bounds ----

    function test_aThirdParty_movesNoOnesSeatsAndNoOnesMoney() public {
        // A's allowance of seats to the book and X's allowance of money to it both stand
        assertEq(co.seatAllowance(A, address(book)), 10);
        assertGt(tok.allowance(X, address(book)), 1e20);
        uint256 across = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        uint256 plain = placeBid(Y, 10, 3);
        admit(co, T);
        give(tok, T, address(book), 1e6);
        uint256 x0 = tok.balanceOf(X);
        vm.startPrank(T);
        // seats: only the caller's own are ever named
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.freeze(keccak256("d"), T, 1, l1(S1), now_() + 600);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(across, 1, T, untilOfBid(book, across));
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 1, 0, nobody(), one(plain), T);
        // money: only the caller's own or its own wallet's is ever pulled
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 10, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bidAcross(address(tok), 10, 1, X, l1(S1), vm.getBlockTimestamp() + 600);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), 10, 1, X, l1(S1), now_() + 600);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribe(address(tok), 10, 1, X, now_() + 600, postedOf(book) + 1);
        vm.stopPrank();
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatAllowance(A, address(book)), 10);
        (uint256 held, uint256 all) = heldBy(co, A, address(book));
        assertEq(held + all, 0);
        assertEq(tok.balanceOf(X), x0);
    }

    /// Everything the exits can touch, in one word.
    function _world() internal view returns (bytes32) {
        address[7] memory who = [A, X, Y, OUT, T, address(book), co.wallet()];
        bytes memory w;
        for (uint256 i = 0; i < who.length; i++) {
            (uint256 h1, uint256 h2) = co.heldSeats(who[i], address(book));
            w = abi.encodePacked(w, co.seatsOf(who[i]), tok.balanceOf(who[i]), h1, h2);
        }
        return keccak256(w);
    }

    function _alike(bytes memory call_) internal {
        address[3] memory callers = [T, A, Y];
        bytes32 first;
        for (uint256 i = 0; i < callers.length; i++) {
            uint256 snap = vm.snapshotState();
            vm.prank(callers[i]);
            (bool ok,) = address(book).call(call_);
            assertTrue(ok, "the exit is open to anyone");
            bytes32 w = _world();
            if (i == 0) first = w;
            else assertEq(w, first, "the same end whoever calls");
            vm.revertToState(snap);
        }
    }

    /// A call that every caller sees refused alike, with the same error, and that moves nothing.
    function _refusedAlike(bytes memory call_, bytes4 err) internal {
        address[3] memory callers = [T, A, Y];
        bytes32 before = _world();
        for (uint256 i = 0; i < callers.length; i++) {
            vm.prank(callers[i]);
            (bool ok, bytes memory ret) = address(book).call(call_);
            assertFalse(ok, "refused to anyone");
            assertEq(bytes4(ret), err);
            assertEq(_world(), before, "and nothing moved");
        }
    }

    function test_theExits_endAlikeWhoeverCalls() public {
        uint256 across = bidAcrossAs(Y, 10, 3, l1(S1), 600);
        (bytes32 deal, uint256 f, uint256 lk) = sellAcrossAs(A, across, 2, OUT);
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 70, l1(S2), now_() + 600);
        _alike(abi.encodeCall(ChelekBook.release, (f, r1(k1, deal))));
        // the lock of a sale is paid by its hold's release alone
        _refusedAlike(abi.encodeCall(ChelekBook.collect, (lk, r1(k1, deal))), ChelekBook.BadReceipt.selector);
        _alike(abi.encodeCall(ChelekBook.collect, (sl, r1(k2, sd))));
        vm.warp(now_() + 601);
        _alike(abi.encodeCall(ChelekBook.thaw, (f)));
        _alike(abi.encodeCall(ChelekBook.unlock, (lk)));
        _alike(abi.encodeCall(ChelekBook.unlock, (sl)));
    }
}
