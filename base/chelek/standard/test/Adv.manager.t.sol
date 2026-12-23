// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// ADV: a stolen manager key at a company that trades at another's book.
/// Every act below is one the manager can post (none structural).
contract AdvManagerKey is BookBase {
    Chelek internal P;
    ChelekWallet internal pw;
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    address internal THIEF = address(0x7E1F);

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("investor"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        string[] memory tags = new string[](0);
        calls[2] = Chelek.Call(address(P), 0, abi.encodeCall(Chelek.appoint, (THIEF, tags)));
        _passAtP(calls);
        vm.prank(A);
        co.transferSeats(address(P), 5); // P holds five seats at co
        // the thief's own bid at co's book, at a price of one
        admit(co, THIEF);
        give(tok, THIEF, address(book), 1e24);
        vm.prank(THIEF);
        book.bid(address(tok), 1, 5, THIEF, vm.getBlockTimestamp() + LIFE, postedOf(book));
    }

    function _passAtP(Chelek.Call[] memory calls) internal {
        uint256 id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    /// The manager's silent act, fired once its window has run with no objection.
    function _silent(Chelek.Call[] memory calls) internal returns (bool ok, bytes memory ret) {
        vm.prank(THIEF);
        uint256 id = P.propose(0, calls, address(0), 0, noIssue(), 0);
        warpPast(P, id);
        (ok, ret) = address(P).call(abi.encodeCall(Chelek.executeProposal, (id)));
    }

    function test_managerKey_cannotMoveTheSeatsPHolds() public {
        // into the thief's bid at a price of one
        (bool ok,) = _silent(oneCall(address(book), abi.encodeCall(ChelekBook.sell, (address(tok), 5, 0, nobody(), one(1), THIEF))));
        assertFalse(ok);
        // straight, with P as its own operator
        (ok,) = _silent(oneCall(address(co), abi.encodeCall(Chelek.transferSeatsFrom, (address(P), THIEF, 5))));
        assertFalse(ok);
        // nor can it post the approval
        vm.prank(THIEF);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        P.propose(0, oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(book), 5))), address(0), 0, noIssue(), 0);
        vm.prank(THIEF);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        P.propose(0, oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(P), 5))), address(0), 0, noIssue(), 0);
        assertEq(co.seatsOf(address(P)), 5);
    }

    /// With P itself named as payer, the book pulls from P's own address,
    /// which holds strays alone; a silent act could send those anywhere already.
    function test_managerKey_payerTheCompanyItself_reachesStraysAlone() public {
        tok.mint(address(P), 700); // sent to the company by mistake
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(tok), 0, abi.encodeCall(MockERC20.approve, (address(book), 700)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 700, 1, address(P), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        (bool ok,) = _silent(calls);
        assertTrue(ok);
        assertEq(tok.balanceOf(address(P)), 0);
        // a bid that needs more than the strays fails
        calls[0] = Chelek.Call(address(tok), 0, abi.encodeCall(MockERC20.approve, (address(book), 1e24)));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 1000, 1, address(P), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        (ok,) = _silent(calls);
        assertFalse(ok);
        // the wallet's money is out of reach without `allow`
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 1000, 1, address(pw), vm.getBlockTimestamp() + LIFE, postedOf(book))));
        (ok,) = _silent(calls);
        assertFalse(ok);
        assertEq(tok.balanceOf(address(pw)), 1e24);
    }
}
