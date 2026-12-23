// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN k5: keys at the book, every step of the former key taken after it
/// retired: an allowance the former key left at the book is spent by nobody.
contract VulnK5Keys is AcrossBase {
    address internal X2 = address(0x2001);

    function setUp() public {
        setUpAcross();
    }

    function test_k5_retiredKeysAllowance_atTheBook_isSpentByNobody() public {
        putFamily();
        admit(co, X2);
        handOnFamily(X, X2);
        assertEq(tok.allowance(X, address(book)), type(uint256).max);
        // the current key cannot name the former key as payer anywhere
        vm.startPrank(X2);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bidAcross(address(tok), 1, 1, X, l1(S1), vm.getBlockTimestamp() + 10);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 10);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.subscribe(address(tok), 100, 5, X, now_() + 10, postedOf(book) + 1);
        vm.stopPrank();
        // nor anyone else; and the former key itself acts nowhere
        vm.prank(Y);
        vm.expectRevert(ChelekBook.BadPayer.selector);
        book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.startPrank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 10);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.subscribe(address(tok), 100, 5, X, now_() + 10, postedOf(book) + 1);
        vm.stopPrank();
        // at the company a gated issue naming the former key as payer is fired by nobody
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, X, 1, 5);
        vm.prank(A);
        uint256 pid = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        warpPast(co, pid);
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.consentIssue(pid);
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector); // the payer named, admitted only as a current key
        co.executeProposal(pid);
        vm.prank(X2);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        assertEq(tok.balanceOf(X), 1e30, "the former key's money is untouched");
    }

}
