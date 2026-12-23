// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose issuer can switch on a fee kept from what the recipient
/// receives: the sender is debited the amount, the recipient credited the
/// amount less the fee (the shape of a token with a dormant fee switch).
contract SwitchFeeToken is MockERC20 {
    uint256 public bps;
    address public issuer = msg.sender;

    function setFee(uint256 b) external {
        require(msg.sender == issuer);
        bps = b;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _feeMove(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _feeMove(from, to, value);
        return true;
    }

    function _feeMove(address from, address to, uint256 value) internal {
        require(balanceOf[from] >= value, "balance");
        uint256 fee = value * bps / 10000;
        balanceOf[from] -= value;
        balanceOf[to] += value - fee;
        balanceOf[issuer] += fee;
    }
}

/// ADV round 2: the cases no sentence names.
contract Adv2Misc is BookBase {
    function setUp() public {
        setUpBook();
    }

    /// A token whose fee is switched on after the money entered: the sale's proceeds leave
    /// the book whole by the book's count and reach the seller short by the fee; the entry of
    /// a new bid is refused; the rest returns after the bid's last second, short by the fee.
    function test_aFeeSwitchedOnAfterTheEscrow() public {
        SwitchFeeToken ft = new SwitchFeeToken();
        give(MockERC20(address(ft)), X, address(book), 1e24);
        vm.prank(X);
        uint256 bidId = book.bid(address(ft), 100, 10, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        ft.setFee(100); // one per cent, from what the recipient gets
        // the sale: two seats
        vm.prank(A);
        co.approveSeats(address(book), 2);
        vm.prank(A);
        (uint256 sold, uint256 proceeds) = book.sell(address(ft), 2, 100, nobody(), one(bidId), OUT);
        assertEq(sold, 2);
        assertEq(proceeds, 200, "the quote, and what the book counts as paid");
        assertEq(ft.balanceOf(OUT), 198, "what the seller has");
        // a new bid cannot enter
        vm.prank(X);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(ft), 100, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        // the standing bid's rest goes back the same way
        vm.warp(untilOfBid(book, bidId) + 1);
        uint256 x0 = ft.balanceOf(X);
        book.withdraw(bidId);
        assertEq(ft.balanceOf(X) - x0, 792);
        assertEq(ft.balanceOf(address(book)), 0);
    }

    /// A bid's last second at its edge, with a sale arriving from a holder in that second.
    function test_until_edges() public {
        uint256 id = placeBidUntil(X, 10, 2, vm.getBlockTimestamp() + 100);
        vm.prank(A);
        co.approveSeats(address(book), 2);
        vm.warp(vm.getBlockTimestamp() + 100);
        (uint256 sold,) = sellInto(A, 1, 0, one(id));
        assertEq(sold, 1);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(vm.getBlockTimestamp() + 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        book.withdraw(id);
        assertEq(tok.balanceOf(address(book)), 0);
    }
}
