// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// SEC, audit round three of the book without bidding. The gate
/// `_unheld(firing, deal)` read line by line against `mint`:
///
/// - the word the gate reads (the first after the selector) is the deal
///   `mint` decodes for every note `mint` accepts, a note encoded off the
///   canonical form among them;
/// - the gate reads the whole of the standing proposal, and that read costs
///   a small part of what posting the proposal cost;
/// - a minting of the deal fired while no issue stands pays its price with
///   its seats in the one call (the gate is open, the firing is the minting);
/// - the gate reads the first call alone: a second note in a standing
///   minting holds nothing back (the subscriber's client signs only on the
///   one-call shape, book document s8).
contract SecA3Gate is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    function _state(uint256 pid) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(pid);
    }

    /// `note(deal, [s], until)` with the array's offset at 0xa0 instead of
    /// 0x60, two words of padding before the array, and a word of trailing
    /// junk: the ABI decodes it as the canonical note, and it is not that
    /// note byte for byte.
    function _offNote(bytes32 deal, address s, uint256 until) internal pure returns (bytes memory) {
        return abi.encodePacked(
            ChelekBook.note.selector,
            deal,
            uint256(0xa0),
            until,
            bytes32(uint256(0xdead)),
            bytes32(uint256(0xbeef)),
            uint256(1),
            uint256(uint160(s)),
            bytes32(uint256(0xfeed))
        );
    }

    /// A minting of X's deal whose note is encoded off the canonical form
    /// stands. The gate reads it as the deal's own minting: `collect` and
    /// `mint` of a passed note-only proposal of the deal are `TooEarly`;
    /// `mint` of the standing minting decodes the same deal, pays and mints.
    function test_offCanonicalNoteOfTheDeal_gateReadsTheDealMintDecodes() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        bytes memory d = _offNote(deal, S1, until);
        assertTrue(keccak256(d) != keccak256(noteData(deal, l1(S1), until)), "not the canonical bytes");
        (bytes32 dd, address[] memory ss, uint256 uu) = abi.decode(_tail(d), (bytes32, address[], uint256));
        assertEq(dd, deal);
        assertEq(ss.length, 1);
        assertEq(ss[0], S1);
        assertEq(uu, until);
        uint256 m = postRaw(co, oneCall(address(book), d), 0, oneIssue(X, address(book), 2, 0));
        uint256 alone = post(co, A, oneCall(address(book), noteData(deal, l1(S1), until)));
        affirmAB(co, alone);
        passAndFinalize(co, m);
        assertEq(co.standing(), m + 1);
        bytes[] memory rc = r1(k1, deal);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, rc);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(alone, rc);
        uint256 w0 = bal(co.wallet());
        book.mint(m, rc);
        assertEq(co.seatsOf(X), 2);
        assertEq(bal(co.wallet()), w0 + 2 * P);
        assertTrue(lockV(book, lockId).paid);
        assertEq(co.standing(), 0);
    }

    function _tail(bytes memory d) internal pure returns (bytes memory r) {
        r = new bytes(d.length - 4);
        for (uint256 i = 0; i < r.length; i++) {
            r[i] = d[i + 4];
        }
    }

    /// An unrelated issue stands carrying 16,000 bytes of call data. Under
    /// it `collect` reads the whole proposal and pays: measured with the
    /// company's and the book's storage cold, it costs under an eighth of
    /// what posting that proposal cost (about 2.3k gas a stored word read
    /// against about 24k a word stored), so whatever one transaction could
    /// post, one transaction can read.
    function test_gas_collectUnderALargeStandingIssue_boundedByItsPosting() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), until);
        bytes memory big = new bytes(16_000);
        for (uint256 i = 0; i < big.length; i++) {
            big[i] = 0xab;
        }
        Chelek.Call[] memory calls = oneCall(address(0xBEEF), big);
        Chelek.Issue[] memory issue = oneIssue(A, A, 1, 0);
        uint256 g0 = gasleft();
        vm.prank(A);
        uint256 pid = co.propose(0, calls, address(tok), 0, issue, keccak256("large"));
        uint256 posting = g0 - gasleft();
        passAndFinalize(co, pid);
        assertEq(co.standing(), pid + 1);
        bytes[] memory rc = r1(k1, deal);
        vm.cool(address(co));
        vm.cool(address(book));
        uint256 w0 = bal(co.wallet());
        uint256 g1 = gasleft();
        book.collect(lockId, rc);
        uint256 reading = g1 - gasleft();
        assertEq(bal(co.wallet()), w0 + 2 * P);
        emit log_named_uint("posting gas", posting);
        emit log_named_uint("collect gas under it", reading);
        assertLt(reading * 8, posting, "the read costs under an eighth of the posting");
    }

    /// A minting of X's deal, passed and past its deadline, fired with no
    /// issue standing: the gate is open (nothing stands) and the one call
    /// pays the price and mints the seats together. The same second, before
    /// the minting is fired, `collect` would pay apart from the seats: the
    /// subscriber signs once its minting stands (book document s8).
    function test_mintingFiredUnfinalized_nothingStands_paysWithItsSeats() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 3, l1(S1), until);
        uint256 m = postMint(X, 3, deal, l1(S1), until);
        affirmAB(co, m);
        warpPast(co, m);
        assertEq(co.standing(), 0);
        bytes[] memory rc = r1(k1, deal);
        uint256 snap = vm.snapshotState();
        book.collect(lockId, rc);
        assertEq(co.seatsOf(X), 0, "collect pays apart from the seats while nothing stands");
        vm.revertToState(snap);
        uint256 w0 = bal(co.wallet());
        book.mint(m, rc);
        assertEq(co.seatsOf(X), 3);
        assertEq(bal(co.wallet()), w0 + 3 * P);
        assertTrue(lockV(book, lockId).paid);
        assertEq(uint8(_state(m)), uint8(Chelek.State.Executed));
    }

    /// One standing issue mints to X and to Y and carries the notes of both
    /// deals, X's first. The gate reads the first call alone: Y's price is
    /// collected while the issue stands, ahead of Y's seats; X's waits for
    /// the issue. A subscriber's client signs only where its minting is of
    /// the one-call shape whose first call is its own note (book document
    /// s7, s8), and Y's would not have signed.
    function test_secondNoteInAStandingMinting_holdsNothingBack() public {
        uint256 until = now_() + 10 days;
        (bytes32 dx, uint256 lx) = subscribeAs(X, P, 2, l1(S1), until);
        (bytes32 dy, uint256 ly) = subscribeAs(Y, P, 1, l1(S2), until);
        Chelek.Call[] memory calls = new Chelek.Call[](2);
        calls[0] = Chelek.Call(address(book), 0, noteData(dx, l1(S1), until));
        calls[1] = Chelek.Call(address(book), 0, noteData(dy, l1(S2), until));
        Chelek.Issue[] memory issue = new Chelek.Issue[](2);
        issue[0] = Chelek.Issue(X, address(book), 2, 0);
        issue[1] = Chelek.Issue(Y, address(book), 1, 0);
        uint256 m = postRaw(co, calls, 0, issue);
        passAndFinalize(co, m);
        assertEq(co.standing(), m + 1);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lx, r1(k1, dx));
        uint256 w0 = bal(co.wallet());
        book.collect(ly, r1(k2, dy));
        assertEq(bal(co.wallet()), w0 + P);
        assertEq(co.seatsOf(Y), 0);
        book.mint(m, r1(k1, dx));
        assertEq(co.seatsOf(X), 2);
        assertEq(co.seatsOf(Y), 1);
        assertTrue(lockV(book, lx).paid);
        assertEq(bal(address(book)), 0);
    }
}
