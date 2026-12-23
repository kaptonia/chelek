// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// VULN round 2, integers at their edges: prices near 2^256 at a standing
/// bid and at a subscription.
contract Vuln2Extremes is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    /// A price of 2^255 for one seat escrows and sells; for two it
    /// overflows and nothing is placed; a subscription at 2^255 for one seat
    /// with no signers is paid by the minting that names it, to the unit.
    function test_v2x_pricesNear2to256() public {
        MockERC20 big = new MockERC20();
        big.mint(X, 1 << 255);
        vm.prank(X);
        big.approve(address(book), type(uint256).max);
        vm.prank(X);
        vm.expectRevert(); // panic 0x11
        book.bid(address(big), 1 << 255, 2, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(X);
        uint256 id = book.bid(address(big), 1 << 255, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(A);
        co.approveSeats(address(book), 1);
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(big), 1, 1 << 255, nobody(), one(id), OUT);
        assertEq(sold, 1);
        assertEq(proceeds, 1 << 255);
        assertEq(big.balanceOf(OUT), 1 << 255);
        // the subscription
        MockERC20 big2 = new MockERC20();
        big2.mint(Y, (1 << 255) + 10);
        vm.prank(Y);
        big2.approve(address(book), type(uint256).max);
        address[] memory none = new address[](0);
        uint256 until = vm.getBlockTimestamp() + 20 * WINDOW;
        vm.prank(Y);
        vm.expectRevert(); // panic 0x11
        book.subscribe(address(big2), 1 << 255, 2, Y, until, postedOf(book) + 1);
        vm.prank(Y);
        (bytes32 deal,) = book.subscribe(address(big2), 1 << 255, 1, Y, until, postedOf(book) + 1);
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, address(book), 1, 0);
        vm.prank(A);
        uint256 pid = co.propose(
            0,
            oneCall(address(book), abi.encodeCall(ChelekBook.note, (deal, none, vm.getBlockTimestamp() + 10 * WINDOW))),
            address(big2),
            0,
            issue,
            0
        );
        affirmMajority(pid);
        warpPast(co, pid);
        book.mint(pid, new bytes[](0));
        assertEq(big2.balanceOf(co.wallet()), 1 << 255);
        assertEq(big2.balanceOf(Y), 10);
        assertEq(co.seatsOf(Y), 1);
    }

}
