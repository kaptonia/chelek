// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {HookTok, FeeTok} from "./FuzzTokens.sol";

/// A plain token that calls `target` with `data` on every approve,
/// transfer and transferFrom, before it answers; it records whether a call landed.
contract CallbackTok {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    address public target;
    bytes public data;
    uint256 public landed;
    uint256 public tries;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function setHook(address t, bytes calldata d) external {
        target = t;
        data = d;
    }

    function _hook() internal {
        if (target == address(0)) return;
        tries++;
        (bool ok,) = target.call(data);
        if (ok) landed++;
    }

    function approve(address s, uint256 v) external returns (bool) {
        allowance[msg.sender][s] = v;
        _hook();
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        require(balanceOf[msg.sender] >= v, "balance");
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
        _hook();
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        uint256 a = allowance[f][msg.sender];
        require(a >= v && balanceOf[f] >= v, "allowance");
        if (a != type(uint256).max) allowance[f][msg.sender] = a - v;
        balanceOf[f] -= v;
        balanceOf[t] += v;
        _hook();
        return true;
    }
}

/// Debits its sender one unit more than it delivers.
contract GreedyTok {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    bool public on;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function turnOn() external {
        on = true;
    }

    function approve(address s, uint256 v) external returns (bool) {
        allowance[msg.sender][s] = v;
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        uint256 extra = on ? 1 : 0;
        balanceOf[msg.sender] -= v + extra;
        balanceOf[to] += v;
        return true;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        allowance[f][msg.sender] -= v;
        balanceOf[f] -= v;
        balanceOf[t] += v;
        return true;
    }
}

/// VULN round 2, the tokens: what a hostile token reaches from inside the
/// book's calls to it, and whom a token that changes its rules hurts.
contract Vuln2Tokens is VulnBase {
    function setUp() public {
        setUpVuln();
        vm.prank(A);
        co.approveSeats(address(book), 10);
    }

    /// A token that starts debiting its sender more than it delivers holds
    /// up the exits in that token alone: the good token's bid withdraws.
    function test_v2t_aGreedyToken_holdsUpItsOwnAlone() public {
        uint256 until = vm.getBlockTimestamp() + 100;
        uint256 gb = placeBidUntil(X, 7, 3, until);
        GreedyTok g = new GreedyTok();
        g.mint(Y, 1000);
        vm.prank(Y);
        g.approve(address(book), type(uint256).max);
        vm.prank(Y);
        uint256 id = book.bid(address(g), 10, 5, Y, until, postedOf(book));
        vm.warp(until + 1);
        g.turnOn();
        vm.expectRevert();
        book.withdraw(id);
        uint256 xb = tok.balanceOf(X);
        book.withdraw(gb);
        assertEq(tok.balanceOf(X) - xb, 21);
    }
}
