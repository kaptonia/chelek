// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// Every kind of proposal posted after an order with no signers, executed
/// ahead of the fill or after it: an issue, a spend of the wallet, a
/// succession, a record of another chain, and a manager's proposal. In each
/// order of events the order made by the client's rule does not settle, and
/// its money is free before `until`.
contract R1Later is R0Base {
    uint256 internal constant P = 1e18;
    address internal M = address(0x3A3A); // a manager, holding no seat

    uint8 internal constant ISSUE = 0;
    uint8 internal constant SPEND = 1;
    uint8 internal constant CLOSE = 2;
    uint8 internal constant RECORD = 3;
    uint8 internal constant MANAGER = 4;

    function setUp() public {
        setUpR0();
        string[] memory tags = new string[](0);
        actAt(co, address(co), abi.encodeCall(Chelek.appoint, (M, tags)));
        tok.mint(co.wallet(), 100);
    }

    function _post(uint8 kind) internal returns (uint256 pid) {
        if (kind == ISSUE) {
            pid = postRaw(co, noCalls(), 0, oneIssue(A, A, 5, 0));
        } else if (kind == SPEND) {
            pid = post(
                co, A, oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), A, 1))
            );
        } else if (kind == CLOSE) {
            pid = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))));
        } else if (kind == RECORD) {
            pid = post(co, A, oneCall(COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(0xC0B1)))));
        } else {
            pid = post(
                co, M, oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), M, 1))
            );
        }
    }

    function _execute(uint256 pid) internal {
        affirmAB(co, pid);
        warpPast(co, pid);
        co.executeProposal(pid);
    }

    /// What `sell` answers once `kind` is executed: a recorded copy stops it
    /// before any candidate is read.
    function _sellErr(uint8 kind) internal pure returns (bytes4) {
        return kind == RECORD ? ChelekBook.NotAlone.selector : ChelekBook.NothingSold.selector;
    }

    // ------------------------------------------------------------------
    // a bid with no signers
    // ------------------------------------------------------------------

    function _bidExecutedAhead(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        uint256 id = bidAs(X, P, 2, until);
        uint256 pid = _post(kind);
        _execute(pid);
        vm.prank(C);
        vm.expectRevert(_sellErr(kind));
        book.sell(address(tok), 2, 0, nobody(), one(id), OUT);
        uint256 x0 = bal(X);
        book.withdraw(id);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(co.seatsOf(X), 0);
        assertLt(now_(), until);
    }

    function _bidExecutedAfter(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        uint256 id = bidAs(X, P, 2, until);
        uint256 pid = _post(kind);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(id), OUT);
        _execute(pid);
        uint256 x0 = bal(X);
        book.withdraw(id);
        assertEq(bal(X), x0 + 2 * P);
        assertEq(co.seatsOf(X), 0);
    }

    function test_bid_issue_executedAhead() public {
        _bidExecutedAhead(ISSUE);
    }

    function test_bid_issue_executedAfter() public {
        _bidExecutedAfter(ISSUE);
    }

    function test_bid_spend_executedAhead() public {
        _bidExecutedAhead(SPEND);
    }

    function test_bid_spend_executedAfter() public {
        _bidExecutedAfter(SPEND);
    }

    function test_bid_succession_executedAhead() public {
        _bidExecutedAhead(CLOSE);
    }

    function test_bid_succession_executedAfter() public {
        _bidExecutedAfter(CLOSE);
    }

    function test_bid_record_executedAhead() public {
        _bidExecutedAhead(RECORD);
    }

    function test_bid_record_executedAfter() public {
        _bidExecutedAfter(RECORD);
    }

    function test_bid_managersProposal_executedAhead() public {
        _bidExecutedAhead(MANAGER);
    }

    function test_bid_managersProposal_executedAfter() public {
        _bidExecutedAfter(MANAGER);
    }

    // ------------------------------------------------------------------
    // a subscription with no signers
    // ------------------------------------------------------------------

    /// `kind` posted after the subscription and executed before the minting
    /// is posted: the minting comes past the subscription's count. A closed
    /// company posts nothing more: the succession took the one proposal the
    /// subscription left room for, no minting can follow, and the money
    /// waits its term.
    function _subExecutedAhead(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, noSigners(), until);
        uint256 pid = _post(kind);
        _execute(pid);
        if (kind != CLOSE) {
            uint256 m = postMint(X, 3, deal, noSigners(), until);
            affirmAB(co, m);
            warpPast(co, m);
            vm.expectRevert(kind == RECORD ? ChelekBook.NotAlone.selector : ChelekBook.BadNote.selector);
            book.mint(m, noSigs());
        } else {
            vm.prank(A);
            vm.expectRevert(Chelek.Closed.selector);
            co.propose(0, noCalls(), address(tok), 0, oneIssue(X, address(book), 3, 0), bytes32(0));
            vm.expectRevert(ChelekBook.TooEarly.selector);
            book.unlock(lockId);
            vm.warp(until + 1);
        }
        uint256 x0 = bal(X);
        book.unlock(lockId);
        assertEq(bal(X), x0 + 3 * P);
        assertEq(co.seatsOf(X), 0);
    }

    /// The minting posted, then `kind`: the minting is not the last; the
    /// attempt before `kind` executes and the one after are refused.
    function _subPostedAfterTheMinting(uint8 kind) internal {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, noSigners(), until);
        uint256 m = postMint(X, 3, deal, noSigners(), until);
        uint256 pid = _post(kind);
        affirmAB(co, m);
        warpPast(co, m);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m, noSigs());
        _execute(pid);
        vm.expectRevert(kind == RECORD ? ChelekBook.NotAlone.selector : ChelekBook.BadNote.selector);
        book.mint(m, noSigs());
        uint256 x0 = bal(X);
        book.unlock(lockId);
        assertEq(bal(X), x0 + 3 * P);
        assertEq(co.seatsOf(X), 0);
        assertLt(bal(co.wallet()), 3 * P, "the price never reached the wallet");
    }

    function test_subscription_issue_executedAhead() public {
        _subExecutedAhead(ISSUE);
    }

    function test_subscription_issue_postedAfterTheMinting() public {
        _subPostedAfterTheMinting(ISSUE);
    }

    function test_subscription_spend_executedAhead() public {
        _subExecutedAhead(SPEND);
    }

    function test_subscription_spend_postedAfterTheMinting() public {
        _subPostedAfterTheMinting(SPEND);
    }

    function test_subscription_succession_executedAhead() public {
        _subExecutedAhead(CLOSE);
    }

    function test_subscription_succession_postedAfterTheMinting() public {
        _subPostedAfterTheMinting(CLOSE);
    }

    function test_subscription_record_executedAhead() public {
        _subExecutedAhead(RECORD);
    }

    function test_subscription_record_postedAfterTheMinting() public {
        _subPostedAfterTheMinting(RECORD);
    }

    function test_subscription_managersProposal_executedAhead() public {
        _subExecutedAhead(MANAGER);
    }

    function test_subscription_managersProposal_postedAfterTheMinting() public {
        _subPostedAfterTheMinting(MANAGER);
    }

    // ------------------------------------------------------------------
    // a proposal that is never executed does the same
    // ------------------------------------------------------------------

    function test_proposalPostedAndObjected_ordersStillVoid() public {
        uint256 until = now_() + 10 days;
        uint256 id = bidAs(X, P, 1, until);
        (, uint256 lockId) = subscribeAs(Y, P, 1, noSigners(), until);
        uint256 pid = _post(ISSUE);
        uint256 pid2 = _post(SPEND);
        vm.prank(C);
        co.object(pid);
        vm.prank(C);
        co.object(pid2);
        book.withdraw(id);
        book.unlock(lockId);
        assertEq(bal(address(book)), 0);
    }
}
