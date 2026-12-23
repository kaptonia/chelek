// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, first round on the redesigned book: issues ordered around an order
/// with no signers. The buyer writes the proposal count it read (`posted`),
/// and the order stands on that table and every proposal on it. A passed
/// issue the buyer read stands on the table it priced, whenever it is
/// executed; a proposal posted after the buyer read leaves the order
/// unplaceable (`BadBid`) or, posted after it lands, void and its money free.
contract SecA1CountTest is R0Base {
    uint256 internal dilute; // a passed gift of 20 seats to A, executable by anyone

    function setUp() public {
        setUpR0();
        vm.prank(A);
        dilute = co.propose(0, noCalls(), address(tok), 0, oneIssue(A, A, 20, 0), keccak256("gift"));
        affirmAB(co, dilute);
        warpPast(co, dilute); // past its deadline, inside its expiry, not executed
        assertEq(co.seatCount(), 20);
        assertEq(co.proposalCount(), dilute + 1);
    }

    // ---- a bid with no signers ----

    /// The buyer read the passed gift before it bid (its id is below the
    /// count the bid names): executed after the bid lands, the gift leaves
    /// the bid standing; it is sold into and its money stays to `until`.
    function test_bid_buyerReadThePassedIssue_executedAfterTheBid_bidStands() public {
        uint256 until = now_() + 10 days;
        uint256 id = bidAs(X, 100, 2, until);
        assertGt(bidV(book, id).posted, dilute, "the gift is among the proposals the buyer read");
        vm.prank(T);
        co.executeProposal(dilute);
        assertEq(co.seatCount(), 40);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        (uint256 sold,) = sellAs(A, 2, one(id));
        assertEq(sold, 2);
        assertEq(co.seatsOf(X), 2);
    }

    /// The same gift executed ahead of the bid: the bid names the same
    /// count either way and stands on the table the buyer read.
    function test_bid_buyerReadThePassedIssue_executedAhead_bidStands() public {
        uint256 until = now_() + 10 days;
        uint256 read = co.proposalCount();
        vm.prank(T); // any third party, or the block's builder
        co.executeProposal(dilute);
        uint256 id = bidAsP(X, 100, 2, until, read);
        assertEq(bidV(book, id).posted, read);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        (uint256 sold, uint256 proceeds) = sellAs(A, 2, one(id));
        assertEq(sold, 2);
        assertEq(proceeds, 200);
    }

    /// No passed issue need stand beforehand: a table whose holders act
    /// together posts, affirms unanimously and executes a gift in the
    /// transactions ordered ahead of the bid. The bid names the count its
    /// buyer read before the gift was posted, and does not land.
    function test_bid_unanimousGiftPostedAheadInTheSameBlock_bidRefusedBadBid() public {
        uint256 until = now_() + 10 days;
        uint256 read = co.proposalCount(); // what X's client read
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(A, A, 1980, 0), keccak256("gift"));
        vm.prank(A);
        co.affirm(g);
        vm.prank(B);
        co.affirm(g);
        vm.prank(C);
        co.affirm(g);
        co.executeProposal(g);
        assertEq(co.seatCount(), 2000);
        uint256 x0 = bal(X);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 100, 2, X, until, read);
        assertEq(bal(X), x0);
        assertEq(book.bidCount(), 0);
    }

    /// A proposal posted after the buyer read, not even passed: the bid
    /// does not land.
    function test_bid_proposalPostedAfterTheBuyerRead_bidRefusedBadBid() public {
        uint256 read = co.proposalCount();
        vm.prank(A);
        co.propose(0, noCalls(), address(tok), 0, oneIssue(A, A, 1, 0), keccak256("gift"));
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), 100, 2, X, now_() + 10 days, read);
    }

    /// A gift posted after the bid lands: the bid is void at once, passed
    /// over by `sell`, and its money free before `until`.
    function test_bid_issuePostedAfterTheBidLands_bidVoid_moneyFree() public {
        uint256 until = now_() + 10 days;
        uint256 id = bidAs(X, 100, 2, until);
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(A, A, 1980, 0), keccak256("gift"));
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(id), OUT);
        affirmAB(co, g);
        vm.prank(C);
        co.affirm(g);
        co.executeProposal(g);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 2, 0, nobody(), one(id), OUT);
        uint256 before = bal(X);
        book.withdraw(id);
        assertEq(bal(X), before + 200);
        assertEq(co.seatsOf(X), 0);
    }

    // ---- a subscription with no signers ----

    /// The buyer read the passed gift: executed after the subscription
    /// lands, it leaves the subscription standing, and its minting, the
    /// next proposal, mints and pays.
    function test_subscription_buyerReadThePassedIssue_executedAfter_minted() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 100, 5, noSigners(), until);
        vm.prank(T);
        co.executeProposal(dilute);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 5, deal, noSigners(), until);
        passAndFinalize(co, pid);
        address w = co.wallet();
        uint256 before = bal(w);
        vm.prank(T);
        book.mint(pid, noSigs());
        assertEq(bal(w), before + 500);
        assertEq(co.seatsOf(X), 5);
    }

    /// The same gift executed ahead of the subscription: the subscription
    /// names the count read and one, and is minted by the next proposal.
    function test_subscription_buyerReadThePassedIssue_executedAhead_minted() public {
        uint256 until = now_() + 10 days;
        uint256 read = co.proposalCount();
        vm.prank(T);
        co.executeProposal(dilute);
        (bytes32 deal, uint256 lockId) = subscribeAsP(X, 100, 5, until, read + 1);
        assertEq(termsV(book, lockId).posted, read + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 5, deal, noSigners(), until);
        passAndFinalize(co, pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 5);
        assertEq(co.seatsOf(A), 30);
    }

    /// A unanimous gift posted ahead of the subscription in the same block
    /// takes the one proposal more the subscription names, the place of its
    /// minting: the subscription lands, no minting fires it, and the
    /// minting's own posting frees its money.
    function test_subscription_unanimousGiftPostedAheadInTheSameBlock_neverMinted_freedByTheNextProposal() public {
        uint256 until = now_() + 10 days;
        uint256 read = co.proposalCount();
        growBy(co, A); // every seat affirms a gift, executed at once
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = book.subscribe(address(tok), 100, 5, X, until, read + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 5, deal, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 before = bal(X);
        book.unlock(lockId);
        assertEq(bal(X), before + 500);
        assertEq(co.seatsOf(X), 0);
    }

    /// Two proposals posted ahead of the subscription: it does not land.
    function test_subscription_twoProposalsPostedAhead_refusedBadBid() public {
        uint256 read = co.proposalCount();
        growBy(co, A);
        growBy(co, A);
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), 100, 5, X, now_() + 10 days, read + 1);
    }

    /// A gift posted after the subscription lands takes the place of its
    /// minting: the minting posted next is refused, and anyone returns the
    /// money at once.
    function test_subscription_issuePostedAfterItLands_mintRefused_unlockedEarly() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 100, 5, noSigners(), until);
        growBy(co, A);
        uint256 pid = postMint(X, 5, deal, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 before = bal(X);
        book.unlock(lockId);
        assertEq(bal(X), before + 500);
        assertEq(co.seatsOf(X), 0);
    }
}
