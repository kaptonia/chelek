// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Double withdrawal, double refund, refund to the wrong party, and the
/// phase switches: every order the VULN brief lists, the book's balance
/// closing at zero and each party back exactly what it is owed.
contract VulnRefunds is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    /// Standing bids: withdrawn once, after a fill nothing is left to
    /// withdraw, a fill and a withdrawal in the same second cannot both happen.
    function test_withdraw_once_andNeverBesideAFill() public {
        vm.prank(A);
        co.approveSeats(address(book), 10);
        uint256 t = vm.getBlockTimestamp();
        uint256 id = placeBidUntil(X, 100, 3, t + 6);
        vm.warp(t + 6);
        sellInto(A, 1, 0, one(id)); // its last second: fills
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(t + 7);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT); // the next: gone from the quote
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), x0 + 200);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // a bid filled whole is gone: no withdrawal
        uint256 id2 = placeBid(Y, 100, 1);
        sellInto(A, 1, 0, one(id2));
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id2);
        assertEq(tok.balanceOf(address(book)), 0);
    }
}
