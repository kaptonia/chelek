// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {ChelekLedger} from "../src/ChelekLedger.sol";
import {MockERC20} from "./MockERC20.sol";

/// A token whose `transferFrom` (the wallet's pull) calls back into a list of
/// targets and records each outcome without reverting.
contract PullReentrant is MockERC20 {
    address[] public targets;
    bytes[] public payloads;
    bool[] public results;
    bool public armed;
    bool public sawPulling;
    Chelek public co;

    function arm(Chelek co_, address[] calldata t, bytes[] calldata p) external {
        co = co_;
        delete targets;
        delete payloads;
        delete results;
        for (uint256 i = 0; i < t.length; i++) {
            targets.push(t[i]);
            payloads.push(p[i]);
        }
        armed = true;
    }

    function resultCount() external view returns (uint256) {
        return results.length;
    }

    function transferFrom(address from, address to, uint256 value) external override returns (bool) {
        uint256 a = allowance[from][msg.sender];
        require(a >= value, "allowance");
        allowance[from][msg.sender] = a - value;
        _move(from, to, value);
        if (armed) {
            armed = false;
            sawPulling = co.pulling();
            for (uint256 i = 0; i < targets.length; i++) {
                (bool ok,) = targets[i].call(payloads[i]);
                results.push(ok);
            }
        }
        return true;
    }
}

/// An "upper table" that, asked to object, calls back into the lower company.
contract EvilUpper {
    address[] public targets;
    bytes[] public payloads;
    bool[] public results;
    bool public objected;

    function arm(address[] calldata t, bytes[] calldata p) external {
        for (uint256 i = 0; i < t.length; i++) {
            targets.push(t[i]);
            payloads.push(p[i]);
        }
    }

    function holds(address) external pure returns (bool) {
        return true;
    }

    function object(uint256) external {
        objected = true;
        for (uint256 i = 0; i < targets.length; i++) {
            (bool ok,) = targets[i].call(payloads[i]);
            results.push(ok);
        }
    }

    function acceptFunding(address) external {
        for (uint256 i = 0; i < targets.length; i++) {
            (bool ok,) = targets[i].call(payloads[i]);
            results.push(ok);
        }
    }

    function resultCount() external view returns (uint256) {
        return results.length;
    }
}

/// USDT-style: no return data from transfer, transferFrom and approve, and
/// an approval may only move to or from zero.
contract NoReturnRaceToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function approve(address spender, uint256 v) external {
        require(v == 0 || allowance[msg.sender][spender] == 0, "race");
        allowance[msg.sender][spender] = v;
    }

    function transfer(address to, uint256 v) external {
        require(balanceOf[msg.sender] >= v, "balance");
        balanceOf[msg.sender] -= v;
        balanceOf[to] += v;
    }

    function transferFrom(address from, address to, uint256 v) external {
        require(allowance[from][msg.sender] >= v, "allowance");
        require(balanceOf[from] >= v, "balance");
        allowance[from][msg.sender] -= v;
        balanceOf[from] -= v;
        balanceOf[to] += v;
    }
}

/// A token whose issuer can shrink any balance (a negative rebase).
contract RebasingToken is MockERC20 {
    function shrink(address who, uint256 v) external {
        balanceOf[who] -= v;
        totalSupply -= v;
    }
}

/// The threat model walked entry by entry: every external call site as a
/// re-entry vector, every organ entry by a stranger, the founding's proofs,
/// the gate's edges, the token behaviours the standard meets in the wild,
/// and what a majority, a manager, a payer or a nested table can and cannot
/// reach. Each test names the surface it closes.
contract ChelekThreats is ChelekBase {
    Chelek internal co;
    ChelekWallet internal w;
    ChelekLedger internal l;

    function setUp() public {
        setUpBase();
        vm.chainId(1);
        co = foundDefault();
        w = ChelekWallet(co.wallet());
        l = ChelekLedger(co.ledger());
    }

    function _affirmAB(uint256 id) internal {
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    function _pass(Chelek.Call[] memory calls) internal returns (uint256 id) {
        id = post(co, A, calls);
        _affirmAB(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    // ------------------------------------------------------------------
    // T1 re-entry from every external call site
    // ------------------------------------------------------------------

    /// Inside a contribution's pull (the token's transferFrom), every entry of
    /// the company is locked and every entry of the organs refuses the token;
    /// the contribution lands whole.
    function test_T1_pullCallbacks_allRefused() public {
        PullReentrant rt = new PullReentrant();
        rt.mint(FA, 10000);
        rt.mint(FB, 6000);
        rt.mint(FC, 4000);
        vm.prank(FA);
        rt.approve(address(w), 10000);
        vm.prank(FB);
        rt.approve(address(w), 6000);
        vm.prank(FC);
        rt.approve(address(w), 4000);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(rt), 100, noIssue(), 0);
        address[] memory t = new address[](9);
        bytes[] memory p = new bytes[](9);
        t[0] = address(co);
        p[0] = abi.encodeCall(Chelek.executeProposal, (id));
        t[1] = address(co);
        p[1] = abi.encodeCall(Chelek.book, (address(rt)));
        t[2] = address(co);
        p[2] = abi.encodeCall(Chelek.withdrawFor, (A, address(rt)));
        t[3] = address(co);
        p[3] = abi.encodeCall(Chelek.object, (id));
        t[4] = address(co);
        p[4] = abi.encodeCall(Chelek.transferSeats, (address(rt), 1));
        t[5] = address(w);
        p[5] = abi.encodeCall(ChelekWallet.pull, (address(rt), FA, 1));
        t[6] = address(w);
        p[6] = abi.encodeCall(ChelekWallet.pay, (address(rt), address(rt), 1));
        t[7] = address(w);
        p[7] = abi.encodeCall(ChelekWallet.sweep, (address(rt)));
        t[8] = address(l);
        p[8] = abi.encodeCall(ChelekLedger.pay, (address(rt), address(rt), 1));
        rt.arm(co, t, p);
        warpPast(co, id);
        co.executeProposal(id);
        assertTrue(rt.sawPulling());
        assertEq(rt.resultCount(), 9);
        for (uint256 i = 0; i < 9; i++) {
            assertFalse(rt.results(i));
        }
        assertEq(rt.balanceOf(address(w)), 2000);
        assertEq(rt.balanceOf(FA), 9000);
        assertEq(rt.balanceOf(address(rt)), 0);
        assertFalse(co.pulling());
    }

    /// The token itself holding a seat gains nothing inside the pull: its sweep
    /// reaches the booking, which is locked, so the whole sweep unwinds.
    function test_T1_pullCallback_byASeatedToken_sweepUnwinds() public {
        PullReentrant rt = new PullReentrant();
        // the token is issued a seat by a gift (structural, majority; its payer writes its holder)
        Chelek.Issue[] memory issue = new Chelek.Issue[](1);
        issue[0] = Chelek.Issue(address(rt), address(rt), 1, 0);
        vm.prank(A);
        uint256 s = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAB(s);
        warpPast(co, s);
        co.executeProposal(s);
        assertTrue(co.holds(address(rt)));
        // the token's own seat has to be bound and funded for a contribution to pass
        bind(co, address(rt), address(rt));
        rt.mint(address(rt), 100);
        vm.prank(address(rt));
        rt.approve(address(w), 100);
        rt.mint(FA, 1000);
        rt.mint(FB, 600);
        rt.mint(FC, 400);
        vm.prank(FA);
        rt.approve(address(w), 1000);
        vm.prank(FB);
        rt.approve(address(w), 600);
        vm.prank(FC);
        rt.approve(address(w), 400);
        tok.mint(address(w), 777); // capital in another token the sweep would carry off
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(rt), 10, noIssue(), 0);
        address[] memory t = new address[](1);
        bytes[] memory p = new bytes[](1);
        t[0] = address(w);
        p[0] = abi.encodeCall(ChelekWallet.sweep, (address(tok)));
        rt.arm(co, t, p);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(rt.resultCount(), 1);
        assertFalse(rt.results(0));
        assertEq(tok.balanceOf(address(w)), 777);
        assertEq(tok.balanceOf(address(l)), 0);
        assertEq(rt.balanceOf(address(w)), 210);
    }

    /// An upper named by a nested holder is called, never trusted: whatever it
    /// does with the company's `objectUpstream` call, the company is locked.
    function test_T1_evilUpper_callbackRefused() public {
        EvilUpper evil = new EvilUpper();
        address[] memory t = new address[](5);
        bytes[] memory p = new bytes[](5);
        t[0] = address(co);
        p[0] = abi.encodeCall(Chelek.propose, (0, noCalls(), address(tok), 1, noIssue(), bytes32(0)));
        t[1] = address(co);
        p[1] = abi.encodeCall(Chelek.affirm, (0));
        t[2] = address(co);
        p[2] = abi.encodeCall(Chelek.transferSeats, (address(evil), 1));
        t[3] = address(co);
        p[3] = abi.encodeCall(Chelek.bindWallet, (address(evil), address(0)));
        t[4] = address(w);
        p[4] = abi.encodeCall(ChelekWallet.sweep, (address(tok)));
        evil.arm(t, p);
        address[] memory path;
        vm.prank(A);
        co.objectUpstream(address(evil), 7, path);
        assertTrue(evil.objected());
        assertEq(evil.resultCount(), 5);
        for (uint256 i = 0; i < 5; i++) {
            assertFalse(evil.results(i));
        }
        assertEq(co.proposalCount(), 0);
    }

    /// A table named in the wallet's `fund` is called, never trusted: its
    /// `acceptFunding` finds the company locked mid-execution.
    function test_T1_evilTable_acceptFundingCallbackRefused() public {
        EvilUpper evil = new EvilUpper();
        address[] memory t = new address[](3);
        bytes[] memory p = new bytes[](3);
        t[0] = address(co);
        p[0] = abi.encodeCall(Chelek.affirm, (0));
        t[1] = address(co);
        p[1] = abi.encodeCall(Chelek.executeProposal, (0));
        t[2] = address(w);
        p[2] = abi.encodeCall(ChelekWallet.pull, (address(tok), FA, 1));
        evil.arm(t, p);
        uint256 id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.fund, (address(evil)))));
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(evil.resultCount(), 3);
        for (uint256 i = 0; i < 3; i++) {
            assertFalse(evil.results(i));
        }
    }

    /// Two companies executing into each other: the callback finds the first locked.
    function test_T1_crossCompanyExecution_callbackRefused() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("Y");
        Chelek y = foundCompany(c);
        uint256 idY = post(y, A, oneCall(address(co), abi.encodeCall(Chelek.book, (address(tok)))));
        uint256 idX = post(co, A, oneCall(address(y), abi.encodeCall(Chelek.executeProposal, (idY))));
        warpPast(y, idY);
        warpPast(co, idX);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector,
                0,
                abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.Reentered.selector))
            )
        );
        co.executeProposal(idX);
        (, Chelek.State st,,,,,,,,,) = y.proposalOf(idY);
        assertTrue(st == Chelek.State.Pending);
    }

    /// Every locked entry of the company, ordered by an executing proposal of
    /// its own, is refused with the lock's error: the sixteen selectors.
    function test_T1_selfCallSweep_everyLockedEntryRefused() public {
        uint256[40] memory mask;
        Chelek.Holder[] memory hs;
        address[] memory path;
        bytes[] memory calls = new bytes[](16);
        calls[0] = abi.encodeCall(Chelek.found, (bytes32(0), 0, 0, 0, mask, hs));
        calls[1] = abi.encodeCall(Chelek.propose, (0, noCalls(), address(tok), 1, noIssue(), bytes32(0)));
        calls[2] = abi.encodeCall(Chelek.object, (0));
        calls[3] = abi.encodeCall(Chelek.objectUpstream, (address(co), 0, path));
        calls[4] = abi.encodeCall(Chelek.affirm, (0));
        calls[5] = abi.encodeCall(Chelek.executeProposal, (0));
        calls[6] = abi.encodeCall(Chelek.consentIssue, (0));
        calls[7] = abi.encodeCall(Chelek.dismiss, (A));
        calls[8] = abi.encodeCall(Chelek.bindWallet, (A, address(0)));
        calls[9] = abi.encodeCall(Chelek.acceptFunding, (A));
        calls[10] = abi.encodeCall(Chelek.transferSeats, (A, 1));
        calls[11] = abi.encodeCall(Chelek.book, (address(tok)));
        calls[12] = abi.encodeCall(Chelek.rescue, (address(tok)));
        calls[13] = abi.encodeCall(Chelek.withdraw, (address(tok)));
        calls[14] = abi.encodeCall(Chelek.withdrawFor, (A, address(tok)));
        calls[15] = abi.encodeCall(Chelek.withdrawUpTo, (A, address(tok), 1));
        for (uint256 i = 0; i < calls.length; i++) {
            uint256 id = post(co, A, oneCall(address(co), calls[i]));
            _affirmAB(id); // a majority, for the structural ones among them
            warpPast(co, id);
            vm.expectRevert(
                abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.Reentered.selector))
            );
            co.executeProposal(id);
        }
    }

    // ------------------------------------------------------------------
    // T2 the organs' entries
    // ------------------------------------------------------------------

    /// Every money-moving entry of the organs by a stranger, a holder and the
    /// company outside its phase.
    function test_T2_organEntries_strangersAndPhases() public {
        tok.mint(address(w), 1000);
        tok.mint(address(l), 1000);
        address[3] memory callers = [address(0xBAD), A, address(l)];
        for (uint256 i = 0; i < 3; i++) {
            vm.startPrank(callers[i]);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            w.pay(address(tok), callers[i], 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            w.pull(address(tok), FA, 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            w.allow(address(tok), callers[i], 1);
            vm.expectRevert(ChelekWallet.NotCompany.selector);
            w.fund(address(co));
            vm.expectRevert(ChelekLedger.NotCompany.selector);
            l.pay(address(tok), callers[i], 1);
            vm.expectRevert(ChelekWallet.Bound.selector);
            w.init();
            vm.expectRevert(ChelekLedger.Bound.selector);
            l.init();
            vm.stopPrank();
        }
        // the company itself, by a proposal's call, outside the pulling phase
        uint256 id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pull, (address(tok), FA, 1))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(
                Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekWallet.NotPulling.selector)
            )
        );
        co.executeProposal(id);
        // and the ledger outside the paying phase
        id = post(co, A, oneCall(address(l), abi.encodeCall(ChelekLedger.pay, (address(tok), A, 1))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(ChelekLedger.NotPaying.selector))
        );
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 1000);
        assertEq(tok.balanceOf(address(l)), 1000);
    }

    /// The organs stand where the company derives them, carry the standard's
    /// code hashes, and the company carries its own.
    function test_T3_organsAtDerivedAddresses_withTheStandardsHashes() public view {
        bytes32 wh = keccak256(proxyInitcode(address(walletLogic)));
        bytes32 lh = keccak256(proxyInitcode(address(ledgerLogic)));
        assertEq(address(w), create2Address(address(co), bytes32(0), wh));
        assertEq(address(l), create2Address(address(co), bytes32(uint256(1)), lh));
        assertEq(address(w).codehash, logic.WALLET_CODEHASH());
        assertEq(address(l).codehash, logic.LEDGER_CODEHASH());
        assertEq(address(co).codehash, logic.PROXY_CODEHASH());
        assertEq(logic.WALLET_LOGIC(), address(walletLogic));
        assertEq(logic.LEDGER_LOGIC(), address(ledgerLogic));
    }

    /// The logic contract is nobody's company: it cannot be founded and answers nothing.
    function test_T3_logicItselfIsNoCompany() public {
        CharterValues memory c = defaultCharter();
        vm.expectRevert(Chelek.WrongAddress.selector);
        logic.found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        vm.prank(A);
        vm.expectRevert(Chelek.NotFounded.selector);
        logic.propose(0, noCalls(), address(tok), 1, noIssue(), 0);
        assertFalse(logic.holds(A));
        assertEq(logic.wallet(), address(0));
    }

    /// The chain's id is in the founding salt and the proposal digest: the
    /// same charter founds a different address elsewhere, and the same
    /// proposal has a different digest there.
    function test_T3_chainIdBindsAddressAndDigest() public {
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("elsewhere");
        address here = companyAddress(c);
        Chelek h = foundCompany(c);
        vm.prank(A);
        uint256 idHere = h.propose(0, noCalls(), address(tok), 1, noIssue(), 0);
        (,,,,,, bytes32 dHere,,,,) = h.proposalOf(idHere);
        vm.chainId(5);
        address there = companyAddress(c);
        assertTrue(here != there);
        Chelek t = foundCompany(c);
        assertEq(address(t), there);
        vm.prank(A);
        uint256 idThere = t.propose(0, noCalls(), address(tok), 1, noIssue(), 0);
        (,,,,,, bytes32 dThere,,,,) = t.proposalOf(idThere);
        assertTrue(dHere != dThere);
        vm.chainId(1);
    }

    // ------------------------------------------------------------------
    // T4 the gate's edges
    // ------------------------------------------------------------------

    /// The gate at its four edges: the second before the deadline, the
    /// deadline, the expiry, the second after.
    function test_T4_gateEdges() public {
        uint256 id = post(co, A, oneCall(address(0x1), hex""));
        (,,, uint256 dl, uint256 ex,,,,,,) = co.proposalOf(id);
        vm.warp(dl - 1);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        uint256 id2 = post(co, A, oneCall(address(0x1), hex""));
        (,,, uint256 dl2, uint256 ex2,,,,,,) = co.proposalOf(id2);
        vm.warp(dl);
        co.executeProposal(id);
        vm.warp(ex2);
        co.executeProposal(id2);
        uint256 id3 = post(co, A, oneCall(address(0x1), hex""));
        (,,,, uint256 ex3,,,,,,) = co.proposalOf(id3);
        vm.warp(ex3 + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id3);
        assertTrue(dl < ex && dl2 < ex2 && ex < ex3);
    }

    /// Unanimity is read from the seats the affirmers hold at execution: seats
    /// moved onto an affirmer make it, seats moved off break it.
    function test_T4_unanimityFollowsTheSeats() public {
        uint256 id = post(co, A, oneCall(address(0x1), hex""));
        vm.prank(A);
        co.affirm(id);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id);
        vm.prank(B);
        co.transferSeats(A, 6);
        vm.prank(C);
        co.transferSeats(A, 4);
        assertEq(co.seatsOf(A), 20);
        co.executeProposal(id); // A alone holds every seat and affirmed
        uint256 id2 = post(co, A, oneCall(address(0x1), hex""));
        vm.prank(A);
        co.affirm(id2);
        vm.prank(A);
        co.transferSeats(address(0xD), 1);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(id2);
    }

    /// A priced act with two payers has no one who may fire it: both words
    /// given, either payer is refused for the other's issue, and it lapses.
    function test_T4_twoPayers_neverFires() public {
        address P1 = address(0x9001);
        address P2 = address(0x9002);
        fund(P1, 100, address(co));
        fund(P2, 100, address(co));
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(address(0x9101), P1, 1, 100);
        issue[1] = Chelek.Issue(address(0x9102), P2, 1, 100);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, issue, 0);
        _affirmAB(id);
        vm.prank(P1);
        co.consentIssue(id);
        vm.prank(P2);
        co.consentIssue(id);
        warpPast(co, id);
        vm.prank(P1);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(P2);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        assertEq(co.seatCount(), 20);
    }

    /// A reappointment is a new pen: what the old pen posted dies with its epoch.
    function test_T4_reappointmentKillsTheOldPen() public {
        address M = address(0x11A);
        string[] memory tags;
        _pass(oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));
        uint256 old = post(co, M, oneCall(address(0x1), hex""));
        _pass(oneCall(address(co), abi.encodeCall(Chelek.appoint, (M, tags))));
        (, uint32 epoch,) = co.managerOf(M);
        assertEq(epoch, 2);
        warpPast(co, old);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(old);
        uint256 fresh = post(co, M, oneCall(address(0x1), hex""));
        warpPast(co, fresh);
        co.executeProposal(fresh);
    }

    /// A holder appointed manager posts as a holder: the dismissal does not touch its acts.
    function test_T4_holderAppointedPostsAsHolder() public {
        string[] memory tags;
        _pass(oneCall(address(co), abi.encodeCall(Chelek.appoint, (A, tags))));
        uint256 id = post(co, A, oneCall(address(0x1), hex""));
        vm.prank(B);
        co.dismiss(A);
        warpPast(co, id);
        co.executeProposal(id);
    }

    /// A dismissal of an address never appointed changes nothing anyone reads.
    function test_T4_dismissOfNobody_harmless() public {
        vm.prank(A);
        co.dismiss(address(0x5150));
        (bool active,,) = co.managerOf(address(0x5150));
        assertFalse(active);
        vm.prank(address(0x5150));
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(0x1), hex""), address(0), 0, noIssue(), 0);
    }

    /// A contribution passes on silence and pulls exactly share x seats from
    /// each wallet, bounded by the allowance each wallet gave: an allowance
    /// short by one kills it whole.
    function test_T4_contributionOnSilence_boundedByAllowance() public {
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        vm.prank(FC);
        tok.approve(address(w), 399);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 100, noIssue(), 0);
        (,, bool structural,,,,,,,,) = co.proposalOf(id);
        assertFalse(structural);
        warpPast(co, id);
        vm.expectRevert(ChelekWallet.PullFailed.selector);
        co.executeProposal(id);
        vm.prank(FC);
        tok.approve(address(w), 400);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 2000);
        assertEq(tok.balanceOf(FA), 0);
    }

    /// A schedule change does not move the clocks of what is already posted.
    function test_T4_scheduleChangeKeepsPostedClocks() public {
        uint256 id = post(co, A, oneCall(address(0x1), hex""));
        (,,, uint256 dl, uint256 ex,,,,,,) = co.proposalOf(id);
        _pass(oneCall(address(co), abi.encodeCall(Chelek.setSchedule, (10800, 0, allWeekMask()))));
        (,,, uint256 dl2, uint256 ex2,,,,,,) = co.proposalOf(id);
        assertEq(dl, dl2);
        assertEq(ex, ex2);
    }

    // ------------------------------------------------------------------
    // T5 attribution
    // ------------------------------------------------------------------

    /// A second claim pays nothing; a stranger's claim for a holder pays where the holder said.
    function test_T5_secondClaimPaysNothing_strangerPaysToTheHoldersChoice() public {
        tok.mint(address(l), 1000);
        vm.prank(A);
        co.bindWallet(FA, address(0xA0A));
        vm.prank(address(0xBAD));
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(address(0xA0A)), 500);
        vm.prank(A);
        co.withdraw(address(tok));
        vm.prank(address(0xBAD));
        co.withdrawUpTo(A, address(tok), 1);
        assertEq(tok.balanceOf(address(0xA0A)), 500);
        assertEq(co.attributed(A, address(tok)), 0);
        assertEq(co.owed(address(tok)), 500);
    }

    /// A token that shrinks balances under the ledger: the accounts stand,
    /// the loss falls on whoever claims after the ledger runs short, and a
    /// later arrival covers it again. No claim ever pays more than its share.
    function test_T5_rebasingDown_lossFallsOnLateClaims_nothingOverpaid() public {
        RebasingToken rb = new RebasingToken();
        rb.mint(address(l), 1000);
        co.book(address(rb));
        rb.shrink(address(l), 300);
        assertEq(co.owed(address(rb)), 1000);
        co.withdrawFor(A, address(rb));
        assertEq(rb.balanceOf(FA), 500);
        vm.expectRevert(); // 200 stand for B's 300: the ledger cannot pay
        co.withdrawFor(B, address(rb));
        rb.mint(address(l), 300); // an arrival of 300 fills the hole and is booked as nothing new
        co.book(address(rb));
        assertEq(co.owed(address(rb)), 500);
        co.withdrawFor(B, address(rb));
        co.withdrawFor(C, address(rb));
        assertEq(rb.balanceOf(FB), 300);
        assertEq(rb.balanceOf(FC), 200);
        assertEq(rb.balanceOf(address(l)), 0);
    }

    /// Attribution at the full retention: everything crosses to the wallet, nobody is owed.
    function test_T6_fullRetention_everythingToTheWallet() public {
        _pass(oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 10000, 0, 0))));
        tok.mint(address(l), 1000);
        co.book(address(tok));
        assertEq(tok.balanceOf(address(w)), 1000);
        assertEq(co.owed(address(tok)), 0);
        assertEq(co.attributed(A, address(tok)), 0);
        assertEq(co.bookingCount(address(tok)), 1);
    }

    // ------------------------------------------------------------------
    // T7, T8 the registry and the bindings
    // ------------------------------------------------------------------

    function test_T7_transferToSelfRefused() public {
        vm.prank(A);
        vm.expectRevert(Chelek.ZeroAddress.selector);
        co.transferSeats(A, 1);
    }

    /// A wallet's word names one holder: accepting another unbinds the first,
    /// and a contribution dies at the seat left without its wallet's word.
    function test_T8_walletsWordIsForOneHolder() public {
        fund(FA, 1000, address(co));
        fund(FB, 600, address(co));
        fund(FC, 400, address(co));
        vm.prank(FA);
        co.acceptFunding(B);
        (,, bool acc) = co.bindingOf(A);
        assertFalse(acc);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 100, noIssue(), 0);
        warpPast(co, id);
        vm.expectRevert(Chelek.PullFailed.selector);
        co.executeProposal(id);
        vm.prank(FA);
        co.acceptFunding(A);
        co.executeProposal(id);
        assertEq(tok.balanceOf(address(w)), 2000);
    }

    /// The company cannot speak a funding word for itself by a proposal: the
    /// entry is locked while it executes, so a holder naming the company's
    /// own address as its wallet is never funded.
    function test_T8_companyCannotAcceptFundingForItself() public {
        vm.prank(A);
        co.bindWallet(address(co), address(0));
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.acceptFunding, (A))));
        warpPast(co, id);
        vm.expectRevert(
            abi.encodeWithSelector(Chelek.CallFailed.selector, 0, abi.encodeWithSelector(Chelek.Reentered.selector))
        );
        co.executeProposal(id);
        (,, bool acc) = co.bindingOf(A);
        assertFalse(acc);
    }

    // ------------------------------------------------------------------
    // T10 griefing by growth
    // ------------------------------------------------------------------

    /// Affirmers grow only by distinct addresses that held a seat while the
    /// act was pending: a one-seat relay through fifty addresses adds fifty
    /// affirmers and the act still executes, at a cost linear in them.
    function test_T10_affirmerRelay_executesStill() public {
        uint256 id = post(co, A, oneCall(address(0x1), hex""));
        address cur = C;
        for (uint256 i = 1; i <= 50; i++) {
            vm.prank(cur);
            co.affirm(id);
            address next = address(uint160(0x7000 + i));
            uint256 n = co.seatsOf(cur);
            vm.prank(cur);
            co.transferSeats(next, n);
            cur = next;
        }
        assertEq(co.affirmersOf(id).length, 50);
        warpPast(co, id);
        uint256 g = gasleft();
        co.executeProposal(id);
        g -= gasleft();
        assertLt(g, 600000);
    }

    // ------------------------------------------------------------------
    // T11 tokens in the wild
    // ------------------------------------------------------------------

    /// A token that returns nothing and refuses a nonzero-to-nonzero approval:
    /// every exit works, and an allowance is changed through zero.
    function test_T11_noReturnToken_everyExitWorks_allowanceThroughZero() public {
        NoReturnRaceToken u = new NoReturnRaceToken();
        u.mint(FA, 1000);
        u.mint(FB, 600);
        u.mint(FC, 400);
        vm.prank(FA);
        u.approve(address(w), 1000);
        vm.prank(FB);
        u.approve(address(w), 600);
        vm.prank(FC);
        u.approve(address(w), 400);
        // pull
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(u), 100, noIssue(), 0);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(u.balanceOf(address(w)), 2000);
        // pay
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.pay, (address(u), address(0xCAFE), 500))));
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(u.balanceOf(address(0xCAFE)), 500);
        // allow, twice: the second must pass through zero
        _pass(oneCall(address(w), abi.encodeCall(ChelekWallet.allow, (address(u), address(0xCAFE), 100))));
        id = post(co, A, oneCall(address(w), abi.encodeCall(ChelekWallet.allow, (address(u), address(0xCAFE), 200))));
        _affirmAB(id);
        warpPast(co, id);
        vm.expectRevert();
        co.executeProposal(id);
        Chelek.Call[] memory two = new Chelek.Call[](2);
        two[0] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.allow, (address(u), address(0xCAFE), 0)));
        two[1] = Chelek.Call(address(w), 0, abi.encodeCall(ChelekWallet.allow, (address(u), address(0xCAFE), 200)));
        _pass(two);
        assertEq(u.allowance(address(w), address(0xCAFE)), 200);
        // sweep, book, withdraw, rescue
        vm.prank(B);
        w.sweep(address(u));
        assertEq(u.balanceOf(address(l)), 1500);
        co.withdrawFor(A, address(u));
        assertEq(u.balanceOf(FA), 750);
        u.mint(address(co), 10);
        co.rescue(address(u));
        assertEq(u.balanceOf(address(co)), 0);
        assertEq(u.balanceOf(address(l)), 760);
    }

    // ------------------------------------------------------------------
    // T12 native value
    // ------------------------------------------------------------------

    /// Value forced onto the company's address is spent by a proposal's call
    /// like any spend, on silence; nothing of the standard reads it.
    function test_T12_forcedValue_isSpentByACall() public {
        vm.deal(address(co), 3);
        Chelek.Call[] memory c = new Chelek.Call[](1);
        c[0] = Chelek.Call(address(0xE7), 3, hex"");
        uint256 id = post(co, A, c);
        warpPast(co, id);
        co.executeProposal(id);
        assertEq(address(0xE7).balance, 3);
        assertEq(address(co).balance, 0);
    }
}
