// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {GasAcrossBase} from "./Gas.across.t.sol";
import {Chelek} from "../src/Chelek.sol";

/// ADV round 2: standard document s11 item 19 against an affirmer relay.
/// The succession's proposal (the succession book's `declare` and
/// `setSuccessor`, nothing else) is affirmed by a majority and stands
/// unobjected through its window, every premise of the item holding; the
/// one-seat holder C passes its seats along a line of fresh addresses, each
/// affirming once, inside the window. Two hundred affirmers are relayed for
/// real; the rest of the line is written into the proposal's storage as
/// addresses that hold nothing, as a relay leaves them (the way of
/// test/Sec.relay.t.sol), since a real relay of thousands passes the test
/// runner's own gas limit. At 3,002 affirmers the succession still
/// finalizes inside 2^24 and executes; the count past which neither fits is
/// measured in test/VulnK2.relay.t.sol. Measured through the proxy with
/// every account cold and the family's succession book at its address.
contract AdvK2Relay is GasAcrossBase {
    address internal constant NEXT = address(0xBEEF0001);

    function setUp() public {
        setUpGas();
    }

    function _succession() internal returns (uint256 id) {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeWithSelector(bytes4(0xa8788022), NEXT));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (NEXT)));
        id = post(co, A, calls);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id); // 16 of 20: a majority
    }

    function _relay(uint256 id, uint256 n) internal {
        address cur = C;
        for (uint256 i = 0; i < n; i++) {
            address next = address(uint160(0x7a0000 + i));
            uint256 s = co.seatsOf(cur);
            vm.prank(cur);
            co.transferSeats(next, s);
            vm.prank(next);
            co.affirm(id);
            cur = next;
        }
    }

    function test_advk2_relay3000_stillFits() public {
        uint256 id = _succession();
        _relay(id, 200);
        _append(id, 2800);
        assertEq(co.affirmersOf(id).length, 3002);
        warpPast(co, id);
        uint256 f = _measure("finalize, succession, 3,002 affirmers", address(0xF00D), address(co), abi.encodeCall(Chelek.finalize, (id)));
        assertLt(f, CAP);
        co.finalize(id);
        uint256 x = _measure("executeProposal, succession, 3,002 affirmers, final", address(0xF00D), address(co), abi.encodeCall(Chelek.executeProposal, (id)));
        assertLt(x, CAP);
        co.executeProposal(id);
        assertEq(co.successor(), NEXT);
    }
}
