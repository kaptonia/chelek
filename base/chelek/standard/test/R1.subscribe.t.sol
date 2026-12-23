// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A subscription with no signers names `posted`, the most proposals the
/// company may have posted when it is minted; the client writes the count it
/// reads and one, the one its minting. The minting fires it only while it is
/// the last proposal the company has posted and the count is at most
/// `posted`; once the count is past `posted`, anyone returns the money.
contract R1Subscribe is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    function _postOne() internal returns (uint256 pid) {
        pid = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", address(co))));
    }

    function _pass(uint256 pid) internal {
        affirmAB(co, pid);
        warpPast(co, pid);
    }

    // ------------------------------------------------------------------
    // the course
    // ------------------------------------------------------------------

    function test_course_subscribe_postMinting_mint_paysAndMintsInOneCall() public {
        uint256 until = now_() + 3 days;
        uint256 pc = co.proposalCount();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 4, noSigners(), until);
        assertEq(termsV(book, lockId).posted, pc + 1);
        assertEq(termsV(book, lockId).buyer, X);
        assertEq(book.subscriptionOf(deal), lockId);
        assertEq(lockV(book, lockId).signers.length, 0);
        uint256 pid = postMint(X, 4, deal, noSigners(), until);
        assertEq(pid, pc, "the minting is the next proposal");
        _pass(pid);
        address w = co.wallet();
        uint256 w0 = bal(w);
        vm.prank(T);
        book.mint(pid, noSigs());
        assertEq(bal(w), w0 + 4 * P);
        assertEq(co.seatsOf(X), 4);
        assertTrue(lockV(book, lockId).paid);
        assertEq(bal(address(book)), 0);
    }

    function test_subscribe_countAbovePosted_refusedBadBid() public {
        _postOne();
        uint256 pc = co.proposalCount();
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.subscribe(address(tok), P, 1, X, now_() + 1 days, pc - 1);
        vm.prank(X);
        (, uint256 lockId) = book.subscribe(address(tok), P, 1, X, now_() + 1 days, pc);
        assertEq(termsV(book, lockId).posted, pc, "a count equal to the company's lands");
    }

    // ------------------------------------------------------------------
    // the minting must be the last proposal
    // ------------------------------------------------------------------

    /// X leaves room for two proposals more than its minting, so the count
    /// is no reason for a refusal: a proposal posted after the minting
    /// leaves it not the last, and it is refused.
    function test_mintingNotTheLast_BadNote_countWithinPosted_stillLocked() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAsP(X, P, 2, until, co.proposalCount() + 3);
        uint256 pid = postMint(X, 2, deal, noSigners(), until);
        _postOne();
        assertEq(co.proposalCount(), pid + 2);
        _pass(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        // the count is not past what X named: the money stays
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        // a minting posted now is the last and within the count
        uint256 pid2 = postMint(X, 2, deal, noSigners(), until);
        _pass(pid2);
        book.mint(pid2, noSigs());
        assertEq(co.seatsOf(X), 2);
    }

    function test_countPastPosted_mintBadNote_unlockEarly() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        uint256 pid = postMint(X, 2, deal, noSigners(), until);
        _postOne();
        _pass(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 x0 = bal(X);
        vm.expectEmit(true, true, false, true, address(book));
        emit Unlocked(lockId, deal);
        vm.prank(T);
        book.unlock(lockId);
        assertEq(bal(X), x0 + 2 * P);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
    }

    function test_unlock_countEqualToPosted_TooEarly_onePast_returned() public {
        uint256 until = now_() + 3 days;
        (, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        _postOne(); // equal
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        _postOne(); // one past
        book.unlock(lockId);
        assertFalse(lockV(book, lockId).live);
        assertFalse(lockV(book, lockId).paid);
    }

    // ------------------------------------------------------------------
    // a minting posted before the subscription
    // ------------------------------------------------------------------

    /// The company guesses the deal of the next subscription and posts its
    /// exact minting first. X reads the count with the minting on it and
    /// writes that count and one. With no proposal after the subscription
    /// the minting is still the last, and it fires.
    function test_mintingPostedBeforeTheSubscription_noProposalSince_fires() public {
        uint256 until = now_() + 3 days;
        bytes32 guess = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 pid = postMint(X, 3, guess, noSigners(), until);
        (bytes32 deal,) = subscribeAs(X, P, 3, noSigners(), until);
        assertEq(deal, guess);
        _pass(pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 3);
    }

    function test_mintingPostedBeforeTheSubscription_aProposalSince_refused() public {
        uint256 until = now_() + 3 days;
        bytes32 guess = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 pid = postMint(X, 3, guess, noSigners(), until);
        (, uint256 lockId) = subscribeAs(X, P, 3, noSigners(), until);
        _postOne(); // within X's count, but the minting is no longer the last
        _pass(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
    }

    // ------------------------------------------------------------------
    // a proposal slipped in ahead of the subscription
    // ------------------------------------------------------------------

    /// X reads the count and writes it and one; a proposal X never read is
    /// posted ahead of X's transaction. The subscription lands (the count
    /// equals what X named), no minting can fire it, and the proposal that
    /// slipped in carries nothing of it away, executed with other acts or
    /// not. The next proposal frees the money.
    function test_unreadProposalAhead_noMintingFiresIt_nothingWashedAway_nextProposalFrees() public {
        uint256 until = now_() + 3 days;
        uint256 read = co.proposalCount();
        // the slipped-in proposal: a spend of the wallet and a gift, posted ahead of X
        tok.mint(co.wallet(), 1);
        Chelek.Call[] memory calls =
            oneCall(co.wallet(), abi.encodeWithSignature("pay(address,address,uint256)", address(tok), A, 1));
        uint256 q = postRaw(co, calls, 0, oneIssue(A, A, 1, 0));
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = book.subscribe(address(tok), P, 3, X, until, read + 1);
        _pass(q);
        co.executeProposal(q);
        assertTrue(lockV(book, lockId).live, "the slipped-in proposal moved nothing of it");
        assertEq(bal(address(book)), 3 * P);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 3, deal, noSigners(), until);
        _pass(pid);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        uint256 x0 = bal(X);
        book.unlock(lockId);
        assertEq(bal(X), x0 + 3 * P);
    }

    /// The slipped-in proposal is the guessed minting with another act
    /// bundled in: refused for its shape, whatever the count.
    function test_unreadProposalAhead_isTheMintingBundledWithAnotherAct_refused() public {
        uint256 until = now_() + 3 days;
        uint256 read = co.proposalCount();
        bytes32 guess = specDeal(block.chainid, address(book), book.lockCount() + 1);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(guess, noSigners(), until));
        calls[1] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", address(co)));
        uint256 q = postRaw(co, calls, 0, oneIssue(X, address(book), 3, 0));
        vm.prank(X);
        (, uint256 lockId) = book.subscribe(address(tok), P, 3, X, until, read + 1);
        _pass(q);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(q, noSigs());
        assertTrue(lockV(book, lockId).live);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // two subscriptions on one count
    // ------------------------------------------------------------------

    /// X and Y both read the same count and write it and one. The company's
    /// next proposal mints one of them; the other's minting, posted after,
    /// is past its count and refused, and its money is free from then on.
    function test_twoSubscriptionsOneCount_nextProposalMintsOne_otherFreedAfterTheNext() public {
        uint256 until = now_() + 3 days;
        (bytes32 dx, uint256 lx) = subscribeAs(X, P, 2, noSigners(), until);
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 3, noSigners(), until);
        assertEq(termsV(book, lx).posted, termsV(book, ly).posted);
        uint256 px = postMint(X, 2, dx, noSigners(), until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(ly); // Y's count is reached, not passed
        _pass(px);
        book.mint(px, noSigs());
        assertEq(co.seatsOf(X), 2);
        uint256 py = postMint(Y, 3, dy, noSigners(), until);
        _pass(py);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(py, noSigs());
        uint256 y0 = bal(Y);
        book.unlock(ly);
        assertEq(bal(Y), y0 + 3 * P);
        assertEq(co.seatsOf(Y), 0);
    }

    // ------------------------------------------------------------------
    // a count written wide
    // ------------------------------------------------------------------

    function test_wideCount_standsPastProposalsBetween_mintedWhenLast() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAsP(X, P, 2, until, co.proposalCount() + 3);
        _postOne();
        growBy(co, A);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 2, deal, noSigners(), until);
        assertEq(co.proposalCount(), termsV(book, lockId).posted);
        _pass(pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 2);
        assertTrue(lockV(book, lockId).paid);
    }

    function test_unboundedCount_mintedAfterAnyNumberOfProposals() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAsP(X, P, 1, until, type(uint256).max);
        for (uint256 i = 0; i < 6; i++) {
            _postOne();
        }
        uint256 pid = postMint(X, 1, deal, noSigners(), until);
        _pass(pid);
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 1);
    }

    /// A count wide enough leaves room for a second minting of the same
    /// subscription once the first has paid: the company's holders pass a
    /// second issue of the same seats, and the book fires it with no second
    /// payment, as it does for a paid subscription with signers.
    function test_wideCount_secondMintingAfterPayment_mintsAgainWithoutPaying() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAsP(X, P, 2, until, co.proposalCount() + 2);
        uint256 p1 = postMint(X, 2, deal, noSigners(), until);
        _pass(p1);
        book.mint(p1, noSigs());
        uint256 w0 = bal(co.wallet());
        uint256 p2 = postMint(X, 2, deal, noSigners(), until);
        _pass(p2);
        book.mint(p2, noSigs());
        assertEq(co.seatsOf(X), 4);
        assertEq(bal(co.wallet()), w0, "no second payment");
    }

    // ------------------------------------------------------------------
    // the two entries
    // ------------------------------------------------------------------

    function test_subscribeAcross_emptyList_BadList_beforeAnyOtherTerm() public {
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), P, 1, X, noSigners(), now_() + 1 days);
        vm.prank(T); // not admitted, a zero price, a past until: the list is read first
        vm.expectRevert(ChelekBook.BadList.selector);
        book.subscribeAcross(address(tok), 0, 1, T, noSigners(), now_());
    }

    function test_subscribeAcross_namesNoCount_noProposalFreesIt() public {
        uint256 until = now_() + 3 days;
        _postOne();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        assertEq(termsV(book, lockId).posted, 0);
        _postOne();
        _postOne();
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 pid = postMint(X, 2, deal, l1(S1), until);
        _postOne();
        _pass(pid);
        book.mint(pid, r1(k1, deal)); // a minting with signers need not be the last
        assertEq(co.seatsOf(X), 2);
        assertTrue(lockV(book, lockId).paid);
    }
}
