// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// A call that fails until it is switched on.
contract Switch {
    bool public on;

    function flip() external {
        on = true;
    }

    function poke() external view {
        require(on, "off");
    }
}

/// Passage at the window's close beyond the judge's probes: what
/// `finalize` and `consentIssue` refuse once an act is dead; a finalized
/// act whose execution fails stays finalized and is fired again; an issue
/// executed without finalization never stands; a stand holds neither a
/// sweep nor a hold nor a transfer; one payer fires a gated issue and a
/// gift together; the upstream veto ends at the deadline second too; the
/// closed vessel keeps every entry the closure leaves open; the last act
/// waits out a standing issue.
contract ChelekPassage is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    Chelek internal co; // A 10, B 6, C 4
    address internal D = address(0xD);
    address internal E = address(0xE);
    address internal P = address(0x9A7E4);
    address internal OP = address(0x0909);

    function setUp() public {
        setUpBase();
        co = foundDefault();
    }

    function _state(Chelek c, uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = c.proposalOf(id);
    }

    function _times(Chelek c, uint256 id) internal view returns (uint256 deadline, uint256 expiry) {
        (,,, deadline, expiry,,,,,,) = c.proposalOf(id);
    }

    function _plain(address who) internal returns (uint256 id) {
        id = post(co, who, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", who)));
    }

    function _affirmAB(uint256 id) internal {
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    function _issues(Chelek.Issue[] memory i) internal returns (uint256 id) {
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, i, keccak256("file"));
        _affirmAB(id);
    }

    function _one(address holder, address payer, uint256 seats) internal returns (uint256) {
        Chelek.Issue[] memory i = new Chelek.Issue[](1);
        i[0] = Chelek.Issue(holder, payer, seats, 0);
        return _issues(i);
    }

    function test_finalize_andConsent_refuseADeadAct() public {
        uint256 objected = _plain(A);
        uint256 executed = _plain(B);
        uint256 issue = _one(D, P, 1);
        vm.prank(C);
        co.object(objected);
        warpPast(co, executed);
        co.executeProposal(executed);
        vm.expectRevert(Chelek.NotPending.selector);
        co.finalize(objected);
        vm.expectRevert(Chelek.NotPending.selector);
        co.finalize(executed);
        vm.prank(P);
        co.consentIssue(issue); // pending: taken
        co.finalize(issue);
        vm.prank(P);
        co.consentIssue(issue); // finalized: taken
        vm.prank(P);
        co.executeProposal(issue);
        vm.prank(P);
        vm.expectRevert(Chelek.NotPending.selector);
        co.consentIssue(issue);
        vm.prank(P);
        vm.expectRevert(Chelek.NotPending.selector);
        co.consentIssue(objected);
        vm.expectRevert(Chelek.NoProposal.selector);
        co.finalize(99);
    }

    /// Passage is fixed at the finalization; what execution still asks
    /// (the contribution's pulls, the calls succeeding) may fail, and the
    /// act stays finalized to be fired again inside its window, and is
    /// dead after its expiry.
    function test_aFinalizedActWhoseExecutionFails_staysFinalAndFiresAgain() public {
        Switch sw = new Switch();
        // a contribution with a call: C's funding wallet has not accepted, and the call fails
        vm.prank(C);
        co.bindWallet(address(0xFC2), address(0));
        fund(FA, 100, address(co));
        fund(FB, 60, address(co));
        fund(address(0xFC2), 40, address(co));
        vm.prank(A);
        uint256 id = co.propose(
            0, oneCall(address(sw), abi.encodeCall(Switch.poke, ())), address(tok), 10, noIssue(), keccak256("c")
        );
        (uint256 deadline, uint256 expiry) = _times(co, id);
        vm.warp(deadline);
        co.finalize(id);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Final);
        vm.prank(address(0xFC2));
        co.acceptFunding(C);
        vm.expectRevert(); // CallFailed: the switch is off
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Final);
        assertEq(tok.balanceOf(co.wallet()), 0);
        uint256 snap = vm.snapshotState();
        sw.flip();
        vm.warp(expiry);
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Executed);
        assertEq(tok.balanceOf(co.wallet()), 200);
        vm.revertToState(snap);
        sw.flip();
        vm.warp(expiry + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Final);
    }

    /// An issue fired straight from pending, past its deadline, never
    /// stands: the next issue finalizes at once.
    function test_anIssueFiredUnfinalized_neverStands() public {
        uint256 x = _one(D, D, 2);
        uint256 y = _one(E, E, 3);
        warpPast(co, y);
        co.executeProposal(x);
        assertEq(co.standing(), 0);
        // y was posted against twenty seats: it finalizes no more, and fires as a gift
        vm.expectRevert(Chelek.SeatsChanged.selector);
        co.finalize(y);
        co.executeProposal(y);
        assertEq(co.seatCount(), 25);
        uint256 z = _one(D, P, 1);
        warpPast(co, z);
        co.finalize(z);
        assertEq(co.standing(), z + 1);
    }

    /// A stand holds what moves the seat count and what runs ahead of its
    /// window, and nothing else: holders sweep, operators hold and release,
    /// seats change hands, claims are paid.
    function test_aStand_holdsNeitherTheSweepNorAHoldNorATransfer() public {
        uint256 x = _one(D, P, 4);
        warpPast(co, x);
        co.finalize(x);
        assertEq(co.standing(), x + 1);
        ChelekWallet w = ChelekWallet(co.wallet());
        tok.mint(address(w), 600);
        vm.prank(B);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        vm.prank(A);
        co.approveSeats(OP, 3);
        vm.prank(OP);
        co.holdSeats(A, 2);
        vm.prank(OP);
        co.releaseSeats(A, E, 2);
        vm.prank(C);
        co.transferSeats(E, 1);
        co.withdrawFor(B, address(tok));
        assertEq(tok.balanceOf(FB), 180);
        assertEq(co.seatCount(), 20);
        assertEq(co.standing(), x + 1);
        vm.prank(P);
        co.executeProposal(x);
        assertEq(co.seatCount(), 24);
    }

    /// One payer fires a gated issue and a gift posted together; anyone
    /// else is refused for the whole act.
    function test_aGatedIssueAndAGift_firedTogetherByTheOnePayer() public {
        Chelek.Issue[] memory i = new Chelek.Issue[](2);
        i[0] = Chelek.Issue(D, P, 2, 0);
        i[1] = Chelek.Issue(E, E, 3, 0);
        uint256 id = _issues(i);
        warpPast(co, id);
        vm.prank(E);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(P);
        co.executeProposal(id);
        assertEq(co.seatsOf(D), 2);
        assertEq(co.seatsOf(E), 3);
    }

    /// The upstream veto is the upper table's `object`: from the upper
    /// act's deadline second it is refused like any other.
    function test_theUpstreamVeto_endsAtTheUpperDeadline() public {
        CharterValues memory u = defaultCharter();
        u.charterHash = keccak256("an upper table");
        u.seats = 10;
        u.holders = new Chelek.Holder[](2);
        u.holders[0] = Chelek.Holder(address(co), 5);
        u.holders[1] = Chelek.Holder(D, 5);
        Chelek up = foundCompany(u);
        uint256 id = post(up, D, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", D)));
        (uint256 deadline,) = _times(up, id);
        vm.warp(deadline);
        vm.prank(A);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        co.objectUpstream(address(up), id, new address[](0));
        vm.warp(deadline - 1);
        vm.prank(A);
        co.objectUpstream(address(up), id, new address[](0));
        assertTrue(_state(up, id) == Chelek.State.Objected);
    }

    /// The closed vessel keeps open every entry the closure names: seats
    /// move by every road and are held and released, allowances and
    /// bindings are given, claims are taken whole and in slices, strays are
    /// rescued; only posting and performing are refused.
    function test_theClosedVessel_keepsEveryOtherEntryOpen() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x5C0C)))));
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        vm.prank(A);
        co.affirm(id);
        co.executeProposal(id);
        assertEq(co.successor(), address(0x5C0C));
        vm.prank(A);
        co.approveSeats(OP, 5);
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 1);
        vm.prank(OP);
        co.holdSeats(A, 2);
        vm.prank(OP);
        co.releaseSeats(A, D, 1);
        vm.prank(OP);
        co.releaseSeats(A, A, 1);
        vm.prank(B);
        co.transferSeats(D, 1);
        vm.prank(D);
        co.bindWallet(D, address(0));
        vm.prank(D);
        co.acceptFunding(D);
        tok.mint(co.ledger(), 2000);
        co.withdrawUpTo(D, address(tok), 1);
        co.withdrawFor(A, address(tok));
        tok.mint(address(co), 7);
        co.rescue(address(tok));
        assertEq(tok.balanceOf(co.ledger()), 2000 - tok.balanceOf(D) - tok.balanceOf(FA) + 7);
        assertEq(co.seatsOf(D), 3);
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), 0);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(id);
    }

    /// The bare last act with every seat present fires on the spot, but not
    /// while a finalized issue stands: then it waits out its window like
    /// every act, and fires at its deadline, after which the stand can never
    /// be fired.
    function test_theLastAct_waitsOutAStandingIssue() public {
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        uint256 x = _one(D, P, 4);
        warpPast(co, x);
        co.finalize(x);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(SUCCESSION, 0, abi.encodeCall(GaleedSuccessionBook.declare, (address(0x5C0C))));
        calls[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(0x5C0C))));
        uint256 id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        (uint256 deadline,) = _times(co, id);
        (, uint256 standsTo) = _times(co, x);
        assertLe(deadline, standsTo); // the stand outlasts the window here
        vm.warp(deadline);
        co.executeProposal(id);
        assertEq(co.successor(), address(0x5C0C));
        assertEq(GaleedSuccessionBook(SUCCESSION).pending(address(co)), address(0x5C0C));
        vm.prank(P);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(x);
        assertEq(co.seatCount(), 20);
    }

    /// The hold's release to another is a transfer under every refusal of
    /// `transferSeats`: the wallet, the ledger and the company take nothing.
    function test_aRelease_refusesTheCompanyAndItsOrgans() public {
        vm.prank(A);
        co.approveSeats(OP, 3);
        vm.prank(OP);
        co.holdSeats(A, 3);
        address[3] memory own = [address(co), co.wallet(), co.ledger()];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(OP);
            vm.expectRevert(Chelek.ZeroAddress.selector);
            co.releaseSeats(A, own[i], 1);
        }
        (uint256 byOp,) = co.heldSeats(A, OP);
        assertEq(byOp, 3);
    }
}
