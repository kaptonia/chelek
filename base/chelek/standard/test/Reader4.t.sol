// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {console} from "forge-std/console.sol";
import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Reader, round four: the sentences the fourth folding wrote, read against
/// the code. A trial (a call to `mint` that broadcasts nothing) is
/// taken here as a call made inside a snapshot and undone after it, its
/// result read as passed or refused, on the chain of the money (the book
/// that holds the lock) and on another chain (a book that holds none).
contract Reader4 is R0Base {
    uint256 internal constant P = 1e18;
    uint256 internal constant HALF = 1 << 63;

    Chelek internal big; // 2^63 seats, the chain of the money in the cap case
    ChelekBook internal bigBook;
    Chelek internal big2; // 2^63 seats, another chain
    ChelekBook internal bigBook2;

    function setUp() public {
        setUpR0();
        big = _bigCompany(keccak256("R4 big on the chain of the money"));
        bigBook = ChelekBook(bookLogic.open(address(big)));
        big2 = _bigCompany(keccak256("R4 big on another chain"));
        bigBook2 = ChelekBook(bookLogic.open(address(big2)));
        admit(big, X);
        admit(big2, X);
        vm.prank(X);
        tok.approve(address(bigBook), type(uint256).max);
    }

    function _bigCompany(bytes32 name) internal returns (Chelek c) {
        CharterValues memory v = allWeekCharter(name);
        v.seats = HALF;
        Chelek.Holder[] memory hs = new Chelek.Holder[](3);
        hs[0] = Chelek.Holder(A, 1 << 62);
        hs[1] = Chelek.Holder(B, 3 << 60);
        hs[2] = Chelek.Holder(C, 1 << 60);
        v.holders = hs;
        c = foundCompany(v);
        bind(c, A, FA);
        bind(c, B, FB);
        bind(c, C, FC);
    }

    /// The trial: `mint` called and undone, nothing left behind.
    function _try(ChelekBook b, uint256 pid, bytes[] memory sigs) internal returns (bool ok, bytes4 err) {
        uint256 s = vm.snapshotState();
        bytes memory ret;
        (ok, ret) = address(b).call(abi.encodeCall(ChelekBook.mint, (pid, sigs)));
        if (!ok && ret.length >= 4) err = bytes4(ret);
        vm.revertToStateAndDelete(s);
    }

    function _exp(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _dl(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }

    function _closing(Chelek c) internal returns (uint256 id) {
        vm.prank(A);
        id = c.propose(
            0,
            oneCall(address(c), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))),
            address(0),
            0,
            noIssue(),
            keccak256("close")
        );
    }

    // ------------------------------------------------------------------
    // the trial on both chains: a minting that fires, the seat cap, and a
    // minting to the company, its wallet or its ledger
    // ------------------------------------------------------------------

    /// A minting that fires: the trial passes on the chain of the money and
    /// on the other chain and leaves nothing behind; the real calls then go
    /// through in the order of §9, step 5.
    function test_trial_aMintingThatFires_passesOnBothChains_thenFires() public {
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m1 = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, X, 2, d, l1(S1), until - 3 * WINDOW);
        affirmAB(co, m1);
        affirmAB(co2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        co2.finalize(m2);
        bytes[] memory r = r1(k1, d);
        (bool okA,) = _try(book, m1, r);
        (bool okB,) = _try(book2, m2, r);
        assertTrue(okA, "the chain of the money: passes");
        assertTrue(okB, "the other chain: passes");
        assertTrue(lockV(book, L).live, "the trial left the lock standing");
        assertEq(co.standing(), m1 + 1, "and the minting standing");
        assertEq(co.seatsOf(X), 0);
        book.mint(m1, r);
        book2.mint(m2, r);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
        assertTrue(lockV(book, L).paid);
    }

    /// The seat cap on both chains: the trial is refused on each with the
    /// company's `BadSeats`; nothing is shown and the money comes back at
    /// `until`, whole.
    function test_trial_seatCap_refusedOnBothChains_moneyBack() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        vm.prank(X);
        (bytes32 d, uint256 L) = bigBook.subscribeAcross(address(tok), 1, HALF, X, l1(S1), until);
        uint256 m1 = postMintAt(big, bigBook, X, HALF, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(big2, bigBook2, X, HALF, d, l1(S1), until - 3 * WINDOW);
        affirmAB(big, m1);
        affirmAB(big2, m2);
        warpPast(big, m1);
        big.finalize(m1);
        big2.finalize(m2);
        assertEq(big.standing(), m1 + 1);
        assertEq(big2.standing(), m2 + 1);
        bytes[] memory r = r1(k1, d);
        (bool okA, bytes4 eA) = _try(bigBook, m1, r);
        (bool okB, bytes4 eB) = _try(bigBook2, m2, r);
        assertFalse(okA);
        assertFalse(okB);
        assertEq(eA, Chelek.BadSeats.selector, "the chain of the money: BadSeats");
        assertEq(eB, Chelek.BadSeats.selector, "the other chain: BadSeats");
        vm.warp(until + 1);
        bigBook.unlock(L);
        assertEq(bal(X), x0, "the whole price back");
    }

    /// The cap on the other chain alone: the chain of the money passes and
    /// the other is refused, so the receipt is shown nowhere. Shown beside
    /// it, what the receipt would have done had it been shown on the chain
    /// of the money alone: the whole price paid, seats there and none on the
    /// other chain.
    function test_trial_capOnTheOtherChainAlone_refusedThere_receiptKept() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAs(X, 1, HALF, l1(S1), until);
        uint256 m1 = postMintAt(co, book, X, HALF, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(big2, bigBook2, X, HALF, d, l1(S1), until - 3 * WINDOW);
        affirmAB(co, m1);
        affirmAB(big2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        big2.finalize(m2);
        bytes[] memory r = r1(k1, d);
        (bool okA,) = _try(book, m1, r);
        (bool okB, bytes4 eB) = _try(bigBook2, m2, r);
        assertTrue(okA, "the chain of the money passes");
        assertFalse(okB, "the other chain is refused");
        assertEq(eB, Chelek.BadSeats.selector);

        uint256 s = vm.snapshotState();
        // had the receipt gone to the chain of the money alone
        book.mint(m1, r);
        assertEq(co.seatsOf(X), HALF);
        assertEq(big2.seatsOf(X), 0, "no seat on the other chain");
        assertEq(bal(X), x0 - HALF, "the whole price paid");
        vm.revertToStateAndDelete(s);

        // as the sentence has it: shown nowhere, the money back at until
        vm.warp(until + 1);
        book.unlock(L);
        assertEq(bal(X), x0);
    }

    /// A minting to the company, its wallet or its ledger: the company posts
    /// it (`propose` reads no such rule), the table passes it, `finalize`
    /// accepts it and it stands; the book's `mint` with signers reads no
    /// list, so only the company's `_mint` refuses it (`BadIssue`), on the
    /// chain of the money and on the other chain alike.
    function test_trial_mintingToTheCompanyItsWalletOrItsLedger_standsAndIsRefused() public {
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        bytes[] memory r = r1(k1, d);
        address[3] memory onA = [address(co), co.wallet(), co.ledger()];
        address[3] memory onB = [address(co2), co2.wallet(), co2.ledger()];
        for (uint256 i = 0; i < 3; i++) {
            uint256 s = vm.snapshotState();
            uint256 m1 = postMintAt(co, book, onA[i], 2, d, l1(S1), until - 2 * WINDOW);
            uint256 m2 = postMintAt(co2, book2, onB[i], 2, d, l1(S1), until - 3 * WINDOW);
            affirmAB(co, m1);
            affirmAB(co2, m2);
            warpPast(co, m1);
            co.finalize(m1);
            co2.finalize(m2);
            assertEq(co.standing(), m1 + 1, "it stands on the chain of the money");
            assertEq(co2.standing(), m2 + 1, "and on the other");
            (bool okA, bytes4 eA) = _try(book, m1, r);
            (bool okB, bytes4 eB) = _try(book2, m2, r);
            assertFalse(okA);
            assertFalse(okB);
            assertEq(eA, Chelek.BadIssue.selector);
            assertEq(eB, Chelek.BadIssue.selector);
            assertTrue(lockV(book, L).live);
            vm.revertToStateAndDelete(s);
        }
    }

    /// What a node that keeps the trial's calldata holds: the trial of a
    /// minting past the cap is refused, the client shows nothing, and whoever
    /// kept the receipt from the trial takes the price into the wallet by
    /// `collect` once the minting no longer stands, inside the
    /// subscription's `until`. The trial hands the receipt to the node.
    function test_trial_theReceiptGoesToTheNode_aKeptReceiptCollects() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        vm.prank(X);
        (bytes32 d, uint256 L) = bigBook.subscribeAcross(address(tok), 1, HALF, X, l1(S1), until);
        uint256 m = postMintAt(big, bigBook, X, HALF, d, l1(S1), until - 2 * WINDOW);
        affirmAB(big, m);
        warpPast(big, m);
        big.finalize(m);
        bytes memory trialCall = abi.encodeCall(ChelekBook.mint, (m, r1(k1, d)));
        uint256 s = vm.snapshotState();
        (bool ok,) = address(bigBook).call(trialCall);
        vm.revertToStateAndDelete(s);
        assertFalse(ok, "refused: the client shows nothing");
        // the node's copy of the call
        bytes memory body = new bytes(trialCall.length - 4);
        for (uint256 i = 0; i < body.length; i++) {
            body[i] = trialCall[i + 4];
        }
        (, bytes[] memory kept) = abi.decode(body, (uint256, bytes[]));
        vm.warp(_exp(big, m) + 1);
        uint256 w0 = bal(big.wallet());
        vm.prank(T);
        bigBook.collect(L, kept);
        assertEq(bal(big.wallet()) - w0, HALF, "the price in the wallet");
        assertEq(bal(X), x0 - HALF, "X has paid");
        assertEq(big.seatsOf(X), 0, "and holds no seat");
        assertLe(now_(), until);
    }

    // ------------------------------------------------------------------
    // between the trial and the fire
    // ------------------------------------------------------------------

    /// While the minting stands its seat count cannot move and nobody can
    /// object to it: a gift every seat affirms waits its window and is then
    /// `Held`; a second issue is not finalized; `object` answers
    /// `NotPending`; an act posted after the trial waits its whole window
    /// even on unanimity. The trial's answer holds until the minting fires
    /// or expires.
    function test_betweenTrialAndFire_theSeatCountAndTheMintingHoldStill() public {
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        affirmAB(co, m);
        warpPast(co, m);
        co.finalize(m);
        bytes[] memory r = r1(k1, d);
        (bool ok,) = _try(book, m, r);
        assertTrue(ok);
        uint256 seats0 = co.seatCount();

        // a gift every seat affirms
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
        // an act posted after the trial, on unanimity
        uint256 cl = _closing(co);
        vm.prank(A);
        co.affirm(cl);
        vm.prank(B);
        co.affirm(cl);
        vm.prank(C);
        co.affirm(cl);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(cl);
        // nobody objects to a final proposal
        vm.prank(C);
        vm.expectRevert(Chelek.NotPending.selector);
        co.object(m);
        // the gift, past its deadline, is held, and is not finalized
        vm.warp(_dl(co, g));
        vm.expectRevert(Chelek.Held.selector);
        co.executeProposal(g);
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(g);
        assertEq(co.seatCount(), seats0, "the seat count stood still");
        (ok,) = _try(book, m, r);
        assertTrue(ok, "the trial still passes");
        book.mint(m, r);
        assertEq(co.seatsOf(X), 2);
        assertTrue(lockV(book, L).paid);
    }

    /// The one act that turns a standing, fireable minting into one that is
    /// refused: a closing. Passed by the table and pending at the
    /// subscriber's read (a proposal not yet executed, which §9 step 4 has
    /// the subscriber accept), it executes after the trial and before the
    /// subscriber's `mint` lands: `mint` answers `Closed`, the receipt is
    /// public, `collect` waits while the minting stands and then pays the
    /// wallet. X has paid and holds no seat.
    function test_betweenTrialAndFire_aClosingPendingAtTheRead_leavesThePricePaid() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 cl = _closing(co);
        uint256 m = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        affirmAB(co, cl);
        affirmAB(co, m);
        warpPast(co, m);
        co.finalize(m);
        // the read: final, standing, no successor; the closing pending
        assertEq(co.standing(), m + 1);
        assertEq(co.successor(), address(0));
        bytes[] memory r = r1(k1, d);
        (bool ok,) = _try(book, m, r);
        assertTrue(ok, "the trial passes");
        // the closing lands ahead of the subscriber's mint
        vm.prank(T);
        co.executeProposal(cl);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(m, r);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(L, r);
        vm.warp(_exp(co, m) + 1);
        vm.prank(T);
        book.collect(L, r);
        assertEq(bal(X), x0 - 2 * P, "X has paid");
        assertEq(co.seatsOf(X), 0, "and holds no seat");
        assertLe(now_(), until);
    }

    /// The same on the other chain, after the chain of the money: the trial
    /// passes on both, `mint` lands on the chain of the money, and a closing
    /// pending on the other chain executes before anyone carries the receipt
    /// there. X has paid and holds seats on the chain of the money alone.
    function test_betweenTrialAndFire_aClosingOnTheOtherChainAfterTheMoney() public {
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 cl2 = _closing(co2);
        uint256 m1 = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        uint256 m2 = postMintAt(co2, book2, X, 2, d, l1(S1), until - 3 * WINDOW);
        affirmAB(co2, cl2);
        affirmAB(co, m1);
        affirmAB(co2, m2);
        warpPast(co, m1);
        co.finalize(m1);
        co2.finalize(m2);
        bytes[] memory r = r1(k1, d);
        (bool okA,) = _try(book, m1, r);
        (bool okB,) = _try(book2, m2, r);
        assertTrue(okA && okB, "the trial passes on both");
        book.mint(m1, r);
        vm.prank(T);
        co2.executeProposal(cl2);
        vm.expectRevert(Chelek.Closed.selector);
        book2.mint(m2, r);
        assertTrue(lockV(book, L).paid);
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 0, "no seat on the other chain");
    }

    // ------------------------------------------------------------------
    // §4: a minting posted ahead of its subscription
    // ------------------------------------------------------------------

    /// The subscriber read the count before the company posted the minting
    /// ahead and writes that count and one; a stranger takes the lock number.
    /// The minting ahead mints nobody, the company's next proposal cannot
    /// mint the subscription (the count is past its `posted`), and its money
    /// is free from that next proposal.
    function test_s4_countReadBeforeTheMintingAhead_mintedByNoProposal_freeFromTheNext() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 read = co.proposalCount();
        bytes32 predicted = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 ahead = postMint(X, 2, predicted, noSigners(), until);
        subscribeAsP(Y, 1, 1, until, co.proposalCount() + 1);
        (bytes32 dX, uint256 LX) = subscribeAsP(X, P, 2, until, read + 1);
        affirmAB(co, ahead);
        warpPast(co, ahead);
        co.finalize(ahead);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(ahead, noSigs());
        vm.warp(_exp(co, ahead) + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(LX);
        uint256 next = postMint(X, 2, dX, noSigners(), until);
        uint256 s = vm.snapshotState();
        book.unlock(LX); // free from the company's next proposal
        vm.revertToStateAndDelete(s);
        affirmAB(co, next);
        warpPast(co, next);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(next, noSigs()); // the next proposal is its minting and cannot mint it
        book.unlock(LX);
        assertEq(co.seatsOf(X), 0);
    }

    /// The lock number a minting posted ahead names can be taken by a sale
    /// as well as by a subscription (one count of locks): the minting then
    /// mints nobody either.
    function test_s4_aSaleTakesTheLockNumber_theMintingAheadMintsNobody() public {
        uint256 until = now_() + 12 * WINDOW;
        bytes32 predicted = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 ahead = postMint(X, 2, predicted, noSigners(), until);
        uint256 bidId = bidAcrossAs(Y, P, 1, l1(S2), until);
        (bytes32 dS,, uint256 LS) = sellAcrossAs(A, bidId, 1, until - WINDOW);
        assertEq(dS, predicted, "the sale took the number");
        assertEq(book.subscriptionOf(dS), 0);
        affirmAB(co, ahead);
        warpPast(co, ahead);
        co.finalize(ahead);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(ahead, noSigs());
        assertTrue(lockV(book, LS).live);
    }

    // ------------------------------------------------------------------
    // §3: objectUpstream from any holder below, at any depth
    // ------------------------------------------------------------------

    /// co holds a seat at co2 (the table above); company E holds a seat at
    /// co and Z a seat at E. E itself (a company, depth one) and Z (depth
    /// two, through E) each object at co2 in co's name; co's proposal count
    /// does not move and a bid placed at that count still sells.
    function test_s3_objectUpstream_aCompanyHolderAndADepthTwoHolder_postNothingHere() public {
        Chelek e = foundCompany(allWeekCharter(keccak256("R4 company E")));
        growBy(co2, address(co));
        growBy(co, address(e));
        growBy(e, Z);
        uint256 p1 = post(co2, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        uint256 p2 = post(co2, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        uint256 count = co.proposalCount();
        uint256 bidId = bidAs(X, P, 1, now_() + 5 * WINDOW);
        vm.prank(address(e));
        co.objectUpstream(address(co2), p1, new address[](0));
        address[] memory path = new address[](1);
        path[0] = address(e);
        vm.prank(Z);
        co.objectUpstream(address(co2), p2, path);
        (, Chelek.State st1,,,,,,,,,) = co2.proposalOf(p1);
        (, Chelek.State st2,,,,,,,,,) = co2.proposalOf(p2);
        assertTrue(st1 == Chelek.State.Objected, "objected");
        assertTrue(st2 == Chelek.State.Objected, "objected");
        assertEq(co.proposalCount(), count, "posts nothing here");
        (uint256 sold,) = sellAs(A, 1, one(bidId));
        assertEq(sold, 1, "the bid at that count still sells");
    }

    // ------------------------------------------------------------------
    // §7: the collect row
    // ------------------------------------------------------------------

    /// `TooEarly` before `BadReceipt` while a minting of the lock's deal
    /// stands, for a subscription and for the price of a sale alike; and
    /// `TooLate` before `TooEarly` where the minting outlasts the lock.
    function test_s7_collectRow_theOrderOfItsAnswers() public {
        uint256 until = now_() + 12 * WINDOW;
        (bytes32 d,) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 lk = book.lockCount();
        uint256 m = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        affirmAB(co, m);
        warpPast(co, m);
        co.finalize(m);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lk, noSigs());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lk, r1(k2, d));
        vm.warp(_exp(co, m) + 1);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, noSigs());

        // the price of a sale under a minting that names its deal
        uint256 bidId = bidAcrossAs(Y, P, 1, l1(S2), now_() + 12 * WINDOW);
        (bytes32 dS,, uint256 LS) = sellAcrossAs(A, bidId, 1, now_() + 10 * WINDOW);
        uint256 mS = postMintAt(co, book, Y, 1, dS, l1(S2), now_() + 9 * WINDOW);
        affirmAB(co, mS);
        warpPast(co, mS);
        co.finalize(mS);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(LS, r1(k2, dS));
        vm.warp(_exp(co, mS) + 1);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(LS, r1(k2, dS));

        // a minting whose expiry lies past the lock's until
        uint256 u2 = now_() + WINDOW + 100;
        (bytes32 d2, uint256 L2) = subscribeAs(Z, P, 1, l1(S3), u2);
        uint256 m2 = postMintAt(co, book, Z, 1, d2, l1(S3), now_() + 10 * WINDOW);
        affirmAB(co, m2);
        warpPast(co, m2);
        co.finalize(m2);
        vm.warp(u2 + 1);
        assertEq(co.standing(), m2 + 1, "the minting still stands");
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.collect(L2, r1(k3, d2));
    }

    // ------------------------------------------------------------------
    // §12: the gate's read against posting, over shapes of calls
    // ------------------------------------------------------------------

    function _coolAll() internal {
        vm.cool(address(co));
        vm.cool(co.wallet());
        vm.cool(co.ledger());
        vm.cool(address(tok));
        vm.cool(address(book));
        vm.cool(address(bookLogic));
        vm.cool(address(logic));
        vm.cool(address(walletLogic));
        vm.cool(address(ledgerLogic));
        vm.cool(0x20C7c508d0ea69bF009983B5197b58aBFabe34c3);
        vm.cool(SUCCESSION);
        vm.cool(COPIES);
    }

    function _calldataGas(bytes memory d) internal pure returns (uint256 g) {
        for (uint256 i = 0; i < d.length; i++) {
            g += d[i] == 0 ? 4 : 16;
        }
    }

    function _shape(uint256 n, uint256 len, bool nonzero) internal pure returns (Chelek.Call[] memory calls) {
        calls = new Chelek.Call[](n);
        for (uint256 i = 0; i < n; i++) {
            bytes memory dd = new bytes(len);
            if (nonzero) {
                for (uint256 j = 0; j < len; j++) {
                    dd[j] = bytes1(uint8(1 + (i + j) % 250));
                }
            }
            calls[i] = Chelek.Call(address(0xCA11ED), 0, dd);
        }
    }

    /// Posting a standing gift of `calls` (as a whole transaction: execution,
    /// calldata and 21,000) and a `collect` beside it.
    function _gasOf(Chelek.Call[] memory calls) internal returns (uint256 post, uint256 read) {
        uint256 s0 = vm.snapshotState();
        (bytes32 deal, uint256 lk) = subscribeAs(X, 10, 1, l1(S1), now_() + 10 * WINDOW);
        bytes memory c = abi.encodeCall(ChelekBook.collect, (lk, r1(k1, deal)));
        uint256 pid = co.proposalCount();
        bytes memory p =
            abi.encodeCall(Chelek.propose, (0, calls, address(tok), 0, oneIssue(A, A, 1, 0), keccak256("g")));
        _coolAll();
        vm.prank(A);
        uint256 g0 = gasleft();
        (bool ok,) = address(co).call(p);
        post = g0 - gasleft() + _calldataGas(p) + 21000;
        require(ok, "posting failed");
        passAndFinalize(co, pid);
        _coolAll();
        g0 = gasleft();
        (ok,) = address(book).call{gas: 30_000_000}(c);
        read = g0 - gasleft() + _calldataGas(c) + 21000;
        require(ok, "collect failed");
        vm.revertToStateAndDelete(s0);
    }

    function test_s12_gateReadOverShapes() public {
        (uint256 p0, uint256 r0) = _gasOf(new Chelek.Call[](0));
        uint256[7] memory ns = [uint256(40), 40, 40, 40, 4, 1, 1];
        uint256[7] memory lens = [uint256(0), 1, 4, 36, 2000, 20000, 20000];
        bool[7] memory nz = [false, true, true, true, true, true, false];
        for (uint256 i = 0; i < 7; i++) {
            (uint256 p, uint256 r) = _gasOf(_shape(ns[i], lens[i], nz[i]));
            uint256 permille = ((r - r0) * 1000) / (p - p0);
            console.log("calls", ns[i], "bytes each", lens[i]);
            console.log("  nonzero", nz[i] ? 1 : 0);
            console.log("  post more", p - p0, "collect more", r - r0);
            console.log("  read/post per mille", permille);
            assertLt(permille, 1000, "below one");
        }
    }
}
