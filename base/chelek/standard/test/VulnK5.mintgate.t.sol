// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// VULN k5: what `mint` cannot make the book fire. A priced issue naming
/// the book as payer (the book's escrow would pay it), with signers or
/// without, a proposal before its window without every seat, a minting
/// gated to another book; and a minting that stands with no receipt holds
/// the company no longer than its expiry.
contract VulnK5MintGate is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _postNoteIssue(bytes32 deal, Chelek.Issue[] memory issue, address noteAt) internal returns (uint256 pid) {
        vm.prank(A);
        pid = co.propose(0, oneCall(noteAt, noteData(deal, l1(S1), now_() + 50_000)), address(tok), 0, issue, 0);
    }

    function test_k5_mint_cannotFireAPricedIssuePaidByTheBook_whileTheBookHoldsEscrow() public {
        placeBid(X, 1000, 5); // the book holds 5,000 of X's
        bytes32 deal = keccak256("d");
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(Y, address(book), 2, 500);
        uint256 pid = _postNoteIssue(deal, issue, address(book));
        passAndFinalize(co, pid);
        vm.expectRevert(Chelek.PullFailed.selector);
        book.mint(pid, r1(k1, deal));
        // with no signers the book reads the issue itself: a priced one is no minting of a subscription
        (bytes32 bare,) = subscribeAs(Y, 250, 2, noSigners(), now_() + 60_000);
        Chelek.Issue[] memory priced = new Chelek.Issue[](1);
        priced[0] = Chelek.Issue(Y, address(book), 2, 500);
        vm.prank(A);
        uint256 pid2 = co.propose(
            0, oneCall(address(book), noteData(bare, noSigners(), now_() + 50_000)), address(tok), 0, priced, 0
        );
        affirmMajority(pid2);
        warpPast(co, pid2);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid2, new bytes[](0));
        assertFalse(co.issueConsented(pid, address(book)));
        assertEq(tok.balanceOf(address(book)), 5000 + 500);
        assertEq(co.seatsOf(Y), 0);
    }

    function test_k5_standingMintWithNoReceipt_holdsTheCompanyOnlyToItsExpiry() public {
        bytes32 deal = keccak256("never signed");
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(W, address(book), 3, 0);
        uint256 pid = _postNoteIssue(deal, issue, address(book));
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        // another issue waits: it is Held at finalize
        Chelek.Issue[] memory gift = new Chelek.Issue[](1);
        gift[0] = Chelek.Issue(Y, Y, 1, 0);
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, gift, 0);
        vm.prank(A);
        co.affirm(g);
        vm.prank(B);
        co.affirm(g);
        warpPast(co, g);
        if (now_() <= expiryOf(co, pid)) {
            vm.expectRevert(Chelek.Held.selector);
            co.finalize(g);
        }
        vm.warp(expiryOf(co, pid) + 1);
        assertEq(co.standing(), 0);
        if (now_() <= expiryOf(co, g)) {
            co.finalize(g);
            vm.prank(Y);
            co.executeProposal(g);
            assertEq(co.seatsOf(Y), 1);
        }
    }
}
