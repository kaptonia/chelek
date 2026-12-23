// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {SuccessionStub} from "./Chelek.finality.t.sol";

/// The operator's hold (`holdSeats`, `releaseSeats`, `heldSeats`): seats on
/// hold stay their holder's in every respect and are moved by the holding
/// operator alone; nothing else at the table notices a hold.
contract ChelekHold is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    event SeatsHeld(address indexed holder, address indexed operator, uint256 seats);
    event Transferred(address indexed from, address indexed to, uint256 seats);

    Chelek internal co;
    address internal D = address(0xD);
    address internal OP = address(0x0909);
    address internal OP2 = address(0x0A0A);

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4
    }

    function _held(address holder, address operator) internal view returns (uint256 byOp, uint256 all) {
        (byOp, all) = co.heldSeats(holder, operator);
    }

    function _hold(address holder, address operator, uint256 allowance, uint256 n) internal {
        vm.prank(holder);
        co.approveSeats(operator, allowance);
        vm.prank(operator);
        co.holdSeats(holder, n);
    }

    function test_hold_takesFromTheAllowanceAndLeavesTheSeatsTheHolders() public {
        vm.prank(A);
        co.approveSeats(OP, 6);
        vm.expectEmit(true, true, false, true, address(co));
        emit SeatsHeld(A, OP, 4);
        vm.prank(OP);
        co.holdSeats(A, 4);
        assertEq(co.seatAllowance(A, OP), 2);
        (uint256 byOp, uint256 all) = _held(A, OP);
        assertEq(byOp, 4);
        assertEq(all, 4);
        assertEq(co.seatsOf(A), 10);
        assertTrue(co.holds(A));
        assertEq(co.seatsOf(OP), 0);
        assertEq(co.seatCount(), 20);
        assertEq(co.holders().length, 3);
    }

    function test_hold_heldSeatsMoveByTheirOperatorAlone() public {
        _hold(A, OP, 6, 4); // two of the allowance left over
        // the holder moves what is free and no more
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(D, 7);
        vm.prank(A);
        co.transferSeats(D, 6);
        assertEq(co.seatsOf(A), 4);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(D, 1);
        // another operator's allowance reaches none of them
        vm.prank(A);
        co.approveSeats(OP2, 4);
        vm.prank(OP2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, D, 1);
        vm.prank(OP2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 1);
        // nor does another operator's release
        vm.prank(OP2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(A, D, 1);
        // nor the holding operator's own leftover allowance: what it holds it releases
        assertEq(co.seatAllowance(A, OP), 2);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, D, 1);
        assertEq(co.seatAllowance(A, OP), 2); // a refused move spends none
        vm.expectEmit(true, true, false, true, address(co));
        emit SeatsHeld(A, OP, 1);
        vm.expectEmit(true, true, false, true, address(co));
        emit Transferred(A, D, 3);
        vm.prank(OP);
        co.releaseSeats(A, D, 3);
        assertEq(co.seatsOf(A), 1);
        assertEq(co.seatsOf(D), 9);
        (uint256 byOp, uint256 all) = _held(A, OP);
        assertEq(byOp, 1);
        assertEq(all, 1);
    }

    function test_hold_releaseToTheHolderFreesThem() public {
        _hold(A, OP, 6, 4);
        vm.prank(OP);
        co.releaseSeats(A, A, 4);
        (uint256 byOp, uint256 all) = _held(A, OP);
        assertEq(byOp, 0);
        assertEq(all, 0);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatAllowance(A, OP), 2); // what the hold took is not given back
        vm.prank(A);
        co.transferSeats(D, 10);
        assertEq(co.seatsOf(D), 10);
    }

    function test_hold_refusals() public {
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.holdSeats(A, 1);
        vm.prank(A);
        co.approveSeats(OP, 100);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 0);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 11);
        vm.prank(OP);
        co.holdSeats(A, 10);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.holdSeats(A, 1); // nothing free
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(A, D, 0);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(A, D, 11);
        vm.prank(OP);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.releaseSeats(A, address(0), 1);
        vm.prank(OP);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.releaseSeats(A, address(co), 1);
        (uint256 byOp,) = _held(A, OP);
        assertEq(byOp, 10); // a refused release let nothing go
        // an operator whose record has moved on holds and releases nothing
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        SuccessionStub(SUCCESSION).handOn(OP, OP2);
        vm.prank(OP);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.releaseSeats(A, A, 1);
        vm.prank(OP);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.holdSeats(B, 1);
    }

    function test_hold_twoOperatorsStandApart() public {
        _hold(A, OP, 3, 3);
        _hold(A, OP2, 2, 2);
        (uint256 a1, uint256 all) = _held(A, OP);
        (uint256 a2,) = _held(A, OP2);
        assertEq(a1, 3);
        assertEq(a2, 2);
        assertEq(all, 5);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(A, D, 4);
        vm.prank(OP2);
        co.releaseSeats(A, D, 2);
        vm.prank(OP);
        co.releaseSeats(A, A, 3);
        (, all) = _held(A, OP);
        assertEq(all, 0);
        assertEq(co.seatsOf(A), 8);
    }

    /// A holder with every seat on hold is a holder as before: it posts,
    /// affirms, objects, dismisses, is paid, is pulled; a structural act
    /// counts its seats; and unanimity still completes consent on the spot.
    function test_hold_nothingElseAtTheTableChanges() public {
        _hold(A, OP, 10, 10);
        // income
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(FA), 1000);
        // the pen and the veto
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        vm.prank(A);
        co.object(id);
        vm.prank(A);
        co.dismiss(OP2);
        // a structural act: A's ten seats and B's six are its majority
        id = post(co, B, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
        // a contribution pulls A's shares from A's wallet as ever
        fund(FA, 100, address(co));
        fund(FB, 60, address(co));
        fund(FC, 40, address(co));
        vm.prank(C);
        id = co.propose(0, noCalls(), address(tok), 10, noIssue(), keccak256("file"));
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(tok.balanceOf(co.wallet()), 200);
        assertEq(tok.balanceOf(FA), 1000);
        // unanimity on any clock, a hold standing
        id = post(co, C, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", C)));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id); // before its deadline
        (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
        assertTrue(st == Chelek.State.Executed);
        (uint256 byOp,) = _held(A, OP);
        assertEq(byOp, 10);
    }

    function test_hold_currentKeyTakesOverOnlyWhatIsFree() public {
        address A2 = address(0xA2);
        _hold(A, OP, 4, 4);
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        SuccessionStub(SUCCESSION).handOn(A, A2);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 6);
        // the operator's release still moves what it holds, from the address it holds them at
        vm.prank(OP);
        co.releaseSeats(A, D, 4);
        assertEq(co.seatsOf(D), 4);
        assertEq(co.seatsOf(A), 0);
        assertEq(co.seatsOf(A2), 6);
    }
}
