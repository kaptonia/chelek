// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {HookTok} from "./FuzzTokens.sol";

/// FUZZ seat: the gap the mutants of ChelekBook found in the suite,
/// failing on its mutant and passing on the book as written.
contract FA2Gaps is R0Base {
    HookTok internal hook;

    function setUp() public {
        setUpR0();
        hook = new HookTok();
        hook.mint(X, 1e24);
        vm.prank(X);
        hook.approve(address(book), type(uint256).max);
    }

    /// The gate of a subscription's payment reads the company before any
    /// token code runs (the mutant that checks the gate after the payment).
    /// The deal's own minting stands: a finalized issue whose first call is
    /// this book's note of the deal. A proposal of the note alone, past its
    /// deadline, is offered with the subscriber's receipt; the subscriber's
    /// token, on the payment out, would fire the standing issue. The book
    /// refuses before it pays, so the price never reaches the wallet beside
    /// another proposal's seats. Only a token that calls out reaches the
    /// difference, and a subscriber's token is its own choice: the test pins
    /// the order.
    function test_gap_mint_theGateReadsTheCompanyBeforeTheTokenRuns() public {
        uint256 u = now_() + 10 days;
        vm.prank(X);
        (bytes32 deal, uint256 lockId) = book.subscribeAcross(address(hook), 7, 1, X, l1(S1), u);
        uint256 p = post(co, A, oneCall(address(book), noteData(deal, l1(S1), u)));
        uint256 s = postRaw(co, oneCall(address(book), noteData(deal, l1(S1), u)), 0, oneIssue(A, A, 1, 0));
        affirmAB(co, p);
        passAndFinalize(co, s);
        assertEq(co.standing(), s + 1, "the deal's own minting stands");
        hook.setHook(address(co), abi.encodeCall(Chelek.executeProposal, (s)));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(p, r1(k1, deal));
        assertTrue(lockV(book, lockId).live, "the price stays at the book");
        assertEq(hook.balanceOf(co.wallet()), 0, "nothing reached the wallet");
    }
}
