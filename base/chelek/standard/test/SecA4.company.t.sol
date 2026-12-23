// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook, IChelekTable, IChelekCopies} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// Reads the company's `standing()` from inside a proposal's call.
contract StandingProbe {
    Chelek internal immutable co;
    uint256 public seen; // standing() + 1 as read inside the call; 0 where never read

    constructor(Chelek c) {
        co = c;
    }

    function look() external {
        seen = co.standing() + 1;
    }
}

/// SEC, audit round four of the book without bidding: the seam with the
/// company read from the company's side.
///
/// - The book's face of the company and of the copies book names the same
///   selectors the company and the copies book answer.
/// - `_standing` (slot 68 of the company): set only by `finalize` of an
///   issue while none waits, cleared only by the execution of that issue,
///   before the issue's calls run; left stale past the issue's expiry, where
///   `standing()` answers zero and the next finalization overwrites it.
/// - `callsOf(id)` answers, byte for byte, the calls posted under `id`,
///   before and after the proposal is finalized and executed.
/// - `mint`'s note decoding at its edges: under four bytes `BadNote`; a
///   selector alone, or a signer with dirty upper bits, reverts in the
///   decoder with no data.
/// - `_alone()` reads the length of the copies book's array: two chains,
///   one chain, none.
contract SecA4Company is R0Base {
    uint256 internal constant SLOT_STANDING = 68;

    function setUp() public {
        setUpR0();
    }

    function _raw() internal view returns (uint256) {
        return uint256(vm.load(address(co), bytes32(SLOT_STANDING)));
    }

    function _expiry(uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = co.proposalOf(pid);
    }

    function _gift(address to, Chelek.Call[] memory calls) internal returns (uint256 pid) {
        vm.prank(A);
        pid = co.propose(0, calls, address(tok), 0, oneIssue(to, to, 1, 0), keccak256("gift"));
    }

    function test_face_selectorsAreTheCompanysAndTheCopiesBooks() public pure {
        assertEq(IChelekTable.foundingSalt.selector, Chelek.foundingSalt.selector);
        assertEq(IChelekTable.bindingOf.selector, Chelek.bindingOf.selector);
        assertEq(IChelekTable.wallet.selector, Chelek.wallet.selector);
        assertEq(IChelekTable.proposalCount.selector, Chelek.proposalCount.selector);
        assertEq(IChelekTable.standing.selector, Chelek.standing.selector);
        assertEq(IChelekTable.transferSeatsFrom.selector, Chelek.transferSeatsFrom.selector);
        assertEq(IChelekTable.holdSeats.selector, Chelek.holdSeats.selector);
        assertEq(IChelekTable.releaseSeats.selector, Chelek.releaseSeats.selector);
        assertEq(IChelekTable.proposalOf.selector, Chelek.proposalOf.selector);
        assertEq(IChelekTable.issueOf.selector, Chelek.issueOf.selector);
        assertEq(IChelekTable.callsOf.selector, Chelek.callsOf.selector);
        assertEq(IChelekTable.executeProposal.selector, Chelek.executeProposal.selector);
        assertEq(IChelekCopies.chainsOf.selector, ChelekCopies.chainsOf.selector);
        assertEq(bytes4(0xdc9d067b), bytes4(keccak256("current(address)")), "the succession book's current");
    }

    /// The standing word through its life.
    function test_standing_setByFinalize_staleAfterExpiry_overwritten_clearedByExecution() public {
        assertEq(_raw(), 0);
        uint256 g1 = _gift(X, noCalls());
        vm.warp(now_() + WINDOW / 2);
        uint256 g2 = _gift(Y, noCalls());
        affirmAB(co, g2);
        passAndFinalize(co, g1);
        assertEq(_raw(), g1 + 1);
        assertEq(co.standing(), g1 + 1);
        // the second issue, posted half a window later, waits: finalizing it is Held while g1 stands
        warpPast(co, g2);
        assertLe(now_(), _expiry(g1));
        vm.expectRevert(Chelek.Held.selector);
        co.finalize(g2);
        // g1's expiry passes unexecuted: the word stays, the view answers zero
        vm.warp(_expiry(g1) + 1);
        assertEq(_raw(), g1 + 1, "stale word");
        assertEq(co.standing(), 0, "nothing stands");
        vm.expectRevert(Chelek.AfterExpiry.selector);
        co.executeProposal(g1);
        // the next finalization overwrites the stale word
        assertLe(now_(), _expiry(g2));
        co.finalize(g2);
        assertEq(_raw(), g2 + 1);
        assertEq(co.standing(), g2 + 1);
        // and its execution clears it
        co.executeProposal(g2);
        assertEq(_raw(), 0);
        assertEq(co.standing(), 0);
        assertEq(co.seatsOf(Y), 1);
    }

    /// The execution of the standing issue clears the word before the
    /// issue's calls run: a call inside it reads that nothing stands.
    function test_standing_clearedBeforeTheStandingIssuesCallsRun() public {
        StandingProbe probe = new StandingProbe(co);
        uint256 g = _gift(X, oneCall(address(probe), abi.encodeCall(StandingProbe.look, ())));
        passAndFinalize(co, g);
        assertEq(co.standing(), g + 1);
        vm.prank(T);
        co.executeProposal(g);
        assertEq(probe.seen(), 1, "standing() read zero inside the issue's own call");
    }

    /// `callsOf` answers the calls posted, byte for byte, whatever happens to the proposal.
    function test_callsOf_theCallsPosted_beforeAndAfterExecution() public {
        Chelek.Call[] memory calls = new Chelek.Call[](3);
        bytes memory big = new bytes(5000);
        for (uint256 i = 0; i < big.length; i++) {
            big[i] = bytes1(uint8(i * 7 + 3));
        }
        calls[0] = Chelek.Call(address(book), 0, noteData(keccak256("d"), l2(S1, S2), 12345));
        calls[1] = Chelek.Call(address(0xBEEF), 0, big);
        calls[2] = Chelek.Call(address(tok), 0, abi.encodeWithSignature("balanceOf(address)", X));
        vm.prank(A);
        uint256 pid = co.propose(0, calls, address(0), 0, noIssue(), "");
        _same(pid, calls);
        assertEq(co.callsOf(pid).length, 3);
        warpPast(co, pid);
        co.finalize(pid);
        _same(pid, calls);
        co.executeProposal(pid);
        _same(pid, calls);
        vm.expectRevert(Chelek.NoProposal.selector);
        co.callsOf(pid + 1);
    }

    function _same(uint256 pid, Chelek.Call[] memory want) internal view {
        Chelek.Call[] memory got = co.callsOf(pid);
        assertEq(got.length, want.length);
        for (uint256 i = 0; i < want.length; i++) {
            assertEq(got[i].to, want[i].to);
            assertEq(got[i].value, want[i].value);
            assertEq(keccak256(got[i].data), keccak256(want[i].data));
        }
    }

    function _post1(bytes memory data) internal returns (uint256 pid) {
        vm.prank(A);
        pid = co.propose(0, oneCall(address(book), data), address(0), 0, noIssue(), "");
    }

    function test_mint_noteEdges_shortBadNote_selectorAloneAndDirtySignerRevertInTheDecoder() public {
        uint256 p3 = _post1(hex"8bcd6a");
        vm.expectRevert(ChelekBook.BadNote.selector);
        book.mint(p3, noSigs());
        uint256 p4 = _post1(abi.encodePacked(ChelekBook.note.selector));
        (bool ok, bytes memory ret) = address(book).call(abi.encodeCall(ChelekBook.mint, (p4, noSigs())));
        assertFalse(ok);
        assertEq(ret.length, 0, "the decoder's revert");
        // a signer with a bit above its 160
        bytes memory dirty = noteData(keccak256("d"), l1(S1), now_() + 1 days);
        uint256 at = 4 + 32 * 4; // selector, deal, offset, until, length: the first element
        dirty[at + 11] = 0x01;
        uint256 pd = _post1(dirty);
        (ok, ret) = address(book).call(abi.encodeCall(ChelekBook.mint, (pd, noSigs())));
        assertFalse(ok);
        assertEq(ret.length, 0, "the decoder refuses a dirty address");
        // the same note clean is decoded and asks for its receipt
        uint256 pc = _post1(noteData(keccak256("d"), l1(S1), now_() + 1 days));
        vm.expectRevert(ChelekBook.BadReceipt.selector);
        book.mint(pc, noSigs());
    }

    /// `_alone()` reads the second word of the copies book's answer: the array's length.
    function test_alone_readsTheLengthOfTheChainsArray() public {
        recordOther(co);
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN + 1, address(0xC0B2))));
        (bool ok, bytes memory ret) =
            COPIES.staticcall(abi.encodeWithSelector(IChelekCopies.chainsOf.selector, address(co)));
        assertTrue(ok);
        assertEq(ret.length, 32 * 4, "offset, length, two chains");
        assertEq(uint256(bytes32(_slice(ret, 0))), 0x20);
        assertEq(uint256(bytes32(_slice(ret, 32))), 2);
        uint256 id = bidAs(X, 1e18, 2, now_() + 1 days);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        strikeOther(co);
        id = bidAs(X, 1e18, 2, now_() + 1 days);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(id), OUT);
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.strike, (OTHER_CHAIN + 1)));
        (ok, ret) = COPIES.staticcall(abi.encodeWithSelector(IChelekCopies.chainsOf.selector, address(co)));
        assertEq(ret.length, 64);
        assertEq(uint256(bytes32(_slice(ret, 32))), 0);
        id = bidAs(X, 1e18, 2, now_() + 1 days);
        (uint256 sold,) = sellAs(A, 1, one(id));
        assertEq(sold, 1);
    }

    /// The book never gives a payer's word and never approves a token: a
    /// priced issue that names the book as payer, fired by the book on a
    /// valid receipt, is refused by the company (`PullFailed`) and the
    /// book's escrow stays whole.
    function test_pricedIssueNamingTheBook_neverPullsTheBooksEscrow() public {
        uint256 until = now_() + 10 days;
        (bytes32 deal,) = subscribeAs(X, 1e18, 2, l1(S1), until);
        uint256 before = bal(address(book));
        assertEq(before, 2e18);
        uint256 pid =
            postRaw(co, oneCall(address(book), noteData(deal, l1(S1), until)), 0, oneIssue(X, address(book), 2, 5e18));
        passAndFinalize(co, pid);
        assertFalse(co.issueConsented(pid, address(book)));
        vm.expectRevert(Chelek.PullFailed.selector);
        book.mint(pid, r1(k1, deal));
        assertEq(bal(address(book)), before);
        assertEq(tok.allowance(address(book), co.wallet()), 0);
    }

    function _slice(bytes memory b, uint256 at) internal pure returns (bytes memory r) {
        r = new bytes(32);
        for (uint256 i = 0; i < 32; i++) {
            r[i] = b[at + i];
        }
    }
}
