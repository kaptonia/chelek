// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";

/// VULN, second round of the redesigned book: attacks tried on the bytes
/// of bb441ec79 and refused. Each test is the attack written out and the
/// book's refusal asserted.
contract VulnA2Probes is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    // ------------------------------------------------------------------
    // an outsider moves no proposal count, so it frees no order of its own
    // ------------------------------------------------------------------

    /// X holds no seat and is no manager. Nothing it can call moves the
    /// company's proposal count: its own bid and subscription without
    /// signers stay committed to their `until`.
    function test_outsiderMovesNoCount_itsOrdersStayCommitted() public {
        uint256 until = now_() + 3 days;
        uint256 bidId = bidAs(X, P, 3, until);
        (, uint256 lockId) = subscribeAs(X, P, 2, noSigners(), until);
        uint256 count = co.proposalCount();

        vm.startPrank(X);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(book), hex"00"), address(0), 0, noIssue(), bytes32(0));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.objectUpstream(address(co), 0, new address[](0));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.dismiss(X);
        vm.expectRevert(Chelek.NotHolder.selector);
        co.object(0);
        vm.stopPrank();
        assertEq(co.proposalCount(), count, "the count stands");

        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
    }

    // ------------------------------------------------------------------
    // the price of a sale leaves only with its seats
    // ------------------------------------------------------------------

    /// Y bids with signer S1; A sells three seats into it. Its receipt shown
    /// to `collect`, to a passed minting that carries the sale's deal and
    /// Y's signers in its note, and to another hold made for the same deal
    /// moves none of the price; only the release of A's hold pays it.
    function test_salePrice_paidByItsReleaseAlone() public {
        uint256 until = now_() + 3 days;
        uint256 bidId = bidAcrossAs(Y, P, 5, l1(S1), until);
        (bytes32 deal, uint256 freezeId, uint256 lockId) = sellAcrossAs(A, bidId, 3, until - 1);
        bytes[] memory receipt = r1(k1, deal);
        uint256 held0 = bal(address(book));

        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockId, receipt);

        // the company passes a minting whose note names the sale's deal
        uint256 pid = postMint(Z, 1, deal, l1(S1), until);
        passAndFinalize(co, pid);
        book.mint(pid, receipt); // fires the company's own act, pays nothing
        assertEq(co.seatsOf(Z), 1, "the company's own act ran");
        assertTrue(lockV(book, lockId).live, "the sale's price still stands");
        assertEq(bal(address(book)), held0, "nothing left the book");

        // C puts a seat on hold for Y under the same deal; its release pays nothing
        vm.prank(C);
        uint256 f2 = book.freeze(deal, Y, 1, l1(S1), until - 1);
        book.release(f2, receipt);
        assertTrue(lockV(book, lockId).live, "still standing");
        assertEq(bal(address(book)), held0);

        // A's hold, released, pays the lock and moves A's seats together
        uint256 outBefore = bal(OUT);
        book.release(freezeId, receipt);
        assertFalse(lockV(book, lockId).live);
        assertEq(bal(OUT) - outBefore, 3 * P);
        assertEq(co.seatsOf(Y), 4, "three from A, one from C");
        assertEq(bal(address(book)), owedAt(), "the book holds what it owes");
    }

    // ------------------------------------------------------------------
    // the account of a bid its prices come back to
    // ------------------------------------------------------------------

    /// Ten seats wanted; A takes four and lets them lapse, B takes six and
    /// is paid, C takes the four that came back and lets them lapse too.
    /// At every step the book holds exactly what it owes, the bid never
    /// wants more than ten, and at the end the payer has back what was not
    /// paid out, once.
    function test_restoredBid_account() public {
        uint256 until = now_() + 10 days;
        uint256 y0 = bal(Y);
        uint256 bidId = bidAcrossAs(Y, P, 10, l1(S1), until);
        (,, uint256 la) = sellAcrossAs(A, bidId, 4, now_() + 1 days);
        (bytes32 db, uint256 fb, uint256 lb) = sellAcrossAs(B, bidId, 6, now_() + 2 days);
        assertEq(bidV(book, bidId).seats, 0);
        assertEq(bal(address(book)), owedAt());
        book.release(fb, r1(k1, db));
        assertEq(bal(address(book)), owedAt());
        vm.warp(now_() + 1 days + 1);
        book.unlock(la);
        assertEq(bidV(book, bidId).seats, 4, "back into the bid");
        assertEq(bal(address(book)), owedAt());
        (,, uint256 lc) = sellAcrossAs(C, bidId, 4, now_() + 1 days);
        assertEq(bidV(book, bidId).seats, 0);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lb);
        vm.warp(now_() + 1 days + 1);
        book.unlock(lc);
        assertEq(bidV(book, bidId).seats, 4);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        vm.warp(until + 1);
        book.withdraw(bidId);
        assertEq(bal(address(book)), 0, "nothing left behind");
        assertEq(y0 - bal(Y), 6 * P, "the payer paid for the six it got, once");
        assertEq(co.seatsOf(Y), 6);
    }

    // ------------------------------------------------------------------
    // a minting posted before its subscription
    // ------------------------------------------------------------------

    /// The company posts a minting for the deal X's next subscription will
    /// carry (a deal is computable before its lock), then X reads the
    /// table, that minting on it, and subscribes at the count and one. The
    /// minting is the one X asked for, and it mints. A proposal posted
    /// behind it takes the place X left and leaves the minting unfireable;
    /// the money is free at the proposal after that, or at `until`.
    function test_mintingPostedBeforeItsSubscription_isTheOneAskedFor() public {
        uint256 until = now_() + 3 days;
        bytes32 deal = specDeal(block.chainid, address(book), book.lockCount() + 1);
        uint256 pid = postMint(X, 5, deal, noSigners(), until);
        (bytes32 got, uint256 lockId) = subscribeAs(X, P, 5, noSigners(), until);
        assertEq(got, deal);
        affirmAB(co, pid);
        warpPast(co, pid);
        uint256 snap = vm.snapshotState();
        book.mint(pid, noSigs());
        assertEq(co.seatsOf(X), 5);
        assertEq(bal(co.wallet()), 5 * P);
        vm.revertToState(snap);
        // the same, with a proposal posted behind the minting
        post(co, C, oneCall(address(0xBEEF), ""));
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(pid, noSigs());
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lockId);
        post(co, C, oneCall(address(0xBEEF), ""));
        book.unlock(lockId);
        assertEq(co.seatsOf(X), 0);
    }

    // ------------------------------------------------------------------
    // while the subscriber's minting stands
    // ------------------------------------------------------------------

    /// X subscribes with signer S1; its minting stands finalized. A rival
    /// proposal carrying the same note and minting to the company's own
    /// insider has passed beside it. While X's minting stands the rival
    /// pays nothing and mints nothing; X's minting pays and mints together.
    /// After it, X's public receipt does not fire the rival either: an
    /// issue the book pays is gated to the seat count it was posted
    /// against, and X's seats moved it.
    function test_rivalWithTheSameNote_paysNothingWhileTheMintingStands() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 4, l1(S1), until);
        uint256 pid = postMint(X, 4, deal, l1(S1), until);
        uint256 rival = postRaw(
            co, oneCall(address(book), noteData(deal, l1(S1), until)), 0, oneIssue(W, address(book), 100, 0)
        );
        affirmAB(co, rival);
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        bytes[] memory receipt = r1(k1, deal);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(rival, receipt);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, receipt);
        // a holder sweeps ahead: nothing of the price is there to book
        ChelekWallet wallet = ChelekWallet(co.wallet());
        vm.prank(C);
        wallet.sweep(address(tok));
        book.mint(pid, receipt);
        assertEq(co.seatsOf(X), 4);
        assertEq(bal(co.wallet()), 4 * P, "the price came with the seats");
        // the rival, fired on the same receipt now, meets the seat count it was not posted against
        vm.expectRevert(Chelek.SeatsChanged.selector);
        book.mint(rival, receipt);
        assertEq(co.seatsOf(W), 0);
        assertEq(bal(address(book)), 0);
    }

    /// A closing act that would leave X's standing minting unfireable must
    /// already stand passed on the table when X reads it: one posted after
    /// the minting is finalized has its own window to wait out, which ends
    /// no earlier than the minting's last second where both use the
    /// company's window, and every early act is held while the minting
    /// stands. (A minting posted on a longer window than the company's
    /// leaves room for such an act: the client's least-window warning of
    /// the book's document §12.)
    function test_closingActPostedAfterFinalization_cannotPreemptTheMinting() public {
        uint256 until = now_() + 3 days;
        (bytes32 deal,) = subscribeAs(X, P, 20, l1(S1), until);
        uint256 pid = postMint(X, 20, deal, l1(S1), until);
        passAndFinalize(co, pid);
        uint256 q = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xD00D)))));
        vm.prank(B);
        co.affirm(q);
        vm.prank(C);
        co.affirm(q);
        vm.prank(A);
        co.affirm(q); // every seat: still held while the minting stands
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(q);
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(pid);
        (,,, uint256 qDeadline,,,,,,,) = co.proposalOf(q);
        assertGe(qDeadline, expiry, "the closing act waits past the minting's expiry");
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 20);
    }

    function owedAt() internal view returns (uint256 sum) {
        uint256 nb = book.bidCount();
        for (uint256 i = 1; i <= nb; i++) {
            BidV memory b = bidV(book, i);
            if (b.token == address(tok)) sum += b.price * b.seats;
        }
        uint256 nl = book.lockCount();
        for (uint256 i = 1; i <= nl; i++) {
            LockV memory k = lockV(book, i);
            if (k.live && k.token == address(tok)) sum += k.amount;
        }
    }
}
