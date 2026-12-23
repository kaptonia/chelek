// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// Both orders are locked through their own `until`, sold into or not; a
/// form that names no signers stands on the proposals its buyer read and
/// settles only at a company that records no copy of itself on another
/// chain; a form with signers reads neither.
contract R0Lock is R0Base {
    uint256 internal constant P = 1e18;
    address internal X2 = address(0x2001); // X's next key

    function setUp() public {
        setUpR0();
    }

    // ------------------------------------------------------------------
    // the lock through `until`
    // ------------------------------------------------------------------

    function test_bids_bothForms_lockedThroughUntil_thenAnyoneReturnsThemToThePayer() public {
        uint256 until = now_() + 1 days;
        uint256 xb = bal(X);
        uint256 yb = bal(Y);
        uint256 plain = bidAs(X, P, 2, until);
        uint256 named = bidAcrossAs(Y, P, 3, l1(S1), until);
        address[5] memory callers = [X, Y, T, A, address(co)];
        uint256[2] memory moments = [now_(), until];
        for (uint256 m = 0; m < 2; m++) {
            vm.warp(moments[m]);
            for (uint256 i = 0; i < callers.length; i++) {
                vm.prank(callers[i]);
                vm.expectRevert(ChelekBook.NotWithdrawable.selector);
                book.withdraw(plain);
                vm.prank(callers[i]);
                vm.expectRevert(ChelekBook.NotWithdrawable.selector);
                book.withdraw(named);
            }
        }
        vm.warp(until + 1);
        vm.expectEmit(true, true, false, true, address(book));
        emit Withdrawn(plain, X, 2 * P);
        vm.prank(T);
        book.withdraw(plain);
        vm.prank(T);
        book.withdraw(named);
        assertEq(bal(X), xb, "X whole");
        assertEq(bal(Y), yb, "Y whole");
        assertEq(bal(address(book)), 0);
        assertEq(bidV(book, plain).bidder, address(0), "record deleted");
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(plain);
    }

    function test_bids_bothForms_returnToThePayersCurrentKey() public {
        uint256 until = now_() + 1 days;
        uint256 plain = bidAs(X, P, 2, until);
        uint256 named = bidAcrossAs(X, P, 3, l1(S1), until);
        uint256 xb = bal(X);
        handOn(X, X2); // X retires here; X2 is the record's current key
        vm.warp(until + 1);
        book.withdraw(plain);
        book.withdraw(named);
        assertEq(bal(X), xb, "nothing to the former key");
        assertEq(bal(X2), 5 * P, "all to the current key");
    }

    function test_subscriptions_bothForms_lockedThroughUntil_thenReturnToThePayersCurrentKey() public {
        uint256 until = now_() + 1 days;
        (, uint256 plain) = subscribeAs(X, P, 2, noSigners(), until);
        (, uint256 named) = subscribeAs(Y, P, 3, l1(S1), until);
        uint256 yb = bal(Y);
        address[5] memory callers = [X, Y, T, A, address(co)];
        uint256[2] memory moments = [now_(), until];
        for (uint256 m = 0; m < 2; m++) {
            vm.warp(moments[m]);
            for (uint256 i = 0; i < callers.length; i++) {
                vm.prank(callers[i]);
                vm.expectRevert(ChelekBook.TooEarly.selector);
                book.unlock(plain);
                vm.prank(callers[i]);
                vm.expectRevert(ChelekBook.TooEarly.selector);
                book.unlock(named);
            }
        }
        handOn(X, X2); // X retires before the lock ends
        vm.warp(until + 1);
        vm.prank(T);
        book.unlock(plain);
        vm.prank(T);
        book.unlock(named);
        assertEq(bal(X2), 2 * P, "to X's current key");
        assertEq(bal(Y), yb + 3 * P, "to Y");
        assertFalse(lockV(book, plain).live);
        assertFalse(lockV(book, plain).paid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(plain);
    }

    /// Every entry, by every caller, at the first and the last second of the
    /// lock: none sends the money of any of X's four orders back to X.
    function test_noEntry_returnsABuyersMoneyBeforeUntil() public {
        uint256 until = now_() + 1 days;
        // X's plain bid stands past the one proposal it knows of, its own minting
        uint256 b1 = bidAsP(X, P, 2, until, co.proposalCount() + 1);
        uint256 b2 = bidAcrossAs(X, P, 2, l1(S1), until);
        (bytes32 d1, uint256 s1) = subscribeAs(X, P, 2, noSigners(), until);
        (bytes32 d2, uint256 s2) = subscribeAs(X, P, 2, l1(S1), until);
        (bytes32 d3, uint256 f3, uint256 s3) = sellAcrossAs(C, b2, 1, until - 100);
        uint256 pid = postMint(X, 2, d1, noSigners(), until);
        uint256 xb = bal(X);
        address[6] memory callers = [X, Y, T, A, address(co), address(book)];
        uint256[2] memory moments = [now_() + 1, until];
        for (uint256 m = 0; m < 2; m++) {
            vm.warp(moments[m]);
            for (uint256 i = 0; i < callers.length; i++) {
                address who = callers[i];
                _try(who, abi.encodeCall(ChelekBook.withdraw, (b1)));
                _try(who, abi.encodeCall(ChelekBook.withdraw, (b2)));
                _try(who, abi.encodeCall(ChelekBook.unlock, (s1)));
                _try(who, abi.encodeCall(ChelekBook.unlock, (s2)));
                _try(who, abi.encodeCall(ChelekBook.unlock, (s3)));
                _try(who, abi.encodeCall(ChelekBook.collect, (s1, noSigs())));
                _try(who, abi.encodeCall(ChelekBook.collect, (s1, r1(k1, d1))));
                _try(who, abi.encodeCall(ChelekBook.collect, (s3, r1(k1, d3))));
                _try(who, abi.encodeCall(ChelekBook.collect, (s3, noSigs())));
                _try(who, abi.encodeCall(ChelekBook.thaw, (f3)));
                _try(who, abi.encodeCall(ChelekBook.mint, (pid, noSigs())));
                _try(who, abi.encodeCall(ChelekBook.mint, (pid, r1(k1, d2))));
                assertEq(bal(X), xb, "no money back to X");
            }
        }
        // what is left of each order still stands; the sale's price, its own
        // time over, went back to the bid it left and not to X
        assertEq(bidV(book, b1).seats, 2);
        assertEq(bidV(book, b2).seats, 2);
        assertTrue(lockV(book, s1).live);
        assertTrue(lockV(book, s2).live);
        assertFalse(lockV(book, s3).live);
        assertFalse(lockV(book, s3).paid);
        assertEq(bal(address(book)), 8 * P, "every unit still in the book");
    }

    function _try(address who, bytes memory data) internal {
        vm.prank(who);
        (bool ok,) = address(book).call(data);
        ok;
    }

    // ------------------------------------------------------------------
    // a form without signers stands on the proposals its buyer read
    // ------------------------------------------------------------------

    function test_proposalPosted_unsignedBid_passedOverBySell_andAnyoneWithdrawsItEarly() public {
        uint256 until = now_() + 1 days;
        uint256 pc = co.proposalCount();
        uint256 xbid = bidAs(X, P, 2, until);
        assertEq(bidV(book, xbid).posted, pc, "the count the bidder read");
        growBy(co, A); // one proposal more
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(xbid), OUT);
        uint256 ybid = bidAs(Y, P, 2, until); // placed on the present count
        (uint256 sold,) = sellAs(C, 4, two(xbid, ybid));
        assertEq(sold, 2, "only the bid naming the present count fills");
        assertEq(bidV(book, xbid).seats, 2, "the void bid untouched");
        assertEq(co.seatsOf(Y), 2);
        uint256 xb = bal(X);
        vm.prank(T);
        book.withdraw(xbid);
        assertEq(bal(X), xb + 2 * P, "returned before until");
    }

    function test_proposalPosted_unsignedSubscription_unlocksEarly_andMintAnswersBadNote() public {
        uint256 until = now_() + 3 days;
        uint256 pc = co.proposalCount();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        assertEq(termsV(book, lockId).posted, pc + 1, "the count read and one, the minting");
        growBy(co, A); // a proposal ahead of the minting
        uint256 pid = postMint(X, 2, deal, noSigners(), until);
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 xb = bal(X);
        vm.prank(T);
        book.unlock(lockId);
        assertEq(bal(X), xb + 2 * P, "returned before until");
        assertEq(co.seatsOf(X), 0);
    }

    function test_proposalPosted_signedOrders_stillLockedAndStillSettle() public {
        uint256 until = now_() + 3 days;
        uint256 ybid = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 deal, uint256 lockId) = subscribeAs(Z, P, 2, l1(S2), until);
        growBy(co, A); // a proposal posted and executed
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(ybid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        (bytes32 sd, uint256 fid,) = sellAcrossAs(C, ybid, 2, until);
        book.release(fid, r1(k1, sd));
        assertEq(co.seatsOf(Y), 2, "the sale settles");
        uint256 pid = postMint(Z, 2, deal, l1(S2), until);
        passAndFinalize(co, pid);
        uint256 w = bal(co.wallet());
        book.mint(pid, r1(k2, deal));
        assertEq(co.seatsOf(Z), 2, "the subscription mints");
        assertEq(bal(co.wallet()), w + 2 * P, "and pays");
    }

    // ------------------------------------------------------------------
    // a form without signers settles only at a company alone
    // ------------------------------------------------------------------

    function test_recordedCopy_sellAndUnsignedMintAnswerNotAlone_untilAStrike() public {
        uint256 until = now_() + 10 days;
        uint256 xbid = bidAs(X, P, 2, until);
        // Y leaves room for the record, the strike and its minting, posted in that order
        (bytes32 deal, uint256 lockId) = subscribeAsP(Y, P, 3, until, co.proposalCount() + 3);
        recordOther(co);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(xbid), OUT);
        uint256 sid = post(co, A, oneCall(COPIES, abi.encodeCall(ChelekCopies.strike, (OTHER_CHAIN))));
        uint256 pid = postMint(Y, 3, deal, noSigners(), until);
        affirmAB(co, pid);
        affirmAB(co, sid);
        warpPast(co, pid);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.mint(pid, noSigs());
        co.executeProposal(sid); // struck: alone again
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(Y), 3);
        assertTrue(lockV(book, lockId).paid);
        // proposals posted since X's bid leave it void; a bid on the present count sells
        uint256 zbid = bidAs(Z, P, 1, until);
        (uint256 sold,) = sellAs(C, 1, two(xbid, zbid));
        assertEq(sold, 1);
        assertEq(co.seatsOf(Z), 1);
    }

    function test_recordedCopy_sellNotAlone_beforeAnyCandidateIsRead() public {
        uint256 until = now_() + 10 days;
        // X leaves room for the record and the strike
        uint256 xbid = bidAsP(X, P, 2, until, co.proposalCount() + 2);
        recordOther(co);
        // the refusal holds with any arguments, even ones that would be BadSale
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 0, 0, nobody(), one(xbid), address(0));
        strikeOther(co);
        (uint256 sold,) = sellAs(C, 1, one(xbid));
        assertEq(sold, 1, "settles once struck");
    }

    /// Placing an order without signers reads no copies book: at a company
    /// that records a copy, the order is placed, settles nowhere while the
    /// record stands, and its money returns after its own until.
    function test_recordedCopy_unsignedOrdersStillPlaced_lockedToTheirUntil() public {
        recordOther(co);
        uint256 until = now_() + 1 days;
        uint256 xb = bal(X);
        uint256 xbid = bidAs(X, P, 2, until);
        (, uint256 lockId) = subscribeAs(X, P, 1, noSigners(), until);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(xbid), OUT);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(xbid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        vm.warp(until + 1);
        book.withdraw(xbid);
        book.unlock(lockId);
        assertEq(bal(X), xb);
    }

    function test_noCodeAtTheCopiesAddress_unsignedOrdersSettle() public {
        vm.etch(COPIES, "");
        uint256 until = now_() + 3 days;
        uint256 xbid = bidAs(X, P, 2, until);
        (bytes32 deal,) = subscribeAs(Y, P, 1, noSigners(), until);
        (uint256 sold,) = sellAs(C, 2, one(xbid));
        assertEq(sold, 2);
        uint256 pid = postMint(Y, 1, deal, noSigners(), until);
        passAndFinalize(co, pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(Y), 1);
    }

    function test_othersRecords_doNotStopThisCompany() public {
        uint256 until = now_() + 10 days;
        uint256 xbid = bidAs(X, P, 2, until);
        (bytes32 deal,) = subscribeAs(Y, P, 1, noSigners(), until);
        vm.prank(T);
        copies.record(OTHER_CHAIN, address(co)); // a stranger claims co as its copy
        vm.prank(address(book));
        copies.record(OTHER_CHAIN, address(0xB00C)); // the book itself records under itself
        recordOther(co2); // another company records its own copy
        (uint256 sold,) = sellAs(C, 1, one(xbid));
        assertEq(sold, 1);
        uint256 pid = postMint(Y, 1, deal, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(Y), 1);
    }

    function test_recordedCopy_signedPathsDoNotReadTheCopiesBook() public {
        uint256 until = now_() + 10 days;
        uint256 ybid = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 deal, uint256 lockId) = subscribeAs(Z, P, 2, l1(S2), until);
        (bytes32 deal2, uint256 lock2) = subscribeAs(W, P, 1, l1(S3), until);
        recordOther(co);
        (bytes32 sd, uint256 fid, uint256 sl) = sellAcrossAs(C, ybid, 2, until);
        book.release(fid, r1(k1, sd));
        assertEq(co.seatsOf(Y), 2);
        assertTrue(lockV(book, sl).paid);
        uint256 pid = postMint(Z, 2, deal, l1(S2), until);
        passAndFinalize(co, pid);
        book.mint(pid, r1(k2, deal));
        assertEq(co.seatsOf(Z), 2);
        assertTrue(lockV(book, lockId).paid);
        book.collect(lock2, r1(k3, deal2));
        assertTrue(lockV(book, lock2).paid);
    }
}
