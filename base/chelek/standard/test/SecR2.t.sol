// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, second round of the revision of 2026-12-12 (snapshot 1eda2cf96).
///
/// SecR2LastSecond: on the chain of the money a transfer's hold and its lock
/// share one `until`, and the release of a hold `sellAcross` made pays its
/// lock in the same call. A buyer that shows its receipt first in the block
/// of that last second, by `release` alone, takes the seats there and pays
/// the seller in that call; the lock is then ended, and neither `collect`
/// nor `unlock` moves its money again. `collect` never pays such a lock:
/// a receipt shown first on the other chain leaves the seller nothing to
/// take on the chain of the money but what the release pays.
///
/// SecR2Lists: the one numbering of lists, each record reading its own, and
/// each buyer's receipt opening that buyer's lock or hold alone.
///
/// SecR2Answers: the company and the book read an answer of the succession
/// book as a key only where it is 32 bytes long.
contract SecR2LastSecond is AcrossBase {
    uint256 internal constant CH_A = 1; // the chain of the money
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;

    function setUp() public {
        setUpAcross();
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
            admit(both[i], X); // the buyer binds at every copy first
        }
        give(tok, X, address(bookA), 1e24);
        vm.chainId(CH_A);
    }

    /// Steps 1 and 2 of the transfer (docs/chelek-book-v1.md s9) done as
    /// written: X bids across chains on A, 100 a seat for three, its own
    /// key the signer, `hold` two windows; A sells three into it on A, paid
    /// to OUT, and puts three on hold for X on B under the same deal and
    /// signers, its `until` a window earlier.
    function _upToTheReceipt() internal returns (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB) {
        vm.chainId(CH_A);
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 3, X, l1(S1), vm.getBlockTimestamp() + 2 * WINDOW);
        approveBook(coA, bookA, A, 3);
        vm.prank(A);
        (deal, fA, lockA) = bookA.sellAcross(bidId, 3, OUT, untilOfBid(bookA, bidId));
        vm.chainId(CH_B);
        approveBook(coB, bookB, A, 3);
        vm.prank(A);
        fB = bookB.freeze(deal, X, 3, l1(S1), now_() + WINDOW);
        vm.chainId(CH_A);
        // on the chain of the money the hold and the lock end at one second
        assertEq(freezeV(bookA, fA).until, lockV(bookA, lockA).until);
        assertEq(lockV(bookA, lockA).until, now_() + 2 * WINDOW);
    }

    /// X signs its receipt and shows it nowhere; B's hold runs out and is
    /// thawed. In the block whose timestamp is A's last second, X's own
    /// transaction (sent past the public mempool) releases A's hold: the
    /// same call pays the 300 to the seller's OUT. In the next block the
    /// lock is ended: `collect` and `unlock` both answer `NotLive`, and X's
    /// money does not come back.
    function test_sec2_aBuyerReleasingAtTheLastSecond_paysTheSellerInThatCall_twoChains() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB) = _upToTheReceipt();
        assertEq(tok.balanceOf(X), x0 - 300);
        bytes[] memory receipt = r1(k1, deal); // X's alone, kept to itself
        uint256 untilA = lockV(bookA, lockA).until;
        // B: the hold's last second passes with no receipt shown; anyone thaws
        vm.chainId(CH_B);
        vm.warp(freezeV(bookB, fB).until + 1);
        bookB.thaw(fB);
        // A: the block of the last second carries X's release, and nothing before it showed the receipt
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.expectEmit(true, true, false, true, address(bookA));
        emit Collected(lockA, deal);
        vm.prank(X);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300, "the seller is paid in the release");
        assertFalse(lockV(bookA, lockA).live, "the lock is ended");
        assertFalse(freezeV(bookA, fA).live, "the hold is ended");
        // the next slot: the lock answers neither end
        vm.warp(untilA + 12);
        vm.roll(vm.getBlockNumber() + 1);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockA, receipt);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.unlock(lockA);
        assertEq(tok.balanceOf(X), x0 - 300, "the buyer's money stays paid");
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(tok.balanceOf(address(bookA)), 0);
        assertEq(coA.seatsOf(X), 3);
        assertEq(coA.seatsOf(A), 7);
        // B: the hold lapsed and the seats there stayed the seller's
        vm.chainId(CH_B);
        assertEq(coB.seatsOf(X), 0);
        assertEq(coB.seatsOf(A), 10);
    }

    /// The same at a company that stands on one chain.
    function test_sec2_aBuyerReleasingAtTheLastSecond_paysTheSellerInThatCall_oneChain() public {
        // the fixture's own company `co` and its book stand on the chain of the simulation
        approveBook(co, book, A, 2);
        uint256 x0 = tok.balanceOf(X);
        uint256 bidId = bidAcrossAs(X, 50, 2, l1(S1), WINDOW);
        (bytes32 deal, uint256 freezeId, uint256 lockId) = sellAcrossAs(A, bidId, 2, OUT);
        uint256 until = lockV(book, lockId).until;
        vm.warp(until);
        vm.prank(X);
        book.release(freezeId, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 100, "paid in the release");
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lockId, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lockId);
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(A), 8);
        assertEq(tok.balanceOf(X), x0 - 100);
        assertEq(tok.balanceOf(OUT), 100);
        assertEq(tok.balanceOf(address(book)), 0);
    }

    /// In the last second the receipt ends the deal on the chain of the
    /// money by the release alone: it moves the seats and pays the lock (a
    /// `collect` after it answers `NotLive`); a `collect` before it is
    /// refused and moves nothing, and the release then pays and moves; from
    /// the next second neither `release` nor `collect` answers.
    function test_sec2_atTheLastSecond_theReleaseAloneEndsTheDeal_andTheNextSecondNeither() public {
        (bytes32 deal, uint256 fA, uint256 lockA,) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        uint256 untilA = lockV(bookA, lockA).until;
        uint256 snap = vm.snapshotState();
        vm.warp(untilA);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockA, receipt);
        assertEq(tok.balanceOf(OUT), 300);
        vm.revertToState(snap);
        vm.warp(untilA);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockA, receipt);
        assertEq(tok.balanceOf(OUT), 0);
        assertEq(tok.balanceOf(address(bookA)), 300);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(tok.balanceOf(address(bookA)), 0);
        vm.revertToState(snap);
        vm.warp(untilA + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookA.release(fA, receipt);
        vm.expectRevert(ChelekBook.TooLate.selector);
        bookA.collect(lockA, receipt);
    }

    /// A receipt shown on the other chain first, inside B's earlier
    /// `until`, is public a window before A's last second: the seller's
    /// `collect` on A in that time is refused, and the seller is paid only
    /// by a release on A, which moves the seats with the price; where none
    /// comes before A's `until`, both go back.
    function test_sec2_aReceiptShownOnBFirst_paysTheSellerOnAOnlyWithTheSeats() public {
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        vm.chainId(CH_B);
        vm.warp(freezeV(bookB, fB).until);
        bookB.release(fB, receipt);
        vm.chainId(CH_A);
        vm.warp(now_() + 60);
        vm.prank(A);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockA, receipt);
        assertEq(tok.balanceOf(OUT), 0);
        uint256 snap = vm.snapshotState();
        vm.warp(lockV(bookA, lockA).until);
        vm.prank(A);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        vm.revertToState(snap);
        uint256 x0 = tok.balanceOf(X);
        vm.warp(lockV(bookA, lockA).until + 1);
        bookA.thaw(fA);
        bookA.unlock(lockA);
        assertEq(coA.seatsOf(A), 10);
        assertEq(tok.balanceOf(X), x0 + 300);
        assertEq(tok.balanceOf(OUT), 0);
    }
}

contract SecR2Lists is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _eq(address[] memory a, address[] memory b) internal pure {
        require(a.length == b.length, "length");
        for (uint256 i = 0; i < a.length; i++) {
            require(a[i] == b[i], "member");
        }
    }

    /// One numbering serves every list the book writes; each record reads
    /// its own list back, and each buyer's receipt opens that buyer's lock
    /// or hold alone.
    function test_sec2_theListsNeverCross() public {
        (bytes32 dealS, uint256 lockS) = subscribeAs(X, 10, l1(S1), now_() + 5 * WINDOW);
        (bytes32 dealZ, uint256 lockZ) = subscribeAs(Z, 4, 5, l2(S3, S1), now_() + 5 * WINDOW);
        uint256 bidY = bidAcrossAs(Y, 5, 5, l1(S2), 5 * WINDOW);
        approveBook(co, book, A, 4);
        (bytes32 dealY, uint256 fY, uint256 lockY) = sellAcrossAs(A, bidY, 2, OUT);
        uint256 f = freezeAs(A, dealS, X, 2, l1(S3), now_() + WINDOW);
        _eq(lockV(book, lockS).signers, l1(S1));
        _eq(lockV(book, lockZ).signers, l2(S3, S1));
        _eq(book.signersOf(bidY), l1(S2));
        _eq(freezeV(book, fY).signers, l1(S2));
        assertEq(lockV(book, lockY).signers.length, 0);
        _eq(freezeV(book, f).signers, l1(S3));
        // one buyer's receipt opens no other buyer's lock or hold
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockZ, r1(k1, dealS));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lockS, r2(k3, k1, dealZ));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fY, r1(k1, dealS));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fY, r1(k2, dealZ));
        assertEq(tok.balanceOf(address(book)), 10 + 20 + 25);
        uint256 w0 = tok.balanceOf(co.wallet());
        book.collect(lockZ, r2(k3, k1, dealZ));
        assertEq(tok.balanceOf(co.wallet()) - w0, 20);
        book.release(fY, r1(k2, dealY));
        assertEq(tok.balanceOf(OUT), 10);
        book.collect(lockS, r1(k1, dealS));
        assertEq(tok.balanceOf(address(book)), 15, "what Y's bid still holds");
    }

}

/// A succession book that answers every call with `len` bytes whose first
/// word names `other`: read as a key, it would make every caller a former key.
contract OddAnswer {
    uint256 public len;
    address public other;

    function set(uint256 len_, address other_) external {
        len = len_;
        other = other_;
    }

    fallback() external {
        uint256 n = len;
        address o = other;
        assembly {
            mstore(0, o)
            mstore(32, 0)
            return(0, n)
        }
    }
}

contract SecR2Answers is AcrossBase {
    OddAnswer internal odd;

    function setUp() public {
        setUpAcross();
        vm.etch(SUCCESSION, address(new OddAnswer()).code);
        odd = OddAnswer(SUCCESSION);
    }

    function _tryBoth() internal returns (bool companyOk, bool bookOk) {
        uint256 snap = vm.snapshotState();
        vm.prank(A);
        try co.approveSeats(address(book), 1) {
            companyOk = true;
        } catch (bytes memory r) {
            require(bytes4(r) == Chelek.NotCurrent.selector, "another refusal");
        }
        vm.prank(X);
        try book.bid(address(tok), 1, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book)) {
            bookOk = true;
        } catch (bytes memory r) {
            require(bytes4(r) == ChelekBook.NotCurrent.selector, "another refusal");
        }
        vm.revertToState(snap);
    }

    /// 0, 31, 33 and 64 bytes are no answer: every address is its own
    /// current key. 32 bytes naming another address make the caller a
    /// former key at both contracts.
    function test_sec2_anAnswerReadsAsAKeyAtThirtyTwoBytesAlone() public {
        uint256[5] memory lens = [uint256(0), 31, 33, 64, 32];
        for (uint256 i = 0; i < lens.length; i++) {
            odd.set(lens[i], address(0xDEAD));
            (bool c, bool b) = _tryBoth();
            if (lens[i] == 32) {
                assertFalse(c);
                assertFalse(b);
            } else {
                assertTrue(c);
                assertTrue(b);
            }
        }
    }
}
