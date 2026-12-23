// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {VulnBase} from "./VulnBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {MockERC20} from "./MockERC20.sol";

/// An operator a holder chose: moves what it was allowed.
contract Operator {
    function move(Chelek c, address from, address to, uint256 n) external {
        c.transferSeatsFrom(from, to, n);
    }
}

/// The company's seat allowance against the refusals of `transferSeats`,
/// the attribution under an operator's move, and the allowance race.
contract VulnSeats is VulnBase {
    Operator internal op;

    function setUp() public {
        setUpVuln();
        op = new Operator();
    }

    function _err(address target, bytes memory data, address from) internal returns (bytes memory ret) {
        bool ok;
        vm.prank(from);
        (ok, ret) = target.call(data);
        assertFalse(ok);
    }

    /// Every refusal of `transferSeats`, met through `transferSeatsFrom`
    /// with an ample allowance, answers the same error and spends nothing.
    function test_seats_everyRefusal_sameError_noAllowanceSpent() public {
        vm.prank(A);
        co.approveSeats(address(op), 1000);
        address[6] memory tos = [address(0), A, address(co), co.wallet(), co.ledger(), B];
        uint256[6] memory ns = [uint256(1), 1, 1, 1, 1, 0];
        for (uint256 i = 0; i < tos.length; i++) {
            bytes memory own = _err(address(co), abi.encodeCall(Chelek.transferSeats, (tos[i], ns[i])), A);
            bytes memory viaOp =
                _err(address(op), abi.encodeCall(Operator.move, (co, A, tos[i], ns[i])), address(this));
            assertEq(keccak256(own), keccak256(viaOp));
            assertEq(co.seatAllowance(A, address(op)), 1000);
        }
        // more than held
        bytes memory o2 = _err(address(co), abi.encodeCall(Chelek.transferSeats, (B, 11)), A);
        bytes memory v2 = _err(address(op), abi.encodeCall(Operator.move, (co, A, B, 11)), address(this));
        assertEq(keccak256(o2), keccak256(v2));
        assertEq(co.seatAllowance(A, address(op)), 1000);
        // an unfounded table accepts no allowance at all
        address shell = deployThrough(keccak256("seats shell"), proxyInitcode(address(logic)));
        vm.prank(A);
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(shell).approveSeats(address(op), 1);
        // the holder itself, without an allowance to itself, cannot use the operator's road
        vm.prank(A);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, B, 1);
    }

    struct Path {
        uint256 a;
        uint256 b;
        uint256 owed;
        uint256 clock;
    }

    function _play(bool viaOperator) internal returns (Path memory r) {
        MockERC20 t = tok;
        t.mint(co.ledger(), 1000);
        co.book(address(t));
        if (viaOperator) {
            vm.prank(A);
            co.approveSeats(address(op), 3);
            op.move(co, A, B, 3);
        } else {
            vm.prank(A);
            co.transferSeats(B, 3);
        }
        t.mint(co.ledger(), 777);
        co.book(address(t));
        uint256 a0 = t.balanceOf(FA);
        uint256 b0 = t.balanceOf(FB);
        co.withdrawFor(A, address(t));
        co.withdrawFor(B, address(t));
        r.a = t.balanceOf(FA) - a0;
        r.b = t.balanceOf(FB) - b0;
        r.owed = co.owed(address(t));
        r.clock = co.bookingCount(address(t));
    }

    /// The same history once by the holder's own move and once by an
    /// operator's: the same attribution to the unit.
    function test_seats_attributionUnderTheOperator_bitForBit() public {
        uint256 snap = vm.snapshotState();
        Path memory own = _play(false);
        vm.revertToState(snap);
        Path memory viaOp = _play(true);
        assertEq(own.a, viaOp.a);
        assertEq(own.b, viaOp.b);
        assertEq(own.owed, viaOp.owed);
        assertEq(own.clock, viaOp.clock);
        assertGt(own.a, 0);
        assertGt(own.b, 0);
    }

    /// The allowance race: a holder lowering a generic operator's allowance
    /// can be front-run by that operator (5 then 1: 6 moved). The holder chose
    /// the operator. At the book the race does not exist: the book moves only
    /// its caller's seats, so no third party can spend the 5 before the
    /// holder lowers it.
    function test_seats_theAllowanceRace_genericOperatorYes_bookNo() public {
        vm.prank(A);
        co.approveSeats(address(op), 5);
        op.move(co, A, S, 5); // the front-run
        vm.prank(A);
        co.approveSeats(address(op), 1);
        op.move(co, A, S, 1);
        assertEq(co.seatsOf(S), 6);
        // the book: A's allowance stands at 4; a stranger's sale moves the stranger's seats only
        vm.prank(A);
        co.approveSeats(address(book), 4);
        uint256 id = placeBid(X, 1, 4);
        vm.prank(S);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        book.sell(address(tok), 4, 0, nobody(), one(id), S);
        assertEq(co.seatsOf(A), 4);
        assertEq(co.seatAllowance(A, address(book)), 4);
    }
}
