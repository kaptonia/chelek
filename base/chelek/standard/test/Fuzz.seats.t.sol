// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// FUZZ seat: `transferSeatsFrom` against `transferSeats` from one state.
/// A random history (moves and bookings) is laid down; from the same
/// snapshot one road is the holder's own move and the other an operator's
/// (a stranger, the holder itself, another holder) under a random
/// allowance; then the same random future (more bookings, another move,
/// claims) runs on both. Everything visible must be the same: the refusal
/// and its bytes, the events of the move, every seat, the holder list in
/// its order, the count, every attributed balance before and after the
/// future's claims and every payout, the allowance spent by exactly the
/// seats moved and by nothing on a refusal.
contract FuzzSeats is ChelekBase {
    Chelek internal co;
    address internal D = address(0xD00D);
    address internal E = address(0xE00E);
    address internal OP = address(0x0F0F);
    address[6] internal people;

    function setUp() public {
        setUpBase();
        co = foundDefault();
        people = [A, B, C, D, E, OP];
    }

    function _revenue(uint256 x) internal {
        uint256 amount = 1 + x % 1e21;
        tok.mint(co.ledger(), amount);
        co.book(address(tok));
    }

    function _randomMove(uint256 x) internal {
        address[] memory hs = co.holders();
        address from = hs[x % hs.length];
        address to = people[(x >> 8) % people.length];
        uint256 have = co.seatsOf(from);
        uint256 n = 1 + (x >> 16) % have;
        if (to == from) return;
        vm.prank(from);
        co.transferSeats(to, n);
    }

    function _history(uint256 seed, bytes memory tag, uint256 steps) internal {
        for (uint256 i = 0; i < steps; i++) {
            uint256 x = uint256(keccak256(abi.encode(seed, tag, i)));
            if (x % 3 == 0) _revenue(x >> 8);
            else _randomMove(x >> 8);
        }
    }

    /// Everything a reader sees, as one hash; then the claims are paid and their payouts join it.
    function _state() internal returns (bytes32 h) {
        h = keccak256(abi.encode(co.holders(), co.seatCount(), co.owed(address(tok))));
        for (uint256 i = 0; i < people.length; i++) {
            h = keccak256(
                abi.encode(h, co.seatsOf(people[i]), co.holds(people[i]), co.attributed(people[i], address(tok)))
            );
        }
        for (uint256 i = 0; i < people.length; i++) {
            address p = people[i];
            (address funding, address payout,) = co.bindingOf(p);
            address to = payout != address(0) ? payout : funding != address(0) ? funding : p;
            uint256 before = tok.balanceOf(to);
            co.withdrawFor(p, address(tok));
            h = keccak256(abi.encode(h, tok.balanceOf(to) - before));
        }
        h = keccak256(abi.encode(h, co.owed(address(tok)), tok.balanceOf(co.ledger())));
    }

    function _logsHash(Vm.Log[] memory logs) internal pure returns (bytes32 h) {
        for (uint256 i = 0; i < logs.length; i++) {
            h = keccak256(abi.encode(h, logs[i].emitter, logs[i].topics, logs[i].data));
        }
    }

    function testFuzz_fromEqualsTransfer_overAHistory(
        uint256 seed,
        uint8 fromSel,
        uint8 toSel,
        uint8 n,
        uint8 opSel,
        uint8 allowance
    ) public {
        _history(seed, "past", 8);
        address from = people[fromSel % 5];
        address[10] memory tos = [A, B, C, D, E, OP, address(0), address(co), co.wallet(), co.ledger()];
        address to = tos[toSel % 10];
        address[4] memory ops = [OP, from, A, D];
        address op = ops[opSel % 4];
        if (co.seatsOf(from) != 0 && seed % 2 == 0) n = uint8(1 + uint256(n) % co.seatsOf(from)); // mostly valid
        uint256 snap = vm.snapshotState();

        vm.recordLogs();
        vm.prank(from);
        (bool ok1, bytes memory r1) = address(co).call(abi.encodeCall(Chelek.transferSeats, (to, n)));
        bytes32 l1 = _logsHash(vm.getRecordedLogs());
        _history(seed, "future", 6);
        bytes32 s1 = _state();

        vm.revertToState(snap);
        vm.prank(from);
        co.approveSeats(op, allowance);
        vm.recordLogs();
        vm.prank(op);
        (bool ok2, bytes memory r2) = address(co).call(abi.encodeCall(Chelek.transferSeatsFrom, (from, to, n)));
        bytes32 l2 = _logsHash(vm.getRecordedLogs());
        if (allowance < n) {
            assertFalse(ok2);
            assertEq(r2, abi.encodeWithSelector(Chelek.SeatsNotApproved.selector));
            assertEq(co.seatAllowance(from, op), allowance);
            return;
        }
        assertEq(ok1, ok2, "same answer");
        assertEq(r1, r2, "same refusal");
        assertEq(l1, l2, "same events");
        assertEq(co.seatAllowance(from, op), ok2 ? uint256(allowance) - n : uint256(allowance), "allowance");
        _history(seed, "future", 6);
        assertEq(_state(), s1, "same world");
    }
}
