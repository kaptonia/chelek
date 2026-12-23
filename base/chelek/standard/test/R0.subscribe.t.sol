// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A subscription states a price a seat and a number of seats; with signers
/// it is paid, on the chain of its money, in the call that mints its seats,
/// on its own signers' receipt.
contract R0Subscribe is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    // ------------------------------------------------------------------
    // the subscription's terms
    // ------------------------------------------------------------------

    function test_subscribe_locksPriceTimesSeats_andWritesItsRecords() public {
        uint256 until = now_() + 3 days;
        uint256 price = 3e17;
        uint256 lockIdExp = book.lockCount() + 1;
        bytes32 dealExp = specDeal(block.chainid, address(book), lockIdExp);
        uint256 xb = bal(X);
        vm.recordLogs();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, price, 7, l2(S1, S2), until);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(lockId, lockIdExp);
        assertEq(deal, dealExp);
        assertEq(bal(X), xb - 7 * price, "price times seats pulled");
        assertEq(bal(address(book)), 7 * price);
        LockV memory k = lockV(book, lockId);
        assertEq(k.payer, X);
        assertEq(k.token, address(tok));
        assertEq(k.amount, 7 * price);
        assertEq(k.payee, co.wallet());
        assertEq(k.deal, deal);
        assertEq(k.signers.length, 2);
        assertEq(k.signers[0], S1);
        assertEq(k.signers[1], S2);
        assertEq(k.until, until);
        assertTrue(k.live);
        assertFalse(k.paid);
        TermsV memory t = termsV(book, lockId);
        assertEq(t.seats, 7);
        assertEq(t.buyer, X);
        assertEq(t.bidId, 0);
        assertEq(t.posted, 0, "a subscription with signers names no count");
        assertEq(book.subscriptionOf(deal), lockId);
        uint256 iLocked = type(uint256).max;
        uint256 iSub = type(uint256).max;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter != address(book)) continue;
            if (logs[i].topics[0] == Locked.selector) iLocked = i;
            if (logs[i].topics[0] == Subscribed.selector) iSub = i;
        }
        assertLt(iLocked, iSub, "Locked, then Subscribed");
        assertEq(logs[iLocked].data, abi.encode(X, address(tok), 7 * price, co.wallet(), until));
        assertEq(logs[iSub].topics[1], bytes32(lockId));
        assertEq(logs[iSub].topics[2], deal);
        assertEq(logs[iSub].topics[3], bytes32(uint256(uint160(X))));
        assertEq(logs[iSub].data, abi.encode(price, uint256(7)));
        // the form without signers
        uint256 pc = co.proposalCount();
        (bytes32 d2, uint256 l2_) = subscribeAs(Y, P, 2, noSigners(), until);
        assertEq(termsV(book, l2_).posted, pc + 1, "the count read and one");
        assertEq(lockV(book, l2_).signers.length, 0);
        assertEq(lockV(book, l2_).amount, 2 * P);
        assertEq(book.subscriptionOf(d2), l2_);
        assertEq(termsV(book, l2_).buyer, Y);
    }

    function test_subscribe_refusals() public {
        uint256 until = now_() + 1 days;
        uint256 any = type(uint256).max;
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), 0, 1, X, until, any);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), P, 0, X, until, any);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), P, 1, X, now_(), any);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), P, 1, X, now_() - 1, any);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribe(address(tok), P, 1, Y, until, any);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), 0, 1, X, l1(S1), until);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), P, 0, X, l1(S1), until);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribeAcross(address(tok), P, 1, X, l1(S1), now_());
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), P, 1, Y, l1(S1), until);
        address[] memory nine = new address[](9);
        for (uint256 i = 0; i < 9; i++) {
            nine[i] = address(uint160(0x5000 + i));
        }
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), P, 1, X, nine, until);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), P, 1, X, l2(S1, S1), until);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), P, 1, X, l2(S1, address(0)), until);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), P, 1, X, noSigners(), until);
        // the list is read before the rest of the terms
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), 0, 0, Y, noSigners(), now_());
        vm.expectRevert(); // price times seats overflows
        book.subscribe(address(tok), type(uint256).max, 2, X, until, any);
        vm.expectRevert(); // price times seats overflows
        book.subscribeAcross(address(tok), type(uint256).max, 2, X, l1(S1), until);
        vm.stopPrank();
        vm.prank(T);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.subscribe(address(tok), P, 1, T, until, any);
        vm.prank(T);
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.subscribeAcross(address(tok), P, 1, T, l1(S1), until);
        vm.prank(address(co));
        vm.expectRevert(ChelekBook.NotAdmitted.selector);
        book.subscribe(address(tok), P, 1, address(co), until, any);
        assertEq(book.lockCount(), 0);
    }

    function test_subscribe_fromTheCallersWallet_returnsThere() public {
        address w = create2Address(X, bytes32(0), keccak256(proxyInitcode(address(walletLogic))));
        tok.mint(w, 5 * P);
        vm.prank(w);
        tok.approve(address(book), type(uint256).max);
        uint256 until = now_() + 1 days;
        uint256 posted = co.proposalCount() + 1;
        vm.prank(X);
        (, uint256 lockId) = book.subscribe(address(tok), P, 5, w, until, posted);
        assertEq(lockV(book, lockId).payer, w);
        assertEq(bal(w), 0);
        vm.warp(until + 1);
        book.unlock(lockId);
        assertEq(bal(w), 5 * P);
    }

    // ------------------------------------------------------------------
    // with signers: the minting pays on the chain of the money
    // ------------------------------------------------------------------

    function _signed(address who, uint256 seats, uint256 until) internal returns (bytes32 deal, uint256 lockId, uint256 pid) {
        (deal, lockId) = subscribeAs(who, P, seats, l1(S1), until);
        pid = postMint(who, seats, deal, l1(S1), until);
        passAndFinalize(co, pid);
    }

    function test_signedSubscription_mintPaysAndMintsInOneCall_thenCollectIsNotLive() public {
        (bytes32 deal, uint256 lockId, uint256 pid) = _signed(X, 3, now_() + 3 days);
        address wallet = co.wallet();
        uint256 w = bal(wallet);
        vm.expectEmit(true, true, false, true, address(book));
        emit MintFired(pid, deal);
        vm.expectEmit(true, true, false, true, address(book));
        emit Collected(lockId, deal);
        vm.prank(T);
        book.mint(pid, r1(k1, deal));
        assertEq(bal(wallet), w + 3 * P, "paid");
        assertEq(co.seatsOf(X), 3, "minted");
        assertEq(co.seatCount(), 23);
        LockV memory k = lockV(book, lockId);
        assertFalse(k.live);
        assertTrue(k.paid);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        assertEq(bal(address(book)), 0);
    }

    function test_signedSubscription_noteNamingOtherSigners_refusedOnTheChainOfTheMoney() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        // the company names its own key in the note
        uint256 pid = postMint(X, 3, deal, l1(S2), until);
        passAndFinalize(co, pid);
        uint256 w = bal(co.wallet());
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k2, deal)); // the note's receipt, not the subscription's
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, deal)); // the subscription's, not the note's
        assertEq(bal(co.wallet()), w);
        assertEq(co.seatsOf(X), 0);
        assertTrue(lockV(book, lockId).live);
        // a note naming the subscriber's signer and another
        uint256 pid2 = postMint(X, 3, deal, l2(S1, S2), until);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid2, r2(k1, k2, deal));
        assertEq(bal(address(book)), 3 * P);
    }

    /// The minting passed and not finalized: no finalized issue stands, and
    /// the receipt pays by `collect` ahead of the minting.
    function test_signedSubscription_collectThenMint_paysOnceAndMints() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 pid = postMint(X, 3, deal, l1(S1), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        assertEq(co.standing(), 0);
        address wallet = co.wallet();
        uint256 w = bal(wallet);
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(wallet), w + 3 * P);
        book.mint(pid, r1(k1, deal));
        assertEq(bal(wallet), w + 3 * P, "paid once");
        assertEq(co.seatsOf(X), 3, "minted");
    }

    function test_signedSubscription_returned_thenMintIsNotLive() public {
        uint256 lockUntil = now_() + 2 hours;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), lockUntil);
        uint256 pid = postMint(X, 3, deal, l1(S1), now_() + 3 days);
        passAndFinalize(co, pid);
        vm.warp(lockUntil + 1);
        book.unlock(lockId);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 0);
    }

    function test_signedSubscription_pastItsUntil_notReturned_noteLater_mintTooLate() public {
        uint256 lockUntil = now_() + 1 hours + 30 minutes;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), lockUntil);
        uint256 pid = postMint(X, 3, deal, l1(S1), now_() + 3 days);
        passAndFinalize(co, pid);
        vm.warp(lockUntil + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(pid, r1(k1, deal));
        assertTrue(lockV(book, lockId).live);
        assertEq(co.seatsOf(X), 0);
    }

    function test_signedSubscription_pastTheNotesUntil_mintTooLate() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 noteUntil = now_() + 1 hours + 10 minutes;
        uint256 pid = postMint(X, 3, deal, l1(S1), noteUntil);
        passAndFinalize(co, pid);
        vm.warp(noteUntil + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(pid, r1(k1, deal));
    }

    /// A deal this book has no subscription for (the copy on another chain
    /// holds it): the minting fires on the receipt and pays nothing here.
    function test_dealOfAnotherChain_mintsOnTheReceipt_andPaysNothingHere() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal2, uint256 lock2) = subscribeAt(book2, X, P, 3, l1(S1), until);
        assertEq(book.subscriptionOf(deal2), 0);
        uint256 pid = postMint(X, 3, deal2, l1(S1), until);
        passAndFinalize(co, pid);
        uint256 w = bal(co.wallet());
        uint256 w2 = bal(co2.wallet());
        uint256 bk = bal(address(book));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, noSigs());
        book.mint(pid, r1(k1, deal2));
        assertEq(co.seatsOf(X), 3, "minted here");
        assertEq(bal(co.wallet()), w, "no money here");
        assertEq(bal(co2.wallet()), w2, "nor there");
        assertEq(bal(address(book)), bk);
        assertTrue(lockV(book2, lock2).live, "the other chain's lock stands");
    }

    /// A receipt names a deal and no proposal: two proposals that carry the
    /// same note, passed and not finalized, are both fired by it. The one
    /// that issues the seats to another holder, fired first, pays the
    /// subscription and moves the seat count, after which the company
    /// refuses the one that issues them to the subscriber.
    function test_aReceiptFiresAnyPassedProposalCarryingItsNote() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 toX = postMint(X, 3, deal, l1(S1), until);
        uint256 toY = postMint(Y, 3, deal, l1(S1), until);
        affirmAB(co, toX);
        affirmAB(co, toY);
        warpPast(co, toX);
        bytes[] memory receipt = r1(k1, deal);
        uint256 w = bal(co.wallet());
        book.mint(toY, receipt);
        assertEq(bal(co.wallet()), w + 3 * P, "X's money paid");
        assertEq(co.seatsOf(Y), 3, "the seats to Y");
        assertTrue(lockV(book, lockId).paid);
        vm.expectRevert(Chelek.SeatsChanged.selector);
        book.mint(toX, receipt);
        assertEq(co.seatsOf(X), 0, "none to X");
    }

    /// The same two proposals with the subscriber's finalized: while it
    /// stands the book pays the subscription to no other proposal, and the
    /// rival is refused once the subscriber's has minted.
    function test_aFinalizedMintingStandsAloneAgainstARivalNote() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 toX = postMint(X, 3, deal, l1(S1), until);
        uint256 toY = postMint(Y, 3, deal, l1(S1), until);
        affirmAB(co, toY);
        passAndFinalize(co, toX);
        bytes[] memory receipt = r1(k1, deal);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(toY, receipt);
        book.mint(toX, receipt);
        assertEq(co.seatsOf(X), 3);
        vm.expectRevert(Chelek.SeatsChanged.selector);
        book.mint(toY, receipt);
        assertEq(co.seatsOf(Y), 0);
    }

    function test_receiptFaults_refusedByMint() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l2(S1, S2), until);
        uint256 pid = postMint(X, 3, deal, l2(S1, S2), until);
        passAndFinalize(co, pid);
        bytes[][] memory bad = new bytes[][](9);
        bad[0] = r1(k1, deal); // one signature short
        bad[1] = r2(k2, k1, deal); // out of order
        bad[2] = r2(k1, k3, deal); // a stranger's key
        bad[3] = r2(k1, k2, deal);
        bad[3][1][5] = bytes1(uint8(bad[3][1][5]) ^ 1); // one bit flipped
        bad[4] = new bytes[](3); // one signature over
        bad[4][0] = sig(k1, deal);
        bad[4][1] = sig(k2, deal);
        bad[4][2] = sig(k3, deal);
        bad[5] = r2(k1, k2, keccak256("another deal")); // another deal
        bad[6] = r2(k1, k2, deal); // s in the upper half
        bad[6][0] = _highS(bad[6][0]);
        bad[7] = r2(k1, k2, deal); // v neither 27 nor 28
        bad[7][1][64] = bytes1(uint8(1));
        bad[8] = r2(k1, k2, deal); // 64 bytes
        bad[8][0] = _cut(bad[8][0]);
        for (uint256 i = 0; i < bad.length; i++) {
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.mint(pid, bad[i]);
        }
        assertTrue(lockV(book, lockId).live);
        assertEq(co.seatsOf(X), 0);
        book.mint(pid, r2(k1, k2, deal));
        assertEq(co.seatsOf(X), 3);
    }

    function _highS(bytes memory s65) internal pure returns (bytes memory out) {
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := mload(add(s65, 32))
            s := mload(add(s65, 64))
            v := byte(0, mload(add(s65, 96)))
        }
        out = abi.encodePacked(r, bytes32(ORDER - uint256(s)), v == 27 ? uint8(28) : uint8(27));
    }

    function _cut(bytes memory s65) internal pure returns (bytes memory out) {
        out = new bytes(64);
        for (uint256 i = 0; i < 64; i++) {
            out[i] = s65[i];
        }
    }
}
