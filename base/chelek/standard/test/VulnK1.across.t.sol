// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose owner can stop every transfer out of a given sender.
contract PausableTok is MockERC20 {
    address public owner;
    mapping(address => bool) public stopped;

    constructor(address o) {
        owner = o;
    }

    function stop(address from, bool s) external {
        require(msg.sender == owner, "owner");
        stopped[from] = s;
    }

    function transfer(address to, uint256 value) external override returns (bool) {
        require(!stopped[msg.sender], "stopped");
        _move(msg.sender, to, value);
        return true;
    }
}

/// VULN, round one of the revision of 2026-12-12: the trades across chains.
/// Each test is an attack; the ones that succeed are findings (named so in
/// their comment), the others are the surfaces checked and found sound.
contract VulnK1Across is AcrossBase {
    address internal G; // the griefer: an outsider that admits itself
    uint256 internal kg;
    address internal S4;
    uint256 internal k4;

    function setUp() public {
        setUpAcross();
        (G, kg) = makeAddrAndKey("griefer");
        (S4, k4) = makeAddrAndKey("signer four");
        admit(co, G); // self-service: G binds itself and accepts itself
        give(tok, G, address(book), 1e30);
        approveBook(co, book, A, 10);
        approveBook(co, book, B, 6);
    }

    // =====================================================================
    // INFO K1-I1: a token whose transfers the buying side can stop. On the
    // chain of the money the release of a hold `sellAcross` made pays its
    // lock in the same call, so a stopped token stops the release whole:
    // the seats stay the seller's and, past `until`, thaw back to it while
    // the money returns to the buyer.
    // =====================================================================

    function test_k1_i1_aBuyerThatStopsItsToken_stopsItsOwnRelease_andTheSeatsStay() public {
        PausableTok pt = new PausableTok(X);
        pt.mint(X, 1e24);
        vm.prank(X);
        pt.approve(address(book), type(uint256).max);
        vm.prank(X);
        uint256 bidId = book.bidAcross(address(pt), 7, 2, X, l1(S1), vm.getBlockTimestamp() + 3600);
        vm.prank(A);
        (bytes32 deal, uint256 fid, uint256 lk) = book.sellAcross(bidId, 2, OUT, untilOfBid(book, bidId));
        // (on the other chains the seller freezes as well; here the chain of the money)
        // the buyer stops its token at the book, then signs and tries to release
        vm.prank(X);
        pt.stop(address(book), true);
        vm.expectRevert(ChelekBook.TransferFailed.selector);
        book.release(fid, r1(k1, deal));
        assertEq(co.seatsOf(X), 0, "no seat moved");
        assertTrue(freezeV(book, fid).live, "the hold stands");
        // the lock of a sale has no other paying end
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, r1(k1, deal));
        vm.warp(now_() + 3601);
        book.thaw(fid);
        assertEq(co.seatsOf(A), 10, "the seats are the seller's, free again");
        vm.prank(X);
        pt.stop(address(book), false);
        uint256 x0 = pt.balanceOf(X);
        book.unlock(lk);
        assertEq(pt.balanceOf(X) - x0, 14, "the money is back");
        assertEq(pt.balanceOf(OUT), 0, "the seller sold nothing");
    }

    // =====================================================================
    // checked and sound: locks, holds and boards across chains
    // =====================================================================

    /// A lock never pays twice nor both ways, at every second around `until`;
    /// a proposal posted and the bid's withdrawal reach it not.
    function test_k1_aSaleLock_hasTwoEndsAndNoThird() public {
        uint256 bidId = bidAcrossAs(X, 7, 5, l1(S1), 3600);
        (bytes32 deal, uint256 fid, uint256 lk) = sellAcrossAs(A, bidId, 2, OUT);
        // a proposal posted (a gift: the seat count moves too): the bid, the lock and the hold stand
        growBy(co, Z);
        uint256 until = lockV(book, lk).until;
        vm.warp(until);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.unlock(lk);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.thaw(fid);
        vm.expectRevert(ChelekBook.NotWithdrawable.selector);
        book.withdraw(bidId);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, r1(k1, deal));
        book.release(fid, r1(k1, deal));
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, r1(k1, deal));
        vm.warp(until + 1);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.unlock(lk);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.thaw(fid);
        // the rest of the bid is withdrawn: the lock was not part of it
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(X) - x0, 21, "only the 3 seats not sold");
        assertEq(tok.balanceOf(OUT), 14);
        assertEq(tok.balanceOf(address(book)), 0, "the book is empty");
    }

    /// One of a bid's escrow cannot be both locked and sold: a plain `sell`
    /// passes the bid over, a second `sellAcross` reaches only what is left.
    function test_k1_aBidAcross_isLockedOnceForEachSeat() public {
        uint256 bidId = bidAcrossAs(X, 7, 3, l1(S1), 3600);
        sellAcrossAs(A, bidId, 2, OUT);
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(bidId), OUT);
        vm.prank(B);
        vm.expectRevert(ChelekBook.BadSale.selector);
        book.sellAcross(bidId, 2, OUT, untilOfBid(book, bidId));
        vm.prank(B);
        (,, uint256 lk2) = book.sellAcross(bidId, 1, OUT, untilOfBid(book, bidId));
        assertEq(lockV(book, lk2).amount, 7);
        (,,,, uint256 left,,) = book.bidOf(bidId);
        assertEq(left, 0);
        assertEq(tok.balanceOf(address(book)), 21, "three seats' worth, in two locks");
    }

    /// The book moves no one's seats but the caller's: an attacker that holds
    /// a seat, with every holder's allowance standing at the book, can hold
    /// only its own seats, and names no other seller.
    function test_k1_freezeAndSellAcross_holdTheCallersSeatsAlone() public {
        // A and B have approved the book (setUp); C approves too
        approveBook(co, book, C, 4);
        // the attacker is C: it puts on hold, for a buyer of its own, B's seats? It cannot name B.
        vm.prank(C);
        uint256 fid = book.freeze(bytes32(uint256(1)), X, 4, l1(S1), now_() + 10);
        (address seller,,,,,,) = book.freezeOf(fid);
        assertEq(seller, C);
        (uint256 ofB,) = heldBy(co, B, address(book));
        assertEq(ofB, 0);
        // nor can C hold more than its own unheld seats
        approveBook(co, book, C, 10);
        vm.prank(C);
        vm.expectRevert(Chelek.BadSeats.selector);
        book.freeze(bytes32(uint256(1)), X, 1, l1(S1), now_() + 10);
        // a third party with no seat holds nothing, whatever allowances stand
        vm.prank(T);
        vm.expectRevert();
        book.freeze(bytes32(uint256(1)), X, 1, l1(S1), now_() + 10);
        // sellAcross into X's bid by C holds C's seats, never A's or B's
        uint256 bidId = bidAcrossAs(X, 7, 1, l1(S1), 3600);
        approveBook(co, book, C, 0);
        vm.prank(C);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sellAcross(bidId, 1, OUT, untilOfBid(book, bidId));
    }

    /// Held seats can be moved by nobody but the book's release: not the
    /// holder, not another operator, not the current key's gathering.
    function test_k1_heldSeats_escapeNoRoute() public {
        putFamily();
        vm.prank(A);
        uint256 fid = book.freeze(bytes32(uint256(9)), X, 10, l1(S1), now_() + 100);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 1);
        vm.prank(A);
        co.approveSeats(OP, 10);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, B, 1);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 1);
        // another operator releasing what it never held
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(A, OP, 1);
        // A retires to A2; A2 gathers nothing on hold
        address A2 = address(0xA2A2);
        handOnFamily(A, A2);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 1);
        // the former key releases nothing either
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.releaseSeats(A, A, 1);
        // the hold ends at its time and A2 gathers then
        vm.warp(now_() + 101);
        book.thaw(fid);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(co.seatsOf(A2), 10);
    }

    /// The deal of a lock cannot be steered: two books on one chain, the same
    /// book on two chains, and two locks of one book never name one deal.
    function testFuzz_k1_theDealIsNeverShared(uint64 chainA, uint64 chainB, uint8 locksA) public {
        vm.assume(chainA != 0 && chainB != 0 && chainA != chainB);
        uint256 n = bound(uint256(locksA), 1, 6);
        bytes32[] memory seen = new bytes32[](2 * n);
        vm.chainId(chainA);
        for (uint256 i = 0; i < n; i++) {
            (seen[i],) = subscribeAs(X, 1, l1(S1), now_() + 10);
        }
        vm.chainId(chainB);
        for (uint256 i = 0; i < n; i++) {
            (seen[n + i],) = subscribeAs(X, 1, l1(S1), now_() + 10);
        }
        for (uint256 i = 0; i < seen.length; i++) {
            for (uint256 j = 0; j < i; j++) {
                assertTrue(seen[i] != seen[j]);
            }
        }
    }

    /// A receipt of one deal opens no lock or hold of another, and a
    /// malleable twin, a compact form, a v of 0 or 1 and a zero r are no
    /// receipt.
    function test_k1_receiptForgeries() public {
        uint256 bidId = bidAcrossAs(X, 7, 2, l1(S1), 3600);
        (bytes32 deal, uint256 fid, uint256 lk) = sellAcrossAs(A, bidId, 1, OUT);
        (bytes32 deal2,,) = sellAcrossAs(B, bidId, 1, OUT);
        // `collect` takes no receipt for the lock of a sale, the good one included
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.collect(lk, r1(k1, deal));
        // another deal's receipt
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, r1(k1, deal2));
        // the high-s twin of a good signature
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(k1, specDigest(deal));
        if (uint256(s) <= ORDER / 2) {
            s = bytes32(ORDER - uint256(s));
            v = v == 27 ? 28 : 27;
        }
        bytes[] memory hi = new bytes[](1);
        hi[0] = abi.encodePacked(r, s, v);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, hi);
        // v of 0 and 1, the low-s signature otherwise right
        bytes memory good = sig(k1, deal);
        for (uint8 vv = 0; vv < 2; vv++) {
            bytes memory b = bytes.concat(good);
            b[64] = bytes1(vv);
            bytes[] memory one_ = new bytes[](1);
            one_[0] = b;
            vm.expectRevert(ChelekBook.BadReceipt.selector);
            book.release(fid, one_);
        }
        // the compact 64-byte form
        bytes[] memory compact = new bytes[](1);
        compact[0] = abi.encodePacked(bytes32(0), bytes32(0));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, compact);
        // a zero r recovers nobody
        bytes[] memory zr = new bytes[](1);
        zr[0] = abi.encodePacked(bytes32(0), bytes32(uint256(1)), uint8(27));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, zr);
        // the raw deal signed, with no domain
        (v, r, s) = vm.sign(k1, deal);
        bytes[] memory raw = new bytes[](1);
        raw[0] = abi.encodePacked(r, s, v);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, raw);
        // an extra signature beyond the list
        bytes[] memory extra = new bytes[](2);
        extra[0] = good;
        extra[1] = good;
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.release(fid, extra);
        // and the good one ends the deal: the release moves the seat and pays the lock
        book.release(fid, r1(k1, deal));
        assertEq(tok.balanceOf(OUT), 7);
        vm.expectRevert(ChelekBook.NotLive.selector);
        book.collect(lk, r1(k1, deal));
    }
}
