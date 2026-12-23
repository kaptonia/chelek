// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Chelek} from "../src/Chelek.sol";
import {ChelekNesting} from "./Chelek.nesting.t.sol";
import {SuccessionStub} from "./Chelek.finality.t.sol";

/// SEC, round 1. Past the deadline second a pending proposal takes no
/// objection and still takes affirmations, each one more for `finalize`
/// and for an execution without finalization to read.
contract SecR1AffirmAfterDeadline is ChelekNesting {
    function test_sec1_pastTheDeadline_objectRefused_affirmAccepted() public {
        uint256 id = post(subsub, C, oneCall(address(0x1), hex""));
        warpPast(subsub, id);
        vm.prank(D);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        subsub.object(id);
        vm.prank(D);
        subsub.affirm(id);
        (, Chelek.State st,,,,,,,,,) = subsub.proposalOf(id);
        assertTrue(st == Chelek.State.Pending);
    }
}

/// SEC, round 1. The veto down a path whose link is a company whose record
/// has passed to its successor: the company itself is refused at the table
/// it holds at, while a holder of it still objects one table further up
/// through that table's `objectUpstream`.
contract SecR1RetiredLink is ChelekNesting {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    address internal constant HEIR = address(0x5EC0);

    function test_sec1_retiredLink_vetoesOneTableFurtherUp() public {
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        // subsub's record passes on (as declare by its last act and accede by the successor would leave it)
        SuccessionStub(SUCCESSION).handOn(address(subsub), HEIR);
        assertEq(SuccessionStub(SUCCESSION).current(address(subsub)), HEIR);
        // subsub, at the table it holds at, is a former key
        uint256 atSub = post(sub, B, oneCall(address(0x1), hex""));
        address[] memory none = new address[](0);
        vm.prank(C);
        vm.expectRevert(Chelek.NotCurrent.selector);
        subsub.objectUpstream(address(sub), atSub, none);
        // C, a holder of the retired subsub, kills upper's act through sub, subsub's seats at sub its credential
        uint256 atUpper = post(upper, A, oneCall(address(0x1), hex""));
        address[] memory path = new address[](1);
        path[0] = address(subsub);
        vm.prank(C);
        sub.objectUpstream(address(upper), atUpper, path);
        (, Chelek.State st,,,,,,,,,) = upper.proposalOf(atUpper);
        assertTrue(st == Chelek.State.Objected, "the retired link's holder was refused");
        // the money of those seats at sub already goes the successor's way
        assertEq(SuccessionStub(SUCCESSION).current(address(subsub)), HEIR);
    }
}
