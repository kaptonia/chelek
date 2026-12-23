// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV round 2: the subscriber's check of book document s9 (minting, step
/// 4: "it accepts every proposal still pending") read literally. A
/// proposal that is final and not yet executed is no longer pending, and a
/// final act that carries no issue is not held by the standing minting:
/// it executes after the signature. Here it is the pointer (`setSuccessor`),
/// so the minting on this chain is refused (`Closed`); the lock waits
/// while the minting stands, and once its window has passed it is
/// collected to the company's wallet on the same receipt.
contract AdvK2FinalNotPending is AcrossBase {
    address internal constant NEXT = address(0xBEEF0002);

    function setUp() public {
        setUpAcross();
    }

    function test_advk2_aFinalActNotPending_executesAfterTheSignature() public {
        uint256 yBefore = tok.balanceOf(Y);
        uint256 w0 = tok.balanceOf(co.wallet());
        // the pointer and the minting, posted together and finalized together
        uint256 sid = post(co, A, oneCall(address(co), abi.encodeCall(Chelek.setSuccessor, (NEXT))));
        uint256 lockUntil = expiryOf(co, sid) + WINDOW;
        (bytes32 deal, uint256 lid) = subscribeAs(Y, 500, l1(S1), lockUntil);
        uint256 pid = postMint(Y, 5, deal, l1(S1), expiryOf(co, sid));
        vm.prank(A);
        co.affirm(sid);
        vm.prank(B);
        co.affirm(sid);
        passAndFinalize(co, pid); // warps to the deadline, finalizes the minting
        co.finalize(sid);
        assertTrue(stateOf(co, pid) == Chelek.State.Final);
        assertTrue(stateOf(co, sid) == Chelek.State.Final);
        assertEq(co.standing(), pid + 1, "the minting stands");
        // the subscriber's client: no proposal is pending; it signs
        bytes[] memory receipt = r1(k1, deal);
        // the final act runs first, the standing minting notwithstanding
        co.executeProposal(sid);
        assertEq(co.successor(), NEXT);
        vm.expectRevert(Chelek.Closed.selector);
        book.mint(pid, receipt);
        // the minting stands through its window: the price waits with it
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lid, receipt);
        // past the minting's window no finalized issue stands, and the receipt collects
        vm.warp(expiryOf(co, pid) + 1);
        assertEq(co.standing(), 0);
        book.collect(lid, receipt);
        assertEq(co.seatsOf(Y), 0, "no seat on this chain");
        assertEq(tok.balanceOf(co.wallet()) - w0, 500, "the money is the old vessel's");
        assertEq(yBefore - tok.balanceOf(Y), 500);
    }
}
