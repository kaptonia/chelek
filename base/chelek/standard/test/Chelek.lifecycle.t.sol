// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";

contract Target {
    uint256 public hits;
    bytes public last;

    function poke(uint256 x) external {
        hits += x;
        last = msg.data;
    }

    function fail() external pure {
        revert("no");
    }
}

/// Founding, proposals in every currency, the windows, managers, succession.
contract ChelekLifecycle is ChelekBase {
    Chelek internal co;
    Target internal t;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        t = new Target();
    }

    // ---- founding (charter/1 s3, s6) ----

    function test_founded_atCharterAddress() public view {
        CharterValues memory c = defaultCharter();
        assertEq(address(co), companyAddress(c));
        assertEq(co.seatCount(), 20);
        assertEq(co.seatsOf(A), 10);
        assertEq(co.seatsOf(B), 6);
        assertEq(co.seatsOf(C), 4);
        assertTrue(co.holds(A));
        assertFalse(co.holds(FA));
        assertEq(co.charterHash(), c.charterHash);
        assertEq(co.window(), 10800);
        assertEq(co.calendarBound(), 241200);
        (uint256 offset,, uint256 watched) = co.schedule();
        assertEq(offset, 480);
        assertEq(watched, 2400);
        assertEq(co.LOGIC(), address(logic));
        assertEq(address(co).codehash, logic.PROXY_CODEHASH());
        assertEq(co.wallet().codehash, logic.WALLET_CODEHASH());
        assertEq(co.ledger().codehash, logic.LEDGER_CODEHASH());
        assertEq(ChelekLedger(co.ledger()).company(), address(co));
        assertEq(
            co.ledger(),
            create2Address(address(co), bytes32(uint256(1)), keccak256(proxyInitcode(address(ledgerLogic))))
        );
        assertEq(ChelekWallet(co.wallet()).company(), address(co));
        assertEq(co.wallet(), create2Address(address(co), bytes32(0), keccak256(proxyInitcode(address(walletLogic)))));
    }

    function test_found_refusesOtherValuesAtThisAddress() public {
        CharterValues memory c = defaultCharter();
        c.window = 7200; // another charter
        // a proxy at c's address, founded with the default charter's values: wrong address
        address b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        CharterValues memory d = defaultCharter();
        vm.expectRevert(Chelek.WrongAddress.selector);
        Chelek(b).found(d.charterHash, d.seats, d.window, d.offset, d.mask, d.holders);
        // and founded with its own values it succeeds, once
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        vm.expectRevert(Chelek.AlreadyFounded.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    function test_found_refusesBadValues() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("x");
        c.holders[0].seats = 9; // sum 19
        address b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.BadHolders.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        c = defaultCharter();
        c.charterHash = keccak256("y");
        c.mask = [
            uint256(0),
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0,
            0
        ];
        b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.BadMask.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        c = defaultCharter();
        c.charterHash = keccak256("z");
        c.mask[39] = uint256(1) << 96;
        b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.BadMask.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        c = defaultCharter();
        c.charterHash = keccak256("w");
        c.offset = 10080;
        b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.BadOffset.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        c = defaultCharter();
        c.charterHash = keccak256("v");
        c.holders[1].holder = A; // repeated
        b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.BadHolders.selector);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    function test_unfounded_refusesEverything() public {
        address b = deployThrough(keccak256("unfounded"), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(b).propose(0, noCalls(), address(0), 0, noIssue(), 0);
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(b).walk(0, 1);
        vm.prank(A);
        vm.expectRevert(Chelek.NotFounded.selector);
        Chelek(b).book(address(tok));
        // the views answer zero, and every act is refused
        assertEq(Chelek(b).seatCount(), 0);
        assertEq(Chelek(b).calendarBound(), 0);
    }

    // ---- costless acts on silence (concept volume, Governance 2) ----

    function test_costless_passesOnSilence() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (7))));
        (address proposer, Chelek.State st, bool structural, uint256 deadline, uint256 expiry,,,,,,) = co.proposalOf(id);
        assertEq(proposer, A);
        assertTrue(st == Chelek.State.Pending);
        assertFalse(structural);
        // posted Monday 09:00 under three hours: noon, expiry three
        assertEq(deadline, local(480, 0, 12, 0, 0));
        assertEq(expiry, local(480, 0, 15, 0, 0));
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        vm.warp(deadline);
        co.executeProposal(id); // anyone fires
        assertEq(t.hits(), 7);
        (, st,,,,,,,,,) = co.proposalOf(id);
        assertTrue(st == Chelek.State.Executed);
        vm.expectRevert(Chelek.NotPending.selector);
        co.executeProposal(id);
    }

    function test_objection_kills() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (1))));
        vm.prank(C);
        co.object(id);
        warpPast(co, id);
        vm.expectRevert(Chelek.NotPending.selector);
        co.executeProposal(id);
        (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
        assertTrue(st == Chelek.State.Objected);
        vm.prank(B);
        vm.expectRevert(Chelek.NotPending.selector);
        co.affirm(id);
    }

    function test_expiry_kills() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (1))));
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(id);
        vm.warp(expiry);
        co.executeProposal(id); // the last second
        id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (1))));
        (,,,, expiry,,,,,,) = co.proposalOf(id);
        vm.warp(expiry + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id);
    }

    function test_unanimity_passesAtOnce() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (3))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        (,,,,,,,,,, uint256 aff) = co.proposalOf(id);
        assertEq(aff, 16);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        vm.prank(C);
        co.affirm(id);
        co.executeProposal(id); // at three in the morning if it must
        assertEq(t.hits(), 3);
        vm.prank(A);
        vm.expectRevert(Chelek.NotPending.selector);
        co.affirm(id);
    }

    function test_affirmation_lapsesWithTheSeats() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (3))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.affirm(id);
        // C sells to a stranger before execution: the table as it stands has not all affirmed
        vm.prank(C);
        co.transferSeats(address(0xD), 4);
        (,,,,,,,,,, uint256 aff) = co.proposalOf(id);
        assertEq(aff, 16);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        vm.prank(address(0xD));
        co.affirm(id);
        co.executeProposal(id);
    }

    function test_affirm_twiceRefused() public {
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Target.poke, (3))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(A);
        vm.expectRevert(Chelek.AlreadyAffirmed.selector);
        co.affirm(id);
    }

    function test_calls_allOrNone() public {
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(t), 0, abi.encodeCall(Target.poke, (5)));
        calls[1] = Chelek.Call(address(t), 0, abi.encodeCall(Target.fail, ()));
        uint256 id = post(co, A, calls);
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSignature("Error(string)", "no"))
        );
        co.executeProposal(id);
        assertEq(t.hits(), 0);
        (, Chelek.State st,,,,,,,,,) = co.proposalOf(id);
        assertTrue(st == Chelek.State.Pending); // and may be fired again inside its window
    }

    function test_window_longerAdmitted_shorterRefused() public {
        vm.prank(A);
        uint256 id = co.propose(86400, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        (,,,,, uint256 w,,,,,) = co.proposalOf(id);
        assertEq(w, 86400);
        vm.prank(A);
        vm.expectRevert(Chelek.BadWindow.selector);
        co.propose(10799, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        vm.prank(A);
        id = co.propose(10800, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        (,,,,, w,,,,,) = co.proposalOf(id);
        assertEq(w, 10800);
    }

    function test_postedOutsideHours_clockStartsAtNine() public {
        vm.warp(local(480, 4, 23, 59, 59)); // Friday's last second
        uint256 id = post(co, A, oneCall(address(t), hex""));
        (,,, uint256 deadline, uint256 expiry,,,,,,) = co.proposalOf(id);
        assertEq(deadline, local(480, 7, 12, 0, 0));
        assertEq(expiry, local(480, 7, 15, 0, 0));
    }

    // ---- posting rights ----

    function test_strangerCannotPost() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        vm.prank(FA); // a funding wallet is no seat
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
    }

    function test_emptyProposalRefused() public {
        vm.prank(A);
        vm.expectRevert(Chelek.BadProposal.selector);
        co.propose(0, noCalls(), address(0), 0, noIssue(), 0);
        vm.prank(A);
        vm.expectRevert(Chelek.BadProposal.selector);
        co.propose(0, noCalls(), address(tok), 0, noIssue(), 0); // share zero, no issue
        vm.prank(A);
        vm.expectRevert(Chelek.BadProposal.selector);
        co.propose(0, noCalls(), address(0), 5, noIssue(), 0); // share without token
        vm.prank(A);
        vm.expectRevert(Chelek.BadCall.selector);
        co.propose(0, oneCall(address(0), hex""), address(0), 0, noIssue(), 0);
    }

    // ---- structural acts (concept volume, Governance 3) ----

    function _setScheduleCall(uint256 w) internal pure returns (Chelek.Call[] memory) {
        return oneCall(address(0), abi.encodeCall(Chelek.setSchedule, (w, 480, allWeekMask())));
    }

    function test_structural_needsMajorityAndSilence() public {
        Chelek.Call[] memory calls = _setScheduleCall(60);
        calls[0].to = address(co);
        uint256 id = post(co, C, calls);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(B); // 6 of 20 is no majority
        co.affirm(id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(A); // 16 of 20
        co.affirm(id);
        co.executeProposal(id);
        assertEq(co.window(), 60);
        assertEq(co.calendarBound(), 60);
        (,, uint256 watched) = co.schedule();
        assertEq(watched, 10080);
    }

    function test_structural_exactlyHalfIsNoMajority() public {
        // a table of 20: A holds 10
        Chelek.Call[] memory calls = _setScheduleCall(60);
        calls[0].to = address(co);
        uint256 id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
    }

    function test_selfCalls_refusedFromOutside() public {
        vm.prank(A);
        vm.expectRevert(Chelek.NotSelf.selector);
        co.setSchedule(60, 480, allWeekMask());
        vm.prank(A);
        vm.expectRevert(Chelek.NotSelf.selector);
        co.setSuccessor(address(1));
        string[] memory tags;
        vm.prank(A);
        vm.expectRevert(Chelek.NotSelf.selector);
        co.appoint(address(1), tags);
        vm.prank(A);
        vm.expectRevert(Chelek.NotSelf.selector);
        co.setRetention(address(tok), 100, 0, 0);
    }

    function test_structuralByForeignTarget() public {
        // an affirm at another address takes the structural voice
        uint256 id = post(co, A, oneCall(address(t), abi.encodeCall(Chelek.affirm, (3))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        id = post(co, A, oneCall(address(t), abi.encodeCall(Chelek.transferSeats, (address(1), 1))));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        id = post(co, A, oneCall(address(t), abi.encodeCall(Chelek.setRetention, (address(tok), 1, 0, 0))));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        id = post(co, A, oneCall(address(t), hex"77e543"));
        (,, structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
    }

    /// The pointer is aimed once: a second aiming inside the same act is
    /// refused by `SuccessorSet_` and unwinds the whole act; once aimed, the
    /// vessel is closed, so no later act can even be posted to aim it again,
    /// and an act posted before it is never performed.
    function test_succession_onceAndStructural() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x5)))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        Chelek.Call[] memory twice = new Chelek.Call[](2);
        twice[0] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(0x5))));
        twice[1] = Chelek.Call(address(co), 0, abi.encodeCall(Chelek.setSuccessor, (address(0x6))));
        uint256 id2 = post(co, A, twice);
        uint256 stray = post(co, C, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", C)));
        vm.startPrank(A);
        co.affirm(id);
        co.affirm(id2);
        vm.stopPrank();
        vm.startPrank(B);
        co.affirm(id);
        co.affirm(id2);
        vm.stopPrank();
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 1, abi.encodeWithSelector(Chelek.SuccessorSet_.selector))
        );
        co.executeProposal(id2);
        assertEq(co.successor(), address(0)); // the first aiming unwound with the act
        co.executeProposal(id);
        assertEq(co.successor(), address(0x5));
        vm.prank(A);
        vm.expectRevert(Chelek.Closed.selector);
        co.propose(0, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0x6)))), address(0), 0, noIssue(), 0);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(id2);
        vm.expectRevert(Chelek.Closed.selector);
        co.executeProposal(stray);
        assertEq(co.successor(), address(0x5));
    }

    // ---- managers (concept volume, Managers) ----

    function _appoint(address m) internal {
        string[] memory tags = new string[](2);
        tags[0] = "sales";
        tags[1] = "east";
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (m, tags))));
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertTrue(structural);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function test_manager_postsAndIsDismissed() public {
        address M = address(0x11A);
        _appoint(M);
        (bool active, uint32 epoch, string[] memory tags) = co.managerOf(M);
        assertTrue(active);
        assertEq(epoch, 1);
        assertEq(tags.length, 2);
        assertEq(tags[1], "east");
        // the manager posts a costless act
        uint256 id = post(co, M, oneCall(address(t), abi.encodeCall(Target.poke, (9))));
        // and no structural one
        vm.prank(M);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(
            0, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(1)))), address(0), 0, noIssue(), 0
        );
        vm.prank(M); // the retention among them
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(
            0,
            oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))),
            address(0),
            0,
            noIssue(),
            0
        );
        // a manager affirms and objects nothing
        vm.prank(M);
        vm.expectRevert(Chelek.NotHolder.selector);
        co.affirm(id);
        vm.prank(M);
        vm.expectRevert(Chelek.NotHolder.selector);
        co.object(id);
        // any one holder dismisses at once, and the pending act dies with the appointment
        vm.prank(C);
        co.dismiss(M);
        (active, epoch,) = co.managerOf(M);
        assertFalse(active);
        assertEq(epoch, 2);
        warpPast(co, id);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(id);
        vm.prank(M);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        // reappointed, the old act stays dead
        _appoint(M);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(id);
        uint256 id2 = post(co, M, oneCall(address(t), abi.encodeCall(Target.poke, (2))));
        warpPast(co, id2);
        co.executeProposal(id2);
        assertEq(t.hits(), 2);
    }

    function test_dismiss_byStrangerRefused() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.dismiss(address(0x11A));
    }

    // ---- seats ----

    function test_transfer_wholeSeatsAndRegistry() public {
        vm.prank(A);
        co.transferSeats(address(0xD), 3);
        assertEq(co.seatsOf(A), 7);
        assertEq(co.seatsOf(address(0xD)), 3);
        assertEq(co.holders().length, 4);
        vm.prank(address(0xD));
        co.transferSeats(B, 3);
        assertEq(co.holders().length, 3);
        assertFalse(co.holds(address(0xD)));
        assertEq(co.seatsOf(B), 9);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 8);
        vm.prank(A);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 0);
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.transferSeats(A, 1);
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeats(B, 1);
        assertEq(co.seatCount(), 20);
    }

    function test_bindWallet_twoHalves() public {
        vm.prank(address(0xBAD)); // anyone binds their own record
        co.bindWallet(address(1), address(0));
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.bindWallet(address(0), address(0));
        vm.prank(A);
        co.bindWallet(address(0xF1), address(0xF2));
        (address f, address p, bool accepted) = co.bindingOf(A);
        assertEq(f, address(0xF1));
        assertEq(p, address(0xF2));
        assertFalse(accepted); // the wallet has not said so
        vm.prank(address(0xF1));
        co.acceptFunding(A);
        (,, accepted) = co.bindingOf(A);
        assertTrue(accepted);
        // a wallet's acceptance names one holder at a time
        vm.prank(address(0xF1));
        co.acceptFunding(B);
        (,, accepted) = co.bindingOf(A);
        assertFalse(accepted);
    }

    function test_transfer_refusesTheOrgans() public {
        address w = co.wallet();
        address l = co.ledger();
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.transferSeats(address(co), 1);
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.transferSeats(w, 1);
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.transferSeats(l, 1);
    }

    function test_window_pastTheUniverseRefused() public {
        vm.prank(A);
        vm.expectRevert(Chelek.BadWindow.selector);
        co.propose(uint256(1) << 53, oneCall(address(t), hex""), address(0), 0, noIssue(), 0);
        uint256 id = post(
            co, A, oneCall(address(co), abi.encodeCall(Chelek.setSchedule, (uint256(1) << 53, 480, allWeekMask())))
        );
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.BadWindow.selector))
        );
        co.executeProposal(id);
    }
}
