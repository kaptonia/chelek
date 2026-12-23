// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A lock `sellAcross` made is paid by its hold's release alone: `collect`
/// answers it with `BadReceipt` while it stands and `NotLive` once the
/// release paid it. A subscription's lock is collected on its own
/// signers' receipt, and one with no signers on none.
contract AdvK3Fix is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    /// An honest course: the release pays and moves at once, at any second
    /// through `until`; `collect` on that lock is refused before and after.
    function testFuzz_fix_theReleaseAlonePaysASaleAcross(uint256 when) public {
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + WINDOW);
        approveBook(co, book, A, 3);
        uint256 t0 = now_();
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lid) = book.sellAcross(bidId, 3, OUT, untilOfBid(book, bidId));
        vm.warp(t0 + when % (WINDOW + 1));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lid, r1(k1, deal));
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(co.seatsOf(X), 3);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.warp(t0 + WINDOW + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
    }

    /// A subscription that names signers is collected on their receipt; one
    /// that names none is collected on no receipt.
    function test_fix_aSubscriptionCollectsOnItsOwnSignersAlone() public {
        (bytes32 sd, uint256 sl) = subscribeAs(Y, 50, l1(S2), now_() + WINDOW);
        book.collect(sl, r1(k2, sd));
        assertEq(tok.balanceOf(co.wallet()), 50);
        (bytes32 nd, uint256 nl) = subscribeAs(Y, 50, noSigners(), now_() + WINDOW);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(nl, new bytes[](0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(nl, r1(k2, nd));
        assertEq(tok.balanceOf(co.wallet()), 50);
    }
}
