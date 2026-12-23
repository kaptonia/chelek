// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// ADV round 2: the last second on the chain of the money.
///
/// `sellAcross` gives the hold and the lock one `until` (revision s1.2.7,
/// book document s8), and the release of that hold pays that lock in the
/// same call. A buyer that first shows its receipt by a `release` in the
/// last block whose timestamp is at or before `until` (its own private
/// transaction, or a bundle placed last in that block) takes the seats and
/// pays the seller in that transaction; in the next block the lock answers
/// neither `collect` nor `unlock`. No key changes anywhere in the play.
contract AdvK2LastSecondOneChain is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    /// The bid across chains, and the seller's sale into it.
    function _sale(uint256 hold) internal returns (bytes32 deal, uint256 fid, uint256 lid, uint256 until) {
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), hold);
        approveBook(co, book, A, 5);
        uint256 t = now_();
        (deal, fid, lid) = sellAcrossAs(A, bidId, 5, OUT);
        until = t + hold;
        assertEq(freezeV(book, fid).until, until, "the hold's last second");
        assertEq(lockV(book, lid).until, until, "the lock's last second: the same");
    }

    function test_advk2_theBuyerReleasesInTheLastBlock_andTheSellerIsPaidInThatCall() public {
        uint256 xBefore = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3600);
        assertEq(tok.balanceOf(X), xBefore - 500, "the price is locked");
        // the buyer has signed and shows nobody; the last block at or before `until`
        vm.warp(until);
        vm.roll(vm.getBlockNumber() + 300);
        vm.prank(X);
        book.release(fid, r1(k1, deal)); // its own transaction, the last of the block
        assertEq(co.seatsOf(X), 5, "the seats are the buyer's");
        assertEq(co.seatsOf(A), 5, "the seller has five left of ten");
        assertEq(tok.balanceOf(OUT), 500, "and its price, in the same call");
        assertFalse(lockV(book, lid).live, "the lock is ended");
        // the next block: the lock answers neither end
        vm.warp(until + 12);
        vm.roll(vm.getBlockNumber() + 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid); // anyone
        assertEq(tok.balanceOf(X), xBefore - 500, "the buyer's price stays paid");
        assertEq(tok.balanceOf(OUT), 500, "the seller is paid once");
        assertEq(co.seatsOf(X), 5);
        assertEq(tok.balanceOf(address(book)), 0, "the book is empty");
    }

    /// The same at a hold of one second.
    function test_advk2_aHoldOfOneSecond_theLastSecondReleasePaysTheSeller() public {
        uint256 xBefore = tok.balanceOf(X);
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(1);
        vm.warp(until);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 500);
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        assertEq(co.seatsOf(X), 5);
        assertEq(tok.balanceOf(X), xBefore - 500);
        assertEq(tok.balanceOf(OUT), 500);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    /// Contrast: a receipt first shown one block before the last pays the
    /// seller at its release just the same; the seller's later `collect`
    /// finds the lock ended.
    function test_advk2_contrast_aReceiptShownEarlier_paysAtItsRelease() public {
        (bytes32 deal, uint256 fid, uint256 lid, uint256 until) = _sale(3600);
        vm.warp(until - 12);
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 500);
        vm.warp(until);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 500);
        assertEq(co.seatsOf(X), 5);
    }

    /// The minting course with the lock's `until` one second later than the
    /// note's. The subscriber fires the minting in the last block at or
    /// before the note's `until`, its receipt shown nowhere before: on the
    /// chain of the money the minting pays the subscription in that same
    /// call, so the next block, past the lock's `until`, has nothing to send
    /// back. Seats and money move together whatever margin the clients choose.
    function test_advk2_aLockOutlivingTheNoteByOneSecond_isPaidByTheMinting_andNothingGoesBack() public {
        uint256 yBefore = tok.balanceOf(Y);
        // a proposal posted this second expires where the minting's will
        uint256 lockUntil = expiryOf(co, post(co, A, oneCall(address(0x1), hex"")));
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 500, l1(S1), lockUntil);
        uint256 pid = postMint(Y, 5, deal, l1(S1), lockUntil - 1);
        passAndFinalize(co, pid);
        vm.warp(lockUntil - 1);
        vm.prank(Y);
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(Y), 5, "minted");
        assertEq(tok.balanceOf(co.wallet()), 500, "paid in the minting");
        vm.warp(lockUntil - 1 + 12);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lid);
        assertEq(yBefore - tok.balanceOf(Y), 500, "the subscriber paid for its seats");
    }

    /// Before the receipt is shown the seller holds no receipt, and the held
    /// seats move by the book alone.
    function test_advk2_theSellerHasNoMoveBeforeTheReceipt() public {
        (, uint256 fid, uint256 lid, uint256 until) = _sale(3600);
        vm.warp(until);
        vm.startPrank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(Y, 10); // the five held cannot leave
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lid);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        vm.stopPrank();
    }
}

/// The same on two chains, as book document s9 walks a transfer: the buyer
/// lets the hold on the other chain lapse (it shows the receipt nowhere
/// before), and in the last block of the chain of the money releases the
/// hold there, which pays the seller in that call. The seller ends with its
/// seats on chain 10, three fewer on chain 1, and the price.
contract AdvK2LastSecondTwoChains is AcrossBase {
    uint256 internal constant CH_A = 1;
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    ChelekCopies internal copies;

    function setUp() public {
        setUpAcross();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("the company, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("the company, chain 10")));
        bookA = ChelekBook(bookLogic.open(address(coA)));
        bookB = ChelekBook(bookLogic.open(address(coB)));
        Chelek[2] memory both = [coA, coB];
        uint256[2] memory chains = [CH_A, CH_B];
        for (uint256 i = 0; i < 2; i++) {
            vm.chainId(chains[i]);
            bind(both[i], A, FA);
            bind(both[i], B, FB);
            bind(both[i], C, FC);
            admit(both[i], X);
        }
        // each copy records the other, by a structural proposal of its own
        vm.chainId(CH_A);
        _unanimous(coA, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_B, address(coB)))));
        vm.chainId(CH_B);
        _unanimous(coB, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (CH_A, address(coA)))));
        give(tok, X, address(bookA), 1e24);
        vm.chainId(CH_A);
        assertEq(copies.copyOf(address(coA), CH_B), address(coB));
        assertEq(copies.copyOf(address(coB), CH_A), address(coA));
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

    function test_advk2_twoChains_theLastSecondReleaseOnTheChainOfTheMoney_paysTheSeller() public {
        uint256 xBefore = tok.balanceOf(X);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        approveBook(coA, bookA, A, 3);
        vm.prank(A);
        (bytes32 deal, uint256 fA, uint256 lockA) = bookA.sellAcross(bidId, 3, OUT, untilOfBid(bookA, bidId));
        uint256 untilA = now_() + 2 * WINDOW;
        uint256 untilB = now_() + WINDOW; // earlier, as the client asks
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        uint256 fB = bookB.freeze(deal, X, 3, l1(S1), untilB);
        // every check of step 3 passes; the buyer signs and shows nothing on chain 10
        vm.warp(untilB + 1);
        bookB.thaw(fB);
        assertEq(coB.seatsOf(A), 10, "chain 10: the seller's seats are back");
        // chain 1, the last block at or before its `until`
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.prank(X);
        bookA.release(fA, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 300, "paid in the release");
        vm.warp(untilA + 12);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockA, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.unlock(lockA);
        assertEq(coA.seatsOf(X), 3, "chain 1: the buyer holds three");
        assertEq(coA.seatsOf(A), 7, "chain 1: the seller sold three");
        assertEq(tok.balanceOf(X), xBefore - 300, "the buyer paid the price");
        assertEq(tok.balanceOf(OUT), 300, "the seller was paid the price");
        assertEq(tok.balanceOf(address(bookA)), 0);
    }
}
