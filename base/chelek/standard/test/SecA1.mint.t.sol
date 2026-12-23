// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, first round on the redesigned book: the paths of `mint` around a
/// subscription with signers already paid by `collect`, and a sale's deal
/// carried in a note.
contract SecA1MintTest is R0Base {
    function setUp() public {
        setUpR0();
    }

    /// Paid by `collect` on its own receipt, a subscription with signers
    /// names no proposal count, and a note that names no signers fires it
    /// on no receipt (`BadNote`). The note with its own signers mints its
    /// seats and pays nothing a second time.
    function test_collectedSignedSubscription_unsignedNoteRefused_signedNoteMintsOnce() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 10, 3, l1(S1), until);
        address w = co.wallet();
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(w), 30);
        uint256 p1 = postMint(X, 3, deal, noSigners(), until);
        passAndFinalize(co, p1);
        vm.prank(T);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p1, noSigs());
        vm.warp(now_() + 1 days); // p1's execution window runs out: no finalized issue stands
        uint256 p2 = postMint(X, 3, deal, l1(S1), until);
        affirmAB(co, p2);
        warpPast(co, p2);
        book.mint(p2, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(bal(w), 30, "paid once");
    }

    /// A note carrying a sale's deal and the bidder's signers fires on the
    /// bidder's receipt and touches neither the sale's lock nor its hold:
    /// those move by the release alone.
    function test_saleDealInANote_firesAloneAndLeavesTheSale() public {
        uint256 until = now_() + 10 days;
        uint256 id = bidAcrossAs(X, 5, 2, l1(S1), until);
        (bytes32 deal, uint256 f, uint256 L) = sellAcrossAs(A, id, 2, until);
        uint256 pid = postMint(Y, 1, deal, l1(S1), until);
        passAndFinalize(co, pid);
        bytes[] memory s = r1(k1, deal);
        book.mint(pid, s);
        assertEq(co.seatsOf(Y), 1);
        assertTrue(lockV(book, L).live);
        assertTrue(freezeV(book, f).live);
        book.release(f, s);
        assertEq(bal(OUT), 10);
        assertEq(co.seatsOf(X), 2);
    }
}
