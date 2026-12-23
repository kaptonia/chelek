// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {HookTok} from "./FuzzTokens.sol";

/// VULN round a1: exploits tried against the new book that fail. Each test
/// is the attack written out; its passing is the attack's failure.
contract VulnA1Probes is R0Base {
    function setUp() public {
        setUpR0(); // A 10, B 6, C 4: 20 seats
    }

    // ---- minting: one subscription, several proposals ----

    /// Two proposals of the exact unsigned shape naming one subscription:
    /// the first is not the last posted, the second is past the count the
    /// subscriber named; neither fires, and the money is free at once.
    function test_unsignedSubscription_twoMintingsOneDeal_neitherFires_moneyFree() public {
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1e18, 5, noSigners(), now_() + 30 days);
        uint256 p1 = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        uint256 p2 = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        affirmAB(co, p1);
        affirmAB(co, p2);
        warpPast(co, p2);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p1, noSigs());
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p2, noSigs());
        uint256 x0 = bal(X);
        book.unlock(lockId);
        assertEq(bal(X) - x0, 5e18);
        assertEq(co.seatsOf(X), 0);
    }

    /// The subscriber leaves room for two: the second minting, the last
    /// posted, fires and pays; the first, no longer the last, is refused.
    function test_unsignedSubscription_twoMintingsOneDeal_wideCount_onlyTheLastFires() public {
        (bytes32 deal,) = subscribeAsP(X, 1e18, 5, now_() + 30 days, co.proposalCount() + 2);
        uint256 p1 = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        uint256 p2 = postMint(X, 5, deal, noSigners(), now_() + 20 days);
        affirmAB(co, p1);
        affirmAB(co, p2);
        warpPast(co, p2);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p1, noSigs());
        book.mint(p2, noSigs());
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p1, noSigs());
        assertEq(co.seatsOf(X), 5);
    }

    /// A signed subscription: once paid, a second proposal with the same note
    /// fires without paying again; the same proposal twice is refused by the
    /// company and nothing moves.
    function test_signedSubscription_sameProposalTwice_refused_noSecondPayment() public {
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1e18, 5, l1(S1), now_() + 30 days);
        uint256 p = postMint(X, 5, deal, l1(S1), now_() + 20 days);
        passAndFinalize(co, p);
        address w = co.wallet();
        uint256 before = bal(w);
        book.mint(p, r1(k1, deal));
        assertEq(bal(w) - before, 5e18);
        vm.expectRevert(Chelek.NotPending.selector);
        book.mint(p, r1(k1, deal));
        assertEq(bal(w) - before, 5e18);
        assertTrue(lockV(book, lockId).paid);
    }

    /// A note sent with value: the company's call to `note` fails and the
    /// minting reverts whole, the lock untouched, in both forms.
    function test_noteWithValue_mintRevertsWhole_bothForms() public {
        vm.deal(address(co), 1 ether);
        (bytes32 d1, uint256 l1id) = subscribeAs(X, 1e18, 5, l1(S1), now_() + 30 days);
        // Y leaves room for both proposals, so the count is no reason for a refusal
        (bytes32 d2, uint256 l2id) = subscribeAsP(Y, 1e18, 5, now_() + 30 days, co.proposalCount() + 2);
        Chelek.Call[] memory c1 = new Chelek.Call[](1);
        c1[0] = Chelek.Call(address(book), 1, noteData(d1, l1(S1), now_() + 20 days));
        Chelek.Call[] memory c2 = new Chelek.Call[](1);
        c2[0] = Chelek.Call(address(book), 1, noteData(d2, noSigners(), now_() + 20 days));
        uint256 p1 = postRaw(co, c1, 0, oneIssue(X, address(book), 5, 0));
        uint256 p2 = postRaw(co, c2, 0, oneIssue(Y, address(book), 5, 0));
        affirmAB(co, p1);
        affirmAB(co, p2);
        warpPast(co, p2);
        vm.expectRevert();
        book.mint(p1, r1(k1, d1));
        vm.expectRevert();
        book.mint(p2, noSigs());
        assertTrue(lockV(book, l1id).live);
        assertTrue(lockV(book, l2id).live);
        assertEq(co.seatCount(), 20);
    }

    // ---- receipts: each buyer for itself ----

    /// One bid, two sellers: each sale its own deal. The receipt of one deal
    /// releases its own hold and pays its own lock, and nothing of the other.
    /// A holder's own `freeze` on a sale's deal releases on that receipt but
    /// pays no lock; the hold `sellAcross` made pays its lock once.
    function test_receipts_eachDealItsOwn_aForeignHoldOnTheDealPaysNothing() public {
        uint256 bidId = bidAcrossAs(X, 1e18, 4, l1(S1), now_() + 30 days);
        (bytes32 dA, uint256 fA, uint256 lA) = sellAcrossAs(A, bidId, 2, now_() + 10 days);
        (bytes32 dB, uint256 fB, uint256 lB) = sellAcrossAs(B, bidId, 2, now_() + 10 days);
        vm.prank(C);
        uint256 fC = book.freeze(dA, X, 1, l1(S1), now_() + 10 days);

        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fB, r1(k1, dA));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lA, r1(k1, dA));

        uint256 out0 = bal(OUT);
        book.release(fC, r1(k1, dA)); // C's own seat goes to X, no money
        assertEq(bal(OUT), out0);
        assertTrue(lockV(book, lA).live);
        book.release(fA, r1(k1, dA));
        assertEq(bal(OUT) - out0, 2e18);
        assertTrue(lockV(book, lB).live);
        assertEq(co.seatsOf(X), 3);

        // B's sale lapses: seats back to B, price back into the bid
        vm.warp(now_() + 10 days + 1);
        book.thaw(fB);
        book.unlock(lB);
        assertEq(bidV(book, bidId).seats, 2);
        // the old receipt of A's deal moves nothing of a new sale into the bid
        (bytes32 dB2, uint256 fB2,) = sellAcrossAs(B, bidId, 2, now_() + 1 days);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fB2, r1(k1, dA));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fB2, r1(k1, dB));
        book.release(fB2, r1(k1, dB2));
        assertEq(co.seatsOf(X), 5);
        assertEq(bal(address(book)), 0);
    }

    /// Two buyers sharing a signer: one buyer's receipt names its own deal and
    /// moves nothing of the other's subscription or sale.
    function test_sharedSigner_oneBuyersReceiptMovesNothingOfAnothers() public {
        (bytes32 dX, uint256 lX) = subscribeAs(X, 1e18, 1, l1(S1), now_() + 30 days);
        (, uint256 lY) = subscribeAs(Y, 1e18, 1, l1(S1), now_() + 30 days);
        uint256 bidY = bidAcrossAs(Y, 1e18, 1, l1(S1), now_() + 30 days);
        (, uint256 fY,) = sellAcrossAs(A, bidY, 1, now_() + 10 days);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lY, r1(k1, dX));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fY, r1(k1, dX));
        book.collect(lX, r1(k1, dX));
        assertTrue(lockV(book, lY).live);
    }

    // ---- a callback token ----

    /// A token that calls back into the book after every transfer: in
    /// `release`, `sell`, `withdraw`, `unlock` and `collect` no callback lands.
    function test_hookToken_noCallbackLandsInTheBook() public {
        HookTok h = new HookTok();
        h.mint(X, 1e30);
        vm.prank(X);
        h.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(h), 1e18, 3, X, l1(S1), now_() + 30 days);
        vm.prank(A);
        (bytes32 d, uint256 f, uint256 lockId) = book.sellAcross(bidId, 1, OUT, now_() + 10 days);
        h.setHook(address(book), abi.encodeCall(ChelekBook.unlock, (lockId)));
        book.release(f, r1(k1, d));
        assertEq(h.balanceOf(OUT), 1e18);
        h.setHook(address(book), abi.encodeCall(ChelekBook.withdraw, (bidId)));
        uint256 read = co.proposalCount();
        vm.prank(X);
        uint256 b2 = book.bid(address(h), 1e18, 1, X, now_() + 30 days, read);
        vm.prank(B);
        book.sell(address(h), 1, 0, nobody(), one(b2), OUT);
        vm.warp(now_() + 31 days);
        h.setHook(address(book), abi.encodeCall(ChelekBook.withdraw, (bidId)));
        book.withdraw(bidId);
        assertFalse(h.landed());
        assertGt(h.tries(), 0);
        assertEq(h.balanceOf(address(book)), 0);
    }

    // ---- a closed company ----

    /// After the company names a successor every order and hold still has an
    /// exit: the succession is a proposal, so the plain bid is void and
    /// returns at once; the sale with signers settles; holds thaw; the plain
    /// subscription, whose one proposal more the succession took, waits its
    /// term with no minting possible; and the book ends empty.
    function test_closedCompany_everyOrderHasAnExit() public {
        uint256 until = now_() + 30 days;
        uint256 ub = bidAs(X, 1e18, 2, until);
        uint256 sb = bidAcrossAs(Y, 1e18, 2, l1(S1), until);
        (, uint256 uSub) = subscribeAs(Z, 1e18, 1, noSigners(), until);
        (, uint256 sSub) = subscribeAs(W, 1e18, 1, l1(S2), until);
        vm.prank(C);
        uint256 hold = book.freeze(keccak256("any"), X, 1, l1(S3), now_() + 1 days);
        actAt(co, address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF))));
        assertEq(co.successor(), address(0xBEEF));

        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(ub), OUT);
        uint256 x0 = bal(X);
        book.withdraw(ub);
        assertEq(bal(X) - x0, 2e18, "the void plain bid returns at once");
        (bytes32 d, uint256 f,) = sellAcrossAs(A, sb, 1, now_() + 2 days);
        book.release(f, r1(k1, d));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(uSub); // the count stands at what Z named, and no proposal can follow
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, noCalls(), address(tok), 0, oneIssue(Z, address(book), 1, 0), bytes32(0));

        vm.warp(until + 1);
        book.thaw(hold);
        book.unlock(uSub);
        book.unlock(sSub);
        book.withdraw(sb);
        assertEq(bal(address(book)), 0);
        assertEq(co.seatsOf(X), 0);
        assertEq(co.seatsOf(Y), 1);
    }

    // ---- the proposal count, by an outside bidder ----

    /// An outside bidder cannot void its own bid: it posts no proposal and
    /// fires no gated issue, and its bid stays locked. A proposal a holder
    /// posts voids the bid, and the bidder withdraws at once.
    function test_outsideBidder_cannotPost_aHoldersProposalVoidsTheBid() public {
        uint256 bidId = bidAs(X, 1e18, 1, now_() + 30 days);
        vm.prank(X);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, noCalls(), address(tok), 0, oneIssue(X, X, 1, 0), bytes32(0));
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        uint256 g = postRaw(co, noCalls(), 0, oneIssue(X, B, 1, 0)); // gated to B
        affirmAB(co, g);
        warpPast(co, g);
        vm.prank(X);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(g);
        uint256 x0 = bal(X);
        vm.prank(X);
        book.withdraw(bidId);
        assertEq(bal(X) - x0, 1e18);
    }
}
