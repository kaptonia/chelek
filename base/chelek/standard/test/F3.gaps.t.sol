// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {MockERC20} from "./MockERC20.sol";

/// A contract that says every address holds a seat at it.
contract F3Liar {
    function holds(address) external pure returns (bool) {
        return true;
    }
}

/// An `upper` that records the objections it is sent.
contract F3Upper {
    uint256 public objections;
    address public lastBy;

    function object(uint256) external {
        objections++;
        lastBy = msg.sender;
    }
}


/// A token of odd answers, one mode at a time: 1 moves and answers false;
/// 2 answers true and moves nothing; 3 refuses a zero-value move; 4 approves
/// and answers false; 5 refuses to approve; 6 delivers one more than asked.
contract F3OddTok {
    uint8 public mode;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function setMode(uint8 m) external {
        mode = m;
    }

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function approve(address s, uint256 v) external returns (bool) {
        if (mode == 5) revert("no approval");
        allowance[msg.sender][s] = v;
        return mode != 4;
    }

    function transfer(address to, uint256 v) external returns (bool) {
        return _move(msg.sender, to, v);
    }

    function transferFrom(address f, address t, uint256 v) external returns (bool) {
        require(allowance[f][msg.sender] >= v, "allowance");
        allowance[f][msg.sender] -= v;
        return _move(f, t, v);
    }

    function _move(address f, address t, uint256 v) internal returns (bool) {
        if (mode == 3 && v == 0) revert("zero");
        if (mode == 2) return true;
        balanceOf[f] -= v;
        balanceOf[t] += mode == 6 ? v + 1 : v;
        return mode != 1;
    }
}

/// FUZZ seat, round 3: the tests that kill the company, wallet and ledger
/// mutants the existing suite left alive (round 3's mutation campaign,
/// docs in the seat's report). Each names the mutant it was written for.
contract F3Gaps is ChelekBase {
    Chelek internal co;

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4, office hours, window 10800
    }

    function _foundExpect(CharterValues memory c, bytes4 err) internal {
        address b = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(err);
        Chelek(b).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
    }

    // ---- found: the refusals the suite named but never tried (mutants 3, 4, 5, 21) ----

    /// mutant 3: a seat count above 2^64 - 1 at the founding.
    function test_gap_found_refusesASeatCountPastTheUniverse() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("universe");
        c.holders = new Chelek.Holder[](2);
        c.holders[0] = Chelek.Holder(A, type(uint64).max);
        c.holders[1] = Chelek.Holder(B, 1);
        c.seats = uint256(type(uint64).max) + 1;
        _foundExpect(c, Chelek.BadHolders.selector);
        // one under is a company
        c.holders[0].seats = type(uint64).max - 1;
        c.seats = type(uint64).max;
        Chelek k = foundCompany(c);
        assertEq(k.seatCount(), type(uint64).max);
    }

    /// mutant 4: a holder of zero seats.
    function test_gap_found_refusesAHolderOfZeroSeats() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("zero seats");
        c.holders[2].seats = 0;
        c.holders[0].seats = 14; // the sum still the count
        _foundExpect(c, Chelek.BadHolders.selector);
    }

    /// mutant 5: the zero address as a holder.
    function test_gap_found_refusesTheZeroHolder() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("zero holder");
        c.holders[1].holder = address(0);
        _foundExpect(c, Chelek.BadHolders.selector);
    }

    /// mutant 21: a window of zero, at the founding and at a schedule change.
    function test_gap_found_andSetSchedule_refuseAZeroWindow() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("zero window");
        c.window = 0;
        _foundExpect(c, Chelek.BadWindow.selector);
        uint256 id =
            post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSchedule, (0, 480, officeMask()))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.BadWindow.selector)));
        co.executeProposal(id);
    }

    // ---- propose: the relations and the issue's refusals (mutants 37, 43, 44, 45, 46) ----

    /// mutant 37: a share or an issue without a token, where a call keeps the proposal non-empty.
    function test_gap_propose_shareOrIssueWithoutAToken_withACall() public {
        Chelek.Call[] memory calls = oneCall(address(0xCA11EE), hex"");
        vm.prank(A);
        vm.expectRevert(Chelek.BadProposal.selector);
        co.propose(0, calls, address(0), 5, noIssue(), 0);
        Chelek.Issue[] memory is_ = new Chelek.Issue[](1);
        is_[0] = Chelek.Issue(address(0xD00D), A, 1, 0);
        vm.prank(A);
        vm.expectRevert(Chelek.BadProposal.selector);
        co.propose(0, calls, address(0), 0, is_, 0);
    }

    function _issueRefused(Chelek.Issue[] memory is_) internal {
        vm.prank(A);
        vm.expectRevert(Chelek.BadIssue.selector);
        co.propose(0, noCalls(), address(tok), 0, is_, 0);
    }

    /// mutants 43, 44, 45, 46: a zero holder, a zero payer, zero seats, a repeated holder.
    function test_gap_propose_refusesEachBadIssue() public {
        Chelek.Issue[] memory is_ = new Chelek.Issue[](1);
        is_[0] = Chelek.Issue(address(0), A, 1, 0);
        _issueRefused(is_);
        is_[0] = Chelek.Issue(address(0xD00D), address(0), 1, 0);
        _issueRefused(is_);
        is_[0] = Chelek.Issue(address(0xD00D), A, 0, 0);
        _issueRefused(is_);
        Chelek.Issue[] memory two = new Chelek.Issue[](2);
        two[0] = Chelek.Issue(address(0xD00D), A, 1, 0);
        two[1] = Chelek.Issue(address(0xD00D), B, 2, 0);
        _issueRefused(two);
        // the same issue made well posts
        two[1].holder = address(0xD00E);
        vm.prank(A);
        co.propose(0, noCalls(), address(tok), 0, two, 0);
    }

    // ---- the record a client reads (mutants 50, 54) ----

    /// mutants 50, 54: proposalOf serves the effective window and the file's hash as given.
    function test_gap_proposalOf_servesTheEffectiveWindowAndTheFileHash() public {
        vm.prank(A);
        uint256 id = co.propose(0, oneCall(address(0xCA11EE), hex""), address(0), 0, noIssue(), keccak256("the file"));
        (,,,,, uint256 w,, bytes32 fh,,,) = co.proposalOf(id);
        assertEq(w, co.window(), "the effective window where the file names none");
        assertEq(fh, keccak256("the file"), "the file's hash");
    }

    // ---- objectUpstream: every link is read (mutant 71) ----

    /// mutant 71: a path whose first element holds no seat here is no path, whatever that element says.
    function test_gap_objectUpstream_aFirstLinkThatHoldsNothingHereIsNoLink() public {
        F3Liar liar = new F3Liar();
        F3Upper up = new F3Upper();
        address[] memory path = new address[](1);
        path[0] = address(liar);
        vm.prank(address(0xBAD));
        vm.expectRevert(Chelek.NotHolder.selector);
        co.objectUpstream(address(up), 7, path);
        assertEq(up.objections(), 0);
        // a holder here speaks with the empty path
        vm.prank(A);
        co.objectUpstream(address(up), 7, new address[](0));
        assertEq(up.objections(), 1);
        assertEq(up.lastBy(), address(co));
    }

    // ---- helpers for acts that need a majority ----

    event Paid(address indexed token, address indexed to, uint256 amount);
    event Pulled(address indexed token, address indexed from, uint256 amount);

    function _passed(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(co, A, calls);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
    }

    function _issueTo(address holder) internal returns (uint256 id) {
        Chelek.Issue[] memory is_ = new Chelek.Issue[](1);
        is_[0] = Chelek.Issue(holder, A, 1, 0);
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, is_, 0);
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
    }

    // ---- found without its organs' logic (mutant 2) ----

    /// mutant 2: a chain on which the wallet logic stands empty founds nothing, by OrganFailed.
    function test_gap_found_refusesWhereTheWalletLogicIsMissing() public {
        vm.etch(address(walletLogic), hex"");
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("no organs");
        _foundExpect(c, Chelek.OrganFailed.selector);
    }

    // ---- the views' refusals (mutants 116, 216, 217) ----

    function test_gap_views_refuseWhatTheyRefuse() public {
        uint256 n = co.proposalCount();
        vm.expectRevert(Chelek.NoProposal.selector);
        co.proposalOf(n); // mutant 116: the id one past the last
        uint256 shorter = co.window() - 1;
        uint256 t = vm.getBlockTimestamp();
        vm.expectRevert(Chelek.BadWindow.selector);
        co.attentionDeadline(shorter); // mutant 216
        vm.expectRevert(Chelek.BadWindow.selector);
        co.walk(t, 0); // mutant 217
    }

    // ---- the self acts' refusals (mutants 118, 120, 123) ----

    function test_gap_setSuccessor_refusesZero() public {
        uint256 id = _passed(oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0)))));
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.ZeroAddress.selector)));
        co.executeProposal(id);
    }

    function test_gap_appoint_refusesZero_andReplacesTheTags() public {
        string[] memory tags = new string[](2);
        tags[0] = "sales";
        tags[1] = "east";
        uint256 id = _passed(oneCall(address(co), abi.encodeCall(Chelek.appoint, (address(0), tags))));
        vm.expectRevert(abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.ZeroAddress.selector)));
        co.executeProposal(id);
        address M = address(0x11A);
        id = _passed(oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));
        co.executeProposal(id);
        string[] memory one = new string[](1);
        one[0] = "west";
        id = _passed(oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, one))));
        co.executeProposal(id);
        (bool active, uint32 epoch, string[] memory got) = co.managerOf(M);
        assertTrue(active);
        assertEq(epoch, 2);
        assertEq(got.length, 1, "the tags of the appointment, as given"); // mutant 123
        assertEq(got[0], "west");
    }

    // ---- the retention's period (mutants 126, 183) ----

    function _setRetention(uint16 bps, uint256 cap, uint32 period) internal returns (uint256 t) {
        uint256 id = _passed(oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), bps, cap, period))));
        co.executeProposal(id);
        t = vm.getBlockTimestamp();
    }

    function _arrive(uint256 amt) internal returns (uint256 retained) {
        address w = co.wallet();
        uint256 before = tok.balanceOf(w);
        tok.mint(co.ledger(), amt);
        co.book(address(tok));
        retained = tok.balanceOf(w) - before;
    }

    /// mutants 126, 183: the cap's period runs from the rule's own second and stays aligned to it when it rolls.
    function test_gap_retention_periodRunsFromTheRule_andRollsAligned() public {
        uint32 P = 1 days;
        uint256 t0 = _setRetention(5000, 100, P);
        (,,, uint64 start,) = co.retention(address(tok));
        assertEq(start, t0, "the period starts at the rule"); // mutant 126
        // fill the cap, then cross an epoch-day boundary inside the rule's first period
        assertEq(_arrive(1000), 100);
        uint256 nextEpochDay = (t0 / P + 1) * P;
        if (nextEpochDay >= t0 + P) nextEpochDay = t0 + P / 2; // t0 on a day boundary: any second inside the period
        vm.warp(nextEpochDay + 1 < t0 + P ? nextEpochDay + 1 : t0 + P - 1);
        assertEq(_arrive(1000), 0, "the cap holds through the rule's period");
        // one and a half periods on: the period rolled once, aligned to the rule
        vm.warp(t0 + P + P / 2);
        assertEq(_arrive(1000), 100, "a new period");
        (,,, start,) = co.retention(address(tok));
        assertEq(start, t0 + P, "aligned to the rule's start"); // mutant 183
        vm.warp(t0 + 2 * P);
        assertEq(_arrive(1000), 100, "the next aligned period begins at t0 + 2P");
    }

    // ---- an issue names none of the company's own three (mutants 158, 159, 160) ----

    function test_gap_issue_refusesTheCompanyAndItsOrgans() public {
        address[3] memory own = [address(co), co.wallet(), co.ledger()];
        for (uint256 i = 0; i < 3; i++) {
            uint256 snap = vm.snapshotState();
            uint256 id = _issueTo(own[i]);
            // the issue's payer (A, not the holder) fires it, and the minting itself refuses
            vm.prank(A);
            vm.expectRevert(Chelek.BadIssue.selector);
            co.executeProposal(id);
            vm.revertToState(snap);
        }
    }

    // ---- the wallet's events (mutants 305, 313) ----

    function test_gap_wallet_paysAndPullsWithItsEvents() public {
        address w = co.wallet();
        tok.mint(w, 500);
        uint256 id = post(co, A, oneCall(w, abi.encodeCall(ChelekWallet.pay, (address(tok), address(0xCAFE), 300))));
        warpPast(co, id);
        vm.expectEmit(true, true, false, true, w);
        emit Paid(address(tok), address(0xCAFE), 300);
        co.executeProposal(id);
        fund(FA, 10, address(co));
        fund(FB, 6, address(co));
        fund(FC, 4, address(co));
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 1, noIssue(), 0);
        warpPast(co, id);
        vm.expectEmit(true, true, false, true, w);
        emit Pulled(address(tok), FA, 10);
        co.executeProposal(id);
    }

    // ---- the organs' double count: the answer and the balance (mutants 309, 311, 316, 317, 322, 327, 328, 406, 407, 188, 207, 208) ----

    /// mutants 309, 311: a pull answered false, or delivering more than asked, kills the contribution.
    function test_gap_wallet_pull_refusesAFalseAnswerAndAnOverDelivery() public {
        F3OddTok t = new F3OddTok();
        address w = co.wallet();
        address[3] memory fs = [FA, FB, FC];
        for (uint256 i = 0; i < 3; i++) {
            t.mint(fs[i], 100);
            vm.prank(fs[i]);
            t.approve(w, type(uint256).max);
        }
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(t), 1, noIssue(), 0);
        warpPast(co, id);
        t.setMode(1);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        t.setMode(6);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        t.setMode(0);
        co.executeProposal(id);
        assertEq(t.balanceOf(w), 20);
    }

    /// mutants 316, 317: an approval refused or answered false kills the allowance act.
    function test_gap_wallet_allow_refusesAFailedOrFalseApproval() public {
        F3OddTok t = new F3OddTok();
        address w = co.wallet();
        uint256 id = _passed(oneCall(w, abi.encodeCall(ChelekWallet.allow, (address(t), address(0x5E), 7))));
        bytes memory refused =
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekWallet.ApproveFailed.selector));
        t.setMode(5);
        vm.expectRevert(refused);
        co.executeProposal(id);
        t.setMode(4);
        vm.expectRevert(refused);
        co.executeProposal(id);
        t.setMode(0);
        co.executeProposal(id);
        assertEq(t.allowance(w, address(0x5E)), 7);
    }

    /// mutants 322, 188: a sweep of an empty wallet and a rescue of nothing move nothing, so a token that refuses a zero move stops neither.
    function test_gap_sweepAndRescueOfNothing_withATokenThatRefusesZero() public {
        F3OddTok t = new F3OddTok();
        t.setMode(3);
        ChelekWallet w = ChelekWallet(co.wallet());
        vm.prank(A);
        w.sweep(address(t));
        co.rescue(address(t));
    }

    /// mutants 327, 328: the wallet's pay answered false, or answered true with nothing moved, kills the spend.
    function test_gap_wallet_pay_refusesAFalseOrHollowTransfer() public {
        F3OddTok t = new F3OddTok();
        address w = co.wallet();
        t.mint(w, 100);
        uint256 id = post(co, A, oneCall(w, abi.encodeCall(ChelekWallet.pay, (address(t), address(0xCAFE), 30))));
        warpPast(co, id);
        bytes memory refused =
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekWallet.TransferFailed.selector));
        t.setMode(1);
        vm.expectRevert(refused);
        co.executeProposal(id);
        t.setMode(2);
        vm.expectRevert(refused);
        co.executeProposal(id);
        t.setMode(0);
        co.executeProposal(id);
        assertEq(t.balanceOf(address(0xCAFE)), 30);
    }

    /// mutants 406, 407: the ledger's pay answered false, or answered true with nothing moved, refuses the claim and keeps it.
    function test_gap_ledger_pay_refusesAFalseOrHollowTransfer() public {
        F3OddTok t = new F3OddTok();
        t.mint(co.ledger(), 2000);
        co.book(address(t));
        t.setMode(1);
        vm.expectRevert(Chelek.TransferFailed.selector);
        co.withdrawFor(A, address(t));
        t.setMode(2);
        vm.expectRevert(Chelek.TransferFailed.selector);
        co.withdrawFor(A, address(t));
        assertEq(co.attributed(A, address(t)), 1000, "the claim stands");
        t.setMode(0);
        co.withdrawFor(A, address(t));
        assertEq(t.balanceOf(FA), 1000);
    }

    /// mutants 207, 208: a rescue answered false, or answered true with nothing moved, refuses.
    function test_gap_rescue_refusesAFalseOrHollowTransfer() public {
        F3OddTok t = new F3OddTok();
        t.mint(address(co), 50);
        t.setMode(1);
        vm.expectRevert(Chelek.TransferFailed.selector);
        co.rescue(address(t));
        t.setMode(2);
        vm.expectRevert(Chelek.TransferFailed.selector);
        co.rescue(address(t));
        t.setMode(0);
        co.rescue(address(t));
        assertEq(t.balanceOf(co.ledger()), 50);
    }
}
