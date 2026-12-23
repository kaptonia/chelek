// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

interface IHooked {
    function onSend(address to, uint256 v) external;
    function onReceive(address from, uint256 v) external;
}

/// ERC-777's two hooks over ERC-20 calls: a registered sender is called
/// before its tokens leave, a registered receiver after they arrive; only
/// the address itself registers.
contract BothHookTok is MockERC20 {
    mapping(address => bool) public hooked;

    function register() external {
        hooked[msg.sender] = true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (hooked[to]) IHooked(to).onReceive(msg.sender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        if (hooked[from]) IHooked(from).onSend(to, value);
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        if (a != type(uint256).max) allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        if (hooked[to]) IHooked(to).onReceive(from, value);
        return true;
    }
}

/// A trader whose two hooks revert while armed, and count every call.
contract Griefer is IHooked {
    bool public armed;
    uint256 public calls;

    function arm(bool a) external {
        armed = a;
    }

    function onSend(address, uint256) external {
        calls++;
        if (armed) revert("grief");
    }

    function onReceive(address, uint256) external {
        calls++;
        if (armed) revert("grief");
    }

    function run(address to, bytes calldata data) external returns (bytes memory ret) {
        bool ok;
        (ok, ret) = to.call(data);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}

/// VULN round 3, a counterparty's token hooks on every path of the book
/// and the table: a hook is called only on its own address's money, so an
/// armed hook stops its owner's operations and no one else's (a sale into
/// its bid, a bid that pushes it off, a settlement that mints to it); the
/// one place it stops others is a contribution, which is a holder's veto
/// by design.
contract Vuln3Tokens is VulnBase {
    BothHookTok internal bt;
    Griefer internal g;

    function setUp() public {
        setUpVuln();
        bt = new BothHookTok();
        g = new Griefer();
        g.run(address(co), abi.encodeCall(Chelek.bindWallet, (address(g), address(0))));
        g.run(address(co), abi.encodeCall(Chelek.acceptFunding, (address(g))));
        g.run(address(bt), abi.encodeCall(MockERC20.approve, (address(book), type(uint256).max)));
        g.run(address(bt), abi.encodeCall(BothHookTok.register, ()));
        bt.mint(address(g), 1e24);
        bt.mint(X, 1e24);
        vm.prank(X);
        bt.approve(address(book), type(uint256).max);
        vm.prank(A);
        co.approveSeats(address(book), type(uint256).max);
    }

    function test_v3t_anArmedHook_stopsItsOwnerAlone() public {
        // standing bids: the griefer's and X's; a sale into both runs no hook of the griefer's
        bytes memory r = g.run(address(book), abi.encodeCall(ChelekBook.bid, (address(bt), 2e18, 2, address(g), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 gb = abi.decode(r, (uint256));
        vm.prank(X);
        uint256 xb = book.bid(address(bt), 1e18, 2, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        uint256 seen = g.calls();
        g.arm(true);
        vm.prank(A);
        (uint256 sold,) = book.sell(address(bt), 3, 0, nobody(), two(gb, xb), OUT);
        assertEq(sold, 3);
        assertEq(co.seatsOf(address(g)), 2);
        assertEq(g.calls(), seen, "a sale calls no hook of a buyer");
        // the griefer's own withdrawal is stopped by its own hook, X's is not
        // gb was filled whole; the griefer places another to withdraw
        g.arm(false);
        r = g.run(address(book), abi.encodeCall(ChelekBook.bid, (address(bt), 2e18, 1, address(g), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        uint256 gb2 = abi.decode(r, (uint256));
        g.arm(true);
        vm.warp(untilOfBid(book, gb2) + 1);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.withdraw(gb2);
        book.withdraw(xb);
        g.arm(false);
        book.withdraw(gb2);
        assertEq(bt.balanceOf(address(book)), 0);

        // subscriptions: the griefer's unlock is stopped by its own hook, X's is not
        address[] memory none = new address[](0);
        uint256 u = vm.getBlockTimestamp() + 100;
        r = g.run(address(book), abi.encodeCall(ChelekBook.subscribe, (address(bt), 1e18, 3, address(g), u, postedOf(book) + 1)));
        (, uint256 gs) = abi.decode(r, (bytes32, uint256));
        vm.prank(X);
        (, uint256 xs) = book.subscribe(address(bt), 1e18, 2, X, u, postedOf(book) + 1);
        g.arm(true);
        vm.warp(u + 1);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.unlock(gs);
        book.unlock(xs);
        g.arm(false);
        book.unlock(gs);
        assertEq(bt.balanceOf(address(book)), 0);
    }

    /// The one place a hook stops others: a contribution pulls from every
    /// holder's funding wallet, and an armed hook there kills the act, as an
    /// unbound wallet or an objection would.
    function test_v3t_aContributionDiesOnAnArmedFunder_asOnAnyVeto() public {
        vm.prank(A);
        co.transferSeats(address(g), 1);
        address w = co.wallet();
        g.run(address(bt), abi.encodeCall(MockERC20.approve, (w, type(uint256).max)));
        address[3] memory fs = [FA, FB, FC];
        for (uint256 i = 0; i < 3; i++) {
            bt.mint(fs[i], 1e21);
            vm.prank(fs[i]);
            bt.approve(w, type(uint256).max);
        }
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(bt), 0 + 1e18, noIssue(), keccak256("contribution"));
        g.arm(true);
        warpPast(co, id);
        vm.expectRevert(ChelekWallet.PullFailed.selector);
        co.executeProposal(id);
        g.arm(false);
        co.executeProposal(id);
        assertEq(bt.balanceOf(w), 20e18);
    }
}
