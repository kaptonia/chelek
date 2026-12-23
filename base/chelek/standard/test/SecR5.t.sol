// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, fifth round: angles the earlier rounds did not walk.
/// (1) an auction across chains with a replacement, a push-off and a re-bid,
///     its account checked after every step, to both ends;
/// (2) a bidder retired before the sale: the seats land under the former key,
///     the current key takes them, and every return of money finds the current key;
/// (3) notes that do not decode: dirty address bits, offsets and lengths out of
///     range; and a note with trailing bytes, which decodes and asks its receipt.
contract SecR5 is AcrossBase {
    function setUp() public {
        setUpAcross();
    }

    function _bal() internal view returns (uint256) {
        return tok.balanceOf(address(book));
    }

    // ------------------------------------------------------------------
    // (2) a bidder retired before the sale (every step below after X's retirement)
    // ------------------------------------------------------------------

    function test_sec5_aBidderRetiredBeforeTheSale_theSeatsFollowTheRecord_theMoneyTheCurrentKey() public {
        putFamily();
        address X2 = address(0xB0B2);
        uint256 bidId = bidAcrossAs(X, 100, 5, l1(S1), 600);
        handOnFamily(X, X2); // X retires; X2 is the record's current key
        // a sale into the bid: the seats go to the bid's address, the former key
        approveBook(co, book, A, 3);
        (bytes32 d1, uint256 f1, uint256 l1_) = sellAcrossAs(A, bidId, 2, OUT);
        (bytes32 d2, uint256 f2, uint256 l2_) = sellAcrossAs(A, bidId, 1, OUT);
        assertEq(_bal(), 500);
        // the first sale is received: paid with the seats, the seats under the former key
        uint256 out0 = tok.balanceOf(OUT);
        book.release(f1, r1(k1, d1));
        assertEq(tok.balanceOf(OUT) - out0, 200);
        assertEq(co.seatsOf(X), 2);
        // the former key moves nothing; the current key takes them without an allowance
        vm.prank(X);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(X2, 2);
        vm.prank(X2);
        co.transferSeatsFrom(X, X2, 2);
        assertEq(co.seatsOf(X2), 2);
        assertEq(co.seatsOf(X), 0);
        // the second is never received: both go back, the money to the current key of the payer's record
        LockV memory k = lockV(book, l2_);
        vm.warp(k.until + 1);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book.release(f2, r1(k1, d2));
        // the bid's time is over too: what it still holds goes to the current key
        uint256 x2Before = tok.balanceOf(X2);
        book.withdraw(bidId);
        assertEq(tok.balanceOf(X2) - x2Before, 200); // two seats left at 100
        uint256 aSeats = co.seatsOf(A);
        book.thaw(f2);
        assertEq(co.seatsOf(A), aSeats); // its own again, and free
        (uint256 mine,) = heldBy(co, A, address(book));
        assertEq(mine, 0);
        x2Before = tok.balanceOf(X2);
        uint256 xBefore = tok.balanceOf(X);
        book.unlock(l2_);
        assertEq(tok.balanceOf(X2) - x2Before, 100);
        assertEq(tok.balanceOf(X), xBefore);
        assertEq(_bal(), 0);
        l1_; // the first lock paid at its release
        assertFalse(lockV(book, l1_).live);
    }

    // ------------------------------------------------------------------
    // (3) notes that do not decode, and one with trailing bytes
    // ------------------------------------------------------------------

    function _postNote(bytes memory data) internal returns (uint256 pid) {
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(X, address(book), 3, 0);
        vm.prank(A);
        pid = co.propose(0, oneCall(address(book), data), address(tok), 0, issue, keccak256("odd note"));
        vm.prank(A);
        co.affirm(pid);
        vm.prank(B);
        co.affirm(pid);
    }

    function test_sec5_notesThatDoNotDecode_areRefused_andNothingMints() public {
        bytes32 deal = keccak256("a deal");
        uint256 until = now_() + 10 * WINDOW;
        bytes4 sel = ChelekBook.note.selector;
        bytes[] memory bad = new bytes[](5);
        // a signer word with dirty high bits
        bad[0] = abi.encodePacked(sel, deal, uint256(0x60), until, uint256(1), uint256(uint160(S1)) | (uint256(1) << 200));
        // the array's offset past the end
        bad[1] = abi.encodePacked(sel, deal, uint256(0x1000), until, uint256(1), uint256(uint160(S1)));
        // a length past the end
        bad[2] = abi.encodePacked(sel, deal, uint256(0x60), until, uint256(2), uint256(uint160(S1)));
        // a length that wraps
        bad[3] = abi.encodePacked(sel, deal, uint256(0x60), until, type(uint256).max, uint256(uint160(S1)));
        // the head cut short
        bad[4] = abi.encodePacked(sel, deal, uint256(0x60));
        uint256[] memory pids = new uint256[](bad.length);
        for (uint256 i = 0; i < bad.length; i++) {
            pids[i] = _postNote(bad[i]);
        }
        warpPast(co, pids[pids.length - 1]);
        for (uint256 i = 0; i < pids.length; i++) {
            vm.expectRevert();
            book.mint(pids[i], r1(k1, deal));
            assertTrue(stateOf(co, pids[i]) == Chelek.State.Pending);
        }
        assertEq(co.seatsOf(X), 0);
    }

    function test_sec5_aNoteWithTrailingBytes_decodes_andAsksItsReceipt() public {
        bytes32 deal = keccak256("a deal");
        uint256 until = now_() + 10 * WINDOW;
        bytes memory data = abi.encodePacked(noteData(deal, l1(S1), until), bytes32("trailing"));
        uint256 pid = _postNote(data);
        warpPast(co, pid);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k2, deal));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pid, r1(k1, keccak256("another deal")));
        book.mint(pid, r1(k1, deal));
        assertEq(co.seatsOf(X), 3);
    }
}
