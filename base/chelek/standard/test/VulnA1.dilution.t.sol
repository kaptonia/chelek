// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Fires, in one call, a minting into a subscription with no signers and
/// then an issue the table passed beside it.
contract Bundler {
    function mintThenIssue(ChelekBook b, Chelek c, uint256 mintId, uint256 issueId) external {
        b.mint(mintId, new bytes[](0));
        c.executeProposal(issueId);
    }
}

/// VULN round a1: issues the table passes while an order with no signers
/// stands. Each is a proposal posted after the buyer read the table, so the
/// order is void the moment it is posted: `sell` passes it over, its money
/// is free before `until`, and a minting fires only while it is the last
/// proposal and no more are posted than the subscription names. A buyer
/// that writes a wider count chose to stand past later proposals; the plays
/// marked so show the dilution it accepted.
contract VulnA1Dilution is R0Base {
    function setUp() public {
        setUpR0(); // A 10, B 6, C 4: 20 seats
    }

    function _issueTo(address holder, address payer, uint256 seats) internal returns (uint256 id) {
        id = postRaw(co, noCalls(), 0, oneIssue(holder, payer, seats, 0));
    }

    /// A bid with no signers, then a gated issue (payer B, holder A) passed
    /// and finalized: B's sale into the bid fills nothing, and the buyer
    /// takes its money back at once, before and after the issue executes.
    function test_unsignedBid_gatedIssuePostedAfterIt_saleSkipsIt_buyerWithdrawsEarly() public {
        uint256 bidId = bidAs(X, 1e18, 5, now_() + 30 days);
        uint256 g = _issueTo(A, B, 1000); // posted after the bid; gated: only B fires it
        affirmAB(co, g);
        warpPast(co, g);
        co.finalize(g);
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        vm.prank(B);
        co.executeProposal(g);
        assertEq(co.seatCount(), 1020);
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        uint256 before = bal(X);
        vm.prank(X);
        book.withdraw(bidId);
        assertEq(bal(X) - before, 5e18);
        assertEq(co.seatsOf(X), 0);
    }

    /// The issue posted and left pending: the bid is void from its posting
    /// and returns to the buyer at once.
    function test_unsignedBid_pendingIssuePostedAfterIt_bidVoid_returnedAtOnce() public {
        uint256 bidId = bidAs(X, 1e18, 5, now_() + 30 days);
        uint256 g = _issueTo(A, B, 1000);
        uint256 before = bal(X);
        vm.prank(T);
        book.withdraw(bidId);
        assertEq(bal(X) - before, 5e18);
        affirmAB(co, g);
        warpPast(co, g);
        vm.prank(B);
        co.executeProposal(g);
        assertEq(co.seatsOf(X), 0);
    }

    /// The buyer wrote a count wide enough to stand past every proposal (its
    /// own stated choice): the gated issue posted after the bid, fired after
    /// the fill, dilutes it, as it accepted.
    function test_buyerWroteWidePosted_gatedIssueFiredAfterTheFill_dilutionStands() public {
        uint256 bidId = bidAsP(X, 1e18, 5, now_() + 30 days, type(uint256).max);
        uint256 g = _issueTo(A, B, 1000);
        affirmAB(co, g);
        warpPast(co, g);
        co.finalize(g);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        vm.prank(B);
        book.sell(address(tok), 5, 0, nobody(), one(bidId), OUT);
        vm.prank(B);
        co.executeProposal(g);
        assertEq(co.seatCount(), 1020);
        assertEq(co.seatsOf(X), 5);
    }

    /// An ungated issue posted after the bid: the bid is void without
    /// anyone firing it, and the buyer withdraws at once.
    function test_ungatedIssuePostedAfterTheBid_bidVoidUnfired_withdrawnEarly() public {
        uint256 bidId = bidAs(X, 1e18, 5, now_() + 30 days);
        _issueTo(A, A, 1000);
        uint256 before = bal(X);
        vm.prank(X);
        book.withdraw(bidId);
        assertEq(bal(X) - before, 5e18);
        assertEq(co.seatCount(), 20);
    }

    /// A subscription with no signers, its minting, and a gated issue posted
    /// after the minting: the minting is no longer the last proposal and is
    /// refused; the subscription returns at once.
    function test_unsignedSubscription_gatedIssuePostedAfterTheMinting_mintRefused_unlockedEarly() public {
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1e18, 5, noSigners(), now_() + 30 days);
        uint256 p = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        uint256 g = _issueTo(A, B, 1000);
        affirmAB(co, p);
        affirmAB(co, g);
        warpPast(co, g);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p, noSigs());
        uint256 before = bal(X);
        book.unlock(lockId);
        assertEq(bal(X) - before, 5e18);
        assertEq(co.seatsOf(X), 0);
    }

    /// The minting and an ungated issue passed beside it, fired in one call
    /// by anyone: the minting is not the last proposal, and the bundle
    /// reverts whole.
    function test_unsignedSubscription_ungatedIssueBundledAfterTheMinting_bundleReverts() public {
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1e18, 5, noSigners(), now_() + 30 days);
        uint256 p = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        uint256 g = _issueTo(A, A, 1000);
        affirmAB(co, p);
        affirmAB(co, g);
        warpPast(co, g);
        Bundler bd = new Bundler();
        vm.expectRevert(ChelekBook.BadNote.selector);
        bd.mintThenIssue(book, co, p, g);
        assertEq(co.seatsOf(X), 0);
        assertEq(co.seatCount(), 20);
        assertTrue(lockV(book, lockId).live);
    }

    /// The ungated issue posted ahead of the minting, which a subscriber that
    /// wrote a wide count chose to stand past: the minting is the last
    /// proposal, and the bundle mints and then dilutes, as it accepted.
    function test_buyerWroteWidePosted_ungatedIssueBundledAfterTheMinting_dilutionStands() public {
        (bytes32 deal,) = subscribeAsP(X, 1e18, 5, now_() + 30 days, type(uint256).max);
        uint256 g = _issueTo(A, A, 1000);
        uint256 p = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        affirmAB(co, p);
        affirmAB(co, g);
        warpPast(co, p);
        Bundler bd = new Bundler();
        bd.mintThenIssue(book, co, p, g);
        assertEq(co.seatsOf(X), 5);
        assertEq(co.seatCount(), 1025);
    }
}
