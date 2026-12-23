// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekWallet} from "../src/ChelekWallet.sol";
import {SuccessionStub, GaleedSuccessionBook} from "./Chelek.finality.t.sol";

/// The key rule at its edges: every entry under each regime of the book's
/// address before the family's book stands (nothing, code that answers
/// nothing, code that reverts, code that answers 64 bytes) lands as at the
/// base, and the rule binds from the moment the book is deployed; a former
/// key's allowance still serves its operator; a current key reaches every
/// former key of its record; a former key's own claim and sweep; a pending
/// declaration; the upstream veto read at the lower company's current key;
/// a gated payer whose key moved on.
contract ChelekKeyRule is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    Chelek internal co; // A 10, B 6, C 4, bound to FA, FB, FC
    Chelek internal up; // a table at which co holds 5 seats and D 5
    address internal A2 = address(0xA2);
    address internal A3 = address(0xA3);
    address internal D = address(0xD);
    address internal E = address(0xE);
    address internal P = address(0x9A7E4);
    address internal P2 = address(0x9A7E5);
    address internal OP = address(0x0909);
    address internal M = address(0x11A);

    function setUp() public {
        setUpBase();
        co = foundDefault();
        CharterValues memory u = defaultCharter();
        u.charterHash = keccak256("an upper table");
        u.seats = 10;
        u.holders = new Chelek.Holder[](2);
        u.holders[0] = Chelek.Holder(address(co), 5);
        u.holders[1] = Chelek.Holder(D, 5);
        up = foundCompany(u);
    }

    function _stub() internal returns (SuccessionStub s) {
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        s = SuccessionStub(SUCCESSION);
    }

    function _family() internal returns (GaleedSuccessionBook b) {
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        b = GaleedSuccessionBook(SUCCESSION);
    }

    function _state(Chelek c, uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = c.proposalOf(id);
    }

    function _affirmed(Chelek c, uint256 id) internal view returns (uint256 a) {
        (,,,,,,,,,, a) = c.proposalOf(id);
    }

    function _plain(Chelek c, address who) internal returns (uint256 id) {
        id = post(c, who, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", who)));
    }

    function _issue(address holder, address payer, uint256 seats) internal returns (uint256 id) {
        Chelek.Issue[] memory i = new Chelek.Issue[](1);
        i[0] = Chelek.Issue(holder, payer, seats, 0);
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, i, keccak256("file"));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    function _appoint(address m) internal {
        string[] memory tags = new string[](0);
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (m, tags))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    /// Every one of the thirteen entries and the payer's gate, each by the
    /// address itself, lands as it did at the base.
    function _everyEntryLands() internal {
        _appoint(M);
        uint256 gated = _issue(E, P, 1); // zero price, its payer not its holder
        uint256 id = _plain(co, A);
        vm.prank(B);
        co.affirm(id);
        vm.prank(C);
        co.consentIssue(gated);
        vm.prank(C);
        co.bindWallet(FC, address(0xBA7));
        vm.prank(FC);
        co.acceptFunding(C);
        vm.prank(A);
        co.approveSeats(OP, 4);
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 1);
        vm.prank(OP);
        co.holdSeats(A, 2);
        vm.prank(OP);
        co.releaseSeats(A, D, 1);
        vm.prank(A);
        co.transferSeats(D, 1);
        vm.prank(M);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), 0);
        vm.prank(C);
        co.dismiss(M);
        // the upstream veto through this company, and this company's own veto
        uint256 upId = _plain(up, D);
        vm.prank(A);
        co.objectUpstream(address(up), upId, new address[](0));
        assertTrue(_state(up, upId) == Chelek.State.Objected);
        vm.prank(C);
        co.object(id);
        assertTrue(_state(co, id) == Chelek.State.Objected);
        // the gate: the payer itself fires it
        warpPast(co, gated);
        vm.prank(P);
        co.executeProposal(gated);
        assertEq(co.seatsOf(E), 1);
        assertEq(co.seatsOf(D), 3);
        assertEq(co.seatsOf(A), 7);
        (uint256 byOp, uint256 all) = co.heldSeats(A, OP);
        assertEq(byOp, 1);
        assertEq(all, 1);
        // claims are paid as each address itself bound
        tok.mint(co.ledger(), 2100);
        co.withdrawFor(C, address(tok));
        assertEq(tok.balanceOf(address(0xBA7)), 400);
    }

    /// Then the family's book comes to stand: from that moment a key that
    /// has handed its record on is refused, its current key takes over.
    function _bookArrivesAndBinds() internal {
        GaleedSuccessionBook book = _family();
        uint256 id = _plain(co, B);
        vm.prank(A);
        book.declare(A2);
        vm.prank(A2);
        book.accede(A);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.affirm(id);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 6); // A's free seats: 7 less the one on hold
        vm.prank(A2);
        co.affirm(id);
        assertEq(co.seatsOf(A2), 6);
        assertEq(co.seatsOf(A), 1);
    }

    function test_noBook_everyEntryAsAtTheBase_untilTheBookIsDeployed() public {
        assertEq(SUCCESSION.code.length, 0);
        _everyEntryLands();
        _bookArrivesAndBinds();
    }

    function test_silentBook_everyEntryAsAtTheBase_untilTheBookIsDeployed() public {
        vm.etch(SUCCESSION, hex"00"); // stops: answers nothing
        _everyEntryLands();
        _bookArrivesAndBinds();
    }

    function test_revertingBook_everyEntryAsAtTheBase_untilTheBookIsDeployed() public {
        vm.etch(SUCCESSION, hex"60006000fd"); // reverts
        _everyEntryLands();
        _bookArrivesAndBinds();
    }

    function test_wideBook_everyEntryAsAtTheBase_untilTheBookIsDeployed() public {
        vm.etch(SUCCESSION, hex"60406000f3"); // answers 64 bytes
        _everyEntryLands();
        _bookArrivesAndBinds();
    }

    /// What a former key affirmed counts by the seats still under it: once
    /// its current key takes them, that affirmation weighs nothing and the
    /// current key affirms on its own.
    function test_aFormerKeysAffirmation_fallsWithItsSeats() public {
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        assertEq(_affirmed(co, id), 16);
        GaleedSuccessionBook book = _family();
        vm.prank(A);
        book.declare(A2);
        vm.prank(A2);
        book.accede(A);
        assertEq(_affirmed(co, id), 16); // still under A
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(_affirmed(co, id), 6);
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        // the act is still pending past its deadline: the current key affirms on its own
        vm.prank(A2);
        co.affirm(id);
        assertEq(_affirmed(co, id), 16);
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Executed);
    }

    /// An allowance a key gave before it handed its record on still serves
    /// the operator it was given to: the operator moves and holds within
    /// it; the current key takes what is free.
    function test_aFormerKeysAllowance_stillServesItsOperator() public {
        vm.prank(A);
        co.approveSeats(OP, 5);
        SuccessionStub s = _stub();
        s.handOn(A, A2);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.approveSeats(OP, 0); // the former key withdraws nothing
        vm.prank(OP);
        co.transferSeatsFrom(A, D, 2);
        vm.prank(OP);
        co.holdSeats(A, 3);
        assertEq(co.seatAllowance(A, OP), 0);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 6);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 5);
        vm.prank(OP);
        co.releaseSeats(A, D, 3);
        assertEq(co.seatsOf(D), 5);
        assertEq(co.seatsOf(A2), 5);
        assertEq(co.seatsOf(A), 0);
        assertFalse(co.holds(A));
    }

    /// Three keys in a row: the current key takes from the first key and
    /// from the second directly, whatever stands under either.
    function test_theCurrentKey_reachesEveryFormerKeyOfItsRecord() public {
        SuccessionStub s = _stub();
        s.handOn(A, A2);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 4);
        s.handOn(A2, A3);
        vm.prank(A2);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(A, A2, 6);
        vm.prank(A3);
        co.transferSeatsFrom(A, A3, 6);
        vm.prank(A3);
        co.transferSeatsFrom(A2, A3, 4);
        assertEq(co.seatsOf(A3), 10);
        assertEq(co.holders().length, 3);
    }

    /// A former key's own claim is paid as the current key has bound, and
    /// its sweep (the wallet asks `holds` alone) books the wallet to the
    /// seats and pays it nothing; once its seats are taken over it is no
    /// holder and sweeps nothing.
    function test_aFormerKeysClaimAndSweep_payTheCurrentKey() public {
        SuccessionStub s = _stub();
        s.handOn(A, A2);
        vm.prank(A2);
        co.bindWallet(address(0xF2), address(0xBA7));
        tok.mint(co.ledger(), 2000);
        vm.prank(A);
        co.withdraw(address(tok));
        assertEq(tok.balanceOf(address(0xBA7)), 1000);
        assertEq(tok.balanceOf(A), 0);
        assertEq(tok.balanceOf(FA), 0);
        ChelekWallet w = ChelekWallet(co.wallet());
        tok.mint(address(w), 4000);
        vm.prank(A);
        w.sweep(address(tok));
        assertEq(tok.balanceOf(address(w)), 0);
        assertEq(tok.balanceOf(A), 0);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(address(0xBA7)), 3000);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A);
        vm.expectRevert(ChelekWallet.NotHolder.selector);
        w.sweep(address(tok));
    }

    /// Declared and not yet acceded, the record has not moved: the
    /// declaring key acts and the named key does not; the declaration may
    /// be renamed, and only the key named last accedes.
    function test_aPendingDeclaration_movesNothing() public {
        GaleedSuccessionBook book = _family();
        vm.prank(A);
        book.declare(A2);
        vm.prank(A);
        co.transferSeats(D, 1);
        uint256 id = _plain(co, B);
        vm.prank(A2);
        vm.expectRevert(Chelek.NotHolder.selector);
        co.object(id);
        vm.prank(A);
        book.declare(A3);
        vm.prank(A2);
        vm.expectRevert();
        book.accede(A);
        vm.prank(A3);
        book.accede(A);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(D, 1);
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, A2, 1);
        vm.prank(A3);
        co.transferSeatsFrom(A, A3, 9);
        assertEq(co.seatsOf(A3), 9);
    }

    /// The upstream veto reaches the upper table as this company's word, and
    /// the upper table reads this company's current key: once the company's
    /// record has moved on, the road through it is refused there until its
    /// current key takes the company's seats up and speaks itself.
    function test_upstreamVeto_isReadAtTheLowerCompanysCurrentKey() public {
        address NU = address(0x9E);
        uint256 upId = _plain(up, D);
        SuccessionStub s = _stub();
        s.handOn(address(co), NU);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.objectUpstream(address(up), upId, new address[](0));
        vm.prank(NU);
        up.transferSeatsFrom(address(co), NU, 5);
        vm.prank(NU);
        up.object(upId);
        assertTrue(_state(up, upId) == Chelek.State.Objected);
    }

    /// A gated issue names its payer's key: once that key has moved on, the
    /// former key is refused at the gate and the current key is no payer,
    /// finalized or not, and the issue waits out its expiry.
    function test_aGatedIssueWhosePayersKeyMovedOn_neverFires() public {
        uint256 id = _issue(D, P, 3);
        warpPast(co, id);
        co.finalize(id);
        SuccessionStub s = _stub();
        s.handOn(P, P2);
        vm.prank(P);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.executeProposal(id);
        vm.prank(P2);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        (,,,, uint256 expiry,,,,,,) = co.proposalOf(id);
        vm.warp(expiry + 1);
        vm.prank(P);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id);
        assertEq(co.seatCount(), 20);
    }

    /// Held seats keep their voice under a current key (the judge's hold
    /// probes); once the holder hands its record on, the seats on hold stay
    /// under the former key, which is refused, and out of the current key's
    /// reach, so they speak for nobody until the operator lets them go back.
    /// (The reading taken where the hold's "every respect" meets the key
    /// rule; see the report's text doubts.)
    function test_aHoldUnderAFormerKey_speaksForNobodyUntilReleased() public {
        vm.prank(A);
        co.approveSeats(OP, 6);
        vm.prank(OP);
        co.holdSeats(A, 6);
        SuccessionStub s = _stub();
        s.handOn(A, A2);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 4);
        uint256 id = post(co, B, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.affirm(id);
        vm.prank(A2);
        vm.expectRevert(Chelek.BadSeats.selector);
        co.transferSeatsFrom(A, A2, 6);
        vm.prank(A2);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
        assertEq(_affirmed(co, id), 10); // half of twenty: no majority
        warpPast(co, id);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.prank(OP);
        co.releaseSeats(A, A, 6);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 6);
        assertEq(_affirmed(co, id), 16);
        co.executeProposal(id);
        assertTrue(_state(co, id) == Chelek.State.Executed);
    }

    /// The table may name a former key of the manager's record: the
    /// appointment is the record's, and its current key holds the pen.
    function test_anAppointmentNamingAFormerKey_isTheRecords() public {
        address M2 = address(0x11B);
        SuccessionStub s = _stub();
        s.handOn(M, M2);
        _appoint(M);
        (bool active,,) = co.managerOf(M2);
        assertTrue(active);
        vm.prank(M);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), 0);
        vm.prank(M2);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), 0);
    }
}
