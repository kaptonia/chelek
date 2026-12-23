// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BookBase} from "./BookBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, audit round two, §10: a company's order with no signers names
/// `posted` when its act is posted and is read against the other table
/// when the act executes.
contract AdvA2Company is BookBase {
    Chelek internal P; // P1 15, P2 5
    address internal P1 = address(0xA1);
    address internal P2 = address(0xA2);
    ChelekWallet internal pw;

    function setUp() public {
        setUpBook();
        CharterValues memory c = allWeekCharter(keccak256("the investing company"));
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(P1, 15);
        c.holders[1] = Chelek.Holder(P2, 5);
        P = foundCompany(c);
        pw = ChelekWallet(P.wallet());
        tok.mint(address(pw), 1e24);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.bindWallet, (address(pw), P.ledger())));
        calls[1] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.fund, (address(co))));
        uint256 id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
    }

    function _act(uint256 price, uint256 seats, uint256 posted, bool subscription)
        internal
        returns (uint256 id)
    {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] =
            Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), price * seats)));
        uint256 until = vm.getBlockTimestamp() + 30 days;
        calls[1] = subscription
            ? Chelek.Call(
                address(book), 0, abi.encodeCall(ChelekBook.subscribe, (address(tok), price, seats, address(pw), until, posted))
            )
            : Chelek.Call(
                address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), price, seats, address(pw), until, posted))
            );
        id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id); // a majority, not every seat: the act waits out its window
    }

    /// The other table posts one proposal inside the buying company's
    /// window: the act is refused at its execution (`BadBid` inside the
    /// call), whole, so no allowance stays at the book, and it is refused
    /// again at every later try.
    function test_companyBid_proposalPostedThereInTheWindow_actRefusedForGood() public {
        uint256 id = _act(100, 2, postedOf(book), false);
        post(co, A, oneCall(address(0xBEEF), "")); // the other table acts once
        warpPast(P, id);
        vm.expectRevert();
        P.executeProposal(id);
        assertEq(tok.allowance(address(pw), address(book)), 0);
        assertEq(book.bidCount(), 0);
        vm.warp(vm.getBlockTimestamp() + 1800);
        vm.expectRevert();
        P.executeProposal(id);
    }

    /// The same act, the other table quiet: it lands and the allowance is spent.
    function test_companyBid_otherTableQuiet_actLands() public {
        uint256 id = _act(100, 2, postedOf(book), false);
        warpPast(P, id);
        P.executeProposal(id);
        assertEq(book.bidCount(), 1);
        assertEq(tok.allowance(address(pw), address(book)), 0);
    }

    /// A subscription by a company, at the count read and one: a proposal of
    /// the other table in the window is the one place its minting had, so
    /// the act still lands but no minting can follow; the company's money
    /// waits for the other table's next proposal or its own term.
    function test_companySubscription_proposalThereInTheWindow_landsUnmintable() public {
        uint256 id = _act(100, 2, postedOf(book) + 1, true);
        post(co, A, oneCall(address(0xBEEF), ""));
        warpPast(P, id);
        P.executeProposal(id);
        uint256 lockId = book.lockCount();
        (,,,, bytes32 deal,,,,) = book.lockOf(lockId);
        // the minting is now past the count
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(address(P), address(book), 2, 0);
        vm.prank(A);
        uint256 m = co.propose(
            0,
            oneCall(address(book), abi.encodeCall(ChelekBook.note, (deal, new address[](0), vm.getBlockTimestamp() + 30 days))),
            address(tok),
            0,
            issue,
            keccak256("m")
        );
        affirmMajority(m);
        warpPast(co, m);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m, new bytes[](0));
        uint256 w0 = tok.balanceOf(address(pw));
        book.unlock(lockId);
        assertEq(tok.balanceOf(address(pw)), w0 + 200);
    }

    /// A stolen manager key at the buying company and an allowance an
    /// earlier act left at the book (allowed 1000, spent 200): the manager's
    /// act carrying `bid` alone passes on silence, and a holder of the other
    /// company sells one seat into it at the manager's price. The document
    /// names this (§10: the client drafts the calls together); the book does
    /// not test the shape.
    function test_stolenManager_leftoverAllowance_silentBidAtAnyPrice() public {
        address mgr = address(0x3A3A);
        string[] memory tags = new string[](0);
        uint256 ap = post(P, P1, oneCall(address(P), abi.encodeCall(Chelek.appoint, (mgr, tags))));
        vm.prank(P1);
        P.affirm(ap);
        vm.prank(P2);
        P.affirm(ap);
        P.executeProposal(ap);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(pw), 0, abi.encodeCall(ChelekWallet.allow, (address(tok), address(book), 1000)));
        calls[1] = Chelek.Call(
            address(book), 0, abi.encodeCall(ChelekBook.bid, (address(tok), 100, 2, address(pw), vm.getBlockTimestamp() + 30 days, postedOf(book)))
        );
        uint256 id = post(P, P1, calls);
        vm.prank(P1);
        P.affirm(id);
        vm.prank(P2);
        P.affirm(id);
        P.executeProposal(id);
        assertEq(tok.allowance(address(pw), address(book)), 800);
        // the thief's act: a bid alone, no structural selector
        uint256 silent = post(
            P,
            mgr,
            oneCall(
                address(book),
                abi.encodeCall(ChelekBook.bid, (address(tok), 800, 1, address(pw), vm.getBlockTimestamp() + 30 days, postedOf(book)))
            )
        );
        warpPast(P, silent);
        P.executeProposal(silent);
        uint256 bidId = book.bidCount();
        vm.prank(C);
        co.approveSeats(address(book), 1);
        vm.prank(C);
        book.sell(address(tok), 1, 0, nobody(), one(bidId), C);
        assertEq(tok.balanceOf(C), 800, "the leftover allowance paid 800 for one seat");
    }
}
