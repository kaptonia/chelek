// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekClock} from "../src/ChelekClock.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";
import {GaleedSuccessionBook, SuccessionStub} from "./Chelek.finality.t.sol";

/// Reader seat E: the two laws' sentences against the contract.
contract ELaw is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;
    Chelek internal co;
    address internal S = address(0x5757); // a stranger
    address internal P = address(0x9A7E4);
    address internal Q = address(0x9A7E5);
    address internal X = address(0x1111);
    address internal Y = address(0x2222);
    address internal Z = address(0x3333);
    address internal A2 = address(0xA2);
    address internal M = address(0x4444);

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4
    }

    // ------------------------------------------------------------------ helpers

    function _iss1(address h, address p, uint256 n, uint256 amt) internal pure returns (Chelek.Issue[] memory i) {
        i = new Chelek.Issue[](1);
        i[0] = Chelek.Issue(h, p, n, amt);
    }

    function _iss2(Chelek.Issue memory a, Chelek.Issue memory b) internal pure returns (Chelek.Issue[] memory i) {
        i = new Chelek.Issue[](2);
        i[0] = a;
        i[1] = b;
    }

    function _iss3(Chelek.Issue memory a, Chelek.Issue memory b, Chelek.Issue memory c)
        internal
        pure
        returns (Chelek.Issue[] memory i)
    {
        i = new Chelek.Issue[](3);
        i[0] = a;
        i[1] = b;
        i[2] = c;
    }

    /// The law's gated(P) (proposal/1 s4.3), written from the text.
    function _lawGated(Chelek.Issue[] memory iss) internal pure returns (bool) {
        for (uint256 i = 0; i < iss.length; i++) {
            if (iss[i].amount != 0 || iss[i].payer != iss[i].holder) return true;
        }
        return false;
    }

    /// Posted by A, affirmed by A and B (16 of 20).
    function _postIssue(Chelek.Issue[] memory iss) internal returns (uint256 id) {
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, iss, keccak256("f"));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    function _times(uint256 id) internal view returns (uint256 d, uint256 e) {
        (,,, d, e,,,,,,) = co.proposalOf(id);
    }

    function _state(uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(id);
    }

    function _structural(uint256 id) internal view returns (bool s) {
        (,, s,,,,,,,,) = co.proposalOf(id);
    }

    function _exec(uint256 id, address caller) internal returns (bytes4) {
        vm.prank(caller);
        try co.executeProposal(id) {
            return bytes4(0);
        } catch (bytes memory r) {
            return r.length >= 4 ? bytes4(r) : bytes4(0xffffffff);
        }
    }

    function _fin(uint256 id) internal returns (bytes4) {
        try co.finalize(id) {
            return bytes4(0);
        } catch (bytes memory r) {
            return r.length >= 4 ? bytes4(r) : bytes4(0xffffffff);
        }
    }

    // ------------------------------------------------------------------ 2. gated against the gate

    /// Every issue form: the law's gated(P) decides exactly whether a stranger can fire it.
    function test_gate_everyForm() public {
        Chelek.Issue[][] memory forms = new Chelek.Issue[][](10);
        forms[0] = _iss1(X, X, 2, 0); // zero price, self-paid
        forms[1] = _iss1(X, P, 2, 0); // zero price, another payer
        forms[2] = _iss1(X, X, 2, 100); // priced, self-paid
        forms[3] = _iss1(X, P, 2, 100); // priced, another payer
        forms[4] = _iss2(Chelek.Issue(X, X, 1, 0), Chelek.Issue(Y, P, 1, 0)); // mixed: free + zero other
        forms[5] = _iss2(Chelek.Issue(X, X, 1, 0), Chelek.Issue(Y, P, 1, 100)); // mixed: free + priced
        forms[6] = _iss2(Chelek.Issue(X, X, 1, 0), Chelek.Issue(Y, Y, 1, 0)); // two free
        forms[7] = _iss3(Chelek.Issue(X, X, 1, 0), Chelek.Issue(Y, Y, 1, 0), Chelek.Issue(Z, P, 1, 0)); // last gated
        forms[8] = _iss2(Chelek.Issue(X, P, 1, 0), Chelek.Issue(Y, Q, 1, 0)); // two payers
        forms[9] = _iss2(Chelek.Issue(X, P, 1, 0), Chelek.Issue(P, P, 1, 0)); // payer is also a holder
        for (uint256 f = 0; f < forms.length; f++) {
            uint256 snap = vm.snapshotState();
            uint256 id = _postIssue(forms[f]);
            (uint256 d,) = _times(id);
            vm.warp(d);
            bool g = _lawGated(forms[f]);
            bytes4 r = _exec(id, S);
            if (g) assertEq(r, Chelek.NotPayer.selector, "gated: stranger refused");
            else assertEq(r, bytes4(0), "not gated: stranger fires");
            vm.revertToState(snap);
        }
    }

    function test_gate_zeroOtherPayer_payerFiresWithoutWord_onlyWhileCountStands_andOnlyAsCurrentKey() public {
        uint256 id = _postIssue(_iss1(X, P, 2, 0));
        uint256 free = _postIssue(_iss1(Y, Y, 1, 0));
        (uint256 d,) = _times(id);
        vm.warp(d);
        uint256 snap = vm.snapshotState();
        // the payer alone, no consentIssue, no pull
        assertEq(_exec(id, X), Chelek.NotPayer.selector);
        assertEq(_exec(id, P), bytes4(0));
        assertEq(co.seatsOf(X), 2);
        vm.revertToState(snap);
        // the seat count moved: the gated one is refused, the ungated one is not (s4.4)
        assertEq(_exec(free, S), bytes4(0));
        assertEq(co.seatCount(), 21);
        assertEq(_exec(id, P), Chelek.SeatsChanged.selector);
        vm.revertToState(snap);
        // the payer handed on: its former key is refused, the new key is no payer
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        SuccessionStub(SUCCESSION).handOn(P, Q);
        assertEq(_exec(id, P), Chelek.NotCurrent.selector);
        assertEq(_exec(id, Q), Chelek.NotPayer.selector);
        // an ungated one is fired by anyone, a former key included
        SuccessionStub(SUCCESSION).handOn(S, Z);
        assertEq(_exec(free, S), bytes4(0));
    }

    function test_gate_priced_needsWordAndPull() public {
        uint256 id = _postIssue(_iss1(X, P, 2, 100));
        (uint256 d,) = _times(id);
        vm.warp(d);
        assertEq(_exec(id, X), Chelek.NotPayer.selector);
        assertEq(_exec(id, P), Chelek.PullFailed.selector); // no word yet
        tok.mint(P, 100);
        address w = co.wallet();
        vm.prank(P);
        tok.approve(w, 100);
        vm.prank(P);
        co.consentIssue(id);
        assertEq(_exec(id, P), bytes4(0));
        assertEq(co.seatsOf(X), 2);
    }

    function test_gate_finalized_sameGate() public {
        uint256 g = _postIssue(_iss1(X, P, 2, 0));
        (uint256 d, uint256 e) = _times(g);
        vm.warp(d);
        assertEq(_fin(g), bytes4(0));
        assertEq(co.standing(), g + 1);
        assertEq(_exec(g, S), Chelek.NotPayer.selector);
        uint256 snap = vm.snapshotState();
        assertEq(_exec(g, P), bytes4(0));
        assertEq(co.standing(), 0);
        vm.revertToState(snap);
        // a free one finalized: anyone
        vm.warp(e + 1);
        assertEq(co.standing(), 0);
        uint256 f = _postIssue(_iss1(Y, Y, 1, 0));
        (d,) = _times(f);
        vm.warp(d);
        assertEq(_fin(f), bytes4(0));
        assertEq(_exec(f, S), bytes4(0));
    }

    // ------------------------------------------------------------------ 3. the second of passage

    function test_clock_objectionFinalizeExecution_edges() public {
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        (uint256 d, uint256 e) = _times(id);
        uint256 snap = vm.snapshotState();
        vm.warp(d - 1);
        vm.prank(B);
        co.object(id); // inside the window
        assertTrue(_state(id) == Chelek.State.Objected);
        vm.revertToState(snap);
        vm.warp(d);
        vm.prank(B);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        co.object(id);
        vm.warp(d - 1);
        assertEq(_fin(id), Chelek.BeforeDeadline.selector);
        vm.warp(d);
        uint256 s2 = vm.snapshotState();
        assertEq(_fin(id), bytes4(0));
        assertTrue(_state(id) == Chelek.State.Final);
        // final: no objection, no affirmation, consentIssue admitted
        vm.prank(B);
        vm.expectRevert(Chelek.NotPending.selector);
        co.object(id);
        vm.prank(C);
        vm.expectRevert(Chelek.NotPending.selector);
        co.affirm(id);
        vm.prank(C);
        co.consentIssue(id);
        vm.warp(e);
        assertEq(_exec(id, S), bytes4(0));
        vm.revertToState(s2);
        vm.warp(e);
        assertEq(_fin(id), bytes4(0)); // finalize at the expiry second
        vm.warp(e + 1);
        assertEq(_exec(id, S), Chelek.AfterExpiry.selector);
        vm.revertToState(s2);
        vm.warp(e + 1);
        assertEq(_fin(id), Chelek.AfterExpiry.selector);
        assertEq(_exec(id, S), Chelek.AfterExpiry.selector);
        vm.revertToState(s2);
        vm.warp(e);
        assertEq(_exec(id, S), bytes4(0)); // pending, executed at the expiry second
    }

    function test_clock_upstreamObjection_sameEdge() public {
        // D holds a seat at a lower company L that holds seats at co
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("lower");
        c.holders = new Chelek.Holder[](1);
        c.holders[0] = Chelek.Holder(address(0xD), 1);
        c.seats = 1;
        Chelek lower = foundCompany(c);
        vm.prank(A);
        co.transferSeats(address(lower), 1);
        uint256 id = post(co, B, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        (uint256 d,) = _times(id);
        vm.warp(d);
        vm.prank(address(0xD));
        vm.expectRevert(Chelek.AfterDeadline.selector);
        lower.objectUpstream(address(co), id, new address[](0));
        vm.warp(d - 1);
        vm.prank(address(0xD));
        lower.objectUpstream(address(co), id, new address[](0));
        assertTrue(_state(id) == Chelek.State.Objected);
    }

    function test_passage_majorityReadOnceAtFinalize() public {
        // a structural act (retention), affirmed by A and B: 16 of 20
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        assertTrue(_structural(id));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        (uint256 d,) = _times(id);
        vm.warp(d);
        uint256 snap = vm.snapshotState();
        assertEq(_fin(id), bytes4(0));
        vm.prank(A);
        co.transferSeats(C, 10); // affirmers now hold 6 of 20
        assertEq(_exec(id, S), bytes4(0));
        vm.revertToState(snap);
        vm.prank(A);
        co.transferSeats(C, 10); // without finalize: read at execution
        assertEq(_exec(id, S), Chelek.NoMajority.selector);
        assertEq(_fin(id), Chelek.NoMajority.selector);
    }

    function test_passage_exactlyHalfIsNoMajority() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        vm.prank(A);
        co.affirm(id); // 10 of 20
        (uint256 d,) = _times(id);
        vm.warp(d);
        assertEq(_fin(id), Chelek.NoMajority.selector);
        vm.prank(C);
        co.affirm(id); // 14 of 20
        assertEq(_fin(id), bytes4(0));
    }

    function _appoint(address m) internal {
        string[] memory tags = new string[](1);
        tags[0] = "ops";
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (m, tags))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    function test_passage_managerReadOnceAtFinalize() public {
        _appoint(M);
        uint256 f = post(co, M, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", M)));
        uint256 g = post(co, M, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        (uint256 d,) = _times(f);
        vm.warp(d);
        assertEq(_fin(f), bytes4(0));
        vm.prank(C);
        co.dismiss(M);
        assertEq(_exec(f, S), bytes4(0)); // final: executed all the same
        assertEq(_exec(g, S), Chelek.ManagerGone.selector); // pending: dies at passage
        assertEq(_fin(g), Chelek.ManagerGone.selector);
    }

    function test_unanimity_onAnyClock_exceptWhileAnIssueStands() public {
        uint256 iss = _postIssue(_iss1(X, P, 1, 0));
        (uint256 d,) = _times(iss);
        vm.warp(d);
        uint256 act = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        vm.prank(A);
        co.affirm(act);
        vm.prank(B);
        co.affirm(act);
        vm.prank(C);
        co.affirm(act);
        uint256 snap = vm.snapshotState();
        assertEq(_exec(act, S), bytes4(0)); // every seat: at once
        vm.revertToState(snap);
        assertEq(_fin(iss), bytes4(0));
        assertEq(_exec(act, S), Chelek.BeforeDeadline.selector); // a finalized issue stands
        (, uint256 e) = _times(iss);
        vm.warp(e);
        assertEq(co.standing(), iss + 1); // the expiry second still stands
        vm.warp(e + 1);
        assertEq(co.standing(), 0);
    }

    // ------------------------------------------------------------------ 1. the structural reading

    function _sel(string memory s) internal pure returns (bytes4) {
        return bytes4(keccak256(bytes(s)));
    }

    function test_structural_thirteen_anyTo_managerRefused_majorityNeeded() public {
        string[13] memory ss = [
            "setSchedule(uint256,uint256,uint256[40])",
            "setSuccessor(address)",
            "appoint(address,string[])",
            "setRetention(address,uint16,uint256,uint32)",
            "affirm(uint256)",
            "transferSeats(address,uint256)",
            "approveSeats(address,uint256)",
            "bindWallet(address,address)",
            "allow(address,address,uint256)",
            "declare(address)",
            "accede(address)",
            "record(uint256,address)",
            "strike(uint256)"
        ];
        address copies = create2Address(DEPLOYER, keccak256("chelek/1/copies"), keccak256(type(ChelekCopies).creationCode));
        address[4] memory tos = [address(0xBEEF), SUCCESSION, copies, address(co)];
        _appoint(M);
        for (uint256 i = 0; i < 13; i++) {
            for (uint256 t = 0; t < 4; t++) {
                bytes memory data = abi.encodePacked(_sel(ss[i]), uint256(1), uint256(2));
                // a manager posts none
                vm.prank(M);
                vm.expectRevert(Chelek.ManagerStructural.selector);
                co.propose(0, oneCall(tos[t], data), address(0), 0, noIssue(), bytes32(0));
                uint256 id = post(co, A, oneCall(tos[t], data));
                assertTrue(_structural(id), ss[i]);
                // exactly four bytes reads alike
                uint256 id4 = post(co, A, oneCall(tos[t], abi.encodePacked(_sel(ss[i]))));
                assertTrue(_structural(id4), ss[i]);
                // three bytes, or the selector at another offset, reads false
                uint256 id3 = post(co, A, oneCall(tos[t], abi.encodePacked(bytes3(_sel(ss[i])))));
                assertFalse(_structural(id3));
                uint256 idOff = post(co, A, oneCall(tos[t], abi.encodePacked(bytes4(0), _sel(ss[i]))));
                assertFalse(_structural(idOff));
                // passage asks a majority: A alone (10 of 20) is not enough
                vm.prank(A);
                co.affirm(id);
                (uint256 d,) = _times(id);
                uint256 snap = vm.snapshotState();
                vm.warp(d);
                assertEq(_fin(id), Chelek.NoMajority.selector);
                vm.revertToState(snap);
            }
        }
    }

    function test_structural_neighboursReadFalse() public {
        string[12] memory ns = [
            "declare(address,uint256,uint256,uint256,uint256,uint256)",
            "declareAcross(address,uint256,uint256,uint256,uint256,uint256,address[])",
            "current(address)",
            "root(address)",
            "record(address,uint256)",
            "strike(uint256,address)",
            "finalize(uint256)",
            "transferSeatsFrom(address,address,uint256)",
            "holdSeats(address,uint256)",
            "releaseSeats(address,address,uint256)",
            "note(bytes32,address[],uint256)",
            "fund(address)"
        ];
        for (uint256 i = 0; i < ns.length; i++) {
            uint256 id = post(co, A, oneCall(address(0xBEEF), abi.encodePacked(_sel(ns[i]), uint256(1))));
            assertFalse(_structural(id), ns[i]);
        }
    }

    // ------------------------------------------------------------------ 4. who acts for a holder; the calculator

    function test_book_absentSilentShortLong_everyAddressItsOwnKey() public {
        bytes[] memory codes = new bytes[](5);
        codes[0] = ""; // nothing stands there
        codes[1] = hex"00"; // answers nothing
        codes[2] = hex"60006000fd"; // reverts
        codes[3] = hex"60406000f3"; // answers 64 bytes
        codes[4] = hex"601f6000f3"; // answers 31 bytes
        for (uint256 i = 0; i < codes.length; i++) {
            uint256 snap = vm.snapshotState();
            vm.etch(SUCCESSION, codes[i]);
            vm.prank(A);
            co.transferSeats(A2, 1); // A acts for itself
            assertEq(co.seatsOf(A2), 1);
            vm.revertToState(snap);
        }
    }

    function test_book_lateDeployment_ruleFromThatSecond_withTheFamilyBook() public {
        vm.prank(A);
        co.transferSeats(A2, 1);
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        GaleedSuccessionBook bk = GaleedSuccessionBook(SUCCESSION);
        vm.prank(A);
        co.transferSeats(A2, 1); // no record yet: still its own key
        vm.prank(A);
        bk.declare(Z);
        vm.prank(A);
        co.transferSeats(A2, 1); // declared, not acceded: still A's
        vm.prank(Z);
        bk.accede(A);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(A2, 1);
        vm.prank(Z);
        co.transferSeatsFrom(A, Z, 7);
        assertEq(co.seatsOf(Z), 7);
        assertEq(co.seatsOf(A), 0);
    }

    function test_thirteenEntries_formerKeyRefused_andHoldRelease() public {
        uint256 id = post(co, B, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", B)));
        uint256 iss = _postIssue(_iss1(X, A, 1, 0));
        vm.prank(B);
        co.approveSeats(A, 2);
        vm.prank(A);
        co.holdSeats(B, 1);
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        SuccessionStub(SUCCESSION).handOn(A, A2);
        vm.startPrank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.object(id);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.objectUpstream(address(co), id, new address[](0));
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.affirm(id);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.consentIssue(iss);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.dismiss(M);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.bindWallet(FA, address(0));
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.acceptFunding(B);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(Z, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.approveSeats(Z, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(B, Z, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.holdSeats(B, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.releaseSeats(B, B, 1);
        // the entries that read no caller answer the former key as anyone
        co.book(address(tok));
        co.withdraw(address(tok));
        co.withdrawFor(B, address(tok));
        co.rescue(address(tok));
        vm.stopPrank();
        // the payer's gate: A is the payer of a zero-priced gated issue
        (uint256 d,) = _times(iss);
        vm.warp(d);
        assertEq(_exec(iss, A), Chelek.NotCurrent.selector);
        assertEq(_exec(iss, A2), Chelek.NotPayer.selector);
        // the hold A made is A's alone: A2 holds nothing at B
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.releaseSeats(B, B, 1);
        (uint256 byA, uint256 all) = co.heldSeats(B, A);
        assertEq(byA, 1);
        assertEq(all, 1);
        id;
    }

    function test_calculator_answersAreTheCompanyViews() public {
        address clk = create2Address(DEPLOYER, keccak256("chelek/1/clock"), keccak256(type(ChelekClock).creationCode));
        assertTrue(clk.code.length != 0);
        (uint256 off, uint256[40] memory m, uint256 n) = co.schedule();
        assertEq(n, ChelekClock(clk).count(m));
        assertEq(co.calendarBound(), ChelekClock(clk).bound(m, n, co.window()));
        uint256[5] memory ts = [block.timestamp, block.timestamp + 1, 0, 1e9 + 7, local(480, 5, 23, 59, 59)];
        uint256[4] memory ws = [uint256(1), 59, 60, 10800];
        for (uint256 i = 0; i < ts.length; i++) {
            for (uint256 j = 0; j < ws.length; j++) {
                (uint256 dd, uint256 ee) = co.walk(ts[i], ws[j]);
                uint256 d2 = ChelekClock(clk).walk(m, off, n, ts[i], ws[j]);
                assertEq(dd, d2);
                assertEq(ee, ChelekClock(clk).walk(m, off, n, d2, ws[j]));
            }
        }
        uint256 id = post(co, A, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", A)));
        (uint256 d, uint256 e) = _times(id);
        uint256 dw = ChelekClock(clk).walk(m, off, n, block.timestamp, co.window());
        assertEq(d, dw);
        assertEq(e, ChelekClock(clk).walk(m, off, n, dw, co.window()));
        // no calculator: no company; the same proxy founds once it stands
        bytes memory code = clk.code;
        vm.etch(clk, "");
        CharterValues memory c = defaultCharter();
        c.charterHash = keccak256("late clock");
        address a = deployThrough(foundingSalt(c), proxyInitcode(address(logic)));
        vm.expectRevert(Chelek.OrganFailed.selector);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        vm.etch(clk, code);
        Chelek(a).found(c.charterHash, c.seats, c.window, c.offset, c.mask, c.holders);
        assertEq(Chelek(a).seatCount(), 20);
    }

    // ------------------------------------------------------------------ 5. the corpus, structural and gated

    function _u(string memory json, string memory path) internal pure returns (uint256) {
        return vm.parseUint(vm.parseJsonString(json, path));
    }

    function _p(string memory root, uint256 i, string memory tail) internal pure returns (string memory) {
        return string(abi.encodePacked(root, "[", vm.toString(i), "]", tail));
    }

    struct Tally {
        uint256 posted;
        uint256 structuralSeen;
        uint256 newsel;
        uint256 issueExecuted;
        uint256 gatedRefused;
        uint256 freeFired;
        uint256 payerFired;
        uint256 callFailed;
    }

    function test_corpus_structuralAndGated() public {
        string memory j = vm.readFile("test/e-vectors.json");
        CharterValues memory cv = defaultCharter();
        cv.charterHash = keccak256("corpus");
        cv.window = 1;
        cv.mask = allWeekMask();
        cv.holders = new Chelek.Holder[](1);
        cv.holders[0] = Chelek.Holder(A, 1);
        cv.seats = 1;
        Chelek c1 = foundCompany(cv);
        uint256 n = vm.parseJsonUint(j, ".n");
        Tally memory t;
        for (uint256 i = 0; i < n; i++) {
            uint256 snap = vm.snapshotState();
            vm.chainId(vm.parseJsonUint(j, _p(".proposals", i, ".chain")));
            uint256 cn = vm.parseJsonUint(j, _p(".proposals", i, ".n_calls"));
            Chelek.Call[] memory calls = new Chelek.Call[](cn);
            for (uint256 k = 0; k < cn; k++) {
                string memory q = _p(_p(".proposals", i, ".calls"), k, "");
                calls[k] = Chelek.Call(
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".to"))),
                    _u(j, string(abi.encodePacked(q, ".value"))),
                    vm.parseJsonBytes(j, string(abi.encodePacked(q, ".data")))
                );
            }
            uint256 inn = vm.parseJsonUint(j, _p(".proposals", i, ".n_issue"));
            Chelek.Issue[] memory issue = new Chelek.Issue[](inn);
            for (uint256 k = 0; k < inn; k++) {
                string memory q = _p(_p(".proposals", i, ".issue"), k, "");
                issue[k] = Chelek.Issue(
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".holder"))),
                    vm.parseJsonAddress(j, string(abi.encodePacked(q, ".payer"))),
                    vm.parseJsonUint(j, string(abi.encodePacked(q, ".seats"))),
                    _u(j, string(abi.encodePacked(q, ".amount")))
                );
            }
            uint256 share = _u(j, _p(".proposals", i, ".share"));
            vm.prank(A);
            uint256 id = c1.propose(
                vm.parseJsonUint(j, _p(".proposals", i, ".window")),
                calls,
                vm.parseJsonAddress(j, _p(".proposals", i, ".token")),
                share,
                issue,
                keccak256("f")
            );
            t.posted++;
            (,, bool s,,,, bytes32 digest,,,,) = c1.proposalOf(id);
            assertEq(digest, vm.parseJsonBytes32(j, _p(".proposals", i, ".digest")), "digest");
            assertEq(s, vm.parseJsonBool(j, _p(".proposals", i, ".structural")), "structural");
            if (s) t.structuralSeen++;
            if (vm.parseJsonBool(j, _p(".proposals", i, ".newsel"))) {
                t.newsel++;
                assertTrue(s, "a new selector reads structural");
            }
            bool g = vm.parseJsonBool(j, _p(".proposals", i, ".gated"));
            assertEq(g, _lawGated(issue), "the text's gated");
            if (inn != 0 && share == 0 && vm.parseJsonBool(j, _p(".proposals", i, ".valueless"))) {
                t.issueExecuted++;
                vm.prank(A);
                c1.affirm(id);
                (,,, uint256 d,,,,,,,) = c1.proposalOf(id);
                vm.warp(d);
                vm.prank(S);
                bytes4 r;
                try c1.executeProposal(id) {} catch (bytes memory rr) { r = bytes4(rr); }
                if (g) {
                    assertEq(r, Chelek.NotPayer.selector, "gated: a stranger is refused");
                    t.gatedRefused++;
                    // one payer over every gated element, all at zero: that payer fires it
                    address only;
                    bool one = true;
                    bool zero = true;
                    for (uint256 k = 0; k < inn; k++) {
                        if (issue[k].amount != 0 || issue[k].payer != issue[k].holder) {
                            if (only == address(0)) only = issue[k].payer;
                            else if (only != issue[k].payer) one = false;
                            if (issue[k].amount != 0) zero = false;
                        }
                    }
                    if (one && zero) {
                        vm.prank(only);
                        bytes4 r2;
                        try c1.executeProposal(id) {} catch (bytes memory rr) { r2 = bytes4(rr); }
                        if (r2 == bytes4(0)) t.payerFired++;
                        else if (r2 == Chelek.CallFailed.selector) t.callFailed++;
                        else revert("payer refused");
                    }
                } else {
                    if (r == bytes4(0)) t.freeFired++;
                    else if (r == Chelek.CallFailed.selector) t.callFailed++;
                    else revert("ungated refused a stranger");
                }
            }
            vm.revertToState(snap);
        }
        emit log_named_uint("posted", t.posted);
        emit log_named_uint("structural", t.structuralSeen);
        emit log_named_uint("new selectors", t.newsel);
        emit log_named_uint("issues executed", t.issueExecuted);
        emit log_named_uint("gated refused a stranger", t.gatedRefused);
        emit log_named_uint("free fired by a stranger", t.freeFired);
        emit log_named_uint("gated fired by its payer", t.payerFired);
        emit log_named_uint("call failed", t.callFailed);
    }
}
