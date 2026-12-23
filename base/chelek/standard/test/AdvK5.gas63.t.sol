// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Vm} from "forge-std/Vm.sol";
import {AcrossBase} from "./AcrossBase.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekBook} from "../src/ChelekBook.sol";

/// ADV, round 5. The one permissive fallback in the company and the book:
/// `_current(a)` answers `a` itself when the succession book's staticcall
/// fails. A retired key that could make that read fail by the gas it sends
/// would pass `_acting()` as itself, and a `withdrawFor`, `unlock` or bid
/// `withdraw` would pay the retired key's own binding.
///
/// Under EIP-150 a call keeps 1/64 of the gas it forwards: a read starved
/// of the ~5,000 gas `current` costs leaves the caller under ~80 gas, and
/// every entry has more than that left to do (at least the reset of its
/// reentrancy word). These tests locate, for each entry, the gas at which
/// the read is first reached, then try every gas limit, one by one, across
/// the next 12,000: no limit lets the retired key through, and no limit
/// pays a former key's binding.
contract AdvK5Gas63 is AcrossBase {
    address internal A2 = address(0xA2A2); // A's key after the hand-on
    address internal X2 = address(0xA2B2); // X's key after the hand-on
    uint256 internal constant SPAN = 12_000;

    function setUp() public {
        setUpAcross();
        putFamily();
        // in office: A lets the book hold five seats, then hands its record on
        approveBook(co, book, A, 5);
        handOnFamily(A, A2);
    }

    /// Whether a call of `data` at `target` with `g` gas reaches the succession book.
    function _reaches(address who, address target, bytes memory data, uint256 g) internal returns (bool hit) {
        uint256 snap = vm.snapshotState();
        vm.startStateDiffRecording();
        if (who != address(0)) vm.prank(who);
        (bool ok,) = target.call{gas: g}(data);
        ok;
        Vm.AccountAccess[] memory acc = vm.stopAndReturnStateDiff();
        for (uint256 i = 0; i < acc.length; i++) {
            if (acc[i].account == SUCCESSION) {
                hit = true;
                break;
            }
        }
        vm.revertToState(snap);
    }

    /// The least gas at which the call reaches the succession book.
    function _firstReach(address who, address target, bytes memory data) internal returns (uint256 lo) {
        uint256 hi = 2_000_000;
        require(_reaches(who, target, data, hi), "never reaches the succession book");
        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            if (_reaches(who, target, data, mid)) hi = mid;
            else lo = mid + 1;
        }
    }

    /// The least gas at which anyone's call of `data` at `target` succeeds.
    function _firstSuccess(address target, bytes memory data) internal returns (uint256 lo) {
        uint256 hi = 2_000_000;
        while (lo < hi) {
            uint256 mid = (lo + hi) / 2;
            uint256 snap = vm.snapshotState();
            (bool ok,) = target.call{gas: mid}(data);
            vm.revertToState(snap);
            if (ok) hi = mid;
            else lo = mid + 1;
        }
    }

    /// Every gas limit from the first reach on, for SPAN: the retired key never gets through.
    function _sweepRefused(address who, address target, bytes memory data) internal returns (uint256 from) {
        from = _firstReach(who, target, data);
        for (uint256 g = from; g <= from + SPAN; g++) {
            vm.prank(who);
            (bool ok,) = target.call{gas: g}(data);
            assertFalse(ok, "a retired key got through at some gas limit");
        }
        // and with all the gas in the world it is refused as itself
        vm.prank(who);
        (bool okAll, bytes memory ret) = target.call(data);
        assertFalse(okAll);
        assertEq(bytes4(ret), Chelek.NotCurrent.selector);
    }

    function test_advk5_retiredKey_transferSeats_noGasLimitLetsItThrough() public {
        uint256 from = _sweepRefused(A, address(co), abi.encodeCall(Chelek.transferSeats, (Y, 1)));
        assertGt(from, 0);
        assertEq(co.seatsOf(A), 10);
    }

    function test_advk5_retiredKey_acceptFunding_noGasLimitLetsItThrough() public {
        // the cheapest remainder after the read: a word that may already stand
        _sweepRefused(A, address(co), abi.encodeCall(Chelek.acceptFunding, (A)));
    }

    function test_advk5_retiredKey_freezeAtTheBook_noGasLimitLetsItThrough() public {
        _sweepRefused(
            A, address(book), abi.encodeCall(ChelekBook.freeze, (bytes32(uint256(1)), X, 1, l1(S1), now_() + 100))
        );
        (uint256 mine,) = heldBy(co, A, address(book));
        assertEq(mine, 0);
    }

    function test_advk5_retiredBidder_bid_noGasLimitLetsItThrough() public {
        // X hands on; X's old key bids again
        handOnFamily(X, X2);
        _sweepRefused(X, address(book), abi.encodeCall(ChelekBook.bid, (address(tok), 5, 2, X, now_() + 100, postedOf(book))));
        assertEq(book.bidCount(), 0);
    }

    /// Anyone's withdrawal for a retired holder pays the current key's
    /// binding at every gas limit that succeeds; A's own funding wallet
    /// FA, which a failed read would pay, receives nothing.
    function test_advk5_withdrawFor_aRetiredHolder_neverPaysTheFormerBinding_atAnyGas() public {
        tok.mint(co.ledger(), 2000e18);
        co.book(address(tok));
        bytes memory data = abi.encodeCall(Chelek.withdrawFor, (A, address(tok)));
        uint256 from = _firstReach(address(0), address(co), data);
        uint256 fa0 = tok.balanceOf(FA);
        uint256 wins;
        for (uint256 g = from; g <= from + SPAN; g++) {
            uint256 snap = vm.snapshotState();
            uint256 a20 = tok.balanceOf(A2);
            (bool ok,) = address(co).call{gas: g}(data);
            if (ok) {
                wins++;
                assertEq(tok.balanceOf(FA), fa0, "a former key's binding was paid");
                assertEq(tok.balanceOf(A2) - a20, 1000e18);
            }
            vm.revertToState(snap);
        }
        // and around the least gas that succeeds, every success pays A2
        uint256 okAt = _firstSuccess(address(co), data);
        assertGt(okAt, from);
        for (uint256 g = okAt - 300; g <= okAt + 300; g++) {
            uint256 snap = vm.snapshotState();
            (bool ok,) = address(co).call{gas: g}(data);
            if (ok) {
                assertEq(tok.balanceOf(FA), fa0);
                assertEq(tok.balanceOf(A2), 1000e18);
            }
            vm.revertToState(snap);
        }
        emit log_named_uint("withdrawFor: least gas that succeeds", okAt);
        // with all the gas: A2, which has bound nothing, is paid as itself
        co.withdrawFor(A, address(tok));
        assertEq(tok.balanceOf(FA), fa0);
        assertEq(tok.balanceOf(A2), 1000e18);
        emit log_named_uint("withdrawFor: first reach of the succession book", from);
        emit log_named_uint("withdrawFor: limits in the sweep that succeeded", wins);
    }

    /// A sale lock whose payer retired after the bid: `unlock` pays the
    /// payer's current key at every gas limit that succeeds.
    function test_advk5_unlock_aRetiredPayer_neverPaysTheFormerKey_atAnyGas() public {
        vm.prank(A2);
        co.transferSeatsFrom(A, A2, 10);
        approveBook(co, book, A2, 5);
        uint256 bidId = bidAcrossAs(X, 3, 4, l1(S1), 100);
        (,, uint256 lockId) = sellAcrossAs(A2, bidId, 2, OUT);
        handOnFamily(X, X2);
        vm.warp(now_() + 101);
        bytes memory data = abi.encodeCall(ChelekBook.unlock, (lockId));
        uint256 from = _firstReach(address(0), address(book), data);
        uint256 x0 = tok.balanceOf(X);
        uint256 wins;
        for (uint256 g = from; g <= from + SPAN; g++) {
            uint256 snap = vm.snapshotState();
            (bool ok,) = address(book).call{gas: g}(data);
            if (ok) {
                wins++;
                assertEq(tok.balanceOf(X), x0, "the former key was paid");
                assertEq(tok.balanceOf(X2), 6);
            }
            vm.revertToState(snap);
        }
        uint256 okAt = _firstSuccess(address(book), data);
        assertGt(okAt, from);
        for (uint256 g = okAt - 300; g <= okAt + 300; g++) {
            uint256 snap = vm.snapshotState();
            (bool ok,) = address(book).call{gas: g}(data);
            if (ok) {
                assertEq(tok.balanceOf(X), x0);
                assertEq(tok.balanceOf(X2), 6);
            }
            vm.revertToState(snap);
        }
        emit log_named_uint("unlock: least gas that succeeds", okAt);
        book.unlock(lockId);
        assertEq(tok.balanceOf(X2), 6);
        assertEq(tok.balanceOf(X), x0);
        emit log_named_uint("unlock: first reach of the succession book", from);
        emit log_named_uint("unlock: limits in the sweep that succeeded", wins);
    }
}
