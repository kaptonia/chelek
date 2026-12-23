// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {TokCore} from "./FuzzTokens.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// Moves the amount and then answers false while `lie` is on.
contract LiarTok is TokCore {
    bool public lie;

    function setLie(bool on) external {
        lie = on;
    }

    function approve(address s, uint256 v) external returns (bool) {
        _approveCore(s, v);
        return true;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        _move(msg.sender, to, v);
        return !lie;
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        _moveFrom(f, t, v);
        return !lie;
    }
}

/// FUZZ seat, round a1 (moved to the interface of round a2): the gaps the mutants of ChelekBook found in the
/// suite, one test for each, each failing on its mutant and passing on the
/// book as written.
contract FA1Gaps is R0Base {
    LiarTok internal liar;

    function setUp() public {
        setUpR0();
        liar = new LiarTok();
        liar.mint(X, 1e24);
        vm.prank(X);
        liar.approve(address(book), type(uint256).max);
    }

    /// A token that moves the money and answers false has not paid: the
    /// book takes its word (mutant 11).
    function test_gap_pull_aFalseAnswerIsAFailure_evenWhereTheMoneyMoved() public {
        liar.setLie(true);
        uint256 posted = co.proposalCount();
        vm.prank(X);
        vm.expectRevert(ChelekBook.PullFailed.selector);
        book.bid(address(liar), 5, 2, X, now_() + 100, posted);
    }

    /// The same of a payment out (mutant 15).
    function test_gap_send_aFalseAnswerIsAFailure_evenWhereTheMoneyMoved() public {
        uint256 posted = co.proposalCount();
        vm.prank(X);
        uint256 id = book.bid(address(liar), 5, 2, X, now_() + 100, posted);
        vm.warp(now_() + 101);
        liar.setLie(true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.withdraw(id);
    }
    /// A subscription paid at its last second: the minting that names it
    /// still pays it there, as `collect` would (mutant 210).
    function test_gap_mint_paysTheSubscription_atItsLastSecond() public {
        uint256 u = now_() + 100;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 7, 1, l1(S1), u);
        uint256 pid = postMint(X, 1, deal, l1(S1), u);
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        vm.prank(C);
        co.affirm(pid);
        vm.warp(u);
        uint256 w0 = bal(co.wallet());
        vm.prank(T);
        book.mint(pid, r1(k1, deal));
        assertEq(bal(co.wallet()) - w0, 7);
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.seatsOf(X), 1);
    }

    /// A company subscribes from its own wallet: the subscriber is the
    /// company, the payer its wallet, and the minting the book admits
    /// issues the seats to the subscriber (mutants 165 and 218).
    function test_gap_aCompanySubscribesFromItsWallet_theSeatsGoToTheCompany() public {
        CharterValues memory c = allWeekCharter(keccak256("fa1 subscribing company"));
        address p1 = address(0xA1);
        address p2 = address(0xA2);
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(p1, 15);
        c.holders[1] = Chelek.Holder(p2, 5);
        Chelek P = foundCompany(c);
        ChelekWallet pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        _passAt(P, p1, p2, calls);
        uint256 u = now_() + 1000;
        uint256 posted = co.proposalCount() + 1;
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 900)));
        calls[1] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.subscribe, (address(tok), 300, 3, address(pw), u, posted))
        );
        _passAt(P, p1, p2, calls);
        uint256 lockId = book.lockCount();
        TermsV memory t = termsV(book, lockId);
        assertEq(t.buyer, address(P), "the subscriber");
        assertEq(lockV(book, lockId).payer, address(pw), "the payer");
        bytes32 deal = lockV(book, lockId).deal;
        uint256 pid = postMint(address(P), 3, deal, noSigners(), u);
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        vm.prank(C);
        co.affirm(pid);
        uint256 w0 = bal(co.wallet());
        vm.prank(T);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(address(P)), 3);
        assertEq(bal(co.wallet()) - w0, 900);
    }

    function _passAt(Chelek P, address p1, address p2, Chelek.Call[] memory calls) internal {
        uint256 id = post(P, p1, calls);
        vm.prank(p1);
        P.affirm(id);
        vm.prank(p2);
        P.affirm(id);
        P.executeProposal(id);
    }
}
