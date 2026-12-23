// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ReceiptProbe} from "./FK1.receipt.t.sol";

/// Whatever is called, reverts with exactly one word of data.
contract RevertsOneWord {
    fallback() external {
        assembly {
            mstore(0, 0xdead)
            revert(0, 32)
        }
    }
}

/// FUZZ seat, round 1: the two edges no test of the base reached, found by
/// mutants that survived the whole suite.
///
/// The key rule reads the succession book's answer only where the call
/// succeeded with exactly one word: a call that reverts with one word of
/// revert data is no answer, and every address is then its own current key
/// (book `_current`, company `_ask`). And the receipt takes an `s` of
/// exactly half the order (EIP-2's bound, `s <= HALF_ORDER`), refusing one
/// above it.
contract FK1Gaps is AcrossBase {
    address internal constant SUCC = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    uint256 internal constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    ReceiptProbe internal probe;

    function setUp() public {
        setUpAcross();
        probe = new ReceiptProbe();
    }

    function test_fk1_aSuccessionBookRevertingWithOneWord_isNoAnswer_atTheBook() public {
        vm.etch(SUCC, address(new RevertsOneWord()).code);
        vm.prank(X);
        uint256 id = book.bid(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book));
        (address bidder,,,,,,) = book.bidOf(id);
        assertEq(bidder, X, "X acts as its own key");
        vm.prank(X);
        book.subscribe(address(tok), 5, 1, X, vm.getBlockTimestamp() + LIFE, postedOf(book) + 1);
        vm.warp(untilOfBid(book, id) + 1);
        uint256 x0 = tok.balanceOf(X);
        book.withdraw(id);
        assertEq(tok.balanceOf(X), x0 + 5, "paid to X as its own key");
    }

    function test_fk1_aSuccessionBookRevertingWithOneWord_isNoAnswer_atTheCompany() public {
        vm.etch(SUCC, address(new RevertsOneWord()).code);
        vm.prank(A);
        co.approveSeats(X, 1);
        assertEq(co.seatAllowance(A, X), 1, "A acts as its own key");
        vm.prank(A);
        co.bindWallet(A, address(0));
    }

    function test_fk1_receipt_sAtHalfTheOrder_passes_andOneAbove_isRefused() public {
        bytes32 deal = keccak256("fk1 half the order");
        bytes32 digest = book.receiptDigest(deal);
        (uint8 v, bytes32 r,) = vm.sign(k1, digest); // r: the x of a point on the curve
        address[] memory list = new address[](1);
        bytes[] memory sigs = new bytes[](1);

        address at = ecrecover(digest, v, r, bytes32(HALF));
        assertTrue(at != address(0));
        list[0] = at;
        sigs[0] = abi.encodePacked(r, bytes32(HALF), v);
        probe.check(deal, list, sigs);

        address above = ecrecover(digest, v, r, bytes32(HALF + 1));
        assertTrue(above != address(0));
        list[0] = above;
        sigs[0] = abi.encodePacked(r, bytes32(HALF + 1), v);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        probe.check(deal, list, sigs);
    }
}
