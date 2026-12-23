// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// FUZZ seat, round a3: the gaps the mutants of the per-deal payment gate
/// found in the suite, each failing on its mutant and passing on the book
/// as written.
contract FA3Gaps is R0Base {
    function setUp() public {
        setUpR0();
    }

    function _state(uint256 pid) internal view returns (Chelek.State st) {
        (, st,,,,,,,,,) = co.proposalOf(pid);
    }

    /// The gate is a gate of payment: a firing that pays nothing passes it
    /// (the mutant that reads the gate on every firing answers `TooEarly`).
    /// On a chain that holds no lock of the deal, a finalized issue whose
    /// first call is the note of that deal stands; a passed proposal of the
    /// note alone fires on the note's receipt.
    function test_gap_mint_aFiringThatPaysNothing_isNotHeld() public {
        uint256 u = now_() + 10 days;
        bytes32 deal = keccak256("a deal whose subscription stands on another chain");
        uint256 q = post(co, A, oneCall(address(book), noteData(deal, l1(S1), u)));
        uint256 s = postRaw(co, oneCall(address(book), noteData(deal, l1(S1), u)), 0, oneIssue(A, A, 1, 0));
        affirmAB(co, q);
        passAndFinalize(co, s);
        assertEq(co.standing(), s + 1, "an issue naming the deal stands");
        assertEq(book.subscriptionOf(deal), 0, "no lock of the deal here");
        book.mint(q, r1(k1, deal));
        assertEq(uint8(_state(q)), uint8(Chelek.State.Executed), "the note's proposal fired");
        assertEq(co.standing(), s + 1, "the issue still stands");
    }

    /// A first call shorter than 36 bytes names no deal, whatever lies in
    /// memory after it (the mutants that lower or drop the bound of 36 read
    /// past the call's data). The chain id is chosen so that the deal ends in
    /// a zero byte; the standing issue's first call is this book, the note's
    /// selector and the deal's first 31 bytes, 35 bytes in all. Read past
    /// its end, the call would spell the deal; the book reads it as no note
    /// and the receipt pays.
    function test_gap_gate_aFirstCallShorterThan36Bytes_namesNoDeal_whateverFollowsIt() public {
        uint256 next = book.lockCount() + 1;
        uint256 cid = block.chainid;
        while (uint8(uint256(specDeal(cid, address(book), next))) != 0) cid++;
        vm.chainId(cid);
        uint256 u = now_() + 10 days;
        (bytes32 deal, uint256 lockId) = subscribeAs(X, 1, 1, l1(S1), u);
        assertEq(deal, specDeal(cid, address(book), next), "the deal the chain id was chosen for");
        assertEq(uint8(uint256(deal)), 0, "the deal ends in a zero byte");
        bytes memory d = abi.encodePacked(ChelekBook.note.selector, bytes31(deal));
        assertEq(d.length, 35);
        uint256 s = postRaw(co, oneCall(address(book), d), 0, oneIssue(A, A, 1, 0));
        passAndFinalize(co, s);
        assertEq(co.standing(), s + 1, "the issue stands");
        uint256 w0 = bal(co.wallet());
        book.collect(lockId, r1(k1, deal));
        assertEq(bal(co.wallet()), w0 + 1, "the receipt paid");
        assertTrue(lockV(book, lockId).paid);
    }
}
