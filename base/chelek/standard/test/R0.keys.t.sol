// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Keys after a hand-on. Every step below says whether the key that acts is
/// in office (the current key of its record) or retired (a former key).
contract R0Keys is R0Base {
    uint256 internal constant P = 1e18;
    address internal X2 = address(0x2001);
    address internal X3 = address(0x3001);
    address internal C2 = address(0xC2);

    function setUp() public {
        setUpR0();
    }

    function test_retiredKey_refusedAtEveryOrderEntry() public {
        uint256 until = now_() + 1 days;
        // X in office places a bid with signers, which C may sell into
        uint256 named = bidAcrossAs(X, P, 2, l1(S1), until);
        handOn(X, X2); // X retired, X2 in office
        handOn(C, C2); // C retired, C2 in office
        vm.startPrank(X); // retired
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), P, 1, X, until, type(uint256).max);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), P, 1, X, l1(S1), until);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribe(address(tok), P, 1, X, until, type(uint256).max);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), P, 1, X, l1(S1), until);
        vm.stopPrank();
        uint256 plain = bidAs(Y, P, 2, until); // Y in office
        vm.startPrank(C); // retired, still holding its four seats in its name
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sell(address(tok), 1, 0, nobody(), one(plain), OUT);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(named, 1, OUT, until);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(keccak256("d"), Y, 1, l1(S1), until);
        vm.stopPrank();
        // C2 in office takes C's seats into its own name and sells
        vm.prank(C2);
        co.transferSeatsFrom(C, C2, 4);
        approveBook(co, book, C2, 4);
        (uint256 sold,) = sellAs(C2, 1, one(plain));
        assertEq(sold, 1);
        // X2 in office, bound at the company, bids
        admit(co, X2);
        give(tok, X2, 10 * P);
        uint256 again = bidAs(X2, P, 1, until);
        assertEq(bidV(book, again).bidder, X2);
    }

    function test_retiredKeysOrders_returnToTheRecordsCurrentKey() public {
        uint256 until = now_() + 1 days;
        // X in office places all four orders
        uint256 plain = bidAs(X, P, 1, until);
        uint256 named = bidAcrossAs(X, P, 2, l1(S1), until);
        (, uint256 sp) = subscribeAs(X, P, 3, noSigners(), until);
        (, uint256 sn) = subscribeAs(X, P, 4, l1(S1), until);
        // C in office sells one seat into the named bid to its last second
        (, uint256 fid, uint256 sale) = sellAcrossAs(C, named, 1, until);
        uint256 xb = bal(X);
        handOn(X, X2); // X retired, X2 in office
        handOn(X2, X3); // X2 retired, X3 in office
        vm.warp(until + 1);
        book.withdraw(plain);
        book.withdraw(named);
        book.unlock(sp);
        book.unlock(sn);
        book.unlock(sale);
        book.thaw(fid);
        assertEq(bal(X), xb, "nothing to the first key");
        assertEq(bal(X2), 0, "nothing to the middle key");
        assertEq(bal(X3), 10 * P, "everything to the key in office");
        assertEq(bal(address(book)), 0);
    }

    /// X in office subscribes with no signers; the book writes X as the
    /// subscriber. After X retires, the minting that pays it must issue the
    /// seats to X, the address written, and to no other: they stand in X's
    /// name, and X2 in office takes them into its own with no allowance.
    function test_retiredSubscriber_unsignedMintIssuesToTheAddressWritten() public {
        uint256 until = now_() + 3 days;
        // X leaves room for two mintings: each is the last proposal when it is fired
        (bytes32 deal, uint256 lockId) = subscribeAsP(X, P, 3, until, co.proposalCount() + 2);
        assertEq(termsV(book, lockId).buyer, X);
        handOn(X, X2); // X retired, X2 in office
        uint256 toNew = postMint(X2, 3, deal, noSigners(), until);
        affirmAB(co, toNew);
        warpPast(co, toNew);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(toNew, noSigs());
        uint256 toOld = postMint(X, 3, deal, noSigners(), until);
        affirmAB(co, toOld);
        warpPast(co, toOld);
        uint256 w = bal(co.wallet());
        book.mint(toOld, noSigs());
        assertEq(bal(co.wallet()), w + 3 * P, "paid");
        assertEq(co.seatsOf(X), 3, "the seats stand in the retired key's name");
        assertEq(co.seatsOf(X2), 0);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 3);
        assertEq(co.seatsOf(X2), 3, "the key in office takes them");
        assertEq(co.seatsOf(X), 0);
    }

    /// X in office bids with no signers and retires; a sale into the bid
    /// sends the seats to X, the address written. X2 in office is another
    /// address than the bidder written, so the book lets it sell into its
    /// own record's bid like anyone else.
    function test_retiredBidder_seatsSoldInGoToTheAddressWritten() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAs(X, P, 3, until);
        handOn(X, X2); // X retired, X2 in office
        sellAs(C, 2, one(id)); // C in office
        assertEq(co.seatsOf(X), 2, "seats to the bidder written");
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        approveBook(co, book, X2, 2);
        uint256 out = bal(OUT);
        (uint256 sold,) = sellAs(X2, 1, one(id));
        assertEq(sold, 1, "the record's key in office sells into the record's own bid");
        assertEq(bal(OUT), out + P);
        assertEq(co.seatsOf(X), 1);
    }

    /// Receipt signers are the addresses written, whatever the succession
    /// book says of them: S1 retired still signs a receipt that releases.
    function test_signersAreTheAddressesWritten_aRetiredSignerStillReleases() public {
        uint256 until = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), until);
        (bytes32 deal, uint256 fid, uint256 sale) = sellAcrossAs(C, id, 2, until);
        handOn(X, X2); // X retired, X2 in office
        handOn(S1, address(0x51B)); // S1 retired
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 2, "seats to the bidder written");
        assertTrue(lockV(book, sale).paid);
    }
}
