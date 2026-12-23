// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Minting on a receipt (revision s1.2.6) and the book reading the
/// finalized state (s1.2.2): a minting across chains that the book alone
/// fires, on the receipt its note names and through its note's last
/// second; every proposal whose first call is not this book's note refused;
/// the company's refusals reverting the whole call and a later retry; the
/// note answered under the book's lock; and the minting on the chain of the
/// money paying its subscription in the same call.
contract BookMint is AcrossBase {
    Chelek internal co2;
    ChelekBook internal book2;

    function setUp() public {
        setUpAcross();
        co2 = foundCompany(allWeekCharter(keccak256("a second company")));
        book2 = ChelekBook(bookLogic.open(address(co2)));
    }

    function _affirmAB(uint256 pid) internal {
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
    }

    /// A proposal of one issue to X, paid by this book at no price, with the calls given.
    function _postWith(Chelek.Call[] memory calls) internal returns (uint256 pid) {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(X, address(book), 3, 0);
        vm.prank(A);
        pid = co.propose(0, calls, address(tok), 0, issue, keccak256("other shapes"));
    }

    // ---- the road ----

    function test_aMintingAcrossChains_isFiredByTheBookAlone_onTheReceipt() public {
        uint256 until = now_() + 4 * WINDOW;
        (bytes32 deal, uint256 lk) = subscribeAs(X, 900, l1(S1), until);
        uint256 pid = postMint(X, 3, deal, l1(S1), until - WINDOW);
        (,, bool structural,,,,, , address token, uint256 share,) = co.proposalOf(pid);
        assertTrue(structural);
        assertEq(token, address(tok));
        assertEq(share, 0);
        passAndFinalize(co, pid);
        assertTrue(stateOf(co, pid) == Chelek.State.Final);
        assertEq(co.standing(), pid + 1);
        // nobody but the payer, the book, executes it
        vm.prank(A);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        vm.prank(X);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(pid);
        // the book fires it on the receipt, for anyone who brings it
        vm.expectCall(address(book), noteData(deal, l1(S1), until - WINDOW));
        vm.expectEmit(true, true, false, false, address(book));
        emit MintFired(pid, deal);
        vm.prank(T);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        assertEq(co.seatCount(), 23);
        assertTrue(stateOf(co, pid) == Chelek.State.Executed);
        assertEq(co.standing(), 0);
        // on the chain of the money the same call paid the subscription, on the same receipt
        assertEq(tok.balanceOf(co.wallet()), 900);
        assertTrue(lockV(book, lk).paid);
        // fired once
        vm.expectRevert(Chelek.NotPending.selector);
        book.mint(pid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, r1(k1, deal));
    }

    function test_mint_firesAPassedProposalNotYetFinalized() public {
        bytes32 deal = keccak256("a deal on another chain");
        uint256 pid = postMint(Y, 2, deal, l2(S1, S2), now_() + 3 * WINDOW);
        _affirmAB(pid);
        warpPast(co, pid);
        book.mint(pid, r2(k1, k2, deal));
        assertEq(co.seatsOf(Y), 2);
    }

    // ---- not this book's note first ----

    function test_mint_refusesWhatIsNotThisBooksNoteFirst() public {
        bytes32 deal = keccak256("d");
        bytes memory nd = noteData(deal, l1(S1), now_() + 3 * WINDOW);
        uint256[] memory pids = new uint256[](7);
        // no call at all
        pids[0] = _postWith(noCalls());
        // the first call to another book, and to the logic
        pids[1] = _postWith(oneCall(address(book2), nd));
        pids[2] = _postWith(oneCall(address(bookLogic), nd));
        // the first call to this book, another selector
        pids[3] = _postWith(oneCall(address(book), abi.encodeCall(ChelekBook.lockCount, ())));
        // the first call to this book, fewer than four bytes
        pids[4] = _postWith(oneCall(address(book), hex"a1b2"));
        // the note second
        Chelek.Call[] memory two_ = new Chelek.Call[](2);
        two_[0] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", X));
        two_[1] = Chelek.Call(address(book), 0, nd);
        pids[5] = _postWith(two_);
        // the first call to this book's note by another spelling: its selector, then nothing
        pids[6] = _postWith(oneCall(address(book), abi.encodePacked(ChelekBook.note.selector)));
        for (uint256 i = 0; i < pids.length; i++) {
            _affirmAB(pids[i]);
        }
        warpPast(co, pids[6]);
        for (uint256 i = 0; i < 6; i++) {
            vm.expectRevert(ChelekBook.BadNote.selector);
            book.mint(pids[i], r1(k1, deal));
        }
        vm.expectRevert(); // nothing to decode
        book.mint(pids[6], r1(k1, deal));
        assertEq(co.seatsOf(X), 0);
        // each stays the company's, executable by its payer alone: the book, which will not
        for (uint256 i = 0; i < pids.length; i++) {
            assertTrue(stateOf(co, pids[i]) == Chelek.State.Pending);
        }
    }

    // ---- the receipt and the last second ----

    function test_mint_refusesAnIncompleteReceipt() public {
        bytes32 deal = keccak256("d");
        uint256 pid = postMint(X, 3, deal, l2(S1, S2), now_() + 3 * WINDOW);
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k2, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r2(k2, k1, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r2(k1, k2, keccak256("another deal")));
        book.mint(pid, r2(k1, k2, deal));
        assertEq(co.seatsOf(X), 3);
    }

    function test_mint_throughTheNotesLastSecond_andNotAfter() public {
        bytes32 deal = keccak256("d");
        uint256 until = now_() + WINDOW + 600; // after the deadline, before the expiry
        uint256 pid = postMint(X, 3, deal, l1(S1), until);
        passAndFinalize(co, pid);
        assertLt(until, expiryOf(co, pid));
        uint256 snap = vm.snapshotState();
        vm.warp(until);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
        vm.revertToState(snap);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(pid, r1(k1, deal));
        // the company would still execute it; the book will not
        assertTrue(stateOf(co, pid) == Chelek.State.Final);
    }

    // ---- the company's refusals ----

    function test_mint_theCompanysRefusal_revertsTheWholeCall_andARetryFires() public {
        bytes32 deal = keccak256("d");
        uint256 until = now_() + 3 * WINDOW;
        uint256 pid = postMint(X, 3, deal, l1(S1), until);
        bytes[] memory rc = r1(k1, deal);
        // inside the window, short of every seat
        _affirmAB(pid);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        book.mint(pid, rc);
        assertEq(co.seatsOf(X), 0);
        // the window ran out but a structural act wants a majority: A alone is half
        uint256 pid2 = postMint(Y, 1, deal, l1(S1), until);
        vm.prank(A);
        co.affirm(pid2);
        warpPast(co, pid2);
        vm.expectRevert(Chelek.NoMajority.selector);
        book.mint(pid2, rc);
        vm.prank(C);
        co.affirm(pid2);
        book.mint(pid2, rc); // the condition met, the same receipt fires it
        assertEq(co.seatsOf(Y), 1);
        // the seat count moved since pid was posted: the company refuses, and nothing happens
        vm.expectRevert(Chelek.SeatsChanged.selector);
        book.mint(pid, rc);
        assertEq(co.seatsOf(X), 0);
        assertTrue(stateOf(co, pid) == Chelek.State.Pending);
    }

    function test_mint_anObjectedProposal_isRefused() public {
        bytes32 deal = keccak256("d");
        uint256 pid = postMint(X, 3, deal, l1(S1), now_() + 3 * WINDOW);
        _affirmAB(pid);
        vm.prank(C);
        co.object(pid);
        warpPast(co, pid);
        vm.expectRevert(Chelek.NotPending.selector);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 0);
    }

    function test_mint_whileAnotherIssueStands_isHeld_andFiresOnceItsWindowIsGone() public {
        bytes32 deal = keccak256("d");
        uint256 first = postMint(Y, 1, keccak256("first"), l1(S2), now_() + 3 * WINDOW);
        vm.warp(now_() + 600);
        uint256 pid = postMint(X, 3, deal, l1(S1), now_() + 3 * WINDOW);
        _affirmAB(first);
        _affirmAB(pid);
        warpPast(co, first);
        co.finalize(first);
        assertEq(co.standing(), first + 1);
        warpPast(co, pid);
        vm.expectRevert(Chelek.Held.selector);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 0);
        // the standing issue lapses unexecuted: the other can fire
        vm.warp(expiryOf(co, first) + 1);
        assertEq(co.standing(), 0);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
    }

    // ---- the note ----

    function test_note_doesNothing_forAnyone_andIsAnsweredUnderTheBooksLock() public {
        vm.prank(T);
        book.note(keccak256("x"), l1(S1), 0);
        bookLogic.note(bytes32(0), noSigners(), type(uint256).max);
        // a proposal whose note is followed by a call elsewhere: the company performs both
        bytes32 deal = keccak256("d");
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), now_() + 3 * WINDOW));
        calls[1] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", X));
        uint256 pid = _postWith(calls);
        passAndFinalize(co, pid);
        vm.expectCall(address(tok), abi.encodeWithSignature("balanceOf(address)", X));
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
    }

    /// The other entries of the book take its lock: a call back into one of
    /// them from the proposal the book is firing fails, and with it the mint.
    function test_aCallBackIntoALockedEntryOfTheBook_failsTheMint() public {
        bytes32 deal = keccak256("d");
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), now_() + 3 * WINDOW));
        calls[1] = Chelek.Call(address(book), 0, abi.encodeCall(ChelekBook.thaw, (1)));
        uint256 pid = _postWith(calls);
        passAndFinalize(co, pid);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSelector(ChelekBook.Reentered.selector))
        );
        book.mint(pid, r1(k1, deal));
    }

    // ---- the list a note names ----

    /// A note's list is the company's word, not a list the book writes: the
    /// book reads it as it stands. A note naming one signer twice takes that
    /// signer's one signature twice (see the report's text doubts).
    function test_aNoteNamingOneSignerTwice_takesItsSignatureTwice() public {
        bytes32 deal = keccak256("d");
        uint256 pid = postMint(X, 1, deal, l2(S1, S1), now_() + 3 * WINDOW);
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, deal));
        book.mint(pid, r2(k1, k1, deal));
        assertEq(co.seatsOf(X), 1);
    }

    /// A note naming no signer is fired only as the minting of a subscription
    /// of this book that names its deal: for a deal it holds none of, never.
    function test_aNoteNamingNoSigner_firesNoDealWithoutItsSubscription() public {
        bytes32 deal = keccak256("d");
        uint256 pid = postMint(X, 1, deal, noSigners(), now_() + 3 * WINDOW);
        passAndFinalize(co, pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, new bytes[](0));
    }

    // ---- a minting that names no signer: the last proposal, no more than its subscription names ----

    function _affirmAll(uint256 pid) internal {
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
        vm.prank(C);
        co.affirm(pid);
    }

    function _silent() internal returns (uint256 id) {
        id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
    }

    /// The order a subscriber's client keeps: read the count, subscribe on it
    /// and one, the minting posted next, fired while it is the last: the
    /// price goes with the seats in the call.
    function test_mintWithNoSigner_inItsOrder_paysWithItsSeats() public {
        uint256 n = co.proposalCount();
        (bytes32 deal, uint256 lk) = subscribeAs(X, 25, 4, noSigners(), now_() + 10 * WINDOW);
        assertEq(termsV(book, lk).posted, n + 1);
        uint256 pid = postMint(X, 4, deal, noSigners(), now_() + 5 * WINDOW);
        assertEq(pid, n);
        _affirmAll(pid);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.mint(pid, new bytes[](0));
        assertEq(co.seatsOf(X), 4);
        assertEq(tok.balanceOf(co.wallet()), w0 + 100);
        assertFalse(lockV(book, lk).live);
        assertTrue(lockV(book, lk).paid);
    }

    /// A proposal posted after the minting: the minting is not the last one
    /// and the book refuses it; the subscription is past the proposals it
    /// names, and its money is free before its time.
    function test_mintWithNoSigner_notTheLastProposal_isRefused_andTheMoneyIsFree() public {
        (bytes32 deal, uint256 lk) = subscribeAs(X, 25, 4, noSigners(), now_() + 10 * WINDOW);
        uint256 pid = postMint(X, 4, deal, noSigners(), now_() + 5 * WINDOW);
        _affirmAll(pid);
        _silent();
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, new bytes[](0));
        uint256 x0 = tok.balanceOf(X);
        book.unlock(lk);
        assertEq(tok.balanceOf(X), x0 + 100);
        assertEq(co.seatsOf(X), 0);
    }

    /// A proposal posted between the subscription and its minting: the
    /// minting is the last proposal and one past what the subscription
    /// names; the book refuses it, and the money is free.
    function test_mintWithNoSigner_pastTheProposalsItNames_isRefused() public {
        (bytes32 deal, uint256 lk) = subscribeAs(X, 25, 4, noSigners(), now_() + 10 * WINDOW);
        _silent();
        uint256 pid = postMint(X, 4, deal, noSigners(), now_() + 5 * WINDOW);
        assertEq(co.proposalCount(), pid + 1);
        _affirmAll(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, new bytes[](0));
        uint256 x0 = tok.balanceOf(X);
        book.unlock(lk);
        assertEq(tok.balanceOf(X), x0 + 100);
    }

    /// A subscriber that names one more than its client's count stands past
    /// one proposal posted before its minting.
    function test_mintWithNoSigner_aSubscriberNamingMore_standsPastAProposal() public {
        uint256 n = co.proposalCount();
        (bytes32 deal,) = subscribeAsPosted(Y, 25, 4, noSigners(), now_() + 10 * WINDOW, n + 2);
        _silent();
        uint256 pid = postMint(Y, 4, deal, noSigners(), now_() + 5 * WINDOW);
        _affirmAll(pid);
        book.mint(pid, new bytes[](0));
        assertEq(co.seatsOf(Y), 4);
    }

    /// A proposal other than its minting posted next: the subscription can
    /// no longer be minted (a minting would be one past what it names), and
    /// its money waits for one more proposal or its time.
    function test_subscriptionWithNoSigner_itsMintingsPlaceTaken_waitsForOneMoreOrItsTime() public {
        uint256 until = now_() + 10 * WINDOW;
        (, uint256 lk) = subscribeAs(X, 25, 4, noSigners(), until);
        _silent();
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lk);
        uint256 snap = vm.snapshotState();
        _silent();
        book.unlock(lk);
        assertFalse(lockV(book, lk).live);
        vm.revertToState(snap);
        vm.warp(until + 1);
        book.unlock(lk);
        assertFalse(lockV(book, lk).live);
    }
}
