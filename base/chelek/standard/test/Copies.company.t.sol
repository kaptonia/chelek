// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// A contract that calls on another's behalf whatever it is handed.
contract Forwarder {
    function forward(address to, bytes calldata data) external {
        (bool ok, bytes memory ret) = to.call(data);
        if (!ok) {
            assembly {
                revert(add(ret, 32), mload(ret))
            }
        }
    }
}

/// A company at the copies book (s1.1 seventh item, s1.3): a proposal that
/// calls `record` or `strike` reads structural, executes on a majority
/// alone and is no manager's to post; what it records stands under the
/// company; a replacement is a strike and a record in one proposal; a call
/// another contract makes for the company records under that contract and
/// nothing under the company; a call with value is refused.
contract CopiesCompany is ChelekBase {
    uint256 internal constant OTHER = 10;

    ChelekCopies internal copies;
    Chelek internal co;
    address internal Y = address(0xB0001);
    address internal Y2 = address(0xB0002);
    address internal M = address(0x11A);

    event Recorded(address indexed company, uint256 indexed chain, address copy);
    event Struck(address indexed company, uint256 indexed chain, address copy);

    function setUp() public {
        setUpBase();
        copies = ChelekCopies(deployThrough(keccak256("chelek/1/copies"), type(ChelekCopies).creationCode));
        co = foundDefault(); // A 10, B 6, C 4
    }

    function _structural(uint256 id) internal view returns (bool s) {
        (,, s,,,,,,,,) = co.proposalOf(id);
    }

    function _state(uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(id);
    }

    function _appoint(address m) internal {
        string[] memory tags = new string[](1);
        tags[0] = "chains";
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (m, tags))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function test_aRecordByProposal_isStructural_andTakesAMajority() public {
        uint256 id = post(co, C, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))));
        assertTrue(_structural(id));
        warpPast(co, id);
        // the window passes in silence: no majority, no record
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.finalize(id);
        vm.prank(A);
        co.affirm(id); // 10 of 20: half is no majority
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(C);
        co.affirm(id); // 14 of 20
        vm.expectEmit(true, true, false, true, address(copies));
        emit Recorded(address(co), OTHER, Y);
        co.executeProposal(id);
        assertEq(copies.copyOf(address(co), OTHER), Y, "recorded under the company");
        uint256[] memory cs = copies.chainsOf(address(co));
        assertEq(cs.length, 1);
        assertEq(cs[0], OTHER);
    }

    function test_aStrikeByProposal_isStructural_andTakesAMajority() public {
        uint256 id = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        uint256 s = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.strike, (OTHER))));
        assertTrue(_structural(s));
        warpPast(co, s);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(s);
        vm.prank(B);
        co.affirm(s);
        vm.prank(C);
        co.affirm(s); // 10 of 20
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(s);
        vm.prank(A);
        co.affirm(s);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Struck(address(co), OTHER, Y);
        co.executeProposal(s);
        assertEq(copies.copyOf(address(co), OTHER), address(0));
        assertEq(copies.chainsOf(address(co)).length, 0);
    }

    function test_aManagerPostsNeitherARecordNorAStrike() public {
        _appoint(M);
        vm.startPrank(M);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(0, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))), address(0), 0, noIssue(), 0);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(0, oneCall(address(copies), abi.encodeCall(ChelekCopies.strike, (OTHER))), address(0), 0, noIssue(), 0);
        // nor hidden behind a silent call in the same proposal
        Chelek.Call[] memory two = new Chelek.Call[](2);
        two[0] = Chelek.Call(address(copies), 0, abi.encodeCall(ChelekCopies.copyOf, (address(co), OTHER)));
        two[1] = Chelek.Call(address(copies), 0, abi.encodeCall(ChelekCopies.strike, (OTHER)));
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(0, two, address(0), 0, noIssue(), 0);
        // a read of the book is the manager's to post
        co.propose(0, oneCall(address(copies), abi.encodeCall(ChelekCopies.copyOf, (address(co), OTHER))), address(0), 0, noIssue(), 0);
        vm.stopPrank();
    }

    function test_aReplacement_isAStrikeThenARecord_inOneProposal() public {
        uint256 id = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        Chelek.Call[] memory two = new Chelek.Call[](2);
        two[0] = Chelek.Call(address(copies), 0, abi.encodeCall(ChelekCopies.strike, (OTHER)));
        two[1] = Chelek.Call(address(copies), 0, abi.encodeCall(ChelekCopies.record, (OTHER, Y2)));
        uint256 r = post(co, A, two);
        assertTrue(_structural(r));
        vm.prank(A);
        co.affirm(r);
        vm.prank(B);
        co.affirm(r);
        warpPast(co, r);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Struck(address(co), OTHER, Y);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Recorded(address(co), OTHER, Y2);
        co.executeProposal(r);
        assertEq(copies.copyOf(address(co), OTHER), Y2);
        assertEq(copies.chainsOf(address(co)).length, 1);
        // a record over the record, without the strike, fails the whole proposal
        uint256 bad = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))));
        vm.prank(A);
        co.affirm(bad);
        vm.prank(B);
        co.affirm(bad);
        warpPast(co, bad);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekCopies.AlreadyRecorded.selector))
        );
        co.executeProposal(bad);
        assertEq(copies.copyOf(address(co), OTHER), Y2);
    }

    function test_aCompanyRecordOfItsOwnChain_failsTheProposal() public {
        uint256 id = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (vm.getChainId(), Y))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekCopies.OwnChain.selector))
        );
        co.executeProposal(id);
        assertTrue(_state(id) == Chelek.State.Pending);
    }

    /// Another contract calling for the company records under itself: the silent
    /// proposal that has it call goes through, and the company is recorded nowhere.
    function test_anotherContractCallingForTheCompany_recordsUnderItself() public {
        Forwarder f = new Forwarder();
        bytes memory inner = abi.encodeCall(ChelekCopies.record, (OTHER, Y));
        uint256 id = post(co, A, oneCall(address(f), abi.encodeCall(Forwarder.forward, (address(copies), inner))));
        assertFalse(_structural(id), "the forwarder's selector is no structural one");
        warpPast(co, id);
        vm.expectEmit(true, true, false, true, address(copies));
        emit Recorded(address(f), OTHER, Y);
        co.executeProposal(id); // silent: no affirmation at all
        assertEq(copies.copyOf(address(co), OTHER), address(0), "nothing under the company");
        assertEq(copies.chainsOf(address(co)).length, 0);
        assertEq(copies.copyOf(address(f), OTHER), Y, "under the forwarder");
        // and an outsider's own call records under the outsider
        vm.prank(address(0xBAD));
        copies.record(OTHER, Y2);
        assertEq(copies.copyOf(address(co), OTHER), address(0));
        // the company's own structural record stands beside them
        uint256 s = post(co, A, oneCall(address(copies), abi.encodeCall(ChelekCopies.record, (OTHER, Y))));
        vm.prank(A);
        co.affirm(s);
        vm.prank(B);
        co.affirm(s);
        warpPast(co, s);
        co.executeProposal(s);
        assertEq(copies.copyOf(address(co), OTHER), Y);
        // a silent strike through the forwarder touches the forwarder's record alone
        uint256 t = post(
            co, A, oneCall(address(f), abi.encodeCall(Forwarder.forward, (address(copies), abi.encodeCall(ChelekCopies.strike, (OTHER)))))
        );
        warpPast(co, t);
        co.executeProposal(t);
        assertEq(copies.copyOf(address(f), OTHER), address(0));
        assertEq(copies.copyOf(address(co), OTHER), Y);
    }

    function test_aRecordCarryingValue_failsTheProposal() public {
        vm.deal(address(co), 1 ether);
        Chelek.Call[] memory c = new Chelek.Call[](1);
        c[0] = Chelek.Call(address(copies), 1, abi.encodeCall(ChelekCopies.record, (OTHER, Y)));
        uint256 id = post(co, A, c);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, ""));
        co.executeProposal(id);
        assertEq(copies.copyOf(address(co), OTHER), address(0));
        assertEq(address(copies).balance, 0);
    }
}
