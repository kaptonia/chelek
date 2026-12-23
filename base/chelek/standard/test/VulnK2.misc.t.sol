// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// The company's one call to an address its caller names, `objectUpstream`,
/// aimed at the two books whose records stand under their caller; and the
/// old key that has handed its record on, tried at every entry of the book
/// that reads a caller and at the company's thirteen and its payer's gate.
contract VulnK2Misc is AcrossBase {
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
    }

    /// `objectUpstream(upper, id, path)` makes the company call
    /// `object(uint256)` (0x860c1e83) at any `upper` a holder names. Neither
    /// book answers that selector, so no holder makes the company record,
    /// strike, declare or accede anything there.
    function test_k2_objectUpstream_reachesNeitherBook() public {
        putFamily();
        vm.prank(address(co));
        copies.record(1234, address(0xC0FFEE)); // the company's own record, as a passed act would make it
        address[] memory none = new address[](0);
        vm.prank(A);
        vm.expectRevert();
        co.objectUpstream(address(copies), 1234, none);
        assertEq(copies.copyOf(address(co), 1234), address(0xC0FFEE), "the record stands");
        vm.prank(A);
        vm.expectRevert();
        co.objectUpstream(SUCCESSION, uint256(uint160(A)), none);
        assertEq(GaleedSuccessionBook(SUCCESSION).current(address(co)), address(co));
        assertFalse(GaleedSuccessionBook(SUCCESSION).entered(address(co)));
        // nor at the company's own book
        vm.prank(A);
        vm.expectRevert();
        co.objectUpstream(address(book), 1, none);
        // nor a token's `rescue` (a balanceOf the books do not answer)
        vm.expectRevert();
        co.rescue(address(copies));
        vm.expectRevert();
        co.rescue(SUCCESSION);
    }

    /// A stranger's record about a company stands under the stranger and
    /// nowhere else; its strike reaches nothing of the company's.
    function test_k2_copies_aStrangersRecordIsItsOwn() public {
        vm.prank(address(co));
        copies.record(77, address(0xAAAA));
        vm.prank(T);
        copies.record(77, address(co));
        vm.prank(T);
        copies.strike(77);
        vm.prank(T);
        vm.expectRevert(ChelekCopies.NotRecorded.selector);
        copies.strike(77);
        assertEq(copies.copyOf(address(co), 77), address(0xAAAA));
        assertEq(copies.chainsOf(address(co)).length, 1);
    }

    /// A key that has handed its record on, after the hand-over: every book
    /// entry that reads a caller refuses it, its bid's cancellation is the
    /// current key's, its stake and its lock pay the current key, and the
    /// seat allowance it left at the book serves no sale of its own.
    function test_k2_aRetiredKey_atTheBook() public {
        putFamily();
        address K2 = address(0xBEEF2);
        // in office: X bids, subscribes with and without signers, and B (a holder) leaves the book an allowance
        uint256 bidId = placeBidUntil(X, 5, 2, now_() + 100);
        (, uint256 lk) = subscribeAs(X, 9, l1(S1), now_() + 100);
        (, uint256 lk0) = subscribeAs(X, 10, 10, noSigners(), now_() + 100);
        uint256 acrossId = bidAcrossAs(Y, 3, 2, l1(S1), 100);
        approveBook(co, book, B, 3);
        // retired
        handOnFamily(X, K2);
        handOnFamily(B, address(0xB2));
        address[] memory none = new address[](0);
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), 1, 1, X, l1(S1), vm.getBlockTimestamp() + 10);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 10);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribe(address(tok), 1, 1, X, now_() + 10, postedOf(book) + 1);
        vm.stopPrank();
        vm.startPrank(B);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sell(address(tok), 1, 0, none, one(bidId), B);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.sellAcross(acrossId, 1, B, now_() + 10);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.freeze(bytes32(0), Y, 1, l1(S1), now_() + 10);
        vm.stopPrank();
        // past their last second, the bid and both subscriptions pay K2
        vm.warp(now_() + 101);
        uint256 k0 = tok.balanceOf(K2);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(K2) - k0, 10);
        book.unlock(lk);
        book.unlock(lk0);
        assertEq(tok.balanceOf(K2) - k0, 10 + 9 + 100);
    }
}
