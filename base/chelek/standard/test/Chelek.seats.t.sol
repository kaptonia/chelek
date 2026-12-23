// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// An operator of the kind a book is: it moves seats it was allowed.
contract Mover {
    function move(Chelek co, address from, address to, uint256 n) external {
        co.transferSeatsFrom(from, to, n);
    }
}

/// The seat allowance: `approveSeats`, `seatAllowance`, `transferSeatsFrom`,
/// and the ninth structural selector (proposal/1 s4.2).
contract ChelekSeats is ChelekBase {
    event Transferred(address indexed from, address indexed to, uint256 seats);
    event SeatsApproved(address indexed holder, address indexed operator, uint256 seats);

    Chelek internal co;
    address internal D = address(0xD);
    address internal OP = address(0x0909);

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4
    }

    function _passMajority(Chelek c, Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(c, A, calls);
        vm.prank(A);
        c.affirm(id);
        vm.prank(B);
        c.affirm(id);
        warpPast(c, id);
        c.executeProposal(id);
    }

    // ---- the allowance ----

    function test_approve_setsOverwritesAndWithdraws() public {
        assertEq(co.seatAllowance(A, OP), 0);
        vm.expectEmit(true, true, false, true, address(co));
        emit SeatsApproved(A, OP, 4);
        vm.prank(A);
        co.approveSeats(OP, 4);
        assertEq(co.seatAllowance(A, OP), 4);
        vm.prank(A);
        co.approveSeats(OP, 9); // set, never added to
        assertEq(co.seatAllowance(A, OP), 9);
        assertEq(co.seatAllowance(OP, A), 0); // one direction
        assertEq(co.seatAllowance(B, OP), 0); // one holder
        vm.prank(A);
        co.approveSeats(OP, 0);
        assertEq(co.seatAllowance(A, OP), 0);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 1);
    }

    function test_approve_zeroOperatorRefused() public {
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.approveSeats(address(0), 1);
    }

    function test_approve_moreThanHeld_movesOnlyWhatIsHeld() public {
        vm.prank(C);
        co.approveSeats(OP, 100);
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(C, D, 5);
        vm.prank(OP);
        co.transferSeatsFrom(C, D, 4);
        assertFalse(co.holds(C));
        assertEq(co.seatsOf(D), 4);
        assertEq(co.seatAllowance(C, OP), 96);
    }

    function test_transferFrom_movesAndDecrements() public {
        vm.prank(A);
        co.approveSeats(OP, 5);
        vm.expectEmit(true, true, false, true, address(co));
        emit Transferred(A, D, 3);
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(co.seatsOf(D), 3);
        assertEq(co.holders().length, 4);
        assertEq(co.seatCount(), 20);
        assertEq(co.seatAllowance(A, OP), 2);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 3);
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 2);
        assertEq(co.seatAllowance(A, OP), 0);
    }

    function test_transferFrom_strangerAndHolderThemselvesNeedTheAllowance() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 1);
        vm.prank(A); // the holder's own road is transferSeats
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 1);
        vm.prank(B); // another holder's allowance is not this one's
        co.approveSeats(OP, 6);
        vm.prank(OP);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 1);
    }

    function test_transferFrom_everyRefusalOfTransfer() public {
        vm.prank(A);
        co.approveSeats(OP, 10);
        address w = co.wallet();
        address l = co.ledger();
        address[5] memory bad = [address(0), A, address(co), w, l];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(OP);
            vm.expectRevert(Chelek.ZeroAddress.selector);
            co.transferSeatsFrom(A, bad[i], 1);
        }
        vm.prank(OP);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, D, 0);
        // a refused move spends nothing of the allowance
        assertEq(co.seatAllowance(A, OP), 10);
        assertEq(co.seatsOf(A), 10);
    }

    function test_transferFrom_checkpointsBothSides() public {
        tok.mint(co.ledger(), 2000);
        co.book(address(tok)); // A 1000, B 600, C 400
        vm.prank(A);
        co.approveSeats(OP, 5);
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 5);
        tok.mint(co.ledger(), 2000);
        co.book(address(tok)); // A 5, D 5 of 20: 500 each
        assertEq(co.attributed(A, address(tok)), 1500);
        assertEq(co.attributed(D, address(tok)), 500);
        assertEq(co.attributed(B, address(tok)), 1200);
        co.withdrawFor(A, address(tok));
        co.withdrawFor(D, address(tok));
        assertEq(tok.balanceOf(FA), 1500); // A's funding wallet, no payout named
        assertEq(tok.balanceOf(D), 500);
    }

    function test_logicItselfRefuses() public {
        vm.expectRevert(Chelek.NotFounded.selector);
        logic.approveSeats(OP, 1);
        vm.expectRevert(Chelek.NotFounded.selector);
        logic.transferSeatsFrom(A, D, 1);
    }

    /// The operator's road and the holder's own leave the same table.
    function testFuzz_transferFromEqualsTransfer(uint8 who, uint8 toSeed, uint8 n, uint8 allowance) public {
        CharterValues memory cv = defaultCharter();
        cv.charterHash = keccak256("twin");
        Chelek twin = foundCompany(cv);
        address[3] memory hs = [A, B, C];
        address from = hs[who % 3];
        address[6] memory tos = [A, B, C, D, address(0), address(co)];
        address to = tos[toSeed % 6];
        address toTwin = to == address(co) ? address(twin) : to;

        vm.prank(from);
        (bool ok1,) = address(co).call(abi.encodeCall(Chelek.transferSeats, (to, n)));

        vm.prank(from);
        twin.approveSeats(OP, allowance);
        vm.prank(OP);
        (bool ok2,) = address(twin).call(abi.encodeCall(Chelek.transferSeatsFrom, (from, toTwin, n)));

        if (allowance < n) {
            assertFalse(ok2);
            return;
        }
        assertEq(ok1, ok2);
        assertEq(co.seatCount(), twin.seatCount());
        assertEq(co.holders().length, twin.holders().length);
        for (uint256 i = 0; i < 3; i++) {
            assertEq(co.seatsOf(hs[i]), twin.seatsOf(hs[i]));
        }
        assertEq(co.seatsOf(D), twin.seatsOf(D));
        assertEq(twin.seatAllowance(from, OP), ok2 ? uint256(allowance) - n : uint256(allowance));
    }

    // ---- the ninth structural selector ----

    function test_structural_approveSeats() public {
        uint256 id = post(co, A, oneCall(address(0x77), abi.encodeCall(Chelek.approveSeats, (OP, 1))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        // the operator's move and an operator's own functions are not
        id = post(co, A, oneCall(address(0x77), abi.encodeCall(Chelek.transferSeatsFrom, (A, D, 1))));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
        id = post(co, A, oneCall(address(0x77), abi.encodeCall(Mover.move, (co, A, D, 1))));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
    }

    function test_structural_managerCannotPostAnApproval() public {
        address M = address(0x11A);
        string[] memory tags = new string[](1);
        tags[0] = "desk";
        _passMajority(co, oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));
        vm.prank(M);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(
            0, oneCall(address(0x77), abi.encodeCall(Chelek.approveSeats, (OP, 1))), address(0), 0, noIssue(), 0
        );
    }

    /// A company holding seats at an upper table: the allowance by a
    /// majority, and after it a sale within the allowance on silence.
    function test_company_allowsByMajority_thenMovesOnSilence() public {
        CharterValues memory cv = defaultCharter();
        cv.charterHash = keccak256("upper");
        cv.holders = new Chelek.Holder[](2);
        cv.holders[0] = Chelek.Holder(D, 10);
        cv.holders[1] = Chelek.Holder(address(co), 10);
        Chelek upper = foundCompany(cv);
        Mover mover = new Mover();

        // without the allowance the silent act fails and the proposal stands
        uint256 early = post(co, A, oneCall(address(mover), abi.encodeCall(Mover.move, (upper, address(co), B, 2))));
        warpPast(co, early);
        vm.expectRevert();
        co.executeProposal(early);
        assertEq(upper.seatsOf(address(co)), 10);

        // exactly half is no majority: A alone (10 of 20) does not carry it
        uint256 id = post(co, A, oneCall(address(upper), abi.encodeCall(Chelek.approveSeats, (address(mover), 4))));
        vm.prank(A);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id);
        assertEq(upper.seatAllowance(address(co), address(mover)), 4);

        // within the allowance: no affirmation, the window, and it moves
        co.executeProposal(early);
        assertEq(upper.seatsOf(address(co)), 8);
        assertEq(upper.seatsOf(B), 2);
        assertEq(upper.seatAllowance(address(co), address(mover)), 2);

        // beyond what is left: refused, the seats stay
        uint256 late = post(co, A, oneCall(address(mover), abi.encodeCall(Mover.move, (upper, address(co), B, 3))));
        warpPast(co, late);
        vm.expectRevert();
        co.executeProposal(late);
        assertEq(upper.seatsOf(address(co)), 8);
    }

    /// A company's sale as one proposal: the allowance, the operator's
    /// move, the allowance withdrawn. Nothing outlives the execution, so
    /// a later silent act finds no allowance and a manager moves no seat.
    function test_company_saleClosesItsAllowance() public {
        CharterValues memory cv = defaultCharter();
        cv.charterHash = keccak256("upper");
        cv.holders = new Chelek.Holder[](2);
        cv.holders[0] = Chelek.Holder(D, 10);
        cv.holders[1] = Chelek.Holder(address(co), 10);
        Chelek upper = foundCompany(cv);
        Mover mover = new Mover();
        address M = address(0x11A);
        string[] memory tags = new string[](1);
        tags[0] = "desk";
        _passMajority(co, oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));

        // allow four, sell two of them, withdraw what is left
        Chelek.Call[] memory sale = new Chelek.Call[](3);
        sale[0] = Chelek.Call(address(upper), 0, abi.encodeCall(Chelek.approveSeats, (address(mover), 4)));
        sale[1] = Chelek.Call(address(mover), 0, abi.encodeCall(Mover.move, (upper, address(co), B, 2)));
        sale[2] = Chelek.Call(address(upper), 0, abi.encodeCall(Chelek.approveSeats, (address(mover), 0)));

        // the manager cannot post it: it carries the ninth selector
        vm.prank(M);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(0, sale, address(0), 0, noIssue(), 0);

        _passMajority(co, sale);
        assertEq(upper.seatsOf(address(co)), 8);
        assertEq(upper.seatsOf(B), 2);
        assertEq(upper.seatAllowance(address(co), address(mover)), 0);

        // the manager's silent act afterwards moves nothing
        vm.prank(M);
        uint256 id = co.propose(
            0, oneCall(address(mover), abi.encodeCall(Mover.move, (upper, address(co), M, 1))), address(0), 0, noIssue(), 0
        );
        warpPast(co, id);
        vm.expectRevert();
        co.executeProposal(id);
        assertEq(upper.seatsOf(address(co)), 8);
        assertEq(upper.seatsOf(M), 0);
    }
}
