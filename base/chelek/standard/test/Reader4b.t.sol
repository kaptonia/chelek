// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// Reader, confirmation read of b01acad22: a closing posted after the
/// final block the subscriber read. The minting stands; the closing waits
/// its whole window (no act skips its window under a standing issue) and
/// executes once that window has run, still while the minting stands. Where
/// the company's shortest window is shorter than the time from the block the
/// subscriber read to the landing of its `mint`, the closing lands first.
contract Reader4b is R0Base {
    uint256 internal constant P = 1e18;

    function _exp(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function setUp() public {
        setUpR0();
    }

    function test_aClosingPostedAfterTheRead_executesOnceItsWindowHasRun_beforeTheMint() public {
        uint256 until = now_() + 12 * WINDOW;
        uint256 x0 = bal(X);
        (bytes32 d, uint256 L) = subscribeAs(X, P, 2, l1(S1), until);
        uint256 m = postMintAt(co, book, X, 2, d, l1(S1), until - 2 * WINDOW);
        affirmAB(co, m);
        vm.warp(now_() + WINDOW);
        co.finalize(m);
        // the block the subscriber reads: final, standing, no closing on the table
        assertEq(co.standing(), m + 1);
        assertEq(co.proposalCount(), m + 1, "nothing else on the table at the read");
        // a closing posted right after that block
        vm.prank(A);
        uint256 cl = co.propose(
            0, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (address(0xBEEF)))), address(0), 0, noIssue(), 0
        );
        vm.prank(A);
        co.affirm(cl);
        vm.prank(B);
        co.affirm(cl);
        // the time from the read to the landing exceeds the company's window
        vm.warp(now_() + WINDOW);
        assertEq(co.standing(), m + 1, "the minting still stands");
        bytes[] memory r = r1(k1, d);
        uint256 s = vm.snapshotState();
        (bool ok,) = address(book).call(abi.encodeCall(ChelekBook.mint, (m, r)));
        vm.revertToStateAndDelete(s);
        assertTrue(ok, "the trial at the newest block passes");
        vm.prank(T);
        co.executeProposal(cl);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(m, r);
        vm.warp(_exp(co, m) + 1);
        book.collect(L, r);
        assertEq(bal(X), x0 - 2 * P, "X has paid");
        assertEq(co.seatsOf(X), 0, "and holds no seat");
    }
}
