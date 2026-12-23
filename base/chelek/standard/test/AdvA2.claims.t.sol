// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {IChelekWallet} from "../src/interfaces.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose administrator stops transfers to an address it names.
contract StopTok is MockERC20 {
    mapping(address => bool) public stopped;

    function stop(address a, bool on) external {
        stopped[a] = on;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!stopped[to], "stopped");
        _move(msg.sender, to, value);
        return true;
    }
}

/// ADV, audit round two: the book document's sentences taken as targets.
contract AdvA2Claims is R0Base {
    uint256 internal constant P = 1e18;
    address internal INSIDER = address(0x1D1D);

    function setUp() public {
        setUpR0();
    }

    function _expiry(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _deadline(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }

    function _spend(Chelek c, address to, uint256 amount) internal view returns (Chelek.Call[] memory) {
        return oneCall(c.wallet(), abi.encodeCall(IChelekWallet.pay, (address(tok), to, amount)));
    }

    // ------------------------------------------------------------------
    // §8 With no signers: "No act passed while the subscription stood runs
    // behind its minting, a spend of the price just paid among such."
    // ------------------------------------------------------------------

    /// A spend posted before the subscription (so on the table the
    /// subscriber read) passes while the subscription stands, cannot run
    /// then (the wallet is empty), and runs right behind the minting,
    /// carrying off the price just paid. The sentence holds for acts posted
    /// after the subscription, not for acts passed after it.
    function test_T2_spendReadOnTheTable_passesWhileTheSubscriptionStands_runsBehindTheMinting() public {
        uint256 t0 = now_();
        assertEq(bal(co.wallet()), 0);
        uint256 spend = post(co, A, _spend(co, INSIDER, P)); // pending, read by the subscriber
        vm.warp(t0 + 600);
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, noSigners(), t0 + 10 days); // posted = count + 1
        assertEq(termsV(book, lockId).posted, co.proposalCount() + 1);
        uint256 minting = postMint(X, 1, deal, noSigners(), t0 + 10 days);
        affirmAB(co, minting);
        // the spend passes while the subscription stands; it cannot run yet
        vm.warp(_deadline(co, spend));
        vm.expectRevert();
        co.executeProposal(spend);
        // the minting: seats and price in one call
        vm.warp(_deadline(co, minting));
        co.finalize(minting);
        book.mint(minting, noSigs());
        assertEq(co.seatsOf(X), 1);
        assertEq(bal(co.wallet()), P);
        // the act passed while the subscription stood runs behind the minting
        assertLe(now_(), _expiry(co, spend));
        co.executeProposal(spend);
        assertEq(bal(INSIDER), P, "the price just paid left by an act passed while the subscription stood");
        assertEq(bal(co.wallet()), 0);
    }

    // ------------------------------------------------------------------
    // Anyone finalizes a passed issue of the company; an issue that names
    // no deal holds no subscription's payment back.
    // ------------------------------------------------------------------

    /// The minting on the chain of the money was objected to while the
    /// receipt fired it on the other chain. A passed priced issue of the
    /// company, which the company never finalized, is finalized by a
    /// stranger in the block the receipt is first shown: it stands, and it
    /// names no deal, so the company's `collect` pays before the
    /// subscription's `until`, and nothing is left to return after it.
    function test_T3_strangerFinalizesAPassedPricedIssue_collectStillPaysBeforeTheUntil() public {
        uint256 t0 = now_();
        // a priced issue to W, passed by A and B, on a double window; W never fires it
        vm.prank(A);
        uint256 q = co.propose(2 * WINDOW, noCalls(), address(tok), 0, oneIssue(W, W, 1, 5), keccak256("priced"));
        affirmAB(co, q);
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, l1(S1), t0 + 3 * WINDOW);
        uint256 pA = postMint(X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        uint256 pB = postMintAt(co2, book2, X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        // a holder objects to the minting on the chain of the money; the other chain's passes
        vm.prank(C);
        co.object(pA);
        passAndFinalize(co2, pB);
        assertEq(co.standing(), 0);
        // the receipt is first shown on the other chain at the priced issue's deadline,
        // and in the same block a stranger finalizes that issue ahead of the company's collect
        vm.warp(_deadline(co, q));
        assertEq(now_(), t0 + 2 * WINDOW);
        book2.mint(pB, r1(k1, deal));
        assertEq(co2.seatsOf(X), 1);
        vm.prank(T);
        co.finalize(q);
        assertEq(co.standing(), q + 1);
        assertLt(now_(), lockV(book, lockId).until);
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + P, "the company has the price, the subscriber its seats on the other chain");
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.standing(), q + 1);
        vm.warp(lockV(book, lockId).until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
    }

    // ------------------------------------------------------------------
    // §12 token stops: "whoever can stop the token's transfers there, the
    // buying side or the selling, stops the whole release or the whole
    // minting" -- for a subscription the selling side then collects.
    // ------------------------------------------------------------------

    /// The subscriber pays in a token whose administrator sides with the
    /// company. Transfers to the wallet are stopped while the minting
    /// stands on the chain of the money; the receipt fires the other chain;
    /// once the minting there has expired the token moves again and the
    /// company takes the price by `collect`: the subscriber paid the whole
    /// price and holds seats on the other chain alone.
    function test_T6_sellingSideStopsTheToken_mintingLapses_collectTakesThePrice() public {
        StopTok st = new StopTok();
        give(MockERC20(address(st)), X, 1e30);
        uint256 t0 = now_();
        vm.prank(X);
        (bytes32 deal, uint256 lockId) =
            book.subscribeAcross(address(st), P, 1, X, l1(S1), t0 + 3 * WINDOW);
        uint256 pA = postMint(X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        uint256 pB = postMintAt(co2, book2, X, 1, deal, l1(S1), t0 + 2 * WINDOW - 600);
        passAndFinalize(co, pA);
        passAndFinalize(co2, pB);
        assertEq(co.standing(), pA + 1);
        // the subscriber signs as the document says; the token is stopped toward the wallet
        st.stop(co.wallet(), true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.mint(pA, r1(k1, deal));
        book2.mint(pB, r1(k1, deal));
        assertEq(co2.seatsOf(X), 1);
        // the minting on the chain of the money expires; the token moves again
        vm.warp(_expiry(co, pA) + 1);
        st.stop(co.wallet(), false);
        assertEq(co.standing(), 0);
        book.collect(lockId, r1(k1, deal));
        assertEq(st.balanceOf(co.wallet()), P);
        assertEq(co.seatsOf(X), 0, "no seats on the chain of the money");
    }

    // ------------------------------------------------------------------
    // §4: "the company's next proposal then mints it ... and nothing else
    // does" -- a proposal slipped in ahead of the subscription.
    // ------------------------------------------------------------------

    /// A holder posts an act the subscriber did not read in the block ahead
    /// of its subscription. The subscription lands (its count is the read
    /// one and one), no proposal can mint it (the act is the last posted and
    /// is no minting, and the minting posted after it is past the count),
    /// and the act never runs behind a minting. The money waits for the
    /// next proposal, which frees it.
    function test_unreadActAhead_subscriptionLands_neverMinted_freedByTheNext() public {
        uint256 read = co.proposalCount();
        uint256 act = post(co, A, _spend(co, INSIDER, P)); // ahead, unread
        (bytes32 deal, uint256 lockId) = subscribeAsP(X, P, 1, now_() + 10 days, read + 1);
        uint256 minting = postMint(X, 1, deal, noSigners(), now_() + 10 days);
        passAndFinalize(co, minting);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(minting, noSigs());
        assertTrue(lockV(book, lockId).live);
        // the minting itself was the proposal past the count: free at once
        book.unlock(lockId);
        assertFalse(lockV(book, lockId).live);
        act; // the unread act never met a minting
    }

    /// The same with nothing posted after the slipped act: the money waits
    /// for the subscriber's own term or for any further proposal.
    function test_unreadActAhead_noMintingPosted_moneyWaitsForTheNextProposal() public {
        uint256 read = co.proposalCount();
        post(co, A, _spend(co, INSIDER, P));
        (, uint256 lockId) = subscribeAsP(X, P, 1, now_() + 10 days, read + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        post(co, B, _spend(co, INSIDER, 1));
        book.unlock(lockId);
    }

    // ------------------------------------------------------------------
    // The term (§3, §4, §13 item 4): no entry returns money before until.
    // ------------------------------------------------------------------

    /// Four orders, none touched by a proposal: through each `until` no
    /// anyone-entry, by any caller, moves a wei of the book's balance; from
    /// the next second one call each returns the money to the payer's
    /// current key.
    function testFuzz_term_nothingLeavesBeforeUntil(uint256 dt, uint8 who) public {
        uint256 t0 = now_();
        uint256 until = t0 + 1 days;
        dt = bound(dt, 0, 1 days);
        address caller = [T, A, X, Y, Z, W][who % 6];
        uint256 b1 = bidAs(X, P, 2, until);
        uint256 b2 = bidAcrossAs(Y, P, 2, l1(S1), until);
        (bytes32 d3, uint256 l3) = subscribeAs(Z, P, 2, l1(S2), until);
        (bytes32 d4, uint256 l4) = subscribeAs(W, P, 2, noSigners(), until);
        (bytes32 d5,, uint256 l5) = sellAcrossAs(C, b2, 1, until); // a sale lock
        uint256 inBook = bal(address(book));
        assertEq(inBook, 8 * P);
        vm.warp(t0 + dt);
        vm.startPrank(caller);
        try book.withdraw(b1) {} catch {}
        try book.withdraw(b2) {} catch {}
        try book.unlock(l3) {} catch {}
        try book.unlock(l4) {} catch {}
        try book.unlock(l5) {} catch {}
        try book.collect(l3, noSigs()) {} catch {}
        try book.collect(l4, noSigs()) {} catch {}
        try book.collect(l5, r1(k1, d5)) {} catch {}
        try book.collect(l4, r1(k2, d4)) {} catch {}
        d3;
        vm.stopPrank();
        assertEq(bal(address(book)), inBook, "money left before until");
        vm.warp(until + 1);
        uint256 x0 = bal(X);
        uint256 y0 = bal(Y);
        uint256 z0 = bal(Z);
        uint256 w0 = bal(W);
        vm.startPrank(caller);
        book.withdraw(b1);
        book.unlock(l5); // the bid's own time is over: to the payer
        book.withdraw(b2);
        book.unlock(l3);
        book.unlock(l4);
        vm.stopPrank();
        assertEq(bal(X), x0 + 2 * P);
        assertEq(bal(Y), y0 + 2 * P);
        assertEq(bal(Z), z0 + 2 * P);
        assertEq(bal(W), w0 + 2 * P);
        assertEq(bal(address(book)), 0);
    }

    // ------------------------------------------------------------------
    // §8 The last seconds, on two chains.
    // ------------------------------------------------------------------

    /// The note on the chain of the money lasts to its proposal's expiry,
    /// the other chain's note ends earlier, and the subscription lasts past
    /// the expiry. A receipt first shown at the other chain's last second
    /// is carried to the chain of the money and mints there, in the last
    /// second of the proposal; the second after, the minting is gone and
    /// `collect` pays (the company's road back) until the subscription's own
    /// last second.
    function test_lastSeconds_receiptAtTheOtherChainsLastSecond_carriedInTime() public {
        uint256 t0 = now_();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, l1(S1), t0 + 3 * WINDOW);
        uint256 pA = postMint(X, 1, deal, l1(S1), t0 + 2 * WINDOW); // = the proposal's expiry
        uint256 pB = postMintAt(co2, book2, X, 1, deal, l1(S1), t0 + 2 * WINDOW - 600);
        passAndFinalize(co, pA);
        passAndFinalize(co2, pB);
        assertEq(_expiry(co, pA), t0 + 2 * WINDOW);
        vm.warp(t0 + 2 * WINDOW - 600);
        book2.mint(pB, r1(k1, deal));
        vm.warp(t0 + 2 * WINDOW); // the last second on the chain of the money
        book.mint(pA, r1(k1, deal));
        assertEq(co.seatsOf(X), 1);
        assertEq(co2.seatsOf(X), 1);
        assertTrue(lockV(book, lockId).paid);
    }

    function test_lastSeconds_theSecondAfterTheExpiry_collectPays_mintingGone() public {
        uint256 t0 = now_();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, l1(S1), t0 + 3 * WINDOW);
        uint256 pA = postMint(X, 1, deal, l1(S1), t0 + 2 * WINDOW);
        passAndFinalize(co, pA);
        vm.warp(t0 + 2 * WINDOW + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.mint(pA, r1(k1, deal));
        assertEq(co.standing(), 0);
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), P);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // Concept volume: "A table that posts anything else leaves such a
    // subscription void and its money free."
    // ------------------------------------------------------------------

    /// The table's next proposal is something else: the subscription is
    /// void (no minting can fire it) but its money is not yet free; it is
    /// free from the proposal after.
    function test_T9_anotherProposalNext_voidButNotYetFree_freeFromTheOneAfter() public {
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 1, noSigners(), now_() + 10 days);
        post(co, A, oneCall(address(0xBEEF), "")); // the table posts something else
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        uint256 m = postMint(X, 1, deal, noSigners(), now_() + 10 days);
        passAndFinalize(co, m);
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(m, noSigs());
        book.unlock(lockId); // free from the proposal after
        assertFalse(lockV(book, lockId).live);
    }
}
