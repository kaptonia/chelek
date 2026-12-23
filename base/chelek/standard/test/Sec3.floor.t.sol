// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// SEC seat, round 3, an information-level witness (docs/chelek-standard-v1.md
/// s6): a claim floors once, and anyone may make it for any holder
/// (`withdrawFor`, `withdrawUpTo`), so a stranger who claims for a holder
/// after every arrival floors the holder's share at every arrival. In a token
/// of few decimals that is a holder's whole share of every arrival smaller
/// than one unit: the stranger gains nothing, pays a transaction per claim,
/// and the fraction stays in the ledger as dust. Measured here at zero
/// decimals: ten arrivals of 2 units over 16 seats (each seat's increment
/// exact), B holding 6, so 0.75 of a unit at each arrival.
contract Sec3Floor is ChelekBase {
    Chelek internal co;

    function setUp() public {
        setUpBase();
        CharterValues memory c = defaultCharter();
        c.seats = 16;
        c.holders = new Chelek.Holder[](3);
        c.holders[0] = Chelek.Holder(A, 8);
        c.holders[1] = Chelek.Holder(B, 6);
        c.holders[2] = Chelek.Holder(C, 2);
        co = foundCompany(c);
        bind(co, A, FA);
        bind(co, B, FB);
        bind(co, C, FC);
    }

    function _arrive(uint256 v) internal {
        tok.mint(co.ledger(), v);
        co.book(address(tok));
    }

    function test_sec3_info_aStrangersClaimsFloorEveryArrival() public {
        uint256 snap = vm.snapshotState();
        // left alone: B claims once after ten arrivals and has 6/16 of 20, floored once
        for (uint256 i = 0; i < 10; i++) {
            _arrive(2);
        }
        vm.prank(B);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FB), 7);
        vm.revertToState(snap);
        // a stranger claims for B after every arrival: 0.75 floored to 0 ten times
        for (uint256 i = 0; i < 10; i++) {
            _arrive(2);
            vm.prank(address(0x5757));
            co.withdrawFor(B, address(tok));
        }
        vm.prank(B);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FB), 0);
        assertEq(co.attributed(B, address(tok)), 0);
        // the ledger keeps B's seven and a half units as nobody's dust
        assertEq(tok.balanceOf(co.ledger()), 20);
        vm.prank(A);
        co.withdraw(address(tok));
        vm.prank(C);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(FA), 10);
        assertEq(tok.balanceOf(FC), 2);
        assertEq(tok.balanceOf(co.ledger()), 8);
    }
}
