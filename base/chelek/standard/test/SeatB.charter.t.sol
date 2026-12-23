// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekClock} from "../src/ChelekClock.sol";

/// Reader seat B: the charter's three new passages against the contract, second by second.
contract SeatBCharterProse is ChelekBase {
    Chelek internal co;

    function setUp() public {
        setUpBase();
        co = foundDefault();
    }

    function _times(uint256 id) internal view returns (uint256 d, uint256 e) {
        (,,, d, e,,,,,,) = co.proposalOf(id);
    }

    function _state(uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(id);
    }

    function _plain() internal returns (uint256) {
        return post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
    }

    /// s8 The chain's clock: an objection is held against the deadline, admitted from the
    /// posting second through deadline - 1, refused at the deadline second and after.
    function test_C2_objection_window() public {
        uint256 id = _plain();
        (uint256 d, uint256 e) = _times(id);
        uint256 s = vm.snapshotState();
        vm.prank(C);
        co.object(id); // at the posting second
        assertTrue(_state(id) == Chelek.State.Objected);
        vm.revertToState(s);
        vm.warp(d - 1);
        s = vm.snapshotState();
        vm.prank(C);
        co.object(id);
        assertTrue(_state(id) == Chelek.State.Objected);
        vm.revertToState(s);
        vm.warp(d);
        vm.prank(C);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        co.object(id);
        vm.warp(e + 1);
        vm.prank(C);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        co.object(id);
    }

    /// s8 The chain's clock: finalization holds the deadline and the expiry, both seconds admitted.
    function test_C2_finalize_window() public {
        uint256 id = _plain();
        (uint256 d, uint256 e) = _times(id);
        vm.warp(d - 1);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.finalize(id);
        vm.warp(d);
        uint256 s = vm.snapshotState();
        co.finalize(id);
        assertTrue(_state(id) == Chelek.State.Final);
        vm.revertToState(s);
        vm.warp(e);
        s = vm.snapshotState();
        co.finalize(id);
        assertTrue(_state(id) == Chelek.State.Final);
        co.executeProposal(id); // a final act at its expiry second
        assertTrue(_state(id) == Chelek.State.Executed);
        vm.revertToState(s);
        vm.warp(e + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.finalize(id);
    }

    /// s8 The chain's clock: execution holds the deadline (short of unanimity) and the expiry.
    function test_C2_execution_window() public {
        uint256 id = _plain();
        (uint256 d, uint256 e) = _times(id);
        vm.warp(d - 1);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        vm.warp(d);
        uint256 s = vm.snapshotState();
        co.executeProposal(id);
        assertTrue(_state(id) == Chelek.State.Executed);
        vm.revertToState(s);
        vm.warp(e);
        s = vm.snapshotState();
        co.executeProposal(id);
        vm.revertToState(s);
        vm.warp(e + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id);
        // a final proposal: the expiry alone is read at its execution
        uint256 id2 = _plain();
        (uint256 d2, uint256 e2) = _times(id2);
        vm.warp(d2);
        co.finalize(id2);
        vm.warp(e2 + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id2);
    }

    /// s5.6 against the standing issue: unanimity before the deadline is refused while a
    /// finalized issue stands (BeforeDeadline), so "unless every seat has affirmed" is not sufficient.
    function test_s5_6_unanimityRefusedWhileAnIssueStands() public {
        // a free issue, holder = payer, structural: majority A + B
        Chelek.Issue[] memory iss = new Chelek.Issue[](1);
        iss[0] = Chelek.Issue(C, C, 1, 0);
        vm.prank(A);
        uint256 mint = co.propose(0, noCalls(), address(tok), 0, iss, keccak256("mint"));
        vm.prank(A);
        co.affirm(mint);
        vm.prank(B);
        co.affirm(mint);
        (uint256 dm,) = _times(mint);
        vm.warp(dm);
        co.finalize(mint);
        assertEq(co.standing(), mint + 1);
        uint256 id = _plain();
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id); // every seat
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
    }

    /// s8 Lineage: a vessel whose pointer is aimed posts and performs no further proposal; what
    /// arrives there afterwards (at the ledger, at the wallet, at the company's own address) is
    /// its holders' to claim.
    function test_C1_closedVessel() public {
        uint256 pending = _plain();
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x5EC0)))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(co.successor(), address(0x5EC0));
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(pending);
        // arrivals after the closing
        tok.mint(co.ledger(), 2000);
        tok.mint(co.wallet(), 1000);
        tok.mint(address(co), 400);
        co.rescue(address(tok));
        ChelekWallet wal = ChelekWallet(co.wallet());
        vm.prank(C);
        wal.sweep(address(tok));
        co.withdrawFor(A, address(tok));
        co.withdrawFor(B, address(tok));
        co.withdrawFor(C, address(tok));
        assertEq(tok.balanceOf(FA), 1700); // 10 of 20 seats of 3400
        assertEq(tok.balanceOf(FB), 1020);
        assertEq(tok.balanceOf(FC), 680);
    }

    /// s9: the three places the company asks the calculator; with the calculator's code gone, the
    /// founded company's walk, bound (on a partial mask) and schedule change all fail OrganFailed.
    function test_C3_threeQuestions() public {
        address calc = create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        vm.etch(calc, "");
        vm.expectRevert(Chelek.OrganFailed.selector);
        co.calendarBound();
        vm.expectRevert(Chelek.OrganFailed.selector);
        co.walk(block.timestamp, 100);
        vm.prank(A);
        vm.expectRevert(Chelek.OrganFailed.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
    }
}
