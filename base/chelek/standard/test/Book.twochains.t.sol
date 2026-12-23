// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// The play of revision s1.2.8 on two local chains, in one simulation: the
/// company stands as two copies whose charters name chain 1 (where the
/// money is) and chain 10, each with its own book, the two recorded as each
/// other's copy at the copies book. `vm.chainId` switches between them, so
/// that each copy is founded, proposes and names its deals under its own
/// chain id. A transfer and an issue walked whole, and the limits of s1.2.9
/// asserted as written: a receipt signed over an objection on the paying
/// chain still pays; a receipt brought to one chain is carried by the
/// other side to the paying chain; a receipt never brought there lets the
/// money go back while the seats elsewhere have moved.
contract BookTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1; // the paying chain
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross(); // the fixture's own company is not used here
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("the company, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("the company, chain 10")));
        assertTrue(address(coA) != address(coB));
        bookA = ChelekBook(bookLogic.open(address(coA)));
        bookB = ChelekBook(bookLogic.open(address(coB)));
        Chelek[2] memory both = [coA, coB];
        uint256[2] memory chains = [CH_A, CH_B];
        for (uint256 i = 0; i < 2; i++) {
            vm.chainId(chains[i]);
            bind(both[i], A, FA);
            bind(both[i], B, FB);
            bind(both[i], C, FC);
            admit(both[i], X); // the buyer binds at every copy first
        }
        // each copy records the other, by a structural proposal of its own
        vm.chainId(CH_A);
        _unanimous(coA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(coB)))));
        vm.chainId(CH_B);
        _unanimous(coB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(coA)))));
        // the money is on chain 1
        give(tok, X, address(bookA), 1e24);
        vm.chainId(CH_A);
    }

    function _unanimous(Chelek c, Chelek.Call[] memory calls) internal {
        uint256 id = post(c, A, calls);
        (,, bool structural,,,,,,,,) = c.proposalOf(id);
        assertTrue(structural);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        vm.prank(C);
        c.affirm(id);
        c.executeProposal(id);
    }

    function _onA() internal {
        vm.chainId(CH_A);
    }

    function _onB() internal {
        vm.chainId(CH_B);
    }

    /// The reading of the copies book: the two are copies of each other.
    function _copiesAligned() internal view {
        assertEq(copies.copyOf(address(coA), CH_B), address(coB));
        assertEq(copies.copyOf(address(coB), CH_A), address(coA));
    }

    // ---- a transfer ----

    /// Steps 1 and 2: the sale on the paying chain, the hold on the other.
    function _transferUpToTheReceipt()
        internal
        returns (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB, uint256 untilA, uint256 untilB)
    {
        _copiesAligned();
        _onA();
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        approveBook(coA, bookA, A, 3);
        vm.prank(A);
        (deal, fA, lockA) = bookA.sellAcross(bidId, 3, OUT, untilOfBid(bookA, bidId));
        assertEq(deal, specDeal(CH_A, address(bookA), lockA));
        untilA = now_() + 2 * WINDOW;
        untilB = now_() + WINDOW; // earlier, leaving time to carry the receipt
        _onB();
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        fB = bookB.freeze(deal, X, 3, l1(S1), untilB);
        // step 3: the buyer's client reads every copy before it signs
        FreezeV memory hb = freezeV(bookB, fB);
        assertEq(hb.seller, A);
        assertEq(hb.to, X);
        assertEq(hb.seats, 3);
        assertEq(hb.deal, deal);
        assertEq(hb.signers[0], S1);
        assertLt(hb.until, untilA);
        (uint256 heldB,) = coB.heldSeats(A, address(bookB));
        assertEq(heldB, 3);
        FreezeV memory ha = freezeV(bookA, fA);
        assertEq(ha.deal, deal);
        assertEq(ha.to, X);
        LockV memory k = lockV(bookA, lockA);
        assertEq(k.amount, 300);
        assertEq(k.payee, OUT);
        assertEq(k.until, untilA);
        (uint256 heldA,) = coA.heldSeats(A, address(bookA));
        assertEq(heldA, 3);
    }

    function test_aTransfer_walkedWhole() public {
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB,,) = _transferUpToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        // step 4: anyone carries the receipt to every chain
        _onB();
        bookB.release(fB, receipt);
        _onA();
        bookA.release(fA, receipt); // on the chain of the money the release pays the lock
        assertEq(tok.balanceOf(OUT), 300, "paid in the release");
        assertFalse(lockV(bookA, lockA).live);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(coB.seatsOf(X), 3);
        assertEq(coA.seatsOf(A), 7);
        assertEq(coB.seatsOf(A), 7);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(tok.balanceOf(address(bookA)), 0);
        assertEq(coA.seatsOf(address(bookA)) + coB.seatsOf(address(bookB)), 0);
    }

    function test_aTransfer_withoutAReceipt_thawsAndUnlocks() public {
        (, uint256 fA, uint256 lockA, uint256 fB, uint256 untilA, uint256 untilB) = _transferUpToTheReceipt();
        uint256 x0 = tok.balanceOf(X);
        vm.warp(untilB + 1);
        _onB();
        bookB.thaw(fB);
        vm.warp(untilA + 1);
        _onA();
        bookA.thaw(fA);
        bookA.unlock(lockA);
        assertEq(tok.balanceOf(X), x0 + 300);
        assertEq(coA.seatsOf(A), 10);
        assertEq(coB.seatsOf(A), 10);
        assertEq(coA.seatsOf(X) + coB.seatsOf(X), 0);
    }

    /// The receiver brings the receipt to one chain alone; the seller reads
    /// it there and carries the same bytes to the paying chain.
    function test_aReceiptBroughtToOneChain_isCarriedToThePayingChainByTheOtherSide() public {
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB,,) = _transferUpToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        _onB();
        vm.prank(X);
        bookB.release(fB, receipt);
        assertEq(coB.seatsOf(X), 3);
        // the seller, having read the receipt on chain 10, carries it to the
        // release on the paying chain: `collect` pays a sale's lock nothing
        _onA();
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockA, receipt);
        assertEq(tok.balanceOf(OUT), 0);
        vm.prank(A);
        bookA.release(fA, receipt);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(coA.seatsOf(X), 3);
        assertFalse(lockV(bookA, lockA).live);
    }

    /// s1.2.9: nobody brings the receipt to the paying chain inside its
    /// window: the money goes back, while the seats on the other chain have
    /// moved on the same receipt.
    function test_aReceiptNeverBroughtToThePayingChain_theMoneyGoesBack_theSeatsElsewhereHaveMoved() public {
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB,, uint256 untilB) = _transferUpToTheReceipt();
        _onB();
        bookB.release(fB, r1(k1, deal));
        uint256 x0 = tok.balanceOf(X);
        vm.warp(lockV(bookA, lockA).until + 1);
        _onA();
        bookA.unlock(lockA);
        bookA.thaw(fA);
        assertEq(tok.balanceOf(X), x0 + 300, "the buyer has its money back");
        assertEq(tok.balanceOf(OUT), 0, "the seller is not paid");
        assertEq(coB.seatsOf(X), 3, "and the buyer holds the seats on chain 10");
        assertEq(coA.seatsOf(X), 0);
        assertLt(untilB, lockV(bookA, lockA).until);
    }

    // ---- an issue ----

    /// Steps 1 to 3: the subscription on the paying chain, the same minting
    /// posted on every chain, passed and finalized.
    function _issueUpToTheReceipt(bool objectOnA)
        internal
        returns (bytes32 deal, uint256 lockId, uint256 pA, uint256 pB, uint256 untilA, uint256 untilNote)
    {
        _copiesAligned();
        _onA();
        untilA = now_() + 4 * WINDOW;
        untilNote = now_() + 3 * WINDOW;
        vm.prank(X);
        (deal, lockId) = bookA.subscribeAcross(address(tok), 500, 1, X, l1(S1), untilA);
        assertEq(lockV(bookA, lockId).payee, coA.wallet());
        pA = postMintAt(coA, bookA, A, X, 2, deal, l1(S1), untilNote);
        _onB();
        pB = postMintAt(coB, bookB, A, X, 2, deal, l1(S1), untilNote);
        // the holders check the lock on the paying chain and pass both
        _onA();
        if (objectOnA) {
            vm.prank(C);
            coA.object(pA);
        } else {
            vm.prank(A);
            coA.affirm(pA);
            vm.prank(B);
            coA.affirm(pA);
        }
        vm.prank(A);
        coB.affirm(pB);
        vm.prank(B);
        coB.affirm(pB);
        warpPast(coB, pB);
        _onB();
        coB.finalize(pB);
        if (!objectOnA) {
            _onA();
            coA.finalize(pA);
        }
        // step 4: the subscriber's client reads every chain
        assertEq(coB.standing(), pB + 1);
        assertEq(keccak256(abi.encode(coB.callsOf(pB))), keccak256(abi.encode(oneCall(address(bookB), noteData(deal, l1(S1), untilNote)))));
        Chelek.Issue[] memory ib = coB.issueOf(pB);
        assertEq(ib[0].holder, X);
        assertEq(ib[0].seats, 2);
        assertEq(ib[0].payer, address(bookB));
        assertEq(ib[0].amount, 0);
        if (!objectOnA) {
            assertEq(coA.standing(), pA + 1);
            Chelek.Issue[] memory ia = coA.issueOf(pA);
            assertEq(keccak256(abi.encode(ia[0].holder, ia[0].seats)), keccak256(abi.encode(ib[0].holder, ib[0].seats)));
        }
    }

    function test_anIssue_walkedWhole() public {
        (bytes32 deal, uint256 lockId, uint256 pA, uint256 pB,,) = _issueUpToTheReceipt(false);
        bytes[] memory receipt = r1(k1, deal);
        _onB();
        bookB.mint(pB, receipt);
        _onA();
        bookA.mint(pA, receipt); // pays the subscription in the same call
        assertFalse(lockV(bookA, lockId).live);
        assertEq(coA.seatsOf(X), 2);
        assertEq(coB.seatsOf(X), 2);
        assertEq(coA.seatCount(), 22);
        assertEq(coB.seatCount(), 22);
        assertEq(tok.balanceOf(coA.wallet()), 500);
        assertEq(tok.balanceOf(address(bookA)), 0);
    }

    function test_anIssue_withoutAReceipt_lapsesAndUnlocks() public {
        (, uint256 lockId, uint256 pA, uint256 pB, uint256 untilA,) = _issueUpToTheReceipt(false);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(untilA + 1);
        _onA();
        bookA.unlock(lockId);
        assertEq(tok.balanceOf(X), x0 + 500);
        assertEq(coA.standing() + coB.standing(), 0, "both mintings lapsed");
        vm.expectRevert(Chelek.AfterExpiry.selector);
        coA.executeProposal(pA);
        _onB();
        vm.expectRevert(Chelek.AfterExpiry.selector);
        coB.executeProposal(pB);
    }

    /// s1.2.9: the paying chain's proposal is objected to and the subscriber
    /// signs regardless: the money is paid, and the paying chain mints nothing.
    function test_anObjectionOnThePayingChain_andAReceiptSignedAnyway_stillPays() public {
        (bytes32 deal, uint256 lockId, uint256 pA, uint256 pB,,) = _issueUpToTheReceipt(true);
        bytes[] memory receipt = r1(k1, deal);
        _onB();
        bookB.mint(pB, receipt);
        _onA();
        vm.expectRevert(Chelek.NotPending.selector);
        bookA.mint(pA, receipt);
        bookA.collect(lockId, receipt);
        assertEq(tok.balanceOf(coA.wallet()), 500, "the money is paid");
        assertEq(coA.seatsOf(X), 0, "no seat on the paying chain");
        assertEq(coB.seatsOf(X), 2);
    }

    /// Every chain minted on the receipt: on the paying chain the minting paid
    /// the subscription in its own call, so nothing is left to lapse or return.
    function test_anIssueMintedEverywhere_isPaidByThePayingChainsMinting_andNothingReturns() public {
        (bytes32 deal, uint256 lockId, uint256 pA, uint256 pB, uint256 untilA,) = _issueUpToTheReceipt(false);
        bytes[] memory receipt = r1(k1, deal);
        _onB();
        bookB.mint(pB, receipt);
        _onA();
        bookA.mint(pA, receipt);
        uint256 x0 = tok.balanceOf(X);
        assertEq(tok.balanceOf(coA.wallet()), 500);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockId, receipt);
        vm.warp(untilA + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.unlock(lockId);
        assertEq(tok.balanceOf(X), x0);
        assertEq(tok.balanceOf(coA.wallet()), 500);
        assertEq(coA.seatsOf(X), 2);
        assertEq(coB.seatsOf(X), 2);
    }

    /// A deal names its chain: the same lock number on the other copy's book is another deal.
    function test_eachCopysBook_namesItsOwnDeals() public {
        _onA();
        vm.prank(X);
        (bytes32 dA,) = bookA.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 60);
        _onB();
        give(tok, X, address(bookB), 10);
        vm.prank(X);
        (bytes32 dB,) = bookB.subscribeAcross(address(tok), 1, 1, X, l1(S1), now_() + 60);
        assertEq(dA, specDeal(CH_A, address(bookA), 1));
        assertEq(dB, specDeal(CH_B, address(bookB), 1));
        assertTrue(dA != dB);
    }
}
