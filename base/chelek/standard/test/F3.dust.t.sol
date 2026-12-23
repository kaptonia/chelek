// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// FUZZ seat, round 3, information level: every claim floors once, and a
/// claim may be fired by anyone (`withdrawFor`, `withdrawUpTo`), so a
/// stranger who claims for a holder after every booking discards, at each
/// claim, the part of a unit that holder had accrued. Where a holder's share
/// of one booking is under one unit of the token, the stranger's claims leave
/// the holder nothing; the discarded parts stay in the ledger, nobody's.
/// The attacker gains nothing and pays a claim's gas per holder per booking;
/// the loss is under one unit of the token per claim, so it is only felt in
/// tokens whose unit is worth a claim's gas.
contract F3Dust is ChelekBase {
    Chelek internal co;

    function setUp() public {
        setUpBase();
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("small holders");
        c.seats = 16; // a seat's increment of an arrival of 4 is exactly a quarter unit
        c.holders[0].seats = 13;
        c.holders[1].seats = 2;
        c.holders[2].seats = 1;
        co = foundCompany(c);
        bind(co, A, FA);
        bind(co, B, FB);
        bind(co, C, FC); // B's share of an arrival of 4 is half a unit, C's a quarter
    }

    function _rounds(bool poked) internal returns (uint256 cGot, uint256 bGot) {
        uint256 c0 = tok.balanceOf(FC);
        uint256 b0 = tok.balanceOf(FB);
        for (uint256 i = 0; i < 12; i++) {
            tok.mint(co.ledger(), 4); // revenue arrives, 4 units each time
            if (poked) {
                vm.startPrank(address(0xBAD)); // a stranger claims for C and for B after every arrival
                co.withdrawFor(C, address(tok));
                co.withdrawFor(B, address(tok));
                vm.stopPrank();
            } else {
                co.book(address(tok)); // the same bookings, nobody's claim between them
            }
        }
        co.withdrawFor(C, address(tok));
        co.withdrawFor(B, address(tok));
        cGot = tok.balanceOf(FC) - c0;
        bGot = tok.balanceOf(FB) - b0;
    }

    function test_info_aStrangersClaimsDiscardEachHoldersFraction() public {
        uint256 snap = vm.snapshotState();
        (uint256 cQuiet, uint256 bQuiet) = _rounds(false);
        vm.revertToState(snap);
        (uint256 cPoked, uint256 bPoked) = _rounds(true);
        assertEq(cQuiet, 3, "C's quarter of 12 arrivals of 4");
        assertEq(bQuiet, 6, "B's half of 12 arrivals of 4");
        assertEq(cPoked, 0, "claimed after every booking, C is paid nothing");
        assertEq(bPoked, 0, "and B nothing");
        // the discarded parts stand in the ledger, owed to nobody: 48 booked, nothing paid, A's 39 unclaimed, 9 nobody's
        uint256 claimable = co.attributed(A, address(tok)) + co.attributed(B, address(tok)) + co.attributed(C, address(tok));
        assertEq(co.owed(address(tok)), 48);
        assertEq(claimable, 39);
    }
}
