// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// ADV, audit round four: the judge's rulings read as what must never
/// happen, each tried against the book. One test per thing that must not
/// happen; the name says the ruling (p1 to p7, p9) and the thing.
contract AdvA4Principles is R0Base {
    uint256 internal constant P = 1e18;
    address internal X2 = address(0x2002);

    function setUp() public {
        setUpR0();
        give(tok, C, 1e30);
    }

    function _exp(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _live(ChelekBook b, uint256 lockId) internal view returns (bool) {
        return lockV(b, lockId).live;
    }

    // ------------------------------------------------------------------
    // ruling 1: no auction; new seats by subscription, existing by bids
    // ------------------------------------------------------------------

    /// Every entry of the auction book answers nothing: the book has no
    /// fallback, so each selector of the removed family reverts.
    function test_p1_removedAuctionEntriesAnswerNothing() public {
        bytes[12] memory calls = [
            abi.encodeWithSignature("requestCancel(uint256)", 1),
            abi.encodeWithSignature("bidIssue(uint256,uint256,uint256,address)", 1, 1, 1, X),
            abi.encodeWithSignature("close(uint256)", 1),
            abi.encodeWithSignature("endorse(uint256,uint256)", 1, 1),
            abi.encodeWithSignature("settle(uint256)", 1),
            abi.encodeWithSignature("void(uint256)", 1),
            abi.encodeWithSignature("refund(uint256,address)", 1, X),
            abi.encodeWithSignature("auctionCount()"),
            abi.encodeWithSignature("refundableOf(uint256,address)", 1, X),
            abi.encodeWithSignature("acrossOf(uint256)", 1),
            abi.encodeWithSignature("issueBidOf(uint256,address)", 1, X),
            abi.encodeWithSignature("auctionOf(uint256)", 1)
        ];
        for (uint256 i = 0; i < calls.length; i++) {
            (bool ok,) = address(book).call(calls[i]);
            assertFalse(ok, "a removed entry answered");
        }
    }

    /// A hold made by `freeze` under the deal of a sale moves its own
    /// seats on the receipt and pays nothing: the sale's lock is paid by
    /// the release of the hold `sellAcross` made with it, and by no other.
    function test_p1_aFreezeUnderASalesDeal_paysNoLock() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), until);
        (bytes32 d, uint256 fB, uint256 L) = sellAcrossAs(B, id, 2, until - WINDOW);
        vm.prank(C);
        uint256 fC = book.freeze(d, X, 1, l1(S1), until - WINDOW);
        uint256 out0 = bal(OUT);
        book.release(fC, r1(k1, d));
        assertEq(co.seatsOf(X), 1, "C's seat moved");
        assertTrue(_live(book, L), "the sale's lock still stands");
        assertEq(bal(OUT), out0, "nothing paid");
        book.release(fB, r1(k1, d));
        assertEq(bal(OUT) - out0, 2 * P, "paid by its own hold");
        assertEq(co.seatsOf(X), 3);
    }

    /// A hold under the deal of a subscription pays nothing either.
    function test_p1_aFreezeUnderASubscriptionsDeal_paysNothing() public {
        uint256 until = now_() + 10 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(Y, P, 2, l1(S1), until);
        vm.prank(C);
        uint256 fC = book.freeze(d, Y, 1, l1(S1), until);
        address wallet = co.wallet();
        uint256 w0 = tok.balanceOf(wallet);
        book.release(fC, r1(k1, d));
        assertTrue(_live(book, L));
        assertEq(tok.balanceOf(wallet), w0);
    }

    /// An issue the book is to pay fires through the book alone, and the
    /// book fires a proposal only on its note: without one, nothing mints.
    function test_p1_anIssuePaidByTheBook_withoutANote_mintsNothing() public {
        uint256 pid = postRaw(co, noCalls(), 0, oneIssue(X, address(book), 2, 0));
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        vm.prank(T);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // ruling 2: each answers for itself
    // ------------------------------------------------------------------

    /// A buyer who holds nothing and manages nothing posts nothing, objects
    /// to nothing upstream, and so cannot void another buyer's bid.
    function test_p2_anOutsiderBuyer_cannotVoidAnothersBid() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 id = bidAs(Y, P, 1, until);
        vm.prank(X);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(book), noteData(bytes32(0), noSigners(), 0)), address(0), 0, noIssue(), 0);
        vm.prank(X);
        vm.expectRevert(Chelek.NotHolder.selector);
        co2.objectUpstream(address(co), 0, new address[](0));
        (uint256 sold,) = sellAs(B, 1, one(id));
        assertEq(sold, 1);
    }

    /// A buyer that holds seats voids its own bid with no signers by
    /// posting, as written; the same post leaves every order with signers
    /// as it stood: another's bid with signers is still taken, and another's
    /// subscription with signers still waits for its `until`.
    function test_p2_aHolderBuyerVoidsItsOwnUnsignedBid_signedOrdersUntouched() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 read = co.proposalCount();
        vm.prank(C);
        uint256 cBid = book.bid(address(tok), P, 1, C, until, read);
        uint256 xBid = bidAcrossAs(X, P, 2, l1(S1), until);
        (, uint256 yLock) = subscribeAs(Y, P, 2, l1(S2), until);
        post(co, C, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", C)));
        book.withdraw(cBid); // C's own, freed by its own post
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(xBid);
        sellAcrossAs(A, xBid, 2, until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(yLock);
    }

    /// Two buyers that name one signer key: the receipt of one deal opens
    /// that deal and no other.
    function test_p2_oneSignerForTwoBuyers_aReceiptOpensItsDealAlone() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 xBid = bidAcrossAs(X, P, 1, l1(S1), until);
        uint256 yBid = bidAcrossAs(Y, P, 1, l1(S1), until);
        (bytes32 dX, uint256 fX,) = sellAcrossAs(B, xBid, 1, until);
        (, uint256 fY,) = sellAcrossAs(C, yBid, 1, until);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fY, r1(k1, dX));
        book.release(fX, r1(k1, dX));
        assertEq(co.seatsOf(X), 1);
        assertEq(co.seatsOf(Y), 0);
    }

    // ------------------------------------------------------------------
    // ruling 3: the term, and no going back
    // ------------------------------------------------------------------

    /// A bid with signers, at every moment of its life: no entry returns its
    /// money to the buyer before its `until`; a lapsed sale puts the price
    /// back into the bid, not into the buyer's hands.
    function test_p3_signedBid_noEntryReturnsTheMoneyEarly_atAnyMoment() public {
        uint256 t0 = now_();
        uint256 U = t0 + 20 * WINDOW;
        uint256 x0 = bal(X);
        uint256 id = bidAcrossAs(X, P, 4, l1(S1), U);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        uint256 u = t0 + 5 * WINDOW;
        (,, uint256 L) = sellAcrossAs(B, id, 2, u);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(u);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.warp(u + 1);
        book.unlock(L);
        assertEq(bidV(book, id).seats, 4, "back in the bid");
        assertEq(bal(X), x0 - 4 * P, "not in the buyer's hands");
        vm.warp(U);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.warp(U + 1);
        book.withdraw(id);
        assertEq(bal(X), x0);
    }

    /// A subscription with signers: neither the company's further proposals
    /// nor a minting that expired unfired frees it before its `until`.
    function test_p3_signedSubscription_noEarlyUnlock_byProposalsOrAnExpiredMinting() public {
        uint256 until = now_() + 10 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 pid = postMint(X, 2, d, l1(S1), until - WINDOW);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        for (uint256 i = 0; i < 3; i++) {
            post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        }
        vm.warp(_exp(co, pid) + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(L);
        vm.warp(until + 1);
        book.unlock(L);
    }

    /// The seller that took a bid with signers: its seats on hold cannot be
    /// moved, held again, sold elsewhere or thawed before its own `until`.
    function test_p3_sellerOfASignedBid_cannotTakeTheHeldSeatsBack() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), until);
        (bytes32 d, uint256 f,) = sellAcrossAs(B, id, 2, until - WINDOW); // B holds 6
        vm.prank(B);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(Z, 6);
        vm.prank(B);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.freeze(d, X, 5, l1(S1), until);
        uint256 yBid = bidAs(Y, P, 5, until);
        vm.prank(B);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.sell(address(tok), 5, 0, nobody(), one(yBid), OUT);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(f);
    }

    /// A buyer whose key was handed on: the new key gets no earlier exit,
    /// the former key acts nowhere, and the money goes to the new key once
    /// the term is over.
    function test_p3_aHandedOnKey_noEarlierExit_moneyToTheCurrentKeyAfter() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 2, l1(S1), until);
        handOn(X, X2);
        vm.prank(X2);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bidAcross(address(tok), P, 1, X, l1(S1), until);
        vm.warp(until + 1);
        uint256 b2 = tok.balanceOf(X2);
        book.withdraw(id);
        assertEq(tok.balanceOf(X2) - b2, 2 * P);
    }

    // ------------------------------------------------------------------
    // ruling 4: no signers settles only at a company on one chain
    // ------------------------------------------------------------------

    /// A subscriber that wrote room for three more proposals, and a
    /// company that records a copy and then posts the exact minting inside
    /// that room: the minting is refused for the copy (`NotAlone`), not
    /// for the count; the money comes back at `until`.
    function test_p4_unsignedMint_refusedAtACompanyWithACopy_evenInsideItsPosted() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAsP(X, P, 2, until, co.proposalCount() + 3);
        recordOther(co);
        uint256 pid = postMint(X, 2, d, noSigners(), until);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.mint(pid, noSigs());
        vm.warp(until + 1);
        book.unlock(L);
        assertEq(bal(X), x0);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // ruling 5: how long the taker is held is the taker's to say
    // ------------------------------------------------------------------

    /// A seller held on two chains: each hold ends at the term the seller
    /// wrote there, by a stranger's call, whatever the bid's own term; the
    /// price goes back into the bid, which stands on to its own `until`.
    function test_p5_aSellerIsHeldNoLongerThanItWrote_onEachChain() public {
        uint256 U = now_() + 20 * WINDOW;
        uint256 u = now_() + 6 * WINDOW;
        uint256 id = bidAcrossAs(X, P, 4, l1(S1), U);
        (bytes32 d, uint256 f, uint256 L) = sellAcrossAs(B, id, 2, u);
        vm.prank(B);
        uint256 f2 = book2.freeze(d, X, 2, l1(S1), u - WINDOW);
        vm.warp(u - WINDOW + 1);
        vm.prank(T);
        book2.thaw(f2);
        assertEq(held(co2, B), 0, "free on the other chain at its term");
        vm.warp(u + 1);
        vm.prank(T);
        book.thaw(f);
        vm.prank(T);
        book.unlock(L);
        assertEq(held(co, B), 0, "free on the chain of the money at its term");
        assertEq(bidV(book, id).seats, 4);
        assertEq(bidV(book, id).until, U);
    }

    /// The company is held by a minting no longer than its expiry: a
    /// stranger's `finalize` sets no new expiry, and the second after it
    /// the company's next issue goes as if the minting had never stood.
    function test_p5_theCompanyIsHeldNoLongerThanItsMintingsExpiry() public {
        uint256 until = now_() + 10 * WINDOW;
        (bytes32 d,) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 pid = postMint(X, 2, d, l1(S1), until - WINDOW);
        uint256 e0 = _exp(co, pid);
        affirmAB(co, pid);
        warpPast(co, pid);
        vm.prank(T);
        co.finalize(pid);
        assertEq(_exp(co, pid), e0, "the stranger set no new expiry");
        // a gift every holder affirms waits while the minting stands ...
        vm.prank(A);
        uint256 g = co.propose(0, noCalls(), address(tok), 0, oneIssue(Z, Z, 1, 0), keccak256("gift"));
        vm.prank(A);
        co.affirm(g);
        vm.prank(B);
        co.affirm(g);
        vm.prank(C);
        co.affirm(g);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(g);
        vm.warp(e0);
        assertEq(co.standing(), pid + 1, "stands through its expiry second");
        vm.expectRevert();
        co.executeProposal(g);
        // ... and goes the second after its expiry
        vm.warp(e0 + 1);
        assertEq(co.standing(), 0);
        co.executeProposal(g);
        assertEq(co.seatsOf(Z), 1);
    }

    // ------------------------------------------------------------------
    // ruling 7: no forfeit, nobody loses more than time
    // ------------------------------------------------------------------

    /// Every party walks away at once, on two chains: a sale taken and not
    /// delivered, a hold on the other chain, a subscription whose mintings
    /// stood on both chains and was never signed. After every term each
    /// party has exactly what it had, and every seat stands where it stood.
    function test_p7_everyoneWalksAway_everyoneHasWhatItHad() public {
        uint256 t0 = now_();
        uint256 U = t0 + 20 * WINDOW;
        uint256 x0 = bal(X);
        uint256 y0 = bal(Y);
        uint256 out0 = bal(OUT);
        uint256 w0 = tok.balanceOf(co.wallet());
        uint256 s0 = co.seatCount();
        uint256 s2 = co2.seatCount();
        uint256 id = bidAcrossAs(X, P, 3, l1(S1), U);
        uint256 u = t0 + 8 * WINDOW;
        (bytes32 d, uint256 f, uint256 L) = sellAcrossAs(B, id, 3, u);
        vm.prank(B);
        uint256 f2 = book2.freeze(d, X, 3, l1(S1), u - WINDOW);
        (bytes32 dy, uint256 Ly) = subscribeAs(Y, P, 2, l1(S2), U);
        uint256 m1 = postMintAt(co, book, Y, 2, dy, l1(S2), U - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, Y, 2, dy, l1(S2), U - 3 * WINDOW);
        affirmAB(co, m1);
        affirmAB(co2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        co2.finalize(m2);
        vm.warp(U + 1);
        book2.thaw(f2);
        book.thaw(f);
        book.unlock(L);
        book.unlock(Ly);
        book.withdraw(id);
        assertEq(bal(X), x0);
        assertEq(bal(Y), y0);
        assertEq(bal(OUT), out0);
        assertEq(tok.balanceOf(co.wallet()), w0);
        assertEq(co.seatsOf(B), 6);
        assertEq(co2.seatsOf(B), 6);
        assertEq(held(co, B) + held(co2, B), 0);
        assertEq(co.seatCount(), s0);
        assertEq(co2.seatCount(), s2);
        assertEq(tok.balanceOf(address(book)) + tok.balanceOf(address(book2)), 0);
    }

    // ------------------------------------------------------------------
    // ruling 9: the count; acts that post nothing
    // ------------------------------------------------------------------

    /// Everything a holder or anyone does alone, on proposals the buyer read
    /// and on the table besides, leaves the count where the buyer read it,
    /// and the bid with no signers still sells.
    function test_p9_everyActThatIsNoProposal_leavesTheCountAndTheBid() public {
        uint256 until = now_() + 10 * WINDOW;
        uint256 p1 = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        uint256 p2 = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        vm.prank(A);
        uint256 p3 = co.propose(0, noCalls(), address(tok), 0, oneIssue(Z, Z, 1, 0), keccak256("gift"));
        uint256 id = bidAs(X, P, 1, until);
        uint256 c0 = co.proposalCount();
        vm.prank(A);
        co.affirm(p1);
        vm.prank(C);
        co.object(p2);
        vm.prank(Z);
        co.consentIssue(p3);
        vm.prank(W);
        co.bindWallet(W, address(0));
        vm.prank(W);
        co.acceptFunding(W);
        vm.prank(A);
        co.transferSeats(Z, 1);
        vm.prank(A);
        co.approveSeats(address(book2), 1);
        tok.mint(co.ledger(), 5 * P);
        co.book(address(tok));
        vm.prank(A);
        co.withdraw(address(tok));
        ChelekWallet wal = ChelekWallet(co.wallet());
        tok.mint(address(wal), P);
        vm.prank(A);
        wal.sweep(address(tok));
        warpPast(co, p1);
        co.finalize(p1);
        assertEq(co.proposalCount(), c0, "nothing was posted");
        (uint256 sold,) = sellAs(B, 1, one(id));
        assertEq(sold, 1);
    }
}
