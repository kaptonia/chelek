// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ChelekBase} from "./ChelekBase.sol";
import {Chelek} from "../src/Chelek.sol";

/// A succession book as far as the standard reads one: `current(address)`
/// and `root(address)`.
contract SuccessionStub {
    mapping(address => address) internal _to;
    mapping(address => address) internal _rootOf;

    function root(address a) public view returns (address) {
        address r = _rootOf[a];
        return r == address(0) ? a : r;
    }

    function current(address a) external view returns (address) {
        address c = _to[a];
        while (c != address(0)) {
            a = c;
            c = _to[a];
        }
        return a;
    }

    function handOn(address from, address to) external {
        _to[from] = to;
        _rootOf[to] = root(from);
    }
}

/// The family's succession book, byte for byte as galeed-core ships it
/// (GaleedSuccessionBook.sol), so that the key rule is also run against the
/// contract the standard reads and not against a stand-in alone.
contract GaleedSuccessionBook {
    event Declared(address indexed from, address indexed to);
    event Acceded(address indexed holder, address indexed to, address indexed root);

    mapping(address => address) internal _rootOf;
    mapping(address => address) internal _head;
    mapping(address => address) internal _pending;
    mapping(address => bool) internal _entered;

    function root(address a) public view returns (address) {
        address r = _rootOf[a];
        return r == address(0) ? a : r;
    }

    function current(address a) public view returns (address) {
        address r = root(a);
        address h = _head[r];
        return h == address(0) ? r : h;
    }

    function pending(address a) external view returns (address) {
        return _pending[a];
    }

    function entered(address a) external view returns (bool) {
        return _entered[a];
    }

    function declare(address to) external {
        require(current(msg.sender) == msg.sender);
        require(to != address(0) && to != msg.sender && !_entered[to]);
        _pending[msg.sender] = to;
        _entered[msg.sender] = true;
        emit Declared(msg.sender, to);
    }

    function accede(address holder) external {
        require(!_entered[msg.sender] && _pending[holder] == msg.sender && current(holder) == holder);
        address r = root(holder);
        _rootOf[msg.sender] = r;
        _head[r] = msg.sender;
        delete _pending[holder];
        _entered[msg.sender] = true;
        emit Acceded(holder, msg.sender, r);
    }
}

/// The key rule (every entry admits a current key alone; a current key
/// moves a former key's seats into its own name; a claim is paid as the
/// current key has bound), passage at the window's close (no objection from
/// the deadline second; `finalize`; a finalized issue standing alone), the
/// payer's gate at a zero amount, the thirteen structural selectors, and an
/// appointment that follows its record from key to key.
contract ChelekFinality is ChelekBase {
    address internal constant SUCCESSION = 0x3dB7c505dd25361F1A66f6c5Bd96b48df27f668c;

    event Finalized(uint256 indexed id);
    event Minted(address indexed holder, uint256 seats, address payer, uint256 amount);

    Chelek internal co;
    address internal A2 = address(0xA2);
    address internal D = address(0xD);
    address internal E = address(0xE);
    address internal P = address(0x9A7E4);
    address internal OP = address(0x0909);

    function setUp() public {
        setUpBase();
        co = foundDefault(); // A 10, B 6, C 4
    }

    function _succession() internal returns (SuccessionStub s) {
        vm.etch(SUCCESSION, address(new SuccessionStub()).code);
        s = SuccessionStub(SUCCESSION);
    }

    function _times(uint256 id) internal view returns (uint256 deadline, uint256 expiry) {
        (,,, deadline, expiry,,,,,,) = co.proposalOf(id);
    }

    function _state(uint256 id) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(id);
    }

    function _affirmAB(uint256 id) internal {
        vm.prank(A);
        co.affirm(id);
        vm.prank(B);
        co.affirm(id);
    }

    /// One issue, posted by A and affirmed by A and B (16 of 20).
    function _issue(address holder, address payer, uint256 seats, uint256 amount) internal returns (uint256 id) {
        Chelek.Issue[] memory i = new Chelek.Issue[](1);
        i[0] = Chelek.Issue(holder, payer, seats, amount);
        vm.prank(A);
        id = co.propose(0, noCalls(), address(tok), 0, i, keccak256("file"));
        _affirmAB(id);
    }

    function _plain(address who) internal returns (uint256 id) {
        id = post(co, who, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", who)));
    }

    function _retentionAct() internal returns (uint256 id) {
        id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        _affirmAB(id);
    }

    function _appoint(address m) internal {
        string[] memory tags = new string[](1);
        tags[0] = "sales";
        uint256 id = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.appoint, (m, tags))));
        _affirmAB(id);
        warpPast(co, id);
        co.executeProposal(id);
    }

    // ---- the key rule ----

    function test_key_noBookOrASilentOne_everyAddressIsItsOwnKey() public {
        uint256 id = _plain(A); // no code at the book's address
        vm.prank(B);
        co.object(id);
        vm.etch(SUCCESSION, hex"00"); // code that answers nothing
        id = _plain(A);
        vm.prank(C);
        co.object(id);
        vm.etch(SUCCESSION, hex"60406000f3"); // code that answers 64 bytes
        id = _plain(B);
        vm.prank(A);
        co.transferSeats(D, 1);
        assertEq(co.seatsOf(D), 1);
    }

    function test_key_formerKeyRefusedAtEveryEntry() public {
        uint256 id = _plain(B);
        uint256 iss = _issue(D, P, 1, 0);
        SuccessionStub s = _succession();
        s.handOn(A, A2);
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
        co.dismiss(OP);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.bindWallet(FA, address(0));
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.acceptFunding(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(D, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.approveSeats(OP, 1);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeatsFrom(A, D, 1);
        vm.stopPrank();
        // the current key holds nothing until it takes the seats over
        vm.prank(A2);
        vm.expectRevert(Chelek.NotHolder.selector);
        co.object(id);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        vm.prank(A2);
        co.object(id);
        assertTrue(_state(id) == Chelek.State.Objected);
        // the other holders were never touched
        vm.prank(C);
        co.affirm(iss);
    }

    function test_key_currentKeyMovesFormerKeysSeatsToItselfAlone() public {
        SuccessionStub s = _succession();
        s.handOn(A, A2);
        // not to another address: that takes the allowance A never gave
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, D, 1);
        // not by a key that is not A's current key
        vm.prank(B);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, B, 1);
        // not from a holder whose record never moved
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(B, A2, 1);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 4);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 6);
        assertEq(co.seatsOf(A), 0);
        assertEq(co.seatsOf(A2), 10);
        assertFalse(co.holds(A));
        // a second hand-on reaches both former keys
        address A3 = address(0xA3);
        s.handOn(A2, A3);
        vm.prank(A3);
        co.transferSeatsFrom(A2, A3, 10);
        assertEq(co.seatsOf(A3), 10);
    }

    function test_key_claimPaidAsTheCurrentKeyHasBound() public {
        tok.mint(co.ledger(), 2000);
        co.book(address(tok)); // A's share: 1000
        SuccessionStub s = _succession();
        s.handOn(A, A2);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(A2), 1000); // A2 has bound nothing: paid at its own address
        assertEq(tok.balanceOf(FA), 0); // and never where the former key had bound
        assertEq(tok.balanceOf(A), 0);
        address PAY = address(0xBA7);
        vm.prank(A2);
        co.bindWallet(address(0xF2), PAY);
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(PAY), 1000);
    }

    function test_key_againstTheFamilysBook() public {
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        GaleedSuccessionBook book = GaleedSuccessionBook(SUCCESSION);
        uint256 id = _plain(B);
        // declared and not yet acceded: the declaring key still acts
        vm.prank(A);
        book.declare(A2);
        vm.prank(A);
        co.affirm(id);
        vm.prank(A2);
        vm.expectRevert(Chelek.SeatsNotApproved.selector);
        co.transferSeatsFrom(A, A2, 1);
        // acceded: the record's current key is A2, at the book and at the table
        vm.prank(A2);
        book.accede(A);
        assertEq(book.current(A), A2);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.object(id);
        vm.prank(A);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.transferSeats(D, 1);
        // a claim under the former key is paid to the current one
        tok.mint(co.ledger(), 2000);
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(A2), 1000);
        assertEq(tok.balanceOf(FA), 0);
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        assertEq(co.seatsOf(A2), 10);
        vm.prank(A2);
        co.object(id);
        assertTrue(_state(id) == Chelek.State.Objected);
        // a second hand-on: A3 reaches what stands under either former key
        address A3 = address(0xA3);
        vm.prank(B);
        co.transferSeats(A2, 1);
        vm.prank(A2);
        book.declare(A3);
        vm.prank(A3);
        book.accede(A2);
        vm.prank(A3);
        co.transferSeatsFrom(A2, A3, 11);
        assertEq(co.seatsOf(A3), 11);
        vm.prank(A2);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.approveSeats(OP, 1);
    }

    function test_key_payerGateAdmitsACurrentKeyAlone() public {
        uint256 id = _issue(D, P, 5, 500);
        fund(P, 500, address(co));
        vm.prank(P);
        co.consentIssue(id);
        SuccessionStub s = _succession();
        s.handOn(P, address(0x92));
        warpPast(co, id);
        vm.prank(P);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.executeProposal(id);
    }

    // ---- an appointment follows the record ----

    function _managerPost(address who) internal returns (uint256 id) {
        vm.prank(who);
        id = co.propose(
            0, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", who)), address(0), 0, noIssue(), bytes32(0)
        );
    }

    function test_manager_appointmentFollowsTheRecordsKeys() public {
        address M = address(0x11A);
        address M2 = address(0x11B);
        _appoint(M);
        uint256 first = _managerPost(M); // posted under the first key
        SuccessionStub s = _succession();
        s.handOn(M, M2);
        // the former key posts nothing; the record's current key holds the pen
        vm.prank(M);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        (bool active, uint32 epoch,) = co.managerOf(M2);
        assertTrue(active);
        (bool activeOld, uint32 epochOld,) = co.managerOf(M);
        assertTrue(activeOld);
        assertEq(epoch, epochOld); // one appointment, read under either key
        uint256 second = _managerPost(M2);
        // still no structural act from a manager's pen
        vm.prank(M2);
        vm.expectRevert(Chelek.ManagerStructural.selector);
        co.propose(
            0,
            oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 1, 0, 0))),
            address(0),
            0,
            noIssue(),
            bytes32(0)
        );
        // what was posted under the first key passes as it would have
        warpPast(co, second);
        co.executeProposal(first);
        assertTrue(_state(first) == Chelek.State.Executed);
        // one dismissal, naming either key, ends the appointment for the record
        vm.prank(C);
        co.dismiss(M);
        (active,,) = co.managerOf(M2);
        assertFalse(active);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(second);
        vm.prank(M2);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
    }

    function test_manager_appointedUnderALaterKey_isTheSameRecord() public {
        address M = address(0x11A);
        address M2 = address(0x11B);
        address M3 = address(0x11C);
        SuccessionStub s = _succession();
        s.handOn(M, M2);
        _appoint(M2); // the table names the current key
        _managerPost(M2);
        s.handOn(M2, M3); // and the appointment goes on with the record
        vm.prank(M2);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        _managerPost(M3);
        // a stranger's record is no manager
        vm.prank(D);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        vm.prank(B);
        co.dismiss(M3);
        (bool active,,) = co.managerOf(M);
        assertFalse(active);
    }

    function test_manager_followsTheRecord_againstTheFamilysBook() public {
        address M = address(0x11A);
        address M2 = address(0x11B);
        _appoint(M);
        vm.etch(SUCCESSION, address(new GaleedSuccessionBook()).code);
        GaleedSuccessionBook book = GaleedSuccessionBook(SUCCESSION);
        vm.prank(M);
        book.declare(M2);
        _managerPost(M); // declared and not yet acceded: the first key still holds the pen
        vm.prank(M2);
        vm.expectRevert(Chelek.NotPoster.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        vm.prank(M2);
        book.accede(M);
        assertEq(book.root(M2), M);
        vm.prank(M);
        vm.expectRevert(Chelek.NotCurrent.selector);
        co.propose(0, oneCall(address(tok), hex"00000000"), address(0), 0, noIssue(), bytes32(0));
        uint256 id = _managerPost(M2);
        warpPast(co, id);
        co.executeProposal(id);
        assertTrue(_state(id) == Chelek.State.Executed);
    }

    // ---- passage at the window's close ----

    function test_object_admittedInsideTheWindowAlone() public {
        uint256 id = _plain(A);
        (uint256 deadline,) = _times(id);
        vm.warp(deadline - 1);
        uint256 snap = vm.snapshotState();
        vm.prank(C);
        co.object(id);
        assertTrue(_state(id) == Chelek.State.Objected);
        vm.revertToState(snap);
        vm.warp(deadline);
        vm.prank(C);
        vm.expectRevert(Chelek.AfterDeadline.selector);
        co.object(id);
        co.executeProposal(id);
        assertTrue(_state(id) == Chelek.State.Executed);
    }

    function test_finalize_refusals() public {
        uint256 id = _plain(A);
        (uint256 deadline, uint256 expiry) = _times(id);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.finalize(id);
        vm.expectRevert(Chelek.NoProposal.selector);
        co.finalize(id + 1);
        uint256 st = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setRetention, (address(tok), 100, 0, 0))));
        vm.prank(A);
        co.affirm(st); // 10 of 20: half is short of a majority
        vm.warp(deadline);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.finalize(st);
        vm.expectEmit(true, false, false, false, address(co));
        emit Finalized(id);
        co.finalize(id);
        assertTrue(_state(id) == Chelek.State.Final);
        vm.expectRevert(Chelek.NotPending.selector);
        co.finalize(id);
        vm.prank(A);
        vm.expectRevert(Chelek.NotPending.selector);
        co.affirm(id);
        vm.prank(C);
        vm.expectRevert(Chelek.NotPending.selector);
        co.object(id);
        vm.warp(expiry + 1);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(id);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.finalize(st);
    }

    function test_finalize_laterSeatMovesUnmakeNoMajority() public {
        uint256 id = _retentionAct();
        warpPast(co, id);
        uint256 snap = vm.snapshotState();
        // unfinalized, the majority is read when the act is fired
        vm.prank(A);
        co.transferSeats(D, 10);
        vm.expectRevert(Chelek.NoMajority.selector);
        co.executeProposal(id);
        vm.revertToState(snap);
        co.finalize(id);
        vm.prank(A);
        co.transferSeats(D, 10);
        vm.prank(B);
        co.transferSeats(D, 6);
        co.executeProposal(id);
        (uint16 bps,,,,) = co.retention(address(tok));
        assertEq(bps, 100);
        assertTrue(_state(id) == Chelek.State.Executed);
    }

    function test_finalize_laterDismissalUnmakesNothing() public {
        address M = address(0x11A);
        _appoint(M);
        vm.prank(M);
        uint256 id = co.propose(
            0, oneCall(address(tok), abi.encodeWithSignature("balanceOf(address)", M)), address(0), 0, noIssue(), bytes32(0)
        );
        warpPast(co, id);
        uint256 snap = vm.snapshotState();
        vm.prank(C);
        co.dismiss(M);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.executeProposal(id);
        vm.expectRevert(Chelek.ManagerGone.selector);
        co.finalize(id);
        vm.revertToState(snap);
        co.finalize(id);
        vm.prank(C);
        co.dismiss(M);
        co.executeProposal(id);
        assertTrue(_state(id) == Chelek.State.Executed);
    }

    function test_finalize_payerSpeaksAndFiresAfterwards() public {
        uint256 id = _issue(D, P, 5, 500);
        fund(P, 500, address(co));
        warpPast(co, id);
        co.finalize(id); // by anyone, before the payer has spoken
        assertEq(co.standing(), id + 1);
        vm.prank(P);
        co.consentIssue(id);
        vm.prank(P);
        co.executeProposal(id);
        assertEq(co.seatsOf(D), 5);
        assertEq(tok.balanceOf(co.wallet()), 500);
        assertEq(co.standing(), 0);
    }

    // ---- a finalized issue stands alone ----

    function test_standing_holdsTheSeatCountAndEveryActToItsWindow() public {
        uint256 x = _issue(D, P, 5, 0); // gated at a zero amount: P alone fires it
        uint256 y = _issue(E, E, 3, 0); // a gift anyone may fire
        uint256 z = _plain(A);
        warpPast(co, x);
        assertEq(co.standing(), 0);
        co.finalize(x);
        assertEq(co.standing(), x + 1);
        // no other issue is finalized or minted
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(y);
        vm.expectRevert(Chelek.Held.selector);
        co.executeProposal(y);
        assertEq(co.seatCount(), 20);
        // an act that mints nothing passes as ever
        co.executeProposal(z);
        co.finalize(_plainAt());
        // and no act runs ahead of its window, every seat affirming
        uint256 w = _plain(A);
        vm.prank(A);
        co.affirm(w);
        vm.prank(B);
        co.affirm(w);
        vm.prank(C);
        co.affirm(w);
        vm.expectRevert(Chelek.BeforeDeadline.selector);
        co.executeProposal(w);
        // the payer fires; the stand ends with the minting
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(x);
        vm.expectEmit(true, false, false, true, address(co));
        emit Minted(D, 5, P, 0);
        vm.prank(P);
        co.executeProposal(x);
        assertEq(co.standing(), 0);
        assertEq(co.seatCount(), 25);
        co.executeProposal(y); // ungated: no word against the table as posted
        assertEq(co.seatCount(), 28);
    }

    /// A plain act already past its deadline, for a finalization beside a standing issue.
    function _plainAt() internal returns (uint256 id) {
        id = _plain(B);
        warpPast(co, id);
    }

    function test_standing_lapsesWithTheExpiry() public {
        uint256 x = _issue(D, P, 5, 0);
        uint256 y = _issue(E, E, 3, 0);
        (, uint256 expiry) = _times(x);
        warpPast(co, x);
        co.finalize(x);
        vm.warp(expiry);
        assertEq(co.standing(), x + 1); // the expiry second is still inside
        vm.expectRevert(Chelek.Held.selector);
        co.executeProposal(y);
        vm.warp(expiry + 1);
        assertEq(co.standing(), 0);
        vm.prank(P);
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(x);
        // unanimity completes consent on any clock again
        uint256 w = _plain(A);
        vm.prank(A);
        co.affirm(w);
        vm.prank(B);
        co.affirm(w);
        vm.prank(C);
        co.affirm(w);
        co.executeProposal(w);
        // and another issue may stand
        uint256 v = _issue(E, P, 1, 0);
        warpPast(co, v);
        co.finalize(v);
        assertEq(co.standing(), v + 1);
    }

    function test_standing_unanimityStillFiresTheIssueItselfBeforeAnyStand() public {
        uint256 x = _issue(D, D, 5, 0);
        vm.prank(C);
        co.affirm(x); // every seat
        co.executeProposal(x); // before the deadline, no issue standing
        assertEq(co.seatsOf(D), 5);
    }

    // ---- the payer's gate ----

    function test_gate_zeroAmountWithAPayerNotTheHolder_firedByThePayerAlone() public {
        uint256 x = _issue(D, P, 5, 0);
        warpPast(co, x);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(x);
        vm.prank(D);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(x);
        vm.prank(P);
        co.executeProposal(x); // no word and no money asked of it
        assertEq(co.seatsOf(D), 5);
        assertEq(tok.balanceOf(co.wallet()), 0);
    }

    function test_gate_seatCountAsPostedOrNoMinting() public {
        uint256 x = _issue(D, P, 5, 0);
        uint256 y = _issue(E, E, 3, 0);
        warpPast(co, x);
        co.executeProposal(y); // 23 seats
        vm.expectRevert(Chelek.SeatsChanged.selector);
        co.finalize(x);
        vm.prank(P);
        vm.expectRevert(Chelek.SeatsChanged.selector);
        co.executeProposal(x);
    }

    function test_gate_twoPayersNeverFire() public {
        Chelek.Issue[] memory i = new Chelek.Issue[](2);
        i[0] = Chelek.Issue(D, P, 1, 0);
        i[1] = Chelek.Issue(E, OP, 1, 0);
        vm.prank(A);
        uint256 id = co.propose(0, noCalls(), address(tok), 0, i, keccak256("file"));
        _affirmAB(id);
        warpPast(co, id);
        vm.prank(P);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
        vm.prank(OP);
        vm.expectRevert(Chelek.NotPayer.selector);
        co.executeProposal(id);
    }

    // ---- the thirteen ----

    function test_structural_theFourNewSelectors() public {
        bytes4[4] memory sels = [
            bytes4(keccak256("declare(address)")),
            bytes4(keccak256("accede(address)")),
            bytes4(keccak256("record(uint256,address)")),
            bytes4(keccak256("strike(uint256)"))
        ];
        address M = address(0x11A);
        _appoint(M);
        for (uint256 k = 0; k < 4; k++) {
            bytes memory data = abi.encodePacked(sels[k], bytes32(uint256(1)), bytes32(uint256(2)));
            uint256 id = post(co, A, oneCall(address(0xBEEF), data));
            (,, bool structural,,,,,,,,) = co.proposalOf(id);
            assertTrue(structural);
            vm.prank(M);
            vm.expectRevert(Chelek.ManagerStructural.selector);
            co.propose(0, oneCall(address(0xBEEF), data), address(0), 0, noIssue(), bytes32(0));
            // three bytes of a selector are no selector
            bytes memory short = abi.encodePacked(bytes3(sels[k]));
            id = post(co, A, oneCall(address(0xBEEF), short));
            (,, structural,,,,,,,,) = co.proposalOf(id);
            assertFalse(structural);
        }
    }
}
