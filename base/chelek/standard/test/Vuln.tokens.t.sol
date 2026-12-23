// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose every transfer, pull and approval fires a list of calls
/// and records what each answered.
contract ReentryToken is MockERC20 {
    address[] public targets;
    bytes[] public datas;
    bool public armed;
    uint256 public fired;
    uint256 public succeeded;

    function arm(address[] calldata t, bytes[] calldata d) external {
        delete targets;
        delete datas;
        for (uint256 i = 0; i < t.length; i++) {
            targets.push(t[i]);
            datas.push(d[i]);
        }
        armed = true;
    }

    function disarm() external {
        armed = false;
    }

    function _hook() internal {
        if (!armed) return;
        armed = false; // one round per outer call
        for (uint256 i = 0; i < targets.length; i++) {
            (bool ok,) = targets[i].call(datas[i]);
            fired += 1;
            if (ok) succeeded += 1;
        }
        armed = true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _hook();
        _move(msg.sender, to, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        _hook();
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        return true;
    }
}

/// A token that charges the sender a fee on top when a spender pulls: the
/// recipient gets the amount, the owner pays more.
contract SpenderFeeToken is MockERC20 {
    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        _move(from, address(0xFEE), value / 100);
        return true;
    }
}

/// A token that answers false and moves nothing.
contract FalseToken is MockERC20 {
    function transferFrom(address, address, uint256) external pure override returns (bool) {
        return false;
    }
}

/// Malicious and odd tokens against the book, the company, the wallet and a
/// second book, each in the act where the token is called.
contract VulnTokens is VulnBase {
    function setUp() public {
        setUpVuln();
    }

    /// A false-answering token never enters, and a mute token works (shown
    /// in Book.bids); a token at an address with no code never enters
    /// either, since the balance read is a call that needs code.
    function test_tokens_falseAndCodeless_neverEnter() public {
        FalseToken ft = new FalseToken();
        vm.prank(X);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(ft), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        vm.prank(X);
        vm.expectRevert();
        book.bid(address(0xC0DE1E55), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        assertEq(book.bidCount(), 0);
    }
}
