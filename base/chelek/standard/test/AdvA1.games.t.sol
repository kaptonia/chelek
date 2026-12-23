// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// ADV round A1: the plays of a buyer, a seller, a holder and a third party
/// against the terms of the book.
contract AdvA1Games is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    // ------------------------------------------------------------------
    // a seller's term: who holds whom, and how long
    // ------------------------------------------------------------------

    /// Holder C takes the whole of X's bid with signers for the bid's whole
    /// term and never delivers. Its four seats stay its own in voice and
    /// income; no other seller reaches the bid; X's money comes back only
    /// after the bid's own `until`, as the term says.
    function test_sellerTakesWholeBidForItsWholeTerm_keepsVoiceAndIncome() public {
        uint256 U = now_() + 2 days;
        uint256 id = bidAcrossAs(X, P, 4, l1(S1), U);
        (, uint256 fid, uint256 lid) = sellAcrossAs(C, id, 4, U);
        assertEq(bidV(book, id).seats, 0, "nothing left for any other seller");
        // B, an honest seller, finds nothing to take
        vm.prank(B);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(id, 1, OUT, U);
        // C's seats keep their voice: it affirms and objects as before
        uint256 pid = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.approveSeats, (address(0xBEEF), 1))));
        vm.prank(C);
        co.affirm(pid);
        assertTrue(co.hasAffirmed(pid, C));
        assertEq(co.seatsOf(C), 4, "still C's");
        // through U nobody can return X's money
        vm.warp(U);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        // from U + 1 the seats thaw and the money goes to X
        vm.warp(U + 1);
        uint256 xb = bal(X);
        vm.prank(T);
        book.thaw(fid);
        vm.prank(T);
        book.unlock(lid);
        assertEq(bal(X), xb + 4 * P);
        vm.prank(T);
        book.withdraw(id); // the empty record goes
        assertEq(bidV(book, id).bidder, address(0));
    }

    /// A seller that delivers half (the hold on this chain, nothing on the
    /// other) and a buyer that does not sign: the seller ends with its seats
    /// and nothing else; the money stands again in the bid.
    function test_halfDelivery_sellerGetsNothing_moneyBackInTheBid() public {
        uint256 U = now_() + 3 days;
        uint256 id = bidAcrossAs(X, P, 4, l1(S1), U);
        (, uint256 fid, uint256 lid) = sellAcrossAs(C, id, 4, now_() + 1 hours);
        uint256 out0 = bal(OUT);
        vm.warp(now_() + 1 hours + 1);
        book.thaw(fid);
        book.unlock(lid);
        assertEq(bal(OUT), out0, "the seller is paid nothing");
        assertEq(co.seatsOf(C), 4);
        assertEq(bidV(book, id).seats, 4, "the bid stands again");
        assertEq(bal(address(book)), 4 * P);
    }

    /// The release of a sale's hold in the deal's last second pays and moves
    /// in that call; the next second it is too late and only `thaw` and
    /// `unlock` move anything.
    function test_lastSecond_releaseAtUntil_paysAndMoves_nextSecondTooLate() public {
        uint256 U = now_() + 3 days;
        uint256 id = bidAcrossAs(X, P, 4, l1(S1), U);
        uint256 L = now_() + 1 days;
        (bytes32 deal, uint256 fid,) = sellAcrossAs(C, id, 2, L);
        vm.warp(L);
        uint256 out0 = bal(OUT);
        vm.prank(T);
        book.release(fid, r1(k1, deal));
        assertEq(bal(OUT), out0 + 2 * P);
        assertEq(co.seatsOf(X), 2);
        // a second sale whose receipt comes a second late
        (bytes32 deal2, uint256 fid2, uint256 lid2) = sellAcrossAs(C, id, 2, L + 10);
        vm.warp(L + 11);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(fid2, r1(k1, deal2));
        book.thaw(fid2);
        book.unlock(lid2);
        assertEq(bidV(book, id).seats, 2, "restored while the bid stands");
    }

    // ------------------------------------------------------------------
    // one chain: the span in which a chain is being added
    // ------------------------------------------------------------------

    /// The company adds a chain the way the standard's document §8 orders
    /// it: a copy is founded there seating the holders as they then stand
    /// (here `co2`, founded with A 10, B 6, C 4), and only then does each
    /// copy record the other. In that span `co` records no copy, so `sell`
    /// fills X's bid with no signers: X ends with a seat on this chain
    /// alone, C keeps the same seat on the other, and once the records are
    /// made the two copies are paired with registries that differ.
    function test_addingAChain_unsignedSaleInTheSpan_buyerHoldsOnOneChainOnly() public {
        uint256 id = bidAs(X, P, 1, now_() + 7 days);
        // the copy on the other chain stands, seating C's 4 seats
        assertEq(co2.seatsOf(C), 4);
        // co has not yet recorded it: C sells into X's bid with no receipt
        (uint256 sold,) = sellAs(C, 1, one(id));
        assertEq(sold, 1);
        assertEq(co.seatsOf(X), 1, "X holds a seat on this chain");
        // the records are made on both sides
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(co2))));
        vm.prank(address(co2));
        copies.record(block.chainid + 1, address(co)); // co2 stands in for the copy on the other chain
        // co now refuses sales with no receipt, but X's seat is on this chain alone
        assertEq(copies.chainsOf(address(co)).length, 1);
        assertEq(co2.seatsOf(X), 0, "no seat of X on the other copy");
        assertEq(co2.seatsOf(C), 4, "C keeps there the seat it sold here");
        assertEq(co.seatsOf(C), 3);
    }

    /// The same span closed: the company records a placeholder for the new
    /// chain before the copy's charter seats anyone; from then on no sale
    /// goes without a receipt, and the bid, void by the record's proposal,
    /// returns at once.
    function test_addingAChain_placeholderFirst_noUnsignedSaleInTheSpan() public {
        uint256 id = bidAs(X, P, 1, now_() + 7 days);
        recordOther(co); // placeholder 0xC0B1 for the chain to be added
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        // the placeholder's record is a proposal X did not read: X's bid is void
        assertGt(co.proposalCount(), bidV(book, id).posted);
        // the real copy replaces the placeholder in one act
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(COPIES, 0, abi.encodeCall(ChelekCopies.strike, (OTHER_CHAIN)));
        calls[1] = Chelek.Call(COPIES, 0, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(co2))));
        uint256 pid = post(co, A, calls);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.executeProposal(pid);
        assertEq(copies.copyOf(address(co), OTHER_CHAIN), address(co2));
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        // and its money is free before its term
        uint256 x0 = bal(X);
        book.withdraw(id);
        assertEq(bal(X), x0 + P);
    }

    // ------------------------------------------------------------------
    // the term: no early way back, except the two written
    // ------------------------------------------------------------------

    /// A company that records another chain after an order with no signers
    /// was placed does so by a proposal its buyers did not read: settlement
    /// stops (`NotAlone`), and the orders are void, their money free at once.
    function test_recordAfterPlacing_unsignedOrdersVoid_moneyFreeAtOnce() public {
        uint256 U = now_() + 7 days;
        uint256 id = bidAs(X, P, 1, U);
        (bytes32 deal, uint256 lid) = subscribeAs(Y, P, 2, noSigners(), U);
        recordOther(co);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        uint256 pid = postMint(Y, 2, deal, noSigners(), U);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.mint(pid, noSigs());
        uint256 x0 = bal(X);
        uint256 y0 = bal(Y);
        book.withdraw(id);
        book.unlock(lid);
        assertEq(bal(X), x0 + P);
        assertEq(bal(Y), y0 + 2 * P);
        assertEq(bal(address(book)), 0);
        assertLt(now_(), U);
    }

    /// The same with orders whose buyers wrote a count wide enough to stand
    /// past every proposal (their own choice): settlement stops while the
    /// record stands, and the money waits its whole term.
    function test_recordAfterPlacing_buyerWroteWidePosted_ordersWaitTheirWholeTerm() public {
        uint256 U = now_() + 7 days;
        uint256 id = bidAsP(X, P, 1, U, type(uint256).max);
        (bytes32 deal, uint256 lid) = subscribeAsP(Y, P, 2, U, type(uint256).max);
        recordOther(co);
        vm.prank(C);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        uint256 pid = postMint(Y, 2, deal, noSigners(), U);
        affirmAB(co, pid);
        warpPast(co, pid);
        co.finalize(pid);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.mint(pid, noSigs());
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(id);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.warp(U + 1);
        book.withdraw(id);
        book.unlock(lid);
        assertEq(bal(address(book)), 0);
    }

    /// The former key of a payer that handed its record on: the refund goes
    /// to the current key, by anyone's call, the second after `until`; the
    /// former key can neither place nor take back anything.
    function test_handedOnPayer_refundToCurrentKey_formerKeyIdle() public {
        uint256 U = now_() + 1 days;
        uint256 id = bidAcrossAs(X, P, 3, l1(S1), U);
        address X2 = address(0x2002);
        handOn(X, X2);
        vm.prank(X);
        vm.expectRevert(ChelekBook.NotCurrent.selector);
        book.bid(address(tok), P, 1, X, U, type(uint256).max);
        vm.warp(U + 1);
        uint256 x2 = bal(X2);
        uint256 x1 = bal(X);
        vm.prank(T);
        book.withdraw(id);
        assertEq(bal(X2), x2 + 3 * P);
        assertEq(bal(X), x1);
    }

    // ------------------------------------------------------------------
    // a subscription with no signers against the company as counterparty
    // ------------------------------------------------------------------

    /// The company posts the exact minting of X's subscription and then a
    /// gift, executed first. The minting is no longer the last proposal and
    /// the company has posted more than X named: refused, and X takes its
    /// money back at once.
    function test_unsigned_companyPostsAnotherProposal_mintRefused_subscriberLeavesAtOnce() public {
        uint256 U = now_() + 7 days;
        (bytes32 deal, uint256 lid) = subscribeAs(X, P, 5, noSigners(), U);
        uint256 pid = postMint(X, 5, deal, noSigners(), U);
        affirmAB(co, pid);
        growBy(co, A); // every seat affirms a gift of one seat to A: executed at once
        warpPast(co, pid);
        vm.expectRevert(); // the company's SeatsChanged at finalize, or the book's BadNote
        co.finalize(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 xb = bal(X);
        vm.prank(T);
        book.unlock(lid);
        assertEq(bal(X), xb + 5 * P);
    }

    /// A proposal that mints X's seats and, in a second issue element, as
    /// many to the proposer at no price is refused; so is a minting of X's
    /// seats to another address in X's place. X leaves room for two
    /// proposals, and each is fired while it is the last posted.
    function test_unsigned_companyCannotAddItselfOrRedirect() public {
        uint256 U = now_() + 7 days;
        (bytes32 deal,) = subscribeAsP(X, P, 5, U, co.proposalCount() + 2);
        Chelek.Issue[] memory two_ = new Chelek.Issue[](2);
        two_[0] = Chelek.Issue(X, address(book), 5, 0);
        two_[1] = Chelek.Issue(A, A, 5, 0);
        uint256 p1 = postRaw(co, oneCall(address(book), noteData(deal, noSigners(), U)), 0, two_);
        affirmAB(co, p1);
        warpPast(co, p1);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p1, noSigs());
        uint256 p2 = postRaw(
            co, oneCall(address(book), noteData(deal, noSigners(), U)), 0, oneIssue(address(0xF00D), address(book), 5, 0)
        );
        affirmAB(co, p2);
        warpPast(co, p2);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p2, noSigs());
        assertEq(bal(address(book)), 5 * P);
    }

    /// A buyer that holds no seat and a holder that will hand the money
    /// back: the holder sells into the bid, returns the price off the book,
    /// and takes its seat back by `transferSeats`. The buyer's money is back
    /// before `until`, the seat count unmoved.
    function test_accompliceRoundTrip_buyerHoldingNone_moneyBackBeforeUntil() public {
        uint256 U = now_() + 7 days;
        uint256 x0 = bal(X);
        uint256 id = bidAs(X, P, 2, U);
        assertEq(co.seatsOf(X), 0);
        vm.prank(C);
        book.sell(address(tok), 2, 0, nobody(), one(id), C);
        vm.prank(C);
        tok.transfer(X, 2 * P); // off the book
        vm.prank(X);
        co.transferSeats(C, 2);
        assertEq(bal(X), x0, "X has its money back on the first day");
        assertEq(co.seatsOf(C), 4);
        assertEq(co.seatsOf(X), 0);
        assertLt(now_(), U);
    }
}
