// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// The course of SecR2LastSecond against the candidate fix (the release of
/// a hold `sellAcross` made pays that hold's lock in the same call): the
/// buyer's last-second release now pays the seller.
contract SecR2Fix is AcrossBase {
    uint256 internal constant CH_A = 1;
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
            admit(both[i], X);
        }
        give(tok, X, address(bookA), 1e24);
        vm.chainId(CH_A);
    }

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
    }

    function test_fix_theLastSecondReleasePaysTheSeller() public {
        uint256 x0 = tok.balanceOf(X);
        (bytes32 deal, uint256 fA, uint256 lockA, uint256 fB) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        uint256 untilA = lockV(bookA, lockA).until;
        vm.chainId(CH_B);
        vm.warp(freezeV(bookB, fB).until + 1);
        bookB.thaw(fB);
        vm.chainId(CH_A);
        vm.warp(untilA);
        vm.prank(X);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertFalse(lockV(bookA, lockA).live);
        vm.warp(untilA + 12);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.unlock(lockA);
        assertEq(tok.balanceOf(X), x0 - 300);
        assertEq(tok.balanceOf(address(bookA)), 0);
    }

    function test_fix_collectFirst_isRefused_thenTheReleasePaysAndMoves() public {
        (bytes32 deal, uint256 fA, uint256 lockA,) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        bookA.collect(lockA, receipt);
        assertEq(tok.balanceOf(OUT), 0);
        assertTrue(lockV(bookA, lockA).live);
        bookA.release(fA, receipt);
        assertEq(coA.seatsOf(X), 3);
        assertEq(tok.balanceOf(OUT), 300);
        assertEq(tok.balanceOf(address(bookA)), 0);
    }

    function test_fix_releaseFirst_thenCollectAnswersNotLive() public {
        (bytes32 deal, uint256 fA, uint256 lockA,) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        bookA.release(fA, receipt);
        assertEq(tok.balanceOf(OUT), 300);
        vm.expectRevert(ChelekBook.NotLive.selector);
        bookA.collect(lockA, receipt);
    }

    /// A hold made by `freeze` pays nothing on its release.
    function test_fix_aPlainHoldPaysNothing() public {
        (bytes32 deal,, uint256 lockA, uint256 fB) = _upToTheReceipt();
        bytes[] memory receipt = r1(k1, deal);
        uint256 b0 = tok.balanceOf(address(bookA));
        vm.chainId(CH_B);
        bookB.release(fB, receipt);
        assertEq(coB.seatsOf(X), 3);
        vm.chainId(CH_A);
        assertEq(tok.balanceOf(address(bookA)), b0);
        assertTrue(lockV(bookA, lockA).live);
    }
}
