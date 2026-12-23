// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Chelek} from "../src/Chelek.sol";
import {ChelekClock} from "../src/ChelekClock.sol";

/// The schedule calculator's helpers, opened for the prover.
contract ClockProbe is ChelekClock {
    function popcount(uint256 x) external pure returns (uint256) {
        return _popcount(x);
    }

    function log2(uint256 x) external pure returns (uint256) {
        return _log2(x);
    }

    function minute(uint256 t, uint256 offset_) external pure returns (uint256) {
        return _minute(t, offset_);
    }
}

/// The company's arithmetic with its storage opened for the prover.
contract ChelekProbe is Chelek {
    /// The retention rule set directly and one arrival passed through it.
    function retain(uint16 bps, uint32 period, uint64 periodStart, uint256 cap, uint256 retained, uint256 arrival)
        external
        returns (uint256 r, uint256 retainedAfter, uint64 periodStartAfter)
    {
        _retention[address(1)] = Retention(bps, period, periodStart, cap, retained);
        r = _retain(address(1), arrival);
        retainedAfter = _retention[address(1)].retained;
        periodStartAfter = _retention[address(1)].periodStart;
    }

    /// One booking's increment and one holder's claim over it, in the accumulator's units.
    function bookingIncrement(uint256 rest, uint256 seatCount_) external pure returns (uint256) {
        return rest * SCALE / seatCount_;
    }
}

/// Symbolic checks (halmos): properties that hold for every input, not a
/// sample of them. Run one at a time, `halmos --contract ChelekSymbolic
/// --function check_x --loop 256`: the logarithm and the minute prove in
/// seconds, the retention check finds no counterexample with some paths
/// past the solver's time, and the two nonlinear checks (the increment's
/// 256-bit division, the bit count over 256 iterations) exceed it; those
/// two rest on the fuzzers until the solvers catch up.
contract ChelekSymbolic is Test {
    ChelekProbe internal p;
    ClockProbe internal c;
    uint256 internal constant SCALE = 1 << 40;
    uint256 internal constant WEEK = 10080;

    function setUp() public {
        p = new ChelekProbe();
        c = new ClockProbe();
    }

    /// The bit count by the parallel formula equals the count by the loop.
    function check_popcount(uint256 x) public view {
        uint256 n;
        uint256 y = x;
        for (uint256 i = 0; i < 256; i++) {
            n += y & 1;
            y >>= 1;
        }
        assertEq(c.popcount(x), n);
    }

    /// The floor of the binary logarithm brackets its argument.
    function check_log2(uint256 x) public view {
        vm.assume(x != 0);
        uint256 r = c.log2(x);
        assertLe(r, 255);
        assertTrue((uint256(1) << r) <= x);
        if (r < 255) assertTrue(x < (uint256(1) << (r + 1)));
    }

    /// The minute of the week is always one of the week's minutes.
    function check_minute(uint256 t, uint256 offset_) public view {
        vm.assume(offset_ < WEEK);
        vm.assume(t < type(uint256).max - 60 * WEEK * 2);
        assertLt(c.minute(t, offset_), WEEK);
    }

    /// The retention never takes more than bps of an arrival, never more than
    /// the cap in a period, keeps the period aligned to its start, and never
    /// leaves more than the cap counted as retained.
    function check_retain(
        uint16 bps,
        uint32 period,
        uint64 periodStart,
        uint256 cap,
        uint256 retained,
        uint256 arrival,
        uint64 now_
    ) public {
        vm.assume(bps <= 10000);
        vm.assume(cap == 0 || period != 0);
        vm.assume(cap == 0 || retained <= cap);
        vm.assume(arrival <= (uint256(1) << 96));
        vm.assume(now_ >= periodStart);
        vm.warp(now_);
        (uint256 r, uint256 retainedAfter, uint64 periodStartAfter) =
            p.retain(bps, period, periodStart, cap, retained, arrival);
        assertLe(r, arrival * bps / 10000);
        if (bps == 0) {
            // the rule is inert: nothing taken, nothing touched
            assertEq(r, 0);
            assertEq(retainedAfter, retained);
            assertEq(periodStartAfter, periodStart);
        } else if (cap != 0) {
            assertLe(r, cap);
            assertLe(retainedAfter, cap);
            assertLe(periodStartAfter, now_);
            assertGe(periodStartAfter, periodStart);
            assertEq((periodStartAfter - periodStart) % period, 0);
            assertLt(now_ - periodStartAfter, period);
            if (retained + r > cap) assertEq(retainedAfter, r); // the period rolled
        } else {
            assertEq(r, arrival * bps / 10000);
        }
    }

    /// A booking's per-seat increment credits every seat at most its share,
    /// and the whole table at most the arrival, short of it by under one unit
    /// per 2^40 seats.
    function check_bookingIncrement(uint256 rest, uint64 seatCount_) public view {
        vm.assume(rest <= (uint256(1) << 96));
        vm.assume(seatCount_ != 0);
        uint256 inc = p.bookingIncrement(rest, seatCount_);
        uint256 credited = inc * seatCount_; // in accumulator units
        assertLe(credited, rest * SCALE);
        assertLt(rest * SCALE - credited, seatCount_);
    }
}
