// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";

/// A token that calls back into the company on every transfer.
contract ReentrantToken is MockERC20 {
    Chelek public co;
    bytes public payload;
    bool public armed;
    bool public fired;
    bool public reentered;

    function arm(Chelek co_, bytes calldata p) external {
        co = co_;
        payload = p;
        armed = true;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        _move(msg.sender, to, value);
        if (armed) {
            armed = false;
            fired = true;
            (bool ok,) = address(co).call(payload);
            reentered = ok;
        }
        return true;
    }
}

/// A token that keeps a fee on every transfer.
contract FeeToken is MockERC20 {
    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        allowance[from][msg.sender] = a - value;
        _move(from, to, value - 1);
        _move(from, address(0xFEE), 1);
        return true;
    }
}

/// A token that answers false instead of reverting.
contract FalseToken is MockERC20 {
    function transfer(address, uint256) external pure override returns (bool) {
        return false;
    }

    function transferFrom(address, address, uint256) external pure override returns (bool) {
        return false;
    }
}

contract ChelekAttacks is ChelekBase {
    Chelek internal co;
    ChelekWallet internal w;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        w = ChelekWallet(co.wallet());
    }

    function test_noNativeValueAccepted() public {
        vm.deal(A, 1 ether);
        vm.prank(A);
        (bool ok,) = address(co).call{value: 1}("");
        assertFalse(ok);
        vm.prank(A);
        (ok,) = address(w).call{value: 1}("");
        assertFalse(ok);
    }

    function test_reentrancy_throughAWithdraw() public {
        ReentrantToken rt = new ReentrantToken();
        rt.mint(co.ledger(), 1000);
        vm.prank(A);
        co.book(address(rt));
        // the callback (from the ledger's transfer) tries to book again during the withdraw: refused, the withdraw lands once
        rt.arm(co, abi.encodeCall(Chelek.book, (address(rt))));
        vm.prank(A);
        co.withdraw(address(rt));
        assertTrue(rt.fired());
        assertFalse(rt.reentered());
        assertEq(rt.balanceOf(FA), 500);
        // and to withdraw again for B during B's withdraw
        rt.arm(co, abi.encodeCall(Chelek.withdrawFor, (B, address(rt))));
        vm.prank(B);
        co.withdraw(address(rt));
        assertTrue(rt.fired());
        assertFalse(rt.reentered());
        assertEq(rt.balanceOf(FB), 300);
        assertEq(co.owed(address(rt)), 200);
        // a callback during a booking (the transfer to the ledger) that tries to withdraw: refused
        rt.mint(co.ledger(), 100);
        rt.arm(co, abi.encodeCall(Chelek.withdrawFor, (C, address(rt))));
        co.book(address(rt));
        assertTrue(rt.fired());
        assertFalse(rt.reentered());
    }

    function test_reentrancy_throughAnExecutingCall() public {
        // a proposal whose call re-enters propose or executeProposal
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.affirm, (0))));
        // (structural, needs a majority: give it)
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.Reentered.selector))
        );
        co.executeProposal(id);
        uint256 id2 = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.executeProposal, (0))));
        warpPast(co, id2);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.Reentered.selector))
        );
        co.executeProposal(id2);
    }

    function test_feeOnTransfer_killsAContribution() public {
        FeeToken ft = new FeeToken();
        ft.mint(FA, 1000);
        ft.mint(FB, 600);
        ft.mint(FC, 400);
        vm.prank(FA);
        ft.approve(address(w), 1000);
        vm.prank(FB);
        ft.approve(address(w), 600);
        vm.prank(FC);
        ft.approve(address(w), 400);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(ft), 100, noIssue(), 0);
        warpPast(co, id);
        vm.expectRevert(ChelekWallet.PullFailed.selector);
        co.executeProposal(id);
    }

    function test_falseToken_isRefused() public {
        FalseToken ft = new FalseToken();
        ft.mint(address(co), 100);
        vm.prank(A);
        vm.expectRevert(Chelek.TransferFailed.selector); // the rescue's move to the ledger fails
        co.rescue(address(ft));
        ft.mint(co.ledger(), 100);
        co.book(address(ft)); // a booking moves nothing and cannot be blocked by a token's answer
        assertEq(co.owed(address(ft)), 100);
        ft.mint(address(w), 100);
        vm.prank(A);
        vm.expectRevert(ChelekWallet.TransferFailed.selector);
        w.sweep(address(ft));
    }

    function test_walletBalanceIsNoRevenue_untilSwept() public {
        tok.mint(address(w), 500);
        assertEq(co.attributed(A, address(tok)), 0);
        vm.prank(address(0xBAD));
        vm.expectRevert(ChelekWallet.NotHolder.selector);
        w.sweep(address(tok));
    }

    function test_walletCannotBeReinitialised() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(ChelekWallet.Bound.selector);
        w.init();
        assertEq(w.company(), address(co));
    }

    function test_frontRun_foundWithSameValuesIsTheSameCompany() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("front");
        address expected = companyAddress(c);
        // a stranger deploys and founds first, with the charter's own values
        vm.prank(address(0xBAD));
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        assertEq(a, expected);
        vm.prank(address(0xBAD));
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        // the founders got exactly their company: the stranger holds nothing there
        assertFalse(Chelek(a).holds(address(0xBAD)));
        assertEq(Chelek(a).seatsOf(A), 10);
    }

    function test_managerCannotSpendWithoutTheWindow() public {
        string[] memory tags;
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0x11A), tags))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        tok.mint(address(w), 1000);
        uint256 spend = post(
            co,
            address(0x11A),
            oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(tok), address(0x11A), 1000)))
        );
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(spend);
        vm.prank(address(0x11A));
        vm.expectRevert(ChelekWallet.NotCompany.selector);
        w.pay(address(tok), address(0x11A), 1000);
        // one holder ends it
        vm.prank(C);
        co.dismiss(address(0x11A));
        warpPast(co, spend);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(spend);
        assertEq(tok.balanceOf(address(w)), 1000);
    }

    function test_anyoneBooksAnyToken_andSeatsMoveAtConstantCost() public {
        // a stranger books a hundred junk tokens; a seat transfer costs the same after
        uint256 before = gasleft();
        vm.prank(A);
        co.transferSeats(B, 1);
        uint256 g0 = before - gasleft();
        for (uint256 i = 0; i < 100; i++) {
            MockERC20 junk = new MockERC20();
            junk.mint(co.ledger(), 1);
            vm.prank(address(0xBAD));
            co.book(address(junk));
        }
        before = gasleft();
        vm.prank(A);
        co.transferSeats(B, 1);
        uint256 g1 = before - gasleft();
        assertLt(g1, g0 + 20000);
        // an absurd arrival is booked in parts of at most 2^96, never corrupting the accumulator
        MockERC20 huge = new MockERC20();
        huge.mint(co.ledger(), uint256(1) << 100);
        co.book(address(huge));
        assertEq(co.owed(address(huge)), uint256(1) << 96);
        co.book(address(huge));
        assertEq(co.owed(address(huge)), uint256(2) << 96);
    }

    function test_proposalCannotReachAttributedRevenue() public {
        tok.mint(co.ledger(), 1000);
        co.book(address(tok));
        // a manager's spend of the ledger's money: the ledger pays for the company's withdraw alone
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeCall(MockERC20.transfer, (address(0xBAD), 1000))));
        warpPast(co, id);
        vm.expectRevert(); // the company address holds nothing: the transfer fails
        co.executeProposal(id);
        // nor by ordering the ledger directly: the ledger pays only while the company withdraws
        id = post(co, A, oneCall(co.ledger(), abi.encodeCall(ChelekLedger.pay, (address(tok), address(0xBAD), 1000))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekLedger.NotPaying.selector)
            )
        );
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(0xBAD)), 0);
        assertEq(tok.balanceOf(co.ledger()), 1000);
    }

    function test_foreignWalletCannotBeBoundWithoutItsWord() public {
        // B names A's funding wallet as its own: nothing is pulled from FA for B's seats
        vm.prank(B);
        co.bindWallet(FA, address(0));
        fund(FA, 10000, address(co));
        fund(FC, 400, address(co));
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 100, noIssue(), 0);
        warpPast(co, id);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        assertEq(tok.balanceOf(FA), 10000);
    }
}

contract ChelekAttacks2 is ChelekAttacks {
    /// The upstream veto reaches any upper that answers `object` for a holder; a stranger still cannot.
    function test_upstreamVeto_upperIsCalledNotTrusted() public {
        // a second company founded on this logic with co as a holder
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("upper2");
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(A, 10);
        c.holders[1] = Chelek.Holder(address(co), 10);
        Chelek up = foundCompany(c);
        uint256 id = post(up, A, oneCall(address(0x1), hex""));
        address[] memory path;
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.objectUpstream(address(up), id, path);
        vm.prank(B);
        co.objectUpstream(address(up), id, path);
        (, Chelek.State st,,,,,,,,,) = up.proposalOf(id);
        assertTrue(st == Chelek.State.Objected);
    }

    /// A silent proposal cannot reach revenue: it lands at the ledger, which pays for a withdrawal alone.
    function test_silentApprovalReachesNoRevenue() public {
        uint256 id =
            post(co, A, oneCall(address(tok), abi.encodeCall(MockERC20.approve, (address(0xBAD), type(uint256).max))));
        warpPast(co, id);
        co.executeProposal(id);
        tok.mint(co.ledger(), 5000); // a venue pays the ledger
        vm.prank(address(0xBAD));
        vm.expectRevert();
        tok.transferFrom(address(co), address(0xBAD), 5000);
        co.book(address(tok));
        assertEq(co.owed(address(tok)), 5000);
    }
}
