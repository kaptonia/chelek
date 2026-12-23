// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {R0Base} from "./R0Base.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";
import {ChelekCopies} from "../src/ChelekCopies.sol";

/// ADV, audit round two, §9: the four courses on the fixture, the last two
/// on two companies with their own books recorded as copies of one
/// another, each step played against.
contract AdvA2Courses is R0Base {
    uint256 internal constant P = 1e18;

    function setUp() public {
        setUpR0();
    }

    function _mutual() internal {
        actAt(co, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN, address(co2))));
        actAt(co2, COPIES, abi.encodeCall(ChelekCopies.record, (OTHER_CHAIN + 1, address(co))));
    }

    /// Course 1 played against: a holder posts ahead of the bid in its
    /// block (`BadBid`); the bid placed at the new count fills; a proposal
    /// posted after it leaves it to no sale and frees it.
    function test_course1_againstEachStep() public {
        uint256 read = co.proposalCount();
        post(co, C, oneCall(address(0xBEEF), ""));
        vm.prank(X);
        vm.expectRevert(ChelekBook.BadBid.selector);
        book.bid(address(tok), P, 2, X, now_() + 1 days, read);
        uint256 b = bidAs(X, P, 2, now_() + 1 days);
        sellAs(A, 1, one(b));
        assertEq(co.seatsOf(X), 1);
        post(co, C, oneCall(address(0xBEEF), ""));
        vm.prank(B);
        vm.expectRevert(ChelekBook.NothingSold.selector);
        book.sell(address(tok), 1, 0, nobody(), one(b), OUT);
        uint256 x0 = bal(X);
        vm.prank(T);
        book.withdraw(b);
        assertEq(bal(X), x0 + P);
    }

    /// Course 3, each company recording the other: the unsigned entries are
    /// refused on both; the transfer runs; then the variants: no hold on B
    /// (the buyer does not sign: all back), and a receipt first shown on A
    /// in the lock's last second with B's hold already over (A settles, B
    /// thaws: the buyer bears the chain it reached late).
    function test_course3_mutualCopies_runsAndEachVariantEndsAsWritten() public {
        _mutual();
        uint256 b0 = bidAs(X, P, 1, now_() + 1 days);
        vm.prank(A);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.sell(address(tok), 1, 0, nobody(), one(b0), OUT);
        // the run
        uint256 t0 = now_();
        uint256 bid = bidAcrossAs(Y, P, 3, l1(S1), t0 + 10 days);
        (bytes32 deal, uint256 fA, uint256 lA) = sellAcrossAs(A, bid, 2, t0 + 2 days);
        vm.prank(A);
        uint256 fB = book2.freeze(deal, Y, 2, l1(S1), t0 + 1 days);
        book2.release(fB, r1(k1, deal));
        book.release(fA, r1(k1, deal));
        assertEq(co.seatsOf(Y), 2);
        assertEq(co2.seatsOf(Y), 2);
        assertEq(bal(OUT), 2 * P);
        assertTrue(lockV(book, lA).paid);
        // variant: the seller holds nothing on B, the buyer signs nothing
        (bytes32 d2, uint256 fA2, uint256 lA2) = sellAcrossAs(B, bid, 1, now_() + 1 hours);
        vm.warp(now_() + 1 hours + 1);
        book.thaw(fA2);
        book.unlock(lA2);
        assertEq(bidV(book, bid).seats, 1, "the price is back in the bid");
        assertEq(co.seatsOf(B), 6);
        d2;
        // variant: B's hold ends first; the receipt reaches A in A's last second
        uint256 t1 = now_();
        (bytes32 d3, uint256 fA3,) = sellAcrossAs(C, bid, 1, t1 + 2 hours);
        vm.prank(C);
        uint256 fB3 = book2.freeze(d3, Y, 1, l1(S1), t1 + 1 hours);
        vm.warp(t1 + 2 hours);
        vm.expectRevert(ChelekBook.TooLate.selector);
        book2.release(fB3, r1(k1, d3));
        book.release(fA3, r1(k1, d3));
        book2.thaw(fB3);
        assertEq(co.seatsOf(Y), 3);
        assertEq(co2.seatsOf(Y), 2, "the late chain stays the seller's");
        assertEq(co2.seatsOf(C), 4);
    }

    /// Course 4, each company recording the other: the unsigned
    /// subscription cannot be minted (`NotAlone`); the subscription with
    /// signers is minted on both chains, the chain of the money paying in
    /// the call that mints; a rival note beside the standing minting pays
    /// nothing; a stranger's collect ahead of the minting answers TooEarly.
    function test_course4_mutualCopies_runsAndTheGateHolds() public {
        _mutual();
        uint256 t0 = now_();
        (bytes32 du,) = subscribeAs(Z, P, 1, noSigners(), t0 + 10 days);
        uint256 mu = postMint(Z, 1, du, noSigners(), t0 + 10 days);
        passAndFinalize(co, mu);
        vm.expectRevert(ChelekBook.NotAlone.selector);
        book.mint(mu, noSigs());
        vm.warp(_expiryOf(co, mu) + 1); // let the unsigned minting lapse
        uint256 t1 = now_();
        (bytes32 deal, uint256 lockId) = subscribeAs(X, P, 2, l1(S1), t1 + 3 * WINDOW);
        uint256 pA = postMint(X, 2, deal, l1(S1), t1 + 2 * WINDOW);
        uint256 pB = postMintAt(co2, book2, X, 2, deal, l1(S1), t1 + 2 * WINDOW - 600);
        // a rival on A: the note and a spend of the price
        Chelek.Call[] memory rival = new Chelek.Call[](2);
        rival[0] = Chelek.Call(address(book), 0, noteData(deal, l1(S1), t1 + 2 * WINDOW));
        rival[1] = Chelek.Call(co.wallet(), 0, abi.encodeWithSignature("pay(address,address,uint256)", address(tok), T, 2 * P));
        uint256 r = post(co, A, rival);
        passAndFinalize(co, pA);
        passAndFinalize(co2, pB);
        vm.warp(_deadlineOf(co, r));
        vm.prank(T);
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.collect(lockId, r1(k1, deal));
        vm.expectRevert(ChelekBook.TooEarly.selector);
        book.mint(r, r1(k1, deal));
        book.mint(pA, r1(k1, deal));
        book2.mint(pB, r1(k1, deal));
        assertEq(co.seatsOf(X), 2);
        assertEq(co2.seatsOf(X), 2);
        assertTrue(lockV(book, lockId).paid);
        assertEq(bal(co.wallet()), 2 * P);
    }

    function _expiryOf(Chelek c, uint256 pid) internal view returns (uint256 e) {
        (,,,, e,,,,,,) = c.proposalOf(pid);
    }

    function _deadlineOf(Chelek c, uint256 pid) internal view returns (uint256 d) {
        (,,, d,,,,,,,) = c.proposalOf(pid);
    }
}
