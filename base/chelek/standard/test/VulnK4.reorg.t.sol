// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// A deal names a lock by its number at its book (chain, book, lockId), and
/// not by what the lock holds. Within one history no two locks share a
/// name; across a reorganization of the chain of the money another lock can
/// come to stand under a name a seller already holds seats for on another
/// chain. Two local chains in one simulation, as Book.twochains does; the
/// reorganization of chain 1 alone is played by returning to a snapshot and
/// replaying chain 10's history unchanged.
contract VulnK4ReorgTest is AcrossBase {
    uint256 internal constant CH_A = 1; // the chain of the money
    uint256 internal constant CH_B = 10;

    Chelek internal coA;
    Chelek internal coB;
    ChelekBook internal bookA;
    ChelekBook internal bookB;
    address internal P = address(0x9999); // the buyer's other address, holding one seat on chain 1

    function setUp() public {
        setUpAcross();
        vm.chainId(CH_A);
        coA = foundCompany(allWeekCharter(keccak256("reorg, chain 1")));
        vm.chainId(CH_B);
        coB = foundCompany(allWeekCharter(keccak256("reorg, chain 10")));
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
        vm.chainId(CH_A);
        give(tok, X, address(bookA), 1e24);
        vm.prank(C);
        coA.transferSeats(P, 1);
        vm.prank(P);
        coA.approveSeats(address(bookA), 1);
    }

    function test_k4_info_aReorgOfTheMoneyChain_putsAnotherLockUnderTheSellersDeal() public {
        // X (its signer S1, key k1) bids across chains on chain 1 for 5 seats at 100
        vm.prank(X);
        uint256 bidId = bookA.bidAcross(address(tok), 100, 5, X, l1(S1), vm.getBlockTimestamp() + 1 days);
        uint256 s0 = vm.snapshotState();

        // the history the seller saw: A sells 5 across on chain 1, then holds 5 for X on chain 10 at once
        vm.prank(A);
        coA.approveSeats(address(bookA), 5);
        vm.prank(A);
        (bytes32 deal,, uint256 lid) = bookA.sellAcross(bidId, 5, OUT, untilOfBid(bookA, bidId));
        assertEq(lid, 1);
        uint256 untilB = now_() + 12 hours;

        // chain 1 reorganizes: A's sale is gone from it, P's one-seat sale lands first and takes lock 1
        vm.revertToState(s0);
        vm.chainId(CH_B); // chain 10 keeps its history: A's hold under the deal stands
        vm.prank(A);
        coB.approveSeats(address(bookB), 5);
        vm.prank(A);
        uint256 fB = bookB.freeze(deal, X, 5, l1(S1), untilB);
        vm.chainId(CH_A);
        vm.prank(P);
        (bytes32 dealP, uint256 fP, uint256 lidP) = bookA.sellAcross(bidId, 1, P, untilOfBid(bookA, bidId));
        assertEq(lidP, 1);
        assertEq(dealP, deal, "the same name over another lock");

        // X signs the deal and carries the receipt to both chains
        bytes[] memory receipt = r1(k1, deal);
        vm.chainId(CH_B);
        bookB.release(fB, receipt);
        vm.chainId(CH_A);
        bookA.release(fP, receipt);
        assertEq(coB.seatsOf(X), 5, "A's five seats on chain 10 went to X");
        assertEq(coB.seatsOf(A), 5);
        assertEq(coA.seatsOf(X), 1);
        assertEq(tok.balanceOf(P), 100, "X paid one seat's price, to itself");
        assertEq(tok.balanceOf(OUT), 0, "A was paid nothing");
    }
}
