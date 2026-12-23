// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// The lock of a sale across chains names no signers of its own: `collect`
/// answers it with `BadReceipt` and its hold's release pays it, the hold
/// naming the bid's signers; a subscription's lock keeps its signers and its
/// `collect`.
contract SecR3Fix is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function test_fix_aSaleLockAnswersCollectWithBadReceipt_andTheReleasePays() public {
        uint256 bidId = bidAcrossAs(X, 100, 3, l1(S1), WINDOW);
        approveBook(co, book, A, 3);
        (bytes32 deal, uint256 fid, uint256 lid) = sellAcrossAs(A, bidId, 3, OUT);
        assertEq(lockV(book, lid).signers.length, 0, "the lock names no signers");
        assertEq(freezeV(book, fid).signers.length, 1, "the hold names the bid's");
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        assertFalse(lockV(book, lid).live);
    }

    /// A subscription's lock keeps its signers and its collect.
    function test_fix_aSubscriptionLockIsCollectedAsBefore() public {
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 10, l1(S2), now_() + WINDOW);
        address w = co.wallet();
        uint256 w0 = tok.balanceOf(w);
        book.collect(lid, r1(k2, deal));
        assertEq(tok.balanceOf(w) - w0, 10);
    }
}
